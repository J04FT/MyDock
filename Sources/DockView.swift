import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Collects where each icon is in the window, so a stack can open right above it.
struct TileFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// Hover and magnification state. Kept in a class (not @State) so it builds
/// with just the Command Line Tools, no Xcode needed.
/// Looks you can pick from the menu bar.
enum DockAppearance: String, CaseIterable {
    case realGlass, native, clearLiquid, clearGlass, frosted
    case smoked, tinted, gradient, solidDark, solidLight, outline, neon, minimal
    /// Apple Dock sizes/spacing and pointer-style labels
    var tahoeLayout: Bool { self == .native || self == .clearLiquid || self == .realGlass }
    var title: String {
        switch self {
        case .native: return "Apple Dock"
        case .clearLiquid: return "Clear Liquid Glass"
        case .clearGlass: return "Frosted Glass"
        case .frosted: return "Classic Blur"
        case .realGlass: return "Liquid Glass"
        case .smoked: return "Smoked Glass"
        case .tinted: return "Tinted Glass"
        case .gradient: return "Gradient"
        case .solidDark: return "Solid Dark"
        case .solidLight: return "Solid Light"
        case .outline: return "Outline"
        case .neon: return "Neon"
        case .minimal: return "Minimal"
        }
    }
}

/// Everything about the dock's chosen look, so popups can match it.
struct DockLook {
    var appearance: DockAppearance
    var variant: Int
    var scrim: Bool
    var subdued: Bool
}

/// The little mark under apps that are open.
enum IndicatorStyle: String, CaseIterable {
    case dot, line, glow, bar, none
    var title: String {
        switch self {
        case .dot: return "Dot"
        case .line: return "Line"
        case .glow: return "Glow"
        case .bar: return "Under-bar"
        case .none: return "None"
        }
    }
}

/// Colour of the open-app mark.
enum MarkColour: String, CaseIterable {
    case auto, accent, white, blue, green, orange, pink
    var title: String { self == .auto ? "Auto" : (self == .accent ? "Accent" : rawValue.capitalized) }
    var color: Color {
        switch self {
        case .auto: return Color.primary.opacity(0.8)
        case .accent: return .accentColor
        case .white: return .white
        case .blue: return .blue
        case .green: return .green
        case .orange: return .orange
        case .pink: return .pink
        }
    }
    /// The colour picked in Settings (read straight from saved settings, so any view can use it).
    static var current: MarkColour {
        MarkColour(rawValue: UserDefaults.standard.string(forKey: "markColour") ?? "") ?? .auto
    }
}

/// What an app's icon does while the app is opening.
enum LaunchAnimation: String, CaseIterable {
    case bounce, jelly, spin, glow, pulse, wiggle, none
    var title: String {
        switch self {
        case .bounce: return "Bounce"
        case .jelly: return "Jelly"
        case .spin: return "Spin"
        case .glow: return "Glow bounce"
        case .pulse: return "Pulse"
        case .wiggle: return "Wiggle"
        case .none: return "None"
        }
    }
}

/// How the dock goes away when it auto-hides.
enum HideAnimation: String, CaseIterable {
    case slide, fade, slideFade
    var title: String {
        switch self {
        case .slide: return "Slide"
        case .fade: return "Fade"
        case .slideFade: return "Slide and fade"
        }
    }
}

/// How folder, collection and widget popups open.
enum PopupAnimation: String, CaseIterable {
    case spring, pop, fade, slide
    var title: String {
        switch self {
        case .spring: return "Grow"
        case .pop: return "Pop"
        case .fade: return "Fade"
        case .slide: return "Slide up"
        }
    }
    var startScale: CGFloat {
        switch self {
        case .spring: return 0.6
        case .pop: return 0.2
        case .fade, .slide: return 1
        }
    }
    var startOffset: CGFloat { self == .slide ? 24 : 0 }
    func animation(speed: Double) -> Animation {
        let k = max(0.25, speed)
        switch self {
        case .spring: return .spring(response: 0.28 / k, dampingFraction: 0.78)
        case .pop: return .spring(response: 0.34 / k, dampingFraction: 0.55)
        case .fade: return .easeOut(duration: 0.2 / k)
        case .slide: return .easeOut(duration: 0.26 / k)
        }
    }
    static var current: PopupAnimation {
        PopupAnimation(rawValue: UserDefaults.standard.string(forKey: "popupAnimation") ?? "") ?? .spring
    }
    static var currentSpeed: Double {
        UserDefaults.standard.object(forKey: "animationSpeed") as? Double ?? 1
    }
}

final class DockUIState: ObservableObject {
    private static let defaults = UserDefaults.standard
    private static func number(_ key: String, _ fallback: Double) -> Double {
        defaults.object(forKey: key) as? Double ?? fallback
    }
    private static func flag(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? fallback
    }

    // MARK: Settings from Settings > Appearance and Settings > Behaviour

    /// Space above and below the icons inside the bar (smaller = icons fill more of the bar).
    @Published var barPadding: CGFloat = CGFloat(DockUIState.number("barPadding", 5)) {
        didSet { Self.defaults.set(Double(barPadding), forKey: "barPadding") }
    }
    /// How round the bar's ends are, as a share of its height (0 = square, 0.5 = fully round).
    /// The default matches the real Apple Dock.
    /// The real Tahoe Dock's corner curve (measured from a screenshot of it: about a quarter of its height).
    static let nativeRoundness: CGFloat = 0.26
    /// The old "Apple" value (0.46) was too round; anyone still on it moves to the new one.
    private static func savedRoundness() -> CGFloat {
        let saved = number("cornerRoundness", Double(nativeRoundness))
        return abs(saved - 0.46) < 0.001 ? nativeRoundness : CGFloat(saved)
    }
    @Published var cornerRoundness: CGFloat = DockUIState.savedRoundness() {
        didSet { Self.defaults.set(Double(cornerRoundness), forKey: "cornerRoundness") }
    }
    /// Gap between the dock and the bottom of the screen.
    @Published var edgeGap: CGFloat = CGFloat(DockUIState.number("edgeGap", 2)) {
        didSet { Self.defaults.set(Double(edgeGap), forKey: "edgeGap") }
    }
    /// How long the pointer must rest on the bottom edge before the hidden dock appears.
    @Published var showDelay: Double = DockUIState.number("showDelay", 0.08) {
        didSet { Self.defaults.set(showDelay, forKey: "showDelay") }
    }
    /// How long after the pointer leaves before the dock hides.
    @Published var hideDelay: Double = DockUIState.number("hideDelay", 0.3) {
        didSet { Self.defaults.set(hideDelay, forKey: "hideDelay") }
    }
    /// How long the slide in and out takes.
    @Published var slideDuration: Double = DockUIState.number("slideDuration", 0.25) {
        didSet { Self.defaults.set(slideDuration, forKey: "slideDuration") }
    }
    /// How many icons either side of the pointer grow when magnifying.
    @Published var magnifyRange: Double = DockUIState.number("magnifyRange", 2.6) {
        didSet { Self.defaults.set(magnifyRange, forKey: "magnifyRange") }
    }
    /// How quickly icons grow and shrink back.
    @Published var magnifySpeed: Double = DockUIState.number("magnifySpeed", 0.18) {
        didSet { Self.defaults.set(magnifySpeed, forKey: "magnifySpeed") }
    }
    @Published var bounceOnLaunch: Bool = DockUIState.flag("bounceOnLaunch", true) {
        didSet { Self.defaults.set(bounceOnLaunch, forKey: "bounceOnLaunch") }
    }
    @Published var showLabels: Bool = DockUIState.flag("showLabels", true) {
        didSet { Self.defaults.set(showLabels, forKey: "showLabels") }
    }
    // Feature switches (Settings > Features). Turning one off hides it and its settings.
    @Published var showBadges: Bool = DockUIState.flag("showBadges", true) {
        didSet { Self.defaults.set(showBadges, forKey: "showBadges") }
    }
    @Published var dropBoxOn: Bool = DockUIState.flag("dropBoxOn", true) {
        didSet { Self.defaults.set(dropBoxOn, forKey: "dropBoxOn") }
    }
    @Published var dividersOn: Bool = DockUIState.flag("dividersOn", true) {
        didSet { Self.defaults.set(dividersOn, forKey: "dividersOn") }
    }
    @Published var collectionsOn: Bool = DockUIState.flag("collectionsOn", true) {
        didSet { Self.defaults.set(collectionsOn, forKey: "collectionsOn") }
    }
    @Published var widgetsOn: Bool = DockUIState.flag("widgetsOn", true) {
        didSet { Self.defaults.set(widgetsOn, forKey: "widgetsOn") }
    }
    /// Keep the Apple Dock from popping up in full-screen apps (AppleDockGuard.swift).
    @Published var fullScreenGuardOn: Bool = DockUIState.flag("fullScreenGuardOn", true) {
        didSet { Self.defaults.set(fullScreenGuardOn, forKey: "fullScreenGuardOn") }
    }
    /// Tint the dock with your wallpaper's main colour (Settings > Features).
    @Published var wallpaperTintOn: Bool = DockUIState.flag("wallpaperTintOn", false) {
        didSet { Self.defaults.set(wallpaperTintOn, forKey: "wallpaperTintOn") }
    }
    @Published var wallpaperTintAmount: Double = DockUIState.number("wallpaperTintAmount", 0.35) {
        didSet { Self.defaults.set(wallpaperTintAmount, forKey: "wallpaperTintAmount") }
    }
    /// The wallpaper's main colour right now (worked out in WallpaperTint.swift).
    @Published var wallpaperColour: NSColor? = nil {
        didSet { Self.lastWallpaperColour = wallpaperColour }
    }
    /// Tint with a colour you pick instead of the wallpaper's (handy for black and white
    /// or animated wallpapers, where the wallpaper's colour is just grey).
    @Published var tintCustom: Bool = DockUIState.flag("tintCustom", false) {
        didSet { Self.defaults.set(tintCustom, forKey: "tintCustom") }
    }
    @Published var customTintColour: NSColor = DockUIState.savedTintColour() {
        didSet {
            let c = customTintColour.usingColorSpace(.sRGB) ?? customTintColour
            Self.defaults.set([Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)],
                              forKey: "tintCustomColour")
        }
    }
    private static func savedTintColour() -> NSColor {
        if let rgb = UserDefaults.standard.array(forKey: "tintCustomColour") as? [Double], rgb.count == 3 {
            return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        }
        return NSColor(srgbRed: 0.2, green: 0.45, blue: 1, alpha: 1)
    }
    /// The colour the dock is tinted with right now.
    var tintColour: NSColor? { tintCustom ? customTintColour : wallpaperColour }
    /// Dragging a file over the dock lights up the apps that can open it.
    @Published var dragHighlightOn: Bool = DockUIState.flag("dragHighlightOn", true) {
        didSet { Self.defaults.set(dragHighlightOn, forKey: "dragHighlightOn") }
    }
    /// While a file is dragged over the dock: the apps (paths) that can open it.
    @Published var dragOpeners: Set<String>? = nil
    /// The little pointer (tail) under app names.
    @Published var labelPointer: Bool = DockUIState.flag("labelPointer", true) {
        didSet { Self.defaults.set(labelPointer, forKey: "labelPointer") }
    }
    /// Show pictures of an app's windows when you hover its icon.
    @Published var windowPreviews: Bool = DockUIState.flag("windowPreviews", true) {
        didSet { Self.defaults.set(windowPreviews, forKey: "windowPreviews") }
    }
    /// Window preview size (1 = normal), wait before they open, names and buttons.
    @Published var previewScale: Double = DockUIState.number("previewScale", 1) {
        didSet { Self.defaults.set(previewScale, forKey: "previewScale") }
    }
    @Published var previewDelay: Double = DockUIState.number("previewDelay", 0.7) {
        didSet { Self.defaults.set(previewDelay, forKey: "previewDelay") }
    }
    @Published var previewTitles: Bool = DockUIState.flag("previewTitles", true) {
        didSet { Self.defaults.set(previewTitles, forKey: "previewTitles") }
    }
    @Published var previewButtons: Bool = DockUIState.flag("previewButtons", true) {
        didSet { Self.defaults.set(previewButtons, forKey: "previewButtons") }
    }
    /// Show recently used apps in their own section near the Bin, like the Apple Dock.
    /// Starts out matching the Apple Dock's own "Show suggested and recent apps" setting.
    @Published var showRecents: Bool = DockUIState.flag("showRecents",
        (CFPreferencesCopyAppValue("show-recents" as CFString, "com.apple.dock" as CFString) as? Bool) ?? true) {
        didSet { Self.defaults.set(showRecents, forKey: "showRecents") }
    }
    @Published var indicator: IndicatorStyle =
        IndicatorStyle(rawValue: UserDefaults.standard.string(forKey: "indicator") ?? "") ?? .dot {
        didSet { Self.defaults.set(indicator.rawValue, forKey: "indicator") }
    }

    @Published var markColour: MarkColour = MarkColour.current {
        didSet { Self.defaults.set(markColour.rawValue, forKey: "markColour") }
    }
    /// What icons do while their app opens (starts from the old bounce on/off choice).
    @Published var launchAnimation: LaunchAnimation =
        LaunchAnimation(rawValue: UserDefaults.standard.string(forKey: "launchAnimation") ?? "")
        ?? (DockUIState.flag("bounceOnLaunch", true) ? .bounce : .none) {
        didSet { Self.defaults.set(launchAnimation.rawValue, forKey: "launchAnimation") }
    }
    @Published var hideAnimation: HideAnimation =
        HideAnimation(rawValue: UserDefaults.standard.string(forKey: "hideAnimation") ?? "") ?? .slide {
        didSet { Self.defaults.set(hideAnimation.rawValue, forKey: "hideAnimation") }
    }
    @Published var popupAnimation: PopupAnimation = PopupAnimation.current {
        didSet { Self.defaults.set(popupAnimation.rawValue, forKey: "popupAnimation") }
    }
    /// 1 = normal. Bigger is faster (opening bounces and popups).
    @Published var animationSpeed: Double = DockUIState.number("animationSpeed", 1) {
        didSet { Self.defaults.set(animationSpeed, forKey: "animationSpeed") }
    }

    /// Puts every Behaviour setting back to how it started.
    func resetBehaviour() {
        showDelay = 0.08; hideDelay = 0.3; slideDuration = 0.25
        magnifyRange = 2.6; magnifySpeed = 0.18
        bounceOnLaunch = true; showLabels = true; labelPointer = true; edgeGap = 2
        launchAnimation = .bounce; hideAnimation = .slide; popupAnimation = .spring; animationSpeed = 1
    }

    /// Puts the Appearance layout settings back to how they started.
    func resetAppearance() {
        barPadding = 5; iconSpacing = 0; indicator = .dot; markColour = .auto
        cornerRoundness = Self.nativeRoundness
        glassAmount = 0.5
        shineEdges = .topBottom
        liquidLook = .clear; liquidTint = "blue"; liquidTintStrength = 0.35; liquidShine = 0.5
        bgMotion = .shimmer; bgPalette = .ocean; bgSpeed = 1; bgStrength = 0.35
    }

    /// Height of the dock bar for a given icon size.
    func barHeight(tile: CGFloat) -> CGFloat {
        tile + 6 + topPad + bottomPad
    }

    /// Space above the icons inside the bar. The Apple Dock's own look sits its icons
    /// almost against the top edge (app icons have their own see-through margin).
    // Tahoe spacing measured from the real Dock: about 11 pt above the icons, a little less below.
    var topPad: CGFloat { appearance.tahoeLayout ? barPadding + 2 : barPadding }
    /// Space below the open-app dots.
    var bottomPad: CGFloat { appearance.tahoeLayout ? max(1, barPadding - 4) : max(0, barPadding - 4) }

    @Published var appearance: DockAppearance = DockUIState.startingAppearance() {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    /// Where the pointer is across the dock window (kept after it leaves, so icons shrink back smoothly).
    @Published var mouseX: CGFloat? = nil
    /// True while the pointer is over the dock.
    @Published var hovering = false
    /// 0 = no magnification, 1 = full. Eases in and out when the pointer enters or leaves.
    @Published var magnifyAmount: CGFloat = 0
    private var magnifyTimer: Timer?

    func setHovering(_ on: Bool) {
        if hovering != on { hovering = on }
        if !on && hoveredID != nil { hoveredID = nil }   // no name label left behind
        guard magnifyTimer == nil else { return }
        let step = CGFloat((1.0 / 120) / max(0.02, magnifySpeed))
        magnifyTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let target: CGFloat = self.hovering ? 1 : 0
            let next = target > self.magnifyAmount ? min(target, self.magnifyAmount + step)
                                                   : max(target, self.magnifyAmount - step)
            self.magnifyAmount = next
            if next == target {
                timer.invalidate()
                self.magnifyTimer = nil
            }
        }
    }

    /// Straight back to flat (used when the dock hides).
    func resetMagnification() {
        magnifyTimer?.invalidate()
        magnifyTimer = nil
        hovering = false
        magnifyAmount = 0
    }
    @Published var hoveredID: String? = nil
    /// The app whose window preview is showing (its name label hides meanwhile).
    @Published var previewingID: String? = nil
    /// Keyboard control (Control-Option-D): on/off, and the icon picked with the arrow keys.
    @Published var keyboardOn: Bool = DockUIState.flag("keyboardOn", true) {
        didSet { Self.defaults.set(keyboardOn, forKey: "keyboardOn") }
    }
    @Published var keyboardID: String? = nil
    /// A different dock for each desktop (Spaces.swift). Off until you turn it on.
    @Published var perSpaceOn: Bool = DockUIState.flag("perSpaceOn", false) {
        didSet { Self.defaults.set(perSpaceOn, forKey: "perSpaceOn") }
    }
    /// Island popups at the top of the screen (Island.swift). Off until you turn it on.
    @Published var islandOn: Bool = DockUIState.flag("islandOn", false) {
        didSet { Self.defaults.set(islandOn, forKey: "islandOn") }
    }
    /// Live icons: a ticking Clock app and a download bar on Downloads.
    @Published var liveIconsOn: Bool = DockUIState.flag("liveIconsOn", true) {
        didSet { Self.defaults.set(liveIconsOn, forKey: "liveIconsOn") }
    }
    /// Animated dock background (AnimatedBackground.swift). Off until you turn it on.
    @Published var animatedBgOn: Bool = DockUIState.flag("animatedBgOn", false) {
        didSet { Self.defaults.set(animatedBgOn, forKey: "animatedBgOn") }
    }
    @Published var bgMotion: BackgroundMotion =
        BackgroundMotion(rawValue: UserDefaults.standard.string(forKey: "bgMotion") ?? "") ?? .shimmer {
        didSet { Self.defaults.set(bgMotion.rawValue, forKey: "bgMotion") }
    }
    @Published var bgPalette: BackgroundPalette =
        BackgroundPalette(rawValue: UserDefaults.standard.string(forKey: "bgPalette") ?? "") ?? .ocean {
        didSet { Self.defaults.set(bgPalette.rawValue, forKey: "bgPalette") }
    }
    @Published var bgSpeed: Double = DockUIState.number("bgSpeed", 1) {
        didSet { Self.defaults.set(bgSpeed, forKey: "bgSpeed") }
    }
    @Published var bgStrength: Double = DockUIState.number("bgStrength", 0.35) {
        didSet { Self.defaults.set(bgStrength, forKey: "bgStrength") }
    }
    /// The colours the animated background uses right now.
    var bgColours: [NSColor] { bgPalette.colours(tint: tintCustom ? customTintColour : (wallpaperColour ?? customTintColour)) }
    /// Sound effects on open, quit and drop (Sounds.swift). Off until you turn them on.
    @Published var soundsOn: Bool = DockUIState.flag("soundsOn", false) {
        didSet { Self.defaults.set(soundsOn, forKey: "soundsOn") }
    }
    /// Your own app pictures, only in MyDock (IconPacks.swift).
    @Published var iconPacksOn: Bool = DockUIState.flag("iconPacksOn", false) {
        didSet { Self.defaults.set(iconPacksOn, forKey: "iconPacksOn") }
    }
    /// The Update MyDock button in the menu bar menu and Settings (Updater.swift).
    @Published var updatesOn: Bool = DockUIState.flag("updatesOn", true) {
        didSet { Self.defaults.set(updatesOn, forKey: "updatesOn") }
    }
    // New in version 103 (Settings > Features > Clicks & gestures).
    /// Clicking the app you're using hides it, like many Mac dock tweaks.
    @Published var clickToHideOn: Bool = DockUIState.flag("clickToHideOn", false) {
        didSet { Self.defaults.set(clickToHideOn, forKey: "clickToHideOn") }
    }
    /// Scroll up on an open app to show its windows, down to hide it.
    @Published var scrollGesturesOn: Bool = DockUIState.flag("scrollGesturesOn", false) {
        didSet { Self.defaults.set(scrollGesturesOn, forKey: "scrollGesturesOn") }
    }
    /// Hidden apps (Cmd-H) look faded in the dock, so you can tell them apart.
    @Published var dimHiddenOn: Bool = DockUIState.flag("dimHiddenOn", true) {
        didSet { Self.defaults.set(dimHiddenOn, forKey: "dimHiddenOn") }
    }
    /// Click an app with the middle mouse button (scroll wheel click) to quit it.
    @Published var middleQuitOn: Bool = DockUIState.flag("middleQuitOn", false) {
        didSet { Self.defaults.set(middleQuitOn, forKey: "middleQuitOn") }
    }
    /// Opens a dock item by id, like clicking it (set up by the dock itself).
    var openItem: (String) -> Void = { _ in }
    /// Adds one of your dividers just after a dock item (set up by the dock itself).
    var addDividerAfter: (String) -> Void = { _ in }
    @Published var dockHidden = false
    /// Extra room between icons, set in Settings > Appearance.
    @Published var iconSpacing: CGFloat = CGFloat(UserDefaults.standard.double(forKey: "iconSpacing")) {
        didSet { UserDefaults.standard.set(Double(iconSpacing), forKey: "iconSpacing") }
    }
    var openSettingsPage: (SettingsPage) -> Void = { _ in }
    /// Which stack is open (a collection's or folder's dock id), if any.
    @Published var openStack: String? = nil
    /// Where each icon sits in the dock window (not @Published: changes every mouse move).
    var tileFrames: [String: CGRect] = [:]

    // Dragging icons to new places in the dock (MyDock's own order; the Apple Dock isn't touched).
    /// The icon being dragged, if any.
    /// Which edge of the screen the dock sits on (Settings > Appearance > Position).
    @Published var position: DockPosition = DockPosition(rawValue: UserDefaults.standard.string(forKey: "dockPosition") ?? "") ?? .bottom {
        didSet {
            UserDefaults.standard.set(position.rawValue, forKey: "dockPosition")
            DockUIState.positionNow = position
        }
    }
    static var positionNow: DockPosition = DockPosition(rawValue: UserDefaults.standard.string(forKey: "dockPosition") ?? "") ?? .bottom
    /// How folders and collections open unless you pick otherwise for one (right-click > Display as).
    @Published var stackStyle: StackStyle = StackStyle.defaultStyle {
        didSet { UserDefaults.standard.set(stackStyle.rawValue, forKey: "stackStyle") }
    }
    /// Which screen the dock is on ("" = the main screen).
    @Published var screenName: String = UserDefaults.standard.string(forKey: "dockScreen") ?? "" {
        didSet { UserDefaults.standard.set(screenName, forKey: "dockScreen") }
    }
    /// The screen the dock is on (falls back to the main screen if that one is unplugged).
    /// With "Follow the mouse": the screen the dock last came up on.
    static var followScreen: NSScreen?

    static var dockScreen: NSScreen? {
        let name = UserDefaults.standard.string(forKey: "dockScreen") ?? ""
        if name == "follow" { return followScreen ?? NSScreen.main ?? NSScreen.screens.first }
        return NSScreen.screens.first(where: { !name.isEmpty && $0.localizedName == name }) ?? NSScreen.screens.first
    }

    /// The dock is always laid out as if it were at the bottom, then turned on its side
    /// for the left or right edge. This turns a point from that layout into the window's
    /// own (top-left based) position. `size` is the window's size.
    func toWindow(_ p: CGPoint, size: CGSize) -> CGPoint {
        switch position {
        case .bottom: return p
        case .left: return CGPoint(x: size.width - p.y, y: p.x)
        case .right: return CGPoint(x: p.y, y: size.height - p.x)
        }
    }

    func toWindow(_ r: CGRect, size: CGSize) -> CGRect {
        let a = toWindow(CGPoint(x: r.minX, y: r.minY), size: size)
        let b = toWindow(CGPoint(x: r.maxX, y: r.maxY), size: size)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    @Published var dragID: String? = nil
    /// True while an icon is dragged far enough up out of the dock to be removed.
    @Published var dragRemoving = false
    /// Where the pointer is while dragging (window coordinates).
    @Published var dragLocation: CGPoint = .zero
    /// Where in the list the dragged icon would land.
    @Published var dragTarget: Int = 0
    /// How far the pointer was from the icon's centre when you grabbed it.
    var dragGrab: CGSize = .zero
    /// Where every icon was when the drag started.
    var dragFrames: [String: CGRect] = [:]
    /// True for a moment after a drag, so letting go doesn't also open the app.
    var justDragged = false
    /// Opens the Drop Box after you've held a dragged file over Finder for a moment.
    var shelfHoverWork: DispatchWorkItem?

    // Things the dock's right-click menus ask the menu bar app to do.
    var addAppsToCollection: (UUID) -> Void = { _ in }
    var renameCollection: (UUID) -> Void = { _ in }
    var confirmEmptyBin: () -> Void = {}

    // Hidden glass style tester (-1 = off)
    @Published var glassVariant: Int = UserDefaults.standard.object(forKey: "glassVariant") as? Int ?? -1 {
        didSet { UserDefaults.standard.set(glassVariant, forKey: "glassVariant") }
    }
    @Published var glassScrim: Bool = UserDefaults.standard.bool(forKey: "glassScrim") {
        didSet { UserDefaults.standard.set(glassScrim, forKey: "glassScrim") }
    }
    @Published var glassSubdued: Bool = UserDefaults.standard.bool(forKey: "glassSubdued") {
        didSet { UserDefaults.standard.set(glassSubdued, forKey: "glassSubdued") }
    }
    var glassKey: String { "\(glassVariant)-\(glassScrim)-\(glassSubdued)-\(liquidLook.rawValue)" }
    /// How see-through the dock and popups are (Settings > Appearance > Glass).
    @Published var glassAmount: CGFloat = CGFloat(DockUIState.number("glassAmount", 0.5)) {
        didSet { Self.defaults.set(Double(glassAmount), forKey: "glassAmount") }
    }
    static var currentGlass: CGFloat { CGFloat(number("glassAmount", 0.5)) }
    /// Where the "Apple" look's glossy edge shines (Settings > Appearance > Shine).
    @Published var shineEdges: ShineEdges = ShineEdges(rawValue: UserDefaults.standard.integer(forKey: "shineEdges")) ?? .topBottom {
        didSet { Self.defaults.set(shineEdges.rawValue, forKey: "shineEdges") }
    }
    static var currentShine: ShineEdges { ShineEdges(rawValue: UserDefaults.standard.integer(forKey: "shineEdges")) ?? .topBottom }

    /// Liquid Glass (the glass from MyNotch) is the dock's look from build 113 on.
    /// Switched to it once for everyone; you can still pick any other look afterwards.
    static func startingAppearance() -> DockAppearance {
        let d = UserDefaults.standard
        if !d.bool(forKey: "liquidGlassDefault") {
            d.set(true, forKey: "liquidGlassDefault")
            d.set(DockAppearance.realGlass.rawValue, forKey: "appearance")
            return .realGlass
        }
        return DockAppearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .realGlass
    }

    // MARK: Liquid Glass choices (Settings > Appearance > Dock glass)
    @Published var liquidLook: LiquidLook = LiquidLook(rawValue: UserDefaults.standard.string(forKey: "liquidLook") ?? "") ?? .clear {
        didSet { Self.defaults.set(liquidLook.rawValue, forKey: "liquidLook") }
    }
    /// A swatch name ("blue"...), "wallpaper" or "custom".
    @Published var liquidTint: String = UserDefaults.standard.string(forKey: "liquidTint") ?? "blue" {
        didSet { Self.defaults.set(liquidTint, forKey: "liquidTint") }
    }
    @Published var liquidTintStrength: Double = DockUIState.number("liquidTintStrength", 0.35) {
        didSet { Self.defaults.set(liquidTintStrength, forKey: "liquidTintStrength") }
    }
    @Published var liquidShine: Double = DockUIState.number("liquidShine", 0.5) {
        didSet { Self.defaults.set(liquidShine, forKey: "liquidShine") }
    }
    /// Draws Liquid Glass at full strength, as if the dock were the focused window
    /// (MyNotch found macOS only draws glass properly in the focused window). See DockPanel.
    @Published var livelyGlass: Bool = DockUIState.flag("livelyGlass", true) {
        didSet {
            Self.defaults.set(livelyGlass, forKey: "livelyGlass")
            for w in NSApp.windows where w is DockPanel { w.contentView?.needsDisplay = true }
        }
    }
    /// The last wallpaper colour found, for popups that draw the glass on their own.
    static var lastWallpaperColour: NSColor? = nil
    var liquidTintColour: NSColor? { Self.tintColour(for: liquidTint, wallpaper: wallpaperColour, custom: customTintColour) }
    static func tintColour(for id: String, wallpaper: NSColor?, custom: NSColor) -> NSColor? {
        switch id {
        case "wallpaper": return wallpaper
        case "custom": return custom
        default: return LiquidTint.colour(id)
        }
    }
    var liquidStyle: LiquidStyle {
        LiquidStyle(look: liquidLook, tint: liquidTintColour, strength: liquidTintStrength, shine: liquidShine)
    }
    static var currentLiquid: LiquidStyle {
        let d = UserDefaults.standard
        return LiquidStyle(look: LiquidLook(rawValue: d.string(forKey: "liquidLook") ?? "") ?? .clear,
                           tint: tintColour(for: d.string(forKey: "liquidTint") ?? "blue",
                                            wallpaper: lastWallpaperColour, custom: savedTintColour()),
                           strength: number("liquidTintStrength", 0.35),
                           shine: number("liquidShine", 0.5))
    }

    var look: DockLook {
        // Minimal has no bar, but popups still need a background to be readable.
        DockLook(appearance: appearance == .minimal ? .frosted : appearance,
                 variant: glassVariant, scrim: glassScrim, subdued: glassSubdued)
    }
}

struct DockView: View {
    @ObservedObject var model: DockModel
    @ObservedObject var ui: DockUIState
    @ObservedObject var widgets: WidgetCenter

    private let dotArea: CGFloat = 6

    /// Icon size actually used: your chosen size, made smaller when the dock
    /// wouldn't fit across the screen (the Apple Dock does the same).
    private var tileSize: CGFloat { ui.fittedTile(model: model, widgets: widgets) }

    /// One place in the dock: an icon or a dividing line.
    private enum Slot: Identifiable {
        case item(DockItem)
        case separator(String)
        var id: String {
            switch self {
            case .item(let i): return i.id
            case .separator(let k): return "separator-\(k)"
            }
        }
    }

    private var slots: [Slot] {
        var list: [Slot] = mainItems.map { .item($0) }
        if !model.unpinnedRunning.isEmpty {
            list.append(.separator("running"))
            list += model.unpinnedRunning.map { .item($0) }
        }
        let recents = shownRecents
        if !recents.isEmpty {
            list.append(.separator("recents"))
            list += recents.map { .item($0) }
        }
        list.append(.separator("others"))
        list += model.others.map { .item($0) }
        list.append(.item(model.trash))
        return list
    }

    /// Recent apps that aren't already showing (Settings > Behaviour > Recent apps).
    private var shownRecents: [DockItem] {
        guard ui.showRecents else { return [] }
        let showing = Set(model.unpinnedRunning.map(\.id))
        return model.recents.filter { !showing.contains($0.id) }
    }

    /// Your kept apps and collections, with widgets mixed in wherever you dropped them.
    private var baseItems: [DockItem] {
        widgets.arrange(model.pinned + model.collectionItems).filter { item in
            switch item.kind {
            case .widget: return ui.widgetsOn
            case .divider: return ui.dividersOn
            case .collection: return ui.collectionsOn
            default: return true
            }
        }
    }

    /// The same, with the icon you're dragging moved to where it would land.
    private var mainItems: [DockItem] {
        var list = baseItems
        if let id = ui.dragID, let i = list.firstIndex(where: { $0.id == id }) {
            let moving = list.remove(at: i)
            list.insert(moving, at: min(max(0, ui.dragTarget), list.count))
        }
        return list
    }

    private static let moveSpring = Animation.spring(response: 0.32, dampingFraction: 0.82)

    /// Drag an app, collection or widget along the dock to move it. The others slide
    /// apart to make a gap, like the Apple Dock.
    private func reorderGesture(_ item: DockItem) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("panel"))
            .onChanged { v in
                if ui.dragID == nil {
                    let list = baseItems
                    guard let start = list.firstIndex(where: { $0.id == item.id }) else { return }
                    ui.dragFrames = ui.tileFrames
                    let f = ui.tileFrames[item.id] ?? CGRect(origin: v.startLocation, size: .zero)
                    ui.dragGrab = CGSize(width: v.startLocation.x - f.midX, height: v.startLocation.y - f.midY)
                    ui.openStack = nil
                    ui.hoveredID = nil
                    ui.dragTarget = start
                    ui.dragID = item.id
                }
                ui.dragLocation = v.location
                // Dragged well up out of the dock: let go to remove it (like the Apple Dock).
                let top = ui.dragFrames[item.id]?.minY ?? v.startLocation.y
                let removing = canRemove(item) && v.location.y < top - tileSize * 1.1
                if removing != ui.dragRemoving {
                    ui.dragRemoving = removing
                    (removing ? NSCursor.disappearingItem : NSCursor.arrow).set()
                }
                // Count the other icons whose middle is left of the dragged icon's middle.
                let x = v.location.x - ui.dragGrab.width
                let target = baseItems.filter { $0.id != item.id && (ui.dragFrames[$0.id]?.midX ?? .infinity) < x }.count
                if target != ui.dragTarget {
                    withAnimation(Self.moveSpring) { ui.dragTarget = target }
                }
            }
            .onEnded { _ in
                guard ui.dragID != nil else { return }
                if ui.dragRemoving {
                    ui.dragRemoving = false
                    NSCursor.arrow.set()
                    ui.dragID = nil
                    remove(item)
                    ui.justDragged = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ui.justDragged = false }
                    return
                }
                let ids = mainItems.map(\.id)
                withAnimation(Self.moveSpring) {
                    widgets.applyLayout(ids)
                    ui.dragID = nil
                }
                ui.justDragged = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ui.justDragged = false }
            }
    }

    /// Puts a dragged widget just before or after another dock item and remembers it.
    private func placeWidget(_ kind: WidgetKind, next target: String, after: Bool) {
        let dragged = kind.dockID
        guard dragged != target else { return }
        var ids = mainItems.map(\.id)
        ids.removeAll { $0 == dragged }
        if let i = ids.firstIndex(of: target) {
            ids.insert(dragged, at: after ? i + 1 : i)
        } else {
            ids.append(dragged)   // dropped on the right-hand side: goes at the end of your apps
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            widgets.applyLayout(ids)
        }
    }

    var body: some View {
        // Laid out as a bottom dock, then turned on its side for the left or right edge.
        GeometryReader { outer in
            let sideways = ui.position != .bottom
            let size = sideways ? CGSize(width: outer.size.height, height: outer.size.width) : outer.size
            bar(size)
                .frame(width: size.width, height: size.height)
                .rotationEffect(ui.position.barTurn)
                .frame(width: outer.size.width, height: outer.size.height)
        }
        // Lets the app right-click menu (built in AppDockMenu.swift) add a divider.
        .onAppear {
            ui.addDividerAfter = { id in addDivider(after: id) }
            ui.openItem = { id in
                let all = mainItems + model.unpinnedRunning + shownRecents + model.others + [model.trash]
                if let item = all.first(where: { $0.id == id }) { tapped(item) }
            }
        }
    }

    private func bar(_ size: CGSize) -> some View {
        let geo = (size: size, unused: 0)
        return Group {
            let slots = self.slots
            let mag = magnify(slots, width: geo.size.width)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                        switch slot {
                        case .item(let item):
                            tile(item, scale: mag.scales[index])
                                .transition(.scale(scale: 0.1, anchor: .bottom).combined(with: .opacity))
                        case .separator: separator
                        }
                    }
                }
                .padding(.horizontal, hPad)
                .padding(.top, ui.topPad)
                .padding(.bottom, ui.bottomPad)
                // Drop an app from Finder onto the dock (between icons) to keep it there.
                .onDrop(of: [.fileURL], isTargeted: nil) { providers, location in
                    // The drop point is measured from the bar's left end; the icons' positions
                    // are measured from the window, so line them up using the first icon.
                    let barLeft = (mainItems.first.flatMap { ui.tileFrames[$0.id]?.minX } ?? hPad) - hPad
                    return dropApps(providers, at: location.x + barLeft)
                }
                .background(alignment: .bottom) {
                    DockBackground(appearance: ui.appearance, cornerRadius: barHeight * ui.cornerRoundness,
                                   variant: ui.glassVariant, scrim: ui.glassScrim, subdued: ui.glassSubdued,
                           glass: ui.glassAmount, shine: ui.shineEdges, liquid: ui.liquidStyle)
                        .frame(height: barHeight)
                        .overlay {
                            // Wallpaper tint: a wash of your wallpaper's main colour.
                            if ui.wallpaperTintOn, let tint = ui.tintColour {
                                RoundedRectangle(cornerRadius: barHeight * ui.cornerRoundness, style: .continuous)
                                    .fill(Color(nsColor: tint).opacity(ui.wallpaperTintAmount))
                                    .allowsHitTesting(false)
                            }
                        }
                        .animation(.easeInOut(duration: 0.6), value: ui.tintColour)
                        .id("\(ui.appearance.rawValue)-\(ui.glassKey)")
                        .overlay {
                            // Animated background: shimmer, flowing colours or a drifting glow.
                            if ui.animatedBgOn {
                                AnimatedBarBackground(motion: ui.bgMotion, colours: ui.bgColours,
                                                      speed: ui.bgSpeed, strength: ui.bgStrength,
                                                      cornerRadius: barHeight * ui.cornerRoundness,
                                                      running: !ui.dockHidden)
                                    .frame(height: barHeight)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .environment(\.dockShowing, !ui.dockHidden)
                // Keeps the icon under the pointer still while its neighbours move out of the way.
                .offset(x: mag.shift)
                .onPreferenceChange(TileFrameKey.self) { ui.tileFrames = $0 }
                .onContinuousHover(coordinateSpace: .named("panel")) { phase in
                    switch phase {
                    case .active(let p):
                        // Ignore tiny moves, so the dock isn't redrawn for nothing.
                        if abs((ui.mouseX ?? -999) - p.x) >= 0.5 { ui.mouseX = p.x }
                        ui.setHovering(true)
                    case .ended:
                        ui.setHovering(false)
                    }
                }
                .padding(.bottom, ui.edgeGap)
                // Auto-hide: slide down out of view
                // (or fade away, depending on Settings > Behaviour > Hiding)
                .offset(y: ui.dockHidden && ui.hideAnimation != .fade ? barHeight + 20 + ui.edgeGap : 0)
                .opacity(ui.dockHidden && ui.hideAnimation != .slide ? 0 : 1)
                .animation(.easeInOut(duration: ui.slideDuration), value: ui.dockHidden)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            // The icon you're dragging follows the pointer.
            .overlay(alignment: .topLeading) {
                if let id = ui.dragID, let item = (baseItems + model.others).first(where: { $0.id == id }) {
                    let origin = CGPoint.zero
                    Group {
                        if item.kind == .divider { separator } else { tileLabel(item, scale: 1) }
                    }
                        .opacity(ui.dragRemoving ? 0.55 : 1)
                        .overlay(alignment: .top) {
                            if ui.dragRemoving {
                                Text("Remove")
                                    .font(.system(size: 12, weight: .medium))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Capsule().fill(.regularMaterial))
                                    .fixedSize()
                                    .rotationEffect(iconTurn)
                                    .offset(y: -26)
                            }
                        }
                        .fixedSize()
                        .position(x: ui.dragLocation.x - ui.dragGrab.width - origin.x,
                                  y: ui.dragLocation.y - ui.dragGrab.height - origin.y)
                        .allowsHitTesting(false)
                }
            }
        }
        .coordinateSpace(.named("panel"))
    }

    /// How much the icons are turned so they stay upright on a side dock.
    private var iconTurn: Angle { .degrees(-ui.position.barTurn.degrees) }

    private var hPad: CGFloat { isNative ? 2 : 4 }

    /// How many icons wide a tile is (wide widgets are about two).
    private func widthFactor(_ item: DockItem) -> CGFloat {
        guard item.kind == .widget, let kind = WidgetKind(dockID: item.id), widgets.isWide(kind) else { return 1 }
        return kind.wideFactor
    }

    private struct Magnification {
        var scales: [CGFloat]
        var shift: CGFloat
    }

    /// Works out how big each icon should be, the way the Apple Dock does:
    /// sizes come from where the icons sit when the dock is flat, so growing
    /// icons never move the target and there's no wobble. Icons left of the
    /// pointer move left, icons right of it move right.
    private func magnify(_ slots: [Slot], width: CGFloat) -> Magnification {
        var scales = Array(repeating: CGFloat(1), count: slots.count)
        guard model.magnification, ui.magnifyAmount > 0, let mx = ui.mouseX else {
            return Magnification(scales: scales, shift: 0)
        }
        let t = tileSize
        let bases: [CGFloat] = slots.map { slot in
            if case .item(let item) = slot, item.kind != .divider { return t * widthFactor(item) + 4 + ui.iconSpacing } else { return 13 }
        }
        var x = (width - bases.reduce(0, +)) / 2
        let maxScale = max(1, model.largeSize / max(t, 1))
        let range = (t + 4) * CGFloat(ui.magnifyRange)
        let a = ui.magnifyAmount
        let amount = a * a * (3 - 2 * a)   // ease in and out
        var leftExtra: CGFloat = 0
        var rightExtra: CGFloat = 0
        for i in slots.indices {
            let lo = x, hi = x + bases[i]
            x = hi
            guard case .item(let item) = slots[i], item.kind != .divider else { continue }
            let d = abs(mx - (lo + hi) / 2)
            if d < range {
                scales[i] = 1 + (maxScale - 1) * amount * (1 + cos(.pi * d / range)) / 2
            }
            let extra = t * widthFactor(item) * (scales[i] - 1)
            if mx >= hi { leftExtra += extra }
            else if mx <= lo { rightExtra += extra }
            else {
                let f = (mx - lo) / (hi - lo)
                leftExtra += extra * f
                rightExtra += extra * (1 - f)
            }
        }
        return Magnification(scales: scales, shift: (rightExtra - leftExtra) / 2)
    }

    private var isNative: Bool { ui.appearance.tahoeLayout }
    /// The real Tahoe Dock has a little more space above and below the icons.
    private var bottomInset: CGFloat { isNative ? 2.5 : 0 }
    private var barHeight: CGFloat { ui.barHeight(tile: tileSize) }

    private var separator: some View {
        Rectangle()
            .fill(Color.primary.opacity(isNative ? 0.2 : 0.3))
            .frame(width: isNative ? 0.75 : 1, height: tileSize * (isNative ? 0.7 : 0.8))
            .padding(.horizontal, 6)
            .padding(.bottom, dotArea + tileSize * 0.1)
    }

    @ViewBuilder
    private func tile(_ item: DockItem, scale: CGFloat) -> some View {
        if item.kind == .spacer {
            Color.clear.frame(width: tileSize * scale + 4 + ui.iconSpacing, height: tileSize + dotArea)
        } else if item.kind == .divider {
            // A divider you added: looks just like the dock's own separator line.
            separator
                .contentShape(Rectangle())
                .gesture(reorderGesture(item))
                .opacity(ui.dragID == item.id ? 0.001 : 1)
                .background(GeometryReader { g in
                    Color.clear.preference(key: TileFrameKey.self, value: [item.id: g.frame(in: .named("panel"))])
                })
                .contextMenu {
                    Button("Remove Divider") { widgets.removeDivider(item.id) }
                }
        } else {
            Group {
                if item.kind == .widget {
                    // Not a button, so the play/pause/skip buttons on wide widgets work.
                    tileLabel(item, scale: scale)
                        .contentShape(Rectangle())
                        .onTapGesture { tapped(item) }
                        .simultaneousGesture(reorderGesture(item))
                } else if canMove(item) {
                    Button { tapped(item) } label: { tileLabel(item, scale: scale) }
                        .buttonStyle(DockButtonStyle())
                        .simultaneousGesture(reorderGesture(item))
                } else {
                    Button { tapped(item) } label: { tileLabel(item, scale: scale) }
                        .buttonStyle(DockButtonStyle())
                }
            }
            // Leaves a gap where the dragged icon will land.
            .opacity(ui.dragID == item.id ? 0.001 : 1)
            // Keyboard control: a ring around the icon picked with the arrow keys.
            .overlay {
                if ui.keyboardID == item.id {
                    RoundedRectangle(cornerRadius: tileSize * 0.26, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2.5)
                        .padding(-2)
                        .allowsHitTesting(false)
                }
            }
            // Dragging a file: apps that can open it glow, the others fade back.
            .opacity(dragFits(item) == false ? 0.35 : 1)
            .shadow(color: Color.accentColor.opacity(dragFits(item) == true ? 0.95 : 0), radius: tileSize * 0.18)
            .animation(.easeInOut(duration: 0.18), value: ui.dragOpeners)
            .background(GeometryReader { g in
                Color.clear.preference(key: TileFrameKey.self, value: [item.id: g.frame(in: .named("panel"))])
            })
            .onHover { inside in
                if inside { ui.hoveredID = item.id } else if ui.hoveredID == item.id { ui.hoveredID = nil }
            }
            .modifier(DropOnTile(item: item, model: model,
                                 tileWidth: tileSize * scale * widthFactor(item) + 4 + ui.iconSpacing,
                                 placeWidget: { kind, after in placeWidget(kind, next: item.id, after: after) },
                                 dragOver: { on in dragOver(item, on) }))
            .overlay(alignment: .topTrailing) {
                if item.bundleID == "com.apple.finder" && ui.dropBoxOn {
                    ShelfBadge(shelf: widgets.shelf, size: tileSize) { ui.openStack = ShelfStore.popupID }
                        .rotationEffect(iconTurn)
                        .offset(x: 2, y: -2)
                }
            }
            .contextMenu { menu(for: item) }
            .zIndex(ui.hoveredID == item.id ? 1 : 0)
        }
    }

    /// While a file is dragged over the dock: true for apps that can open it, false for
    /// apps that can't, nil when nothing's being dragged (or it isn't an app).
    private func dragFits(_ item: DockItem) -> Bool? {
        guard let openers = ui.dragOpeners, item.kind == .app else { return nil }
        return openers.contains(item.url.path)
    }

    /// Hold a dragged file over Finder for a moment (0.3s) and the Drop Box pops up above it.
    private func dragOver(_ item: DockItem, _ on: Bool) {
        guard item.bundleID == "com.apple.finder", ui.dropBoxOn else { return }
        ui.shelfHoverWork?.cancel()
        ui.shelfHoverWork = nil
        guard on else { return }
        let work = DispatchWorkItem { [ui] in ui.openStack = ShelfStore.popupID }
        ui.shelfHoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// Dragging a folder, file or link up out of the dock removes it (they don't move along).
    private func removeOutGesture(_ item: DockItem) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("panel"))
            .onChanged { v in
                if ui.dragID == nil {
                    ui.dragFrames = ui.tileFrames
                    let f = ui.tileFrames[item.id] ?? CGRect(origin: v.startLocation, size: .zero)
                    ui.dragGrab = CGSize(width: v.startLocation.x - f.midX, height: v.startLocation.y - f.midY)
                    ui.openStack = nil
                    ui.hoveredID = nil
                    ui.dragID = item.id
                }
                ui.dragLocation = v.location
                let top = ui.dragFrames[item.id]?.minY ?? v.startLocation.y
                let removing = v.location.y < top - tileSize * 1.1
                if removing != ui.dragRemoving {
                    ui.dragRemoving = removing
                    (removing ? NSCursor.disappearingItem : NSCursor.arrow).set()
                }
            }
            .onEnded { _ in
                guard ui.dragID != nil else { return }
                ui.justDragged = true
                let removing = ui.dragRemoving
                ui.dragRemoving = false
                NSCursor.arrow.set()
                ui.dragID = nil
                if removing { remove(item) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ui.justDragged = false }
            }
    }

    /// Kept apps (not Finder), widgets and dividers can be dragged out to remove them.
    private func canRemove(_ item: DockItem) -> Bool {
        switch item.kind {
        case .app: return item.bundleID != "com.apple.finder" && model.isKept(item)
        case .widget, .divider: return true
        default: return false
        }
    }

    private func remove(_ item: DockItem) {
        switch item.kind {
        case .app: model.removeFromDock(item)
        case .divider: widgets.removeDivider(item.id)
        case .folder, .file: model.removeOther(item)
        case .widget: if let kind = WidgetKind(dockID: item.id) { widgets.set(kind, on: false) }
        default: break
        }
    }

    /// Apps dropped on the dock (not on an icon) are kept there, where you drop them.
    /// (Folders are added with Finder's File > Add to Dock instead.)
    private func dropApps(_ providers: [NSItemProvider], at x: CGFloat) -> Bool {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !files.isEmpty else { return false }
        ShelfStore.loadFiles(files) { urls in
            let apps = urls.filter { $0.pathExtension == "app" }
            guard !apps.isEmpty else { return }
            SoundEffects.shared.play(.drop)
            var ids = mainItems.map(\.id)
            var index = mainItems.filter { (ui.tileFrames[$0.id]?.midX ?? .infinity) < x }.count
            for url in apps {
                model.keepInDock(url)
                let id = model.appItem(url: url).id
                if let old = ids.firstIndex(of: id) {
                    ids.remove(at: old)
                    if old < index { index -= 1 }
                }
                ids.insert(id, at: min(index, ids.count))
                index += 1
            }
            withAnimation(Self.moveSpring) { widgets.applyLayout(ids) }
        }
        return true
    }

    /// Only your kept apps, collections and widgets can be moved (like the Apple Dock).
    private func canMove(_ item: DockItem) -> Bool {
        item.kind == .collection || model.pinned.contains(where: { $0.id == item.id })
    }

    private func tapped(_ item: DockItem) {
        guard !ui.justDragged, ui.dragID == nil else { return }
        // A widget can do something else when clicked (Settings > Widgets > Customise… > Click).
        if item.kind == .widget, let kind = WidgetKind(dockID: item.id), ui.openStack != item.id,
           WidgetClicks.shared.perform(kind, center: widgets) {
            ui.openStack = nil
            return
        }
        if item.kind == .collection || item.kind == .folder || item.kind == .widget {
            // Folders, collections and widgets open a popup above their icon, like Apple Dock stacks.
            ui.openStack = ui.openStack == item.id ? nil : item.id
            ui.hoveredID = nil
        } else {
            ui.openStack = nil
            model.open(item)
        }
    }

    private func tileLabel(_ item: DockItem, scale: CGFloat) -> some View {
        DockTile(item: item,
                 icon: model.icon(for: item),
                 collectionIcons: item.kind == .collection ? model.apps(in: item).prefix(4).map { model.icon(for: $0) } : [],
                 collectionSymbol: item.kind == .collection ? model.collection(for: item)?.symbol : nil,
                 collectionTint: item.kind == .collection ? model.collection(for: item)?.tint : nil,
                 size: tileSize * scale,
                 isRunning: model.isRunning(item),
                 isLaunching: ui.launchAnimation != .none && model.launching.contains(item.id),
                 showLabel: ui.showLabels && ui.hovering && !ui.dockHidden && ui.dragID == nil
                    && ui.hoveredID == item.id && ui.openStack != item.id && ui.previewingID != item.id,
                 appearance: ui.appearance,
                 dotArea: dotArea,
                 widgets: item.kind == .widget ? widgets : nil,
                 indicator: ui.indicator,
                 launchStyle: ui.launchAnimation,
                 speed: ui.animationSpeed,
                 turn: iconTurn,
                 badge: ui.showBadges ? model.badge(for: item) : nil)
            // Hidden apps (Cmd-H) look faded, like the Apple Dock's "show hidden" option.
            .opacity(ui.dimHiddenOn && item.kind == .app && model.hiddenIDs.contains(item.id) ? 0.45 : 1)
            .animation(.easeInOut(duration: 0.2), value: model.hiddenIDs)
            .padding(.horizontal, ui.iconSpacing / 2)
    }

    @ViewBuilder
    private func menu(for item: DockItem) -> some View {
        switch item.kind {
        case .trash:
            Button("Open") { model.open(item) }
            Divider()
            Button("Empty Bin…") { ui.confirmEmptyBin() }
        case .folder:
            Button("Open “\(item.name)”") { model.open(item) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            displayAsMenu(item)
            Divider()
            Button("Remove from Dock") { model.removeOther(item) }
        case .file:
            Button("Open") { model.open(item) }
            if item.url.isFileURL {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            }
            Divider()
            Button("Remove from Dock") { model.removeOther(item) }
        case .app:
            let running = model.isRunning(item)
            Button(running ? "Show" : "Open") { model.open(item) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            if item.bundleID == "com.apple.finder" {
                if ui.dropBoxOn { Button("Open Drop Box") { ui.openStack = ShelfStore.popupID } }
            }
            if item.bundleID != "com.apple.finder" {
                Divider()
                if model.isKept(item) {
                    Button("Remove from Dock") { model.removeFromDock(item) }
                } else {
                    Button("Keep in Dock") { model.keepInDock(item.url) }
                }
            }
            if running && item.bundleID != "com.apple.finder" {
                Divider()
                Button("Hide") { model.hide(item) }
                Button("Quit") { model.quit(item) }
            }
        case .collection:
            Button("Open") { ui.openStack = item.id }
            displayAsMenu(item)
            if let c = model.collection(for: item) {
                Button("Open All Apps") { model.openAll(model.apps(in: item)) }
                Divider()
                if c.smartCategory == nil { Button("Add Apps…") { ui.addAppsToCollection(c.id) } }
                Button("Rename…") { ui.renameCollection(c.id) }
                Button("Edit Collection…") { ui.openSettingsPage(.collections) }
                Divider()
                Button("Remove from Dock") { model.deleteCollection(c.id) }
            }
        case .widget:
            Button("Open") { ui.openStack = item.id }
            if let kind = WidgetKind(dockID: item.id) {
                Button(widgets.isWide(kind) ? "Make Small" : "Make Wide") {
                    widgets.setWide(kind, !widgets.isWide(kind))
                }
                Button("Customise…") {
                    ui.openSettingsPage(.widgets)
                    NotificationCenter.default.post(name: Notification.Name("MyDockEditWidget"), object: kind.rawValue)
                }
                Divider()
                Button("Remove from Dock") { widgets.set(kind, on: false) }
            }
        case .spacer, .divider:
            EmptyView()
        }
        if canMove(item) || item.kind == .widget {
            Divider()
            if ui.dividersOn { Button("Add Divider After") { addDivider(after: item.id) } }
        }
    }

    /// Right-click > Display as: Grid, Fan or List for this one folder or collection.
    private func displayAsMenu(_ item: DockItem) -> some View {
        let current = StackStyle.style(for: item.id)
        return Menu("Display as") {
            ForEach(StackStyle.allCases, id: \.self) { style in
                Button {
                    StackStyle.set(style, for: item.id)
                    ui.openStack = nil
                } label: {
                    if style == current { Label(style.title, systemImage: "checkmark") } else { Text(style.title) }
                }
            }
            if StackStyle.hasOwnStyle(item.id) {
                Divider()
                Button("Use Default (\(StackStyle.defaultStyle.title))") {
                    StackStyle.set(nil, for: item.id)
                    ui.openStack = nil
                }
            }
        }
    }

    /// Puts a new divider just after a dock item, and remembers it.
    private func addDivider(after id: String) {
        var ids = mainItems.map(\.id)
        let i = ids.firstIndex(of: id).map { $0 + 1 } ?? ids.count
        ids.insert(WidgetCenter.newDividerID(), at: i)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { widgets.applyLayout(ids) }
    }
}

extension DockUIState {
    /// The icon size after shrinking the dock to fit across the screen, like the
    /// Apple Dock does when you keep lots of apps in it. Never bigger than the
    /// size you picked, and never smaller than 16 pt.
    func fittedTile(model: DockModel, widgets: WidgetCenter) -> CGFloat {
        // Just counts things (no building lists), because this runs a lot while you
        // move the mouse over the dock.
        let recentCount = showRecents ? model.recents.count : 0
        let shownWidgets = widgetsOn ? widgets.enabled : []
        let count = model.pinned.count + (collectionsOn ? model.collections.count : 0)
            + model.unpinnedRunning.count + recentCount + model.others.count + 1 + shownWidgets.count
        // How many icons wide everything is (a wide widget counts as several).
        var iconsWide = CGFloat(count)
        for kind in shownWidgets where widgets.isWide(kind) { iconsWide += kind.wideFactor - 1 }
        let dividers: CGFloat = (model.unpinnedRunning.isEmpty ? 1 : 2) + (recentCount > 0 ? 1 : 0)
            + (dividersOn ? CGFloat(widgets.dividers.count) : 0)
        let edges: CGFloat = appearance.tahoeLayout ? 2 : 4
        let fixed = CGFloat(count) * (4 + iconSpacing) + dividers * 13 + edges * 2
        let screen = DockUIState.dockScreen
        let screenWidth = position == .bottom ? (screen?.frame.width ?? 1440) : (screen?.visibleFrame.height ?? 900)
        let fit = ((screenWidth - 24 - fixed) / max(iconsWide, 1)).rounded(.down)
        return max(16, min(model.tileSize, fit))
    }
}

/// Dragging things onto dock icons, like the Apple Dock:
///  - apps onto a collection add them to it
///  - files onto an app open them with that app
///  - files onto the Bin move them to the Bin
struct DropOnTile: ViewModifier {
    let item: DockItem
    let model: DockModel
    let tileWidth: CGFloat
    /// A widget was dropped here: (which widget, goes after this item?)
    let placeWidget: (WidgetKind, Bool) -> Void
    /// Something is being dragged over this icon (true) or has left it (false).
    var dragOver: (Bool) -> Void = { _ in }

    private final class Box { var urls: [URL] = [] }

    func body(content: Content) -> some View {
        content.onDrop(of: [.fileURL, .plainText],
                       isTargeted: Binding(get: { false }, set: { dragOver($0) })) { providers, location in
            handle(providers, at: location)
        }
    }

    private func handle(_ providers: [NSItemProvider], at location: CGPoint) -> Bool {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !files.isEmpty {
            guard item.kind == .collection || item.kind == .app || item.kind == .trash else { return false }
            let box = Box()
            let group = DispatchGroup()
            for p in files {
                group.enter()
                _ = p.loadObject(ofClass: NSURL.self) { object, _ in
                    DispatchQueue.main.async {
                        if let url = object as? URL { box.urls.append(url) }
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) { act(on: box.urls.filter(\.isFileURL)) }
            return true
        }
        // A widget being dragged around the dock.
        guard let p = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        let after = location.x > tileWidth / 2
        _ = p.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String, let kind = WidgetKind(dockID: id) else { return }
            DispatchQueue.main.async { placeWidget(kind, after) }
        }
        return true
    }

    private func act(on files: [URL]) {
        guard !files.isEmpty else { return }
        SoundEffects.shared.play(.drop)
        switch item.kind {
        case .collection:
            guard let c = model.collection(for: item) else { return }
            let apps = files.filter { $0.pathExtension == "app" }
            if !apps.isEmpty { model.addApps(apps, to: c.id) }
        case .app:
            model.openFiles(files, with: item)
        case .trash:
            model.moveToTrash(files)
        default:
            break
        }
    }
}

/// Darkens the icon while you hold the click, like the real Dock.
struct DockButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.3 : 0)
    }
}

struct DockTile: View {
    let item: DockItem
    let icon: NSImage
    var collectionIcons: [NSImage] = []
    var collectionSymbol: String? = nil
    var collectionTint: String? = nil
    let size: CGFloat
    let isRunning: Bool
    let isLaunching: Bool
    let showLabel: Bool
    let appearance: DockAppearance
    let dotArea: CGFloat
    var widgets: WidgetCenter? = nil
    var indicator: IndicatorStyle = .dot
    var launchStyle: LaunchAnimation = .bounce
    var speed: Double = 1
    /// Turns the picture back upright when the dock is on its side.
    var turn: Angle = .zero
    /// The app's red badge (like "3" unread), if any.
    var badge: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            iconView
                .overlay(alignment: .topTrailing) {
                    if let badge {
                        Text(badge)
                            .font(.system(size: max(9, size * 0.24), weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, max(4, size * 0.09))
                            .frame(minWidth: max(16, size * 0.38), minHeight: max(16, size * 0.38))
                            .background(Capsule().fill(Color(red: 1, green: 0.23, blue: 0.19)))
                            .rotationEffect(turn)
                            .offset(x: size * 0.1, y: -size * 0.08)
                            .allowsHitTesting(false)
                    }
                }
            RunningMark(style: indicator, size: size)
                .opacity(isRunning ? 1 : 0)
                .frame(height: dotArea)
        }
        .padding(.horizontal, 2)
        .contentShape(Rectangle())
        .overlay(alignment: .top) {
            if showLabel {
                if turn == .zero {
                    DockLabel(text: item.name, appearance: appearance)
                        .fixedSize()
                        .offset(y: appearance.tahoeLayout ? (DockLabel.showsPointer ? -44 : -40) : -36)
                        .allowsHitTesting(false)
                } else {
                    // Side dock: the name sits beside the icon, reading normally.
                    let leftDock = turn.degrees < 0
                    DockLabel(text: item.name, appearance: appearance, pointer: leftDock ? .leading : .trailing)
                        .fixedSize()
                        .frame(width: 0, height: 0, alignment: leftDock ? .leading : .trailing)
                        .rotationEffect(turn)
                        .offset(y: -14)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private var plainIcon: some View {
        if item.kind == .widget, let widgets, let kind = WidgetKind(dockID: item.id) {
            WidgetTile(kind: kind, size: size, wide: widgets.isWide(kind), center: widgets)
                .environment(\.widgetTheme, widgets.theme)
        } else if item.kind == .collection {
            CollectionIcon(icons: collectionIcons, size: size, symbol: collectionSymbol, tint: collectionTint)
        } else if item.bundleID == "com.apple.iCal" {
            CalendarIcon(size: size)
        } else if item.bundleID == "com.apple.clock" {
            LiveClockIcon(icon: icon, size: size)
        } else if item.kind == .folder && item.url.path == LiveIcons.downloadsPath {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .overlay(alignment: .bottom) { DownloadProgressBar(size: size) }
        } else {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }

    private var turnedIcon: some View { plainIcon.rotationEffect(turn) }

    /// Bounces up and down while the app is opening.
    @ViewBuilder
    private var iconView: some View {
        let k = max(0.25, speed)
        if isLaunching && launchStyle == .pulse {
            turnedIcon.phaseAnimator([false, true]) { view, big in
                view.scaleEffect(big ? 1.14 : 0.9).opacity(big ? 1 : 0.7)
            } animation: { _ in
                .easeInOut(duration: 0.4 / k)
            }
        } else if isLaunching && launchStyle == .jelly {
            // Squashes as it lands and stretches as it jumps, like jelly.
            turnedIcon.phaseAnimator([0, 1, 2, 3]) { view, step in
                view
                    .scaleEffect(x: [1.18, 0.88, 1.06, 0.96][step], y: [0.82, 1.14, 0.95, 1.04][step], anchor: .bottom)
                    .offset(y: [0, -size * 0.38, 0, -size * 0.1][step])
            } animation: { _ in
                .spring(response: 0.22 / k, dampingFraction: 0.5)
            }
        } else if isLaunching && launchStyle == .spin {
            turnedIcon.phaseAnimator([false, true]) { view, turned in
                view.rotation3DEffect(.degrees(turned ? 360 : 0), axis: (x: 0, y: 1, z: 0))
            } animation: { turned in
                turned ? .easeInOut(duration: 0.7 / k) : .linear(duration: 0)
            }
        } else if isLaunching && launchStyle == .glow {
            turnedIcon.phaseAnimator([false, true]) { view, up in
                view
                    .shadow(color: Color.accentColor.opacity(up ? 0.9 : 0.3), radius: up ? size * 0.3 : size * 0.1)
                    .offset(y: up ? -size * 0.4 : 0)
            } animation: { up in
                up ? .easeOut(duration: 0.35 / k) : .easeIn(duration: 0.35 / k)
            }
        } else if isLaunching && launchStyle == .wiggle {
            turnedIcon.phaseAnimator([0.0, -9.0, 9.0]) { view, angle in
                view.rotationEffect(.degrees(angle))
            } animation: { _ in
                .easeInOut(duration: 0.12 / k)
            }
        } else if isLaunching {
            turnedIcon.phaseAnimator([false, true]) { view, up in
                view.offset(y: up ? -size * 0.45 : 0)
            } animation: { up in
                up ? .easeOut(duration: 0.35 / k) : .easeIn(duration: 0.35 / k)
            }
        } else {
            turnedIcon
        }
    }
}

/// The mark under an open app.
struct RunningMark: View {
    let style: IndicatorStyle
    let size: CGFloat
    var colour: Color = MarkColour.current.color

    var body: some View {
        switch style {
        case .dot:
            Circle().fill(colour).frame(width: 4, height: 4)
        case .line:
            Capsule().fill(colour).frame(width: max(8, size * 0.28), height: 3)
        case .glow:
            Circle().fill(colour).frame(width: 5, height: 5)
                .shadow(color: colour, radius: 3)
                .shadow(color: colour.opacity(0.6), radius: 6)
        case .bar:
            RoundedRectangle(cornerRadius: 1.5).fill(colour).frame(width: size * 0.7, height: 2.5)
        case .none:
            Color.clear.frame(width: 4, height: 4)
        }
    }
}

/// Calendar shows today's day and date, like the real Dock.
struct CalendarIcon: View {
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let date = context.date
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(scheme == .dark ? Color(white: 0.13) : Color.white)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: size * 0.02, y: size * 0.01)
                VStack(spacing: -size * 0.04) {
                    Text(date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: size * 0.17, weight: .semibold))
                        .foregroundStyle(Color(red: 1, green: 0.23, blue: 0.19))
                    Text(date.formatted(.dateTime.day()))
                        .font(.system(size: size * 0.5, weight: .regular))
                        .foregroundStyle(scheme == .dark ? Color.white : Color.black)
                }
            }
            .padding(size * 0.08)   // match the margin built into normal app icons
            .frame(width: size, height: size)
        }
    }
}

/// A rounded bubble with a little pointer underneath, like the Apple Dock's labels.
struct PointerBubble: Shape {
    var radius: CGFloat = 9
    var arrow: CGFloat = 7
    /// Which side the little pointer is on (it points at the icon).
    var edge: Edge = .bottom
    func path(in r: CGRect) -> Path {
        switch edge {
        case .leading:
            let body = CGRect(x: r.minX + arrow, y: r.minY, width: r.width - arrow, height: r.height)
            var p = Path(roundedRect: body, cornerRadius: radius, style: .continuous)
            if arrow <= 0 { return p }
            p.move(to: CGPoint(x: body.minX, y: r.midY - arrow))
            p.addLine(to: CGPoint(x: r.minX, y: r.midY))
            p.addLine(to: CGPoint(x: body.minX, y: r.midY + arrow))
            p.closeSubpath()
            return p
        case .trailing:
            let body = CGRect(x: r.minX, y: r.minY, width: r.width - arrow, height: r.height)
            var p = Path(roundedRect: body, cornerRadius: radius, style: .continuous)
            if arrow <= 0 { return p }
            p.move(to: CGPoint(x: body.maxX, y: r.midY - arrow))
            p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            p.addLine(to: CGPoint(x: body.maxX, y: r.midY + arrow))
            p.closeSubpath()
            return p
        default:
            let body = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - arrow)
            var p = Path(roundedRect: body, cornerRadius: radius, style: .continuous)
            if arrow <= 0 { return p }
            p.move(to: CGPoint(x: r.midX - arrow, y: body.maxY))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.midX + arrow, y: body.maxY))
            p.closeSubpath()
            return p
        }
    }
}

/// The name bubble that appears above an icon when you hover over it.
struct DockLabel: View {
    let text: String
    let appearance: DockAppearance
    /// Which side the pointer is on: bottom for a bottom dock, the left for a left dock, and so on.
    var pointer: Edge = .bottom
    @Environment(\.colorScheme) private var scheme

    /// Settings > Behaviour > App names > "Show the little pointer".
    static var showsPointer: Bool { UserDefaults.standard.object(forKey: "labelPointer") as? Bool ?? true }

    var body: some View {
        let tail: CGFloat = Self.showsPointer ? 7 : 0
        if appearance.tahoeLayout {
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(scheme == .dark ? Color.white : Color.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .padding(pointer == .bottom ? .bottom : pointer == .leading ? .leading : .trailing, tail)   // room for the pointer
                .background(
                    PointerBubble(arrow: tail, edge: pointer)
                        .fill(scheme == .dark ? Color(white: 0.2).opacity(0.92) : Color(white: 0.96).opacity(0.94))
                        .overlay(PointerBubble(arrow: tail, edge: pointer).stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
                )
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        } else {
            Text(text)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(GlassBackground(style: appearance, cornerRadius: 10))
                .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
        }
    }
}

/// Which edge of the screen the dock sits on.
enum DockPosition: String, CaseIterable {
    case left, bottom, right
    var title: String {
        switch self {
        case .left: return "Left"
        case .bottom: return "Bottom"
        case .right: return "Right"
        }
    }
    /// How far the bottom-dock layout is turned to sit on this edge.
    var barTurn: Angle {
        switch self {
        case .bottom: return .zero
        case .left: return .degrees(90)
        case .right: return .degrees(-90)
        }
    }
}

/// Where the glossy edge of the "Apple" look shines.
enum ShineEdges: Int, CaseIterable {
    case topBottom = 0, sides = 1, off = 2
    var title: String {
        switch self {
        case .topBottom: return "Top & bottom"
        case .sides: return "Sides"
        case .off: return "Off"
        }
    }
}

/// The bar behind the icons.
struct DockBackground: View {
    let appearance: DockAppearance
    let cornerRadius: CGFloat
    var variant: Int = -1
    var scrim = false
    var subdued = false
    /// How see-through it is: 0 = clear, 0.5 = the look's normal amount, 1 = solid.
    var glass: CGFloat = DockUIState.currentGlass
    /// Where the glossy glass edge shines on the "Apple" look.
    var shine: ShineEdges = DockUIState.currentShine
    /// How the Liquid Glass look is drawn (Clear, Tinted or Frosted).
    var liquid: LiquidStyle = DockUIState.currentLiquid
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        base
            // Clearer: let more of what's behind show through.
            .opacity(glass < 0.5 ? 0.25 + glass * 1.5 : 1)
            // More solid: fill it in with a plain colour.
            .overlay {
                if glass > 0.5 && appearance != .minimal {
                    shape.fill(scheme == .dark ? Color(white: 0.12) : Color(white: 0.94))
                        .opacity(Double((glass - 0.5) * 2 * 0.92))
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private var base: some View {
        if appearance == .native && variant >= 0 {
            GlassBackground(style: .native, cornerRadius: cornerRadius,
                            variant: variant, scrim: scrim, subdued: subdued)
        } else if appearance == .native {
            nativeBar
        } else if [DockAppearance.clearLiquid, .clearGlass, .frosted].contains(appearance) {
            glassBar
        } else {
            extraBar
        }
    }

    /// The extra looks: plain colours, tints, outlines and so on.
    @ViewBuilder
    private var extraBar: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch appearance {
        case .realGlass:
            // The glass from MyNotch (LiquidGlass.swift), without its black
            LiquidDockGlass(cornerRadius: cornerRadius, style: liquid)
        case .smoked:
            GlassBackground(style: .frosted, cornerRadius: cornerRadius)
                .overlay(shape.fill(Color.black.opacity(0.45)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        case .tinted:
            GlassBackground(style: .clearGlass, cornerRadius: cornerRadius)
                .overlay(shape.fill(Color.accentColor.opacity(0.32)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5))
        case .gradient:
            shape.fill(LinearGradient(colors: [Color.accentColor.opacity(0.9), Color.purple.opacity(0.85), Color.pink.opacity(0.8)],
                                      startPoint: .leading, endPoint: .trailing))
                .overlay(shape.strokeBorder(Color.white.opacity(0.3), lineWidth: 0.5))
        case .solidDark:
            shape.fill(Color(white: 0.11))
                .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        case .solidLight:
            shape.fill(Color(white: 0.96))
                .overlay(shape.strokeBorder(Color.black.opacity(0.1), lineWidth: 0.5))
        case .outline:
            shape.fill(Color.primary.opacity(0.04))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.5))
        case .neon:
            shape.fill(Color.black.opacity(0.6))
                .overlay(shape.strokeBorder(Color.accentColor, lineWidth: 1.5))
                .shadow(color: Color.accentColor.opacity(0.8), radius: 6)
        default:   // .minimal: no bar at all, just the icons
            Color.clear
        }
    }

    /// Liquid Glass bar like the real Tahoe Dock: it blurs whatever is behind it,
    /// so windows underneath don't show through as ghostly shapes.
    private var nativeBar: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        // macOS's own glass adds a glowing rim that's brightest on the rounded ends.
        // Make the glass a little bigger than the bar and trim it to the bar's shape,
        // so that rim is cut off and only our top-and-bottom shine shows.
        return GlassBackground(style: .native, cornerRadius: cornerRadius + 4)
            .padding(-4)
            .clipShape(shape)
            .overlay(shape.fill(scheme == .dark ? Color.clear : Color.white.opacity(0.08)))
            .overlay(   // soft light just inside the top and bottom edges (measured from the real Dock)
                shape.fill(LinearGradient(stops: [
                    .init(color: Color.white.opacity(0.09), location: 0),
                    .init(color: Color.white.opacity(0), location: 0.14),
                    .init(color: Color.white.opacity(0), location: 0.86),
                    .init(color: Color.white.opacity(0.10), location: 1),
                ], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
            )
            .overlay {   // glossy glass edge: along the top and bottom like Tahoe's, or the sides
                if shine != .off {
                shape.strokeBorder(
                    LinearGradient(stops: [
                        // thin and grey like the real Dock's rim (about 36% white), same top and bottom
                        .init(color: Color.white.opacity(0.36), location: 0),
                        .init(color: Color.white.opacity(0.18), location: 0.12),
                        .init(color: Color.white.opacity(0.06), location: 0.5),
                        .init(color: Color.white.opacity(0.18), location: 0.88),
                        .init(color: Color.white.opacity(0.36), location: 1),
                    ], startPoint: shine == .sides ? .leading : .top,
                       endPoint: shine == .sides ? .trailing : .bottom),
                    lineWidth: 1)
                .mask { if shine == .topBottom { endFade } else { Color.white } }
                }
            }
            .overlay {   // a faint dark outline so the edge still shows on light backgrounds
                if scheme == .light {
                    shape.strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                        .padding(-0.5)
                }
            }
    }

    /// Fades the shine out around the rounded ends, so it runs along the long
    /// top and bottom edges like the real Dock instead of glowing at the sides.
    private var endFade: some View {
        GeometryReader { g in
            let end = min(0.45, cornerRadius * 1.3 / max(g.size.width, 1))
            LinearGradient(stops: [
                .init(color: Color.white.opacity(0.15), location: 0),
                .init(color: Color.white, location: end),
                .init(color: Color.white, location: 1 - end),
                .init(color: Color.white.opacity(0.15), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        }
    }

    private var glassBar: some View {
        GlassBackground(style: appearance, cornerRadius: cornerRadius)
            .overlay {
                if appearance == .clearLiquid {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.10)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.5)
                }
                if appearance == .frosted {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5)
                }
            }
    }
}

/// Liquid Glass (NSGlassEffectView) on macOS Tahoe and later, or the older blur.
///  - Clear Liquid Glass: Apple's clear glass (bends the edges, but blurs the middle)
///  - Frosted Glass: regular Liquid Glass (a bit more frosted)
///  - Classic Blur: the pre-Tahoe blurred look
struct GlassBackground: NSViewRepresentable {
    var style: DockAppearance
    var cornerRadius: CGFloat
    var variant: Int = -1
    var scrim = false
    var subdued = false
    var dark = false        // Liquid Glass: always the dark glass, like MyNotch
    var tint: NSColor? = nil   // Liquid Glass, Tinted: Apple's own glass tint

    /// Apple's hidden glass settings. Each one is only used if it really
    /// exists on this Mac, so a missing one is skipped instead of crashing.
    static func applyHidden(to view: NSView, key: String, value: Int) {
        let setter = NSSelectorFromString("set_\(key):")
        guard view.responds(to: setter) else { return }
        view.setValue(NSNumber(value: value), forKey: "_\(key)")
    }

    static var hiddenStylesAvailable: Bool {
        if #available(macOS 26.0, *) {
            return NSGlassEffectView().responds(to: NSSelectorFromString("set_variant:"))
        }
        return false
    }

    static let nativeTint = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.0, alpha: 0.12)
            : NSColor(white: 1.0, alpha: 0.35)
    }

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *), style != .frosted {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            if style == .clearLiquid || style == .realGlass { glass.style = .clear }
            if dark || style == .realGlass { glass.appearance = NSAppearance(named: .darkAqua) }
            if let tint { glass.tintColor = tint }
            if variant >= 0 {
                Self.applyHidden(to: glass, key: "variant", value: variant)
                Self.applyHidden(to: glass, key: "scrimState", value: scrim ? 1 : 0)
                Self.applyHidden(to: glass, key: "subduedState", value: subdued ? 1 : 0)
            }
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .menu
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        blur.layer?.cornerRadius = cornerRadius
        return blur
    }

    func updateNSView(_ view: NSView, context: Context) {
        // Only touch the glass when something really changed (redrawing glass is costly).
        if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView {
            if glass.cornerRadius != cornerRadius { glass.cornerRadius = cornerRadius }
            if glass.tintColor != tint { glass.tintColor = tint }
        } else if view.layer?.cornerRadius != cornerRadius {
            view.layer?.cornerRadius = cornerRadius
        }
    }
}
