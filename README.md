<img src="docs/media/hotreloadkit-logo.png" alt="" width="80" height="80">

# HotReloadKit

Hot reload for SwiftUI and UIKit in the iOS Simulator. Save a supported Swift edit and see it on the same screen without rebuilding or relaunching the app.

[![A Swift edit in Xcode updates the running Simulator](docs/media/hotreloadkit-xcode.gif)](docs/media/hotreloadkit-xcode.mp4)

## Installation

Requires Xcode 16.3+, Python 3.9+, and an app in a Git worktree. The library supports iOS 15+.

1. In Xcode, choose **File → Add Package Dependencies** and enter `https://github.com/erzailham/hotreloadkit.git`. Choose **Branch → main** and add the **HotReloadKit** product to your app target.
2. Choose **File → Packages → Enable Hot Reload**. Select your app target and allow the plugin to configure its Debug build.

[CLI and manual setup](docs/cli.md#configure-an-xcode-app-target)

## Usage

### SwiftUI

Add `.hotreload()` to the view you want to refresh. Keep it inside your navigation container if you want the current route to survive a reload.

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

### UIKit

Keep the reload subscription on your view controller. Put the updates you want to repeat in `render()`.

```swift
import Combine
import HotReloadKit
import UIKit

final class ContentViewController: UIViewController {
    private var reloadObservation: AnyCancellable?

    override func viewDidLoad() {
        super.viewDidLoad()
        render()
        reloadObservation = HotReload.onReload { [weak self] in
            self?.render()
        }
    }

    func render() {
        view.backgroundColor = .systemBlue
    }
}
```

Run the app in **Debug** on an iOS Simulator with **⌘R**. Change visible text, a color, or padding, then press **⌘S**. Rebuild for changes to stored properties, function signatures, assets, or dependencies.

## Coding agents

Add the [HotReloadKit skill](.agents/skills/hotreloadkit) to your app repo's `.agents/skills/` folder. While the app stays open, the agent can save an edit, use `wait --json` to check that exact save, then inspect the result in the Simulator. [Agent commands and troubleshooting](docs/cli.md#use-with-coding-agents)

## Examples

- [SwiftUI demo](Examples/SwiftUI/SwiftUIDemo.xcodeproj) · [Watch a detail screen reload in place](docs/media/hotreloadkit-detail.mp4)
- [UIKit demo](Examples/UIKit/UIKitDemo.xcodeproj) · [AppDelegate integration](Examples/UIKit/UIKitDemo/AppDelegate.swift)

## Contributing

Run `python3 -m unittest discover -s Tests/CLI`. For runtime changes, verify a save in the SwiftUI or UIKit example.

## License

[MIT](LICENSE). HotReloadKit builds on [InjectionLite](Tools/InjectionLite), which has its [own MIT license](Tools/InjectionLite/LICENSE.InjectionLite).
