import UIKit

/// Scene-bound POLARIS EV welcome startup overlay. Never becomes key or blocks the receiver.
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
        symbol.clipsToBounds = false
        surface.addSubview(symbol)

        let brandImage = UIImage(named: "BrandMark")
        let artwork = UIImageView(image: brandImage)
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
        let baseFont = UIFontMetrics(forTextStyle: .headline)
            .scaledFont(for: .systemFont(ofSize: PolarisBrand.captionSize, weight: .semibold))
        name.attributedText = NSAttributedString(
            string: PolarisBrand.name,
            attributes: [
                .font: baseFont,
                .foregroundColor: ink,
                .kern: PolarisBrand.captionTracking
            ]
        )
        name.adjustsFontForContentSizeCategory = true
        name.textAlignment = .center
        surface.addSubview(name)

        NSLayoutConstraint.activate([
            symbol.widthAnchor.constraint(equalToConstant: PolarisBrand.markSize),
            symbol.heightAnchor.constraint(equalTo: symbol.widthAnchor),
            symbol.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            symbol.centerYAnchor.constraint(equalTo: surface.centerYAnchor, constant: -PolarisBrand.centerOffset),
            name.centerXAnchor.constraint(equalTo: symbol.centerXAnchor),
            name.topAnchor.constraint(equalTo: symbol.bottomAnchor, constant: PolarisBrand.captionGap),
            name.leadingAnchor.constraint(greaterThanOrEqualTo: surface.leadingAnchor, constant: 16),
            name.trailingAnchor.constraint(lessThanOrEqualTo: surface.trailingAnchor, constant: -16)
        ])

        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.backgroundColor = background
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
        window.isUserInteractionEnabled = false
        window.accessibilityElementsHidden = true
        window.rootViewController = controller
        overlay = window

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        artwork.alpha = reduceMotion ? 1 : 0
        name.alpha = reduceMotion ? 1 : 0
        if !reduceMotion {
            artwork.transform = CGAffineTransform(scaleX: 1.035, y: 1.035)
            name.transform = CGAffineTransform(translationX: 0, y: 5)
        }

        window.isHidden = false
        window.layoutIfNeeded()
        surface.layoutIfNeeded()

        if reduceMotion {
            dismiss(
                window,
                after: Double(PolarisBrand.reducedHoldMs) / 1000,
                duration: Double(PolarisBrand.reducedDismissMs) / 1000
            )
            return
        }

        let now = CACurrentMediaTime()
        let accentUIColor = UIColor(AppleProColors.rgb(AppleProPalette.accentDark))

        // Stage 1: Slanted DRL light-blade ignition along Kinetic P spine (~16.2 deg).
        addIgnitionSlit(in: symbol, accent: accentUIColor, startTime: now)

        // Stage 2: Twin-blade Aurora Blue laser outline traces matching BrandMark.png.
        addLaserContours(in: symbol, accent: accentUIColor, startTime: now + Double(PolarisBrand.traceDelayMs) / 1000)

        // Stage 3: Sculpted 3D metallic Kinetic P solidifies with subtle damped settle.
        UIView.animate(
            withDuration: Double(PolarisBrand.revealMs) / 1000,
            delay: Double(PolarisBrand.markDelayMs) / 1000,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            artwork.alpha = 1
            artwork.transform = .identity
        }

        // Stage 4: 45-degree ice-white specular sweep strictly masked to BrandMark alpha.
        if let cgImage = brandImage?.cgImage {
            addSpecularSweep(
                in: symbol,
                maskImage: cgImage,
                startTime: now + Double(PolarisBrand.sweepDelayMs) / 1000,
                duration: Double(PolarisBrand.sweepDurationMs) / 1000
            )
        }

        // Stage 5: Wide-tracked POLARIS wordmark glides up and settles.
        UIView.animate(
            withDuration: Double(PolarisBrand.revealMs) / 1000,
            delay: Double(PolarisBrand.captionDelayMs) / 1000,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            name.alpha = 1
            name.transform = .identity
        }

        dismiss(
            window,
            after: Double(PolarisBrand.holdMs) / 1000,
            duration: Double(PolarisBrand.dismissMs) / 1000
        )
    }

    private func addIgnitionSlit(in symbol: UIView, accent: UIColor, startTime: CFTimeInterval) {
        let slit = CAGradientLayer()
        let slitHeight = symbol.bounds.height * 0.78
        slit.bounds = CGRect(x: 0, y: 0, width: 2.2, height: slitHeight)
        slit.position = CGPoint(x: symbol.bounds.midX - symbol.bounds.width * 0.14, y: symbol.bounds.midY + symbol.bounds.height * 0.06)
        slit.colors = [
            UIColor.clear.cgColor,
            accent.withAlphaComponent(0.85).cgColor,
            UIColor.white.cgColor,
            accent.withAlphaComponent(0.85).cgColor,
            UIColor.clear.cgColor
        ]
        slit.locations = [0, 0.28, 0.5, 0.72, 1]
        slit.startPoint = CGPoint(x: 0.5, y: 0)
        slit.endPoint = CGPoint(x: 0.5, y: 1)
        slit.cornerRadius = 1.1
        slit.shadowColor = accent.cgColor
        slit.shadowOpacity = 0.9
        slit.shadowRadius = 8
        slit.shadowOffset = .zero
        slit.opacity = 0
        // Matches the 16.2-degree forward slant of the Kinetic P pillar.
        let slant = CATransform3DMakeRotation(16.2 * .pi / 180, 0, 0, 1)
        slit.transform = slant
        symbol.layer.addSublayer(slit)

        let duration = Double(PolarisBrand.slitIgnitionMs) / 1000

        let scale = CAKeyframeAnimation(keyPath: "transform")
        scale.values = [
            CATransform3DScale(slant, 0.7, 0.12, 1),
            CATransform3DScale(slant, 1.0, 1.04, 1),
            CATransform3DScale(slant, 0.5, 0.85, 1)
        ]
        scale.keyTimes = [0, 0.55, 1]
        scale.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeIn)
        ]

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0.75, 0]
        fade.keyTimes = [0, 0.25, 0.65, 1]

        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.beginTime = startTime
        group.duration = duration
        group.fillMode = .backwards
        group.isRemovedOnCompletion = true
        slit.add(group, forKey: "polaris.slit.ignition")
    }

    private func addLaserContours(in symbol: UIView, accent: UIColor, startTime: CFTimeInterval) {
        let traces: [(points: [CGPoint], color: UIColor)] = [
            (PolarisBrand.contours[0], PolarisBrand.iceCyan),
            (PolarisBrand.contours[1], accent)
        ]
        let scale = min(symbol.bounds.width, symbol.bounds.height) / 100
        func position(_ point: CGPoint) -> CGPoint {
            CGPoint(
                x: symbol.bounds.midX + (point.x - 50) * scale,
                y: symbol.bounds.midY + (point.y - 50) * scale
            )
        }

        let drawDuration = Double(PolarisBrand.traceDrawMs) / 1000
        let totalDuration = Double(PolarisBrand.traceFadeMs) / 1000

        for (index, trace) in traces.enumerated() {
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
            contour.lineWidth = 1.25
            contour.lineJoin = .miter
            contour.miterLimit = 6
            contour.shadowColor = trace.color.cgColor
            contour.shadowOpacity = 0.85
            contour.shadowRadius = 6
            contour.shadowOffset = .zero
            contour.strokeEnd = 1
            contour.opacity = 0
            symbol.layer.addSublayer(contour)

            let draw = CABasicAnimation(keyPath: "strokeEnd")
            draw.fromValue = 0.0
            draw.toValue = 1.0
            draw.duration = drawDuration
            draw.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.85, 0.28, 1.0)
            draw.fillMode = .forwards

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.0, 1.0, 0.92, 0.0]
            fade.keyTimes = [0, 0.14, 0.56, 1.0]
            fade.duration = totalDuration
            fade.timingFunctions = [
                CAMediaTimingFunction(name: .easeOut),
                CAMediaTimingFunction(name: .linear),
                CAMediaTimingFunction(name: .easeIn)
            ]

            let reveal = CAAnimationGroup()
            reveal.animations = [draw, fade]
            reveal.beginTime = startTime + Double(index) * 0.03
            reveal.duration = totalDuration
            reveal.fillMode = .backwards
            reveal.isRemovedOnCompletion = true
            contour.add(reveal, forKey: "polaris.launch.contour.\(index)")
        }
    }

    private func addSpecularSweep(
        in symbol: UIView,
        maskImage: CGImage,
        startTime: CFTimeInterval,
        duration: CFTimeInterval
    ) {
        let host = CALayer()
        host.frame = symbol.bounds
        host.masksToBounds = true

        let mask = CALayer()
        mask.frame = symbol.bounds
        mask.contents = maskImage
        mask.contentsGravity = .resizeAspect
        host.mask = mask

        let sheen = CAGradientLayer()
        let span = symbol.bounds.width * 2.2
        sheen.frame = CGRect(
            x: -span * 0.5,
            y: -span * 0.5,
            width: span,
            height: span
        )
        sheen.colors = [
            UIColor.clear.cgColor,
            PolarisBrand.iceCyan.withAlphaComponent(0.0).cgColor,
            PolarisBrand.iceCyan.withAlphaComponent(0.45).cgColor,
            UIColor.white.withAlphaComponent(0.88).cgColor,
            PolarisBrand.iceCyan.withAlphaComponent(0.35).cgColor,
            UIColor.clear.cgColor
        ]
        sheen.locations = [0.0, 0.36, 0.45, 0.50, 0.55, 0.64]
        sheen.startPoint = CGPoint(x: 0.0, y: 1.0)
        sheen.endPoint = CGPoint(x: 1.0, y: 0.0)
        sheen.opacity = 0
        host.addSublayer(sheen)
        symbol.layer.addSublayer(host)

        let travel = symbol.bounds.width * 1.15
        let move = CABasicAnimation(keyPath: "transform.translation")
        move.fromValue = NSValue(cgSize: CGSize(width: -travel, height: travel))
        move.toValue = NSValue(cgSize: CGSize(width: travel, height: -travel))
        move.duration = duration
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.0, 1.0, 1.0, 0.0]
        fade.keyTimes = [0.0, 0.18, 0.80, 1.0]
        fade.duration = duration

        let sweep = CAAnimationGroup()
        sweep.animations = [move, fade]
        sweep.beginTime = startTime
        sweep.duration = duration
        sweep.fillMode = .backwards
        sweep.isRemovedOnCompletion = true
        sheen.add(sweep, forKey: "polaris.specular.sweep")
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
