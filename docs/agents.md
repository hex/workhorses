# Agents

What workhorses gives each agent, and how installing and updating differ between them.

## Where it runs

| Where | What you get |
| --- | --- |
| Claude Code on your Mac | `wh` on the path of every command Claude runs, the offload policy and your host table at the start of every session, the `workhorse` skill, the badge and band, and the `/workhorses` pane. |
| Codex, pi, OpenCode or Antigravity on your Mac | The offload policy and your host table in every session, which give `wh`'s full path, and the `workhorse` skill. No badge, band, pane or `/workhorses:setup`: those are Claude Code's. |
| GitHub Copilot CLI on your Mac | The offload policy and your host table at the start of an interactive session, and the `workhorse` skill. |
| Cursor or VS Code on your Mac | Verified npx installs include the skill and startup hook. Enable plugin hooks and, in Cursor, third-party imports. Live startup remains unverified in both. |
| Grok Build or Kimi Code on your Mac | Grok listed the workhorse skill in a live session. Its installed startup hook runs, but Grok leaves the output out of model context. Kimi’s installed startup hook returned the policy in `additionalContext`, and its manifest registers the startup skill. The suspended account prevented a live session. |
| Your own terminal | `wh` by its full path, or linked into a folder on your `PATH`. Its runs show in the badge and band of a Claude Code session whose folder holds the repository or sits inside it. |
| The workhorses | Spare Macs, Intel or Apple silicon, with Remote Login on, or Linux machines with sshd. `wh` reaches them over ssh and needs nothing installed on a Mac; see [Linux and WSL hosts](linux-hosts.md) for Linux. `sync.sh` gives each one the tools you list. |

Grok Build and Cursor rely on the workhorse skill to read the policy before choosing a host.
Grok ignores stdout from passive hooks by design. Cursor staff confirmed a timing bug that
drops startup context. [Grok hook behavior](https://docs.x.ai/build/features/hooks) · [Cursor staff confirmation](https://forum.cursor.com/t/sessionstart-hook-additional-context-is-never-injected-into-agents-initial-system-context/158452)

## Installing and updating

`npx plugins add hex/workhorses` installs workhorses for the agents you pick. All supported agents read the same workhorses hosts file and tool records, so you only need to configure the hosts once.

For a new install, npx offers the agents it detects. If you already installed workhorses from a
marketplace, keep that install. Running npx for the same agent can leave you with two copies.
Cursor reads Claude Code's plugins, so the `cursor` target also adds a copy to Claude Code. If
Claude Code already has workhorses, leave Cursor out of the npx run.
To pick just one target, add its ID, for example `npx plugins add hex/workhorses --target github-copilot`.

Use the native installer for pi, OpenCode and Antigravity.

| Agent | Install |
| --- | --- |
| pi | `pi install git:github.com/hex/workhorses` |
| OpenCode | `opencode plugin add github:hex/workhorses`, or the path of a clone under `plugins` in `opencode.json` |
| Antigravity | `agy plugin install <folder>` on a clone of this repository |

Rerun the same npx command to update the selected targets. Claude Code and Cursor share one plugin
cache. Codex refreshes its `plugins-cli` copy. For GitHub Copilot CLI, VS Code and Kimi Code,
npx refreshes the directories it registered. `copilot plugin update` does not refresh that copy.
For a Grok Build install from GitHub, npx calls `grok plugin update workhorses` on the next add.

Codex asks you to trust the startup hook in `/hooks`. GitHub Copilot CLI reads the policy only in
interactive sessions. `copilot -p` skips the hook.

## Marketplace alternatives

| Agent | Install |
| --- | --- |
| Claude Code | Run `/plugin marketplace add hex/claude-marketplace`, then `/plugin install workhorses`. |
| Codex | Run `codex plugin marketplace add hex/claude-marketplace`, then `codex plugin add workhorses@hex-plugins`. |
