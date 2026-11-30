#!/bin/bash
# ABOUTME: Checks that scripts/publish.sh refuses a tag that brings changes CI has not tested on origin's main, before it pushes anything.
# ABOUTME: Usage: tests/publish-check.sh; works offline in a throwaway repository whose bare remote refuses every push; exits 1 on the first wrong answer.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/publish-check.XXXX")
trap 'rm -rf "$scratch"' EXIT
fail() { echo "FAIL $*" >&2; exit 1; }

git init -q --bare "$scratch/remote.git"
git init -q -b main "$scratch/repo"
cd "$scratch/repo"
git remote add origin "$scratch/remote.git"
mkdir -p scripts/lib .githooks bin docs .claude-plugin
cp "$here/../scripts/publish.sh" scripts/
cp "$here/../scripts/lib/"*.sh scripts/lib/
cp "$here/../.githooks/pre-push" .githooks/
echo one >bin/wh
echo one >CHANGELOG.md
echo '{}' >docs/package.json
echo '{}' >.claude-plugin/plugin.json
hex=(-c user.name=hex -c user.email=hex@users.noreply.github.com)
git add -A
git "${hex[@]}" commit -q -m "tested on main"
git push -q --no-verify origin main
# Nothing the check runs may reach a remote: had publish.sh got past its refusal, its push would fail here
# before any GitHub release or install refresh.
printf '#!/bin/sh\necho "publish-check: this remote refuses every push" >&2\nexit 1\n' >"$scratch/remote.git/hooks/pre-receive"
chmod +x "$scratch/remote.git/hooks/pre-receive"

# Commits $2's changes as hex, tags the commit $1, runs publish.sh for it and compares its stderr and exit code.
expect_publish() {
  local label=$1 tag=$2 want=$3 out code=0
  git add -A
  git "${hex[@]}" commit -q -m "release $tag"
  git tag "$tag"
  out=$("$BASH" scripts/publish.sh "$tag" 2>&1 >/dev/null) || code=$?
  [ "$code" = 1 ] && [ "$out" = "$want" ] || fail "$label: wanted exit 1 and '$want', got exit $code and '$out'"
  echo "ok   $label"
}

echo two >bin/wh
echo two >CHANGELOG.md
expect_publish "a tag that changes code origin's main lacks is refused, naming the files" v2099.1.1 \
"publish.sh: CI has not tested these changes, which origin's main lacks:
  bin/wh
Push them to main and let CI's tests pass before releasing them (RELEASING.md, step 1)."

echo '{"version": "2099.1.2"}' >docs/package.json
echo '{"version": "2099.1.2"}' >.claude-plugin/plugin.json
git mv bin/wh bin/workhorse
expect_publish "a manifest's name elsewhere and a renamed file are changes CI has not tested; a manifest is not" v2099.1.2 \
"publish.sh: CI has not tested these changes, which origin's main lacks:
  bin/wh
  bin/workhorse
  docs/package.json
Push them to main and let CI's tests pass before releasing them (RELEASING.md, step 1)."

git reset -q --hard v2099.1.1~1
git tag -d v2099.1.1 v2099.1.2 >/dev/null
echo '{"version": "2099.1.3", "hooks": "./hooks/other.json"}' >.claude-plugin/plugin.json
expect_publish "a manifest that changes more than its version is a change CI has not tested" v2099.1.3 \
"publish.sh: CI has not tested these changes, which origin's main lacks:
  .claude-plugin/plugin.json
Push them to main and let CI's tests pass before releasing them (RELEASING.md, step 1)."

git reset -q --hard v2099.1.3~1
git tag -d v2099.1.3 >/dev/null
rm .claude-plugin/plugin.json
ln -s ../bin/wh .claude-plugin/plugin.json
expect_publish "a manifest that becomes a link is a change CI has not tested" v2099.1.4 \
"publish.sh: CI has not tested these changes, which origin's main lacks:
  .claude-plugin/plugin.json
Push them to main and let CI's tests pass before releasing them (RELEASING.md, step 1)."

[ -z "$(git ls-remote --tags origin)" ] || fail "a tag reached the remote"
echo "all publish checks passed"
