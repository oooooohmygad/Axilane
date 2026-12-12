import SwiftUI
import UIKit

/// Wait for the real scene rather than guessing a key window at App.init.
struct BrandLaunchProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> LaunchAnchor { LaunchAnchor(frame: .zero) }
    func updateUIView(_ uiView: LaunchAnchor, context: Context) {}

    final class LaunchAnchor: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            isUserInteractionEnabled = false
            DispatchQueue.main.async { [weak self, weak scene] in
                guard let self, let scene, self.window?.windowScene === scene else { return }
                BrandLaunchCoordinator.showOnce(in: scene)
            }
        }
    }
}

@MainActor
private enum BrandLaunchCoordinator {
    private static var didShow = false
    private static let animation = StartupAnimation()

    static func showOnce(in scene: UIWindowScene) {
        guard !didShow else { return }
        didShow = true
        animation.show(in: scene) {}
    }
}
