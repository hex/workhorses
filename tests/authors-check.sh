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
# Makes an empty commit with subject $1, as hex, or with the author $2 and the committer $3, each "name <address>".
commit() {
  if [ $# = 1 ]; then git "${hex[@]}" commit -q --allow-empty -m "$1"
  else GIT_COMMITTER_NAME=${3% <*} GIT_COMMITTER_EMAIL=$(sed 's/.*<//; s/>$//' <<<"$3") \
    git "${hex[@]}" commit -q --allow-empty --author="$2" -m "$1"; fi
}
# An old commit by someone else is already on the remote: a push of later commits does not name it.
commit "old work" "ann <ann@example.com>" "ann <ann@example.com>"
git push -q origin main
base=$(git rev-parse HEAD)

# Runs the hook for one ref line, pushed to the remote named $5 (origin by default; a URL when the push
# named one), and compares its stderr and exit code.
expect_hook() {
  local label=$1 want=$2 want_code=$3 line=$4 out code=0
  # Git gives the hook the remote's name and its URL, or a URL pushed to twice.
  local name=${5:-origin} url=${5:-$scratch/remote.git}
  out=$(printf '%s\n' "$line" | "$hook" "$name" "$url" 2>&1) || code=$?
  [ "$code" = "$want_code" ] && [ "$out" = "$want" ] || fail "$label: wanted exit $want_code and '$want', got exit $code and '$out'"
  echo "ok   $label"
}

commit "by hex"
expect_hook "a push of commits by hex goes ahead" "" 0 "refs/heads/main $(git rev-parse HEAD) refs/heads/main $base"

commit "by codex" "jane <jane.roe@example.com>" "jane <jane.roe@example.com>"
commit "committed by codex" "hex <hex@users.noreply.github.com>" "jane <jane.roe@example.com>"
commit "hex's address under another name" "Jane Roe <hex@users.noreply.github.com>" "Jane Roe <hex@users.noreply.github.com>"
head=$(git rev-parse HEAD)
want="pre-push: refusing to push commits that hex <hex@users.noreply.github.com> did not both author and commit:
  $(git rev-parse --short HEAD~2) author jane <jane.roe@example.com>, committer jane <jane.roe@example.com>: by codex
  $(git rev-parse --short HEAD~1) author hex <hex@users.noreply.github.com>, committer jane <jane.roe@example.com>: committed by codex
  $(git rev-parse --short HEAD) author Jane Roe <hex@users.noreply.github.com>, committer Jane Roe <hex@users.noreply.github.com>: hex's address under another name
Re-author each, for the last commit: git -c user.name=hex -c user.email=hex@users.noreply.github.com commit --amend --no-edit --reset-author"
expect_hook "a push of a commit another author made, another committer committed, or that carries another name, is refused, naming each" "$want" 1 \
  "refs/heads/main $head refs/heads/main $base"
expect_hook "a new branch or tag is checked against what the remote has, not its whole history" "$want" 1 \
  "refs/tags/v1 $head refs/tags/v1 $zero"
expect_hook "a new ref pushed to a remote's URL is checked against that remote's branches" "$want" 1 \
  "refs/heads/topic $head refs/heads/topic $zero" "$scratch/remote.git"
# Another remote's branch holding a commit is no reason to let it through to this one.
git init -q --bare "$scratch/fork.git"
git remote add fork "$scratch/fork.git"
git push -q --no-verify fork HEAD:refs/heads/theirs
git fetch -q fork
expect_hook "a new ref pushed to a URL no remote has is checked against its whole history" "pre-push: refusing to push commits that hex <hex@users.noreply.github.com> did not both author and commit:
  $(git rev-parse --short "$base") author ann <ann@example.com>, committer ann <ann@example.com>: old work
$(sed 1d <<<"$want")" 1 "refs/heads/topic $head refs/heads/topic $zero" "$scratch/elsewhere.git"
expect_hook "a new ref pushed to origin is not let through because another remote holds it" "$want" 1 \
  "refs/heads/topic $head refs/heads/topic $zero"
git -c user.name=jane -c user.email=jane.roe@example.com tag -a -m "jane's tag" v2 "$base"
expect_hook "an annotated tag that another tagger made is refused" "pre-push: refusing to push a tag that hex <hex@users.noreply.github.com> did not make:
  v2 tagger jane <jane.roe@example.com>
Re-author each, for the last commit: git -c user.name=hex -c user.email=hex@users.noreply.github.com commit --amend --no-edit --reset-author" 1 \
  "refs/tags/v2 $(git rev-parse v2) refs/tags/v2 $zero"
expect_hook "a deletion carries no commits and goes ahead" "" 0 "(delete) $zero refs/heads/old $base"

echo "all author checks passed"
