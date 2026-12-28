import AVFoundation
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Log.start()
        Log.write("Lumière \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?") on iOS \(UIDevice.current.systemVersion)")
        // Sound even when the phone is set to silent, as video apps do.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        NodeRunner.start()
        return true
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var main: MainController? { window?.rootViewController as? MainController }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = MainController()
        window.makeKeyAndVisible()
        self.window = window
        self.scene(scene, openURLContexts: options.urlContexts)
    }

    /// stremio:// and magnet: links open in the UI.
    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { main?.open(url) }
    }

    func sceneDidEnterBackground(_ scene: UIScene) { main?.wentToBackground() }

    func sceneWillEnterForeground(_ scene: UIScene) { main?.cameBack() }
}
