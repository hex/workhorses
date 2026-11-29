#!/bin/bash
# ABOUTME: Checks the pre-push hook in .githooks: it refuses a push carrying a commit whose author or committer is not hex's noreply address.
# ABOUTME: Usage: tests/authors-check.sh; works in a throwaway repository with a bare remote; exits 1 on the first wrong answer.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
hook=$here/../.githooks/pre-push
scratch=$(mktemp -d "${TMPDIR:-/tmp}/authors-check.XXXX")
trap 'rm -rf "$scratch"' EXIT
fail() { echo "FAIL $*" >&2; exit 1; }

zero=0000000000000000000000000000000000000000
git init -q --bare "$scratch/remote.git"
git init -q -b main "$scratch/repo"
cd "$scratch/repo"
git remote add origin "$scratch/remote.git"
hex=(-c user.name=hex -c user.email=hex@users.noreply.github.com)
# Makes an empty commit with subject $1, as hex, or with the author's address $2 and the committer's $3.
commit() {
  if [ $# = 1 ]; then git "${hex[@]}" commit -q --allow-empty -m "$1"
  else GIT_COMMITTER_NAME=someone GIT_COMMITTER_EMAIL=$3 git "${hex[@]}" commit -q --allow-empty --author="someone <$2>" -m "$1"; fi
}
# An old commit by someone else is already on the remote: a push of later commits does not name it.
commit "old work" ann@example.com ann@example.com
git push -q origin main
base=$(git rev-parse HEAD)

# Runs the hook for one ref line and compares its stderr and exit code.
expect_hook() {
  local label=$1 want=$2 want_code=$3 line=$4 out code=0
  out=$(printf '%s\n' "$line" | "$hook" origin "$scratch/remote.git" 2>&1) || code=$?
  [ "$code" = "$want_code" ] && [ "$out" = "$want" ] || fail "$label: wanted exit $want_code and '$want', got exit $code and '$out'"
  echo "ok   $label"
}

commit "by hex"
expect_hook "a push of commits by hex goes ahead" "" 0 "refs/heads/main $(git rev-parse HEAD) refs/heads/main $base"

commit "by codex" alex@work.example alex@work.example
commit "committed by codex" hex@users.noreply.github.com alex@work.example
head=$(git rev-parse HEAD)
want="pre-push: refusing to push commits that hex <hex@users.noreply.github.com> did not both author and commit:
  $(git rev-parse --short HEAD~1) author alex@work.example, committer alex@work.example: by codex
  $(git rev-parse --short HEAD) author hex@users.noreply.github.com, committer alex@work.example: committed by codex
Re-author each, for the last commit: git -c user.name=hex -c user.email=hex@users.noreply.github.com commit --amend --no-edit --reset-author"
expect_hook "a push of a commit another author made, or another committer committed, is refused, naming each" "$want" 1 \
  "refs/heads/main $head refs/heads/main $base"
expect_hook "a new branch or tag is checked against what the remote has, not its whole history" "$want" 1 \
  "refs/tags/v1 $head refs/tags/v1 $zero"
expect_hook "a deletion carries no commits and goes ahead" "" 0 "(delete) $zero refs/heads/old $base"

echo "all author checks passed"
