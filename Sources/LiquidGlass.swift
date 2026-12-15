import SwiftUI
import AppKit

// ======================= Liquid Glass (the glass from MyNotch) =======================
// The dock's "Liquid Glass" look: Apple's clear Liquid Glass in its dark style with a fine edge,
// the same glass MyNotch uses, but without MyNotch's black band near the camera.
// You can make it Clear, Tinted or Frosted in Settings > Appearance > Dock glass.

/// The three ways the Liquid Glass look can be drawn.
enum LiquidLook: String, CaseIterable {
    case clear, tinted, frosted
    var title: String {
        switch self {
        case .clear: return "Clear"
        case .tinted: return "Tinted"
        case .frosted: return "Frosted"
        }
    }
    var detail: String {
        switch self {
        case .clear: return "Clear: see-through Liquid Glass, like MyNotch."
        case .tinted: return "Tinted: the glass takes on a colour you pick."
        case .frosted: return "Frosted: softer, more blurred glass."
        }
    }
}

/// The ready-made tint colours. "wallpaper" and "custom" are handled separately.
enum LiquidTint {
    static let swatches: [(id: String, name: String, colour: NSColor)] = [
        ("red", "Red", NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1)),
        ("orange", "Orange", NSColor(srgbRed: 1.0, green: 0.62, blue: 0.04, alpha: 1)),
        ("green", "Green", NSColor(srgbRed: 0.2, green: 0.78, blue: 0.35, alpha: 1)),
        ("blue", "Blue", NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1)),
        ("purple", "Purple", NSColor(srgbRed: 0.69, green: 0.32, blue: 0.87, alpha: 1)),
        ("white", "White", NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)),
        ("black", "Black", NSColor(srgbRed: 0.08, green: 0.08, blue: 0.09, alpha: 1)),
    ]
    static func colour(_ id: String) -> NSColor? { swatches.first { $0.id == id }?.colour }
}

/// Everything about how the Liquid Glass look is drawn right now.
struct LiquidStyle: Equatable {
    var look: LiquidLook = .clear
    var tint: NSColor? = nil
    var strength: Double = 0.35
    var shine: Double = 0.5
}

/// The Liquid Glass bar itself.
struct LiquidDockGlass: View {
    let cornerRadius: CGFloat
    var style: LiquidStyle

    static var hasGlassTint: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let tinted = style.look == .tinted ? style.tint : nil
        let glassTint = tinted?.withAlphaComponent(CGFloat(style.strength))
        // 0.5 = the normal edge, 0 = none, 1 = twice as bright
        let s = style.shine * 2
        GlassBackground(style: style.look == .frosted ? .clearGlass : .clearLiquid,
                        cornerRadius: cornerRadius, dark: true, tint: glassTint)
            .overlay {
                // Older Macs have no glass tint of their own, so lay the colour on top.
                if let tinted, !Self.hasGlassTint {
                    shape.fill(Color(nsColor: tinted).opacity(style.strength * 0.6)).allowsHitTesting(false)
                }
            }
            .overlay {
                if style.look == .frosted {
                    shape.fill(Color.white.opacity(0.05)).allowsHitTesting(false)
                }
            }
            .overlay(   // a fine glass edge, brightest along the bottom (as in MyNotch)
                shape.strokeBorder(LinearGradient(stops: [
                    .init(color: Color.white.opacity(min(1, 0.10 * s)), location: 0),
                    .init(color: Color.white.opacity(min(1, 0.04 * s)), location: 0.5),
                    .init(color: Color.white.opacity(min(1, 0.18 * s)), location: 1),
                ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false)
            )
    }
}
