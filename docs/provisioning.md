# Provisioning

Giving each workhorse the tools you list, the settings a Mac that only runs jobs can take, and the sudo password some of them need.

`wh` needs nothing on a workhorse beyond Remote Login. Everything else is opt-in: the tools file
says what each host gets, and host options change how the Mac runs. `provision/sync.sh` copies the
recipes and options a host needs and runs them there, detached:

```bash
bash provision/sync.sh             # every host; or name some
bash provision/sync.sh status      # how each host's last run ended; stores its record
bash provision/sync.sh diff        # compare the hosts, tools line by tools line
```

Before it contacts any host, `sync.sh` checks the hosts file, the tools file and every recipe it
names. A run stops at the first step that fails, and `status` names that step and its exit code.
A recipe's step fails when its install exits non-zero, or when its probe, run after the install,
exits non-zero or still prints a `missing` line, as it does when an earlier run cut short left a tool
that does not run.
`status` says whether a host's sync is `running` (with its pid), has ended (how, and where it
stopped), was never synced, or has `crashed`. A lock reads as crashed when its run's process no
longer runs, the host rebooted since the run started, or no run started under a lock over an hour old.
`status` then says why and prints the command that removes the lock, and a sync of that host refuses
to start until you remove it; nothing removes it on its own. A lock left by an older version records
no pid and reads as `running`. Stopping `sync.sh` while it holds a lock and has not started the run
frees the lock. `sync.sh diff` names a host whose sync holds its lock, since a tool it installs
can read as missing or different.
`status` reports every host and exits non-zero when one does not answer or its last run failed.
On the host, the run adds one line, marked `# workhorses`, which loads the `PATH` the recipes
set, to the file the login shell reads for an ssh command: the end of `~/.zshenv` on a Mac or for
zsh on Linux, and the top of `~/.bashrc` for bash on Linux. The rest of that file stays untouched.
Removing a line from the tools file, or an option from a host, undoes nothing on the host.

### The tools file

`~/.config/workhorses/tools` has one recipe per line, then its arguments, then any filters.
Lines run in file order, so a line goes after the one it needs. It starts empty;
[examples/tools](../examples/tools) shows the shape.

```text
command-line-tools
macports
port cmake ninja ripgrep nodejs24 npm11
npm pnpm @openai/codex
mise node@26
dotnet 10.0 @arch=x86_64
unity 6000.3.28f1 8f082d2fe476 android ios webgl @hosts=alpha
```

- `@arch=x86_64` or `@arch=arm64` gives the line only to hosts of that architecture,
  `@os=macos` or `@os=linux` only to hosts that run that system, and `@hosts=alpha,beta` only to
  those hosts. A host must match every filter on the line. The hosts file does not say which system
  a host runs: `sync.sh` asks each host before it sends anything, and `diff` and the policy read it
  from the host's record.
- Arguments are letters, digits and `@._/+-`, and never start with `-`. A recipe gets them as its
  arguments, never as shell text.
- `sync.sh diff` compares each line only among the hosts it targets. The Command Line Tools follow the
  macOS release, so it compares them only among hosts on the same major release.

| Recipe | Arguments | Installs |
| --- | --- | --- |
| `command-line-tools` | none | Apple's Command Line Tools: git, clang, make (sudo; macOS only) |
| `macports` | none | MacPorts for macOS 15 or 27; every sync upgrades outdated ports (sudo; macOS only) |
| `port` | port names | MacPorts ports (sudo; needs `macports` first; macOS only) |
| `npm` | package names, `pkg@version` to pin | global npm packages under `~/.local`, at their latest unless pinned |
| `mise` | `tool@version` | runtimes through mise; run one with `mise exec node@26 -- <command>`. On Linux it installs mise itself, and the line's versions become the defaults on the `PATH`, the first of a tool first |
| `uv` | none | uv |
| `uv-tool` | package names | Python command-line tools through uv |
| `gem` | gem names | gems and their commands, under `~/.local` |
| `claude` | none | Claude Code, updated on every sync |
| `rustup` | none | Rust |
| `dotnet` | a channel, `10.0` | the .NET SDK |
| `bun` | none | bun, upgraded on every sync |
| `opencode` | none | opencode, upgraded on every sync |
| `chrome-for-testing` | none | Chrome for Testing, with `CHROME_BIN` pointing at it |
| `bundletool` | a version | Google's bundletool |
| `macos-harness` | none | macos-harness and its skill for Claude on the host (macOS only) |
| `unity` | version, changeset, modules | Unity Hub, the `unity` command and one editor, without a license (macOS only) |
| `apt` | exact package names, none ending in `-` or `+` | Debian and Ubuntu packages, after `apt-get update`; give its line `@os=linux` (sudo) |

A recipe that needs another one fails with a message naming it, such as `port needs MacPorts: list
macports before it`. Every recipe but the `apt` one runs on a Mac, and every one but the five marked
macOS only runs on Linux. A line for one of those five that reaches a Linux host stops `sync.sh`
before it asks for the sudo password or takes the host's lock, with a message that names the
`@os=macos` filter the line lacks.

### Your own recipes

A recipe is an executable that answers `install [args]` and `probe [args]`. `probe` prints one
`<name> <version>` line per tool, or `<name> missing` for a tool it does not find, and exits 0. A probe that exits
non-zero fails its step. Its install skips on the test its probe makes, so a probe that finds the tool
means the install has nothing left to do. The policy's tool list shows those lines on the
recipe's line, each without the recipe's name and the space or dash after it. Put yours in
`~/.config/workhorses/recipes/<name>`. The name is lower-case letters, digits and
dashes, and may not be a built-in recipe's name. `sync.sh` refuses a recipe unless you own it, its
folder and the config folder, and nobody else can write any of them, because it runs on every host
its line targets. A recipe that runs `sudo -A` says so with the line `# needs: sudo` near its top;
only those recipes get the sudo password. A recipe that runs only on macOS says so with the line
`# os: macos` there, and `sync.sh` refuses its line on a Linux host. `sync.sh` copies only the `recipes` folder's named files
to a host, never the config folder itself.

### Host options

Host options go at the end of a host's line in the hosts file. Each one changes the Mac for every
user of it, so give them only to a Mac that exists to run jobs. None is on by default. They are macOS
settings: `sync.sh` refuses a Linux host whose line has any, naming them, before anything runs.

| Option | What it does | Sudo |
| --- | --- | --- |
| `no-sleep` | Never sleep, restart after a power cut, wake on LAN | yes |
| `no-spotlight` | Spotlight indexing off on every volume | yes |
| `maxfiles` | Open-file limit 65536/200000, now and at every boot | yes |
| `wifi-off` | Wi-Fi off while Ethernet is up, so traffic takes the cable | yes |
| `git-identity` | A neutral global git name and email, for test suites that commit | no |
| `key-only-ssh` | ssh logins by key only | yes |
| `firewall` | macOS firewall on, in stealth mode, signed apps allowed | yes |
| `headless` | No screensaver and no Siri | no |
| `dock` | A Dock with Terminal, Activity Monitor and System Settings; keeps a backup | no |
| `wallpaper=<name>` | A solid wallpaper from Solid Colors, `_` for each space: `wallpaper=Turquoise_Green` | no |
| `screensharing` | Lets the workhorse user in over Screen Sharing | yes |
| `tailscale` | Installs Tailscale; you log in on the Mac's screen | yes |
| `autologin` | Logs the workhorse user in at boot | yes |

> [!WARNING]
> `autologin` stores the workhorse user's password in `/etc/kcpassword`. The file is root-only,
> but macOS keeps the password there in a reversible form, not encrypted.

### The sudo password

`sync.sh` asks for a host's sudo password only when one of its options, or a recipe on one of its
lines, needs it. A host with neither syncs without one. It runs your helper,
`~/.config/workhorses/sudo-password`, with the host name as its one argument and reads the
password from its output. The helper must be a file you own that only you can write; the plugin
never runs its output as shell text. [examples/sudo-password](../examples/sudo-password) reads it from
the login keychain. The password reaches the host on the ssh session's stdin, never in an
environment variable, a command line or a file. On the host, the shell that loads the env snippets
for each step never holds it, and a step that does not declare sudo never gets it. A step that does
gets it in its environment as `SUDO_PW`, and so does every program that step starts. The login shell
that starts the run reads its startup file while the password waits on its stdin, and any process
running as the workhorse user can change what the sudo steps run, so the password is only as safe as
that account.
