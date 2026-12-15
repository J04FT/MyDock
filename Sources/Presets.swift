import SwiftUI
import AppKit

/// Presets: a whole dock setup (look, size, magnification, widgets and layout) saved
/// under a name, so you can switch between setups in one click.
final class PresetStore: ObservableObject {
    /// Your own presets, in the order you saved them.
    @Published private(set) var names: [String] = UserDefaults.standard.stringArray(forKey: "presetNames") ?? []

    /// Ready-made looks that come with MyDock.
    static let builtIns: [(name: String, symbol: String, values: [String: Any])] = [
        ("Apple Dock", "apple.logo", [
            "appearance": "native", "cornerRoundness": Double(DockUIState.nativeRoundness), "glassAmount": 0.5,
            "shineEdges": 0, "barPadding": 5.0, "iconSpacing": 0.0, "indicator": "dot", "markColour": "auto",
            "position": "bottom", "stackStyle": "grid", "launchAnimation": "bounce", "hideAnimation": "slide",
            "popupAnimation": "spring", "animationSpeed": 1.0, "tilesize": 48.0, "magnification": false,
        ]),
        ("Liquid Glass", "drop.fill", [
            "appearance": "realGlass", "liquidLook": "clear", "liquidShine": 0.5, "glassAmount": 0.5,
            "cornerRoundness": Double(DockUIState.nativeRoundness), "barPadding": 5.0, "iconSpacing": 0.0,
            "indicator": "dot", "markColour": "auto",
        ]),
        ("Clear Glass", "drop", [
            "appearance": "clearLiquid", "cornerRoundness": 0.34, "glassAmount": 0.3, "barPadding": 5.0,
            "iconSpacing": 2.0, "indicator": "line", "markColour": "white", "launchAnimation": "pulse",
            "popupAnimation": "pop",
        ]),
        ("Neon Night", "bolt.fill", [
            "appearance": "neon", "cornerRoundness": 0.5, "glassAmount": 0.5, "barPadding": 6.0,
            "iconSpacing": 4.0, "indicator": "glow", "markColour": "accent", "launchAnimation": "wiggle",
            "popupAnimation": "pop",
        ]),
        ("Minimal", "circle.dashed", [
            "appearance": "minimal", "iconSpacing": 6.0, "indicator": "bar", "markColour": "auto",
            "launchAnimation": "none", "hideAnimation": "fade", "popupAnimation": "fade",
        ]),
    ]

    func values(for name: String) -> [String: Any]? {
        (UserDefaults.standard.dictionary(forKey: "presets") ?? [:])[name] as? [String: Any]
    }

    func save(_ name: String, _ values: [String: Any]) {
        var all = UserDefaults.standard.dictionary(forKey: "presets") ?? [:]
        all[name] = values
        UserDefaults.standard.set(all, forKey: "presets")
        if !names.contains(name) { names.append(name) }
        UserDefaults.standard.set(names, forKey: "presetNames")
    }

    func delete(_ name: String) {
        var all = UserDefaults.standard.dictionary(forKey: "presets") ?? [:]
        all[name] = nil
        UserDefaults.standard.set(all, forKey: "presets")
        names.removeAll { $0 == name }
        UserDefaults.standard.set(names, forKey: "presetNames")
    }

    /// Everything about the current dock that a preset remembers.
    static func capture(ui: DockUIState, widgets: WidgetCenter, model: DockModel) -> [String: Any] {
        [
            "appearance": ui.appearance.rawValue, "cornerRoundness": Double(ui.cornerRoundness),
            "glassAmount": Double(ui.glassAmount), "shineEdges": ui.shineEdges.rawValue,
            "barPadding": Double(ui.barPadding), "iconSpacing": Double(ui.iconSpacing),
            "indicator": ui.indicator.rawValue, "markColour": ui.markColour.rawValue,
            "position": ui.position.rawValue, "stackStyle": ui.stackStyle.rawValue,
            "launchAnimation": ui.launchAnimation.rawValue, "hideAnimation": ui.hideAnimation.rawValue,
            "popupAnimation": ui.popupAnimation.rawValue, "animationSpeed": ui.animationSpeed,
            "showLabels": ui.showLabels, "magnifyRange": ui.magnifyRange, "magnifySpeed": ui.magnifySpeed,
            "tilesize": Double(model.tileSize), "largesize": Double(model.largeSize),
            "magnification": model.magnification,
            // Liquid Glass choices.
            "liquidLook": ui.liquidLook.rawValue, "liquidTint": ui.liquidTint,
            "liquidTintStrength": ui.liquidTintStrength, "liquidShine": ui.liquidShine,
            // Animated background.
            "animatedBgOn": ui.animatedBgOn, "bgMotion": ui.bgMotion.rawValue, "bgPalette": ui.bgPalette.rawValue,
            "bgSpeed": ui.bgSpeed, "bgStrength": ui.bgStrength,
            // Widgets and where everything sits.
            "widgets": widgets.enabled.map(\.rawValue), "wideWidgets": widgets.wide.map(\.rawValue),
            "widgetTheme": widgets.theme.rawValue, "widgetAnchors": widgets.anchors,
            "dockItemOrder": widgets.itemOrder, "dockDividers": widgets.dividers,
            "dockFloatOrder": widgets.floatOrder,
        ]
    }

    /// The things only your own presets remember (the built-in ones just change the
    /// look): which apps, folders and files are in the dock, your collections, how each
    /// folder opens, recent apps and window previews.
    static let fullKeys = ["myDockKept", "myDockRemoved", "myDockKeptOthers", "myDockRemovedOthers",
                           "collections", "stackStyles", "showRecents", "windowPreviews",
                           "previewScale", "previewDelay", "previewTitles", "previewButtons"]

    /// Everything, for saving one of your own presets.
    static func captureFull(ui: DockUIState, widgets: WidgetCenter, model: DockModel) -> [String: Any] {
        var v = capture(ui: ui, widgets: widgets, model: model)
        model.saveCollections()
        for key in fullKeys {
            if let value = UserDefaults.standard.object(forKey: key) { v[key] = value }
        }
        v["full"] = true
        return v
    }

    /// True while a preset is being applied, so a quick second click can't pile on top.
    private static var applying = false

    /// Switches the dock to a preset. Anything the preset doesn't mention stays as it is.
    /// Done in steps (look first, then layout, then the heavy reload) so the dock never
    /// redraws everything at once, and numbers are range-checked so an old or odd preset
    /// can't leave the dock tiny, huge or frozen.
    static func apply(_ v: [String: Any], ui: DockUIState, widgets: WidgetCenter, app: AppDelegate) {
        guard !applying else { return }
        applying = true

        func num(_ k: String, _ range: ClosedRange<Double>? = nil) -> Double? {
            guard let d = (v[k] as? NSNumber)?.doubleValue, d.isFinite else { return nil }
            return range.map { min(max(d, $0.lowerBound), $0.upperBound) } ?? d
        }
        func str(_ k: String) -> String? { v[k] as? String }
        func list(_ k: String) -> [String]? { v[k] as? [String] }

        // Step 1: the look, with no animation (animating between two glass types is what flickers).
        if let a = str("appearance").flatMap(DockAppearance.init(rawValue:)), a != ui.appearance { ui.appearance = a }
        if let s = str("liquidLook").flatMap(LiquidLook.init(rawValue:)), s != ui.liquidLook { ui.liquidLook = s }
        if let s = str("liquidTint"), s != ui.liquidTint { ui.liquidTint = s }
        if let n = num("liquidTintStrength", 0...1) { ui.liquidTintStrength = n }
        if let n = num("liquidShine", 0...1) { ui.liquidShine = n }
        if let b = v["animatedBgOn"] as? Bool, b != ui.animatedBgOn { ui.animatedBgOn = b }
        if let s = str("bgMotion").flatMap(BackgroundMotion.init(rawValue:)) { ui.bgMotion = s }
        if let s = str("bgPalette").flatMap(BackgroundPalette.init(rawValue:)) { ui.bgPalette = s }
        if let n = num("bgSpeed", 0...10) { ui.bgSpeed = n }
        if let n = num("bgStrength", 0...1) { ui.bgStrength = n }

        // Step 2: shapes, spacing and behaviour, on the next turn of the run loop.
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.25)) {
                if let n = num("cornerRoundness", 0...1) { ui.cornerRoundness = CGFloat(n) }
                if let n = num("glassAmount", 0...1) { ui.glassAmount = CGFloat(n) }
                if let n = num("shineEdges"), let s = ShineEdges(rawValue: Int(n)) { ui.shineEdges = s }
                if let n = num("barPadding", 0...40) { ui.barPadding = CGFloat(n) }
                if let n = num("iconSpacing", 0...40) { ui.iconSpacing = CGFloat(n) }
                if let s = str("indicator").flatMap(IndicatorStyle.init(rawValue:)) { ui.indicator = s }
                if let s = str("markColour").flatMap(MarkColour.init(rawValue:)) { ui.markColour = s }
                if let s = str("position").flatMap(DockPosition.init(rawValue:)) { ui.position = s }
                if let s = str("stackStyle").flatMap(StackStyle.init(rawValue:)) { ui.stackStyle = s }
                if let s = str("launchAnimation").flatMap(LaunchAnimation.init(rawValue:)) { ui.launchAnimation = s }
                if let s = str("hideAnimation").flatMap(HideAnimation.init(rawValue:)) { ui.hideAnimation = s }
                if let s = str("popupAnimation").flatMap(PopupAnimation.init(rawValue:)) { ui.popupAnimation = s }
                if let n = num("animationSpeed", 0.1...5) { ui.animationSpeed = n }
                if let b = v["showLabels"] as? Bool { ui.showLabels = b }
                if let n = num("magnifyRange", 0...20) { ui.magnifyRange = n }
                if let n = num("magnifySpeed", 0...20) { ui.magnifySpeed = n }
            }
        }

        // Step 3: widgets and order, a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeInOut(duration: 0.25)) {
                if let l = list("widgets") { widgets.enabled = l.compactMap(WidgetKind.init(rawValue:)) }
                if let l = list("wideWidgets") { widgets.wide = Set(l.compactMap(WidgetKind.init(rawValue:))) }
                if let s = str("widgetTheme").flatMap(WidgetTheme.init(rawValue:)) { widgets.theme = s }
                if let d = v["widgetAnchors"] as? [String: String] { widgets.anchors = d }
                if let l = list("dockItemOrder") { widgets.itemOrder = l }
                if let l = list("dockDividers") { widgets.dividers = l }
                if let l = list("dockFloatOrder") { widgets.floatOrder = l }
            }
        }

        // Step 4: your own presets also bring back apps, folders and collections (the heavy part).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            if v["full"] as? Bool == true {
                let d = UserDefaults.standard
                for key in fullKeys {
                    if let value = v[key] { d.set(value, forKey: key) } else { d.removeObject(forKey: key) }
                }
                if let b = v["showRecents"] as? Bool { ui.showRecents = b }
                if let b = v["windowPreviews"] as? Bool { ui.windowPreviews = b }
                if let n = num("previewScale", 0.1...5) { ui.previewScale = n }
                if let n = num("previewDelay", 0...5) { ui.previewDelay = n }
                if let b = v["previewTitles"] as? Bool { ui.previewTitles = b }
                if let b = v["previewButtons"] as? Bool { ui.previewButtons = b }
                ui.openStack = nil
                app.model.collections = DockModel.loadCollections()
                app.model.reload()
            }
            // Size and magnification belong to the Apple Dock's settings.
            if let n = num("tilesize", 16...128) { app.setDockSetting("tilesize", NSNumber(value: n)) }
            if let n = num("largesize", 16...128) { app.setDockSetting("largesize", NSNumber(value: n)) }
            if let b = v["magnification"] as? Bool { app.setDockSetting("magnification", NSNumber(value: b)) }
            app.updateAppearanceItems()
            applying = false
        }
    }
}

/// Settings > Appearance > Presets.
struct PresetsSection: View {
    @ObservedObject var store: PresetStore
    let apply: ([String: Any]) -> Void
    let saveCurrent: () -> Void

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PresetStore.builtIns, id: \.name) { preset in
                        card(preset.name, symbol: preset.symbol) { apply(preset.values) }
                    }
                    ForEach(store.names, id: \.self) { name in
                        card(name, symbol: "person.crop.square") {
                            if let v = store.values(for: name) { apply(v) }
                        }
                        .contextMenu {
                            Button("Update with Current Dock") { saveCurrentAs(name) }
                            Button("Delete “\(name)”") { store.delete(name) }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            HStack {
                Text("Built-in presets change the look only. Yours save the whole dock: look, apps, folders, collections and widgets. Right-click one of yours to update or delete it.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Save Current Dock…", action: saveCurrent)
            }
        } header: {
            Text("Presets")
        }
    }

    // Filled in by the settings page (needs the app to read the current setup).
    var saveCurrentAs: (String) -> Void = { _ in }

    private func card(_ name: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.15)))
                Text(name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .frame(width: 84)
            }
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
