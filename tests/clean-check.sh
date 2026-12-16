#!/bin/bash
# ABOUTME: Checks wh clean: the host side that removes work copies, and the report and exit code built from each host's answer; no host is contacted.
# ABOUTME: Usage: tests/clean-check.sh; exits 1 on the first wrong line.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
mirror=$here/../scripts/mirror.sh
scratch=$(mktemp -d)
# A copy below makes a folder read-only, as a job can.
trap 'chmod -R u+w "$scratch" 2>/dev/null; rm -rf "$scratch"' EXIT

fail() {
  echo "FAIL $*" >&2
  exit 1
}

tab=$'\t'

# The host side, run by /bin/bash as wh clean runs it, in a scratch home. on_host <home> <mode> runs it with
# the names on stdin, leaves its exit code in code and its output in $scratch/out, each free line's KB as K
# once checked to be a number, and fails on anything it wrote to stderr.
eval "$(sed -n "/^lock_state=\$(cat <<'SCRIPT'\$/,/^)\$/p; /^count_runs=/p; /^clean_on_host=/,/^)\$/p" "$mirror")"
eval "$lock_state"
owner="test-mac pid 4242 since 2026-12-16 10:00:00: wh clean"
on_host() {
  code=0
  HOME=$1 /bin/bash -c "$clean_on_host" _ "$2" "$owner" >"$scratch/raw" 2>"$scratch/err" || code=$?
  sed -E "s/^free${tab}[0-9]+\$/free${tab}K/" "$scratch/raw" >"$scratch/out"
  [ ! -s "$scratch/err" ] || fail "the host side wrote to stderr: $(cat "$scratch/err")"
}

# A name that is not a copy's is refused and nothing is touched: one that climbs out of ~/work, and one whose
# hash is a digit short.
home=$scratch/refuse
mkdir -p "$home/work/foo-1234567" "$home/x-12345678"
on_host "$home" remove <<<"../x-12345678
foo-1234567"
want=$(printf 'free\tK\nrefused\t../x-12345678\nrefused\tfoo-1234567\nfree\tK')
[ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "$want" ] || fail "bad names: wanted exit 0 and
$want
got exit $code and
$(cat "$scratch/out")"
[ -d "$home/work/foo-1234567" ] && [ -d "$home/x-12345678" ] && [ -z "$(find "$home" -name '*.lock')" ] ||
  fail "a refused name touched the host: $(find "$home" | sort)"
echo "ok   the host refuses a name that is not a copy's and touches nothing"

# A copy goes with every file a run leaves beside it, .times, .listing, .clock, .limit, .refused,
# .listing.now and .listing.new, and so do such files when the copy's folder is already gone. A name with
# nothing in ~/work prints nothing, a copy not named stays, and no lock is left.
home=$scratch/remove
w=$home/work
mkdir -p "$w/gone-11111111/sub/deeper" "$w/kept-44444444"
echo x >"$w/gone-11111111/sub/deeper/file"
for beside in times listing clock limit refused listing.now listing.new; do echo x >"$w/gone-11111111.$beside"; done
echo x >"$w/strays-22222222.listing"
echo x >"$w/strays-22222222.clock"
echo x >"$w/kept-44444444.times"
on_host "$home" remove <<<"gone-11111111
strays-22222222
absent-33333333"
want=$(printf 'free\tK\nremoved\tgone-11111111\nremoved\tstrays-22222222\nfree\tK')
[ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "$want" ] || fail "removing copies: wanted exit 0 and
$want
got exit $code and
$(cat "$scratch/out")"
got=$(cd "$w" && find . | LC_ALL=C sort)
want=$(printf '.\n./kept-44444444\n./kept-44444444.times')
[ "$got" = "$want" ] || fail "removing copies left
$got
wanted
$want"
echo "ok   the host removes a copy with every file beside it, and such files left without a copy, and nothing else"

# A copy rm cannot remove whole, a folder in it read-only, is named as failed. Its .times goes first, so the
# next run treats what is left as a new copy, and its lock goes. Root removes it whole, so root skips this.
if [ "$(id -u)" != 0 ]; then
  home=$scratch/stuck
  w=$home/work
  mkdir -p "$w/stuck-55555555/ro"
  echo x >"$w/stuck-55555555/ro/file"
  echo x >"$w/stuck-55555555.times"
  chmod 555 "$w/stuck-55555555/ro"
  on_host "$home" remove <<<"stuck-55555555"
  want=$(printf 'free\tK\nfailed\tstuck-55555555\nfree\tK')
  [ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "$want" ] || fail "a copy rm cannot remove whole: wanted exit 0 and
$want
got exit $code and
$(cat "$scratch/out")"
  got=$(cd "$w" && find . | LC_ALL=C sort)
  want=$(printf '.\n./stuck-55555555\n./stuck-55555555/ro\n./stuck-55555555/ro/file')
  [ "$got" = "$want" ] || fail "a copy rm cannot remove whole left
$got
wanted
$want"
  echo "ok   a copy rm cannot remove whole is named as failed, without its .times or its lock"
fi

# A copy whose lock is in the way stays, the lock with it, and lock_state's word for the lock is named: a run's
# job going, a run still copying, a lock whose process is gone, and such a lock left with no copy.
home=$scratch/held
w=$home/work
for copy in running-66666666 preparing-77777777 stale-88888888; do mkdir -p "$w/$copy/sub" "$w/$copy.lock"; done
mkdir "$w/lockonly-99999999.lock"
echo $$ >"$w/running-66666666.lock/pid"
dead=$(/bin/sh -c 'echo $$')
echo "$dead" >"$w/stale-88888888.lock/pid"
echo "$dead" >"$w/lockonly-99999999.lock/pid"
before=$(cd "$w" && find . | LC_ALL=C sort)
on_host "$home" remove <<<"running-66666666
preparing-77777777
stale-88888888
lockonly-99999999"
want=$(printf 'free\tK\nheld\trunning-66666666\trunning %s\nheld\tpreparing-77777777\tpreparing\nheld\tstale-88888888\tstale its process %s is gone\nheld\tlockonly-99999999\tstale its process %s is gone\nfree\tK' $$ "$dead" "$dead")
[ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "$want" ] || fail "copies whose lock is in the way: wanted exit 0 and
$want
got exit $code and
$(cat "$scratch/out")"
[ "$(cd "$w" && find . | LC_ALL=C sort)" = "$before" ] || fail "a copy whose lock is in the way was touched: $(cd "$w" && find . | LC_ALL=C sort)"
echo "ok   a copy whose lock is in the way stays with its lock, which the host names: running, preparing or stale"

# A dry run names what it would remove and what a lock holds, as the removal would, and changes nothing: no
# copy goes and no lock is taken. It prints no second free line, as the space has not changed.
home=$scratch/dry
w=$home/work
mkdir -p "$w/gone-11111111/sub" "$w/running-66666666.lock" "$w/stale-88888888.lock"
echo x >"$w/gone-11111111.times"
echo x >"$w/strays-22222222.listing"
echo $$ >"$w/running-66666666.lock/pid"
echo "$dead" >"$w/stale-88888888.lock/pid"
before=$(cd "$w" && find . | LC_ALL=C sort)
on_host "$home" dry <<<"gone-11111111
strays-22222222
absent-33333333
running-66666666
stale-88888888"
want=$(printf 'free\tK\nwould\tgone-11111111\nwould\tstrays-22222222\nheld\trunning-66666666\trunning %s\nheld\tstale-88888888\tstale its process %s is gone' $$ "$dead")
[ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "$want" ] || fail "a dry run: wanted exit 0 and
$want
got exit $code and
$(cat "$scratch/out")"
[ "$(cd "$w" && find . | LC_ALL=C sort)" = "$before" ] || fail "a dry run changed ~/work: $(cd "$w" && find . | LC_ALL=C sort)"
echo "ok   a dry run names what it would remove and what a lock holds, and changes nothing"

# Stopped while it removes a copy's folder, the host side frees the lock it took and exits 143, the copy's
# .times already gone. While it works, its lock reads as a run going, with the owner line it was given, so wh
# hosts lists it. An rm defined as a function in BASH_ENV, which bash reads before the script, holds it
# inside the removal of the folder: bash would run the TERM trap only after a real rm ends.
home=$scratch/stopped
w=$home/work
mkdir -p "$w/gone-11111111/sub"
echo x >"$w/gone-11111111.times"
echo x >"$w/gone-11111111.listing"
cat >"$scratch/park-rm.sh" <<'PARK'
rm() {
  if [ "$1" = -rf ] && [ "$2" = -- ] && [ "$3" = "$PARK_AT" ]; then
    /bin/sleep 30 &
    echo $! >"$PARKED"
    wait $!
  fi
  command rm "$@"
}
PARK
HOME=$home BASH_ENV=$scratch/park-rm.sh PARK_AT=$w/gone-11111111 PARKED=$scratch/parked \
  /bin/bash -c "$clean_on_host" _ remove "$owner" <<<"gone-11111111" >"$scratch/raw" 2>"$scratch/err" &
cleaning=$!
for _ in $(seq 50); do [ ! -s "$scratch/parked" ] || break; sleep 0.1; done
[ -s "$scratch/parked" ] || fail "the host side never reached the removal of the folder"
[ "$(cat "$w/gone-11111111.lock/owner")" = "$owner" ] || fail "the lock's owner is '$(cat "$w/gone-11111111.lock/owner")', not '$owner'"
[ "$(lock_state "$w/gone-11111111.lock")" = "running $cleaning" ] ||
  fail "the lock of the copy being removed reads as '$(lock_state "$w/gone-11111111.lock")', not 'running $cleaning'"
got=$(HOME=$home /bin/bash -c "wh_list=1; $count_runs")
# count_runs makes the owner file's closing newline a space.
[ "$got" = "$(printf 'lock\tgone-11111111\t%s \n1' "$owner")" ] || fail "count_runs, which wh hosts runs, listed
$got"
kill -s TERM "$cleaning"
code=0
wait "$cleaning" || code=$?
kill "$(cat "$scratch/parked")" 2>/dev/null || true
[ "$code" = 143 ] || fail "the stopped host side exited $code, not 143"
[ "$(sed -E "s/^free${tab}[0-9]+\$/free${tab}K/" "$scratch/raw")" = "$(printf 'free\tK')" ] ||
  fail "the stopped host side printed $(cat "$scratch/raw")"
got=$(cd "$w" && find . | LC_ALL=C sort)
want=$(printf '.\n./gone-11111111\n./gone-11111111.listing\n./gone-11111111/sub')
[ "$got" = "$want" ] || fail "the stopped host side left
$got
wanted
$want"
echo "ok   while it removes a copy its lock reads as a run going; stopped then, it frees that lock, the .times already gone"

echo "wh clean checks passed"
