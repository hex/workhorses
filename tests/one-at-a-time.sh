# ABOUTME: Sourced by tests/run.sh and tests/wh-check.sh: a lock on this machine, so a second run of the same check stops at once.
# ABOUTME: Two runs at once share TMPDIR, the run log and the laptop's Watchman, and fail each other in ways that look like bugs.
# shellcheck shell=bash

# Takes the lock named $1 in TMPDIR for this shell and leaves its path in check_lock; the caller's EXIT
# trap removes it. A lock whose process is gone is taken over; one whose process lives stops this run.
take_check_lock() {
  local lock="${TMPDIR:-/tmp}/workhorses-$1.lock" holder
  while ! mkdir "$lock" 2>/dev/null; do
    holder=$(cat "$lock/pid" 2>/dev/null || true)
    # A lock with no pid yet may be a moment old: its run writes the pid right after mkdir.
    [ -n "$holder" ] || { sleep 1; holder=$(cat "$lock/pid" 2>/dev/null || true); }
    if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
      echo "$1: another run of it is going on this machine (pid $holder), and two at once fail each other, so this one stops; if pid $holder is not that run, remove $lock" >&2
      exit 1
    fi
    rm -rf "$lock"
  done
  echo $$ >"$lock/pid"
  # shellcheck disable=SC2034 # read by the caller's EXIT trap
  check_lock=$lock
}
