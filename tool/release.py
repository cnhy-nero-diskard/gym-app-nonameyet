#!/usr/bin/env python3
"""Decides whether a tag may become a stable Pawisdom release. See docs/release.md.

  check   A tag is eligible when it is a canonical vMAJOR.MINOR.PATCH tag whose commit is on
          main and includes the runtime Firebase connection, and when the commit's
          pubspec.yaml build number is above every published release's code and the personal
          high-water mark on main. Its version must also be above every published version.
          Anything that can't be verified, such as a shallow clone, a missing mark or an
          unreadable release history, makes the tag ineligible.

Run it from the repository root with full history, as the release workflow does:

  python3 -I tool/release.py check --tag v0.2.0 [--expect-commit <sha>] [--output <file>]

Published releases come from the GitHub API (GITHUB_API_URL, GITHUB_REPOSITORY and, if set,
GITHUB_TOKEN), or from a JSON file of release objects given with --releases.
"""

import argparse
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


class ApiError(Exception):
    pass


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
            raise Ineligible(f"{published_tag} is already published; published releases never change")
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


class GitHub:
    """A minimal GitHub REST client. The token is sent only to the API's own URLs."""

    def __init__(self, api=None, repo=None, token=None):
        self.api = (api or os.environ.get("GITHUB_API_URL") or "https://api.github.com").rstrip("/")
        self.repo = repo or os.environ.get("GITHUB_REPOSITORY", "")
        self.token = os.environ.get("GITHUB_TOKEN", "") if token is None else token
        url = urllib.parse.urlsplit(self.api)
        if url.scheme != "https" and not (
            url.scheme == "http" and url.hostname in ("127.0.0.1", "localhost")
        ):
            raise ApiError(f"refusing a non-HTTPS GitHub API URL: {self.api}")
        if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", self.repo):
            raise ApiError("GITHUB_REPOSITORY must name the repository as owner/name")

    def request(self, method, url, body=None, data=None, content_type=None, accept=None, timeout=60):
        if not url.startswith(("http://", "https://")):
            url = f"{self.api}/repos/{self.repo}{url}"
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
            detail = error.read()[:300].decode(errors="replace")
            raise ApiError(f"{method} {url} returned {error.code}: {detail}") from None
        except (urllib.error.URLError, OSError) as error:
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

    args = parser.parse_args(argv)
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
