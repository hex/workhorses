# ABOUTME: Names the files a release commit may change: the CHANGELOG and the six manifests that carry the plugin's version.
# ABOUTME: Sourced by scripts/release.sh, which bumps the manifests, and scripts/publish.sh, which lets only these through untested by CI.
# shellcheck shell=bash disable=SC2034

# The Claude Code, Codex, Antigravity, Kimi Code, GitHub Copilot CLI and npm manifests, from the repository root.
release_manifests=(.claude-plugin/plugin.json .codex-plugin/plugin.json .antigravity-plugin/plugin.json .kimi-plugin/plugin.json .plugin/plugin.json package.json)
