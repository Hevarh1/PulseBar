#!/usr/bin/env bash
# Publish a PulseBar release from the current origin/main.
#
#   ./scripts/release.sh 1.5.2
#
# Checks that main is clean and in sync, that the version is newer than the last
# release, and that the tests pass. Then it tags vX.Y.Z and pushes the tag, which
# starts .github/workflows/release.yml (build, sign, notarize, publish), and waits
# for that run to finish.
set -euo pipefail

die() { echo "release: $*" >&2; exit 1; }

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: $0 X.Y.Z (got '${VERSION}')"
TAG="v$VERSION"

cd "$(git rev-parse --show-toplevel)"
command -v gh >/dev/null || die "the GitHub CLI (gh) is required"

[[ "$(git branch --show-current)" == "main" ]] || die "switch to main first"
[[ -z "$(git status --porcelain)" ]] || die "working tree has uncommitted changes"

git fetch --quiet --tags origin main
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || die "local main differs from origin/main; pull or push first"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "$TAG already exists"

LAST_TAG="$(git tag --list 'v[0-9]*' --sort=-v:refname | head -n1)"
if [[ -n "$LAST_TAG" ]]; then
  NEWEST="$(printf '%s\n%s\n' "${LAST_TAG#v}" "$VERSION" | sort -V | tail -n1)"
  [[ "$NEWEST" == "$VERSION" && "$VERSION" != "${LAST_TAG#v}" ]] || die "$VERSION is not newer than $LAST_TAG"
  echo "Changes since $LAST_TAG:"
  git log --no-merges --pretty=format:'  - %s' "$LAST_TAG..HEAD"
  echo
  [[ -n "$(git log --no-merges --oneline "$LAST_TAG..HEAD")" ]] || die "nothing to release since $LAST_TAG"
fi

echo "Running tests…"
swift test >/dev/null || die "tests failed; fix them before releasing"

git tag -a "$TAG" -m "PulseBar $VERSION"
git push --quiet origin "$TAG"
echo "Pushed $TAG. Waiting for the Release workflow to start…"

RUN_ID=""
for _ in $(seq 1 30); do
  RUN_ID="$(gh run list --workflow release.yml --event push --branch "$TAG" --limit 1 --json databaseId --jq '.[0].databaseId // empty')"
  [[ -n "$RUN_ID" ]] && break
  sleep 2
done
[[ -n "$RUN_ID" ]] || die "the Release workflow didn't start; check the Actions tab"

gh run watch "$RUN_ID" --exit-status --interval 15 || die "the Release workflow failed: $(gh run view "$RUN_ID" --json url --jq .url)"
echo "Published: $(gh release view "$TAG" --json url --jq .url)"
