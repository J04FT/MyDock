import AppKit
import SwiftUI
import CoreImage

// ======================= Pre-made icon styles =======================
// Ready-made looks for every icon in the dock, made by MyDock from each app's own icon
// (nothing to download, and the apps themselves aren't changed):
//  Normal, Mono (black and white), Tinted (one colour), Clear (see-through, like glass) and Dim.
// Pick one in Settings > Appearance > App icons. Right-click an app > MyDock > Keep Normal Icon
// to leave that one app alone.

enum IconStyle: String, CaseIterable {
    case normal, mono, tinted, clear, dim
    var title: String {
        switch self {
        case .normal: return "Normal"
        case .mono: return "Mono"
        case .tinted: return "Tinted"
        case .clear: return "Clear"
        case .dim: return "Dim"
        }
    }
    var detail: String {
        switch self {
        case .normal: return "Each app's own icon."
        case .mono: return "Black and white icons."
        case .tinted: return "Every icon in one colour you pick."
        case .clear: return "Pale, see-through icons that suit Liquid Glass."
        case .dim: return "Darker icons, easy on the eyes at night."
        }
    }
}

final class IconStyler: ObservableObject {
    static let shared = IconStyler()
    private let store = UserDefaults.standard

    @Published var style: IconStyle = IconStyle(rawValue: UserDefaults.standard.string(forKey: "iconStyle") ?? "") ?? .normal {
        didSet { store.set(style.rawValue, forKey: "iconStyle"); changed() }
    }
    /// A colour id from LiquidTint.swatches, or "custom" (the colour picked in Appearance).
    @Published var tint: String = UserDefaults.standard.string(forKey: "iconTint") ?? "blue" {
        didSet { store.set(tint, forKey: "iconTint"); changed() }
    }
    @Published var customTint: NSColor = IconStyler.savedCustom() {
        didSet {
            let c = customTint.usingColorSpace(.sRGB) ?? customTint
            store.set([Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)], forKey: "iconTintCustom")
            changed()
        }
    }
    /// How strong the style is: 0.2 = a hint, 1 = full.
    @Published var strength: Double = UserDefaults.standard.object(forKey: "iconStyleStrength") as? Double ?? 1 {
        didSet { store.set(strength, forKey: "iconStyleStrength"); changed() }
    }
    /// Apps (by path) that keep their normal icon.
    @Published private(set) var skipped: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "iconStyleSkip") ?? [])

    /// Tells the dock to draw its icons again (set up by AppDelegate).
    var onChange: () -> Void = {}

    private var cache: [String: NSImage] = [:]
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    private static func savedCustom() -> NSColor {
        if let rgb = UserDefaults.standard.array(forKey: "iconTintCustom") as? [Double], rgb.count == 3 {
            return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        }
        return NSColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 1)
    }

    var tintColour: NSColor { tint == "custom" ? customTint : (LiquidTint.colour(tint) ?? customTint) }

    private func changed() {
        cache = [:]
        onChange()
    }

    func clearCache() { cache = [:] }

    func isSkipped(_ path: String) -> Bool { skipped.contains(path) }

    func setSkipped(_ path: String, _ skip: Bool) {
        if skip { skipped.insert(path) } else { skipped.remove(path) }
        store.set(Array(skipped), forKey: "iconStyleSkip")
        changed()
    }

    /// The icon in the chosen style (cached, so each icon is only made once).
    func apply(to image: NSImage, key: String, path: String) -> NSImage {
        guard style != .normal, !skipped.contains(path) else { return image }
        if let hit = cache[key] { return hit }
        let made = render(image, style: style)
        cache[key] = made
        return made
    }

    /// Makes one icon in a style. Also used by the Settings preview.
    func render(_ image: NSImage, style: IconStyle) -> NSImage {
        guard style != .normal else { return image }
        var rect = NSRect(x: 0, y: 0, width: 256, height: 256)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return image }
        let original = CIImage(cgImage: cg)
        var ci = original
        let grey = original.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0])
        switch style {
        case .normal:
            break
        case .mono:
            ci = grey.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.08])
        case .tinted:
            let c = tintColour.usingColorSpace(.sRGB) ?? tintColour
            ci = grey.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.08])
                .applyingFilter("CIColorMonochrome", parameters: [
                    kCIInputColorKey: CIColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent),
                    kCIInputIntensityKey: 1.0,
                ])
        case .clear:
            ci = grey.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.22, kCIInputContrastKey: 0.85])
                .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.72)])
        case .dim:
            ci = original.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -1.1])
        }
        // Strength: blend the style with the normal icon.
        if strength < 0.99 {
            ci = original.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: ci, kCIInputTimeKey: strength,
            ])
        }
        guard let out = context.createCGImage(ci, from: original.extent) else { return image }
        return NSImage(cgImage: out, size: image.size)
    }
}

/// Settings > Appearance > App icons.
struct IconStyleSettings: View {
    @ObservedObject var styler = IconStyler.shared
    @ObservedObject var model: DockModel

    /// A few of your own dock icons for the previews.
    private var samples: [NSImage] {
        Array(model.pinned.filter { $0.kind == .app }.prefix(4)).map { model.baseIcon(for: $0) }
    }

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 10)], spacing: 10) {
                ForEach(IconStyle.allCases, id: \.self) { s in
                    card(s)
                }
            }
            .padding(.vertical, 4)
            if styler.style == .tinted {
                LabeledContent("Colour") {
                    HStack(spacing: 8) {
                        ForEach(LiquidTint.swatches.indices, id: \.self) { i in
                            swatch(LiquidTint.swatches[i].id, LiquidTint.swatches[i].name,
                                   Color(nsColor: LiquidTint.swatches[i].colour))
                        }
                        swatch("custom", "Pick your own colour", Color(nsColor: styler.customTint))
                    }
                }
                if styler.tint == "custom" {
                    ColorPicker("Your colour",
                                selection: Binding(get: { Color(nsColor: styler.customTint) },
                                                   set: { styler.customTint = NSColor($0) }),
                                supportsOpacity: false)
                }
            }
            if styler.style != .normal {
                LabeledContent("Strength") {
                    HStack {
                        Text("A hint").font(.caption)
                        Slider(value: $styler.strength, in: 0.2...1, step: 0.1)
                        Text("Full").font(.caption)
                    }
                }
            }
        } header: {
            Text("App icons")
        } footer: {
            Text(styler.style.detail + " To leave one app alone, right-click it and choose MyDock > Keep Normal Icon.")
                .foregroundStyle(.secondary)
        }
    }

    private func card(_ s: IconStyle) -> some View {
        let picked = styler.style == s
        return Button { styler.style = s } label: {
            VStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(samples.indices, id: \.self) { i in
                        Image(nsImage: styler.render(samples[i], style: s))
                            .resizable().interpolation(.high)
                            .frame(width: 22, height: 22)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.35)))
                Text(s.title).font(.caption.weight(picked ? .semibold : .regular))
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(picked ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: picked ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(s.detail)
    }

    private func swatch(_ id: String, _ name: String, _ colour: Color) -> some View {
        let picked = styler.tint == id
        return Button { styler.tint = id } label: {
            ZStack {
                Circle().fill(colour)
                if id == "custom" {
                    Image(systemName: "eyedropper").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 22, height: 22)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2).padding(-3).opacity(picked ? 1 : 0))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
    }
}
