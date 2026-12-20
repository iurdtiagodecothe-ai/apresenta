import SwiftUI
import UIKit

// MARK: - App

@main
struct ApresentaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var remote = RemoteModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(DeckStore.shared)
                .environment(PresenterModel.shared)
                .environment(AudioEngine.shared)
                .environment(ProjectStore.shared)
                .environment(BibleStore.shared)
                .environment(LyricsStore.shared)
                .environment(remote)
                .preferredColorScheme(.dark)
        }
    }
}

// MARK: - AppDelegate (decide quem cuida da tela externa)

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowExternalDisplayNonInteractive {
            config.delegateClass = ExternalSceneDelegate.self
        } else {
            config.delegateClass = MainSceneDelegate.self
        }
        return config
    }
}

/// Delegate vazio para a janela principal (o SwiftUI continua cuidando dela).
@MainActor
final class MainSceneDelegate: NSObject, UIWindowSceneDelegate {}

/// Cria a janela que aparece na TV / monitor / Apple TV.
/// Só o slide aparece lá. Notas, próxima imagem e playlist ficam no iPad.
@MainActor
final class ExternalSceneDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let host = UIHostingController(
            rootView: ExternalDisplayView().environment(PresenterModel.shared)
        )
        host.view.backgroundColor = .black

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = host
        window.isHidden = false
        self.window = window

        Task { @MainActor in PresenterModel.shared.externalConnected = true }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        Task { @MainActor in PresenterModel.shared.externalConnected = false }
    }
}
