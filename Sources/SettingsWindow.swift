import SwiftUI
import ServiceManagement
import AppKit
import UniformTypeIdentifiers

/// MyDock's own app window, laid out like System Settings: a sidebar on the
/// left and the settings for that page on the right. Open it from the menu bar
/// icon, with Cmd + comma, or by opening MyDock again from Finder or Launchpad.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private unowned let app: AppDelegate
    private var window: NSWindow?
    let nav = SettingsNav()

    init(app: AppDelegate) {
        self.app = app
        super.init()
        nav.cityDraft = app.widgets.weather.city
    }

    func show() {
        if window == nil {
            let view = SettingsView(app: app, model: app.model, ui: app.ui, nav: nav, widgets: app.widgets)
            let host = NSHostingController(rootView: view)
            let w = NSWindow(contentViewController: host)
            w.title = "MyDock"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            // A proper top bar with the page name, to grab and drag the window by.
            w.titlebarAppearsTransparent = false
            w.titleVisibility = .visible
            w.toolbar = NSToolbar(identifier: "MyDockSettingsToolbar")
            w.toolbarStyle = .unified
            w.isMovableByWindowBackground = true
            w.setContentSize(NSSize(width: 880, height: 620))
            w.minSize = NSSize(width: 720, height: 460)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("MyDockSettings")
            if !w.setFrameUsingName("MyDockSettings") { w.center() }
            window = w
        }
        // While the window is open MyDock acts like a normal app (Cmd-Tab, menus).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The Behaviour preview's clock only runs while you can actually see it.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let w = window else { return }
        if w.occlusionState.contains(.visible) && nav.page == .behaviour { nav.animator.start() }
        else { nav.animator.stop() }
    }

    func windowDidMiniaturize(_ notification: Notification) { nav.animator.stop() }

    func windowWillClose(_ notification: Notification) {
        nav.animator.stop()
        // Back to living only in the menu bar.
        NSApp.setActivationPolicy(.accessory)
    }
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, features, presets, appearance, size, position, behaviour, collections, widgets, about
    var id: String { rawValue }

    /// The sidebar groups pages under a few plain headings.
    var group: String {
        switch self {
        case .general, .features: return "Start here"
        case .presets, .appearance, .size: return "How it looks"
        case .position, .behaviour: return "Where it goes and how it moves"
        case .collections, .widgets: return "Extras"
        case .about: return "MyDock"
        }
    }
    static let groups = ["Start here", "How it looks", "Where it goes and how it moves", "Extras", "MyDock"]

    /// Extra words the search box looks for, so you can find a setting by what it does.
    var keywords: String {
        switch self {
        case .general: return "use mydock on off turn apple dock hide auto-hide automatically menu bar icon start login backup restore export import file update updates rebuild build check version"
        case .features: return "features on off switch turn enable disable widgets collections previews badges recent drop box shelf dividers names magnification auto-hide sounds sound effects icon pack icons animated background shimmer update click hide scroll gesture middle quit fade hidden"
        case .presets: return "preset look theme save style apple neon minimal clear"
        case .appearance: return "look glass liquid liquid glass mynotch clear tinted tint frosted lively corner round roundness shine edge colour color dot line mark spacing fill padding style animated background shimmer glow flow icon pack custom icons pictures app icons icon style mono tinted clear dim"
        case .size: return "size big small icon magnification magnify grow zoom preview video demo"
        case .position: return "position left right bottom screen display monitor folder fan list grid stack display as"
        case .behaviour: return "hide show delay animation bounce launch speed names labels tail pointer arrow bubble window previews recent apps minimise sounds sound effects volume"
        case .collections: return "collection group apps folder smart category games open all"
        case .widgets: return "widget music spotify timer stopwatch calendar events weather system stats cpu battery popup style styled glass line art bold poster minimal click play pause next song scrubber air quality humidity hourly upcoming events"
        case .about: return "about version credit j04ft help"
        }
    }

    var title: String {
        switch self {
        case .general: return "General"
        case .features: return "Features"
        case .presets: return "Presets"
        case .position: return "Position & Folders"
        case .appearance: return "Appearance"
        case .size: return "Size & Magnification"
        case .behaviour: return "Behaviour"
        case .collections: return "App Collections"
        case .widgets: return "Widgets"
        case .about: return "About MyDock"
        }
    }
    /// Colour of the page's icon tile, like System Settings.
    var tint: Color {
        switch self {
        case .general: return .gray
        case .features: return .mint
        case .presets: return .pink
        case .position: return .green
        case .appearance: return .blue
        case .size: return .indigo
        case .behaviour: return .orange
        case .collections: return .purple
        case .widgets: return .teal
        case .about: return .gray
        }
    }
    var subtitle: String {
        switch self {
        case .general: return "Turn MyDock on, and choose how it fits in with your Mac."
        case .features: return "Switch each extra on or off. Its settings only show while it's on."
        case .presets: return "Switch to a whole look in one click, or save your own."
        case .position: return "Which edge and screen the dock sits on, and how folders open."
        case .appearance: return "Choose the dock's look, its glass, its icons and how they sit in it."
        case .size: return "How big the icons are, and how much they grow under the pointer."
        case .behaviour: return "How the dock hides, shows, grows and bounces. The preview plays it out."
        case .collections: return "Groups of apps that share one spot in the dock."
        case .widgets: return "Little live tiles in the dock: music, timer, calendar, weather and more. Pick their design, popup style and what a click does."
        case .about: return "What MyDock can do, and who made it."
        }
    }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .features: return "switch.2"
        case .presets: return "sparkles"
        case .position: return "rectangle.lefthalf.inset.filled"
        case .appearance: return "paintbrush"
        case .size: return "plus.magnifyingglass"
        case .behaviour: return "slider.horizontal.3"
        case .collections: return "square.grid.2x2"
        case .widgets: return "square.grid.3x1.below.line.grid.1x2"
        case .about: return "info.circle"
        }
    }
}

final class SettingsNav: ObservableObject {
    @Published var page: SettingsPage? = .general
    /// What you've typed in the sidebar's search box.
    @Published var search = ""
    @Published var selectedCollection: UUID? = nil
    @Published var cityDraft = ""
    @Published var confirmResetAll = false
    /// The app picker on the App Collections page.
    @Published var pickingApps = false
    @Published var appSearch = ""
    /// The New Collection sheet and what's been picked on it so far.
    @Published var creatingCollection = false
    @Published var draftName = ""
    @Published var draftSymbol: String? = nil
    @Published var draftTint: String? = "blue"
    @Published var draftApps: [String] = []

    func startNewCollection() {
        draftName = ""
        draftSymbol = nil
        draftTint = "blue"
        draftApps = []
        appSearch = ""
        creatingCollection = true
    }
    /// Settings > Features: show all, only on, or only off.
    @Published var featureFilter = 0
    /// Widgets whose "Customise the popup" options are open.
    @Published var customising: Set<WidgetKind> = []
    /// The widget being customised in its own window (Settings > Widgets > Customise…).
    @Published var editingWidget: WidgetKind? = nil
    private var editToken: Any?

    init() {
        // Right-click a widget > Customise… opens its options straight away.
        editToken = NotificationCenter.default.addObserver(forName: Notification.Name("MyDockEditWidget"),
                                                           object: nil, queue: .main) { [weak self] note in
            if let raw = note.object as? String, let kind = WidgetKind(rawValue: raw) {
                self?.editingWidget = kind
            }
        }
    }
    /// Clock for the moving Behaviour preview.
    let animator = PreviewAnimator()
}

/// The coloured rounded-square icon used in the sidebar and page headers.
struct PageIcon: View {
    let page: SettingsPage
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: page.icon)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(page.tint.gradient))
            .shadow(color: .black.opacity(0.15), radius: 0.5, y: 0.5)
    }
}

/// Rounded corners, a fine edge and a soft shadow, so previews look like a little window onto your desktop.
struct PreviewFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
    }
}

extension DockAppearance {
    var detail: String {
        switch self {
        case .native: return "Matches the macOS Tahoe Dock."
        case .clearLiquid: return "Apple's clear Liquid Glass. Shows the most of your wallpaper."
        case .clearGlass: return "Regular Liquid Glass, a little more frosted."
        case .frosted: return "The blurred look from before macOS Tahoe."
        case .realGlass: return "Apple's clear Liquid Glass, the same glass as MyNotch. Make it Clear, Tinted or Frosted below."
        case .smoked: return "Dark, see-through glass."
        case .tinted: return "Glass tinted with your Mac's accent colour."
        case .gradient: return "A bold colour gradient."
        case .solidDark: return "A plain dark bar, nothing shows through."
        case .solidLight: return "A plain light bar, nothing shows through."
        case .outline: return "Just a thin outline around the icons."
        case .neon: return "Dark bar with a glowing accent-colour edge."
        case .minimal: return "No bar at all, just your icons."
        }
    }
}

struct SettingsView: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var model: DockModel
    @ObservedObject var ui: DockUIState
    @ObservedObject var nav: SettingsNav
    @ObservedObject var widgets: WidgetCenter

    var body: some View {
        NavigationSplitView {
            // The MyDock name stays pinned at the top; the list scrolls underneath it
            // in its own space, so nothing shows through behind it.
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("MyDock").font(.headline)
                        Text("Your dock, your way").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider().opacity(0.5)
                sidebarList
            }
            .searchable(text: $nav.search, placement: .sidebar, prompt: "Find a setting")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 270)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .navigationTitle((nav.page ?? .general).title)
        }
    }

    private var sidebarList: some View {
            List(selection: $nav.page) {
                ForEach(SettingsPage.groups, id: \.self) { group in
                    let pages = shownPages.filter { $0.group == group }
                    if !pages.isEmpty {
                        Section(group) {
                            ForEach(pages) { page in
                                Label {
                                    Text(page.title)
                                } icon: {
                                    PageIcon(page: page)
                                }
                                .padding(.vertical, 2)
                                .tag(page)
                            }
                        }
                    }
                }
                if shownPages.isEmpty {
                    Text("Nothing matches “\(nav.search)”.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
    }

    /// The pages that match the search box (all of them when it's empty).
    private var shownPages: [SettingsPage] {
        let words = nav.search.lowercased().split(separator: " ").map(String.init)
        // Pages for extras you've switched off in Features are hidden.
        let pages = SettingsPage.allCases.filter { page in
            switch page {
            case .widgets: return ui.widgetsOn
            case .collections: return ui.collectionsOn
            default: return true
            }
        }
        guard !words.isEmpty else { return pages }
        return pages.filter { page in
            let text = (page.title + " " + page.subtitle + " " + page.keywords).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch nav.page ?? .general {
        case .general: general
        case .features: featuresPage
        case .presets: presetsPage
        case .position: positionPage
        case .appearance: appearance
        case .size: size
        case .behaviour: behaviour
        case .collections: collections
        case .widgets: widgetsPage
        case .about: about
        }
    }

    // MARK: General

    private var general: some View {
        VStack(spacing: 0) {
            pageHeader(.general)
            generalForm
        }
    }

    /// The card at the top of General: is MyDock in charge, which version, and one big switch.
    private var statusCard: some View {
        let on = app.appleDock.useMyDock
        return HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(on ? Color.green : Color.secondary).frame(width: 8, height: 8)
                    Text(on ? "MyDock is your dock" : "The Apple Dock is in charge")
                        .font(.headline)
                }
                Text(on ? "The Apple Dock is tucked away until you quit MyDock."
                        : "Turn MyDock on to swap the Apple Dock for this one.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("Version \(AppDelegate.displayVersion)").font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { app.appleDock.useMyDock },
                set: { v in if v != app.appleDock.useMyDock { app.toggleUseMyDock() } }))
                .toggleStyle(.switch)
                .controlSize(.large)
                .labelsHidden()
        }
        .padding(.vertical, 6)
    }

    /// A Control Center style tile: tap to switch something on or off.
    private func quickTile(_ title: String, _ symbol: String, _ colour: Color, _ isOn: Binding<Bool>) -> some View {
        let on = isOn.wrappedValue
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { isOn.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? Color.white : Color.primary.opacity(0.7))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(on ? AnyShapeStyle(colour.gradient) : AnyShapeStyle(Color.primary.opacity(0.1))))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(on ? "On" : "Off").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(on ? 0.08 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Turn \(title) off" : "Turn \(title) on")
    }

    private func whatsNewRow(_ symbol: String, _ colour: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(colour.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    /// "Open at login": MyDock starts by itself when you log in to your Mac.
    private var openAtLoginRow: some View {
        Toggle(isOn: Binding(
            get: { SMAppService.mainApp.status == .enabled },
            set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                catch { NSLog("MyDock: open at login failed: \(error)") }
                app.objectWillChange.send()
            })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Open at login").font(.callout.weight(.medium))
                Text(SMAppService.mainApp.status == .requiresApproval
                     ? "Allow MyDock in System Settings > General > Login Items."
                     : "MyDock starts by itself when you log in to your Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
    }

    private var generalForm: some View {
        Form {
            Section {
                openAtLoginRow
            }
            Section {
                statusCard
            }
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 8)], spacing: 8) {
                    quickTile("Auto-hide", "rectangle.bottomthird.inset.filled", .gray,
                              Binding(get: { app.autoHide }, set: { on in if on != app.autoHide { app.toggleAutoHide() } }))
                    quickTile("Magnify", "plus.magnifyingglass", .indigo,
                              Binding(get: { model.magnification },
                                      set: { app.setDockSetting("magnification", NSNumber(value: $0)) }))
                    quickTile("Widgets", "square.grid.3x1.below.line.grid.1x2", .pink, $ui.widgetsOn)
                    quickTile("Previews", "macwindow.on.rectangle", .orange, $ui.windowPreviews)
                    quickTile("Animated", "sparkles.rectangle.stack", .purple, $ui.animatedBgOn)
                    quickTile("Sounds", "speaker.wave.2.fill", .orange, $ui.soundsOn)
                }
                .padding(.vertical, 4)
            } header: {
                HStack {
                    Text("Quick switches")
                    Spacer()
                    Button("All Features…") { nav.page = .features }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
            Section {
                whatsNewRow("drop.fill", .cyan, "Liquid Glass",
                            "The dock now uses the same Liquid Glass as MyNotch, without the black. Make it Clear, Tinted or Frosted in Appearance > Dock glass.")
                whatsNewRow("app.badge.fill", .pink, "Ready-made icon styles",
                            "Make every dock icon Mono, Tinted, Clear or Dim in Appearance > App icons.")
                whatsNewRow("plus.magnifyingglass", .indigo, "Magnification preview",
                            "Size & Magnification now plays a moving preview, so you see the change as you move the sliders.")
                whatsNewRow("rectangle.inset.filled.on.rectangle", .purple, "Richer widget popups",
                            "Music has a song scrubber, Up Next groups events by day, and Weather shows hours, air quality and humidity. Pick a popup style in Customise…: Match widget, Styled, Glass, Line art, Bold, Poster or Minimal.")
                whatsNewRow("hand.tap.fill", .orange, "Widget clicks",
                            "Choose what clicking each widget does, like Play/Pause for music. Widgets > Customise… > Click.")
                whatsNewRow("scribble.variable", .teal, "Line art widgets",
                            "One bold line drawing, like a mountain for the weather, with the live info on top. Choose the line thickness, ends and tile in Customise.")
                whatsNewRow("rectangle.3.group.fill", .indigo, "Designs for wide widgets, and a simpler Widgets page",
                            "Wide widgets can use every design. Press Customise… on a widget to set its size, look and popup in one place.")
                whatsNewRow("paintpalette.fill", .orange, "Widget designs",
                            "Bold, Minimal, Ring, Glass and Poster looks for widgets, with your own colour, font and symbol style. The live info stays.")
                whatsNewRow("plus.square.on.square", .purple, "Make collections in one go",
                            "Name, icon, colour and apps on one sheet, picked from a grid of your apps. No Finder window.")
                whatsNewRow("square.grid.3x1.below.line.grid.1x2", .pink, "Widget icons",
                            "Give any small widget a plain icon instead of live info, in Widgets > Customise.")
                whatsNewRow("square.grid.2x2.fill", .purple, "App Collections, rebuilt",
                            "A new look for the bubble with Open All, smart collections that fill themselves, and an app picker with search.")
                whatsNewRow("cursorarrow.click.2", .blue, "Clicks & gestures",
                            "Click to hide, scroll on icons, fade hidden apps and middle-click to quit.")
                whatsNewRow("switch.2", .mint, "A tidier Features page",
                            "Cards you can filter by On and Off, with tips that show once something's on.")
                whatsNewRow("arrow.down.circle.fill", .blue, "Update without Terminal",
                            "Menu bar icon > Check for Updates… builds the newest MyDock for you.")
            } header: {
                Text("New in version \(AppDelegate.displayVersion)")
            }
            Section {
                HStack {
                    Toggle("Automatically hide and show the Dock", isOn: Binding(
                        get: { app.autoHide },
                        set: { on in if on != app.autoHide { app.toggleAutoHide() } }))
                    resetArrow(!app.autoHide) { app.toggleAutoHide() }
                }
            } footer: {
                Text("Quitting MyDock always brings the Apple Dock back. If the Apple Dock ever goes missing, press Cmd + Option + D.")
                    .foregroundStyle(.secondary)
            }
            if ui.updatesOn {
                UpdateSettings()
            }
            Section {
                HStack {
                    Toggle("Show MyDock in the menu bar", isOn: Binding(
                        get: { app.showInMenuBar },
                        set: { app.setShowInMenuBar($0) }))
                    resetArrow(!app.showInMenuBar) { app.setShowInMenuBar(true) }
                }
            } footer: {
                Text("When it's hidden, open MyDock again from Finder, Launchpad or Spotlight to come back to these settings.")
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Apps kept in the Dock", value: "\(max(0, model.pinned.count))")
                LabeledContent("Apps open right now", value: "\(model.runningIDs.count)")
                LabeledContent("Folders", value: "\(model.others.count)")
                Button("Reload Apps from the Apple Dock") { model.reload() }
            } footer: {
                Text("MyDock shows the same apps and folders as your Apple Dock.")
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Back Up…") { app.exportBackup() }
                    Button("Restore from Backup…") { app.importBackup() }
                    Spacer()
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("Saves your whole setup to one file: looks, apps, folders, collections, widgets and presets. Restore it later, or on another Mac.")
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Reset All Settings…") { nav.confirmResetAll = true }
                    Spacer()
                    Button("Quit MyDock") { app.quitApp() }
                }
            } footer: {
                Text("Resetting puts every look, size and behaviour setting back to how it started. Your apps, collections and widgets stay.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset all MyDock settings?", isPresented: $nav.confirmResetAll) {
            Button("Reset All Settings", role: .destructive) { app.resetAllSettings() }
        }
    }

    // MARK: Features

    private var featuresPage: some View {
        VStack(spacing: 0) {
            pageHeader(.features)
            featureFilterBar
            ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                featureGroup {
                    featureRow("Auto-hide", "The dock slides away until you move to the screen edge.",
                               "rectangle.bottomthird.inset.filled", .gray, ["Move the pointer to the bottom of the screen to bring the dock back.", "Change how fast it shows and hides in Behaviour > Auto-hide."],
                               Binding(get: { app.autoHide }, set: { on in if on != app.autoHide { app.toggleAutoHide() } }))
                    featureRow("Magnification", "Icons grow as the pointer moves over them.",
                               "plus.magnifyingglass", .indigo, ["Move the pointer along the dock to see icons grow.", "Pick how big they get in Size & Magnification."],
                               Binding(get: { model.magnification },
                                       set: { app.setDockSetting("magnification", NSNumber(value: $0)) }))
                    featureRow("App names", "A name label above the icon you point at.",
                               "character.bubble", .blue, ["Point at any icon to see its name.", "Turn the little tail under the name on or off in Behaviour > App names."], $ui.showLabels)
                    featureRow("Keyboard control", "Press Control-Option-D, then arrows and Return to open things.",
                               "keyboard", .indigo, ["Press Control-Option-D to start.", "Use the arrow keys to move, Return to open, and Esc to stop."], $ui.keyboardOn)
                    featureRow("Update button", "Rebuilds MyDock with the newest code, no Terminal needed.",
                               "arrow.down.circle.fill", .blue,
                               ["Click the MyDock menu bar icon and choose Check for Updates…",
                                "Or use General > Updates. MyDock closes and opens again by itself when it's done."],
                               $ui.updatesOn)
                    featureRow("Hide Apple Dock in full screen", "Stops the Apple Dock popping up in full-screen apps and games.",
                               "arrow.down.right.and.arrow.up.left", .red,
                               ["Works by itself: the pointer is kept just off the very bottom edge, except in the corners.", "MyDock's own dock still opens there as normal."],
                               $ui.fullScreenGuardOn)
                } header: {
                    Text("Dock basics")
                }
                featureGroup {
                    featureRow("Window previews", "Hover an open app to see its windows.",
                               "macwindow.on.rectangle", .orange, ["Rest the pointer on an open app for a moment.", "Click a window to bring it to the front. Change the size and wait time in Behaviour > Window previews."], $ui.windowPreviews)
                    featureRow("Live icons", "The Clock app shows the real time, and Downloads shows a progress bar.",
                               "clock.badge.checkmark", .green, ["Keep Clock or your Downloads folder in the dock to see it working."], $ui.liveIconsOn)
                    featureRow("Badges", "Red number badges on apps, like 3 new messages.",
                               "app.badge", .red, ["Badges come from the apps themselves, like Mail or Messages.", "If none show up, allow MyDock in System Settings > Privacy & Security > Accessibility."], $ui.showBadges)
                    featureRow("Recent apps", "Apps you used lately, in their own spot near the Bin.",
                               "clock.arrow.circlepath", .teal, ["Quit an app that isn't kept in the dock and it moves here.", "Right-click one to keep it for good, or choose Remove from Recents."], $ui.showRecents)
                } header: {
                    Text("Apps")
                }
                featureGroup {
                    featureRow("Widgets", "Live tiles: music, timer, calendar, weather and stats.",
                               "square.grid.3x1.below.line.grid.1x2", .pink, ["Add, remove and arrange them in Settings > Widgets.", "Right-click a widget and choose Customise… to pick its design, popup style and what a click does."], $ui.widgetsOn)
                    featureRow("App Collections", "Groups of apps sharing one spot in the dock.",
                               "square.grid.2x2", .purple, ["Make one in Settings > Collections, then pick its apps.", "Drag an app onto a collection in the dock to add it."], $ui.collectionsOn)
                    featureRow("Drop Box", "Hold a dragged file over Finder to park it for later.",
                               "tray", .brown, ["Drag a file and hold it over Finder in the dock for a moment.", "Drag files back out when you need them, or right-click Finder > Open Drop Box."], $ui.dropBoxOn)
                    featureRow("Dividers", "Your own separator lines between apps.",
                               "line.3.vertical", .gray, ["Right-click an app and choose MyDock > Add Divider After.", "Drag a divider to move it, or right-click it to remove it."], $ui.dividersOn)
                    featureRow("Dock per desktop", "Each desktop (Space) keeps its own apps and order.",
                               "rectangle.3.group", .blue, ["Switch to a desktop and arrange the apps there.", "Each desktop remembers its own layout."], $ui.perSpaceOn)
                } header: {
                    Text("Extras")
                }
                featureGroup {
                    featureRow("Colour tint", "The dock takes on a wash of colour, from your wallpaper or one you pick.",
                               "paintpalette.fill", .orange, ["In Appearance, pick From wallpaper or Custom colour, and how strong it is.", "Black and white or moving wallpapers look grey, so pick a custom colour for those."], $ui.wallpaperTintOn)
                    featureRow("Drag highlight", "Drag a file over the dock and the apps that can open it light up.",
                               "hand.point.up.left.fill", .cyan, ["Start dragging a file from Finder towards the dock."], $ui.dragHighlightOn)
                    featureRow("Animated background", "A gentle shimmer, flowing colours or a drifting glow behind the icons.",
                               "sparkles.rectangle.stack", .purple,
                               ["Pick the motion, colours, speed and strength in Appearance > Animated background.",
                                "It pauses while the dock is hidden, and the graphics chip does the drawing, so it's light on your Mac."],
                               $ui.animatedBgOn)
                    featureRow("Icon packs", "Swap app icons for your own pictures, only in MyDock.",
                               "photo.on.rectangle.angled", .pink,
                               ["One app: right-click it in the dock and choose MyDock > Change Icon…",
                                "A whole pack: in Appearance > Icon pack, choose a folder of pictures named after your apps, like Safari.png."],
                               $ui.iconPacksOn)
                    featureRow("Sounds", "A little sound when an app opens, quits, or something's dropped on the dock.",
                               "speaker.wave.2.fill", .orange,
                               ["Pick each sound and the volume in Behaviour > Sounds.",
                                "Open an app from the dock to hear it."],
                               $ui.soundsOn)
                } header: {
                    Text("Look & sound")
                } footer: {
                    Text("Switching something off hides it from the dock and from Settings. Nothing is deleted, so switching it back on brings it all back.")
                        .foregroundStyle(.secondary)
                }
                featureGroup {
                    featureRow("Click to hide", "Click the app you're using to tuck it away. Click again to bring it back.",
                               "eye.slash", .gray,
                               ["Click the icon of the app in front. It hides, like pressing Cmd-H."],
                               $ui.clickToHideOn)
                    featureRow("Scroll on icons", "Scroll up on an open app to see all its windows, down to hide it.",
                               "arrow.up.arrow.down", .blue,
                               ["Point at an open app in the dock and swipe up or down with two fingers (or the scroll wheel)."],
                               $ui.scrollGesturesOn)
                    featureRow("Fade hidden apps", "Apps you've hidden look see-through, so you can spot them.",
                               "circle.lefthalf.filled", .indigo,
                               ["Hide an app with Cmd-H and its icon fades."],
                               $ui.dimHiddenOn)
                    featureRow("Middle-click to quit", "Click an app with the scroll wheel to quit it.",
                               "computermouse", .red,
                               ["Press the scroll wheel down on an open app's icon. Finder can't be quit this way."],
                               $ui.middleQuitOn)
                } header: {
                    Text("Clicks & gestures")
                }
                featureGroup {
                    IslandPreview()
                        .padding(.vertical, 4)
                    featureRow("Island popups", "A black pill at the top of the screen showing music, timers and charging.",
                               "capsule.fill", .black, ["Play music, start a timer or plug in your charger to see it."], $ui.islandOn)
                } header: {
                    Text("Island popups (preview)")
                } footer: {
                    Text("Off to start with. It sits around the camera notch, never takes clicks, and only wakes up when music, a timer or charging changes.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            }
        }
    }

    /// All / On / Off, at the top of the Features page.
    private var featureFilterBar: some View {
        HStack {
            Picker("Show", selection: $nav.featureFilter) {
                Text("All").tag(0)
                Text("On").tag(1)
                Text("Off").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)
            Spacer()
            Text("Click a switch to turn something on. Its settings appear in the other pages.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
    }

    /// A group of feature cards with a heading, laid out in a grid.
    private func featureGroup<C: View, H: View>(@ViewBuilder _ content: () -> C,
                                                @ViewBuilder header: () -> H) -> some View {
        featureGroup(content, header: header, footer: { EmptyView() })
    }

    private func featureGroup<C: View, H: View, F: View>(@ViewBuilder _ content: () -> C,
                                                         @ViewBuilder header: () -> H,
                                                         @ViewBuilder footer: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header()
                .font(.headline)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10, alignment: .top)],
                      alignment: .leading, spacing: 10) {
                content()
            }
            footer()
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// One feature card: coloured icon, name, one line about it, and its switch.
    /// While it's on, the card takes on the feature's colour and shows a short how-to.
    @ViewBuilder
    private func featureRow(_ title: String, _ detail: String, _ symbol: String, _ colour: Color,
                            _ steps: [String], _ isOn: Binding<Bool>) -> some View {
        let on = isOn.wrappedValue
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if nav.featureFilter == 0 || (nav.featureFilter == 1) == on {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colour.gradient))
                        .shadow(color: .black.opacity(0.15), radius: 0.5, y: 0.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.callout.weight(.semibold))
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Toggle(title, isOn: isOn.animation(.easeInOut(duration: 0.2)))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }
                // A short how-to, so you know where to find it and how to use it.
                if on {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Image(systemName: "arrow.turn.down.right").font(.system(size: 8, weight: .semibold))
                                Text(step).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 42)
                    .transition(.opacity)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(shape.fill(on ? colour.opacity(0.10) : Color.primary.opacity(0.035)))
            .overlay(shape.strokeBorder(on ? colour.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    // MARK: Shared pieces

    /// A page with the live dock preview fixed at the top, so it stays in view
    /// while you scroll through the settings underneath.
    private func withPreview<Content: View>(_ page: SettingsPage, showWidgets: Bool = false,
                                            @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            pageHeader(page)
            Group {
                if page == .size {
                    MagnifyPreview(model: model, ui: ui,
                                   turnOn: { app.setDockSetting("magnification", NSNumber(value: true)) })
                } else if page == .behaviour {
                    BehaviourPreview(model: model, ui: ui, anim: nav.animator, autoHide: app.autoHide,
                                     turnOnMagnification: { app.setDockSetting("magnification", NSNumber(value: true)) })
                } else {
                    DockPreview(model: model, ui: ui, widgets: widgets, showWidgets: showWidgets)
                }
            }
            .modifier(PreviewFrame())
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 4)
            Form { content() }
                .formStyle(.grouped)
        }
    }

    /// Big icon, title and one line about the page, at the top of each page.
    private func pageHeader(_ page: SettingsPage) -> some View {
        HStack(spacing: 12) {
            PageIcon(page: page, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title).font(.title2.weight(.bold))
                Text(page.subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Divider().opacity(0.35) }
    }

    /// A small round arrow that puts one setting back to how it started.
    /// It only shows once you've changed that setting.
    private func resetArrow(_ changed: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help("Back to default")
        .opacity(changed ? 1 : 0)
        .disabled(!changed)
    }

    /// A slider with fine-tune controls: it snaps to `step`, shows its value
    /// (when `format` is given), and has − and + buttons that move it one step.
    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        _ low: String, _ high: String, step: Double? = nil, reset: Double? = nil,
                        format: ((Double) -> String)? = nil) -> some View {
        func snap(_ v: Double) -> Double {
            let s = step.map { (v / $0).rounded() * $0 } ?? v
            return min(range.upperBound, max(range.lowerBound, s))
        }
        let nudge = step ?? (range.upperBound - range.lowerBound) / 50
        return LabeledContent(title) {
            HStack(spacing: 6) {
                Button { value.wrappedValue = snap(value.wrappedValue - nudge) } label: {
                    Image(systemName: "minus").font(.system(size: 10, weight: .bold)).frame(width: 18, height: 18)
                }
                .buttonStyle(.borderless)
                .disabled(value.wrappedValue <= range.lowerBound)
                .help("A little less")
                Slider(value: Binding(get: { value.wrappedValue },
                                      set: { v in
                                          let n = snap(v)
                                          if abs(n - value.wrappedValue) > 0.0001 { value.wrappedValue = n }
                                      }),
                       in: range) {
                    EmptyView()
                } minimumValueLabel: {
                    Text(low).font(.caption)
                } maximumValueLabel: {
                    Text(high).font(.caption)
                }
                Button { value.wrappedValue = snap(value.wrappedValue + nudge) } label: {
                    Image(systemName: "plus").font(.system(size: 10, weight: .bold)).frame(width: 18, height: 18)
                }
                .buttonStyle(.borderless)
                .disabled(value.wrappedValue >= range.upperBound)
                .help("A little more")
                if let format {
                    Text(format(value.wrappedValue))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }
                if let reset {
                    resetArrow(abs(value.wrappedValue - reset) > 0.001) { value.wrappedValue = reset }
                }
            }
        }
    }

    private func points(_ v: Double) -> String { "\(Int(v.rounded())) pt" }
    private func seconds(_ v: Double) -> String { String(format: "%.2f s", v) }

    private func cgBinding(_ get: @escaping () -> CGFloat, _ set: @escaping (CGFloat) -> Void) -> Binding<Double> {
        Binding(get: { Double(get()) }, set: { set(CGFloat($0)) })
    }

    // MARK: Presets

    private var presetsPage: some View {
        withPreview(.presets) {
            PresetsSection(store: app.presets,
                           apply: { values in
                               PresetStore.apply(values, ui: ui, widgets: widgets, app: app)
                           },
                           saveCurrent: {
                               guard let name = app.askForName(title: "Name this preset", initial: "My Dock"),
                                     !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                               app.presets.save(name, PresetStore.captureFull(ui: ui, widgets: widgets, model: model))
                           },
                           saveCurrentAs: { name in
                               app.presets.save(name, PresetStore.captureFull(ui: ui, widgets: widgets, model: model))
                           })
        }
    }

    // MARK: Position & Folders

    private var positionPage: some View {
        withPreview(.position) {
            Section {
                HStack {
                    Picker("Position on screen", selection: $ui.position) {
                        ForEach(DockPosition.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    resetArrow(ui.position != .bottom) { ui.position = .bottom }
                }
                if NSScreen.screens.count > 1 {
                    Picker("Screen", selection: $ui.screenName) {
                        Text("Main screen").tag("")
                        Text("Follow the mouse (any screen)").tag("follow")
                        ForEach(NSScreen.screens.map(\.localizedName), id: \.self) { Text($0).tag($0) }
                    }
                }
            } header: {
                Text("Where the dock sits")
            }
            Section {
                Text("To add a folder to the dock: select it in Finder, then choose File > Add to Dock (Control-Shift-Command-T). It appears next to the Bin.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FolderStylePreview(ui: ui, model: model)
                HStack {
                    Picker("Folders open as", selection: $ui.stackStyle) {
                        ForEach(StackStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    resetArrow(ui.stackStyle != .grid) { ui.stackStyle = .grid }
                }
            } header: {
                Text("Folders")
            } footer: {
                Text("You can also pick a style for one folder: right-click it in the dock and choose Display as.")
            }
        }
    }

    // MARK: Appearance

    private var appearance: some View {
        withPreview(.appearance) {
            Section {
                slider("Icons fill the bar", cgBinding({ ui.barPadding }, { ui.barPadding = $0 }), 2...14,
                       "More", "Less", step: 1, reset: 5, format: points)
                slider("Space between icons", cgBinding({ ui.iconSpacing }, { ui.iconSpacing = $0 }), 0...20,
                       "Tight", "Roomy", step: 1, reset: 0, format: points)
                slider("Glass", cgBinding({ ui.glassAmount }, { ui.glassAmount = $0 }), 0...1,
                       "Clear", "Solid", step: 0.05, reset: 0.5,
                       format: { abs($0 - 0.5) < 0.01 ? "Normal" : "\(Int(($0 * 100).rounded()))%" })
                if ui.wallpaperTintOn {
                    Picker("Tint colour", selection: $ui.tintCustom) {
                        Text("From wallpaper").tag(false)
                        Text("Custom colour").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if ui.tintCustom {
                        ColorPicker("Pick a colour",
                                    selection: Binding(get: { Color(nsColor: ui.customTintColour) },
                                                       set: { ui.customTintColour = NSColor($0) }),
                                    supportsOpacity: false)
                    }
                    slider("Tint strength", $ui.wallpaperTintAmount, 0.1...0.8, "Faint", "Strong", step: 0.05, reset: 0.35,
                           format: { "\(Int(($0 * 100).rounded()))%" })
                }
                slider("Corner roundness", cgBinding({ ui.cornerRoundness }, { ui.cornerRoundness = $0 }), 0...0.5,
                       "Square", "Round", step: 0.02, reset: Double(DockUIState.nativeRoundness),
                       format: { abs($0 - Double(DockUIState.nativeRoundness)) < 0.005 ? "Apple" : "\(Int(($0 * 200).rounded()))%" })
                if ui.appearance == .native {
                    HStack {
                        Picker("Glass shine", selection: $ui.shineEdges) {
                            ForEach(ShineEdges.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        resetArrow(ui.shineEdges != .topBottom) { ui.shineEdges = .topBottom }
                    }
                }
            } header: {
                Text("Layout")
            }
            Section {
                HStack(spacing: 10) {
                    ForEach(IndicatorStyle.allCases, id: \.self) { style in
                        markChoice(style)
                    }
                    Spacer(minLength: 0)
                    resetArrow(ui.indicator != .dot) { ui.indicator = .dot }
                }
                .padding(.vertical, 4)
                HStack(spacing: 10) {
                    Text("Colour")
                    Spacer()
                    ForEach(MarkColour.allCases, id: \.self) { colour in
                        Button { ui.markColour = colour } label: {
                            Circle()
                                .fill(colour == .auto
                                      ? AnyShapeStyle(LinearGradient(colors: [.white, .black], startPoint: .topLeading, endPoint: .bottomTrailing))
                                      : AnyShapeStyle(colour.color))
                                .frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.8),
                                                               lineWidth: ui.markColour == colour ? 2 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .help(colour.title)
                    }
                    resetArrow(ui.markColour != .auto) { ui.markColour = .auto }
                }
            } header: {
                Text("Open apps")
            } footer: {
                Text("The mark under apps that are running.").foregroundStyle(.secondary)
            }
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(DockAppearance.allCases, id: \.self) { look in
                        lookCard(look)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("Dock look")
            } footer: {
                Text(ui.appearance.detail).foregroundStyle(.secondary)
            }
            if ui.appearance == .realGlass {
                liquidGlassSection
            }
            if ui.animatedBgOn {
                animatedBackgroundSection
            }
            IconStyleSettings(model: model)
            if ui.iconPacksOn {
                IconPackSettings(model: model)
            }
            Section {
                Button("Reset Appearance to Defaults") {
                    app.setAppearance(.realGlass)
                    ui.resetAppearance()
                }
            }
        }
    }

    /// One open-app mark choice: a little icon with the mark under it.
    private func markChoice(_ style: IndicatorStyle) -> some View {
        let selected = ui.indicator == style
        return Button { ui.indicator = style } label: {
            VStack(spacing: 4) {
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: [.blue, .purple], startPoint: .top, endPoint: .bottom))
                        .frame(width: 26, height: 26)
                    RunningMark(style: style, size: 26, colour: ui.markColour.color)
                        .frame(height: 6)
                }
                .frame(width: 58, height: 48)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
                Text(style.title).font(.caption).foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
    }

    /// One dock look, shown as a mini bar on a colourful background.
    private func lookCard(_ look: DockAppearance) -> some View {
        let selected = ui.appearance == look
        return Button { app.setAppearance(look) } label: {
            VStack(spacing: 6) {
                ZStack {
                    LinearGradient(colors: [.blue, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                    HStack(spacing: 5) {
                        ForEach(0..<4, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.white.opacity(0.9))
                                .frame(width: 16, height: 16)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(DockBackground(appearance: look, cornerRadius: 10, glass: 0.5))
                    .padding(.top, 22)
                }
                .frame(height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2.5 : 1))
                HStack(spacing: 4) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    }
                    Text(look.title).font(.callout.weight(selected ? .semibold : .regular))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(look.detail)
    }

    // MARK: Behaviour

    private var behaviour: some View {
        withPreview(.behaviour) {
            if app.autoHide {
                Section {
                    slider("Show after", $ui.showDelay, 0...1, "Instantly", "1 sec", step: 0.02, reset: 0.08, format: seconds)
                    slider("Hide after", $ui.hideDelay, 0...2, "Instantly", "2 sec", step: 0.05, reset: 0.3, format: seconds)
                    slider("Slide speed", $ui.slideDuration, 0.08...0.8, "Fast", "Slow", step: 0.01, reset: 0.25, format: seconds)
                    slider("Gap from screen edge", cgBinding({ ui.edgeGap }, { ui.edgeGap = $0 }), 0...24,
                           "None", "Floating", step: 1, reset: 2, format: points)
                } header: {
                    Text("Auto-hide")
                }
            }
            if ui.showLabels {
                Section {
                    HStack {
                        Toggle("Little pointer under the name", isOn: $ui.labelPointer)
                        resetArrow(!ui.labelPointer) { ui.labelPointer = true }
                    }
                } header: {
                    Text("App names")
                }
            }
            if ui.windowPreviews {
                Section {
                    slider("Size", $ui.previewScale, 0.6...1.6, "Smaller", "Bigger", step: 0.05, reset: 1,
                           format: { abs($0 - 1) < 0.01 ? "Normal" : "\(Int(($0 * 100).rounded()))%" })
                    slider("Wait before showing", $ui.previewDelay, 0.1...1.5, "Quick", "Slow", step: 0.1, reset: 0.7,
                           format: { String(format: "%.1fs", $0) })
                    HStack {
                        Toggle("Window names", isOn: $ui.previewTitles)
                        resetArrow(!ui.previewTitles) { ui.previewTitles = true }
                    }
                    HStack {
                        Toggle("Close, minimise and full screen buttons", isOn: $ui.previewButtons)
                        resetArrow(!ui.previewButtons) { ui.previewButtons = true }
                    }
                } header: {
                    Text("Window previews")
                }
            }
            Section {
                HStack {
                    Picker("Opening apps", selection: $ui.launchAnimation) {
                        ForEach(LaunchAnimation.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    resetArrow(ui.launchAnimation != .bounce) { ui.launchAnimation = .bounce }
                }
                HStack {
                    Picker("Hiding", selection: $ui.hideAnimation) {
                        ForEach(HideAnimation.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    resetArrow(ui.hideAnimation != .slide) { ui.hideAnimation = .slide }
                }
                HStack {
                    Picker("Popups", selection: $ui.popupAnimation) {
                        ForEach(PopupAnimation.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    resetArrow(ui.popupAnimation != .spring) { ui.popupAnimation = .spring }
                }
                slider("Animation speed", $ui.animationSpeed, 0.5...2, "Slow", "Fast", step: 0.1, reset: 1,
                       format: { String(format: "%.1f×", $0) })
            } header: {
                Text("Animations")
            } footer: {
                Text("Popups are what open from folders, collections and widgets.")
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Picker("Effect", selection: Binding(get: { app.minimiseEffect },
                                                        set: { app.setMinimiseEffect($0) })) {
                        Text("Genie").tag("genie")
                        Text("Scale").tag("scale")
                    }
                    resetArrow(app.minimiseEffect != "genie") { app.setMinimiseEffect("genie") }
                }
                Toggle("Minimise into the app's icon", isOn: Binding(get: { app.minimiseIntoApp },
                                                                     set: { app.setMinimiseIntoApp($0) }))
            } header: {
                Text("Minimising windows")
            } footer: {
                Text("macOS does the minimising, so this changes the Apple Dock's setting too. Changing “into the app's icon” restarts the Apple Dock once.")
                    .foregroundStyle(.secondary)
            }
            if ui.soundsOn {
                SoundSettings()
            }
            Section {
                Button("Reset Behaviour to Defaults") { ui.resetBehaviour() }
            }
        }
    }

    // MARK: Size

    private var size: some View {
        withPreview(.size) {
            Section {
                slider("Size", Binding(get: { Double(model.tileSize) },
                                       set: { app.setDockSetting("tilesize", NSNumber(value: $0.rounded())) }),
                       24...100, "Small", "Large", step: 2, reset: 48, format: points)
                HStack {
                    Toggle("Magnification", isOn: Binding(get: { model.magnification },
                                                         set: { app.setDockSetting("magnification", NSNumber(value: $0)) }))
                    resetArrow(model.magnification) { app.setDockSetting("magnification", NSNumber(value: false)) }
                }
                if model.magnification {
                    slider("Magnified size", Binding(get: { Double(model.largeSize) },
                                                     set: { app.setDockSetting("largesize", NSNumber(value: $0.rounded())) }),
                           32...128, "Small", "Large", step: 2, reset: 128, format: points)
                    slider("Icons that grow", $ui.magnifyRange, 1.2...5, "Few", "Many", step: 0.1, reset: 2.6, format: { String(format: "%.1f", $0) })
                    slider("Grow speed", $ui.magnifySpeed, 0.04...0.5, "Fast", "Slow", step: 0.01, reset: 0.18)
                }
            } footer: {
                let fitted = ui.fittedTile(model: model, widgets: widgets)
                VStack(alignment: .leading, spacing: 4) {
                    if fitted < model.tileSize {
                        Text("Your dock is too full to fit across the screen at this size, so it's shrunk to \(Int(fitted)) pt, like the Apple Dock does. Remove some apps or make widgets small to get bigger icons.")
                            .foregroundStyle(.orange)
                    }
                    Text("These are the Apple Dock's own settings, so both docks stay the same size. The Apple Dock gets the new size when you stop using MyDock (changing it now would make it pop up).")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Reset Size to Defaults") { app.resetDockSize() }
            }
        }
    }

    // MARK: Collections

    private var collections: some View {
        HStack(spacing: 0) {
            collectionSidebar
                .frame(width: 240)
            Divider()
            collectionDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $nav.pickingApps) {
            if let id = nav.selectedCollection {
                CollectionAppPicker(model: model, collectionID: id, nav: nav)
            }
        }
    }

    /// The list of collections on the left, with + (new, or smart from a kind of app) and −.
    private var collectionSidebar: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)
                .sheet(isPresented: $nav.creatingCollection) {
                    NewCollectionSheet(model: model, nav: nav)
                }
            HStack {
                Text("Your collections").font(.headline)
                Spacer()
                Text("\(model.collections.count)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 6)
            List(selection: $nav.selectedCollection) {
                ForEach(model.collections) { c in
                    let apps = model.collectionApps[c.dockID] ?? []
                    HStack(spacing: 10) {
                        CollectionIcon(icons: apps.prefix(4).map { model.icon(for: $0) },
                                       size: 34, symbol: c.symbol, tint: c.tint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name.isEmpty ? "Untitled" : c.name).font(.body.weight(.medium)).lineLimit(1)
                            HStack(spacing: 4) {
                                Text(apps.count == 1 ? "1 app" : "\(apps.count) apps")
                                if c.smartCategory != nil {
                                    Text("Smart")
                                        .font(.system(size: 9, weight: .semibold))
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                    .tag(c.id)
                    .contextMenu {
                        Button("Open All Apps") { model.openAll(apps) }
                        Button("Duplicate") { model.duplicateCollection(c.id) }
                        Divider()
                        Button("Delete", role: .destructive) {
                            model.deleteCollection(c.id)
                            if nav.selectedCollection == c.id { nav.selectedCollection = nil }
                        }
                    }
                }
            }
            Divider()
            HStack(spacing: 2) {
                newCollectionMenu {
                    Image(systemName: "plus").frame(width: 22, height: 20)
                }
                .help("New collection")
                Button {
                    if let id = nav.selectedCollection {
                        model.deleteCollection(id)
                        nav.selectedCollection = nil
                    }
                } label: { Image(systemName: "minus").frame(width: 22, height: 20) }
                .disabled(nav.selectedCollection == nil)
                .help("Delete the selected collection")
                Spacer()
                Button {
                    if let id = nav.selectedCollection { model.moveCollection(id, by: -1) }
                } label: { Image(systemName: "chevron.up").frame(width: 22, height: 20) }
                .disabled(nav.selectedCollection == nil || model.collections.first?.id == nav.selectedCollection)
                .help("Move left in the dock")
                Button {
                    if let id = nav.selectedCollection { model.moveCollection(id, by: 1) }
                } label: { Image(systemName: "chevron.down").frame(width: 22, height: 20) }
                .disabled(nav.selectedCollection == nil || model.collections.last?.id == nav.selectedCollection)
                .help("Move right in the dock")
            }
            .buttonStyle(.borderless)
            .padding(6)
        }
    }

    /// The + menu: an empty collection, or a smart one for a kind of app you have.
    private func newCollectionMenu<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        Menu {
            Button("New Collection…") { app.newCollection() }
            let kinds = AppCatalog.shared.usefulCategories
            if !kinds.isEmpty {
                Divider()
                Section("Smart collection (fills itself)") {
                    ForEach(kinds) { k in
                        Button("\(k.kind.title) (\(k.count) apps)") {
                            model.addSmartCollection(k.kind)
                            nav.selectedCollection = model.collections.last?.id
                        }
                    }
                }
            }
        } label: {
            label()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder
    private var collectionDetail: some View {
        if let id = nav.selectedCollection, let c = model.collections.first(where: { $0.id == id }) {
            let apps = model.collectionApps[c.dockID] ?? []
            VStack(spacing: 0) {
                CollectionPreview(collection: c, apps: apps, model: model, ui: ui, style: StackStyle.style(for: c.dockID))
                    .modifier(PreviewFrame())
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 2)
                Form {
                    collectionBasics(c)
                    collectionIconSection(c, apps: apps)
                    collectionAppsSection(c, apps: apps)
                    Section {
                        HStack {
                            Button("Open All Apps") { model.openAll(apps) }
                                .disabled(apps.isEmpty)
                            Button("Duplicate") {
                                model.duplicateCollection(id)
                                nav.selectedCollection = model.collections.last?.id
                            }
                            Spacer()
                            Button("Delete Collection", role: .destructive) {
                                model.deleteCollection(id)
                                nav.selectedCollection = nil
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                    guard c.smartCategory == nil else { return false }
                    for provider in providers {
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in
                            guard let url else { return }
                            DispatchQueue.main.async { model.addApps([url], to: id) }
                        }
                    }
                    return true
                }
            }
        } else {
            collectionsWelcome
        }
    }

    /// Name, how it opens, and whether it's smart.
    private func collectionBasics(_ c: AppCollection) -> some View {
        let id = c.id
        return Section {
            TextField("Name", text: Binding(get: { c.name }, set: { model.renameCollection(id, to: $0) }))
            Picker("Opens as", selection: Binding(
                get: { StackStyle.hasOwnStyle(c.dockID) ? StackStyle.style(for: c.dockID).rawValue : "default" },
                set: { value in
                    StackStyle.set(StackStyle(rawValue: value), for: c.dockID)
                    model.objectWillChange.send()
                })) {
                Text("Default (\(StackStyle.defaultStyle.title))").tag("default")
                ForEach(StackStyle.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            Toggle(isOn: Binding(
                get: { c.smartCategory != nil },
                set: { on in
                    let first = AppCatalog.shared.usefulCategories.first?.kind.id ?? AppCategory.all[0].id
                    model.setSmart(id, category: on ? first : nil)
                })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Smart collection")
                    Text("Fills itself with every app of one kind, including ones you install later.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let category = c.smartCategory {
                Picker("Kind of app", selection: Binding(get: { category },
                                                         set: { model.setSmart(id, category: $0) })) {
                    ForEach(AppCategory.all) { kind in
                        Text("\(kind.title) (\(AppCatalog.shared.apps(in: kind.id).count))").tag(kind.id)
                    }
                }
            }
        } header: {
            Text("Collection")
        }
    }

    private func collectionIconSection(_ c: AppCollection, apps: [DockItem]) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 38, maximum: 44), spacing: 8)],
                      alignment: .leading, spacing: 8) {
                iconChoice(c, apps: apps, symbol: nil)
                ForEach(CollectionStyle.symbols, id: \.self) { symbol in
                    iconChoice(c, apps: apps, symbol: symbol)
                }
            }
            .padding(.vertical, 4)
            if c.symbol != nil {
                HStack(spacing: 8) {
                    Text("Colour")
                    Spacer()
                    ForEach(CollectionStyle.colours, id: \.self) { colour in
                        Button { model.setCollectionIcon(c.id, symbol: c.symbol, tint: colour) } label: {
                            Circle()
                                .fill(CollectionStyle.colour(colour).gradient)
                                .frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.8),
                                                               lineWidth: (c.tint ?? "blue") == colour ? 2 : 0)
                                    .padding(-3))
                        }
                        .buttonStyle(.plain)
                        .help(colour.capitalized)
                    }
                }
            }
        } header: {
            Text("Dock icon")
        } footer: {
            Text("The first choice shows a mini grid of the apps inside, like a folder on iPhone.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func collectionAppsSection(_ c: AppCollection, apps: [DockItem]) -> some View {
        let id = c.id
        Section {
            if apps.isEmpty {
                Text(c.smartCategory != nil
                     ? "No apps of this kind yet. Try another kind of app above."
                     : "No apps yet. Click Choose Apps, or drag apps here from Finder.")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(apps.enumerated()), id: \.element.id) { i, a in
                HStack(spacing: 10) {
                    Image(nsImage: model.icon(for: a)).resizable().interpolation(.high)
                        .frame(width: 26, height: 26)
                    Text(a.name)
                    if model.isRunning(a) {
                        Circle().fill(Color.green).frame(width: 6, height: 6).help("Open now")
                    }
                    Spacer()
                    if c.smartCategory == nil {
                        Button { model.moveApp(in: id, from: i, to: i - 1) } label: {
                            Image(systemName: "chevron.up").frame(width: 20, height: 20)
                        }
                        .disabled(i == 0)
                        .help("Move up")
                        Button { model.moveApp(in: id, from: i, to: i + 1) } label: {
                            Image(systemName: "chevron.down").frame(width: 20, height: 20)
                        }
                        .disabled(i == apps.count - 1)
                        .help("Move down")
                        Button { model.removeApp(a.url.path, from: id) } label: {
                            Image(systemName: "minus.circle.fill").frame(width: 20, height: 20)
                        }
                        .foregroundStyle(.secondary)
                        .help("Remove from this collection")
                    }
                }
                .buttonStyle(.borderless)
            }
            if c.smartCategory == nil {
                HStack {
                    Button("Choose Apps…") {
                        AppCatalog.shared.load()
                        nav.appSearch = ""
                        nav.pickingApps = true
                    }
                    Button("Add from Finder…") { app.chooseApps(for: id) }
                }
            }
        } header: {
            Text(apps.count == 1 ? "1 app" : "\(apps.count) apps")
        } footer: {
            Text(c.smartCategory != nil
                 ? "A smart collection keeps itself up to date. Turn Smart off to pick the apps yourself."
                 : "The order here is the order in the popup. You can also drag apps from Finder onto this page, or onto the collection in the dock.")
                .foregroundStyle(.secondary)
        }
    }

    /// Shown when no collection is picked: what collections are, and quick ways to start.
    private var collectionsWelcome: some View {
        VStack(spacing: 0) {
            pageHeader(.collections)
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: -10) {
                        CollectionIcon(icons: [], size: 64, symbol: "gamecontroller.fill", tint: "purple")
                            .rotationEffect(.degrees(-8))
                        CollectionIcon(icons: Array(model.pinned.prefix(4)).map { model.icon(for: $0) }, size: 76)
                            .zIndex(1)
                        CollectionIcon(icons: [], size: 64, symbol: "hammer.fill", tint: "graphite")
                            .rotationEffect(.degrees(8))
                    }
                    .padding(.top, 24)
                    Text(model.collections.isEmpty ? "Put groups of apps in one spot" : "Choose a collection on the left")
                        .font(.title3.weight(.semibold))
                    Text("A collection sits in your dock like one app. Click it and its apps pop up in a bubble. Smart collections fill themselves with every game, design app or tool you have.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 420)
                    HStack(spacing: 10) {
                        Button("New Collection…") { app.newCollection() }
                        .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                    let kinds = AppCatalog.shared.usefulCategories
                    if !kinds.isEmpty {
                        Text("Or start a smart one").font(.headline).padding(.top, 8)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                            ForEach(kinds) { k in
                                Button {
                                    model.addSmartCollection(k.kind)
                                    nav.selectedCollection = model.collections.last?.id
                                } label: {
                                    HStack(spacing: 10) {
                                        CollectionIcon(icons: [], size: 30, symbol: k.kind.symbol, tint: k.kind.tint)
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(k.kind.title).font(.callout.weight(.medium))
                                            Text("\(k.count) apps").font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.primary.opacity(0.05)))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: 520)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
    }

    /// One choice of dock icon for a collection.
    private func iconChoice(_ c: AppCollection, apps: [DockItem], symbol: String?) -> some View {
        let selected = c.symbol == symbol
        return Button { model.setCollectionIcon(c.id, symbol: symbol, tint: c.tint) } label: {
            CollectionIcon(icons: apps.prefix(4).map { model.icon(for: $0) }, size: 36,
                           symbol: symbol, tint: c.tint)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0))
        }
        .buttonStyle(.plain)
        .help(symbol == nil ? "Mini grid of the apps" : "Use this picture")
    }

    // MARK: Widgets

    private var widgetsPage: some View {
        withPreview(.widgets, showWidgets: true) {
            Section {
                ForEach(WidgetKind.allCases, id: \.self) { kind in
                    widgetRow(kind)
                }
            } header: {
                Text("Your widgets")
            } footer: {
                Text("Switch a widget on to add it to your dock. Press Customise to choose its size, design and what its popup shows. In the dock, drag a widget to move it, or right-click it for more.")
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Picker("Classic colours", selection: $widgets.theme) {
                        ForEach(WidgetTheme.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    resetArrow(widgets.theme != .auto) { widgets.theme = .auto }
                }
                PopupSyncToggle(sizes: PopupSizes.shared)
            } header: {
                Text("All widgets")
            } footer: {
                Text("Classic colours are for widgets using the Classic design. Auto follows your Mac's light or dark mode.")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: Binding(get: { nav.editingWidget != nil },
                                    set: { if !$0 { nav.editingWidget = nil } })) {
            if let kind = nav.editingWidget {
                WidgetEditorSheet(kind: kind, center: widgets, nav: nav)
            }
        }
    }

    /// One widget: its icon, name, what it's set to, Customise… and an on/off switch.
    private func widgetRow(_ kind: WidgetKind) -> some View {
        let on = widgets.isOn(kind)
        return HStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(WidgetIcons.colour(for: kind).gradient))
                .opacity(on ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.body.weight(.medium))
                Text(on ? widgetSummary(kind) : kind.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if on {
                Button("Customise…") { nav.editingWidget = kind }
                    .controlSize(.small)
            }
            Toggle("", isOn: Binding(get: { widgets.isOn(kind) }, set: { widgets.set(kind, on: $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    /// "Wide · Line art design", shown under a widget that's on.
    private func widgetSummary(_ kind: WidgetKind) -> String {
        let look = WidgetLooks.shared.look(for: kind)
        return (widgets.isWide(kind) ? "Wide" : "Small") + " · " + look.design.title + " design"
    }

    // MARK: About

    private var about: some View {
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [Color.accentColor.opacity(0.45), .clear],
                                             center: .center, startRadius: 10, endRadius: 120))
                        .frame(width: 240, height: 240)
                        .blur(radius: 10)
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 136, height: 136)
                        .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
                }
                .frame(height: 190)
                .padding(.top, 10)
                VStack(spacing: 4) {
                    Text("MyDock").font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("Version \(AppDelegate.versionText)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text("Your dock, your way.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    aboutCard("drop.fill", .cyan, "Liquid Glass", "The same glass as MyNotch: clear, tinted or frosted.")
                    aboutCard("sparkles", .blue, "12 more looks", "The Apple Dock look, plus neon, tinted and more.")
                    aboutCard("person.crop.square", .pink, "Presets", "Switch looks in one click, or save your whole dock.")
                    aboutCard("macwindow.on.rectangle", .orange, "Window previews", "Hover an app to see, close or minimise its windows.")
                    aboutCard("music.note", .red, "Widgets", "Music, timer, calendar, weather and stats, with rich popups in your style.")
                    aboutCard("square.grid.2x2.fill", .purple, "App Collections", "Groups of apps in one spot.")
                    aboutCard("folder.fill", .cyan, "Folders your way", "Open folders as a grid, fan or list.")
                    aboutCard("tray.fill", .brown, "Drop Box", "Park files on Finder and drag them out later.")
                    aboutCard("rectangle.lefthalf.inset.filled", .green, "Any edge, any screen", "Bottom, left or right, on any display.")
                    Group {
                    aboutCard("wand.and.stars", .indigo, "Smart collections", "Collections that fill themselves with every game or tool you have.")
                    aboutCard("cursorarrow.click.2", .blue, "Clicks & gestures", "Click to hide, scroll on icons, middle-click to quit.")
                    aboutCard("photo.on.rectangle.angled", .pink, "Icon styles & packs", "Mono, tinted, clear or dim icons, or your own pictures.")
                    aboutCard("sparkles.rectangle.stack", .purple, "Animated backgrounds", "Shimmer, flowing colours or a drifting glow.")
                    }
                }
                .frame(maxWidth: 520)
                HStack(spacing: 10) {
                    Button("Open Settings Folder") {
                        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser
                            .appendingPathComponent("Library/Preferences"))
                    }
                    Button("Reload Apps") { model.reload() }
                    Button("Choose Features") { nav.page = .features }
                }
                .controlSize(.large)
                VStack(spacing: 4) {
                    Text("Made by J04FT").font(.headline)
                    Link("github.com/J04FT", destination: URL(string: "https://github.com/J04FT")!)
                        .font(.callout)
                    Link("Support on Ko-fi", destination: URL(string: "https://ko-fi.com/j04ft")!)
                        .font(.callout)
                }
                .padding(.top, 4)
                Text("MyDock only changes the Apple Dock's own settings, and puts them back when you quit.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                    .padding(.bottom, 20)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
    }

    private func aboutCard(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// A live, mini copy of your dock on your wallpaper, so you can see changes as you make them.
struct DockPreview: View {
    @ObservedObject var model: DockModel
    @ObservedObject var ui: DockUIState
    @ObservedObject var widgets: WidgetCenter
    var showWidgets = false

    static var wallpaper: NSImage? = {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        let t = min(model.tileSize, 48)
        let barHeight = ui.barHeight(tile: t)
        ZStack(alignment: .bottom) {
            background
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(model.pinned.prefix(showWidgets ? 4 : 8))) { item in
                    VStack(spacing: 0) {
                        Group {
                            if item.bundleID == "com.apple.iCal" {
                                CalendarIcon(size: t)
                            } else {
                                Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
                                    .frame(width: t, height: t)
                            }
                        }
                        RunningMark(style: ui.indicator, size: t)
                            .opacity(model.isRunning(item) ? 1 : 0)
                            .frame(height: 6)
                    }
                    .padding(.horizontal, 2 + ui.iconSpacing / 2)
                }
                if showWidgets {
                    ForEach(widgets.enabled, id: \.self) { kind in
                        VStack(spacing: 0) {
                            WidgetTile(kind: kind, size: t, wide: widgets.isWide(kind), center: widgets)
                                .environment(\.widgetTheme, widgets.theme)
                            Color.clear.frame(width: 1, height: 6)
                        }
                        .padding(.horizontal, 2 + ui.iconSpacing / 2)
                    }
                }
            }
            .padding(.horizontal, ui.appearance.tahoeLayout ? 2 : 10)
            .padding(.top, ui.topPad)
            .padding(.bottom, ui.bottomPad)
            .background(alignment: .bottom) {
                DockBackground(appearance: ui.appearance, cornerRadius: barHeight * ui.cornerRoundness,
                               variant: ui.glassVariant, scrim: ui.glassScrim, subdued: ui.glassSubdued,
                           glass: ui.glassAmount, shine: ui.shineEdges)
                    .frame(height: barHeight)
                    .id("\(ui.appearance.rawValue)-\(ui.glassKey)")
                    .overlay {
                        if ui.animatedBgOn {
                            AnimatedBarBackground(motion: ui.bgMotion, colours: ui.bgColours,
                                                  speed: ui.bgSpeed, strength: ui.bgStrength,
                                                  cornerRadius: barHeight * ui.cornerRoundness, running: true)
                                .frame(height: barHeight)
                                .allowsHitTesting(false)
                        }
                    }
            }
            .padding(.bottom, 10 + ui.edgeGap)
        }
        .frame(height: 150)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(.easeOut(duration: 0.15), value: ui.barPadding)
        .animation(.easeOut(duration: 0.15), value: ui.iconSpacing)
    }

    @ViewBuilder
    private var background: some View {
        if let image = Self.wallpaper {
            GeometryReader { g in
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
                    .clipped()
            }
        } else {
            LinearGradient(colors: [.indigo, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// A small picture of a real folder from your dock (or Downloads) opening in the
/// chosen style, so you can see what Grid, Fan and List look like before picking.
struct FolderStylePreview: View {
    @ObservedObject var ui: DockUIState
    let folderName: String
    let folderIcon: NSImage
    let files: [(name: String, icon: NSImage)]

    init(ui: DockUIState, model: DockModel) {
        self.ui = ui
        let url = model.others.first(where: { $0.kind == .folder })?.url
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        folderName = FileManager.default.displayName(atPath: url.path)
        folderIcon = NSWorkspace.shared.icon(forFile: url.path)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        var list: [(name: String, icon: NSImage)] = []
        for n in names.sorted() where !n.hasPrefix(".") {
            let path = url.appendingPathComponent(n).path
            list.append((n, NSWorkspace.shared.icon(forFile: path)))
            if list.count == 6 { break }
        }
        if list.isEmpty {
            // An empty folder: show a few made-up files so the style still shows.
            for n in ["Photo.jpg", "Notes.txt", "Song.mp3", "Report.pdf"] {
                list.append((n, NSWorkspace.shared.icon(for: .data)))
            }
        }
        files = list
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.38), Color(red: 0.30, green: 0.18, blue: 0.34)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 6) {
                Group {
                    switch ui.stackStyle {
                    case .grid: grid
                    case .fan: fan
                    case .list: list
                    }
                }
                .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                .id(ui.stackStyle)
                // The folder sitting in a little dock.
                Image(nsImage: folderIcon)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .padding(.horizontal, 40)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.ultraThinMaterial))
                    .padding(.bottom, 8)
            }
        }
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: ui.stackStyle)
    }

    private var grid: some View {
        VStack(spacing: 6) {
            Text(folderName).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 4), count: 3), spacing: 6) {
                ForEach(files.indices, id: \.self) { i in
                    VStack(spacing: 2) {
                        Image(nsImage: files[i].icon).resizable().frame(width: 40, height: 40)
                        Text(files[i].name).font(.system(size: 9)).foregroundStyle(.white)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .frame(width: 64)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial))
        .environment(\.colorScheme, .dark)
    }

    private var fan: some View {
        let shown = Array(files.prefix(5))
        return VStack(alignment: .trailing, spacing: 4) {
            ForEach(shown.indices.reversed(), id: \.self) { i in
                HStack(spacing: 8) {
                    Text(shown[i].name).font(.system(size: 10, weight: .medium)).foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                    Image(nsImage: shown[i].icon).resizable().frame(width: 30, height: 30)
                }
                // Bends to the right as it goes up, like the Apple Dock's fan.
                .offset(x: CGFloat(i * i) * 2.5)
                .rotationEffect(.degrees(Double(i) * -2), anchor: .trailing)
            }
        }
        .offset(x: -40)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(files.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    Image(nsImage: files[i].icon).resizable().frame(width: 20, height: 20)
                    Text(files[i].name).font(.system(size: 11)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
            }
        }
        .frame(width: 200)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.ultraThinMaterial))
        .environment(\.colorScheme, .dark)
    }
}


/// The popup options for one widget (Settings > Widgets > Customise the popup).
struct WidgetOptionsView: View {
    let kind: WidgetKind
    let center: WidgetCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PopupSizeOption(kind: kind, sizes: PopupSizes.shared)
            options
        }
    }

    @ViewBuilder
    private var options: some View {
        switch kind {
        case .clock: ClockOptions(c: center.clock)
        case .actions: ActionsOptions(a: center.actions)
        case .stats: StatsOptions(s: center.stats)
        case .weather: WeatherOptions(w: center.weather)
        case .timer: TimerOptions(t: center.timer)
        case .clipboard: ClipboardOptions(c: center.clipboard)
        default: EmptyView()
        }
    }
}

/// Settings > Widgets: one size for every popup.
private struct PopupSyncToggle: View {
    @ObservedObject var sizes: PopupSizes
    var body: some View {
        Toggle("Same popup size for every widget", isOn: $sizes.synced)
    }
}

/// The size slider for one widget's popup.
private struct PopupSizeOption: View {
    let kind: WidgetKind
    @ObservedObject var sizes: PopupSizes

    var body: some View {
        let value = sizes.scale(kind)
        HStack(spacing: 8) {
            Text(sizes.synced ? "Popup size (all)" : "Popup size")
            Slider(value: Binding(get: { value }, set: { sizes.set(kind, ($0 * 20).rounded() / 20) }),
                   in: 0.7...1.5) {
                EmptyView()
            } minimumValueLabel: {
                Text("Smaller").font(.caption)
            } maximumValueLabel: {
                Text("Bigger").font(.caption)
            }
            Text(abs(value - 1) < 0.01 ? "Normal" : "\(Int((value * 100).rounded()))%")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
            Button { sizes.set(kind, nil) } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .opacity(abs(value - 1) < 0.01 ? 0 : 1)
            .help("Back to normal")
        }
    }
}

/// A row of pill-shaped on/off choices that wrap onto new lines.
struct ChipPicker<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    let isOn: (Item) -> Bool
    let toggle: (Item) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                let on = isOn(item)
                Button { toggle(item) } label: {
                    HStack(spacing: 4) {
                        if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                        Text(title(item)).lineLimit(1)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(Capsule().fill(on ? Color.accentColor : Color.primary.opacity(0.08)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct ClockOptions: View {
    @ObservedObject var c: ClockWidget
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("24-hour time", isOn: $c.use24Hour)
            Text("Places to show").font(.caption).foregroundStyle(.secondary)
            ChipPicker(items: ClockWidget.allPlaces.map(\.zone),
                       title: { z in ClockWidget.allPlaces.first { $0.zone == z }?.name ?? z },
                       isOn: { c.cities.contains($0) },
                       toggle: { z in
                           if c.cities.contains(z) { c.cities.removeAll { $0 == z } } else { c.cities.append(z) }
                       })
        }
    }
}

private struct ActionsOptions: View {
    @ObservedObject var a: ActionsWidget
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Actions to show (the first three also go on the wide widget)").font(.caption).foregroundStyle(.secondary)
            ChipPicker(items: ActionsWidget.Action.allCases, title: \.title,
                       isOn: { a.shown.contains($0) },
                       toggle: { act in
                           if a.shown.contains(act) {
                               if a.shown.count > 1 { a.shown.removeAll { $0 == act } }
                           } else {
                               a.shown = ActionsWidget.Action.allCases.filter { a.shown.contains($0) || $0 == act }
                           }
                       })
        }
    }
}

private struct StatsOptions: View {
    @ObservedObject var s: StatsWidget
    static let meters = ["cpu", "memory", "disk", "battery"]
    static let names = ["cpu": "Processor", "memory": "Memory", "disk": "Disk", "battery": "Battery"]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Meters to show").font(.caption).foregroundStyle(.secondary)
            ChipPicker(items: Self.meters, title: { Self.names[$0] ?? $0 },
                       isOn: { s.shown.contains($0) },
                       toggle: { m in
                           if s.shown.contains(m) {
                               if s.shown.count > 1 { s.shown.removeAll { $0 == m } }
                           } else {
                               s.shown = Self.meters.filter { s.shown.contains($0) || $0 == m }
                           }
                       })
        }
    }
}

private struct WeatherOptions: View {
    @ObservedObject var w: WeatherWidget
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Temperature", selection: $w.unit) {
                Text("Automatic").tag("auto")
                Text("°C").tag("c")
                Text("°F").tag("f")
            }
            .pickerStyle(.segmented)
            Stepper("Days in the forecast: \(w.daysShown)", value: $w.daysShown, in: 1...6)
            Toggle("Show the next few hours", isOn: $w.showHourly)
            Toggle("Show air quality and humidity", isOn: $w.showDetails)
        }
    }
}

private struct ClipboardOptions: View {
    @ObservedObject var c: ClipboardWidget
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Stepper("Remember the last \(c.limit) things", value: $c.limit, in: 3...30)
            Text("Kept only while MyDock is open, never saved. Passwords from password managers are skipped.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct TimerOptions: View {
    @ObservedObject var t: TimerWidget
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quick-start buttons").font(.caption).foregroundStyle(.secondary)
            ChipPicker(items: TimerWidget.allPresets,
                       title: { $0 == 60 ? "1 hr" : "\(Int($0)) min" },
                       isOn: { t.presets.contains($0) },
                       toggle: { m in
                           if t.presets.contains(m) {
                               if t.presets.count > 1 { t.presets.removeAll { $0 == m } }
                           } else {
                               t.presets = TimerWidget.allPresets.filter { t.presets.contains($0) || $0 == m }
                           }
                       })
        }
    }
}


// MARK: Animated background (Settings > Appearance)

extension SettingsView {
    var animatedBackgroundSection: some View {
        Section {
            HStack {
                Picker("Motion", selection: $ui.bgMotion) {
                    ForEach(BackgroundMotion.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                resetArrow(ui.bgMotion != .shimmer) { ui.bgMotion = .shimmer }
            }
            if ui.bgMotion != .shimmer {
                HStack {
                    Picker("Colours", selection: $ui.bgPalette) {
                        ForEach(BackgroundPalette.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    resetArrow(ui.bgPalette != .ocean) { ui.bgPalette = .ocean }
                }
            }
            slider("Speed", $ui.bgSpeed, 0.4...2.5, "Slow", "Fast", step: 0.1, reset: 1,
                   format: { String(format: "%.1f×", $0) })
            slider("Strength", $ui.bgStrength, 0.1...0.8, "Faint", "Strong", step: 0.05, reset: 0.35,
                   format: { "\(Int(($0 * 100).rounded()))%" })
        } header: {
            Text("Animated background")
        } footer: {
            Text(ui.bgMotion.detail + (ui.bgPalette == .tint && ui.bgMotion != .shimmer ? " Tint colour uses the colour from Colour tint." : ""))
                .foregroundStyle(.secondary)
        }
    }
}

/// Pick the widget's dock icon: Live (its real info) or one of a few icons.
struct WidgetIconOption: View {
    let kind: WidgetKind
    @ObservedObject var icons: WidgetIcons

    var body: some View {
        HStack(spacing: 8) {
            choice(nil)
            ForEach(WidgetIcons.choices(for: kind), id: \.self) { symbol in
                choice(symbol)
            }
        }
    }

    private func choice(_ symbol: String?) -> some View {
        let selected = icons.icon(for: kind) == symbol
        return Button { icons.set(symbol, for: kind) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(symbol == nil ? AnyShapeStyle(Color.primary.opacity(0.08))
                                        : AnyShapeStyle(WidgetIcons.colour(for: kind).gradient))
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                } else {
                    Text("Live").font(.system(size: 10, weight: .semibold))
                }
            }
            .frame(width: 34, height: 34)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0)
                .padding(-2))
        }
        .buttonStyle(.plain)
        .help(symbol == nil ? "Show live info" : "Use this icon")
    }
}

/// Which place the Weather widget found, so you can check it's the right one.
struct WeatherPlaceLabel: View {
    @ObservedObject var w: WeatherWidget

    var body: some View {
        if w.failed && w.placeName.isEmpty && !w.city.isEmpty {
            Label("Couldn't find “\(w.city)”. Check the spelling.", systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(.orange)
        } else if !w.placeName.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(.secondary)
                Text("Showing \(w.placeName)")
                if let t = w.temperature {
                    Text("· \(Int(t.rounded()))\(w.unitSymbol)").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
    }
}


/// Settings > Widgets > Customise…: everything about one widget, in plain steps.
/// Size, then design, then the dock icon, then what the popup shows.
struct WidgetEditorSheet: View {
    let kind: WidgetKind
    @ObservedObject var center: WidgetCenter
    @ObservedObject var nav: SettingsNav
    @ObservedObject var looks = WidgetLooks.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    card("1. Size", "Small takes one icon's space. Wide shows more and is wider.") { sizePicker }
                    card("2. Design", "Changes how it looks. The live info stays the same.") {
                        WidgetLookOption(kind: kind, center: center)
                    }
                    if !center.isWide(kind) {
                        card("3. Dock icon", "Live shows the real info. Pick a symbol to show that instead.") {
                            WidgetIconOption(kind: kind, icons: WidgetIcons.shared)
                        }
                    }
                    if kind == .weather {
                        card("Your town", "Add the country after a comma if it finds the wrong place, like “Perth, Scotland”.") {
                            WeatherTownField(w: center.weather, nav: nav)
                        }
                    }
                    card("Click", "What happens when you click the widget. Right-click > Open always opens the popup.") {
                        WidgetClickOption(kind: kind, center: center)
                    }
                    card("Popup style", "How the popup looks. Match widget follows the design you picked above.") {
                        PopupStyleOption(kind: kind)
                    }
                    card("Popup", "What the popup shows.") {
                        WidgetOptionsView(kind: kind, center: center)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 660, height: 640)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(WidgetIcons.colour(for: kind).gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.title3.weight(.semibold))
                Text(kind.detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button("Done") { nav.editingWidget = nil }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        }
        .padding(20)
    }

    private func card<Content: View>(_ title: String, _ subtitle: String,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private var sizePicker: some View {
        HStack(alignment: .bottom, spacing: 14) {
            sizeChoice(wide: false)
            sizeChoice(wide: true)
            Spacer(minLength: 0)
        }
    }

    /// A live preview of the widget at that size. Click it to choose it.
    private func sizeChoice(wide: Bool) -> some View {
        let selected = center.isWide(kind) == wide
        return Button { center.setWide(kind, wide) } label: {
            VStack(spacing: 6) {
                WidgetTile(kind: kind, size: 56, wide: wide, center: center)
                    .environment(\.widgetTheme, center.theme)
                    .allowsHitTesting(false)
                    .frame(height: 64)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0))
                Text(wide ? "Wide" : "Small")
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
    }
}

/// The weather town box, with Save and the place it found.
private struct WeatherTownField: View {
    @ObservedObject var w: WeatherWidget
    @ObservedObject var nav: SettingsNav

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Town or city", text: $nav.cityDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { w.city = nav.cityDraft }
                Button("Save") { w.city = nav.cityDraft }
                    .disabled(nav.cityDraft == w.city)
            }
            WeatherPlaceLabel(w: w)
        }
        .onAppear { nav.cityDraft = w.city }
    }
}

// MARK: Appearance > Dock glass (only for the Liquid Glass look)
extension SettingsView {
    var liquidGlassSection: some View {
        Section {
            HStack {
                Picker("Glass", selection: $ui.liquidLook) {
                    ForEach(LiquidLook.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                resetArrow(ui.liquidLook != .clear) { ui.liquidLook = .clear }
            }
            if ui.liquidLook == .tinted {
                LabeledContent("Tint colour") {
                    HStack(spacing: 8) {
                        ForEach(LiquidTint.swatches.indices, id: \.self) { i in
                            liquidSwatch(LiquidTint.swatches[i].id, LiquidTint.swatches[i].name,
                                         Color(nsColor: LiquidTint.swatches[i].colour))
                        }
                        Divider().frame(height: 18)
                        liquidSwatch("wallpaper", "From your wallpaper", nil)
                        liquidSwatch("custom", "Pick your own colour", nil)
                    }
                }
                if ui.liquidTint == "custom" {
                    ColorPicker("Your colour",
                                selection: Binding(get: { Color(nsColor: ui.customTintColour) },
                                                   set: { ui.customTintColour = NSColor($0) }),
                                supportsOpacity: false)
                }
                slider("Tint strength", $ui.liquidTintStrength, 0.1...0.9, "Faint", "Strong", step: 0.05, reset: 0.35,
                       format: { "\(Int(($0 * 100).rounded()))%" })
            }
            slider("Edge shine", $ui.liquidShine, 0...1, "None", "Bright", step: 0.05, reset: 0.5,
                   format: { abs($0 - 0.5) < 0.01 ? "Normal" : "\(Int(($0 * 100).rounded()))%" })
            Toggle(isOn: $ui.livelyGlass) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lively glass")
                    Text("Draws the glass at full strength, like MyNotch. Turn off if the glass looks odd. Shows after the dock hides and comes back.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Dock glass")
        } footer: {
            Text(ui.liquidLook.detail + " The Glass slider in Layout makes it clearer or more solid.")
                .foregroundStyle(.secondary)
        }
    }

    private func liquidSwatch(_ id: String, _ name: String, _ colour: Color?) -> some View {
        let picked = ui.liquidTint == id
        return Button { ui.liquidTint = id } label: {
            ZStack {
                if let colour {
                    Circle().fill(colour)
                } else if id == "wallpaper" {
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                                                  center: .center))
                    Image(systemName: "photo").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                } else {
                    Circle().fill(Color(nsColor: ui.customTintColour))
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
