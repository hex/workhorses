<p align="center">
  <img src="assets/banner.svg" alt="The workhorses horse in front of a terminal where wh picks the workhorse alpha, copies a small Go module to it and runs its tests, then after a one-line edit sends only the edited file and runs them again">
</p>

<h1 align="center">workhorses</h1>

<p align="center">Long jobs run on your spare Macs and Linux machines while this one stays free.</p>

[![Tests](https://github.com/hex/workhorses/actions/workflows/tests.yml/badge.svg)](https://github.com/hex/workhorses/actions/workflows/tests.yml)

Test suites and builds that take minutes keep your laptop busy while you and your coding agent wait.
workhorses moves them to machines you already have and don't use: spare Macs, Linux boxes, or a
Windows PC through the Windows Subsystem for Linux (WSL2).

`wh` does the work. Run it from inside a git repository with the command you want:

```bash
wh --timeout 30m -- pnpm test
```

It picks the least busy workhorse, brings that machine's copy of the repository level with yours
(`.git` included, and only what changed after the first run), runs the command there and gives you
its output and exit code, as if it had run here.

Your agent knows when to use it. At the start of a session it gets a short policy (when to offload,
when to stay local) and a table of your workhorses with their cores, RAM and installed tools; an agent
that drops startup context reads the same policy through the workhorse skill.
It works with Claude Code, Codex, pi, OpenCode, Antigravity, GitHub Copilot CLI, Cursor, VS Code,
Grok Build and Kimi Code; [docs/agents.md](docs/agents.md) says what each one gets.

## Install

You need:

- macOS on the machine you work on, with `jq`, `rsync` and `ssh`.
  [Watchman](https://facebook.github.io/watchman/) is optional and makes later runs faster.
- One or more workhorses that your ssh key can log in to: a Mac with Remote Login on, Intel or Apple
  silicon, or a Linux machine with sshd ([docs/linux-hosts.md](docs/linux-hosts.md)). A Mac needs
  nothing else installed.

Then install the plugin. This one command offers every agent it finds on your machine:

```bash
npx plugins add hex/workhorses
```

Or use your agent's own installer:

| Agent | Install |
| --- | --- |
| Claude Code | `/plugin marketplace add hex/claude-marketplace`, then `/plugin install workhorses` |
| Codex | `codex plugin marketplace add hex/claude-marketplace`, then `codex plugin add workhorses@hex-plugins` |
| pi | `pi install git:github.com/hex/workhorses` |
| OpenCode | `opencode plugin add github:hex/workhorses` |
| Antigravity | `agy plugin install <folder>` on a clone of this repository |

Every agent reads the same hosts file, so you set the workhorses up once. Pick one way per agent: an agent installed from a marketplace and again with npx ends up with two
copies. To update, run the same install again. [docs/agents.md](docs/agents.md) has the details for
each agent.

## First run

1. Add your workhorses. In Claude Code, from a git repository, run `/workhorses:setup` with their
   ssh targets:

   ```text
   /workhorses:setup alpha-mini me@gamma.example.test
   ```

   It asks each host for its architecture, cores and RAM, shows you the lines it would add to
   `~/.config/workhorses/hosts`, and on your yes adds them and runs a first job on each host.
   It installs nothing.

   Or write the hosts file yourself, which is the way outside Claude Code. One host per line: name, ssh target, arch,
   cores, RAM in GB, then any [host options](docs/provisioning.md#host-options).

   ```text
   # name  ssh target             arch    cores  RAM  options
   alpha   alpha-mini             x86_64  6      16   no-sleep maxfiles
   gamma   me@gamma.example.test  arm64   10     16
   ```

   [examples/hosts](examples/hosts) explains each field. The ssh target is an alias from
   `~/.ssh/config` or `user@host`, so addresses and routes stay in your ssh config. Check that each
   host answers:
   `ssh -o BatchMode=yes alpha-mini uptime`.

2. In a git repository, run something small:

   ```bash
   wh --timeout 5m -- git log -1 --oneline
   ```

   The first run copies every file; later runs send only what changed. A Mac without Apple's Command
   Line Tools has no working `git`, so give it the `command-line-tools` line from the next step.

3. When a job needs a tool a host lacks, your agent proposes a line for
   `~/.config/workhorses/tools` and asks before anything changes. `bash provision/sync.sh` then
   installs the listed tools on each host. See [docs/provisioning.md](docs/provisioning.md).

## Everyday use

| Command | What it does |
| --- | --- |
| `wh --timeout 30m -- pnpm test` | Runs on the least busy workhorse |
| `wh alpha --timeout 20m -- cargo test` | Runs on `alpha` |
| `wh alpha,beta --timeout 20m -- make` | Runs on the least busy of `alpha` and `beta` |
| `wh ps` | Lists the runs going from this machine |
| `wh stop <run>` | Stops a run, its job on the host included |
| `wh hosts` | Shows every workhorse's load and the runs on it |
| `wh stats` | Reports how the runs went, per host |
| `wh clean` | Removes the workhorses' copies of folders gone from this machine |
| `bash provision/sync.sh` | Installs the tools file's tools, and applies host options, on every workhorse |

The exit code is the command's own. `wh` adds a few of its own, these three most often: 124 when
the job ran past `--timeout`, 3 with `BLOCKED` on stderr when the job did not run (the message says
why), and 2 with a message from `wh` for a usage or hosts-file error.

In Claude Code, a badge in the footer and a row above the prompt follow each run, with a progress
bar and a Stop button, and `/workhorses` opens a pane with every host's load and runs:

![Claude Code runs wh in bash mode: the band above the prompt names the run and its time, and the footer badge swaps arrows during the copy, then spins while the job runs](assets/claude-band.svg)

## More

- [docs/usage.md](docs/usage.md): running and stopping jobs, how `wh` picks a host, what it copies,
  `wh hosts`, `wh stats` and `wh clean`, the badge, band and pane, and the offload policy
- [docs/provisioning.md](docs/provisioning.md): the tools file, the built-in recipes and your own,
  host options and the sudo password
- [docs/linux-hosts.md](docs/linux-hosts.md): Linux and WSL workhorses
- [docs/agents.md](docs/agents.md): what each agent gets, and installing and updating
- [docs/configuration.md](docs/configuration.md): where each setting lives
- [docs/troubleshooting.md](docs/troubleshooting.md): error messages and their fixes
- [TESTING.md](TESTING.md): the checks that need no workhorse, and the end-to-end check against one
