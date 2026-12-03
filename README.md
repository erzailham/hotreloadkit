<img src="docs/media/hotreloadkit-logo.png" alt="" width="80" height="80">

# HotReloadKit

Edit SwiftUI or UIKit code in Xcode, press **⌘S**, and see the change in your running iOS Simulator app. Once the target is configured, Xcode starts the reload engine when you press **⌘R**.

[![A text edit in Xcode appears in the running Simulator](docs/media/hotreloadkit-xcode.gif)](docs/media/hotreloadkit-xcode.mp4)

## Try your first reload

You'll need Xcode 16.3 or later, Python 3.9 or later, and an iOS Simulator. The first Debug build needs network access to fetch the pinned engine dependencies.

1. Clone this repository and open [SwiftUIDemo.xcodeproj](Examples/SwiftUI/SwiftUIDemo.xcodeproj).
2. Select the **SwiftUIDemo** scheme and an iOS Simulator, then press **⌘R**.
3. With the app still running, change the string inside `Text(...)` in [ContentView.swift](Examples/SwiftUI/SwiftUIDemo/ContentView.swift). Press **⌘S**. Your new text should appear on the same screen.

Prefer UIKit? Open [UIKitDemo.xcodeproj](Examples/UIKit/UIKitDemo.xcodeproj) and change the label text in [ContentViewController.render()](Examples/UIKit/UIKitDemo/ContentViewController.swift). Both examples include the target configuration below.

## Add it to your app

HotReloadKit supports iOS 15 and later. The package provides the Swift API. A Debug build phase prepares the engine on your Mac. Set up both once per app target.

1. Keep a local checkout of HotReloadKit at a stable path. In Xcode, choose **File → Add Package Dependencies → Add Local**, select that checkout, and link the **HotReloadKit** product to your app target.
2. If your app already has a Debug `.xcconfig`, include [HotReloadKit-Debug.xcconfig](Tools/Xcode/HotReloadKit-Debug.xcconfig) from that file using a relative `#include` path. Otherwise, add the supplied file to the Xcode project by reference, then select it for the app target under **Project → Info → Configurations → Debug**.
3. In the app target’s **Build Phases**, add a **Run Script** phase with the script below. Replace the launcher path with your checkout’s executable and `MyApp` with your Swift source directory. The app project and watched sources must be in the same Git worktree. Repeat `--source` for additional directories.

```sh
if [ "$HOTRELOADKIT_ENABLED" = YES ]; then
    cd "$SRCROOT" || exit 1
    exec "/path/to/hotreloadkit/hotreloadkit" xcode-prepare --source "$SRCROOT/MyApp"
fi
```

After adding the SwiftUI modifier or UIKit handler below, run the app in Debug on an iOS Simulator. Change a visible string in a watched Swift file and press **⌘S**. If the screen stays the same, check the [session status and reload result](#verify-a-save-from-a-coding-agent).

### SwiftUI

Apply the modifier to the view you want to refresh, then run the app on a Simulator.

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

A reload recreates the wrapped view tree. Put the modifier around a smaller subtree if you want to preserve state above it. For an on-screen status badge, use `HotReloadRoot { ContentView() }`.

### UIKit

Install the handler in `application(_:didFinishLaunchingWithOptions:)`. Keep its subscription in an AppDelegate property. In the handler, call your visible controller’s `render()` method to reapply text, fonts, or layout. The callback runs on the main actor.

```swift
import Combine
import HotReloadKit
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    private var reloadObservation: AnyCancellable?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        reloadObservation = HotReload.onReload { [weak application] in
            guard let application else { return }
            for case let scene as UIWindowScene in application.connectedScenes
            where scene.activationState == .foregroundActive || scene.activationState == .foregroundInactive {
                let controller = scene.windows.first(where: \.isKeyWindow)?.rootViewController
                (controller as? ContentViewController)?.render()
            }
        }
        return true
    }
}
```

The [example AppDelegate](Examples/UIKit/UIKitDemo/AppDelegate.swift) resolves the root controller of each foreground scene. Its [view controller](Examples/UIKit/UIKitDemo/ContentViewController.swift) sets up the hierarchy once in `viewDidLoad()` and updates it in `render()`.

## What can I change?

| Save and reload | Rebuild with ⌘R |
| --- | --- |
| SwiftUI view bodies, method implementations, UIKit text and styling applied by your handler | Stored properties, signatures, enum cases, generics, assets, package manifests, macros, or an app extension running in another process |

Hot reload runs in Debug on the iOS Simulator. Release builds and physical devices use the ordinary view and skip the reload handler.

## Verify a save from a coding agent

From the app’s Git worktree, use the checkout’s launcher to inspect the session, then wait for the file you just saved.

```sh
hotreloadkit status --json
hotreloadkit wait MyApp/ContentView.swift --json
```

Use the executable’s full path if it’s outside your PATH. A `reloaded` result confirms the engine applied that save. Inspect the Simulator to confirm the visible result. For a separate app repository, copy the [hotreloadkit skill folder](.agents/skills/hotreloadkit) into its `.agents/skills/` directory. The [CLI guide](docs/cli.md) covers scripted launches, session paths, and failure diagnostics.

## Contributing

Run `python3 -m unittest discover -s Tests/CLI` for the launcher tests. For runtime changes, run the affected example and verify a saved edit using the steps above. When reporting a reload issue, include your Xcode and Simulator versions, the edit, and the diagnostic from `wait --json`.

## License

HotReloadKit uses the [MIT License](LICENSE). The launcher builds [InjectionLite 3.0.3](https://github.com/johnno1962/InjectionLite/tree/3.0.3) using the patch and dependency pins under [Tools/InjectionLite](Tools/InjectionLite). InjectionLite retains [its own MIT license](Tools/InjectionLite/LICENSE.InjectionLite). Include the notices from InjectionLite and its dependencies when redistributing a built engine.
