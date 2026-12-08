import UIKit

/// Scene-bound visual overlay. Never becomes key or blocks the receiver.
@MainActor
final class StartupAnimation {
    private var overlay: UIWindow?
    private var completion: (() -> Void)?

    func show(in scene: UIWindowScene, completion: @escaping () -> Void) {
        guard overlay == nil else { return }
        self.completion = completion
        let background = UIColor(named: "LaunchBackground") ?? UIColor(AppleProColors.graphite)
        let ink = UIColor(AppleProColors.rgb(AppleProPalette.inkDark))
        let controller = UIViewController()
        let surface = controller.view!
        surface.backgroundColor = background
        surface.isUserInteractionEnabled = false
        surface.accessibilityElementsHidden = true

        let symbol = UIView()
        symbol.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(symbol)
        let artwork = UIImageView(image: UIImage(named: "BrandMark"))
        artwork.contentMode = .scaleAspectFit
        artwork.translatesAutoresizingMaskIntoConstraints = false
        symbol.addSubview(artwork)
        NSLayoutConstraint.activate([
            artwork.leadingAnchor.constraint(equalTo: symbol.leadingAnchor),
            artwork.trailingAnchor.constraint(equalTo: symbol.trailingAnchor),
            artwork.topAnchor.constraint(equalTo: symbol.topAnchor),
            artwork.bottomAnchor.constraint(equalTo: symbol.bottomAnchor)
        ])
        let name = UILabel()
        name.translatesAutoresizingMaskIntoConstraints = false
        name.text = AxilaneBrand.name
        name.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: AxilaneBrand.captionSize, weight: .semibold))
        name.adjustsFontForContentSizeCategory = true
        name.textColor = ink
        name.textAlignment = .center
        surface.addSubview(name)
        NSLayoutConstraint.activate([
            symbol.widthAnchor.constraint(equalToConstant: AxilaneBrand.markSize),
            symbol.heightAnchor.constraint(equalTo: symbol.widthAnchor),
            symbol.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            symbol.centerYAnchor.constraint(equalTo: surface.centerYAnchor, constant: -AxilaneBrand.centerOffset),
            name.centerXAnchor.constraint(equalTo: symbol.centerXAnchor),
            name.topAnchor.constraint(equalTo: symbol.bottomAnchor, constant: AxilaneBrand.captionGap),
            name.leadingAnchor.constraint(greaterThanOrEqualTo: surface.leadingAnchor, constant: 12),
            name.trailingAnchor.constraint(lessThanOrEqualTo: surface.trailingAnchor, constant: -12)
        ])
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.backgroundColor = background
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
        window.isUserInteractionEnabled = false
        window.accessibilityElementsHidden = true
        window.rootViewController = controller
        overlay = window

        // Set initial opacity before the overlay becomes visible.
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        artwork.alpha = reduceMotion ? 1 : 0
        name.alpha = reduceMotion ? 1 : 0
        window.isHidden = false
        window.layoutIfNeeded()
        surface.layoutIfNeeded()

        if reduceMotion {
            dismiss(window, after: Double(AxilaneBrand.reducedHoldMs) / 1000, duration: Double(AxilaneBrand.reducedDismissMs) / 1000)
            return
        }

        // Draw the existing AX contours in Apple Pro ice blue and sage.
        // Coordinates match Branding/Axilane.svg's 100 x 100 master exactly.
        // The solid reveal uses the Axilane BrandMark image asset.
        let traces: [(points: [CGPoint], color: UIColor)] = [
            (AxilaneBrand.contours[0], UIColor(AppleProColors.rgb(AppleProPalette.accentDark))),
            (AxilaneBrand.contours[1], UIColor(AppleProColors.rgb(AppleProPalette.chargeDark)))
        ]
        let scale = min(symbol.bounds.width, symbol.bounds.height) / 100
        func position(_ point: CGPoint) -> CGPoint {
            CGPoint(x: symbol.bounds.midX + (point.x - 50) * scale,
                    y: symbol.bounds.midY + (point.y - 50) * scale)
        }

        for trace in traces {
            let path = UIBezierPath()
            path.move(to: position(trace.points[0]))
            for point in trace.points.dropFirst() {
                path.addLine(to: position(point))
            }
            path.close()

            let contour = CAShapeLayer()
            contour.frame = symbol.bounds
            contour.path = path.cgPath
            contour.fillColor = UIColor.clear.cgColor
            contour.strokeColor = trace.color.cgColor
            contour.lineWidth = 0.85
            contour.lineJoin = .round
            contour.strokeEnd = 1
            contour.opacity = 0
            symbol.layer.addSublayer(contour)

            let draw = CABasicAnimation(keyPath: "strokeEnd")
            draw.fromValue = 0.18
            draw.toValue = 1
            draw.duration = Double(AxilaneBrand.traceDrawMs) / 1000
            draw.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            draw.fillMode = .forwards
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.35, 0.95, 0]
            fade.keyTimes = [0, 0.55, 1]
            fade.duration = Double(AxilaneBrand.traceFadeMs) / 1000
            fade.timingFunctions = [CAMediaTimingFunction(name: .easeOut),
                                    CAMediaTimingFunction(name: .easeIn)]
            let reveal = CAAnimationGroup()
            reveal.animations = [draw, fade]
            reveal.duration = Double(AxilaneBrand.traceFadeMs) / 1000
            reveal.isRemovedOnCompletion = true
            contour.add(reveal, forKey: "launch.contour")
        }

        UIView.animate(withDuration: Double(AxilaneBrand.revealMs) / 1000, delay: Double(AxilaneBrand.markDelayMs) / 1000,
                       options: [.curveEaseInOut, .allowUserInteraction]) {
            artwork.alpha = 1
        }
        UIView.animate(withDuration: Double(AxilaneBrand.revealMs) / 1000, delay: Double(AxilaneBrand.captionDelayMs) / 1000,
                       options: [.curveEaseOut, .allowUserInteraction]) {
            name.alpha = 1
        }
        dismiss(window, after: Double(AxilaneBrand.holdMs) / 1000, duration: Double(AxilaneBrand.dismissMs) / 1000)
    }

    private func dismiss(_ window: UIWindow, after delay: TimeInterval, duration: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak window] in
            guard let self, let window, self.overlay === window else { return }
            UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                window.alpha = 0
            } completion: { [weak self, weak window] _ in
                guard let self, let window, self.overlay === window else { return }
                self.cancel()
            }
        }
    }

    func cancel() {
        guard let window = overlay else { return }
        overlay = nil
        window.isHidden = true
        window.layer.removeAllAnimations()
        window.rootViewController = nil
        let callback = completion
        completion = nil
        callback?()
    }
}
