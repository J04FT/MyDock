import AppKit
import Combine
import ApplicationServices
import SwiftUI

struct DockItem: Identifiable, Equatable {
    enum Kind: Equatable { case app, folder, trash, spacer, collection, file, widget, divider }
    let id: String
    let url: URL
    let name: String
    let bundleID: String?
    let kind: Kind
    /// For folders: how the Apple Dock sorts them (1 name, 2 date added, 3 date modified, 4 date created, 5 kind).
    var arrangement: Int = 0
}

/// Keeps track of what should be in the dock. The pinned apps, icon size and
/// magnification are read from the Apple Dock's own settings, so it matches yours.
final class DockModel: ObservableObject {
    @Published var pinned: [DockItem] = []
    @Published var unpinnedRunning: [DockItem] = []
    @Published var others: [DockItem] = []          // Downloads folder etc. (right of the line)
    /// Apps you've used recently (from the Apple Dock's own list), not already in the dock.
    @Published var recents: [DockItem] = []
    /// Red badge text on each app (like "3"), read from the Apple Dock. Keyed by app path.
    @Published var badges: [String: String] = [:]
    @Published var runningIDs: Set<String> = []
    /// Open apps that are hidden right now (Cmd-H), so the dock can fade them.
    @Published var hiddenIDs: Set<String> = []
    @Published var launching: Set<String> = []
    @Published var trashFull = false
    @Published var tileSize: CGFloat = 48
    @Published var magnification = false
    @Published var largeSize: CGFloat = 64
    @Published var collections: [AppCollection] = DockModel.loadCollections() {
        didSet { rebuildCollectionApps() }
    }
    /// The apps in each collection, remembered (see rebuildCollectionApps).
    @Published var collectionApps: [String: [DockItem]] = [:]

    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var badgeTimer: Timer?
    private var iconCache: [String: NSImage] = [:]
    private let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")

    init() {
        reload()
        rebuildCollectionApps()
        refreshHidden()
        // Smart collections fill in once the list of installed apps is ready.
        AppCatalog.shared.onLoaded = { [weak self] in self?.rebuildCollectionApps() }
        AppCatalog.shared.load()

        NSWorkspace.shared.publisher(for: \.runningApplications)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshRunning() }
            .store(in: &cancellables)

        // Apps being hidden or shown again (for "Fade hidden apps").
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refreshHidden() }
                .store(in: &cancellables)
        }

        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didLaunchApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.launching.remove(app.bundleIdentifier ?? app.bundleURL?.path ?? "")
            }
            .store(in: &cancellables)

        // Pick up changes you make to the Apple Dock (new pinned app, size etc.)
        // as soon as its settings file changes, instead of checking all the time.
        watchDockPrefs()
        // The Bin: check whenever you switch apps (e.g. after using Finder).
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshTrash()
                self?.refreshBadges()
            }
            .store(in: &cancellables)
        // Badges change without telling anyone, so look every few seconds. Reading them
        // is tiny (a few dozen labels), so this costs next to nothing.
        badgeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refreshBadges()
        }
        badgeTimer?.tolerance = 2
        refreshBadges()
        // A slow safety check, in case something was missed.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.reload()
        }
        timer?.tolerance = 10
    }

    private var prefsWatcher: DispatchSourceFileSystemObject?
    private var prefsPending = false

    /// Gets a nudge from macOS whenever the Apple Dock's settings file changes.
    private func watchDockPrefs() {
        prefsWatcher?.cancel()
        prefsWatcher = nil
        let path = NSHomeDirectory() + "/Library/Preferences/com.apple.dock.plist"
        let fd = Darwin.open(path, O_EVTONLY)
        guard fd >= 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.watchDockPrefs() }
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, let watcher = self.prefsWatcher else { return }
            self.dockPrefsChanged()
            // macOS often saves by replacing the file, so start watching the new one.
            if !watcher.data.intersection([.delete, .rename]).isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.watchDockPrefs() }
            }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        prefsWatcher = source
    }

    private func dockPrefsChanged() {
        guard !prefsPending else { return }
        prefsPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            self.prefsPending = false
            self.loadDockPrefs()
            self.rebuildCollectionApps()
        }
    }

    func reload() {
        loadDockPrefs()
        refreshRunning()
        refreshTrash()
        rebuildCollectionApps()
    }

    /// Re-reads just the Dock settings (size, magnification), which is quick
    /// enough to do on every move of a Settings slider.
    func reloadSettings() { loadDockPrefs() }

    // MARK: Reading the Apple Dock's settings

    private func loadDockPrefs() {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, domain) }

        if let n = value("tilesize") as? NSNumber, CGFloat(n.doubleValue) != tileSize { tileSize = CGFloat(n.doubleValue) }
        let mag = (value("magnification") as? NSNumber)?.boolValue ?? false
        if mag != magnification { magnification = mag }
        if let n = value("largesize") as? NSNumber, CGFloat(n.doubleValue) != largeSize { largeSize = CGFloat(n.doubleValue) }

        var apps: [DockItem] = [makeItem(url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), kind: .app)]
        // The Apple Dock's apps, minus any you've dragged out of MyDock,
        // plus any you've dragged in (MyDock only: the Apple Dock isn't changed).
        let removed = Set(UserDefaults.standard.stringArray(forKey: "myDockRemoved") ?? [])
        apps += parseTiles(value("persistent-apps"), defaultKind: .app).filter { !removed.contains($0.id) }
        for path in UserDefaults.standard.stringArray(forKey: "myDockKept") ?? [] {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let item = makeItem(url: URL(fileURLWithPath: path), kind: .app)
            if !removed.contains(item.id) && !apps.contains(where: { $0.id == item.id }) { apps.append(item) }
        }
        if apps != pinned { pinned = apps }

        // Recent apps (shown in their own section when Settings > Behaviour > Recent apps is on).
        appleRecents = parseTiles(value("recent-apps"), defaultKind: .app).filter { $0.kind == .app }
        rebuildRecents(kept: apps)

        // Folders, files and links: the Apple Dock's, minus ones you've dragged out,
        // plus ones you've dropped onto MyDock (MyDock only).
        let removedOthers = Set(UserDefaults.standard.stringArray(forKey: "myDockRemovedOthers") ?? [])
        var rightSide = parseTiles(value("persistent-others"), defaultKind: .folder).filter { !removedOthers.contains($0.id) }
        for entry in UserDefaults.standard.stringArray(forKey: "myDockKeptOthers") ?? [] {
            guard let item = otherItem(entry), !removedOthers.contains(item.id),
                  !rightSide.contains(where: { $0.id == item.id }) else { continue }
            rightSide.append(item)
        }
        if rightSide != others { others = rightSide }
    }

    private func parseTiles(_ raw: Any?, defaultKind: DockItem.Kind) -> [DockItem] {
        guard let entries = raw as? [[String: Any]] else { return [] }
        var result: [DockItem] = []
        for (i, entry) in entries.enumerated() {
            if let type = entry["tile-type"] as? String, type.contains("spacer") {
                result.append(DockItem(id: "spacer-\(defaultKind)-\(i)", url: URL(fileURLWithPath: "/"),
                                       name: "", bundleID: nil, kind: .spacer))
                continue
            }
            guard let tile = entry["tile-data"] as? [String: Any],
                  let file = tile["file-data"] as? [String: Any],
                  let urlString = file["_CFURLString"] as? String else { continue }
            let url = urlString.hasPrefix("file://") ? URL(string: urlString) : URL(fileURLWithPath: urlString)
            guard let u = url, FileManager.default.fileExists(atPath: u.path) else { continue }
            var item = makeItem(url: u, kind: defaultKind)
            // Files on the right of the line (not folders) just open, like the Apple Dock.
            var isDir: ObjCBool = false
            if defaultKind == .folder, u.pathExtension == "app" {
                item = makeItem(url: u, kind: .app)
            } else if defaultKind == .folder, FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), !isDir.boolValue {
                item = makeItem(url: u, kind: .file)
            }
            item.arrangement = (tile["arrangement"] as? NSNumber)?.intValue ?? 0
            result.append(item)
        }
        return result
    }

    func appItem(url: URL) -> DockItem { makeItem(url: url, kind: .app) }

    // MARK: Folders, files and links you keep (MyDock only)

    /// Turns a saved entry (a file path, or a web address) into a dock item.
    private func otherItem(_ entry: String) -> DockItem? {
        if entry.hasPrefix("http://") || entry.hasPrefix("https://") {
            guard let url = URL(string: entry) else { return nil }
            return DockItem(id: entry, url: url, name: url.host ?? entry, bundleID: nil, kind: .file)
        }
        guard FileManager.default.fileExists(atPath: entry) else { return nil }
        let url = URL(fileURLWithPath: entry)
        if url.pathExtension == "app" { return makeItem(url: url, kind: .app) }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: entry, isDirectory: &isDir)
        return makeItem(url: url, kind: isDir.boolValue ? .folder : .file)
    }

    /// Keeps a folder, file or web link on the right-hand side of the dock.
    func keepOther(_ url: URL) {
        let entry = url.isFileURL ? url.standardizedFileURL.path : url.absoluteString
        guard let item = otherItem(entry) else { return }
        var removed = UserDefaults.standard.stringArray(forKey: "myDockRemovedOthers") ?? []
        removed.removeAll { $0 == item.id }
        UserDefaults.standard.set(removed, forKey: "myDockRemovedOthers")
        if !others.contains(where: { $0.id == item.id }) {
            var kept = UserDefaults.standard.stringArray(forKey: "myDockKeptOthers") ?? []
            if !kept.contains(entry) { kept.append(entry) }
            UserDefaults.standard.set(kept, forKey: "myDockKeptOthers")
        }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { loadDockPrefs() }
    }

    /// Takes a folder, file or link off the dock (dragged out, or right-click > Remove from Dock).
    func removeOther(_ item: DockItem) {
        var kept = UserDefaults.standard.stringArray(forKey: "myDockKeptOthers") ?? []
        kept.removeAll { $0 == item.id || $0 == item.url.path }
        UserDefaults.standard.set(kept, forKey: "myDockKeptOthers")
        var removed = UserDefaults.standard.stringArray(forKey: "myDockRemovedOthers") ?? []
        if !removed.contains(item.id) { removed.append(item.id) }
        UserDefaults.standard.set(removed, forKey: "myDockRemovedOthers")
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { loadDockPrefs() }
    }

    // MARK: Badges

    /// The red badge on an app (like "3" unread), if it has one.
    func badge(for item: DockItem) -> String? {
        guard item.kind == .app else { return nil }
        return badges[item.url.standardizedFileURL.path] ?? badges["name:" + item.name]
    }

    /// Reads the badges macOS shows on the Apple Dock (it keeps them even while hidden).
    /// Uses the Accessibility permission MyDock already has.
    private let badgeQueue = DispatchQueue(label: "mydock.badges", qos: .utility)
    private var badgeRunning = false

    /// Reading badges asks the Apple Dock for every icon's label, which can take most of a
    /// second. It runs off the main thread so the dock never freezes while it waits.
    func refreshBadges() {
        guard !badgeRunning else { return }
        badgeRunning = true
        badgeQueue.async { [weak self] in
            let found = DockModel.readBadges()
            DispatchQueue.main.async {
                guard let self else { return }
                self.badgeRunning = false
                if let found, found != self.badges { self.badges = found }
            }
        }
    }

    private static func readBadges() -> [String: String]? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var lists: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &lists) == .success,
              let lists = lists as? [AXUIElement] else { return nil }
        var found: [String: String] = [:]
        for list in lists {
            var children: CFTypeRef?
            guard AXUIElementCopyAttributeValue(list, kAXChildrenAttribute as CFString, &children) == .success,
                  let items = children as? [AXUIElement] else { continue }
            for item in items {
                var label: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, "AXStatusLabel" as CFString, &label) == .success,
                      let text = label as? String, !text.isEmpty else { continue }
                var url: CFTypeRef?
                if AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &url) == .success,
                   let url, CFGetTypeID(url) == CFURLGetTypeID() {
                    found[((url as! CFURL) as URL).standardizedFileURL.path] = text
                } else {
                    var title: CFTypeRef?
                    if AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &title) == .success,
                       let name = title as? String {
                        found["name:" + name] = text
                    }
                }
            }
        }
        return found
    }

    // MARK: Keeping and removing apps (MyDock only)

    func isKept(_ item: DockItem) -> Bool { pinned.contains(where: { $0.id == item.id }) }

    /// Keeps an app in the dock (dragged in, or "Keep in Dock").
    func keepInDock(_ url: URL) {
        let item = makeItem(url: url, kind: .app)
        var removed = UserDefaults.standard.stringArray(forKey: "myDockRemoved") ?? []
        removed.removeAll { $0 == item.id }
        UserDefaults.standard.set(removed, forKey: "myDockRemoved")
        if !isKept(item) {
            var kept = UserDefaults.standard.stringArray(forKey: "myDockKept") ?? []
            if !kept.contains(url.path) { kept.append(url.path) }
            UserDefaults.standard.set(kept, forKey: "myDockKept")
        }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            loadDockPrefs()
            refreshRunning()
        }
    }

    /// Takes an app out of the dock (dragged out, or "Remove from Dock"). Finder always stays.
    func removeFromDock(_ item: DockItem) {
        guard item.bundleID != "com.apple.finder" else { return }
        var kept = UserDefaults.standard.stringArray(forKey: "myDockKept") ?? []
        kept.removeAll { $0 == item.url.path }
        UserDefaults.standard.set(kept, forKey: "myDockKept")
        var removed = UserDefaults.standard.stringArray(forKey: "myDockRemoved") ?? []
        if !removed.contains(item.id) { removed.append(item.id) }
        UserDefaults.standard.set(removed, forKey: "myDockRemoved")
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            loadDockPrefs()
            refreshRunning()
        }
    }

    /// The Apple Dock's own recent-apps list (it only updates now and then).
    private var appleRecents: [DockItem] = []

    /// Recent apps: ones you've just quit come first (straight away, like the Apple
    /// Dock), then the Apple Dock's list. Never apps you keep in the dock. Max 3.
    private func rebuildRecents(kept: [DockItem]) {
        let keptIDs = Set(kept.map(\.id))
        var list: [DockItem] = []
        let justQuit = (UserDefaults.standard.stringArray(forKey: "myDockRecents") ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { makeItem(url: URL(fileURLWithPath: $0), kind: .app) }
        let hidden = Set(UserDefaults.standard.stringArray(forKey: "myDockHiddenRecents") ?? [])
        for item in justQuit + appleRecents where !keptIDs.contains(item.id) && !hidden.contains(item.url.path)
            && !list.contains(where: { $0.id == item.id }) {
            list.append(item)
        }
        let recent = Array(list.prefix(3))
        if recent != recents { recents = recent }
    }

    /// Takes one app out of the recent apps (right-click > Remove from Recents).
    /// It stays out until you next open and quit it.
    func removeFromRecents(_ item: DockItem) {
        let d = UserDefaults.standard
        var paths = d.stringArray(forKey: "myDockRecents") ?? []
        paths.removeAll { $0 == item.url.path }
        d.set(paths, forKey: "myDockRecents")
        var hidden = d.stringArray(forKey: "myDockHiddenRecents") ?? []
        if !hidden.contains(item.url.path) { hidden.append(item.url.path) }
        d.set(Array(hidden.suffix(30)), forKey: "myDockHiddenRecents")
        rebuildRecents(kept: pinned)
    }

    /// Remembers apps that were open (but not kept in the dock) and just quit.
    private func rememberQuit(_ items: [DockItem]) {
        guard !items.isEmpty else { return }
        var paths = UserDefaults.standard.stringArray(forKey: "myDockRecents") ?? []
        // Quitting an app you removed from the recents brings it back, like the Apple Dock.
        var hidden = UserDefaults.standard.stringArray(forKey: "myDockHiddenRecents") ?? []
        hidden.removeAll { path in items.contains { $0.url.path == path } }
        UserDefaults.standard.set(hidden, forKey: "myDockHiddenRecents")
        for item in items {
            paths.removeAll { $0 == item.url.path }
            paths.insert(item.url.path, at: 0)
        }
        UserDefaults.standard.set(Array(paths.prefix(5)), forKey: "myDockRecents")
        rebuildRecents(kept: pinned)
    }

    private func makeItem(url: URL, kind: DockItem.Kind) -> DockItem {
        let bid = kind == .app ? Bundle(url: url)?.bundleIdentifier : nil
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return DockItem(id: bid ?? url.path, url: url, name: name, bundleID: bid, kind: kind)
    }

    // MARK: Running apps

    private func refreshRunning() {
        let pinnedIDs = Set(pinned.map(\.id))
        var ids = Set<String>()
        var extras: [DockItem] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let url = app.bundleURL else { continue }
            let id = app.bundleIdentifier ?? url.path
            ids.insert(id)
            if !pinnedIDs.contains(id) { extras.append(makeItem(url: url, kind: .app)) }
        }
        if ids != runningIDs { runningIDs = ids }
        // Apps that just quit (and aren't kept) move to the recent apps, like the Apple Dock.
        let quit = unpinnedRunning.filter { old in !ids.contains(old.id) && !pinnedIDs.contains(old.id) }
        if extras != unpinnedRunning {
            // Like the Apple Dock: new apps grow in, quit apps shrink away and
            // their neighbours slide over to close the gap.
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                unpinnedRunning = extras
                rememberQuit(quit)
            }
        }
    }

    /// Works out which open apps are hidden.
    func refreshHidden() {
        var ids = Set<String>()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.isHidden {
            if let id = app.bundleIdentifier ?? app.bundleURL?.path { ids.insert(id) }
        }
        if ids != hiddenIDs { hiddenIDs = ids }
    }

    /// Opens every app in a list (a collection's Open All), without jumping between them.
    func openAll(_ items: [DockItem]) {
        for item in items where item.kind == .app {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = item.id == items.last?.id
            NSWorkspace.shared.openApplication(at: item.url, configuration: config) { _, _ in }
        }
        SoundEffects.shared.play(.open)
    }

    func isRunning(_ item: DockItem) -> Bool {
        item.kind == .app && (item.bundleID == "com.apple.finder" || runningIDs.contains(item.id))
    }

    private func runningApp(_ item: DockItem) -> NSRunningApplication? {
        guard let bid = item.bundleID else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bid).first
    }

    // MARK: Trash

    var trash: DockItem {
        DockItem(id: "trash", url: trashURL, name: "Bin", bundleID: nil, kind: .trash)
    }

    /// macOS doesn't let apps look inside the Bin without Full Disk Access.
    /// If we can look, we check. If we can't, we keep what we last knew
    /// (for example, "full" after you drop something on the Bin in MyDock).
    private func refreshTrash() {
        if let contents = try? FileManager.default.contentsOfDirectory(atPath: trashURL.path) {
            let full = contents.contains { $0 != ".DS_Store" }
            if full != trashFull { trashFull = full }
            return
        }
        // Can't look ourselves, so ask Finder how many items are in the Bin.
        // (macOS asks once whether MyDock may control Finder.)
        guard !trashCheckRunning else { return }
        trashCheckRunning = true
        trashQueue.async { [weak self] in
            var error: NSDictionary?
            let result = NSAppleScript(source: "tell application \"Finder\" to count items of trash")?
                .executeAndReturnError(&error)
            let count: Int? = error == nil ? result.map { Int($0.int32Value) } : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.trashCheckRunning = false
                if let count, (count > 0) != self.trashFull { self.trashFull = count > 0 }
            }
        }
    }
    private var trashCheckRunning = false
    private let trashQueue = DispatchQueue(label: "MyDock.trash")

    /// Dropping files on the Bin moves them there, like the Apple Dock.
    func moveToTrash(_ urls: [URL]) {
        var moved = false
        for url in urls {
            if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { moved = true }
        }
        if moved { trashFull = true }
    }

    /// Empties the Bin by asking Finder (macOS asks once if MyDock may control Finder).
    func emptyTrash() {
        let script = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        var error: NSDictionary?
        script?.executeAndReturnError(&error)
        if error == nil { trashFull = false }
    }

    /// Dropping files on an app opens them with that app.
    func openFiles(_ urls: [URL], with app: DockItem) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: app.url, configuration: config) { _, _ in }
    }

    // MARK: Folder stacks

    /// What's inside a folder, sorted the same way the Apple Dock sorts it.
    func contents(of folder: DockItem) -> [DockItem] {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey,
                                      .creationDateKey, .localizedTypeDescriptionKey, .isDirectoryKey, .isPackageKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder.url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }

        func date(_ url: URL, _ key: URLResourceKey) -> Date {
            let v = try? url.resourceValues(forKeys: [key])
            switch key {
            case .addedToDirectoryDateKey: return v?.addedToDirectoryDate ?? .distantPast
            case .contentModificationDateKey: return v?.contentModificationDate ?? .distantPast
            default: return v?.creationDate ?? .distantPast
            }
        }
        let byName: (URL, URL) -> Bool = {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        let sorted: [URL]
        switch folder.arrangement {
        case 1: sorted = urls.sorted(by: byName)
        case 3: sorted = urls.sorted { date($0, .contentModificationDateKey) > date($1, .contentModificationDateKey) }
        case 4: sorted = urls.sorted { date($0, .creationDateKey) > date($1, .creationDateKey) }
        case 5:
            sorted = urls.sorted {
                let a = (try? $0.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription ?? ""
                let b = (try? $1.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription ?? ""
                return a == b ? byName($0, $1) : a < b
            }
        default: sorted = urls.sorted { date($0, .addedToDirectoryDateKey) > date($1, .addedToDirectoryDateKey) }
        }

        return sorted.prefix(150).map { url in
            let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            let isFolder = (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
            let kind: DockItem.Kind = url.pathExtension == "app" ? .app : (isFolder ? .folder : .file)
            return makeItem(url: url, kind: kind)
        }
    }

    // MARK: Icons

    /// The icon as the dock shows it: in the icon style picked in Appearance (IconStyles.swift).
    func icon(for item: DockItem) -> NSImage {
        let base = baseIcon(for: item)
        let key = item.url.isFileURL ? item.url.path : item.id
        let packed = IconPacks.shared.hasCustom(item) ? "-own" : ""
        let trash = item.kind == .trash ? (trashFull ? "-full" : "-empty") : ""
        return IconStyler.shared.apply(to: base, key: key + packed + trash, path: key)
    }

    /// The icon before any icon style.
    func baseIcon(for item: DockItem) -> NSImage {
        // Your own picture for this app, from an icon pack (IconPacks.swift).
        if let custom = IconPacks.shared.icon(for: item) { return custom }
        if item.kind == .trash {
            return NSImage(named: trashFull ? NSImage.trashFullName : NSImage.trashEmptyName)
                ?? NSWorkspace.shared.icon(forFile: trashURL.path)
        }
        if !item.url.isFileURL {
            // A web link: show the browser it opens in.
            if let cached = iconCache[item.id] { return cached }
            let browser = NSWorkspace.shared.urlForApplication(toOpen: item.url)
            let image = browser.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil) ?? NSImage()
            iconCache[item.id] = image
            return image
        }
        if let cached = iconCache[item.url.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: item.url.path)
        iconCache[item.url.path] = image
        return image
    }

    // MARK: Actions

    func open(_ item: DockItem) {
        switch item.kind {
        case .spacer, .collection, .widget, .divider:
            return
        case .trash, .folder, .file:
            NSWorkspace.shared.open(item.url)
        case .app:
            let id = item.id
            if let app = runningApp(item) {
                // Click to hide: clicking the app you're already using tucks it away.
                if UserDefaults.standard.bool(forKey: "clickToHideOn"), app.isActive,
                   app.bundleIdentifier != "com.apple.finder" {
                    app.hide()
                    return
                }
                // Already open: like the Apple Dock, bring it forward and ask it to
                // reopen, which brings back minimised windows (or opens a new one).
                // Since macOS 14 an app can only bring another to the front if it
                // hands over "being in front" first, so do that, then ask three ways.
                NSApp.yieldActivation(to: app)
                app.unhide()
                reopen(app)
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: item.url, configuration: config) { _, _ in }
                app.activate(options: [.activateAllWindows])
                // If nothing came up (e.g. Finder with no windows open, or its windows
                // got lost), ask again now it's in front. Finder gets a new window,
                // like clicking it in the Apple Dock.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self, !app.isTerminated, !self.hasVisibleWindow(app) else { return }
                    app.activate(options: [.activateAllWindows])
                    self.reopen(app)
                    if app.bundleIdentifier == "com.apple.finder" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                            guard let self, !self.hasVisibleWindow(app) else { return }
                            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
                        }
                    }
                }
                return
            }
            if !isRunning(item) {
                SoundEffects.shared.play(.open)
                launching.insert(id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.launching.remove(id) }
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: item.url, configuration: config) { [weak self] _, error in
                if error != nil { DispatchQueue.main.async { self?.launching.remove(id) } }
            }
        }
    }

    /// True if the app has a normal window showing on screen (not minimised or hidden).
    private func hasVisibleWindow(_ app: NSRunningApplication) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return true }
        let pid = Int(app.processIdentifier)
        return list.contains { w in
            (w[kCGWindowOwnerPID as String] as? Int) == pid && (w[kCGWindowLayer as String] as? Int) == 0
        }
    }

    /// Sends the "reopen" message the Apple Dock sends when you click an open app.
    private func reopen(_ app: NSRunningApplication) {
        let target = NSAppleEventDescriptor(processIdentifier: app.processIdentifier)
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass),
                                           eventID: AEEventID(kAEReopenApplication),
                                           targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        _ = try? event.sendEvent(options: [.noReply], timeout: 1)
    }

    func hide(_ item: DockItem) { runningApp(item)?.hide() }
    func quit(_ item: DockItem) {
        let app = runningApp(item)
        MusicWidget.playerIsQuitting(app?.bundleIdentifier)
        launching.remove(item.id)
        app?.terminate()
    }
}
