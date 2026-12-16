#!/usr/bin/env bash
#
# Starts a stable release: tags the tip of origin/main as v<pubspec.yaml version> and pushes
# only that tag, which runs .github/workflows/release.yml. See "Prepare a release" in
# docs/release.md.
#
#   tool/release_tag.sh --dry-run        # run every check; create and push nothing
#   tool/release_tag.sh                  # notes generated from the merged pull requests
#   tool/release_tag.sh -m "Pawisdom 0.2.0" -m "What changed, in a few lines."
#
# Before tagging it runs the workflow's own checks: tool/release.py protections, then
# tool/release.py check against the published releases. A failed check, or a dry run, leaves no
# tag behind. It never moves, replaces or deletes a tag that reached origin. Set the version in
# pubspec.yaml through a pull request first: tool/release.py next --bump minor prints it.
#
# The tag is the approval: once it is pushed, the workflow signs and publishes without pausing.
# GitHub access comes from GITHUB_REPOSITORY and GITHUB_TOKEN, or else from origin's URL and
# `gh auth token`.

set -euo pipefail

usage() { sed -n '3,10p' "$0" | sed 's/^# \{0,1\}//'; }

dry_run=false
messages=()
baseline=()
while (($#)); do
  case "$1" in
    --dry-run) dry_run=true; shift ;;
    -m | --message)
      if (($# < 2)); then echo "$1 needs a value" >&2; exit 2; fi
      messages+=(-m "$2"); shift 2 ;;
    # Fixture repositories have their own runtime connection revision.
    --runtime-baseline)
      if (($# < 2)); then echo "$1 needs a value" >&2; exit 2; fi
      baseline=(--runtime-baseline "$2"); shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

release_py="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/release.py"
cd "$(git rev-parse --show-toplevel)"

fail() {
  echo "FAIL  $*"
  echo
  echo "Nothing was tagged or pushed."
  exit 1
}

git fetch --quiet --tags origin main || fail "can't fetch main and its tags from origin"
commit="$(git rev-parse --verify --quiet 'origin/main^{commit}')" || fail "origin/main can't be resolved"
pubspec="$(git show "$commit:pubspec.yaml" 2>/dev/null)" || fail "main has no pubspec.yaml"
line="$(grep -E '^version:' <<<"$pubspec" | head -n 1 || true)"
if [[ ! "$line" =~ ^version:[[:space:]]*([^+[:space:]]+)\+([0-9]+) ]]; then
  fail "main's pubspec.yaml has no version with a build number, such as 0.2.0+6"
fi
version="${BASH_REMATCH[1]}"
code="${BASH_REMATCH[2]}"
tag="v$version"
if [[ ! "$tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  fail "main's version $version is not a plain MAJOR.MINOR.PATCH version"
fi
echo "Releasing $tag ($version+$code) from main at $commit"

next_hint="set the next version in pubspec.yaml: tool/release.py next --bump patch"
if existing="$(git rev-parse --verify --quiet "refs/tags/$tag^{commit}")"; then
  fail "tag $tag already exists at $existing, and tags are never moved or reused; $next_hint"
fi
status=0
git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1 || status=$?
case "$status" in
  0) fail "tag $tag already exists on origin, and tags are never moved or reused; $next_hint" ;;
  2) ;;
  *) fail "can't list origin's tags" ;;
esac

if [[ -z "${GITHUB_REPOSITORY:-}" ]]; then
  # Never print the URL: it can carry credentials.
  url="$(git remote get-url origin)"
  if [[ "$url" =~ github\.com[:/]+([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/?$ ]]; then
    GITHUB_REPOSITORY="${BASH_REMATCH[1]%.git}"
    export GITHUB_REPOSITORY
  else
    fail "can't tell the GitHub repository from origin's URL; set GITHUB_REPOSITORY=owner/name"
  fi
fi
# Only github.com gets the gh token; a custom GITHUB_API_URL needs its own GITHUB_TOKEN.
if [[ -z "${GITHUB_TOKEN:-}" && "${GITHUB_API_URL:-https://api.github.com}" == https://api.github.com ]] &&
  command -v gh >/dev/null 2>&1; then
  GITHUB_TOKEN="$(gh auth token 2>/dev/null || true)"
  export GITHUB_TOKEN
fi

python3 -I "$release_py" protections --tag "$tag" || { echo; echo "Nothing was tagged or pushed."; exit 1; }

if ((${#messages[@]} == 0)); then
  messages=(-m "Pawisdom $version")
fi
created=false
pushed=false
# A tag that didn't reach origin never stays behind, so a later run starts clean.
trap 'if $created && ! $pushed; then git tag -d "$tag" >/dev/null 2>&1 || true; fi' EXIT
git tag -a "${messages[@]}" "$tag" "$commit"
created=true

if ! python3 -I "$release_py" check --tag "$tag" --expect-commit "$commit" \
  ${baseline[@]+"${baseline[@]}"}; then
  echo
  echo "Nothing was pushed, and the local tag was removed."
  exit 1
fi

if $dry_run; then
  echo
  echo "Dry run: $tag is ready to release from $commit. Nothing was tagged or pushed."
  exit 0
fi

if ! git push --quiet --no-follow-tags origin "refs/tags/$tag:refs/tags/$tag"; then
  echo "FAIL  pushing $tag to origin failed"
  echo
  echo "The local tag was removed. If the tag reached origin anyway, the release is running:"
  echo "check Actions before trying again."
  exit 1
fi
pushed=true

echo "ok    pushed $tag; the release workflow signs and publishes it without pausing"
echo
echo "Follow it: gh run list --workflow release.yml --branch $tag"
echo "           https://github.com/$GITHUB_REPOSITORY/actions/workflows/release.yml"
