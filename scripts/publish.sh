#!/bin/bash
# ABOUTME: Publishes the release scripts/release.sh tagged once CI's tests passed on what it adds to: pushes main and the tag, creates the GitHub release, refreshes each agent's install.
# ABOUTME: Usage: scripts/publish.sh <tag> [<notes.md>]; with no notes file it prints the command that creates the GitHub release.
set -euo pipefail

repo=hex/workhorses
usage() { echo "usage: scripts/publish.sh <tag, such as v2026.11.18> [<release notes, a Markdown file>]" >&2; exit 2; }
die() { echo "publish.sh: $*" >&2; exit 1; }
[ $# -ge 1 ] && [ $# -le 2 ] && [[ $1 =~ ^v[0-9]{4}\.[0-9]{1,2}\.[0-9]+$ ]] || usage
tag=$1 notes=${2:-}
# cd prints the folder it found through an exported CDPATH, which would land in the paths read below.
unset CDPATH
if [ -n "$notes" ]; then
  [ -f "$notes" ] || die "no notes file at $notes"
  # The path is read from the folder publish.sh was started in, before it moves to the repository.
  notes=$(cd "$(dirname "$notes")" && pwd -P)/$(basename "$notes")
fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."

[ "$(git branch --show-current)" = main ] || die "publish from main; this checkout is on $(git branch --show-current)"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null || die "no tag $tag; scripts/release.sh makes it"
[ "$(git rev-parse "$tag^{commit}")" = "$(git rev-parse HEAD)" ] || die "$tag is not main's last commit"
# Antigravity installs from this checkout, so its tracked files must be the release's. Untracked files
# are not checked.
[ -z "$(git status --porcelain --untracked-files=no)" ] || die "the checkout has uncommitted changes to tracked files; commit or stash them first"
git fetch -q origin main
git merge-base --is-ancestor origin/main main ||
  die "origin's main has commits this main lacks; bring them in and tag again before publishing"

# CI tests what reaches origin's main, so the release may add to it only its CHANGELOG entry and its
# version bump: everything else must have passed CI there first (RELEASING.md, step 1). A manifest also
# holds hook commands and entry points, so only a change to its version passes.
# shellcheck source=lib/release-files.sh
. scripts/lib/release-files.sh
untested_pathspec=(.)
for file in CHANGELOG.md "${release_manifests[@]}"; do untested_pathspec+=(":(exclude,literal)$file"); done
untested=$(git diff --name-only --no-renames origin/main "$tag" -- "${untested_pathspec[@]}")
# True when manifest $1 is a plain file at origin's main and at the tag, and the same JSON there but for its version.
version_only() {
  [ "$(git ls-tree origin/main -- "$1" | cut -c1-6)" = 100644 ] && [ "$(git ls-tree "$tag" -- "$1" | cut -c1-6)" = 100644 ] &&
    [ "$(git show "origin/main:$1" | jq -S 'del(.version)')" = "$(git show "$tag:$1" | jq -S 'del(.version)')" ]
}
while IFS= read -r manifest; do
  version_only "$manifest" || untested+=${untested:+$'\n'}$manifest
done < <(git diff --name-only --no-renames origin/main "$tag" -- "${release_manifests[@]/#/:(literal)}")
[ -z "$untested" ] || die "CI has not tested these changes, which origin's main lacks:
  ${untested//$'\n'/$'\n'  }
Push them to main and let CI's tests pass before releasing them (RELEASING.md, step 1)."
tested=$(git rev-parse origin/main)
# The newest run of the tests workflow that a push of that commit to main started, as id|status|conclusion|url.
run=$(gh run list -R "$repo" --workflow tests.yml --event push --commit "$tested" --limit 1 \
  --json databaseId,status,conclusion,url --jq '.[] | "\(.databaseId)|\(.status)|\(.conclusion)|\(.url)"')
[ -n "$run" ] || die "CI has no tests run for origin's main ($tested); a push's run can take a minute to appear"
IFS='|' read -r run_id run_status run_conclusion run_url <<<"$run"
if [ "$run_status" != completed ]; then
  echo "Waiting for CI's tests on origin's main: $run_url"
  # Its exit code only repeats the conclusion, which is read next.
  gh run watch "$run_id" -R "$repo" --exit-status >/dev/null 2>&1 || true
  run_conclusion=$(gh run view "$run_id" -R "$repo" --json conclusion --jq .conclusion)
fi
[ "$run_conclusion" = success ] || die "CI's tests on origin's main ended ${run_conclusion:-unfinished}: $run_url
Fix main, or rerun a job that failed by chance: gh run rerun $run_id -R $repo --failed"
echo "CI's tests passed on origin's main: $run_url"

# The pre-push hook refuses commits that hex did not both author and commit. core.hooksPath may not
# point at it in this clone, so it runs here too, before anything leaves this machine.
zero=0000000000000000000000000000000000000000
printf 'refs/heads/main %s refs/heads/main %s\nrefs/tags/%s %s refs/tags/%s %s\n' \
  "$(git rev-parse main)" "$(git rev-parse origin/main)" "$tag" "$(git rev-parse "$tag")" "$tag" "$zero" |
  .githooks/pre-push origin "$(git remote get-url origin)"

# Atomic: either both refs land or neither does, so the tag never goes out without its main.
git push --atomic origin main "$tag"
# A push that timed out may still have landed, and one that said it landed is read back either way.
remote=$(git ls-remote origin refs/heads/main "refs/tags/$tag")
[ "$(awk '$2 == "refs/heads/main" { print $1 }' <<<"$remote")" = "$(git rev-parse main)" ] ||
  die "origin's main is not this main after the push: $remote"
[ "$(awk -v ref="refs/tags/$tag" '$2 == ref { print $1 }' <<<"$remote")" = "$(git rev-parse "$tag")" ] ||
  die "origin's $tag is not this $tag after the push: $remote"
echo "Pushed main and $tag to origin; ls-remote reads both back."

release_command=(gh release create "$tag" -R "$repo" --verify-tag --title "$tag" --notes-file "${notes:-<notes.md>}" --latest)
if [ -z "$notes" ]; then
  echo "No notes file given, so there is no GitHub release yet. Write the notes, then run:"
  echo "  ${release_command[*]}"
elif gh release view "$tag" -R "$repo" >/dev/null 2>&1; then
  echo "The GitHub release $tag already exists; it is left as it is."
else
  "${release_command[@]}"
  gh api "repos/$repo/releases/tags/$tag" | jq -j .body | cmp -s "$notes" - ||
    die "the GitHub release $tag holds other text than $notes"
  echo "Created the GitHub release $tag; its text reads back the same as $notes."
fi

# Each agent installs the plugin its own way, and none refreshes itself, so every one installed here is
# refreshed now that origin has the release. One that fails does not stop the rest.
failed=()
refresh() {
  local agent=$1 cli=$2
  shift 2
  if ! command -v "$cli" >/dev/null; then
    echo "== $agent: $cli is not installed here; skipped"
    return 0
  fi
  echo "== $agent"
  "$@" || failed+=("$agent")
}
claude_code() { claude plugin marketplace update hex-plugins && claude plugin update workhorses@hex-plugins; }
codex_cli() { codex plugin marketplace upgrade && codex plugin add workhorses@hex-plugins; }
pi_cli() { pi update git:github.com/hex/workhorses; }
# OpenCode refuses the targeted form, opencode plugin update github:hex/workhorses, as "not configured".
# The plain form updates every package plugin; on its first run after a release it can answer "No plugin
# updates available" and update only on the next (OpenCode 2.1.3 and 2.3.2). So it runs until opencode plugin
# list shows the release's commit for workhorses, at most three times.
opencode_cli() {
  local release installed="" attempt
  release=$(git rev-parse "$tag^{commit}")
  for attempt in 1 2 3; do
    opencode plugin update || return 1
    installed=$(opencode plugin list | awk '$1 == "workhorses" {print $2}')
    if [ -n "$installed" ] && [[ $release == "$installed"* ]]; then return 0; fi
  done
  echo "publish.sh: OpenCode lists workhorses at ${installed:-no version} after $attempt updates, not ${release:0:7}" >&2
  return 1
}
# Antigravity installs from this checkout, which is now at the release.
antigravity() { agy plugin uninstall workhorses && agy plugin install "$PWD"; }
# npx's -y does not answer the plugins CLI's own question; --yes does.
copilot_cli() { npx -y plugins add hex/workhorses --target github-copilot --yes; }
refresh "Claude Code" claude claude_code
refresh Codex codex codex_cli
refresh pi pi pi_cli
refresh OpenCode opencode opencode_cli
refresh Antigravity agy antigravity
refresh "GitHub Copilot CLI" copilot copilot_cli
[ ${#failed[@]} = 0 ] || die "the release is out, but refreshing these installs failed: ${failed[*]}"
echo "Published $tag."
