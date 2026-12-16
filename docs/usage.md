# Using wh

Running and stopping jobs, how `wh` picks a host and what it copies, removing old copies, the run reports, what Claude Code shows while a run goes, and the policy every agent reads.

## Running a job

`wh [host[,host...]] [--timeout <limit>] -- <command...>` runs from anywhere inside a git repository. The
command runs in the same subfolder of the copy. Bound every job with `--timeout`, in seconds,
minutes or hours, up to a week (`168h`):

```bash
wh --timeout 30m -- pnpm test          # a free host, by load
wh alpha --timeout 20m -- cargo test   # a named host
wh alpha,beta --timeout 20m -- make    # the least busy of these
```

The exit code is the command's. Past its limit, `wh` stops the job and everything it started
(`SIGTERM`, then `SIGKILL` 10 seconds later) and exits 124, as `gtimeout` does. The lock on the
host's copy goes only after that, and a job with a limit stops the same way if a signal ends the
shell running it on the host first. The host needs no
`gtimeout`. Exit 3 with `BLOCKED` on stderr means the command did not run, and the message says
why. Exit 2 with a usage or hosts-file message from `wh` on stderr is a usage error, an unknown host, or a
missing or bad hosts file; without one, the command itself exited 2 (`make` exits 2 when a build
fails).

`wh` and `sync.sh` connect to a workhorse with ssh agent forwarding off, whatever `~/.ssh/config`
says, so a job they start, or a dependency script it runs, cannot use this machine's ssh keys. A job
that needs a key, to fetch a private repository say, needs one of its own on the workhorse. Your own
`ssh` to a workhorse still follows `~/.ssh/config`: set `ForwardAgent no` for the workhorses there
to keep your keys off them in your own sessions too.

## Stopping a run

`wh ps` lists the runs going from this machine, one a line: the run's number, its host, how long it
has run, its repository and its command. `wh stop <run>` ends one: the job and everything it
started stop on the host, the copy's lock goes, and that run's `wh` exits 143. A run stopped while
it still copies leaves a partial copy, which the next run completes.

`Ctrl-C` on a run's `wh`, or closing its terminal, stops the job on the host the same way, and `wh`
exits 130 or 129. The run log records each of these as `stopped` once the host confirms the job
stopped, or as `stop-unconfirmed` when the host did not answer or this run's lock there is stale (a
lock left from before the host restarted counts as stopped, since no job of it can run).
`wh stop` reads that end: it exits 0 when the job stopped, or the run had already ended, and exits 1
when the job may still be running on the host. The band's Stop button runs `wh stop`.

When the connection to the host drops while the job runs, `wh` stops the job on the host before it
exits 255, ssh's code for a dropped connection. The run log records `lost-stopped` when it stopped
the job, and `lost` when the host did not answer, so the job may still be running. A command's own
exit 255 comes back unchanged.

## Seeing every host

`wh hosts` asks every host at once for its 1-minute load and the runs going there, and prints a line
per host in the hosts file's order, then a line per run:

```
cayde  load 0.10 of 6 cores, idle
xur    load 2.58 of 6 cores, 2 runs
       3875  ~/house/.claude/worktrees/ai-batch  since 15:53  gtimeout 45m make test
       from other-mac pid 412 since 2026-11-26 15:53:42: make test
eris   unreachable
```

A run is a lock in the host's `~/work` whose job runs in a live process, or one under an hour old
that is still copying. A stale lock does not count as a run: its process is gone (its job may still run), the host has restarted since
the run took it, or it has no process and is over an hour old, though a run still making a large first copy can hold such a lock. A run this machine started leads with the number `wh stop` takes and the folder it
started from. A run from another machine names that machine and its pid there. A host that does not
answer within 5 seconds is unreachable, and a host whose answer is not a probe's shows that answer.
`wh hosts --json` prints one JSON object per host instead, which the [workhorses pane](#the-badge-and-band)
reads. Both strip control characters from what a host sends, so it prints as plain text.

`wh hosts` exits 0 when hosts are unreachable, since the report says so. It exits 2 on any argument
other than `--json`, and on a missing or bad hosts file.

## Run metrics

`wh stats` reports the finished runs this machine started, per host, from the run log:

```
wh stats: 765 finished runs in the last 2d; times in whole seconds, median and 90th percentile
host          runs   ok failed stopped blocked copy p50   p90 job p50   p90
alpha          509  393     66       3      47        3     7      18   241
beta           255  207     39       4       5        3    10      38   602
none free        1    0      0       0       1        -     -       -     -
copies: 36 patch, 5 walk, 1 first (of the 42 finished runs that logged how)
picks: 0 auto, 0 list, 42 named (of the 42 finished runs that logged how)
```

A run is ok when it exits 0, blocked when it ends `BLOCKED` (exit 3 with a reason; a job's own exit 3
is a failure), stopped when `wh stop` or a signal stopped it, and failed otherwise, timeouts included.
`none free` holds the runs that found no host free. The copy time runs from the start line to the
synced line, the job time from the synced line to the end line; the log keeps whole seconds, and the
percentiles take the nearest rank. The report leaves out a run still going, or one killed before its
end line. `copies` counts how `wh` made each copy: a patch of the paths Watchman listed, a walk of every file, or a
first copy. `picks` counts how `wh` chose the host: by `wh` among every host (auto), among the hosts
given (list), or named. Both count only the runs logged since `wh` records them.

`--since 7d` or `--since 12h` keeps the runs that started since then; `--json` prints one JSON object
instead, with `null` where a host has no times. `wh stats` exits 2 on any other argument.

## Choosing a host

With no host named, `wh` asks every host at once for its 1-minute load and physical core count (on
Linux, the cores `lscpu` lists, not their hyperthreads), the runs going there and whether it holds
the repository's copy. Among the hosts whose load is below their core count, it ranks each by its load
plus its runs going, per core, since the 1-minute load lags a run that just started. A run counts
while its process lives on the host, so a stale lock does not. A host that holds
the copy, and so its installed dependencies, wins while that figure is under half; past it the least
busy host wins, so work spreads instead of piling onto one host. It skips a host whose copy another
run holds, so two runs of one repository go to two hosts. It also skips a host whose lock on the copy
is stale, and names it with the reason and the command that removes it. Ties go to the first in the hosts file. A host that has not
answered within 2 seconds counts as unreachable.

Name more than one host, comma-separated, when only some can run the job: `wh alpha,beta -- make` picks
among those by the same rules, ties still going to the first in the hosts file, never the first
named. When none of them is free, it ends `BLOCKED: none of alpha, beta is free:` with each host's
reason. One named host runs the job there over its core count too, since it may be the only host with
what the job needs; at twice its cores or more the run ends `BLOCKED: alpha is too busy:` with its
load. When a named host does not answer that check within 2 seconds, `wh` runs the job there anyway.

## What gets copied

Each host keeps one copy per repository under `~/work/<repo>-<hash of the local path>/`. A run
locks it, copies `.git`, patches the working tree, then runs the command:

- The first run compares every file's contents.
- Later runs patch only the paths Watchman saw change on your machine, plus the paths the last job
  changed in the copy. When Watchman is missing or has restarted, `wh` says `full walk:` and
  compares every file's size and modification time instead.
- `node_modules/`, `target/`, `.venv/`, `venv/`, `Library/`, `.build/`, `.gradle/`,
  `DerivedData/`, `__pycache__/`, `.DS_Store` and `.cs/` never cross. Install dependencies on the
  host once (`wh --timeout 20m -- pnpm install --frozen-lockfile`) and they stay between runs.
- Git in the copy has your commits, branch and index. A linked worktree's copy is an ordinary
  repository holding the worktree's branch and index.
- `wh` refuses a first copy of over 1 GB that would cross Tailscale, counting `.git` and every file it
  sends but nothing under the names above. The limit also applies when the Mac reaches the host's
  LAN address through a Tailscale subnet router. In that case the message names the interface.
  Make the copy from a network that reaches the host directly, or set
  `WORKHORSES_TAILSCALE_FIRST_COPY_MB` to another limit in MB, a whole number from 1 to
  9999999.

## Removing old copies

A copy stays on its host after the folder it came from is gone, so each removed worktree or scratch
clone that `wh` ran from leaves its copy behind. `wh clean` removes, on every host, the copies of
the folders that this machine's run log names and that no longer exist here:

```
alpha: removed 2 copies; free space 41.3 GB -> 52.8 GB
  removed ai-batch-3f9a1c2e  ~/house/.claude/worktrees/ai-batch
  skipped lint-9b20d4a7  ~/house/.claude/worktrees/lint: a run holds its copy (running 48213)
  removed scratch-0c4e77d1  ~/tmp/scratch
beta: nothing to remove; free space 112.0 GB
gamma: unreachable
```

`wh clean alpha,beta` cleans only those hosts. `wh clean --dry-run` lists what it would remove and
changes nothing.

It never touches a copy that the run log does not name. It removes each copy, and the files `wh`
keeps beside it, under the copy's lock, as a run takes it, so no run starts on a copy while it goes,
and `wh hosts` lists the removal as a run meanwhile. A copy that a run holds stays, and so does one
whose lock is stale; the report names the lock's state and, for a stale lock, the command that
removes it. The report names a copy that `rm` could not remove whole as failed, and the next run
there copies it afresh, comparing every file's contents.

A folder counts as gone when nothing exists at its path, so a repository on a disk that is not
mounted counts as gone too. The free space is the space left on the filesystem that holds the host's
`~/work`, where 1 GB is 1024³ bytes.

`wh clean` exits 0 when every host answered, copies it skipped included. It exits 1 when a host was
unreachable or answered something else, which the report shows as plain text, when `rm` could
not remove a copy whole, or when a host refused a name as no copy's; it still cleans the other hosts. It drops a host that stops answering after
about a minute of silence. It exits 2 on any other argument, an unknown host, or a missing or
bad hosts file. With no run log, or no folder of it gone, it says so in one line and asks no host.

## The badge and band

![Claude Code runs wh in bash mode: the band above the prompt names the run and its time, and the footer badge swaps arrows during the copy, then spins while the job runs](../assets/claude-band.svg)

Every run writes a start, a synced and an end line to `~/.local/state/workhorse/runs.jsonl`. When
Claude Code runs `wh`, the start line also names its session, from `CLAUDE_CODE_SESSION_ID`. The
start line says how `wh` chose the host and, when `wh` picked it, that host's load, cores and runs
going then; the synced line says how `wh` made the copy and how many paths rsync changed in it. `wh stats` reports
on them ([Run metrics](#run-metrics)). The mod reads that log and shows the runs started from the session's folder:

- The green footer badge names the host, its arrows swapping while the copy syncs (`wh ⇄ alpha`),
  then a spinner takes their place while the job runs (`wh ⠋ alpha`).
- The band above the prompt has a row per run (`↗ workhorses │ alpha 0:43 ███████▍░░░░ 62% · demo · pnpm test [ Stop ]`),
  at most three, then a count of the rest. The host and time columns are as wide as the widest row
  shows, so every bar starts at the same column. The bar fills toward the run's typical time: the
  median of the last 10 runs of the same command on the same host from the same folder and subfolder that exited 0.
  It needs 2 such runs, read from the whole run log. Past its typical time the bar stays full in the
  warning color and the percent goes on counting. A run with no typical time gets a block that walks
  across the bar instead. The figure after the bar reads `copying` while the copy runs. Stop
  runs `wh stop` for that run; click it, or press ctrl+x tab to reach it and enter to press it. A
  stop that fails says why in a toast.
- A run that took over 2 minutes, ended `BLOCKED` (no workhorse free included), or ended with its job
  in doubt or stopped after a dropped connection (`stop-unconfirmed`, `lost`, `lost-stopped`) ends with
  a toast.
- `/workhorses` opens a pane with every host's load and the runs going on it, from `wh hosts --json`.
  It opens at once, even while Claude is working.
  A run this machine started shows the folder it started from and has a Stop button that runs
  `wh stop`. A run this Claude Code session started comes first, marked `this session`; the mark
  goes by session id, so another session's run from the same folder never gets it. The pane asks again when it opens, when you press Refresh, and about once a minute while
  the pane is on screen, not a tab behind another pane. Nothing opens it unasked.
  Hide band and Show band switch the band off and on, in this session and in every session started
  after; a session already open keeps its band until it restarts. The badge stays either way.

The mod makes no network calls of its own. The one file it writes is its store in Claude Code's
configuration folder, which keeps whether the band shows. Only its Stop buttons and the
`/workhorses` pane run `wh`, which reaches the hosts over ssh; with the pane closed or behind another
pane, the mod runs no `wh hosts`. It reads the log once a second. While it shows a
run, it runs `ps -o pid=,command= -p <pids>` every 15 seconds and drops a run whose `mirror.sh` has
gone without writing its end line. A run it saw going gets a toast that says so.

Both animations are real runs on one workhorse, named `alpha` in them. In the second one, Claude Code
runs `wh` as a bash-mode command. [The capture scripts and raw frames](../assets/capture/README.md) show
how to make them again.

## The offload policy and the skill

At the start of every session, a hook gives Claude the offload policy: when to offload, when to stay
local, a table of your hosts with their ssh target, architecture, cores and RAM, and the tools each
host had at its last sync. It lists the tools every host has once, then what each host has on its own,
with its macOS or Linux release and sync date. Each recipe gets one line. For apt, brew and port,
the startup view lists package names and marks missing packages. Other recipes keep their versions: `- mise: node 24.22.3 26.13.1, go 1.27.4`. It counts the apt packages whose name starts with
`lib` as libraries and names only the missing ones. The hook reads only files on your machine; it never
contacts a host. With no hosts file, or one it cannot use, it says so in one line instead.

The list comes from the record `sync.sh status` stores, so a host never synced has none, and a host
whose tools lines changed since its last sync shows as out of date. A host writes its own record,
and any job on it can change it, so the hook passes on only lines shaped as a tool name and its
version under a recipe shaped as a recipe name, presents them as data, and counts the rest. A
recipe's line stops at 2000 characters and a host's recipe lines at 6000. A separate line counts the omitted recipes.
`sync.sh status` marks the end of a run's log as the host's text, and `sync.sh diff` shows a host's
lines in the same shape. For what no record shows (no code signing, a tool that needs a license),
write `~/.config/workhorses/notes`. The plain policy includes the complete notes. The SessionStart hook installed for Claude Code, Cursor, VS Code,
Grok Build and Kimi Code limits its JSON to 8,500 bytes. When needed, their hook drops the tool lists first and the
notes next. A notice above the host table names the omissions and gives the full-policy command. From the plugin directory, run `bash scripts/policy.sh --full` for all validated
tool versions and the complete notes. The last sync records also remain in the manifests directory
named in the policy. The `workhorse` skill
covers how to run `wh` well: exit codes, first runs, git in the copy, and the steps for adding a tool.
