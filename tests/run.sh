#!/bin/bash
# ABOUTME: Runs every check that needs no workhorse: host choice, the wh hosts report, wh clean, the wh stats report, time limits, the hosts and tools files, a sync, the recipes, the session-start policy, the manifests, the pre-push author check, publish.sh's refusal of changes CI has not tested, the mod's tests.
# ABOUTME: Usage: tests/run.sh; exits non-zero on the first failing check. wh-check.sh needs a host and runs on its own.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=one-at-a-time.sh
. "$here/one-at-a-time.sh"
take_check_lock run
trap 'rm -rf "$check_lock"' EXIT
for check in pick-check report-check clean-check stats-check route-check limits-check hosts-check tools-check apply-check apt-check recipes-check policy-check manifests-check authors-check publish-check; do
  echo "=== $check"
  "$BASH" "$here/$check.sh"
done
echo "=== mod tests"
claude plugin test "$here/.."
