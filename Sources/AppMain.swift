import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers

@main
@MainActor
enum MyDockMain {
    static let delegate = AppDelegate()
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)   // no icon of its own in the Apple Dock
        app.delegate = delegate
        app.run()
    }
}

/// The dock window: borderless, see-through, never steals focus from your apps.
final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Lively glass (the trick from MyNotch): macOS only draws Liquid Glass at its best in the
    // focused window. The dock must never take focus (it would steal your typing), so instead
    // it just reports that it looks focused. Turn off in Settings > Appearance > Dock glass.
    static var livelyGlass: Bool { UserDefaults.standard.object(forKey: "livelyGlass") as? Bool ?? true }
    override var isKeyWindow: Bool { DockPanel.livelyGlass ? true : super.isKeyWindow }
    @objc func _hasActiveAppearance() -> Bool { DockPanel.livelyGlass ? true : super.isKeyWindow }
    @objc func _hasKeyAppearance() -> Bool { DockPanel.livelyGlass ? true : super.isKeyWindow }
}

/// Lets the first click on an icon work straight away.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    /// MyDock's version as people see it ("1.0"). It comes from Info.plist
    /// (CFBundleShortVersionString), so there's only one place to change it.
    static let displayVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    /// The build number. Goes up by one with every update, so the updater and backups
    /// can tell builds apart. Keep it the same as CFBundleVersion in Info.plist.
    static let version = 115
    /// "1.0 (build 111)", for the About page and update messages.
    static var versionText: String { "\(displayVersion) (build \(version))" }

    let model = DockModel()
    let ui = DockUIState()
    let widgets = WidgetCenter()
    let appleDock = AppleDockControl()
    var useMyDockItem: NSMenuItem!
    var appearanceItems: [NSMenuItem] = []
    let collectionsMenu = NSMenu()
    let glassMenu = NSMenu()
    var clickMonitor: Any?
    /// Watch drags, to light up apps that can open the dragged file (DragHighlight.swift).
    var dragMonitors: [Any] = []
    var dragEndTimer: Timer?
    /// Wallpaper tint (WallpaperTint.swift).
    var wallpaperObservers: [NSObjectProtocol] = []
    var wallpaperKey = ""
    /// Dock per desktop (Spaces.swift).
    var currentSpace = ""
    var spaceObserver: NSObjectProtocol?
    /// The island popups at the top of the screen (Island.swift).
    let island = IslandController()
    var localClickMonitor: Any?
    lazy var stackPopup = StackPopupController()
    let previews = WindowPreviewController()
    let presets = PresetStore()
    private var previewWork: DispatchWorkItem?
    var termSource: DispatchSourceSignal?
    lazy var settings = SettingsWindowController(app: self)
    var panel: DockPanel!
    var statusItem: NSStatusItem!
    /// Extra menu items that only show while Option is held, to keep the menu short.
    var optionOnlyItems: [NSMenuItem] = []
    var cancellables = Set<AnyCancellable>()

    // Auto-hide
    var autoHideTimer: Timer?
    /// Watches the mouse only when it moves (no constant checking, so no CPU when idle).
    var mouseMonitors: [Any] = []

    func removeMouseMonitors() {
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors = []
    }
    var bottomSince: Date?
    var awaySince: Date?
    var autoHideItem: NSMenuItem!
    var autoHide: Bool {
        get { UserDefaults.standard.object(forKey: "autoHide") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoHide") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = DockPanel(contentRect: .zero,
                          styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        // .fullScreenAuxiliary lets MyDock appear over full-screen apps too.
        // .transient makes macOS hide MyDock while Mission Control is open, so you
        // don't get two docks on top of each other (Mission Control always shows
        // the Apple Dock and there's no way to turn that off).
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.contentView = FirstClickHostingView(rootView: DockView(model: model, ui: ui, widgets: widgets))
        positionPanel()

        setupStatusItem()
        setupMainMenu()
        // While an update builds, the menu bar icon shows a spinning-arrows symbol.
        Updater.shared.$status.receive(on: RunLoop.main).sink { [weak self] status in
            let name = status == .building ? "arrow.triangle.2.circlepath" : "dock.rectangle"
            self?.statusItem.button?.image = AppDelegate.menuBarIcon(name)
        }.store(in: &cancellables)
        Updater.shared.announceIfUpdated()
        startDragHighlight()
        startWallpaperTint()
        KeyboardControl.shared.app = self
        AppleDockGuard.shared.app = self
        // Auto-switching presets were removed in version 96: clear what they saved.
        for key in ["autoPresetsOn", "autoPresetRules", "autoPresetFallback"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        startPerSpaceDocks()
        ui.$islandOn.removeDuplicates().sink { [weak self] on in
            guard let self else { return }
            self.island.setEnabled(on, widgets: self.widgets)
        }.store(in: &cancellables)
        ui.$fullScreenGuardOn.dropFirst().removeDuplicates().sink { [weak self] on in
            guard let self else { return }
            AppleDockGuard.shared.setEnabled(on && self.appleDock.useMyDock)
        }.store(in: &cancellables)
        ui.$liveIconsOn.removeDuplicates().sink { on in LiveIcons.shared.setEnabled(on) }.store(in: &cancellables)
        ui.$keyboardOn.removeDuplicates().sink { on in KeyboardControl.shared.setEnabled(on) }.store(in: &cancellables)
        // Icon packs (IconPacks.swift): redraw the dock when a picture changes.
        IconPacks.shared.onChange = { [weak self] in IconStyler.shared.clearCache(); self?.model.objectWillChange.send() }
        IconStyler.shared.onChange = { [weak self] in self?.model.objectWillChange.send() }
        IconPacks.shared.onTurnOn = { [weak self] in self?.ui.iconPacksOn = true }
        ui.$iconPacksOn.removeDuplicates().sink { on in IconPacks.shared.on = on }.store(in: &cancellables)
        _ = SoundEffects.shared   // starts listening for apps quitting (only plays if Sounds is on)
        startGestures()           // scroll on icons and middle-click to quit (Gestures.swift)
        _ = LoginItems.shared   // reads your login items in the background, for the app menus
        applyAutoHide()

        // Clicking anywhere else closes an open stack, like the Apple Dock.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.previews.hide()
            if self?.ui.openStack != nil { self?.ui.openStack = nil }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            // Right-click (or Control-click) on an app: show the Apple-Dock-style menu,
            // built fresh so its list of windows is always up to date.
            if let self, event.window === self.panel,
               event.type == .rightMouseDown || event.modifierFlags.contains(.control),
               let item = self.appItem(at: event), let view = self.panel.contentView {
                self.previews.hide()
                if self.ui.openStack != nil { self.ui.openStack = nil }
                NSMenu.popUpContextMenu(self.appMenu(for: item), with: event, for: view)
                return nil
            }
            // Clicking an icon in the dock closes any window previews.
            if event.window === self?.panel { self?.previews.hide() }
            guard let self, let open = self.ui.openStack, !self.stackPopup.contains(event) else { return event }
            if event.window === self.panel, let frame = self.ui.tileFrames[open] {
                // Clicking the open stack's own icon is handled by the icon (it closes it).
                let size = self.panel.frame.size
                let r = self.ui.toWindow(frame, size: size)
                let p = event.locationInWindow
                if r.insetBy(dx: -4, dy: -4).contains(CGPoint(x: p.x, y: size.height - p.y)) { return event }
            }
            self.ui.openStack = nil
            return event
        }
        ui.$openStack
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] id in self?.showStack(id) }
            .store(in: &cancellables)
        // Window previews: only react when the hovered icon changes (no polling).
        ui.$hoveredID
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] id in self?.hoverChanged(id) }
            .store(in: &cancellables)
        previews.model.onLeave = { [weak self] in self?.hoverChanged(self?.ui.hoveredID) }
        // While an app's window preview shows, its name label steps aside.
        previews.onShowingChange = { [weak self] id in
            guard let self, self.ui.previewingID != id else { return }
            self.ui.previewingID = id
        }
        // Keep an open collection up to date if apps are added or removed.
        model.$collectionApps
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let id = self.ui.openStack, id.hasPrefix("collection-") else { return }
                self.showStack(id)
            }
            .store(in: &cancellables)
        ui.addAppsToCollection = { [weak self] id in self?.pickApps(for: id) }
        ui.renameCollection = { [weak self] id in
            guard let self, let c = self.model.collections.first(where: { $0.id == id }),
                  let name = self.askForName(title: "Rename collection", initial: c.name) else { return }
            self.model.renameCollection(id, to: name)
        }
        ui.confirmEmptyBin = { [weak self] in self?.confirmEmptyBin() }
        ui.openSettingsPage = { [weak self] page in
            self?.ui.openStack = nil
            self?.settings.nav.page = page
            self?.openSettings()
        }
        widgets.startEnabled()

        // Crash protection: if the Apple Dock was left hidden last time and
        // MyDock isn't meant to be in use, put it back now.
        if appleDock.useMyDock {
            appleDock.hideAppleDock()
        } else {
            appleDock.restoreAppleDock()
            syncSizeToAppleDock()
        }
        updateUseMyDockItem()
        updatePanelVisibility()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.positionPanel() }

        // If MyDock is stopped from Terminal (e.g. by build.sh), restore the Apple Dock first.
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { [weak self] in
            // build.sh leaves this note when it's swapping in a new version: the new
            // one opens straight away, so keep the Apple Dock hidden (restoring it
            // would restart it and pop every minimised window back open).
            let store = UserDefaults.standard
            store.synchronize()
            if store.bool(forKey: "keepDockHiddenOnQuit") {
                store.removeObject(forKey: "keepDockHiddenOnQuit")
                exit(0)
            }
            self?.appleDock.restoreAppleDock()
            exit(0)
        }
        src.resume()
        termSource = src

        // Switching apps clears any name label still showing.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.ui.hoveredID = nil }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.positionPanel() }
            .store(in: &cancellables)

        // Moving the dock to another edge or screen.
        ui.$position.combineLatest(ui.$screenName)
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.ui.openStack = nil
                // Let the new setting land before measuring.
                DispatchQueue.main.async { self.positionPanel() }
            }
            .store(in: &cancellables)

        model.$tileSize.combineLatest(model.$largeSize, model.$magnification)
            .receive(on: RunLoop.main)
            .sink { [weak self] v in self?.positionPanel(tile: v.0, large: v.1, mag: v.2) }
            .store(in: &cancellables)

        // First time MyDock opens: show the settings window as a welcome.
        if !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") {
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.openSettings() }
        }
    }

    /// Opening MyDock again (from Finder, Launchpad or Spotlight) shows its settings window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc func openSettings() { settings.show() }

    /// The menus along the top of the screen while the settings window is open.
    func setupMainMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About MyDock", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        appMenu.addItem(prefs)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide MyDock Settings", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let quit = NSMenuItem(title: "Quit MyDock", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        appMenu.addItem(quit)
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimise", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        let windowItem = NSMenuItem()
        windowItem.submenu = window
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }

    /// Used by the settings window.
    func setAppearance(_ look: DockAppearance) {
        ui.appearance = look
        if look != .native { ui.glassVariant = -1 }
        updateAppearanceItems()
    }

    /// Writes one of the Apple Dock's own settings (icon size, magnification),
    /// so MyDock and the Apple Dock stay the same.
    func setDockSetting(_ key: String, _ value: CFPropertyList) {
        let domain = "com.apple.dock" as CFString
        if let current = CFPreferencesCopyAppValue(key as CFString, domain), CFEqual(current, value) { return }
        CFPreferencesSetAppValue(key as CFString, value, domain)
        CFPreferencesAppSynchronize(domain)
        model.reloadSettings()
        // Tell the running Apple Dock too, live, once you stop dragging the slider.
        // (No Dock restart: that would pop all your minimised windows back open.)
        dockRestart?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.applyToAppleDock(key, value) }
        dockRestart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Applies one setting to the running Apple Dock through System Events.
    private func applyToAppleDock(_ key: String, _ value: CFPropertyList) {
        let number = (value as? NSNumber)?.doubleValue ?? 0
        let fraction = String(format: "%.3f", min(1, max(0, (number - 16) / 112)))
        // While MyDock is in use, changing the size live makes the hidden Apple Dock pop up.
        // The new size is already saved, so just pass it on when the Apple Dock comes back.
        if appleDock.useMyDock && ["tilesize", "largesize", "magnification"].contains(key) {
            UserDefaults.standard.set(true, forKey: "sizeSyncPending")
            return
        }
        switch key {
        case "tilesize": appleDock.dockPreferences("set dock size to \(fraction)")
        case "largesize": appleDock.dockPreferences("set magnification size to \(fraction)")
        case "magnification": appleDock.dockPreferences("set magnification to \((value as? NSNumber)?.boolValue == true)")
        case "mineffect": appleDock.dockPreferences("set minimize effect to \((value as? String) == "scale" ? "scale" : "genie")")
        case "minimize-to-application": appleDock.restartDock()   // no live way to change this one
        default: break
        }
    }

    private var dockRestart: DispatchWorkItem?

    /// Gives the Apple Dock the size and magnification you picked while MyDock was in use.
    func syncSizeToAppleDock() {
        guard UserDefaults.standard.bool(forKey: "sizeSyncPending") else { return }
        UserDefaults.standard.set(false, forKey: "sizeSyncPending")
        func fraction(_ v: CGFloat) -> String { String(format: "%.3f", min(1, max(0, (v - 16) / 112))) }
        appleDock.dockPreferences("set dock size to \(fraction(model.tileSize))")
        appleDock.dockPreferences("set magnification size to \(fraction(model.largeSize))")
        appleDock.dockPreferences("set magnification to \(model.magnification)")
    }

    /// How macOS animates minimising a window ("genie" or "scale"). This is the Apple Dock's setting.
    var minimiseEffect: String {
        let domain = "com.apple.dock" as CFString
        return (CFPreferencesCopyAppValue("mineffect" as CFString, domain) as? String) ?? "genie"
    }

    /// Whether minimised windows go into their app's icon (instead of the right-hand end of the dock).
    var minimiseIntoApp: Bool {
        let domain = "com.apple.dock" as CFString
        return (CFPreferencesCopyAppValue("minimize-to-application" as CFString, domain) as? NSNumber)?.boolValue ?? false
    }

    func setMinimiseIntoApp(_ on: Bool) {
        objectWillChange.send()
        setDockSetting("minimize-to-application", NSNumber(value: on))
    }

    func setMinimiseEffect(_ effect: String) {
        objectWillChange.send()
        setDockSetting("mineffect", effect as CFString)
    }

    /// Whether MyDock's icon shows in the menu bar. When it's hidden, open
    /// MyDock again from Finder, Launchpad or Spotlight to get to Settings.
    var showInMenuBar: Bool {
        get { UserDefaults.standard.object(forKey: "showInMenuBar") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showInMenuBar") }
    }

    func setShowInMenuBar(_ on: Bool) {
        objectWillChange.send()
        showInMenuBar = on
        statusItem?.isVisible = on
    }

    /// Puts every MyDock setting back to how it started (not your apps or collections).
    func resetAllSettings() {
        setAppearance(.realGlass)
        ui.resetAppearance()
        ui.resetBehaviour()
        resetDockSize()
        widgets.theme = .auto
        if !autoHide { toggleAutoHide() }
        setShowInMenuBar(true)
    }

    /// The Apple Dock's standard size settings.
    func resetDockSize() {
        setDockSetting("tilesize", NSNumber(value: 48))
        setDockSetting("magnification", NSNumber(value: false))
        setDockSetting("largesize", NSNumber(value: 128))
        ui.magnifyRange = 2.6
        ui.magnifySpeed = 0.18
    }

    /// Sits along the bottom of the main screen. While the Apple Dock is showing,
    /// this lands just above it, so you can test both side by side.
    func positionPanel(tile: CGFloat? = nil, large: CGFloat? = nil, mag: Bool? = nil) {
        guard let screen = DockUIState.dockScreen, panel != nil else { return }
        StackPopupController.side = ui.position
        let t = tile ?? model.tileSize
        let biggest = (mag ?? model.magnification) ? max(large ?? model.largeSize, t) : t
        let thickness = max(biggest * 1.6 + 70, 480)
        let vf = screen.visibleFrame
        let frame: NSRect
        switch ui.position {
        case .bottom:
            frame = NSRect(x: screen.frame.minX,
                           y: appleDock.isTakenOver ? screen.frame.minY + 2 : vf.minY + 2,
                           width: screen.frame.width, height: thickness)
        case .left:
            frame = NSRect(x: screen.frame.minX + 2, y: vf.minY, width: thickness, height: vf.height)
        case .right:
            frame = NSRect(x: screen.frame.maxX - thickness - 2, y: vf.minY, width: thickness, height: vf.height)
        }
        panel.setFrame(frame, display: true)
    }

    /// A small, simple menu-bar icon that matches the system's own icons.
    static func menuBarIcon(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular, scale: .small)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "MyDock")?.withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = AppDelegate.menuBarIcon("dock.rectangle")
        statusItem.isVisible = showInMenuBar
        let menu = NSMenu()
        func symbol(_ name: String) -> NSImage? { nil }  // plain text menu, like a native app
        func submenu(_ title: String, _ icon: String, _ sub: NSMenu) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.image = symbol(icon)
            sub.title = title
            sub.delegate = self
            item.submenu = sub
            return item
        }

        let versionItem = NSMenuItem(title: "MyDock \(AppDelegate.displayVersion)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        optionOnlyItems.append(versionItem)
        useMyDockItem = NSMenuItem(title: "Use MyDock", action: #selector(toggleUseMyDock), keyEquivalent: "")
        useMyDockItem.target = self
        useMyDockItem.image = symbol("dock.rectangle")
        useMyDockItem.toolTip = "Hides the Apple Dock and shows MyDock instead"
        menu.addItem(useMyDockItem)
        autoHideItem = NSMenuItem(title: "Hide Dock Automatically", action: #selector(toggleAutoHide), keyEquivalent: "")
        autoHideItem.target = self
        autoHideItem.image = symbol("rectangle.bottomhalf.inset.filled")
        menu.addItem(autoHideItem)

        // Quick changes, so you don't have to open Settings for the common ones.
        menu.addItem(.separator())
        menu.addItem(submenu("Presets", "sparkles", NSMenu()))
        menu.addItem(submenu("Look", "paintbrush", NSMenu()))
        menu.addItem(submenu("Show", "eye", NSMenu()))
        // Less-used: hold Option while opening the menu to see these (all are also in Settings).
        let positionItem = submenu("Position on Screen", "rectangle.lefthalf.inset.filled", NSMenu())
        let foldersItem = submenu("Folders Open As", "folder", NSMenu())
        menu.addItem(positionItem)
        menu.addItem(foldersItem)
        optionOnlyItems += [positionItem, foldersItem]

        // Things in your dock.
        menu.addItem(.separator())
        let widgetsItem = submenu("Widgets", "square.grid.3x1.below.line.grid.1x2", NSMenu())
        menu.addItem(widgetsItem)
        ui.$widgetsOn.sink { on in widgetsItem.isHidden = !on }.store(in: &cancellables)
        collectionsMenu.title = "App Collections"
        let collectionsItem = submenu("App Collections", "square.grid.2x2", collectionsMenu)
        menu.addItem(collectionsItem)
        ui.$collectionsOn.sink { on in collectionsItem.isHidden = !on }.store(in: &cancellables)
        let dropBox = ActionItem("Open Drop Box") { [weak self] in self?.ui.openStack = ShelfStore.popupID }
        dropBox.image = symbol("tray")
        menu.addItem(dropBox)
        // Hide the extras you've switched off in Settings > Features.
        ui.$dropBoxOn.sink { on in dropBox.isHidden = !on }.store(in: &cancellables)

        menu.addItem(.separator())
        let updateItem = ActionItem("Check for Updates…") { Updater.shared.checkFromMenu() }
        updateItem.image = symbol("arrow.down.circle")
        updateItem.toolTip = "Builds the newest MyDock from your MyDock folder and reopens it"
        menu.addItem(updateItem)
        ui.$updatesOn.sink { on in updateItem.isHidden = !on }.store(in: &cancellables)
        let openSettingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        openSettingsItem.target = self
        openSettingsItem.image = symbol("gearshape")
        menu.addItem(openSettingsItem)
        let reload = NSMenuItem(title: "Refresh Apps", action: #selector(reloadApps), keyEquivalent: "r")
        reload.target = self
        reload.image = symbol("arrow.clockwise")
        menu.addItem(reload)
        glassMenu.title = "Glass Style Tester"
        let glassItem = submenu("Glass Style Tester", "flask", glassMenu)
        menu.addItem(glassItem)
        optionOnlyItems += [reload, glassItem]
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit MyDock", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        quit.image = symbol("power")
        quit.toolTip = "The Apple Dock comes back when MyDock quits"
        menu.addItem(quit)
        updateAppearanceItems()
        menu.delegate = self
        menuWillOpen(menu)
        statusItem.menu = menu
    }

    @objc func toggleUseMyDock() {
        objectWillChange.send()
        appleDock.useMyDock.toggle()
        if appleDock.useMyDock {
            appleDock.hideAppleDock()
        } else {
            appleDock.restoreAppleDock()
            syncSizeToAppleDock()
        }
        updateUseMyDockItem()
        updatePanelVisibility()
        // Give the Apple Dock a moment to restart before moving MyDock.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.positionPanel() }
    }

    /// MyDock only appears while "Use MyDock" is on. Otherwise it's just the menu bar icon.
    func updatePanelVisibility() {
        AppleDockGuard.shared.setEnabled(appleDock.useMyDock && ui.fullScreenGuardOn)
        if appleDock.useMyDock {
            positionPanel()
            panel.orderFrontRegardless()
            applyAutoHide()
        } else {
            autoHideTimer?.invalidate()
            autoHideTimer = nil
            removeMouseMonitors()
            panel.orderOut(nil)
        }
    }

    func updateUseMyDockItem() {
        useMyDockItem.state = appleDock.useMyDock ? .on : .off
    }

    func applicationWillTerminate(_ notification: Notification) {
        appleDock.restoreAppleDock()
        syncSizeToAppleDock()
    }

    @objc func pickAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let look = DockAppearance(rawValue: raw) else { return }
        ui.appearance = look
        if look != .native { ui.glassVariant = -1 }
        updateAppearanceItems()
    }

    func updateAppearanceItems() {
        for item in appearanceItems {
            item.state = (item.representedObject as? String) == ui.appearance.rawValue ? .on : .off
        }
    }

    @objc func toggleAutoHide() {
        objectWillChange.send()
        autoHide.toggle()
        if appleDock.useMyDock { applyAutoHide() } else { autoHideItem.state = autoHide ? .on : .off }
    }

    func applyAutoHide() {
        autoHideItem.state = autoHide ? .on : .off
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        removeMouseMonitors()
        if autoHide {
            // Only runs when the mouse moves, so MyDock uses no CPU while you're not using it.
            let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
            if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
                self?.checkMouse()
            }) { mouseMonitors.append(global) }
            if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
                self?.checkMouse()
                return event
            }) { mouseMonitors.append(local) }
            setDockHidden(true)
        } else {
            setDockHidden(false)
        }
    }

    /// Show when the pointer touches the bottom edge of the screen,
    /// hide again once it moves away from the dock.
    func checkMouse() {
        // "Follow the mouse": while hidden, the dock moves to whichever screen the mouse is on.
        if ui.dockHidden && ui.screenName == "follow" {
            let p = NSEvent.mouseLocation
            if let s = NSScreen.screens.first(where: { $0.frame.contains(p) }), s != DockUIState.followScreen {
                DockUIState.followScreen = s
                positionPanel()
            }
        }
        guard autoHide, appleDock.useMyDock, let screen = DockUIState.dockScreen else { return }
        // Keyboard control keeps the dock up until you're done.
        if KeyboardControl.shared.active { return }
        let p = NSEvent.mouseLocation
        let f = screen.frame
        // Touching the screen edge the dock sits on.
        let atEdge: Bool
        switch ui.position {
        case .bottom: atEdge = p.y <= f.minY + 3 && p.x >= f.minX && p.x <= f.maxX
        case .left: atEdge = p.x <= f.minX + 3 && p.y >= f.minY && p.y <= f.maxY
        case .right: atEdge = p.x >= f.maxX - 4 && p.y >= f.minY && p.y <= f.maxY
        }
        // Quick exit for the usual case: the mouse is nowhere near the dock and nothing is pending.
        if ui.dockHidden && bottomSince == nil && !atEdge { return }
        let now = Date()
        if ui.dockHidden {
            if atEdge {
                if bottomSince == nil {
                    bottomSince = now
                    // Check again once the delay is up, even if the mouse stays still.
                    DispatchQueue.main.asyncAfter(deadline: .now() + ui.showDelay + 0.02) { [weak self] in self?.checkMouse() }
                }
                else if now.timeIntervalSince(bottomSince!) > ui.showDelay { setDockHidden(false) }
            } else {
                bottomSince = nil
            }
        } else {
            let t = ui.fittedTile(model: model, widgets: widgets)
            let biggest = model.magnification ? max(model.largeSize, t) : t
            let reach = max(biggest + 30, dockReach() + 10)
            let outside: Bool
            switch ui.position {
            case .bottom: outside = p.y > panel.frame.minY + reach
            case .left: outside = p.x > panel.frame.minX + reach
            case .right: outside = p.x < panel.frame.maxX - reach
            }
            // A scroll or middle-click on an icon counts as using the dock, so it stays up.
            let justGestured = Date().timeIntervalSince(GestureMonitors.shared.lastAction) < 0.3
            let away = outside && !justGestured && !ui.hovering && ui.openStack == nil && !previews.model.mouseInside
            if away {
                if awaySince == nil {
                    awaySince = now
                    DispatchQueue.main.asyncAfter(deadline: .now() + ui.hideDelay + 0.02) { [weak self] in self?.checkMouse() }
                }
                else if now.timeIntervalSince(awaySince!) > ui.hideDelay { setDockHidden(true) }
            } else {
                awaySince = nil
            }
        }
    }

    func setDockHidden(_ hidden: Bool) {
        bottomSince = nil
        awaySince = nil
        if hidden {
            previews.hide()
            if ui.openStack == ShelfStore.popupID && NSEvent.pressedMouseButtons & 1 != 0 {
                // A file is being dragged out of the Drop Box. Closing its window now would
                // cancel the drag, so wait until the mouse button is let go.
                closeShelfAfterDrag()
            } else {
                ui.openStack = nil
            }
        }
        if ui.dockHidden != hidden { ui.dockHidden = hidden }
        ui.hoveredID = nil
        if hidden { ui.resetMagnification() }
        panel.ignoresMouseEvents = hidden   // clicks go straight through while hidden
    }

    /// Closes the Drop Box a moment after a drag out of it ends (only checks while dragging).
    private var shelfDragTimer: Timer?
    private func closeShelfAfterDrag() {
        guard shelfDragTimer == nil else { return }
        shelfDragTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] t in
            guard let self, NSEvent.pressedMouseButtons & 1 == 0 else { return }
            t.invalidate()
            self.shelfDragTimer = nil
            // Give the other app time to take the file before the window goes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.ui.dockHidden, self.ui.openStack == ShelfStore.popupID else { return }
                self.ui.openStack = nil
            }
        }
    }

    /// Hovering a running app for a moment shows its windows; moving away hides them.
    func hoverChanged(_ id: String?) {
        previewWork?.cancel()
        previewWork = nil
        let item = id.flatMap { id in (model.pinned + model.unpinnedRunning).first(where: { $0.id == id }) }
        if ui.windowPreviews, let item, item.kind == .app, model.isRunning(item),
           ui.openStack == nil, ui.dragID == nil, !ui.dockHidden {
            if previews.showingID == item.id { return }
            let work = DispatchWorkItem { [weak self] in self?.showPreviews(for: item) }
            previewWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (previews.isOpen ? 0.1 : ui.previewDelay), execute: work)
        } else if previews.isOpen {
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.previews.model.mouseInside else { return }
                if let id = self.ui.hoveredID, id == self.previews.showingID { return }
                self.previews.hide()
            }
            previewWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    func showPreviews(for item: DockItem) {
        guard ui.hoveredID == item.id, ui.openStack == nil, ui.dragID == nil,
              let screen = panel.screen ?? DockUIState.dockScreen,
              let frame = ui.tileFrames[item.id] else { return }
        previews.show(app: item, icon: model.icon(for: item), anchor: popupAnchor(for: frame),
                      screen: screen, look: ui.look)
    }

    /// The point a popup opens from: just outside the dock, next to the icon.
    func popupAnchor(for frame: CGRect) -> NSPoint {
        let icon = ui.toWindow(frame, size: panel.frame.size)
        switch ui.position {
        case .bottom: return NSPoint(x: panel.frame.minX + icon.midX, y: dockTopY())
        case .left: return NSPoint(x: panel.frame.minX + dockReach(), y: panel.frame.maxY - icon.midY)
        case .right: return NSPoint(x: panel.frame.maxX - dockReach(), y: panel.frame.maxY - icon.midY)
        }
    }

    /// Opens (or closes) the grid above a collection or folder icon.
    func showStack(_ id: String?) {
        // The Drop Box opens above Finder's icon.
        let finderID = model.pinned.first(where: { $0.bundleID == "com.apple.finder" })?.id ?? ""
        guard let id, let screen = panel.screen ?? DockUIState.dockScreen,
              let frame = ui.tileFrames[id == ShelfStore.popupID ? finderID : id] else {
            stackPopup.hide()
            return
        }
        // Opens next to the icon, just outside the dock (above it for a bottom dock).
        previews.hide()
        let anchor = popupAnchor(for: frame)
        let close: () -> Void = { [weak self] in self?.ui.openStack = nil }
        NSLog("MyDock stack: dock window %@, icon %@, popup bottom at y=%.0f", NSStringFromRect(panel.frame), NSStringFromRect(NSRectFromCGRect(frame)), anchor.y)

        if id == ShelfStore.popupID {
            stackPopup.showPanel(ShelfPanel(shelf: widgets.shelf, close: close), title: "Drop Box",
                                 size: NSSize(width: 340, height: 290), anchor: anchor,
                                 screen: screen, look: ui.look)
        } else if let kind = WidgetKind(dockID: id) {
            let openPage: () -> Void = { [weak self] in self?.ui.openSettingsPage(.widgets) }
            stackPopup.showPanel(WidgetPanel(kind: kind, center: widgets, openSettings: openPage,
                                             close: { [weak self] in self?.ui.openStack = nil }),
                                 title: kind.title, size: widgetPanelSize(kind), anchor: anchor,
                                 screen: screen, look: ui.look, scale: CGFloat(PopupSizes.shared.scale(kind)), squeezeToFit: true,
                                 skin: PopupStyles.shared.skin(for: kind))
        } else if let c = model.collection(withDockID: id) {
            let item = DockItem(id: id, url: URL(fileURLWithPath: "/"), name: c.name, bundleID: nil, kind: .collection)
            let apps = model.apps(in: item)
            let running = apps.filter { model.isRunning($0) }.count
            var subtitle = apps.count == 1 ? "1 app" : "\(apps.count) apps"
            if running > 0 { subtitle += " · \(running) open" }
            if c.smartCategory != nil { subtitle += " · Smart" }
            var remove: ((DockItem) -> Void)? = nil
            if c.smartCategory == nil {
                remove = { [weak self] app in self?.model.removeApp(app.url.path, from: c.id) }
            }
            let icon = AnyView(CollectionIcon(icons: apps.prefix(4).map { model.icon(for: $0) }, size: 30,
                                              symbol: c.symbol, tint: c.tint))
            stackPopup.show(title: c.name, items: apps, folder: nil, anchor: anchor,
                            screen: screen, look: ui.look, model: model, style: StackStyle.style(for: id),
                            removeFromCollection: remove,
                            close: close,
                            subtitle: subtitle, headerIcon: icon,
                            openAll: { [weak self] in self?.model.openAll(apps) },
                            edit: { [weak self] in
                                self?.settings.nav.selectedCollection = c.id
                                self?.ui.openSettingsPage(.collections)
                            })
        } else if let folder = model.others.first(where: { $0.id == id }) {
            stackPopup.show(title: folder.name, items: model.contents(of: folder), folder: folder, anchor: anchor,
                            screen: screen, look: ui.look, model: model, style: StackStyle.style(for: id),
                            removeFromCollection: nil, close: close)
        } else {
            stackPopup.hide()
        }
    }

    /// The top edge of the dock bar on screen (or of a magnified icon, if bigger).
    func dockTopY() -> CGFloat { panel.frame.minY + dockReach() }

    /// How far the dock (or a magnified icon) reaches out from its screen edge.
    func dockReach() -> CGFloat {
        let t = ui.fittedTile(model: model, widgets: widgets)
        let biggest = model.magnification ? max(model.largeSize, t) : t
        return ui.edgeGap + ui.barHeight(tile: t) + max(0, biggest - t) + 4
    }

    func confirmEmptyBin() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Are you sure you want to permanently erase the items in the Bin?"
        alert.informativeText = "You can’t undo this action."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Empty Bin")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { model.emptyTrash() }
    }

    @objc func reloadApps() { model.reload() }
    @objc func quitApp() { NSApp.terminate(nil) }
}


/// A menu item that runs a closure when clicked.
final class ActionItem: NSMenuItem {
    var handler: () -> Void = {}
    convenience init(_ title: String, checked: Bool = false, _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(ActionItem.fire), keyEquivalent: "")
        self.handler = handler
        self.target = self
        self.state = checked ? .on : .off
    }
    @objc func fire() { handler() }
}

extension AppDelegate: NSMenuDelegate {
    /// Rebuilds the Collections and Glass menus each time they open.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === statusItem.menu { return }  // the main menu is built once
        menu.removeAllItems()
        if menu === collectionsMenu { buildCollectionsMenu(menu); return }
        if menu === glassMenu { buildGlassMenu(menu); return }
        switch menu.title {
        case "Presets":
            for p in PresetStore.builtIns {
                menu.addItem(ActionItem(p.name) { [weak self] in self?.applyPreset(p.values) })
            }
            if !presets.names.isEmpty {
                menu.addItem(.separator())
                for name in presets.names {
                    menu.addItem(ActionItem(name) { [weak self] in
                        if let v = self?.presets.values(for: name) { self?.applyPreset(v) }
                    })
                }
            }
            menu.addItem(.separator())
            menu.addItem(ActionItem("Save Current Dock as Preset…") { [weak self] in
                guard let self, let name = self.askForName(title: "Name this preset", initial: "My Dock") else { return }
                self.presets.save(name, PresetStore.captureFull(ui: self.ui, widgets: self.widgets, model: self.model))
            })
        case "Look":
            for look in DockAppearance.allCases {
                menu.addItem(ActionItem(look.title, checked: ui.appearance == look) { [weak self] in
                    self?.ui.appearance = look
                    self?.updateAppearanceItems()
                })
            }
        case "Position on Screen":
            for pos in DockPosition.allCases {
                menu.addItem(ActionItem(pos.title, checked: ui.position == pos) { [weak self] in self?.ui.position = pos })
            }
        case "Folders Open As":
            for style in StackStyle.allCases {
                menu.addItem(ActionItem(style.title, checked: ui.stackStyle == style) { [weak self] in self?.ui.stackStyle = style })
            }
        case "Show":
            menu.addItem(ActionItem("App Names", checked: ui.showLabels) { [weak self] in self?.ui.showLabels.toggle() })
            menu.addItem(ActionItem("Window Previews", checked: ui.windowPreviews) { [weak self] in self?.ui.windowPreviews.toggle() })
            menu.addItem(ActionItem("Recent Apps", checked: ui.showRecents) { [weak self] in self?.ui.showRecents.toggle() })
            menu.addItem(ActionItem("Magnification", checked: model.magnification) { [weak self] in
                guard let self else { return }
                self.setDockSetting("magnification", NSNumber(value: !self.model.magnification))
            })
        case "Widgets":
            for kind in WidgetKind.allCases {
                menu.addItem(ActionItem(kind.title, checked: widgets.isOn(kind)) { [weak self] in
                    guard let self else { return }
                    self.widgets.set(kind, on: !self.widgets.isOn(kind))
                })
            }
            menu.addItem(.separator())
            menu.addItem(ActionItem("Widget Settings…") { [weak self] in self?.ui.openSettingsPage(.widgets) })
        default:
            break
        }
    }

    /// Shows the Option-only extras only while Option is held as the menu opens.
    func menuWillOpen(_ menu: NSMenu) {
        guard menu === statusItem?.menu || menu.delegate === self && menu.supermenu == nil else { return }
        let option = NSEvent.modifierFlags.contains(.option)
        for item in optionOnlyItems { item.isHidden = !option }
    }

    func applyPreset(_ values: [String: Any]) {
        PresetStore.apply(values, ui: ui, widgets: widgets, app: self)
        updateAppearanceItems()
    }

    func buildGlassMenu(_ menu: NSMenu) {
        guard GlassBackground.hiddenStylesAvailable else {
            let none = NSMenuItem(title: "Hidden styles aren't available on this Mac", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
            return
        }
        let note = NSMenuItem(title: "Switches to the Apple Dock look", action: nil, keyEquivalent: "")
        note.isEnabled = false
        menu.addItem(note)
        menu.addItem(ActionItem("Off (no-blur look)", checked: ui.glassVariant < 0) { [weak self] in
            self?.ui.glassVariant = -1
        })
        menu.addItem(.separator())
        for v in 0...23 {
            menu.addItem(ActionItem("Variant \(v)", checked: ui.glassVariant == v) { [weak self] in
                guard let self else { return }
                self.ui.appearance = .native
                self.ui.glassVariant = v
                self.updateAppearanceItems()
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Scrim", checked: ui.glassScrim) { [weak self] in self?.ui.glassScrim.toggle() })
        menu.addItem(ActionItem("Subdued", checked: ui.glassSubdued) { [weak self] in self?.ui.glassSubdued.toggle() })
    }

    func buildCollectionsMenu(_ menu: NSMenu) {
        menu.addItem(ActionItem("New Collection…") { [weak self] in self?.newCollection() })
        if !model.collections.isEmpty { menu.addItem(.separator()) }

        for c in model.collections {
            let sub = NSMenu()
            sub.addItem(ActionItem("Add Apps…") { [weak self] in self?.pickApps(for: c.id) })
            sub.addItem(ActionItem("Rename…") { [weak self] in
                guard let self, let name = self.askForName(title: "Rename collection", initial: c.name) else { return }
                self.model.renameCollection(c.id, to: name)
            })
            if !c.appPaths.isEmpty {
                sub.addItem(.separator())
                let header = NSMenuItem(title: "Remove an app:", action: nil, keyEquivalent: "")
                header.isEnabled = false
                sub.addItem(header)
                for path in c.appPaths {
                    let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                    let item = ActionItem(name) { [weak self] in self?.model.removeApp(path, from: c.id) }
                    item.image = NSWorkspace.shared.icon(forFile: path)
                    item.image?.size = NSSize(width: 16, height: 16)
                    sub.addItem(item)
                }
            }
            sub.addItem(.separator())
            sub.addItem(ActionItem("Delete Collection") { [weak self] in self?.model.deleteCollection(c.id) })

            let entry = NSMenuItem(title: c.name, action: nil, keyEquivalent: "")
            entry.submenu = sub
            menu.addItem(entry)
        }
    }

    /// Making a collection happens in Settings, on one sheet: name, icon, colour and apps.
    func newCollection() {
        AppCatalog.shared.load()
        settings.nav.startNewCollection()
        ui.openSettingsPage(.collections)
    }

    /// Adding apps to a collection: the app picker in Settings (no Finder window).
    func pickApps(for id: UUID) {
        AppCatalog.shared.load()
        settings.nav.selectedCollection = id
        settings.nav.appSearch = ""
        ui.openSettingsPage(.collections)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.settings.nav.pickingApps = true
        }
    }

    func chooseApps(for id: UUID) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Choose apps for this collection"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK {
            model.addApps(panel.urls, to: id)
        }
    }

    func askForName(title: String, initial: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = initial
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
}
