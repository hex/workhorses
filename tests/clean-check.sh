#!/bin/bash
# ABOUTME: Checks wh clean: the host side that removes work copies, and the report and exit code built from each host's answer; no host is contacted.
# ABOUTME: Usage: tests/clean-check.sh; exits 1 on the first wrong line.
# lock_state, count_runs and clean_on_host come from mirror.sh through eval, which shellcheck cannot follow.
# shellcheck disable=SC2154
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

# When the lock cannot be made and none is there, as in a ~/work that is read-only or full, the copy stays
# and lock_state's word for the lock, free, is named. Root makes the lock anyway, so root skips this.
if [ "$(id -u)" != 0 ]; then
  home=$scratch/readonly
  w=$home/work
  mkdir -p "$w/gone-11111111"
  chmod 555 "$w"
  on_host "$home" remove <<<"gone-11111111"
  chmod 755 "$w"
  want=$(printf 'free\tK\nheld\tgone-11111111\tfree\nfree\tK')
  [ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "$want" ] || fail "a copy whose lock cannot be made: wanted exit 0 and
$want
got exit $code and
$(cat "$scratch/out")"
  [ -d "$w/gone-11111111" ] || fail "a copy whose lock cannot be made was removed"
  echo "ok   a copy whose lock cannot be made stays, and the host says no lock is there"
fi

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

# The laptop side names the copies of a run log's folders all at once, with work_names, which must name each
# as work_name, the name every run gives its copy, does: odd characters, a leading dash, no folder name, and
# more than nine paths, so the hashes cannot come back in another order.
eval "$(sed -n '/^work_name() /p; /^work_names() {$/,/^}$/p' "$mirror")"
paths=$(printf '%s\n' /Users/a/proj "/tmp/with space/my repo" /tmp/ünï/çødé /tmp/x/-lead /tmp/x/dots.v1.2_x-y \
  "/tmp/x/emoji🙂 x" / /tmp/a/b/c /tmp/p10 /tmp/p11 /tmp/p12)
want=$(while IFS= read -r path; do work_name "$path"; done <<<"$paths")
mkdir "$scratch/hashes"
got=$(work_names "$scratch/hashes" <<<"$paths")
[ "$got" = "$want" ] || fail "work_names named
$got
where work_name names
$want"
echo "ok   work_names names each folder's copy as work_name does"

# wh clean end to end, with a fake ssh first on PATH. For cayde (no ~/work yet), xur and ikora it runs the
# host side in a scratch home of that host, under bash and (xur, where zsh is installed) zsh as the login
# shell; eris refuses the connection, canned answers a removal with set free space, odd answers something
# that is not the host side's answer, and slow never answers. Every call is recorded, and a call without
# agent forwarding off, or without the keepalive that ends a connection to a host that stops answering.
laptop=$scratch/laptop
config=$scratch/config
mkdir -p "$scratch/bin" "$scratch/tmp" "$laptop/.local/state/workhorse" "$config" \
  "$scratch/hosts/cayde" "$scratch/hosts/xur/work" "$scratch/hosts/ikora/work"
cat >"$config/hosts" <<'HOSTS'
cayde cayde-wsl x86_64 6 16
xur xur@xur.local x86_64 6 16
ikora ikora@ikora.local x86_64 6 16
eris eris@192.168.1.98 arm64 10 16
canned canned@canned.local x86_64 6 16
odd odd@odd.local x86_64 6 16
HOSTS
export FAKE_SSH_CALLS=$scratch/ssh-calls FAKE_SSH_UNSAFE=$scratch/ssh-unsafe FAKE_HOSTS=$scratch/hosts FAKE_SLOW_PID=$scratch/slow-pid
cat >"$scratch/bin/ssh" <<'SSH'
#!/bin/bash
for script; do :; done
printf '%s\n' "$*" >>"$FAKE_SSH_CALLS"
printf '%s\n' "${@: -2:1}" >>"$FAKE_SSH_CALLS.targets"
# The options and the target, without the command.
options="${*:1:$# - 1}"
case " $options " in *" -o ForwardAgent=no "*) ;; *) printf 'forwarding: %s\n' "$options" >>"$FAKE_SSH_UNSAFE" ;; esac
case " $options " in *" -o ServerAliveInterval="[1-9]*) ;; *) printf 'no keepalive: %s\n' "$options" >>"$FAKE_SSH_UNSAFE" ;; esac
case " $options " in *" -o ServerAliveCountMax="[1-9]*) ;; *) printf 'no keepalive count: %s\n' "$options" >>"$FAKE_SSH_UNSAFE" ;; esac
# The target comes just before the command.
case "${@: -2:1}" in
  cayde-wsl) HOME=$FAKE_HOSTS/cayde exec bash -c "$script" ;;
  xur@xur.local) shell=bash; command -v zsh >/dev/null && shell=zsh; HOME=$FAKE_HOSTS/xur exec "$shell" -c "$script" ;;
  ikora@ikora.local) HOME=$FAKE_HOSTS/ikora exec bash -c "$script" ;;
  eris@192.168.1.98) exit 255 ;;
  canned@canned.local)
    IFS= read -r first
    case "$script" in
      *" _ dry "*) printf 'free\t104857600\nwould\t%s\n' "$first" ;;
      *) printf 'free\t104857600\nremoved\t%s\nfree\t115867648\n' "$first" ;;
    esac ;;
  odd@odd.local) printf 'Last login: Thu Nov 26 \033[1mon ttys000\nfree\tplenty\n' ;;
  slow@slow.local) echo $$ >"$FAKE_SLOW_PID"; exec sleep 30 ;;
  *) echo "fake ssh: unexpected arguments: $*" >&2; exit 99 ;;
esac
SSH
chmod +x "$scratch/bin/ssh"
wh() {
  HOME=$laptop WORKHORSES_CONFIG_DIR=$config TMPDIR=$scratch/tmp PATH=$scratch/bin:$PATH "$BASH" "$here/../bin/wh" "$@"
}

# A bad argument, a second host list, an unknown or empty host name: exit 2 with the message, and no host asked.
for case in "--bogus|usage: wh clean [host[,host...]] [--dry-run]" \
  "xur ikora|usage: wh clean [host[,host...]] [--dry-run]" \
  "--dry-run --dry-run|usage: wh clean [host[,host...]] [--dry-run]" \
  "nosuch|unknown workhorse \"nosuch\"; known: cayde xur ikora eris canned odd" \
  "xur,|unknown workhorse \"\"; known: cayde xur ikora eris canned odd"; do
  args=${case%%|*} want=${case#*|}
  code=0
  # shellcheck disable=SC2086 # one argument a word
  wh clean $args >"$scratch/out" 2>"$scratch/err" || code=$?
  [ "$code" = 2 ] && [ "$(cat "$scratch/err")" = "$want" ] && [ ! -s "$scratch/out" ] ||
    fail "wh clean $args: wanted exit 2 and '$want', got exit $code: $(cat "$scratch/err" "$scratch/out")"
done
[ ! -e "$scratch/ssh-calls" ] || fail "wh clean asked a host after a usage error: $(cat "$scratch/ssh-calls")"
echo "ok   wh clean with a bad argument, or an unknown or empty host name, exits 2 with the message and asks no host"

# With no run log, or none of its folders gone, wh clean says so in one line, exits 0 and asks no host. A
# start line whose folder is not an absolute path, or is no string, names no folder.
log=$laptop/.local/state/workhorse/runs.jsonl
code=0
wh clean >"$scratch/out" 2>"$scratch/err" || code=$?
[ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "wh clean: no run log at $log, so no copy to remove" ] && [ ! -s "$scratch/err" ] ||
  fail "wh clean with no run log: exit $code: $(cat "$scratch/out" "$scratch/err")"
mkdir -p "$laptop/live"
{
  jq -nc --arg dir "$laptop/live" '{event: "start", id: "r1", at: 1, host: "xur", dir: $dir, sub: "", command: "make", pid: 1}'
  jq -nc '{event: "start", id: "r2", at: 2, host: "xur", dir: "rel/dir", sub: "", command: "make", pid: 2}'
  jq -nc '{event: "start", id: "r3", at: 3, host: "xur", dir: null, sub: "", command: "make", pid: 3}'
} >"$log"
code=0
wh clean >"$scratch/out" 2>"$scratch/err" || code=$?
[ "$code" = 0 ] && [ "$(cat "$scratch/out")" = "wh clean: no folder the run log names is gone from this machine, so no copy to remove" ] &&
  [ ! -s "$scratch/err" ] || fail "wh clean with no folder gone: exit $code: $(cat "$scratch/out" "$scratch/err")"
[ ! -e "$scratch/ssh-calls" ] || fail "wh clean asked a host with nothing to remove: $(cat "$scratch/ssh-calls")"
[ -z "$(ls -A "$scratch/tmp")" ] || fail "wh clean left $(ls -A "$scratch/tmp") in TMPDIR"
echo "ok   with no run log, or no folder of it gone, wh clean says so, exits 0 and asks no host"

# The copies on the hosts. A copy's name is its folder's name and the first 8 hex digits of the SHA-1 of the
# folder's path. The folders gone from the laptop: gone-a, whose copy is on xur with every file beside it
# and on ikora; gone-run and gone-prep, on xur, whose copies a run holds, its job going or still copying;
# gone-stale, on ikora, whose lock's process is gone; gone-strays, on ikora, of which only files beside the
# copy are left. Also on xur: the copy of live, which is still on the laptop, of rel/dir, which a start line
# names, and one no start line names.
work_of() { printf '%s-%s' "${1##*/}" "$(printf '%s' "$1" | shasum | cut -c1-8)"; }
for name in gone-a gone-run gone-prep gone-stale gone-strays; do
  jq -nc --arg dir "$laptop/$name" '{event: "start", id: "r", at: 4, host: "xur", dir: $dir, sub: "", command: "make", pid: 4}' >>"$log"
done
a=$(work_of "$laptop/gone-a") run=$(work_of "$laptop/gone-run") prep=$(work_of "$laptop/gone-prep")
stale=$(work_of "$laptop/gone-stale") strays=$(work_of "$laptop/gone-strays")
live=$(work_of "$laptop/live") rel=$(work_of rel/dir)
x=$scratch/hosts/xur/work i=$scratch/hosts/ikora/work
mkdir -p "$x/$a/sub" "$x/$run/sub" "$x/$run.lock" "$x/$prep" "$x/$prep.lock" "$x/$live" "$x/$rel" "$x/stranger-12345678" \
  "$i/$a" "$i/$stale" "$i/$stale.lock"
for beside in times listing clock limit refused listing.now listing.new; do echo x >"$x/$a.$beside"; done
echo $$ >"$x/$run.lock/pid"
echo "$dead" >"$i/$stale.lock/pid"
echo x >"$i/$strays.listing"
echo x >"$i/$strays.clock"
hosts_tree() { (cd "$scratch/hosts" && find . | LC_ALL=C sort); }

# A dry run reports each host in the hosts file's order: what it would remove, what a lock holds, a stale
# lock with the command that removes it, the free space, an unreachable host and an answer of another shape
# as plain text. It exits 1, as a host did not answer as expected, and changes nothing on any host.
# The free space of the hosts that run the host side is this machine's, so it is checked for shape only.
before=$(hosts_tree)
code=0
wh clean --dry-run >"$scratch/out" 2>"$scratch/err" || code=$?
got=$(sed -E '/^(cayde|xur|ikora):/s/[0-9]+[.][0-9] GB/F GB/g' "$scratch/out")
want="cayde: nothing to remove; free space F GB
xur: would remove 1 copy; free space F GB
  would remove $a  ~/gone-a
  skipped $prep  ~/gone-prep: a run holds its copy (preparing)
  skipped $run  ~/gone-run: a run holds its copy (running $$)
ikora: would remove 2 copies; free space F GB
  would remove $a  ~/gone-a
  skipped $stale  ~/gone-stale: its lock is stale (its process $dead is gone); remove it with: ssh ikora@ikora.local 'rm -r ~/work/$stale.lock'
  would remove $strays  ~/gone-strays
eris: unreachable
canned: would remove 1 copy; free space 100.0 GB
  would remove $a  ~/gone-a
odd: unexpected answer: Last login: Thu Nov 26 [1mon ttys000 free plenty"
[ "$code" = 1 ] && [ "$got" = "$want" ] && [ ! -s "$scratch/err" ] || fail "wh clean --dry-run: wanted exit 1 and
$want
got exit $code and
$got
$(cat "$scratch/err")"
[ "$(hosts_tree)" = "$before" ] || fail "wh clean --dry-run changed a host: $(diff <(echo "$before") <(hosts_tree))"
[ -z "$(ls -A "$scratch/tmp")" ] || fail "wh clean --dry-run left $(ls -A "$scratch/tmp") in TMPDIR"
echo "ok   wh clean --dry-run reports each host in file order, what it would remove and what it would skip, and changes nothing"

# The removal reports the same way, with each host's free space before and after, removes the copies of gone
# folders and what lies beside them on the hosts that answer, while eris cannot be reached, and leaves every
# other copy, and every lock but its own, in place. It exits 1, as hosts did not answer as expected.
code=0
wh clean >"$scratch/out" 2>"$scratch/err" || code=$?
got=$(sed -E '/^(cayde|xur|ikora):/s/[0-9]+[.][0-9] GB/F GB/g' "$scratch/out")
want="cayde: nothing to remove; free space F GB
xur: removed 1 copy; free space F GB -> F GB
  removed $a  ~/gone-a
  skipped $prep  ~/gone-prep: a run holds its copy (preparing)
  skipped $run  ~/gone-run: a run holds its copy (running $$)
ikora: removed 2 copies; free space F GB -> F GB
  removed $a  ~/gone-a
  skipped $stale  ~/gone-stale: its lock is stale (its process $dead is gone); remove it with: ssh ikora@ikora.local 'rm -r ~/work/$stale.lock'
  removed $strays  ~/gone-strays
eris: unreachable
canned: removed 1 copy; free space 100.0 GB -> 110.5 GB
  removed $a  ~/gone-a
odd: unexpected answer: Last login: Thu Nov 26 [1mon ttys000 free plenty"
[ "$code" = 1 ] && [ "$got" = "$want" ] && [ ! -s "$scratch/err" ] || fail "wh clean: wanted exit 1 and
$want
got exit $code and
$got
$(cat "$scratch/err")"
want=$(printf '%s\n' . ./cayde ./ikora ./ikora/work "./ikora/work/$stale" "./ikora/work/$stale.lock" "./ikora/work/$stale.lock/pid" \
  ./xur ./xur/work "./xur/work/$rel" "./xur/work/$prep" "./xur/work/$prep.lock" "./xur/work/$run" "./xur/work/$run.lock" \
  "./xur/work/$run.lock/pid" "./xur/work/$run/sub" "./xur/work/$live" ./xur/work/stranger-12345678 | LC_ALL=C sort)
[ "$(hosts_tree)" = "$want" ] || fail "wh clean left on the hosts
$(hosts_tree)
wanted
$want"
[ -z "$(ls -A "$scratch/tmp")" ] || fail "wh clean left $(ls -A "$scratch/tmp") in TMPDIR"
echo "ok   wh clean removes the copies of gone folders on every host that answers, reports each, and leaves the rest"

# A host list narrows wh clean to those hosts, reported in the hosts file's order whatever the list's. With
# each host answering as expected, it exits 0; a copy a lock holds is reported, not a failure.
rm -f "$scratch/ssh-calls.targets"
code=0
wh clean ikora,cayde >"$scratch/out" 2>"$scratch/err" || code=$?
got=$(sed -E '/^(cayde|ikora):/s/[0-9]+[.][0-9] GB/F GB/g' "$scratch/out")
want="cayde: nothing to remove; free space F GB
ikora: removed 0 copies; free space F GB -> F GB
  skipped $stale  ~/gone-stale: its lock is stale (its process $dead is gone); remove it with: ssh ikora@ikora.local 'rm -r ~/work/$stale.lock'"
[ "$code" = 0 ] && [ "$got" = "$want" ] && [ ! -s "$scratch/err" ] || fail "wh clean ikora,cayde: wanted exit 0 and
$want
got exit $code and
$got
$(cat "$scratch/err")"
asked=$(LC_ALL=C sort "$scratch/ssh-calls.targets" | paste -sd ' ' -)
[ "$asked" = "cayde-wsl ikora@ikora.local" ] || fail "wh clean ikora,cayde asked $asked"
echo "ok   wh clean with a host list asks only those hosts, reports them in file order, and exits 0 when each answers"

# A copy name that a folder still on the laptop maps to stays, even when a gone folder maps to it too. Two
# paths share a name only when their hashes do, so a shasum that hashes old/twin as twin stands in for that.
mkdir -p "$laptop/twin" "$scratch/twin-bin"
jq -nc --arg dir "$laptop/old/twin" '{event: "start", id: "r", at: 5, host: "xur", dir: $dir, sub: "", command: "make", pid: 5}' >>"$log"
jq -nc --arg dir "$laptop/twin" '{event: "start", id: "r", at: 6, host: "xur", dir: $dir, sub: "", command: "make", pid: 6}' >>"$log"
twin=$(work_of "$laptop/twin")
mkdir "$x/$twin"
cat >"$scratch/twin-bin/shasum" <<SHASUM
#!/bin/bash
for file; do [ "\$(cat "\$file")" != "$laptop/old/twin" ] || printf '%s' "$laptop/twin" >"\$file"; done
exec $(command -v shasum) "\$@"
SHASUM
chmod +x "$scratch/twin-bin/shasum"
code=0
PATH=$scratch/twin-bin:$PATH wh clean --dry-run xur >"$scratch/out" 2>"$scratch/err" || code=$?
got=$(sed -E '/^xur:/s/[0-9]+[.][0-9] GB/F GB/g' "$scratch/out")
want="xur: would remove 0 copies; free space F GB
  skipped $prep  ~/gone-prep: a run holds its copy (preparing)
  skipped $run  ~/gone-run: a run holds its copy (running $$)"
[ "$code" = 0 ] && [ "$got" = "$want" ] || fail "wh clean with a gone folder and a live one of one copy name: wanted exit 0 and
$want
got exit $code and
$got
$(cat "$scratch/err")"
echo "ok   a copy name a folder still on the laptop maps to stays, though a gone folder maps to it too"

# Stopped while a host has not answered, wh clean stops that host's ssh and removes its folder of answers.
mkdir "$scratch/slow-config"
echo "slow slow@slow.local x86_64 6 16" >"$scratch/slow-config/hosts"
HOME=$laptop WORKHORSES_CONFIG_DIR=$scratch/slow-config TMPDIR=$scratch/tmp PATH=$scratch/bin:$PATH \
  "$BASH" "$here/../bin/wh" clean >/dev/null 2>&1 &
stopped=$!
for _ in $(seq 50); do [ ! -s "$scratch/slow-pid" ] || break; sleep 0.1; done
[ -s "$scratch/slow-pid" ] || fail "wh clean never asked the slow host"
kill -s TERM "$stopped"
code=0
wait "$stopped" 2>/dev/null || code=$?
[ "$code" = 143 ] || fail "wh clean stopped by TERM exited $code, not 143"
for _ in $(seq 20); do kill -0 "$(cat "$scratch/slow-pid")" 2>/dev/null || break; sleep 0.1; done
if kill -0 "$(cat "$scratch/slow-pid")" 2>/dev/null; then
  kill "$(cat "$scratch/slow-pid")"
  fail "wh clean stopped by TERM left its ssh to the slow host running"
fi
[ -z "$(ls -A "$scratch/tmp")" ] || fail "wh clean stopped by TERM left $(ls -A "$scratch/tmp") in TMPDIR"
echo "ok   wh clean stopped by TERM stops the ssh still asking a host and removes its folder of answers"

[ ! -s "$scratch/ssh-unsafe" ] || fail "wh clean ran an ssh it should not have: $(head -1 "$scratch/ssh-unsafe")"
echo "ok   every ssh wh clean runs turns agent forwarding off and ends after keepalives go unanswered"

echo "wh clean checks passed"
