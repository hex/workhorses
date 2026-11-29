# Releasing

A release takes two scripts. The first changes only this clone. The second publishes.

1. Move the `Unreleased` section of `CHANGELOG.md` under the new version's heading and commit that on `main`.
2. Run `bash scripts/release.sh`. It runs `tests/run.sh`, bumps the version in the six manifests,
   commits the bump and tags it. Nothing leaves this machine.
3. Write the release notes to a Markdown file outside the repository.
4. Run `bash scripts/publish.sh v<version> <notes.md>`. It:
   - refuses commits that `hex <hex@users.noreply.github.com>` did not both author and commit
   - pushes `main` and the tag, then reads both back from `origin`
   - creates the GitHub release from the notes and reads its text back
   - refreshes the plugin in Claude Code, Codex, pi, OpenCode, Antigravity and GitHub Copilot,
     skipping any agent not installed here

Without a notes file, `publish.sh` pushes, prints the `gh release create` command to run once you
have written the notes, and then refreshes the installs.

`.githooks/pre-push` checks every push for the same authorship. To have git run it on each push in a
clone, run `git config core.hooksPath .githooks` once in that clone.
