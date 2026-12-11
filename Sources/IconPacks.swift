import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Icon packs: your own pictures for apps, shown only in MyDock (the apps themselves
/// aren't changed, so the Apple Dock, Finder and Launchpad still show the normal icons).
///  - One app at a time: right-click it > MyDock > Change Icon…
///  - A whole pack: in Settings > Appearance > Icon pack, choose a folder of pictures
///    named after the apps, like "Safari.png" or "Spotify.icns".
/// A picture you pick for one app wins over the folder.
final class IconPacks: ObservableObject {
    static let shared = IconPacks()
    private let store = UserDefaults.standard

    /// Matches Settings > Features > Icon packs (set from AppDelegate).
    @Published var on = false {
        didSet { if on != oldValue { changed() } }
    }
    /// A folder of pictures named after apps ("" = none).
    @Published private(set) var folderPath: String = UserDefaults.standard.string(forKey: "iconPackFolder") ?? ""
    /// Apps you picked a picture for one by one: app path -> the picture (a copy kept by MyDock).
    @Published private(set) var custom: [String: String] = UserDefaults.standard.dictionary(forKey: "customIcons") as? [String: String] ?? [:]
    /// How many pictures the chosen folder has.
    @Published private(set) var folderCount = 0

    /// Tells the dock to draw its icons again (set up by AppDelegate).
    var onChange: () -> Void = {}

    /// The folder's pictures, by lower-case file name without its extension.
    private var folderFiles: [String: URL] = [:]
    private var cache: [String: NSImage] = [:]
    private var misses = Set<String>()

    static let imageTypes = ["png", "icns", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "webp"]

    private init() { loadFolder() }

    /// Where MyDock keeps copies of the pictures you pick for single apps.
    static var storeFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MyDock/Icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func loadFolder() {
        folderFiles = [:]
        if !folderPath.isEmpty,
           let urls = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folderPath),
                                                                  includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles]) {
            for url in urls where Self.imageTypes.contains(url.pathExtension.lowercased()) {
                folderFiles[url.deletingPathExtension().lastPathComponent.lowercased()] = url
            }
        }
        folderCount = folderFiles.count
    }

    private func changed() {
        cache = [:]
        misses = []
        onChange()
    }

    /// The custom picture for an app, if it has one (nil = use its normal icon).
    func icon(for item: DockItem) -> NSImage? {
        guard on, item.kind == .app, item.url.isFileURL else { return nil }
        let path = item.url.path
        if let hit = cache[path] { return hit }
        if misses.contains(path) { return nil }
        var file: URL?
        if let picked = custom[path], FileManager.default.fileExists(atPath: picked) {
            file = URL(fileURLWithPath: picked)
        } else {
            // Look in the pack folder: by app name ("Safari"), file name or bundle id.
            let appFile = item.url.deletingPathExtension().lastPathComponent.lowercased()
            let keys = [item.name.lowercased(), appFile, item.bundleID?.lowercased() ?? ""]
            file = keys.lazy.compactMap { self.folderFiles[$0] }.first
        }
        guard let file, let image = NSImage(contentsOf: file) else {
            misses.insert(path)
            return nil
        }
        cache[path] = image
        return image
    }

    func hasCustom(_ item: DockItem) -> Bool { custom[item.url.path] != nil }

    // MARK: Changing icons

    /// Asks for a picture and uses it for this app.
    func chooseIcon(for item: DockItem) {
        let panel = NSOpenPanel()
        panel.title = "Choose a picture for \(item.name)"
        panel.prompt = "Use Picture"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setIcon(url, for: item)
    }

    /// Keeps a copy of the picture, so it still works if the original is moved.
    func setIcon(_ url: URL, for item: DockItem) {
        let safeName = (item.bundleID ?? item.name).replacingOccurrences(of: "/", with: "-")
        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
        let dest = Self.storeFolder.appendingPathComponent("\(safeName)-\(Int(Date().timeIntervalSince1970)).\(ext)")
        do {
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            return
        }
        if let old = custom[item.url.path] { try? FileManager.default.removeItem(atPath: old) }
        custom[item.url.path] = dest.path
        store.set(custom, forKey: "customIcons")
        if !on { onTurnOn() }
        changed()
    }

    /// Back to the app's normal icon (or the pack's picture, if the folder has one).
    func resetIcon(for item: DockItem) {
        resetIcon(path: item.url.path)
    }

    func resetIcon(path: String) {
        guard let old = custom[path] else { return }
        try? FileManager.default.removeItem(atPath: old)
        custom[path] = nil
        store.set(custom, forKey: "customIcons")
        changed()
    }

    func resetAll() {
        for path in Array(custom.keys) { resetIcon(path: path) }
    }

    /// Asks for a folder of pictures to use as the icon pack.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose an icon pack folder"
        panel.message = "Pick a folder of pictures named after your apps, like Safari.png."
        panel.prompt = "Use Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setFolder(url.path)
    }

    func setFolder(_ path: String) {
        folderPath = path
        store.set(path, forKey: "iconPackFolder")
        loadFolder()
        changed()
    }

    /// Re-reads the folder (after you add pictures to it).
    func reloadFolder() {
        loadFolder()
        changed()
    }

    /// Lets the Features switch know an icon was set while it was off.
    var onTurnOn: () -> Void = {}
}

/// Settings > Appearance > Icon pack.
struct IconPackSettings: View {
    @ObservedObject var packs = IconPacks.shared
    @ObservedObject var model: DockModel

    var body: some View {
        Section {
            LabeledContent("Pack folder") {
                HStack(spacing: 8) {
                    if packs.folderPath.isEmpty {
                        Text("None").foregroundStyle(.secondary)
                    } else {
                        Text((packs.folderPath as NSString).lastPathComponent)
                            .lineLimit(1).truncationMode(.middle)
                        Text("\(packs.folderCount) pictures").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Choose…") { packs.chooseFolder() }
                    if !packs.folderPath.isEmpty {
                        Button { packs.reloadFolder() } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless)
                            .help("Look in the folder again (after adding pictures)")
                        Button("Clear") { packs.setFolder("") }
                    }
                }
            }
            let changed = (model.pinned + model.unpinnedRunning).filter { packs.hasCustom($0) }
            if !changed.isEmpty {
                ForEach(changed) { item in
                    HStack(spacing: 10) {
                        Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
                            .frame(width: 24, height: 24)
                        Text(item.name)
                        Spacer()
                        Button("Change…") { packs.chooseIcon(for: item) }
                        Button("Use Normal Icon") { packs.resetIcon(for: item) }
                    }
                }
                Button("Put Every Icon Back to Normal") { packs.resetAll() }
            }
        } header: {
            Text("Icon pack")
        } footer: {
            Text("Name each picture after its app, like Safari.png or Spotify.icns. Square PNG pictures (512 × 512 or bigger) look best. To change one app, right-click it in the dock and choose MyDock > Change Icon…")
                .foregroundStyle(.secondary)
        }
    }
}
