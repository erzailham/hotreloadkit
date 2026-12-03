# Command-line guide

Keep the checkout together. Run its launcher by absolute path or symlink it onto your PATH. Run `launch` from the app's Git worktree and pass its Xcode project path, scheme, built `.app` name, and simulator UUID. Repeat `--source` for each Swift source directory to watch.

```sh
./hotreloadkit launch \
    --project Examples/SwiftUI/SwiftUIDemo.xcodeproj \
    --scheme SwiftUIDemo --product SwiftUIDemo.app \
    --source Examples/SwiftUI/SwiftUIDemo --simulator SIMULATOR_UUID
```

The launcher stores builds and sessions in `.build/hotreloadkit` under the app's Git worktree. Ignore that directory in Git, or pass `--state-dir` before the subcommand to choose another ignored directory within the worktree.

Run the example command from the HotReloadKit checkout. Replace `SIMULATOR_UUID` with a booted iOS device ID from `xcrun simctl list devices booted`.

## Reload events

The launcher prints the path to a JSON Lines log. The `watching` and `ready` stages mark startup. The `compiling`, `compiled`, `reloaded`, and `failed` stages include the source path, the source modification time in nanoseconds, and elapsed time in milliseconds. Every event includes a Unix timestamp. Failures include diagnostics.

`wait` ignores results older than the file's modification time at command start. Use `--json` to require an exact match.

- Exit **0** prints the matching `reloaded` event to stdout.
- Exit **1** prints the matching failure to stderr.
- Exit **2** reports a timeout or setup error.

## Use with coding agents

Load the [HotReloadKit skill](../.agents/skills/hotreloadkit/SKILL.md) in your coding agent and give it access to the launcher. The skill checks the session, waits for the edit's result, and verifies visual changes in the Simulator when it can access the screen.

Run the commands from the app's Git worktree. If you launched with a custom `--state-dir`, pass the same option before either subcommand.

```sh
hotreloadkit status --json
hotreloadkit wait Sources/MyApp/ContentView.swift --json
```

Each result is one JSON object on stdout with `schema_version: 1` and a `status` string. A `message` gives context when available.

- `status` returns `ready` (exit **0**) once the watcher is ready and that same app process is still running. A ready result identifies the session, simulator UUID, bundle ID, PID, watched source roots, and event log. `starting`, `no_session`, `stopped`, `unknown` (an older session without launch metadata), and `error` return exit **2**.
- `wait --json` matches the exact modification time captured when it starts. `reloaded` (exit **0**) and `failed` (exit **1**) include the underlying `event`. Read `event.diagnostics` for failures. `timeout`, `unwatched`, `no_session`, and `error` return exit **2**. A `reloaded` event confirms the engine applied the code. Check the Simulator to verify its visual effect.
