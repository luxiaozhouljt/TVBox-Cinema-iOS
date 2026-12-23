import UIKit
import AVFoundation

@MainActor
final class OrientationManager: ObservableObject {
    static let shared = OrientationManager()

    @Published private(set) var isFullscreen: Bool = false
    @Published private(set) var currentMask: UIInterfaceOrientationMask = .portrait

    private init() {}

    func enterFullscreen(isExplicitlyPortraitVideo: Bool) {
        isFullscreen = true
        if isExplicitlyPortraitVideo {
            applyMask(.portrait, preferredOrientation: .portrait)
        } else {
            // Allow both landscape orientations so device sensor auto-rotates between left & right
            applyMask(.landscape, preferredOrientation: .landscapeRight)
        }
    }

    func updateFullscreenVideoOrientation(isExplicitlyPortraitVideo: Bool) {
        guard isFullscreen else { return }
        if isExplicitlyPortraitVideo {
            if currentMask != .portrait {
                applyMask(.portrait, preferredOrientation: .portrait)
            }
        } else {
            if currentMask != .landscape {
                applyMask(.landscape, preferredOrientation: .landscapeRight)
            }
        }
    }

    func exitFullscreen() {
        isFullscreen = false
        applyMask(.portrait, preferredOrientation: .portrait)
    }

    private func applyMask(
        _ mask: UIInterfaceOrientationMask,
        preferredOrientation: UIInterfaceOrientationMask
    ) {
        currentMask = mask

        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }

        if let rootVC = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene.windows.first?.rootViewController {
            rootVC.setNeedsUpdateOfSupportedInterfaceOrientations()
        }

        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: preferredOrientation)
        scene.requestGeometryUpdate(preferences) { _ in }
    }
}

final class TVBoxAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        configureAudioSessionForPlayback()
        return true
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated {
            OrientationManager.shared.currentMask
        }
    }

    func configureAudioSessionForPlayback() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch {
            // Audio session activation will be retried when playback begins.
        }
    }
}
