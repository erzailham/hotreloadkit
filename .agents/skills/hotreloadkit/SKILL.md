---
name: hotreloadkit
description: Verify a saved SwiftUI or UIKit edit in an iOS Simulator app configured with HotReloadKit, or diagnose a missing reload using the session and per-save CLI results.
---

# Verify a saved edit

Use this workflow for Swift view bodies and method implementations. Rebuild the app for changes to stored properties, signatures, enum cases, assets, or the package manifest.

## Identify the running app

Run `hotreloadkit status --json` from the app's project folder or Git worktree. When the intended bundle ID and Simulator UUID are known, add `--bundle-id <id> --simulator <uuid>` so another running app cannot take over the check. If the launcher is outside PATH, use the installed executable at `MyApp.xcodeproj/HotReloadKit/Support/hotreloadkit` or the checkout's executable. If the project uses a custom state directory, put `--state-dir <dir>` before the subcommand.

- **ready** — Match `bundle_id` and `simulator_udid` to the intended app. Confirm the file is under one of the reported `source_roots`. Record `session_id` so a later launch cannot be mistaken for this one.
- **starting** — Allow the watcher to initialize and check status again.
- **no_session**, **stopped**, or **unknown** — Check the worktree and state directory. Start the project’s configured Debug Simulator scheme using its normal run workflow if a fresh session is needed.
- **error** — Read `message` before retrying.

## Match feedback to the save

Save the file, then run `hotreloadkit wait <path/to/File.swift> --session <session_id> --json`. The command matches the exact file and modification time when it starts. It reads existing events too, so a fast reload can finish before the command runs. Wait once per changed Swift file and keep each file unchanged until its result arrives.

| Result | Action |
| --- | --- |
| `reloaded` (exit 0) | The engine applied this save. For a visual claim, inspect the intended screen. If the screen is unavailable, report only the engine result. |
| `failed` (exit 1) | Read `event.diagnostics`. Fix the reported compile error, save again, and wait for the new result. |
| `timeout` (exit 2) | Run `hotreloadkit doctor <file> --session <session_id> --json` for the current file and session. A compile still in progress can justify waiting longer with `--timeout <seconds>`. A timeout alone leaves the result unknown. |
| `stopped` (exit 2) | The app process exited before reloading this save. Relaunch the configured Debug Simulator app and confirm `status --json` is `ready`. |
| `unwatched` (exit 2) | Check the Swift file against the intended target and its configured source directories. |
| `no_session` or `error` (exit 2) | Read `message` and check the session again. |

If the engine reports success but the screen looks unchanged, check the integration point. SwiftUI refreshes the subtree wrapped by `.hotreload()` or `HotReloadRoot`. UIKit needs a retained `HotReload.onReload` subscription whose handler updates the visible controller.
