# Linux and WSL hosts

A workhorse can be a Linux machine, or a Windows PC through the Windows Subsystem for Linux (WSL2).

A Linux host needs sshd, your ssh key, `rsync`, `git` for git commands, and bash or zsh as the
workhorse user's login shell. `wh` uses the system's `find`, `awk`, `sort` and `lscpu`, which
Debian and Ubuntu ship. `/workhorses:setup` probes it like a Mac: `uname -m` for the
architecture (`aarch64` becomes `arm64`), physical cores from `lscpu`, and RAM from `MemTotal`,
rounded to the nearest GB. Host options are Mac settings and do not apply. The `apt` recipe
installs packages with `sudo`, so a host without sudo takes only lines that need none.

Ubuntu's packages stand in for MacPorts where their version is current enough. Where apt has a tool
only in an old version, under another command name (`fdfind`, `batcat`) or not at all, a `mise` line
brings it: node, go, Ruby, `gh`, `fd`, `bat`, `yq` and the like. On Linux the `mise` recipe installs
mise into `~/.local/bin` and keeps it current, and its line's versions become mise's global ones,
on the `PATH` through mise's shims, so `mise node@24 node@26` makes `node` the 24 and leaves 26 to
`mise exec node@26 --`. The shims come ahead of the system's folders, so mise's versions win over
apt's, but behind `~/.local/bin` and the folders of recipes whose names sort after `mise`, such as
rustup's `~/.cargo/bin`. The recipes need a few packages before them on Linux:

- `curl`, which a minimal Ubuntu lacks, for the `mise`, `uv`, `claude`, `rustup`, `dotnet`, `bun`,
  `opencode` and `bundletool` recipes, which download with it; put it on the `apt` line, listed first.
- `build-essential` for the C compiler and linker that Rust, gems with native code and mise's Ruby use.
- `unzip` for `bun`'s installer, and `libatomic1` for node 26.
- Chrome for Testing's libraries for `chrome-for-testing`; on Ubuntu 24.04: `libnss3`,
  `libatk-bridge2.0-0t64`, `libcups2t64`, `libxkbcommon0`, `libxcomposite1`, `libxdamage1`,
  `libxfixes3`, `libxrandr2`, `libgbm1`, `libpango-1.0-0`, `libcairo2` and `libasound2t64`.
- A `java` for `bundletool`, such as `openjdk-21-jdk-headless`.

A Windows PC serves through WSL2, with Ubuntu say:

- Run sshd inside WSL and make it reachable from your machine, then put the route in
  `~/.ssh/config` and name that alias in the hosts file.
- The work copies live under `~/work` in the WSL user's home, on the Linux filesystem. Never move
  them to `/mnt/c`, the Windows drive, or link them there. Microsoft's WSL guidance keeps the files
  Linux tools work on in the Linux filesystem, for speed.
- The probe reports the cores and memory WSL2 has, which Windows sets for the WSL2 machine.
- Use WSL's mirrored networking: `wh` refuses a first copy of over 1 GB through Tailscale by the
  server address of the ssh connection inside WSL, which in the default network address translation
  (NAT) mode is WSL's own address, never Tailscale's.
