import AppKit
import SwiftUI

/// Animated dock backgrounds (Settings > Features). Off until you turn them on.
/// The movement is done by Core Animation, which the Mac's graphics chip draws by
/// itself, so MyDock's own CPU use stays near zero. It also stops while the dock is hidden.
enum BackgroundMotion: String, CaseIterable {
    case shimmer, flow, glow

    var title: String {
        switch self {
        case .shimmer: return "Shimmer"
        case .flow: return "Flowing colours"
        case .glow: return "Drifting glow"
        }
    }

    var detail: String {
        switch self {
        case .shimmer: return "A soft band of light sweeps across now and then."
        case .flow: return "Colours slowly blend into each other."
        case .glow: return "A soft spot of colour drifts from side to side."
        }
    }
}

enum BackgroundPalette: String, CaseIterable {
    case ocean, sunset, aurora, candy, mono, accent, tint

    var title: String {
        switch self {
        case .ocean: return "Ocean"
        case .sunset: return "Sunset"
        case .aurora: return "Aurora"
        case .candy: return "Candy"
        case .mono: return "Black & white"
        case .accent: return "Accent colour"
        case .tint: return "Tint colour"
        }
    }

    /// The three colours that take turns.
    func colours(tint: NSColor?) -> [NSColor] {
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        switch self {
        case .ocean: return [rgb(0.10, 0.45, 1.00), rgb(0.05, 0.80, 0.85), rgb(0.35, 0.25, 0.95)]
        case .sunset: return [rgb(1.00, 0.45, 0.20), rgb(0.95, 0.25, 0.55), rgb(1.00, 0.75, 0.25)]
        case .aurora: return [rgb(0.20, 0.95, 0.60), rgb(0.45, 0.30, 1.00), rgb(0.10, 0.70, 0.95)]
        case .candy: return [rgb(1.00, 0.40, 0.75), rgb(0.55, 0.75, 1.00), rgb(0.80, 0.55, 1.00)]
        case .mono: return [rgb(1, 1, 1), rgb(0.35, 0.35, 0.35), rgb(0.75, 0.75, 0.75)]
        case .accent: return Self.around(NSColor.controlAccentColor)
        case .tint: return Self.around(tint ?? NSColor.controlAccentColor)
        }
    }

    /// One colour plus two neighbours on the colour wheel.
    private static func around(_ colour: NSColor) -> [NSColor] {
        let c = colour.usingColorSpace(.sRGB) ?? colour
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        func shifted(_ d: CGFloat) -> NSColor {
            NSColor(hue: (h + d + 1).truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: 1)
        }
        return [c, shifted(0.08), shifted(-0.08)]
    }
}

/// The moving layer that sits on the dock bar, under the icons.
struct AnimatedBarBackground: NSViewRepresentable {
    var motion: BackgroundMotion
    var colours: [NSColor]
    /// 1 = normal; bigger is faster.
    var speed: Double
    /// How strong it looks, 0 to 1.
    var strength: Double
    var cornerRadius: CGFloat
    /// False while the dock is hidden, so nothing is drawn for nobody.
    var running: Bool

    func makeNSView(context: Context) -> AnimatedBarView {
        let view = AnimatedBarView()
        view.apply(self)
        return view
    }

    func updateNSView(_ view: AnimatedBarView, context: Context) {
        view.apply(self)
    }
}

final class AnimatedBarView: NSView {
    private let gradient = CAGradientLayer()
    private var key = ""
    private var isRunning = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        layer?.addSublayer(gradient)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // Never takes clicks: they go through to the icons.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitGradient()
    }

    override func layout() {
        super.layout()
        fitGradient()
    }

    private func fitGradient() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        CATransaction.commit()
    }

    func apply(_ s: AnimatedBarBackground) {
        if layer?.cornerRadius != s.cornerRadius { layer?.cornerRadius = s.cornerRadius }
        let rgb = s.colours.map { c -> String in
            let x = c.usingColorSpace(.sRGB) ?? c
            return String(format: "%.2f%.2f%.2f", x.redComponent, x.greenComponent, x.blueComponent)
        }.joined()
        let newKey = "\(s.motion.rawValue)-\(rgb)-\(s.speed)-\(s.strength)"
        if newKey != key {
            key = newKey
            setUp(s)
            isRunning = false
        }
        if s.running != isRunning {
            isRunning = s.running
            if s.running { start(s) } else { gradient.removeAllAnimations() }
        }
    }

    private func setUp(_ s: AnimatedBarBackground) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.removeAllAnimations()
        gradient.opacity = Float(max(0, min(1, s.strength)))
        let cg = s.colours.map(\.cgColor)
        switch s.motion {
        case .shimmer:
            gradient.type = .axial
            let white = NSColor.white
            gradient.colors = [white.withAlphaComponent(0).cgColor, white.withAlphaComponent(0.55).cgColor,
                               white.withAlphaComponent(0).cgColor]
            gradient.locations = [NSNumber(value: -0.3), NSNumber(value: -0.15), NSNumber(value: 0)]
            gradient.startPoint = CGPoint(x: 0, y: 0.2)
            gradient.endPoint = CGPoint(x: 1, y: 0.8)
        case .flow:
            gradient.type = .axial
            gradient.colors = cg
            gradient.locations = nil
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
        case .glow:
            gradient.type = .radial
            let first = s.colours.first ?? NSColor.white
            gradient.colors = [first.withAlphaComponent(0.9).cgColor, first.withAlphaComponent(0).cgColor]
            gradient.locations = [NSNumber(value: 0), NSNumber(value: 1)]
            gradient.startPoint = CGPoint(x: 0.15, y: 0.5)
            gradient.endPoint = CGPoint(x: 0.45, y: 1.6)
        }
        CATransaction.commit()
    }

    private func start(_ s: AnimatedBarBackground) {
        let speed = max(0.2, s.speed)
        gradient.removeAllAnimations()
        switch s.motion {
        case .shimmer:
            // A sweep of about 2.5 seconds, then a few seconds' rest, over and over.
            let sweep = CABasicAnimation(keyPath: "locations")
            sweep.fromValue = [NSNumber(value: -0.3), NSNumber(value: -0.15), NSNumber(value: 0)]
            sweep.toValue = [NSNumber(value: 1), NSNumber(value: 1.15), NSNumber(value: 1.3)]
            sweep.duration = 2.5 / speed
            sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            let group = CAAnimationGroup()
            group.animations = [sweep]
            group.duration = sweep.duration + 4 / speed
            group.repeatCount = .infinity
            gradient.add(group, forKey: "motion")
        case .flow:
            // The colours take turns, blending smoothly.
            let cg = s.colours.map(\.cgColor)
            guard cg.count >= 2 else { return }
            var steps: [[CGColor]] = []
            for i in 0...cg.count {
                steps.append((0..<cg.count).map { cg[($0 + i) % cg.count] })
            }
            let turn = CAKeyframeAnimation(keyPath: "colors")
            turn.values = steps
            turn.duration = 5 * Double(cg.count) / speed
            turn.calculationMode = .linear
            turn.repeatCount = .infinity
            gradient.add(turn, forKey: "motion")
        case .glow:
            // The glow drifts from one end to the other and back.
            let centre = CABasicAnimation(keyPath: "startPoint")
            centre.fromValue = NSValue(point: NSPoint(x: 0.1, y: 0.5))
            centre.toValue = NSValue(point: NSPoint(x: 0.9, y: 0.5))
            let edge = CABasicAnimation(keyPath: "endPoint")
            edge.fromValue = NSValue(point: NSPoint(x: 0.4, y: 1.6))
            edge.toValue = NSValue(point: NSPoint(x: 1.2, y: 1.6))
            let group = CAAnimationGroup()
            group.animations = [centre, edge]
            group.duration = 6 / speed
            group.autoreverses = true
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            gradient.add(group, forKey: "motion")
            // The colour slowly changes too, if there's more than one.
            let cg = s.colours.map(\.cgColor)
            if cg.count >= 2 {
                var steps: [[CGColor]] = []
                for i in 0...cg.count {
                    let c = NSColor(cgColor: cg[i % cg.count]) ?? .white
                    steps.append([c.withAlphaComponent(0.9).cgColor, c.withAlphaComponent(0).cgColor])
                }
                let hue = CAKeyframeAnimation(keyPath: "colors")
                hue.values = steps
                hue.duration = 9 * Double(cg.count) / speed
                hue.repeatCount = .infinity
                gradient.add(hue, forKey: "colour")
            }
        }
    }
}
