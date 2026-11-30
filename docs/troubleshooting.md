# Troubleshooting

| Problem | Fix |
| --- | --- |
| `wh` exits 2 with "no hosts file" | Run `/workhorses:setup` or write `~/.config/workhorses/hosts`, as in [First run](../README.md#first-run). For a bad line, the error names the file and the line number. |
| `wh: command not found` in your own terminal | Claude Code puts the plugin's `bin/` on the path of the commands Claude runs, not on your shell's. Call `bin/wh` in the installed plugin by its full path, or link it into a folder on your `PATH`. |
| `wh` exits 124 | The job ran past `--timeout`. Give it a longer limit, or split it. |
| `BLOCKED: no workhorse is free`, or `none of alpha, beta is free` after a list of hosts | The message lists each host's reason. Every host, or every host listed, is at its core count or unreachable; run the job locally. After a list, run it locally only when this machine can run the job too; otherwise wait and retry. |
| `... is in use by another run ...` | Another run holds that copy's lock: its job runs, or that run still copies. The owner it names, `<machine> pid <number>`, gives the number `wh stop <number>` takes on that machine. |
| A job's `git clone` or `ssh` fails with `Permission denied (publickey)` | `wh` connects with ssh agent forwarding off, so a job cannot use this machine's keys. Give the workhorse a key of its own, such as a read-only deploy key for the repository it fetches. |
| `BLOCKED: alpha is too busy:` | The host you named has a 1-minute load of twice its cores or more. Wait for it, name another host that can run the job, or leave the host out so `wh` picks one. |
| `BLOCKED: the job did not start: ...` | Someone removed the lock this run took on the host's copy while the run still copied, and the job did not run. When the message names another run's lock, that run took the copy since; `wh` leaves that lock alone. Run the job again. |
| `... .lock is stale (...)` | The message says why and gives the `ssh ... 'rm -r ...'` command that removes the lock; `wh` never runs it. When the host restarted or the lock's pid file holds no process id, no job of that run remains: run the command. When the lock's process is gone, only the shell that ran the job has ended, and the job may still run in the copy. When the lock holds no pid and is over an hour old, its run may still be copying. In those two cases, run the command only once `wh ps` on the machine the lock's owner names no longer lists that run and no process of its job runs on the host. An agent shows you those two and does not run the command. |
| A run must stop | `wh ps` lists the runs going; `wh stop <run>` ends one, its job on the host included. |
| Every run says `full walk:` | Watchman is not installed, or it restarted since the last run. |
| `git` fails on a new host | macOS's `git` stays a stub until the Command Line Tools arrive. Add the `command-line-tools` line. On Linux, install `git` (`apt git @os=linux`). |
| `sync.sh` says a host "runs Linux, where host options do not apply" | Remove the options it names from that host's line in the hosts file. |
| `sync.sh` or a run stops with `<recipe> runs only on macOS` | That recipe's line reached a Linux host. Give it `@os=macos`. |
| `sync.sh status` says `stopped at <step>` | That recipe or option failed; the lines under it are the end of the host's `~/workhorse/run.log`. A recipe that needs another names it there. |
| `sync.sh status` says `crashed`, or a sync says "the last sync crashed" | A kill or a reboot ended its run mid-sync. Check nothing installs there, run the `ssh <host> 'rm -r ~/workhorse.lock'` it prints, then sync again. |
| `sync.sh` says "no sudo password" | The line above it says why: the helper is missing, not executable, writable by others, failed, or printed nothing. |
