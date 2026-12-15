import AppKit
import ApplicationServices

/// The right-click menu for an app in the dock. It's laid out like the Apple Dock's
/// (open windows, Options, Show All Windows, Hide, Quit), with a MyDock section at
/// the bottom for things only MyDock can do. It's built fresh every time it opens,
/// so the list of windows is always up to date.
extension AppDelegate {
    /// The app icon under a click in the dock, if there is one.
    func appItem(at event: NSEvent) -> DockItem? {
        let size = panel.frame.size
        let p = event.locationInWindow
        let point = CGPoint(x: p.x, y: size.height - p.y)
        let apps = model.pinned + model.unpinnedRunning + model.recents
        for (id, frame) in ui.tileFrames where ui.toWindow(frame, size: size).contains(point) {
            if let item = apps.first(where: { $0.id == id }), item.kind == .app { return item }
        }
        return nil
    }

    func appMenu(for item: DockItem) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let isFinder = item.bundleID == "com.apple.finder"
        let running = item.bundleID.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0).first
        }

        // 1. The app's open windows. A tick marks the one in front, a diamond a minimised one.
        if let running {
            let windows = AppWindowList.windows(pid: running.processIdentifier)
            for w in windows {
                let entry = ActionItem(w.title) { AppWindowList.bringForward(w, app: running) }
                if w.minimised {
                    entry.state = .mixed
                    entry.mixedStateImage = NSImage(systemSymbolName: "diamond.fill",
                                                    accessibilityDescription: "Minimised")?
                        .withSymbolConfiguration(.init(pointSize: 8, weight: .regular))
                } else if w.isMain && running.isActive {
                    entry.state = .on
                }
                menu.addItem(entry)
            }
            if !windows.isEmpty { menu.addItem(.separator()) }

            // 2. New Window. Finder gets a real one; other apps get the usual ⌘N.
            if isFinder {
                menu.addItem(ActionItem("New Finder Window") {
                    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
                })
            } else {
                menu.addItem(ActionItem("New Window") {
                    AppWindowList.activate(running)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        AppWindowList.systemEvents("keystroke \"n\" using command down")
                    }
                })
            }
            menu.addItem(.separator())
        }

        // 3. Options: Keep in Dock, Open at Login, Show in Finder.
        let optionsItem = NSMenuItem(title: "Options", action: nil, keyEquivalent: "")
        let options = NSMenu(title: "Options")
        options.autoenablesItems = false
        let keep = ActionItem("Keep in Dock", checked: isFinder || model.isKept(item)) { [weak self] in
            guard let self else { return }
            if self.model.isKept(item) { self.model.removeFromDock(item) } else { self.model.keepInDock(item.url) }
        }
        keep.isEnabled = !isFinder
        options.addItem(keep)
        if !isFinder {
            let path = item.url.path
            options.addItem(ActionItem("Open at Login", checked: LoginItems.shared.contains(path)) {
                LoginItems.shared.toggle(path)
            })
        }
        options.addItem(.separator())
        options.addItem(ActionItem("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([item.url])
        })
        optionsItem.submenu = options
        menu.addItem(optionsItem)
        menu.addItem(.separator())

        // 4. Show All Windows, Hide, Quit (hold Option for Force Quit), or Open.
        if let running {
            menu.addItem(ActionItem("Show All Windows") {
                AppWindowList.activate(running)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    // Control + Down arrow: the same as App Exposé.
                    AppWindowList.systemEvents("key code 125 using control down")
                }
            })
            if running.isHidden {
                menu.addItem(ActionItem("Show") { [weak self] in self?.model.open(item) })
            } else {
                menu.addItem(ActionItem("Hide") { running.hide() })
            }
            if !isFinder {
                menu.addItem(.separator())
                let quit = ActionItem("Quit") { MusicWidget.playerIsQuitting(running.bundleIdentifier); running.terminate() }
                quit.keyEquivalentModifierMask = []
                let force = ActionItem("Force Quit") { running.forceTerminate() }
                force.keyEquivalentModifierMask = .option
                force.isAlternate = true
                menu.addItem(quit)
                menu.addItem(force)
            }
        } else {
            menu.addItem(ActionItem("Open") { [weak self] in self?.model.open(item) })
        }
        // A recent app: take it out of the recents, or hide the whole recents section.
        if model.recents.contains(where: { $0.id == item.id }) && !model.isKept(item) {
            menu.addItem(.separator())
            menu.addItem(ActionItem("Remove from Recents") { [weak self] in self?.model.removeFromRecents(item) })
            menu.addItem(ActionItem("Hide All Recent Apps") { [weak self] in self?.ui.showRecents = false })
        }

        // 5. MyDock's own extras, tucked into one "MyDock" item that opens on hover.
        menu.addItem(.separator())
        let myDockItem = NSMenuItem(title: "MyDock", action: nil, keyEquivalent: "")
        myDockItem.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: nil)
        let extras = NSMenu(title: "MyDock")
        extras.autoenablesItems = false
        myDockItem.submenu = extras
        menu.addItem(myDockItem)
        if isFinder && ui.dropBoxOn {
            extras.addItem(ActionItem("Open Drop Box") { [weak self] in self?.ui.openStack = ShelfStore.popupID })
        }
        if running != nil {
            extras.addItem(ActionItem("Show Window Previews") { [weak self] in
                guard let self else { return }
                self.ui.hoveredID = item.id
                self.showPreviews(for: item)
            })
        }
        if ui.dividersOn && model.pinned.contains(where: { $0.id == item.id }) {
            extras.addItem(ActionItem("Add Divider After") { [weak self] in self?.ui.addDividerAfter(item.id) })
        }
        if ui.iconPacksOn {
            extras.addItem(ActionItem("Change Icon…") { IconPacks.shared.chooseIcon(for: item) })
            if IconPacks.shared.hasCustom(item) {
                extras.addItem(ActionItem("Use Normal Icon") { IconPacks.shared.resetIcon(for: item) })
            }
        }
        if IconStyler.shared.style != .normal && item.url.isFileURL {
            let path = item.url.path
            let kept = IconStyler.shared.isSkipped(path)
            extras.addItem(ActionItem("Keep Normal Icon", checked: kept) { IconStyler.shared.setSkipped(path, !kept) })
        }
        extras.addItem(ActionItem("MyDock Settings…") { [weak self] in self?.openSettings() })
        return menu
    }
}

/// An app's windows, read with Accessibility (so the names show even without
/// Screen Recording permission).
struct AXAppWindow {
    let element: AXUIElement
    let title: String
    let minimised: Bool
    let isMain: Bool
}

enum AppWindowList {
    static func windows(pid: pid_t) -> [AXAppWindow] {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let wins = value as? [AXUIElement] else { return [] }
        var mainRef: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &mainRef)
        var result: [AXAppWindow] = []
        for w in wins {
            guard text(w, kAXSubroleAttribute) == kAXStandardWindowSubrole,
                  let title = text(w, kAXTitleAttribute), !title.isEmpty else { continue }
            var m: CFTypeRef?
            let minimised = AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &m) == .success
                && (m as? Bool ?? false)
            var isMain = false
            if let mainRef { isMain = CFEqual(mainRef, w) }
            result.append(AXAppWindow(element: w, title: title, minimised: minimised, isMain: isMain))
        }
        return result
    }

    private static func text(_ el: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v as? String
    }

    /// Un-minimises a window and brings it to the front.
    static func bringForward(_ w: AXAppWindow, app: NSRunningApplication) {
        AXUIElementSetAttributeValue(w.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(w.element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(w.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        activate(app)
    }

    static func activate(_ app: NSRunningApplication) {
        NSApp.yieldActivation(to: app)
        app.unhide()
        app.activate()
    }

    /// Sends a key press through System Events (the same permission MyDock already
    /// uses for Dock settings).
    static func systemEvents(_ command: String) {
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"System Events\" to \(command)")?.executeAndReturnError(&error)
    }
}

/// Which apps open when you log in (System Settings > General > Login Items).
/// Read once in the background and kept, so opening the menu stays instant.
final class LoginItems {
    static let shared = LoginItems()
    private var paths: Set<String> = []
    private let queue = DispatchQueue(label: "MyDock.loginItems")

    init() { refresh() }

    func contains(_ path: String) -> Bool { paths.contains(path) }

    func toggle(_ path: String) {
        let safe = path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let on = contains(path)
        if on { paths.remove(path) } else { paths.insert(path) }
        let script = on
            ? "tell application \"System Events\" to delete (every login item whose path is \"\(safe)\")"
            : "tell application \"System Events\" to make login item at end with properties {path:\"\(safe)\", hidden:false}"
        queue.async { [weak self] in
            _ = Self.osascript(script)
            self?.refresh()
        }
    }

    func refresh() {
        queue.async { [weak self] in
            guard let out = Self.osascript("tell application \"System Events\" to get the path of every login item")
            else { return }
            let found = Set(out.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty })
            DispatchQueue.main.async { self?.paths = found }
        }
    }

    private static func osascript(_ script: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
