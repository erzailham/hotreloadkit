<img src="docs/media/hotreloadkit-logo.png" alt="" width="80" height="80">

# HotReloadKit

Hot reload for SwiftUI and UIKit in the iOS Simulator. Save a supported Swift edit and see it on the same screen without rebuilding or relaunching the app.

[![A Swift edit in Xcode updates the running Simulator](docs/media/hotreloadkit-xcode.gif)](docs/media/hotreloadkit-xcode.mp4)

## Installation

Use Xcode 16.3+ and Python 3.9+. Your app can target iOS 15+. Run it on an **iOS 16 or newer Simulator** for hot reload.

1. In Xcode, choose **File → Add Package Dependencies**, enter `https://github.com/erzailham/hotreloadkit.git`, select **Branch → main**, and add **HotReloadKit** to your app target.
2. In Terminal, open the folder containing your `.xcodeproj` and paste this command once. It runs the installer from the package version Xcode resolves and finds your app target and Swift source folders.

   ```sh
   xcodebuild -resolvePackageDependencies -clonedSourcePackagesDirPath .build/packages && .build/packages/checkouts/hotreloadkit/hotreloadkit xcode-install
   ```

3. Add the SwiftUI or UIKit integration below, then press **⌘R** and open that screen. When the Xcode console says **HotReloadKit is ready**, edit a view and press **⌘S**.

Commit the updated `.xcodeproj`, including its generated `HotReloadKit` folder, so teammates can run the app directly. [Workspaces, multiple projects and Xcode menu setup](docs/cli.md#configure-an-xcode-app-target)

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

Use a **Debug** build. Try changing visible text, a color, or padding. Rebuild for changes to stored properties, function signatures, assets, or dependencies.

## Coding agents

Add the [HotReloadKit skill](.agents/skills/hotreloadkit) to your app repo's `.agents/skills/` folder. While the app stays open, the agent can save an edit, use `wait --json` to check that exact save, then inspect the result in the Simulator. [Agent commands and troubleshooting](docs/cli.md#use-with-coding-agents)

## Examples

- [SwiftUI demo](Examples/SwiftUI/SwiftUIDemo.xcodeproj) · [Watch a detail screen reload in place](docs/media/hotreloadkit-detail.mp4)
- [UIKit demo](Examples/UIKit/UIKitDemo.xcodeproj) · [AppDelegate integration](Examples/UIKit/UIKitDemo/AppDelegate.swift)

## Contributing

Run `python3 -m unittest discover -s Tests/CLI`. With the xcodeproj gem installed, run `ruby Tests/Xcode/discovery_test.rb` to check target discovery. For runtime changes, verify a save in the SwiftUI or UIKit example.

## License

[MIT](LICENSE). HotReloadKit builds on [InjectionLite](Tools/InjectionLite), which has its [own MIT license](Tools/InjectionLite/LICENSE.InjectionLite).
