import SwiftUI
import AppKit

// ======================= Widget popup styles =======================
// How each widget's popup looks (Settings > Widgets > Customise… > Popup style):
//  Match widget: follows the design you picked for the widget (Line art, Bold, Poster…)
//  Styled: solid dark, like a little app window
//  Glass: the dock's Liquid Glass
//  Line art, Bold, Poster, Minimal: pick one of those directly
//  Same as dock: the dock's own look (how popups looked before)

enum PopupStyle: String, CaseIterable {
    case match, styled, glass, lineArt, bold, poster, minimal, dock
    var title: String {
        switch self {
        case .match: return "Match widget"
        case .styled: return "Styled"
        case .glass: return "Glass"
        case .lineArt: return "Line art"
        case .bold: return "Bold"
        case .poster: return "Poster"
        case .minimal: return "Minimal"
        case .dock: return "Same as dock"
        }
    }
    var detail: String {
        switch self {
        case .match: return "Follows the design you picked for this widget."
        case .styled: return "Solid dark, like a little app window."
        case .glass: return "The dock's Liquid Glass."
        case .lineArt: return "Dark, with a thick rounded line in the widget's colour."
        case .bold: return "Filled with the widget's colour."
        case .poster: return "The widget's colour fading into black, with big text."
        case .minimal: return "Plain black, nothing extra."
        case .dock: return "The same look as the dock."
        }
    }
}

/// Everything a popup needs to draw itself in its style.
struct PopupSkin {
    var style: PopupStyle = .dock
    var accent: Color = .accentColor
    var font: WidgetFont = .rounded
    var lineWidth: CGFloat = 3

    /// The popup's own fonts follow the widget's font choice.
    func text(_ size: CGFloat, bold: Bool = false) -> Font {
        style == .dock ? .system(size: size, weight: bold ? .semibold : .regular) : font.font(size, bold: bold)
    }
    /// Line art draws controls as thick outlines.
    var outlined: Bool { style == .lineArt }
}

private struct PopupSkinKey: EnvironmentKey {
    static let defaultValue = PopupSkin()
}

extension EnvironmentValues {
    var popupSkin: PopupSkin {
        get { self[PopupSkinKey.self] }
        set { self[PopupSkinKey.self] = newValue }
    }
}

final class PopupStyles: ObservableObject {
    static let shared = PopupStyles()

    /// widget kind -> style
    @Published var styles: [String: String] = UserDefaults.standard.dictionary(forKey: "popupStyles") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(styles, forKey: "popupStyles") }
    }
    /// One style for every widget popup.
    @Published var synced: Bool = UserDefaults.standard.bool(forKey: "popupStylesSynced") {
        didSet { UserDefaults.standard.set(synced, forKey: "popupStylesSynced") }
    }

    func style(for kind: WidgetKind) -> PopupStyle {
        let key = synced ? "all" : kind.rawValue
        return PopupStyle(rawValue: styles[key] ?? "") ?? .match
    }

    func set(_ style: PopupStyle, for kind: WidgetKind) {
        styles[synced ? "all" : kind.rawValue] = style.rawValue
    }

    /// The style to draw, with "Match widget" worked out from the widget's design.
    func skin(for kind: WidgetKind) -> PopupSkin {
        let look = WidgetLooks.shared.look(for: kind)
        var s = PopupSkin()
        s.accent = WidgetLook.swatch(look.colour, for: kind)
        s.font = look.font
        s.lineWidth = CGFloat(max(2, min(6, look.lineWidth / 3)))
        var style = self.style(for: kind)
        if style == .match {
            switch look.design {
            case .classic, .ring: style = .styled
            case .lineArt: style = .lineArt
            case .bold: style = .bold
            case .minimal: style = .minimal
            case .glass: style = .glass
            case .poster: style = .poster
            }
        }
        s.style = style
        return s
    }
}

/// The popup's background in its style.
struct PopupBackground: View {
    let skin: PopupSkin
    let look: DockLook
    var cornerRadius: CGFloat = 24

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch skin.style {
        case .dock, .match:
            DockBackground(appearance: look.appearance, cornerRadius: cornerRadius,
                           variant: look.variant, scrim: look.scrim, subdued: look.subdued)
        case .styled:
            shape.fill(Color(white: 0.09))
                .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        case .glass:
            LiquidDockGlass(cornerRadius: cornerRadius, style: DockUIState.currentLiquid)
                .overlay(shape.fill(Color.black.opacity(0.18)))
        case .lineArt:
            shape.fill(Color(white: 0.06))
                .overlay(shape.strokeBorder(skin.accent, lineWidth: skin.lineWidth))
        case .bold:
            shape.fill(LinearGradient(colors: [skin.accent, skin.accent.opacity(0.7)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(shape.fill(Color.black.opacity(0.18)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        case .poster:
            shape.fill(LinearGradient(stops: [
                .init(color: skin.accent, location: 0),
                .init(color: skin.accent.opacity(0.45), location: 0.35),
                .init(color: Color(white: 0.05), location: 0.8),
            ], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        case .minimal:
            shape.fill(Color.black.opacity(0.9))
        }
    }
}

/// A play/pause/skip style button that suits the popup style.
struct SkinButton: View {
    let symbol: String
    var big = false
    let action: () -> Void
    @Environment(\.popupSkin) private var skin

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: big ? 24 : 17, weight: .bold))
                .frame(width: big ? 50 : 40, height: big ? 50 : 40)
                .background {
                    if skin.outlined {
                        Circle().strokeBorder(skin.accent, lineWidth: skin.lineWidth)
                    } else if big {
                        Circle().fill(skin.style == .bold || skin.style == .poster ? Color.white.opacity(0.22) : Color.white.opacity(0.12))
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(DockButtonStyle())
    }
}

/// A thin bar showing how far along something is (the song, for example).
struct SkinProgress: View {
    let fraction: Double
    var seek: ((Double) -> Void)? = nil
    @Environment(\.popupSkin) private var skin

    var body: some View {
        GeometryReader { g in
            let h: CGFloat = skin.outlined ? max(4, skin.lineWidth) : 4
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2))
                Capsule().fill(skin.style == .bold || skin.style == .poster || skin.style == .dock ? Color.white : skin.accent)
                    .frame(width: max(h, g.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
            .frame(height: h)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                seek?(Double(v.location.x / max(1, g.size.width)))
            })
        }
        .frame(height: 14)
    }
}

/// Settings > Widgets > Customise… > Popup style.
struct PopupStyleOption: View {
    let kind: WidgetKind
    @ObservedObject var styles = PopupStyles.shared
    @ObservedObject var looks = WidgetLooks.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                ForEach(PopupStyle.allCases, id: \.self) { s in
                    card(s)
                }
            }
            Toggle("Use this style for every widget's popup", isOn: $styles.synced)
            Text(styles.style(for: kind).detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func card(_ s: PopupStyle) -> some View {
        let picked = styles.style(for: kind) == s
        var skin = PopupStyles.shared.skin(for: kind)
        if s != .match { skin.style = s }
        return Button { styles.set(s, for: kind) } label: {
            VStack(spacing: 6) {
                ZStack {
                    PopupBackground(skin: skin, look: DockLook(appearance: DockAppearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .realGlass, variant: -1, scrim: false, subdued: false),
                                    cornerRadius: 10)
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(Color.white.opacity(0.9)).frame(width: 40, height: 5)
                        Capsule().fill(Color.white.opacity(0.5)).frame(width: 60, height: 4)
                        Capsule().fill(skin.style == .lineArt ? skin.accent : Color.white.opacity(0.7)).frame(width: 52, height: 4)
                    }
                }
                .frame(height: 52)
                .background(LinearGradient(colors: [Color(red: 0.25, green: 0.4, blue: 0.75), Color(red: 0.5, green: 0.35, blue: 0.7)],
                                           startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(s.title).font(.caption.weight(picked ? .semibold : .regular))
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(picked ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: picked ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(s.detail)
    }
}
