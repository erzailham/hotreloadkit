<img src="docs/media/hotreloadkit-logo.png" alt="" width="80" height="80">

# HotReloadKit

**Hot reload for SwiftUI and UIKit in the iOS Simulator.** Save a Swift edit and see it on the screen you're already working on. For supported changes such as spacing, colors, and view bodies, you can iterate without rebuilding or relaunching the app.

Coding agents can use the same workflow. They can verify that a specific save was applied, then inspect the result in the Simulator before making the next edit.

[Installation](#installation) · [Usage](#usage) · [Coding agents](#coding-agents) · [Examples](#examples)

## Installation

You'll need Xcode 16.3 or later, Python 3.9 or later, and an iOS app in a Git worktree. Hot reload runs in Debug on the iOS Simulator. The Swift library supports apps targeting iOS 15 or later.

1. In your app's Xcode project, choose **File → Add Package Dependencies** and enter `https://github.com/erzailham/hotreloadkit.git`. Set **Dependency Rule** to **Branch**, enter `main`, and add the **HotReloadKit** product to your app target. If you're using a local checkout, choose **Add Local**.
2. Choose **File → Packages → Enable Hot Reload**. Select your iOS app target and allow the plugin to update the project.

The plugin sets up the Debug configuration and Run Script phase. It downloads its project editor on first use, and the first Debug build fetches the reload engine dependencies. Commit the generated `HotReloadKit` folder inside your `.xcodeproj` so teammates can build without repeating setup. After updating the package, run **Enable Hot Reload** again to refresh those files.

[CLI and manual setup](docs/cli.md#configure-an-xcode-app-target)

## Usage

### SwiftUI

Import `HotReloadKit` and wrap the view you want to refresh.

```swift
import HotReloadKit
import SwiftUI

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView().hotreload()
        }
    }
}
```

The modifier recreates the wrapped view tree on reload. Put it on a smaller view to keep navigation and state owned by a parent. Use `HotReloadRoot { ContentView() }` to show a reload status badge.

### UIKit

Call `HotReload.onReload` in `application(_:didFinishLaunchingWithOptions:)` and store the returned `AnyCancellable` on your app delegate. In the callback, call the visible controller's `render()` method to reapply text, styling, and layout. [AppDelegate example](Examples/UIKit/UIKitDemo/AppDelegate.swift) · [View controller example](Examples/UIKit/UIKitDemo/ContentViewController.swift)

### Save your first edit

Run your app in **Debug** on a selected iOS Simulator with **⌘R**. Open a screen that uses HotReloadKit, change a string or a style in its Swift file, and press **⌘S**. The change should appear while the app stays open.

| Reload with ⌘S | Rebuild with ⌘R |
| --- | --- |
| SwiftUI view bodies, method implementations, and UIKit updates applied by your reload handler | Stored properties, function signatures, enum cases, generics, assets, package manifests, macros, and extensions running in a separate process |

In Release builds and on physical devices, the SwiftUI modifier passes through the view and the UIKit handler stays inactive.

## Coding agents

Copy the [HotReloadKit skill](.agents/skills/hotreloadkit) into `.agents/skills/` in your app repository. Leave your app running on the screen you want the agent to edit. From the app's Git worktree, the agent can check the running session and wait for the result of each save.

```sh
HOTRELOADKIT="./MyApp.xcodeproj/HotReloadKit/Support/hotreloadkit"
"$HOTRELOADKIT" status --json
"$HOTRELOADKIT" wait MyApp/ContentView.swift --session SESSION_ID --json
```

Replace the app paths with yours and use the `session_id` returned by `status`. If several apps or Simulators are running, pass `--bundle-id` and `--simulator` to `status` to select the right one. A `reloaded` result confirms the engine applied that save. The agent can inspect the screen, refine the UI, and save again in the same session.

## Troubleshooting

If a saved edit doesn't appear, run `"$HOTRELOADKIT" doctor MyApp/ContentView.swift` with the launcher path above. It can tell you whether the file is watched and show any compiler errors for that save. [Diagnosing a save](docs/cli.md#diagnose-a-save)

## Examples

[![A Swift edit in Xcode updates the running Simulator](docs/media/hotreloadkit-xcode.gif)](docs/media/hotreloadkit-xcode.mp4)

- **SwiftUI.** Open [SwiftUIDemo.xcodeproj](Examples/SwiftUI/SwiftUIDemo.xcodeproj) and run it on a Simulator. Open **Deep work**, turn on **Show notes**, then change the card color in [ContentView.swift](Examples/SwiftUI/SwiftUIDemo/ContentView.swift) and save. The detail screen and toggle stay in place. [Watch the detail reload](docs/media/hotreloadkit-detail.mp4)
- **UIKit.** Open [UIKitDemo.xcodeproj](Examples/UIKit/UIKitDemo.xcodeproj), run it on a Simulator, then edit the label in [ContentViewController.swift](Examples/UIKit/UIKitDemo/ContentViewController.swift) and save.

## Contributing

Run `python3 -m unittest discover -s Tests/CLI` for the launcher tests. For runtime changes, run the affected example and verify a saved edit in the Simulator. Include your Xcode and Simulator versions, the Swift edit, and the `wait --json` output when reporting a reload issue.

## License

HotReloadKit uses the [MIT License](LICENSE). The launcher builds [InjectionLite 3.0.3](https://github.com/johnno1962/InjectionLite/tree/3.0.3) using the patch and dependency pins under [Tools/InjectionLite](Tools/InjectionLite). InjectionLite retains [its own MIT license](Tools/InjectionLite/LICENSE.InjectionLite). Include the notices from InjectionLite and its dependencies when redistributing a built engine.
