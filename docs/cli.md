# Command-line guide

## Configure an Xcode app target

The [Xcode installation](../README.md#installation) places the launcher at `MyApp.xcodeproj/HotReloadKit/Support/hotreloadkit`. Use that path for `status`, `wait`, `doctor`, `uninstall`, and `--version`. The Xcode command watches directories that contain Swift files in the selected app target. If you need to specify the folders, enter `--source MyApp` in the command's arguments. Repeat `--source` for additional folders.

For apps outside a Git worktree, setup watches Swift files under the folder containing the `.xcodeproj` and stores sessions in that folder's `.build/hotreloadkit`. The launcher installed by Xcode can find that directory even when run from a subfolder.

Add `.build/` to `.gitignore`, and commit the generated `HotReloadKit` folder inside your `.xcodeproj` so teammates can build without repeating setup. The reload engine is cached by version, architecture, and Xcode build inside `.build/hotreloadkit`, so subsequent builds reuse the cached dylib offline. Set `HOTRELOADKIT_REBUILD_ENGINE=YES` to force a rebuild of the engine.

If setup reports a conflicting build setting, check the app target's **Debug** (or selected `--configuration`) settings for iOS Simulator in Xcode. Remove the conflicting override to inherit HotReloadKit's value, or set the required value for the Simulator. The generated Run Script also checks the effective settings at build time.

### Choose a workspace, project, configuration, or target

For a workspace, pass `-workspace MyApp.xcworkspace -scheme MyApp` to the README's `xcodebuild` command. If several projects share a folder, pass `-project MyApp.xcodeproj` to that command. Pass `--project MyApp.xcodeproj` to `xcode-install` when the project is in a subfolder. The installer prompts when several projects or iOS app targets match. For noninteractive use, specify `--project` and `--target`. Override the detected source folders with one or more `--source` arguments.

If your app uses a custom Debug build configuration (such as `Debug-Staging` or `Development`), pass `--configuration Debug-Staging` to `xcode-install`, `setup`, `launch`, or `uninstall`.

If Xcode shows **File → Packages → Enable Hot Reload**, you can use it instead of the terminal command. Both install the same build phase and discover the same source roots. After updating the HotReloadKit package, repeat the installation to refresh the generated support files—if the support files fall behind the package version, HotReloadKit logs a reminder in the Xcode console.

### Uninstall

Preview the removal first, then pass `--apply` to remove the `HotReloadKit` Run Script phase, restore your previous base `.xcconfig` (if any), and delete the generated `HotReloadKit` folder inside your `.xcodeproj`:

```sh
MyApp.xcodeproj/HotReloadKit/Support/hotreloadkit uninstall
MyApp.xcodeproj/HotReloadKit/Support/hotreloadkit uninstall --apply
```

Add `--target MyApp` or `--configuration Debug-Staging` when targeting a specific target or custom build configuration. Afterwards, remove the HotReloadKit Swift package dependency and your `.hotreload()` / `HotReload.onReload` calls in Xcode.

### Set up from a terminal

From the app's project folder, run `hotreloadkit setup --project MyApp.xcodeproj --target MyApp --source MyApp`. Install the Xcodeproj Ruby gem with `gem install --user-install xcodeproj` if setup asks for it. The preview shows the local package reference, Debug configuration, and script. Pass `--apply` after reviewing the preview.

Setup includes your existing target Debug configuration from the generated file and stores package and launcher paths relative to the Xcode project. Commit the generated configuration under the `.xcodeproj` and keep the HotReloadKit checkout at the same relative location on other machines. For generated Xcode projects, make the equivalent changes in the project generator. Add the [SwiftUI modifier or UIKit handler](../README.md#usage) before running the app.

### Set up manually in Xcode

1. Keep a local checkout of HotReloadKit at a stable path. In Xcode, choose **File → Add Package Dependencies → Add Local**, select that checkout, and link the **HotReloadKit** product to your app target.
2. If your app already has a Debug `.xcconfig`, include [HotReloadKit-Debug.xcconfig](../Tools/Xcode/HotReloadKit-Debug.xcconfig) from that file using a relative `#include` path. Otherwise, add the supplied file to the Xcode project by reference, then select it for the app target under **Project → Info → Configurations → Debug**.
3. In the app target's **Build Phases**, add a **Run Script** phase with the script below. Replace the launcher path with your checkout's executable and `MyApp` with your Swift source directory. The app project and watched sources must be in the same Git worktree. Repeat `--source` for additional directories.

```sh
[ "$CONFIGURATION" = Debug ] && [ "$PLATFORM_NAME" = iphonesimulator ] || exit 0
if [ "$HOTRELOADKIT_ENABLED" = YES ]; then
    cd "$SRCROOT" || exit 1
    exec "/path/to/hotreloadkit/hotreloadkit" xcode-prepare --validate-settings --source "$SRCROOT/MyApp"
fi
```

## Launch from the terminal

Keep the checkout together. Run its launcher by absolute path or symlink it onto your PATH. Run `launch` from the app's Git worktree and pass its Xcode project path, scheme, built `.app` name, and simulator UUID. Repeat `--source` for each Swift source directory to watch.

```sh
./hotreloadkit launch \
    --project Examples/SwiftUI/SwiftUIDemo.xcodeproj \
    --scheme SwiftUIDemo --product SwiftUIDemo.app \
    --source Examples/SwiftUI/SwiftUIDemo --simulator SIMULATOR_UUID
```

The launcher stores builds and sessions in `.build/hotreloadkit` under the app's Git worktree and automatically prunes old stopped sessions. Ignore `.build/` in Git, or pass `--state-dir` before the subcommand to choose another ignored directory within the worktree.

Run the example command from the HotReloadKit checkout. Replace `SIMULATOR_UUID` with a booted iOS device ID from `xcrun simctl list devices booted`.

## Reload events

The launcher prints the path to a JSON Lines log. The `watching` and `ready` stages mark startup. The `compiling`, `compiled`, `reloaded`, and `failed` stages include the source path, the source modification time in nanoseconds, and elapsed time in milliseconds. Every event includes a Unix timestamp. Failures include diagnostics.

`wait` ignores results older than the file's modification time at command start. Use `--json` to require an exact match.

- Exit **0** prints the matching `reloaded` event to stdout.
- Exit **1** prints the matching failure to stderr.
- Exit **2** reports a timeout, stopped app process, unwatched file, or setup error.

## Use with coding agents

Load the [HotReloadKit skill](../.agents/skills/hotreloadkit/SKILL.md) in your coding agent and give it access to the launcher. The skill checks the session, waits for the edit's result, and verifies visual changes in the Simulator when it can access the screen.

Run the commands from the app's project folder or Git worktree. If you launched with a custom `--state-dir`, pass the same option before either subcommand.

```sh
hotreloadkit status --json
hotreloadkit wait Sources/MyApp/ContentView.swift --json
```

Each result is one JSON object on stdout with `schema_version: 1` and a `status` string. A `message` gives context when available.

- `status` returns `ready` (exit **0**) once the watcher is ready and that same app process is still running. A ready result identifies the session, simulator UUID, bundle ID, PID, watched source roots, and event log. `starting`, `no_session`, `stopped`, `unknown` (an older session without launch metadata), and `error` return exit **2**.
- `wait --json` matches the exact modification time captured when it starts. `reloaded` (exit **0**) and `failed` (exit **1**) include the underlying `event`. Read `event.diagnostics` for failures. `stopped`, `timeout`, `unwatched`, `no_session`, and `error` return exit **2**. A `reloaded` event confirms the engine applied the code. Check the Simulator to verify its visual effect.

HotReloadKit stays inactive automatically during Xcode SwiftUI Previews (`XCODE_RUNNING_FOR_PREVIEWS=1`) and XCTest runs (`XCTestConfigurationFilePath`), so previews and unit tests do not hijack the active simulator session.

### Select a running app

```sh
hotreloadkit status --bundle-id com.example.MyApp --simulator SIMULATOR_UUID --json
hotreloadkit wait MyApp/ContentView.swift --session SESSION_ID --json
```

Copy `session_id` from the status result into the second command. You can combine `--bundle-id`, `--simulator`, and `--session` on `status`, `wait`, and `doctor`. Without a selector, these commands use the worktree's current session. With a bundle or Simulator selector, they prefer the latest matching live session.

### Diagnose a save

```sh
hotreloadkit doctor MyApp/ContentView.swift --session SESSION_ID --json
```

Omit the file to diagnose session startup. With a file, `doctor` checks the watched directories and reports the latest event for the file's current modification time if one exists. It returns immediately. A compile failure returns exit **1** with `event.diagnostics`. An unwatched file or unavailable session returns exit **2**. Use `wait` when you need to block until the save succeeds or fails.
