# ABOUTME: Sourced by tests/run.sh and tests/wh-check.sh: a lock for this user on this machine, so a second run of the same check stops at once.
# ABOUTME: Two runs at once share TMPDIR, the run log and the laptop's Watchman, and fail each other in ways that look like bugs.
# shellcheck shell=bash

# Takes the lock named $1 in ~/.local/state/workhorse/checks for this shell and leaves its path in
# check_lock; the caller's EXIT trap removes it. A lock whose process lives stops this run. A stale one,
# whose process is gone or which has had no pid for a minute, is taken over.
take_check_lock() {
  local dir=$HOME/.local/state/workhorse/checks lock holder waits=0
  lock=$dir/$1.lock
  mkdir -p "$dir"
  until mkdir "$lock" 2>/dev/null; do
    [ -d "$lock" ] || { echo "$1: could not create the lock $lock" >&2; exit 1; }
    holder=$(cat "$lock/pid" 2>/dev/null || true)
    if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
      echo "$1: another run of it is going on this machine (pid $holder), and two at once fail each other, so this one stops; if pid $holder is not that run, remove $lock" >&2
      exit 1
    fi
    # A run writes its pid right after it makes the lock, so a lock with no pid is a run starting.
    # Another waiter may remove the lock between these reads; find then finds nothing, and the loop goes on.
    if [ -z "$holder" ] && [ -d "$lock" ] && [ -z "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
      echo "$1: another run of it is starting on this machine, so this one stops; if none is, remove $lock" >&2
      exit 1
    fi
    # Stale. Waiters take it over one at a time, and each removes it only while it still holds what
    # that waiter found, so none removes a lock another waiter has just taken.
    if mkdir "$lock.takeover" 2>/dev/null; then
      if [ "$(cat "$lock/pid" 2>/dev/null || true)" = "$holder" ] && { [ -n "$holder" ] || [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; }; then
        rm -rf "$lock"
      fi
      rmdir "$lock.takeover"
    else
      waits=$((waits + 1))
      [ $waits -lt 50 ] || { echo "$1: $lock.takeover has stayed for 10 s; remove it if no run of $1 is going" >&2; exit 1; }
      sleep 0.2
    fi
  done
  echo $$ >"$lock/pid"
  # shellcheck disable=SC2034 # read by the caller's EXIT trap
  check_lock=$lock
}
