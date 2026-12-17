#!/usr/bin/env python3
"""Checks and publishes Pawisdom's stable GitHub releases. See docs/release.md.

  protections  The release environment, which holds the signing secrets, must deploy only
               from release tags, active tag rulesets must restrict creating, updating and
               deleting the tag, and release immutability must be on. Anything unreadable
               counts as missing. Reading immutability needs admin access, which a workflow
               token can't have: with --workflow-token, not being allowed to read it is a
               note, and the owner's preflight is the binding check. No reviewer is needed:
               the owner-created tag is the approval.
  check        A tag is eligible when it is a canonical vMAJOR.MINOR.PATCH tag whose commit
               is on main and includes the runtime Firebase connection, and when the
               commit's pubspec.yaml build number is above every published release's code
               and the personal high-water mark on main. Its version must also be above
               every published version. Anything that can't be verified, such as a shallow
               clone, a missing mark or an unreadable release history, makes it ineligible.
  next         The next major, minor or patch version above main's pubspec.yaml version and
               every published version, with a code above main's, every published code and
               the personal high-water mark. Set it in pubspec.yaml through a pull request,
               then start the release with tool/release_tag.sh.
  publish      Repeats the check, verifies the signed pair against the signing job's digest
               and stages notes and both assets in a draft. It downloads the draft's assets
               to verify them, checks the tag again, and only then marks the release stable
               and latest. A failure leaves the draft unpublished; a later run resumes a
               draft this workflow created. Published releases are never changed.

Run it from the repository root with full history, as the release workflow does:

  python3 -I tool/release.py protections --tag v0.2.0 [--workflow-token]
  python3 -I tool/release.py check --tag v0.2.0 [--expect-commit <sha>] [--output <file>]
  python3 -I tool/release.py next --bump minor [--output <file>]
  python3 -I tool/release.py publish --tag v0.2.0 --commit <sha> --digest <sha256> --assets <dir>

It talks to the GitHub API at GITHUB_API_URL for GITHUB_REPOSITORY, or else for the github.com
repository origin points to, with GITHUB_TOKEN if set.
check and next can read published releases from a JSON file of release objects (--releases).
"""

import argparse
import fnmatch
import hashlib
import http.client
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

TAG = re.compile(r"^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")
PUBLIC_APK = re.compile(r"^pawisdom-([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)-public\.apk$")
PUBSPEC_VERSION = re.compile(r"^version:[ \t]*([^+\s]+)\+([0-9]+)[ \t]*(#.*)?$", re.MULTILINE)
MAX_CODE = 2100000000  # Android's largest versionCode
MARK = "android/personal-high-water-mark"
# The merge of PR #20, which added the runtime Firebase connection. Earlier revisions can only
# use a project compiled into the build, so a public build of them can't do anything.
RUNTIME_BASELINE = "6de93dd397f77d5fb21acd206528cefd727a85e2"


class Ineligible(Exception):
    """The tag can't be released, or eligibility can't be verified."""


class AlreadyPublished(Ineligible):
    """The tag is already public and must not be changed."""


class ApiError(Exception):
    def __init__(self, message, status=None):
        super().__init__(message)
        self.status = status


def apk_name(version, code):
    return f"pawisdom-{version}+{code}-public.apk"


def parse_tag(tag):
    """Returns the version tuple of a canonical stable tag."""
    match = TAG.match(tag or "")
    if not match:
        raise Ineligible(
            f"tag {tag!r} is not a stable vMAJOR.MINOR.PATCH tag: prereleases, suffixes and "
            "leading zeros are never released"
        )
    return tuple(int(part) for part in match.groups())


def git(*args):
    result = subprocess.run(["git", *args], capture_output=True, text=True)
    if result.returncode != 0:
        raise subprocess.CalledProcessError(result.returncode, args, result.stdout, result.stderr)
    return result.stdout.strip()


def git_ok(*args):
    return subprocess.run(["git", *args], capture_output=True).returncode == 0


def origin_repository():
    """owner/name from origin's github.com URL, or "" when it has none.

    The URL is never printed: it can carry credentials.
    """
    try:
        url = git("remote", "get-url", "origin")
    except (OSError, subprocess.CalledProcessError):
        return ""
    match = re.search(r"(?:^|//|@)github\.com[:/]+([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+?)(?:\.git)?/?$", url)
    return match.group(1) if match else ""


def git_file(revision, path, what):
    try:
        return git("show", f"{revision}:{path}")
    except subprocess.CalledProcessError:
        raise Ineligible(f"{what} is missing: no {path} at {revision}") from None


def read_mark(text):
    """The mark as tool/build_release.sh reads it: comment lines dropped, the rest one integer."""
    value = "".join(
        line for line in text.splitlines() if not line.lstrip().startswith("#")
    ).strip()
    value = re.sub(r"\s", "", value)
    if not value.isdigit():
        raise Ineligible(f"the personal high-water mark in {MARK} on main is not a number")
    return int(value)


def pubspec_code(text):
    match = PUBSPEC_VERSION.search(text)
    if not match:
        raise Ineligible("pubspec.yaml has no version with a build number, such as 0.2.0+5")
    code = match.group(2)
    if not re.fullmatch(r"[1-9][0-9]*", code) or int(code) > MAX_CODE:
        raise Ineligible(
            f"pubspec.yaml's build number {code} is not a valid Android version code "
            f"(1 to {MAX_CODE})"
        )
    return int(code)


def pubspec_version(text):
    """The version tuple and code from a pubspec.yaml's version: MAJOR.MINOR.PATCH+CODE."""
    match = PUBSPEC_VERSION.search(text)
    if not match:
        raise Ineligible("pubspec.yaml has no version with a build number, such as 0.2.0+5")
    name = match.group(1)
    if not TAG.match(f"v{name}"):
        raise Ineligible(f"pubspec.yaml's version {name} is not a plain MAJOR.MINOR.PATCH version")
    return tuple(int(part) for part in name.split(".")), pubspec_code(text)


def published_history(releases):
    """Every published release as (tag, version tuple, code). Drafts don't count.

    A published release whose version or code can't be read makes the history unverifiable.
    """
    history = []
    for release in releases:
        if not isinstance(release, dict) or "tag_name" not in release:
            raise Ineligible("release history is unavailable: a release has no tag name")
        if release.get("draft"):
            continue
        tag = release["tag_name"]
        try:
            version = parse_tag(tag)
        except Ineligible:
            raise Ineligible(
                f"published release {tag!r} doesn't use a stable vMAJOR.MINOR.PATCH tag, so "
                "the release history can't be verified"
            ) from None
        codes = []
        for asset in release.get("assets") or []:
            match = PUBLIC_APK.match(asset.get("name", "") if isinstance(asset, dict) else "")
            if match and match.group(1) == tag[1:]:
                codes.append(int(match.group(2)))
        if len(codes) != 1:
            raise Ineligible(
                f"published release {tag} doesn't have exactly one {apk_name(tag[1:], '<code>')}, "
                "so its version code can't be verified"
            )
        history.append((tag, version, codes[0]))
    return history


def check(tag, releases, expect_commit=None, main="origin/main", baseline=RUNTIME_BASELINE):
    """Returns the release's outputs, or raises Ineligible with the first problem found."""
    version_tuple = parse_tag(tag)
    version = tag[1:]

    if git("rev-parse", "--is-shallow-repository") != "false":
        raise Ineligible("history is unavailable: this is a shallow clone; fetch full history")
    try:
        commit = git("rev-parse", "--verify", "--quiet", f"refs/tags/{tag}^{{commit}}")
    except subprocess.CalledProcessError:
        raise Ineligible(f"tag {tag} doesn't exist or doesn't point to a commit") from None
    if expect_commit is not None:
        try:
            expected = git("rev-parse", "--verify", "--quiet", f"{expect_commit}^{{commit}}")
        except subprocess.CalledProcessError:
            expected = expect_commit
        if expected != commit:
            raise Ineligible(f"tag {tag} points to {commit}, not the expected {expected}")

    try:
        git("rev-parse", "--verify", "--quiet", f"{main}^{{commit}}")
    except subprocess.CalledProcessError:
        raise Ineligible(f"history is unavailable: {main} can't be resolved") from None
    if not git_ok("merge-base", "--is-ancestor", commit, main):
        raise Ineligible(f"tag {tag} points to {commit}, which isn't in {main}'s history")
    if not git_ok("cat-file", "-e", f"{baseline}^{{commit}}"):
        raise Ineligible(
            f"history is unavailable: the runtime connection revision {baseline} is missing"
        )
    if not git_ok("merge-base", "--is-ancestor", baseline, commit):
        raise Ineligible(
            f"tag {tag} predates the runtime Firebase connection ({baseline[:12]}): a public "
            "build of it can't connect to its user's project"
        )

    code = pubspec_code(git_file(commit, "pubspec.yaml", f"{tag}'s pubspec.yaml"))
    mark = read_mark(git_file(main, MARK, "the personal high-water mark"))

    history = published_history(releases)
    for published_tag, published_version, published_code in history:
        if published_tag == tag or published_version == version_tuple:
            raise AlreadyPublished(
                f"{published_tag} is already published; published releases never change"
            )
        if published_code == code:
            raise Ineligible(f"version code {code} was already published in {published_tag}")
    if history:
        latest_tag, latest_version, _ = max(history, key=lambda entry: entry[1])
        if version_tuple <= latest_version:
            raise Ineligible(f"version {version} is not above the latest published {latest_tag}")
        top_tag, _, top_code = max(history, key=lambda entry: entry[2])
        if code <= top_code:
            raise Ineligible(
                f"version code {code} is not above code {top_code}, published in {top_tag}"
            )
    if code <= mark:
        raise Ineligible(
            f"version code {code} is at or below the personal high-water mark {mark} on main: "
            f"set pubspec.yaml's build number to {mark + 1} or higher"
        )

    return {
        "tag": tag,
        "commit": commit,
        "version": version,
        "code": str(code),
        "apk": apk_name(version, code),
    }


BUMPS = ("major", "minor", "patch")


def next_release(bump, releases, main="origin/main"):
    """The next version and code for a bump, above everything main and history hold."""
    if git("rev-parse", "--is-shallow-repository") != "false":
        raise Ineligible("history is unavailable: this is a shallow clone; fetch full history")
    try:
        git("rev-parse", "--verify", "--quiet", f"{main}^{{commit}}")
    except subprocess.CalledProcessError:
        raise Ineligible(f"history is unavailable: {main} can't be resolved") from None
    version, code = pubspec_version(git_file(main, "pubspec.yaml", "main's pubspec.yaml"))
    mark = read_mark(git_file(main, MARK, "the personal high-water mark"))
    history = published_history(releases)

    major, minor, patch = max([version] + [entry[1] for entry in history])
    following = {
        "major": (major + 1, 0, 0),
        "minor": (major, minor + 1, 0),
        "patch": (major, minor, patch + 1),
    }[bump]
    next_code = max([code, mark] + [entry[2] for entry in history]) + 1
    if next_code > MAX_CODE:
        raise Ineligible(f"the next version code {next_code} is above Android's limit {MAX_CODE}")
    name = ".".join(str(part) for part in following)
    return {
        "main": ".".join(str(part) for part in version) + f"+{code}",
        "mark": str(mark),
        "latest": max(history, key=lambda entry: entry[1])[0] if history else "",
        "tag": f"v{name}",
        "version": name,
        "code": str(next_code),
        "pubspec": f"{name}+{next_code}",
    }


class GitHub:
    """A minimal GitHub REST client. The token is sent only to the API's own URLs."""

    def __init__(self, api=None, repo=None, token=None):
        self.api = (api or os.environ.get("GITHUB_API_URL") or "https://api.github.com").rstrip("/")
        self.repo = repo or os.environ.get("GITHUB_REPOSITORY") or origin_repository()
        self.token = os.environ.get("GITHUB_TOKEN", "") if token is None else token
        if not self._secure(self.api):
            raise ApiError(f"refusing a non-HTTPS GitHub API URL: {self.api}")
        host = urllib.parse.urlsplit(self.api).hostname or ""
        # api.github.com uploads through uploads.github.com; GitHub Enterprise uses one host.
        self.hosts = {host, re.sub(r"^api\.", "uploads.", host)}
        if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", self.repo):
            raise ApiError(
                "GITHUB_REPOSITORY must name the repository as owner/name "
                "when origin isn't a github.com repository"
            )

    @staticmethod
    def _secure(url):
        parts = urllib.parse.urlsplit(url)
        return parts.scheme == "https" or (
            parts.scheme == "http" and parts.hostname in ("127.0.0.1", "localhost")
        )

    def request(self, method, url, body=None, data=None, content_type=None, accept=None, timeout=60):
        if not url.startswith(("http://", "https://")):
            url = f"{self.api}/repos/{self.repo}{url}"
        elif not self._secure(url) or urllib.parse.urlsplit(url).hostname not in self.hosts:
            raise ApiError(f"refusing to send the GitHub token to {url}")
        if body is not None:
            data = json.dumps(body).encode()
            content_type = "application/json"
        request = urllib.request.Request(url, data=data, method=method)
        request.add_header("Accept", accept or "application/vnd.github+json")
        request.add_header("X-GitHub-Api-Version", "2022-11-28")
        request.add_header("User-Agent", "pawisdom-release")
        if content_type:
            request.add_header("Content-Type", content_type)
        if self.token:
            # Unredirected: a download redirect to storage must not carry the token.
            request.add_unredirected_header("Authorization", f"Bearer {self.token}")
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                return response.status, response.headers, response.read()
        except urllib.error.HTTPError as error:
            try:
                detail = error.read()[:1000].decode(errors="replace")
            except (http.client.HTTPException, OSError) as read_error:
                detail = f"response body could not be read: {read_error}"
            try:
                detail = json.loads(detail).get("message") or detail
            except (ValueError, AttributeError):
                pass
            raise ApiError(f"{method} {url} returned {error.code}: {detail}", error.code) from None
        except (urllib.error.URLError, OSError, http.client.HTTPException) as error:
            raise ApiError(f"{method} {url} failed: {error}") from None

    def json(self, method, url, body=None):
        _, _, payload = self.request(method, url, body=body)
        return json.loads(payload) if payload else None

    def paginate(self, path):
        url = f"{path}{'&' if '?' in path else '?'}per_page=100"
        items = []
        while url:
            _, headers, payload = self.request("GET", url)
            page = json.loads(payload)
            if not isinstance(page, list):
                raise ApiError(f"GET {path} did not return a list")
            items.extend(page)
            url = None
            for link in (headers.get("Link") or "").split(","):
                match = re.match(r'\s*<([^>]+)>;\s*rel="next"', link)
                if match:
                    url = match.group(1)
        return items


def load_releases(path):
    try:
        if path:
            with open(path) as file:
                releases = json.load(file)
        else:
            releases = GitHub().paginate("/releases")
    except (OSError, ValueError, ApiError) as error:
        raise Ineligible(f"release history is unavailable: {error}") from None
    if not isinstance(releases, list):
        raise Ineligible("release history is unavailable: expected a list of releases")
    return releases


def write_outputs(path, outputs):
    if path:
        with open(path, "a") as file:
            for key, value in outputs.items():
                file.write(f"{key}={value}\n")


def command_check(args):
    try:
        outputs = check(
            args.tag,
            load_releases(args.releases),
            expect_commit=args.expect_commit,
            main=args.main,
            baseline=args.runtime_baseline,
        )
    except Ineligible as problem:
        print(f"FAIL  {problem}")
        print(f"\n{args.tag} is not eligible for a stable release.")
        return 1
    write_outputs(args.output, outputs)
    print(f"ok    {outputs['tag']} is on {args.main} at {outputs['commit']}")
    print(f"ok    version {outputs['version']}, code {outputs['code']}")
    print(f"\n{outputs['tag']} is eligible: {outputs['apk']}")
    return 0


def command_next(args):
    try:
        result = next_release(args.bump, load_releases(args.releases), main=args.main)
    except Ineligible as problem:
        print(f"FAIL  {problem}")
        print(f"\nThe next {args.bump} version can't be worked out.")
        return 1
    write_outputs(args.output, {key: result[key] for key in ("tag", "version", "code", "pubspec")})
    print(f"ok    {args.main} has {result['main']}; the personal high-water mark is {result['mark']}")
    print(f"ok    latest published release: {result['latest'] or 'none yet'}")
    print(
        f"\nNext {args.bump} release: {result['tag']}. Set `version: {result['pubspec']}` in "
        "pubspec.yaml through a pull request, then run tool/release_tag.sh."
    )
    return 0


ENVIRONMENT = "release"
TAG_RULES = ("creation", "update", "deletion")
IMMUTABILITY_SETTING = "Settings → General → Releases"


def ref_matches(pattern, ref):
    """Match GitHub's pathname-aware ref patterns; None means unsupported/ambiguous."""
    if pattern == "~ALL":
        return True
    if not isinstance(pattern, str) or "\\" in pattern or "**" in pattern:
        return None
    pattern_parts, ref_parts = pattern.split("/"), ref.split("/")
    if len(pattern_parts) != len(ref_parts):
        return False
    return all(
        fnmatch.fnmatchcase(value, pattern)
        for pattern, value in zip(pattern_parts, ref_parts)
    )


def protections(github, tag, workflow_token=False):
    """Problems that leave a release unprotected, and notes on what this token can't confirm.

    Publication may proceed when there are no problems. The release environment must deploy
    only from tags matching this one, active tag rulesets must restrict creating, updating
    and deleting it, and release immutability must be on. A required reviewer is neither
    needed nor refused.
    """
    problems = []
    try:
        environment = github.json("GET", f"/environments/{ENVIRONMENT}")
    except ApiError as error:
        environment = None
        problems.append(
            f"the {ENVIRONMENT} environment doesn't exist"
            if error.status == 404
            else f"the {ENVIRONMENT} environment can't be read: {error}"
        )
    if environment is not None:
        problems.extend(environment_problems(github, environment, tag))
    problems.extend(ruleset_problems(github, tag))
    immutability, notes = immutability_problems(github, workflow_token)
    return problems + immutability, notes


def environment_problems(github, environment, tag):
    problems = []
    policy = environment.get("deployment_branch_policy") or {}
    if not policy.get("custom_branch_policies"):
        problems.append(f"the {ENVIRONMENT} environment isn't limited to selected tags")
    else:
        try:
            listed = github.json(
                "GET", f"/environments/{ENVIRONMENT}/deployment-branch-policies?per_page=100"
            )
        except ApiError as error:
            return problems + [f"the {ENVIRONMENT} environment's tag rules can't be read: {error}"]
        rules = listed.get("branch_policies") or []
        branches = sorted(rule.get("name", "?") for rule in rules if rule.get("type") != "tag")
        if branches:
            problems.append(
                f"the {ENVIRONMENT} environment also deploys from branches: {', '.join(branches)}"
            )
        if not any(
            rule.get("type") == "tag" and fnmatch.fnmatchcase(tag, rule.get("name", ""))
            for rule in rules
        ):
            problems.append(f"the {ENVIRONMENT} environment doesn't allow the tag {tag}")
    return problems


def ruleset_problems(github, tag):
    ref = f"refs/tags/{tag}"
    covered = set()
    try:
        for summary in github.paginate("/rulesets?includes_parents=true"):
            if summary.get("target") != "tag" or summary.get("enforcement") != "active":
                continue
            ruleset = github.json("GET", f"/rulesets/{summary['id']}")
            names = (ruleset.get("conditions") or {}).get("ref_name") or {}
            includes = [ref_matches(p, ref) for p in names.get("include") or []]
            excludes = [ref_matches(p, ref) for p in names.get("exclude") or []]
            if any(result is True for result in includes) and not any(
                result is not False for result in excludes
            ):
                covered.update(rule.get("type") for rule in ruleset.get("rules") or [])
    except ApiError as error:
        return [f"the tag rulesets can't be read: {error}"]
    missing = [rule for rule in TAG_RULES if rule not in covered]
    if missing:
        return [f"no active tag ruleset restricts {' or '.join(missing)} for {tag}"]
    return []


def immutability_problems(github, workflow_token):
    """Problems and notes about release immutability, which only admin access can read.

    GitHub answers 404 both when the setting is off and when the token can't see it. With
    workflow_token, a refusal (401, 403 or 404) is a note; a setting read as off, and any
    other failure, is a problem either way.
    """
    try:
        setting = github.json("GET", "/immutable-releases")
    except ApiError as error:
        if workflow_token and error.status in (401, 403, 404):
            return [], [
                "this token can't read release immutability, which needs admin access; the "
                "owner's preflight in tool/release_tag.sh checked it before tagging"
            ]
        state = "is off or can't be read" if error.status == 404 else "can't be read"
        return [
            f"release immutability {state}: {error}. Reading it needs a token with admin "
            f"access, such as `gh auth token`; the setting is under {IMMUTABILITY_SETTING}"
        ], []
    except ValueError as error:
        return [f"release immutability can't be read: the response isn't JSON: {error}"], []
    enabled = setting.get("enabled") if isinstance(setting, dict) else None
    if enabled is True:
        return [], []
    if enabled is False:
        return [f"release immutability is off: turn it on under {IMMUTABILITY_SETTING}"], []
    return ["release immutability can't be read: the response doesn't say if it is enabled"], []


def command_protections(args):
    try:
        problems, notes = protections(GitHub(), args.tag, args.workflow_token)
    except ApiError as error:
        problems, notes = [str(error)], []
    if problems:
        for problem in problems:
            print(f"FAIL  {problem}")
        for note in notes:
            print(f"NOTE  {note}")
        print("\nRelease protections are missing, so nothing is signed or published.")
        return 1
    print(f"ok    the {ENVIRONMENT} environment allows only release tags")
    print(f"ok    active tag rulesets restrict creating, updating and deleting {args.tag}")
    if not notes:
        print("ok    published releases are immutable")
    for note in notes:
        print(f"NOTE  {note}")
    print(
        "NOTE  verify the ruleset bypass lists in GitHub UI; this read-only check cannot "
        "confirm them"
    )
    return 0


BOT = "github-actions[bot]"
SIGNATURE = re.compile(r"\n?-----BEGIN (PGP|SSH) SIGNATURE-----.*\Z", re.DOTALL)


class PublishError(Exception):
    """Publication stopped before the release became public."""


class PromotionError(Exception):
    """Promotion was attempted, but its final state could not be confirmed safely."""

    def __init__(self, message, outcome):
        super().__init__(message)
        self.outcome = outcome


def sha256_of(path):
    digest = hashlib.sha256()
    with open(path, "rb") as file:
        for block in iter(lambda: file.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def verify_assets(folder, apk, digest):
    """Returns the pair's paths once the artifact holds exactly the checked pair."""
    if not re.fullmatch(r"[0-9a-f]{64}", digest or ""):
        raise PublishError("the signing job's digest is missing or malformed")
    expected = {apk, f"{apk}.sha256"}
    try:
        found = set(os.listdir(folder))
    except OSError:
        found = set()
    if found != expected:
        problems = []
        if expected - found:
            problems.append(f"missing {', '.join(sorted(expected - found))}")
        if found - expected:
            problems.append(f"unexpected {', '.join(sorted(found - expected))}")
        raise PublishError(f"the release artifact is incomplete: {'; '.join(problems)}")
    apk_path = os.path.join(folder, apk)
    checksum_path = f"{apk_path}.sha256"
    actual = sha256_of(apk_path)
    if actual != digest:
        raise PublishError(
            f"{apk} doesn't match the signing job's digest: {actual}, expected {digest}"
        )
    with open(checksum_path, "rb") as file:
        if file.read() != f"{digest}  {apk}\n".encode():
            raise PublishError(f"{apk}.sha256 doesn't match the APK")
    return apk_path, checksum_path


def remote_tag(github, tag):
    """The commit the tag points to on GitHub now, and an annotated tag's message."""
    target = github.json("GET", f"/git/ref/tags/{urllib.parse.quote(tag)}").get("object") or {}
    message = None
    for _ in range(5):
        if target.get("type") == "commit":
            return target.get("sha"), message
        if target.get("type") != "tag":
            break
        annotated = github.json("GET", f"/git/tags/{target.get('sha')}")
        if message is None:
            message = annotated.get("message") or ""
        target = annotated.get("object") or {}
    raise PublishError(f"tag {tag} doesn't resolve to a commit on GitHub")


def expect_tag(github, tag, commit):
    actual, message = remote_tag(github, tag)
    if actual != commit:
        raise PublishError(f"tag {tag} moved: it points to {actual}, not the verified {commit}")
    return message


def refresh_main():
    """Refresh the authoritative main snapshot before final release eligibility."""
    try:
        git("fetch", "--no-tags", "origin", "+refs/heads/main:refs/remotes/origin/main")
    except subprocess.CalledProcessError:
        raise Ineligible("current origin/main can't be refreshed") from None


def reconcile_promotion(
    github, release_id, tag, cause, *, latest_checked=False, latest=None, latest_error=None
):
    """Read-only reconciliation after promotion; returns only when latest is confirmed."""
    try:
        release = github.json("GET", f"/releases/{release_id}")
    except (ApiError, ValueError) as error:
        release = None
        release_error = str(error)
    else:
        release_error = None
        if not isinstance(release, dict) or release.get("id") != release_id:
            release = None
            release_error = "the release lookup returned an unexpected response"

    if not latest_checked:
        try:
            latest = github.json("GET", "/releases/latest")
        except (ApiError, ValueError) as error:
            latest_error = str(error)
        else:
            latest_error = None

    latest_is_stable = (
        isinstance(latest, dict)
        and latest.get("id") is not None
        and latest.get("draft") is False
        and latest.get("prerelease") is False
    )
    release_is_stable = (
        release is not None
        and release.get("draft") is False
        and release.get("prerelease") is False
    )
    if latest_is_stable and latest.get("id") == release_id:
        if release is None or release_is_stable:
            return release or latest
        raise PromotionError(
            f"{tag} publication status is unknown: latest and the specific release disagree; "
            f"{cause}",
            "unknown",
        )

    if release is not None and release.get("draft") is False:
        if latest_is_stable and latest.get("id") != release_id:
            raise PromotionError(
                f"{tag} is published but is not the latest stable release "
                f"(latest release ID {latest.get('id')}); {cause}",
                "published-not-latest",
            )
        raise PromotionError(
            f"{tag} is published, but latest verification failed: "
            f"{latest_error or 'the latest stable release was not confirmed'}; {cause}",
            "published-latest-unknown",
        )

    if release is not None and release.get("draft") is True:
        raise PromotionError(
            f"{tag} was not published; its release is still a draft after the promotion "
            f"attempt: {cause}",
            "not-published",
        )

    detail = (
        "the specific release could not be confirmed "
        f"({release_error or 'unknown response'})"
    )
    if latest_error:
        detail += f" and latest could not be read ({latest_error})"
    elif isinstance(latest, dict):
        detail += f"; latest is release ID {latest.get('id', 'unknown')}"
    raise PromotionError(
        f"{tag} publication status is unknown: {detail}; {cause}",
        "unknown",
    )


def tag_notes(message):
    """An annotated tag's reviewed notes, or None when it has nothing beyond a title."""
    text = SIGNATURE.sub("", message or "").strip()
    title, _, body = text.partition("\n\n")
    return f"{text}\n" if title and body.strip() else None


def release_notes(github, tag, message):
    notes = tag_notes(message)
    if notes is None:
        generated = github.json("POST", "/releases/generate-notes", {"tag_name": tag}) or {}
        notes = generated.get("body") or ""
    if not notes.strip():
        raise PublishError("the release notes are empty")
    return notes


def upload(github, release, path, name, content_type):
    url = re.sub(r"\{[^}]*\}$", "", release.get("upload_url") or "")
    with open(path, "rb") as file:
        data = file.read()
    try:
        github.request(
            "POST",
            f"{url}?name={urllib.parse.quote(name)}",
            data=data,
            content_type=content_type,
            timeout=900,
        )
    except ApiError as error:
        raise PublishError(f"the upload of {name} was interrupted: {error}") from None


def stage_and_publish(
    github, tag, outputs, digest, folder, log, main="origin/main", baseline=RUNTIME_BASELINE
):
    """Stages a verified draft, then promotes it. Returns the published release."""
    commit, version, apk = outputs["commit"], outputs["version"], outputs["apk"]
    checksum = f"{apk}.sha256"
    apk_path, checksum_path = verify_assets(folder, apk, digest)
    log(f"ok    the artifact holds only {apk} and {checksum}, matching the signing digest")
    message = expect_tag(github, tag, commit)
    log(f"ok    {tag} still points to {commit} on GitHub")
    notes = release_notes(github, tag, message)
    log("ok    release notes " + ("from the tag message" if tag_notes(message) else "generated"))

    existing = [r for r in github.paginate("/releases") if r.get("tag_name") == tag]
    if any(not release.get("draft") for release in existing):
        raise AlreadyPublished(f"{tag} is already published; published releases never change")
    if len(existing) > 1:
        raise PublishError(f"{tag} has {len(existing)} drafts: delete them and re-run")
    name = f"Pawisdom {version}"
    if existing:
        draft = existing[0]
        author = (draft.get("author") or {}).get("login")
        if author != BOT:
            raise PublishError(
                f"the draft for {tag} was created by {author or 'someone else'}, not this "
                "workflow: inspect it, delete it and re-run"
            )
        unexpected = sorted(
            asset.get("name", "?")
            for asset in draft.get("assets") or []
            if asset.get("name") not in (apk, checksum)
        )
        if unexpected:
            raise PublishError(
                f"the draft for {tag} has unexpected assets ({', '.join(unexpected)}): "
                "inspect it, delete it and re-run"
            )
        # Unpublished leftovers of an earlier attempt: replaced by the verified pair.
        for asset in draft.get("assets") or []:
            github.request("DELETE", f"/releases/assets/{asset['id']}")
            log(f"ok    removed the earlier draft's {asset['name']} ({asset.get('state')})")
        draft = github.json(
            "PATCH",
            f"/releases/{draft['id']}",
            {"name": name, "body": notes, "draft": True, "prerelease": False},
        )
        log(f"ok    resumed the draft for {tag}")
    else:
        draft = github.json(
            "POST",
            "/releases",
            {"tag_name": tag, "name": name, "body": notes, "draft": True, "prerelease": False},
        )
        log(f"ok    created a draft for {tag}")

    upload(github, draft, apk_path, apk, "application/vnd.android.package-archive")
    upload(github, draft, checksum_path, checksum, "text/plain")

    # Verify what GitHub holds, not what was sent.
    draft = github.json("GET", f"/releases/{draft['id']}")
    if not draft.get("draft") or draft.get("tag_name") != tag:
        raise PublishError(f"the draft for {tag} changed during staging")
    assets = {asset.get("name"): asset for asset in draft.get("assets") or []}
    if set(assets) != {apk, checksum}:
        raise PublishError(f"the draft holds {', '.join(sorted(assets)) or 'nothing'}, not the pair")
    expected = {apk: digest, checksum: sha256_of(checksum_path)}
    for asset_name, asset in assets.items():
        if asset.get("state") != "uploaded":
            raise PublishError(f"{asset_name} is {asset.get('state')} on GitHub: its upload didn't finish")
        if asset.get("digest") and asset["digest"] != f"sha256:{expected[asset_name]}":
            raise PublishError(f"GitHub reports {asset_name} with another digest: {asset['digest']}")
        _, _, payload = github.request(
            "GET",
            f"/releases/assets/{asset['id']}",
            accept="application/octet-stream",
            timeout=900,
        )
        if hashlib.sha256(payload).hexdigest() != expected[asset_name]:
            raise PublishError(f"the uploaded {asset_name} doesn't match what was verified")
    log("ok    the draft holds both assets, downloaded and matching")

    refresh_main()
    check(
        tag,
        load_releases(None),
        expect_commit=commit,
        main=main,
        baseline=baseline,
    )
    log(f"ok    {tag} remains eligible against current main and published releases")
    expect_tag(github, tag, commit)
    try:
        published = github.json(
            "PATCH",
            f"/releases/{draft['id']}",
            {"draft": False, "prerelease": False, "make_latest": "true"},
        )
    except (ApiError, ValueError) as error:
        published = reconcile_promotion(
            github, draft["id"], tag, f"the promotion response failed: {error}"
        )
        log(
            f"ok    {tag} is the latest stable release, confirmed after a lost promotion response"
        )
        return published
    if (
        not isinstance(published, dict)
        or published.get("id") != draft["id"]
        or published.get("draft") is not False
        or published.get("prerelease") is not False
    ):
        published = reconcile_promotion(
            github,
            draft["id"],
            tag,
            "the promotion response did not confirm a stable release",
        )
        log(f"ok    {tag} is the latest stable release, confirmed by reconciliation")
        return published
    try:
        latest = github.json("GET", "/releases/latest")
    except (ApiError, ValueError) as error:
        return reconcile_promotion(
            github,
            draft["id"],
            tag,
            "the latest-release lookup failed",
            latest_checked=True,
            latest_error=str(error),
        )
    if (
        not isinstance(latest, dict)
        or latest.get("id") != draft["id"]
        or latest.get("draft") is not False
        or latest.get("prerelease") is not False
    ):
        published = reconcile_promotion(
            github,
            draft["id"],
            tag,
            "latest-release verification returned a different release",
            latest_checked=True,
            latest=latest,
        )
        log(f"ok    {tag} is the latest stable release, confirmed by reconciliation")
        return published
    log(f"ok    {tag} is the latest stable release")
    return published


def command_publish(args):
    try:
        github = GitHub()
        outputs = check(
            args.tag,
            load_releases(None),
            expect_commit=args.commit,
            main=args.main,
            baseline=args.runtime_baseline,
        )
        print(f"ok    {args.tag} is still eligible: {outputs['apk']}")
        release = stage_and_publish(
            github,
            args.tag,
            outputs,
            args.digest,
            args.assets,
            print,
            main=args.main,
            baseline=args.runtime_baseline,
        )
    except AlreadyPublished as problem:
        print(f"FAIL  {problem}")
        print(f"\n{args.tag} is already published; published releases are never changed.")
        return 1
    except PromotionError as problem:
        print(f"FAIL  {problem}")
        if problem.outcome == "unknown":
            print(
                f"\nPublication status for {args.tag} is unknown. Check the existing release "
                "in GitHub before retrying."
            )
        elif problem.outcome == "published-latest-unknown":
            print(
                f"\n{args.tag} was published, but latest verification failed. Do not retry; "
                "check the existing release and latest release in GitHub."
            )
        elif problem.outcome == "published-not-latest":
            print(
                f"\n{args.tag} was published but is not latest. Do not retry; inspect the "
                "existing release and latest release in GitHub."
            )
        else:
            print(f"\n{args.tag} was not published; the existing release remains a draft.")
        return 1
    except (Ineligible, PublishError, ApiError) as problem:
        print(f"FAIL  {problem}")
        print(f"\n{args.tag} was not published. A draft stays unpublished; see docs/release.md.")
        return 1
    print(f"\n{args.tag} is published: {release.get('html_url') or release.get('id')}")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(prog="tool/release.py", description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)

    check_parser = commands.add_parser("check", help="decide whether a tag may be released")
    check_parser.add_argument("--tag", required=True)
    check_parser.add_argument("--expect-commit", help="the commit the tag must point to")
    check_parser.add_argument("--releases", help="a JSON file of release objects, instead of the API")
    check_parser.add_argument("--main", default="origin/main", help="the main ref (origin/main)")
    check_parser.add_argument("--runtime-baseline", default=RUNTIME_BASELINE, help=argparse.SUPPRESS)
    check_parser.add_argument("--output", help="append key=value outputs here, e.g. $GITHUB_OUTPUT")
    check_parser.set_defaults(run=command_check)

    next_parser = commands.add_parser("next", help="work out the next version and code")
    next_parser.add_argument("--bump", required=True, choices=BUMPS)
    next_parser.add_argument("--releases", help="a JSON file of release objects, instead of the API")
    next_parser.add_argument("--main", default="origin/main", help="the main ref (origin/main)")
    next_parser.add_argument("--output", help="append key=value outputs here")
    next_parser.set_defaults(run=command_next)

    protections_parser = commands.add_parser(
        "protections", help="verify the release environment, tag rulesets and immutability"
    )
    protections_parser.add_argument("--tag", required=True)
    protections_parser.add_argument(
        "--workflow-token",
        action="store_true",
        help="note, instead of failing, when the token isn't allowed to read release immutability",
    )
    protections_parser.set_defaults(run=command_protections)

    publish_parser = commands.add_parser("publish", help="stage, verify and publish a release")
    publish_parser.add_argument("--tag", required=True)
    publish_parser.add_argument("--commit", required=True, help="the commit eligibility verified")
    publish_parser.add_argument("--digest", required=True, help="the signing job's APK SHA-256")
    publish_parser.add_argument("--assets", required=True, help="the folder holding the pair")
    publish_parser.add_argument("--main", default="origin/main", help="the main ref (origin/main)")
    publish_parser.add_argument("--runtime-baseline", default=RUNTIME_BASELINE, help=argparse.SUPPRESS)
    publish_parser.set_defaults(run=command_publish)

    args = parser.parse_args(argv)
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
