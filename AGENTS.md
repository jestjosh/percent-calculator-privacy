<!-- agent-cleanup:start -->
## Build cleanup (required for every agent)

Builds and tests leave gigabytes of derived data behind. You must clean up after yourself:

1. After EVERY Xcode, SwiftPM or Gradle build, test run or archive, and once a PR for this repo is merged, run
   `scripts/agent-cleanup.sh` before you report the task as done. After a merge run `scripts/agent-cleanup.sh merged`.
   It only deletes this repo's git-ignored build output and its own Xcode derived data, and it skips itself while a build is running.
2. Run it whether the build passed, failed or was interrupted.
3. If you pass `-derivedDataPath`, use one folder for the whole task (under `$TMPDIR` or `/private/tmp`), never a new folder per build.
4. Your final message must contain one line: `Cleanup: ran scripts/agent-cleanup.sh (<what it printed>)`, or `Cleanup: skipped because <reason>`.
5. Hooks in `.claude/settings.json` and `.codex/hooks.json` also run the script automatically. Do not edit, remove or bypass the script, the hooks or this section.
<!-- agent-cleanup:end -->
