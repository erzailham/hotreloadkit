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
