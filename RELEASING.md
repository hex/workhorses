# Releasing

A release takes two scripts. The first changes only this clone. The second publishes.

1. Push `main` and wait for CI's `tests` run on that push to pass on Ubuntu and macOS. CI is the only
   place the scripts run under Linux's awk, sed and coreutils.
2. Move the `Unreleased` section of `CHANGELOG.md` under the new version's heading and commit that on `main`.
   Don't push it yet.
3. Run `bash scripts/release.sh`. It runs `tests/run.sh`, bumps the version in the six manifests,
   commits the bump and tags it. Nothing leaves this machine.
4. Write the release notes to a Markdown file outside the repository.
5. Run `bash scripts/publish.sh v<version> <notes.md>`. It:
   - refuses a tag that changes anything but `CHANGELOG.md` and the six manifests' versions since
     `origin`'s `main`, since CI has not tested those changes
   - refuses to go on until CI's `tests` run on `origin`'s `main` has passed, waiting while it runs
   - refuses commits that `hex <hex@users.noreply.github.com>` did not both author and commit
   - pushes `main` and the tag, then reads both back from `origin`
   - creates the GitHub release from the notes and reads its text back
   - refreshes the plugin in Claude Code, Codex, pi, OpenCode, Antigravity and GitHub Copilot,
     skipping any agent not installed here

When a job failed by chance, rerun it with the `gh run rerun` command `publish.sh` prints, then run
`publish.sh` again. Once the push has landed, `origin`'s `main` is the release commit, so a second run
of `publish.sh` waits for CI's run on that commit before it creates the GitHub release.

Without a notes file, `publish.sh` pushes, prints the `gh release create` command to run once you
have written the notes, and then refreshes the installs.

`.githooks/pre-push` checks every push for the same authorship. To have git run it on each push in a
clone, run `git config core.hooksPath .githooks` once in that clone.
