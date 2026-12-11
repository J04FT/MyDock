import SwiftUI
import AppKit

/// A group of apps that sits in one dock slot.
struct AppCollection: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var appPaths: [String]
    /// Optional picture for the dock icon (an SF Symbol name). None = a mini grid of the apps.
    var symbol: String? = nil
    /// Colour behind the picture (see CollectionStyle.colours).
    var tint: String? = nil
    /// Smart collection: fills itself with every installed app of this kind
    /// (an App Store category like "public.app-category.games"). nil = you pick the apps.
    var smartCategory: String? = nil

    var dockID: String { "collection-\(id.uuidString)" }
}

extension DockModel {
    static func loadCollections() -> [AppCollection] {
        guard let data = UserDefaults.standard.data(forKey: "collections"),
              let list = try? JSONDecoder().decode([AppCollection].self, from: data) else { return [] }
        return list
    }

    func saveCollections() {
        if let data = try? JSONEncoder().encode(collections) {
            UserDefaults.standard.set(data, forKey: "collections")
        }
    }

    var collectionItems: [DockItem] {
        collections.map {
            DockItem(id: $0.dockID, url: URL(fileURLWithPath: "/"), name: $0.name, bundleID: nil, kind: .collection)
        }
    }

    func collection(for item: DockItem) -> AppCollection? {
        collections.first { $0.dockID == item.id }
    }

    func collection(withDockID dockID: String) -> AppCollection? {
        collections.first { $0.dockID == dockID }
    }

    /// The apps inside a collection. Worked out once and remembered, so moving
    /// the mouse over the dock doesn't keep re-reading every app from disk.
    func apps(in item: DockItem) -> [DockItem] {
        collectionApps[item.id] ?? []
    }

    /// Re-reads which apps are in each collection (skipping any that were deleted).
    func rebuildCollectionApps() {
        var result: [String: [DockItem]] = [:]
        for c in collections {
            if let category = c.smartCategory {
                result[c.dockID] = AppCatalog.shared.apps(in: category)
                    .map { appItem(url: URL(fileURLWithPath: $0.path)) }
                continue
            }
            result[c.dockID] = c.appPaths
                .filter { FileManager.default.fileExists(atPath: $0) }
                .map { appItem(url: URL(fileURLWithPath: $0)) }
        }
        if result != collectionApps { collectionApps = result }
    }

    func addCollection(named name: String) {
        collections.append(AppCollection(name: name, appPaths: []))
        saveCollections()
    }

    /// A smart collection that keeps itself filled with every app of one kind.
    func addSmartCollection(_ category: AppCategory) {
        collections.append(AppCollection(name: category.title, appPaths: [], symbol: category.symbol,
                                         tint: category.tint, smartCategory: category.id))
        saveCollections()
    }

    /// Turns a smart collection into a normal one (keeping the apps it has now), or back.
    func setSmart(_ id: UUID, category: String?) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        if category == nil, let current = collectionApps[collections[i].dockID] {
            collections[i].appPaths = current.map(\.url.path)
        }
        collections[i].smartCategory = category
        saveCollections()
    }

    /// Adds or removes one app (the tick boxes in the app picker).
    func toggleApp(_ path: String, in id: UUID) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        if collections[i].appPaths.contains(path) {
            collections[i].appPaths.removeAll { $0 == path }
        } else {
            collections[i].appPaths.append(path)
        }
        saveCollections()
    }

    /// Moves a collection up or down the list (and so along the dock).
    func moveCollection(_ id: UUID, by offset: Int) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard collections.indices.contains(j) else { return }
        collections.swapAt(i, j)
        saveCollections()
    }

    func duplicateCollection(_ id: UUID) {
        guard let c = collections.first(where: { $0.id == id }) else { return }
        var copy = c
        copy.id = UUID()
        copy.name = c.name + " copy"
        collections.append(copy)
        saveCollections()
    }

    func renameCollection(_ id: UUID, to name: String) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].name = name
        saveCollections()
    }

    func deleteCollection(_ id: UUID) {
        collections.removeAll { $0.id == id }
        saveCollections()
    }

    func addApps(_ urls: [URL], to id: UUID) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        for url in urls where url.pathExtension == "app" && !collections[i].appPaths.contains(url.path) {
            collections[i].appPaths.append(url.path)
        }
        saveCollections()
    }

    /// Changes the collection's dock icon. symbol nil = mini grid of its apps.
    func setCollectionIcon(_ id: UUID, symbol: String?, tint: String?) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].symbol = symbol
        collections[i].tint = tint
        saveCollections()
    }

    /// Moves an app up or down inside a collection (this is the order in its popup).
    func moveApp(in id: UUID, from: Int, to: Int) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        var paths = collections[i].appPaths.filter { FileManager.default.fileExists(atPath: $0) }
        guard paths.indices.contains(from), to >= 0, to < paths.count, from != to else { return }
        let p = paths.remove(at: from)
        paths.insert(p, at: to)
        collections[i].appPaths = paths
        saveCollections()
        rebuildCollectionApps()
    }

    func removeApp(_ path: String, from id: UUID) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].appPaths.removeAll { $0 == path }
        saveCollections()
    }
}

/// The collection's dock icon: a mini grid of the first few apps, like a folder on iPhone.
struct CollectionIcon: View {
    let icons: [NSImage]
    let size: CGFloat
    var symbol: String? = nil
    var tint: String? = nil

    var body: some View {
        if let symbol {
            let inner = size * 0.84
            let shape = RoundedRectangle(cornerRadius: inner * 0.225, style: .continuous)
            ZStack {
                shape.fill(CollectionStyle.colour(tint).gradient)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                Image(systemName: symbol)
                    .font(.system(size: inner * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
            }
            .frame(width: inner, height: inner)
            .frame(width: size, height: size)
        } else {
            grid
        }
    }

    @ViewBuilder
    private var grid: some View {
        let inner = size * 0.84
        let cell = inner * 0.38
        let gap = inner * 0.06
        let shape = RoundedRectangle(cornerRadius: inner * 0.225, style: .continuous)
        ZStack {
            shape
                .fill(Color.primary.opacity(0.14))
                .overlay(shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
            VStack(spacing: gap) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<2, id: \.self) { col in
                            let i = row * 2 + col
                            if i < icons.count {
                                Image(nsImage: icons[i]).resizable().interpolation(.high)
                                    .frame(width: cell, height: cell)
                            } else {
                                Color.clear.frame(width: cell, height: cell)
                            }
                        }
                    }
                }
            }
        }
        .frame(width: inner, height: inner)
        .frame(width: size, height: size)
    }
}

/// The pictures and colours you can give a collection's dock icon.
enum CollectionStyle {
    static let symbols = ["gamecontroller.fill", "hammer.fill", "paintbrush.fill", "music.note",
                          "briefcase.fill", "book.fill", "globe", "bubble.left.and.bubble.right.fill",
                          "camera.fill", "film.fill", "star.fill", "heart.fill",
                          "folder.fill", "wrench.and.screwdriver.fill", "cart.fill", "graduationcap.fill",
                          "chevron.left.forwardslash.chevron.right", "pencil.and.outline", "photo.fill", "headphones",
                          "tv.fill", "sparkles", "bolt.fill", "leaf.fill", "airplane", "house.fill",
                          "dollarsign.circle.fill", "terminal.fill", "cube.fill", "flame.fill", "moon.fill", "puzzlepiece.fill"]
    static let colours = ["blue", "indigo", "purple", "pink", "red", "orange", "yellow", "green", "mint", "teal", "brown", "graphite"]

    static func colour(_ name: String?) -> Color {
        switch name {
        case "purple": return .purple
        case "indigo": return .indigo
        case "mint": return .mint
        case "brown": return .brown
        case "pink": return .pink
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "teal": return .teal
        case "graphite": return .gray
        default: return .blue
        }
    }
}

/// What a collection will look like: its dock icon in a mini dock, with its
/// popup grid open above it, on your wallpaper and in your dock style.
struct CollectionPreview: View {
    let collection: AppCollection
    let apps: [DockItem]
    @ObservedObject var model: DockModel
    @ObservedObject var ui: DockUIState
    /// How the collection opens (Grid, Fan or List), so the preview matches it.
    var style: StackStyle = .grid

    var body: some View {
        let shown = Array(apps.prefix(12))
        ZStack(alignment: .bottom) {
            backdrop
            VStack(spacing: 6) {
                switch style {
                case .grid: gridBubble(shown)
                case .list: listBubble(Array(shown.prefix(6)))
                case .fan: fan(Array(shown.prefix(5)))
                }
                miniDock(shown)
            }
            .padding(.bottom, 10)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: style)
        }
        .frame(height: 300)
        .frame(maxWidth: .infinity)
    }

    private var title: String { collection.name.isEmpty ? "Untitled" : collection.name }

    private func bubble<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(12)
            .background(DockBackground(appearance: ui.appearance, cornerRadius: 18,
                                       variant: ui.glassVariant, scrim: ui.glassScrim, subdued: ui.glassSubdued))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }

    private var emptyNote: some View {
        Text("Add apps to fill this collection")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(width: 200, height: 52)
    }

    /// The grid bubble, like the real one: name on top, apps in rows.
    private func gridBubble(_ shown: [DockItem]) -> some View {
        let columns = max(1, min(4, shown.count))
        let rows = max(1, Int(ceil(Double(shown.count) / Double(columns))))
        let cellW: CGFloat = 62
        let popupW = CGFloat(columns) * cellW + 24
        return bubble {
            VStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold))
                if shown.isEmpty {
                    emptyNote
                } else {
                    VStack(spacing: 6) {
                        ForEach(0..<rows, id: \.self) { r in
                            HStack(spacing: 0) {
                                ForEach(0..<columns, id: \.self) { c in
                                    let i = r * columns + c
                                    if i < shown.count {
                                        VStack(spacing: 2) {
                                            Image(nsImage: model.icon(for: shown[i])).resizable().interpolation(.high)
                                                .frame(width: 36, height: 36)
                                            Text(shown[i].name)
                                                .font(.system(size: 9))
                                                .lineLimit(1)
                                        }
                                        .frame(width: cellW)
                                    } else {
                                        Color.clear.frame(width: cellW, height: 1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(minWidth: max(popupW, 160))
        }
        .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
    }

    /// The list bubble: one app per row.
    private func listBubble(_ shown: [DockItem]) -> some View {
        bubble {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12, weight: .semibold)).padding(.bottom, 2)
                if shown.isEmpty { emptyNote }
                ForEach(shown) { item in
                    HStack(spacing: 8) {
                        Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
                            .frame(width: 20, height: 20)
                        Text(item.name).font(.system(size: 11)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(width: 170)
        }
        .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
    }

    /// The fan: apps curving up from the icon, names on the left, no bubble.
    private func fan(_ shown: [DockItem]) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            if shown.isEmpty { bubble { emptyNote } }
            ForEach(Array(shown.enumerated().reversed()), id: \.element.id) { i, item in
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                    Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
                        .frame(width: 30, height: 30)
                }
                // Each row leans a little further right, like the Apple Dock's fan.
                .offset(x: CGFloat(i * i) * 3)
                .rotationEffect(.degrees(Double(i) * -2.5), anchor: .trailing)
            }
        }
        .offset(x: -20)
        .transition(.opacity)
    }

    /// A mini dock with the collection's icon in the middle.
    private func miniDock(_ shown: [DockItem]) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(model.pinned.prefix(2))) { item in
                Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
                    .frame(width: 34, height: 34).opacity(0.75)
            }
            CollectionIcon(icons: shown.prefix(4).map { model.icon(for: $0) }, size: 40,
                           symbol: collection.symbol, tint: collection.tint)
            ForEach(Array(model.pinned.dropFirst(2).prefix(2))) { item in
                Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
                    .frame(width: 34, height: 34).opacity(0.75)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(DockBackground(appearance: ui.appearance, cornerRadius: 18,
                                   variant: ui.glassVariant, scrim: ui.glassScrim, subdued: ui.glassSubdued))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private var backdrop: some View {
        if let image = DockPreview.wallpaper {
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


// MARK: - Installed apps (for smart collections and the app picker)

/// One kind of app, from the App Store categories that apps say they belong to.
struct AppCategory: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let tint: String

    static let all: [AppCategory] = [
        AppCategory(id: "public.app-category.games", title: "Games", symbol: "gamecontroller.fill", tint: "purple"),
        AppCategory(id: "public.app-category.productivity", title: "Productivity", symbol: "briefcase.fill", tint: "blue"),
        AppCategory(id: "public.app-category.developer-tools", title: "Developer Tools", symbol: "hammer.fill", tint: "graphite"),
        AppCategory(id: "public.app-category.graphics-design", title: "Design", symbol: "paintbrush.fill", tint: "pink"),
        AppCategory(id: "public.app-category.photography", title: "Photos", symbol: "camera.fill", tint: "orange"),
        AppCategory(id: "public.app-category.video", title: "Video", symbol: "film.fill", tint: "red"),
        AppCategory(id: "public.app-category.music", title: "Music", symbol: "music.note", tint: "pink"),
        AppCategory(id: "public.app-category.entertainment", title: "Entertainment", symbol: "tv.fill", tint: "indigo"),
        AppCategory(id: "public.app-category.social-networking", title: "Social", symbol: "bubble.left.and.bubble.right.fill", tint: "teal"),
        AppCategory(id: "public.app-category.utilities", title: "Utilities", symbol: "wrench.and.screwdriver.fill", tint: "graphite"),
        AppCategory(id: "public.app-category.education", title: "Education", symbol: "graduationcap.fill", tint: "green"),
        AppCategory(id: "public.app-category.business", title: "Business", symbol: "chart.bar.fill", tint: "blue"),
        AppCategory(id: "public.app-category.finance", title: "Finance", symbol: "dollarsign.circle.fill", tint: "green"),
        AppCategory(id: "public.app-category.reference", title: "Reference", symbol: "book.fill", tint: "brown"),
        AppCategory(id: "public.app-category.news", title: "News", symbol: "newspaper.fill", tint: "red"),
        AppCategory(id: "public.app-category.lifestyle", title: "Lifestyle", symbol: "leaf.fill", tint: "mint"),
        AppCategory(id: "public.app-category.travel", title: "Travel", symbol: "airplane", tint: "teal"),
    ]

    static func named(_ id: String?) -> AppCategory? { all.first { $0.id == id } }
}

struct InstalledApp: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let name: String
    let category: String?
}

/// Every app in the Applications folders, read once in the background (no polling).
final class AppCatalog: ObservableObject {
    static let shared = AppCatalog()
    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var loaded = false
    var onLoaded: () -> Void = {}
    private var loading = false

    func load() {
        guard !loading else { return }
        loading = true
        DispatchQueue.global(qos: .utility).async {
            let found = Self.scan()
            DispatchQueue.main.async {
                self.apps = found
                self.loaded = true
                self.loading = false
                self.onLoaded()
            }
        }
    }

    /// Reads the folders again (after installing new apps).
    func reload() {
        loading = false
        load()
    }

    private static func scan() -> [InstalledApp] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications",
                       "/System/Applications/Utilities", home + "/Applications"]
        var seen = Set<String>()
        var result: [InstalledApp] = []
        for folder in folders {
            guard let names = try? fm.contentsOfDirectory(atPath: folder) else { continue }
            for name in names where name.hasSuffix(".app") {
                let path = (folder as NSString).appendingPathComponent(name)
                let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
                let bid = info?["CFBundleIdentifier"] as? String ?? path
                guard !seen.contains(bid) else { continue }
                seen.insert(bid)
                let shown = fm.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                result.append(InstalledApp(path: path, name: shown,
                                           category: info?["LSApplicationCategoryType"] as? String))
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func apps(in category: String) -> [InstalledApp] {
        apps.filter { $0.category == category }
    }

    /// The kinds of app you have at least two of (worth a smart collection).
    var usefulCategories: [CategoryCount] {
        AppCategory.all.compactMap { c -> CategoryCount? in
            let n = apps(in: c.id).count
            if n < 2 { return nil }
            return CategoryCount(kind: c, count: n)
        }
    }
}

/// A kind of app and how many of them you have.
struct CategoryCount: Identifiable {
    let kind: AppCategory
    let count: Int
    var id: String { kind.id }
}

/// Settings > App Collections > Choose Apps…: every app you have, with a tick box each.
struct CollectionAppPicker: View {
    @ObservedObject var model: DockModel
    let collectionID: UUID
    @ObservedObject var nav: SettingsNav
    @ObservedObject var catalog = AppCatalog.shared

    var body: some View {
        let collection = model.collections.first(where: { $0.id == collectionID })
        let chosen = Set(collection?.appPaths ?? [])
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apps in \(collection?.name ?? "this collection")").font(.headline)
                    Text("\(chosen.count) chosen. Click an app to put it in or take it out.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            AppGridPicker(nav: nav, chosen: chosen) { path in
                model.toggleApp(path, in: collectionID)
            }
            .padding(.horizontal, 12)
            Divider()
            HStack {
                Button("Refresh List") { catalog.reload() }
                Spacer()
                Button("Done") { nav.pickingApps = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 560)
    }
}

extension AppCatalog {
    /// App icons for the pickers, looked up once each.
    func icon(_ path: String) -> NSImage {
        if let hit = AppCatalog.iconCache[path] { return hit }
        let image = NSWorkspace.shared.icon(forFile: path)
        AppCatalog.iconCache[path] = image
        return image
    }
    static var iconCache: [String: NSImage] = [:]
}

/// A searchable grid of every app you have. Click an app to tick or untick it.
struct AppGridPicker: View {
    @ObservedObject var catalog = AppCatalog.shared
    @ObservedObject var nav: SettingsNav
    let chosen: Set<String>
    let toggle: (String) -> Void

    var body: some View {
        let words = nav.appSearch.lowercased()
        let shown = catalog.apps.filter { words.isEmpty || $0.name.lowercased().contains(words) }
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search your apps", text: $nav.appSearch)
                    .textFieldStyle(.plain)
                if !nav.appSearch.isEmpty {
                    Button { nav.appSearch = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            if !catalog.loaded {
                ProgressView("Finding your apps…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                Text("No apps match “\(nav.appSearch)”.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                        ForEach(shown) { a in
                            cell(a, on: chosen.contains(a.path))
                        }
                    }
                    .padding(4)
                }
            }
        }
    }

    private func cell(_ a: InstalledApp, on: Bool) -> some View {
        Button { toggle(a.path) } label: {
            VStack(spacing: 4) {
                Image(nsImage: catalog.icon(a.path)).resizable().interpolation(.high)
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(Color.white, Color.accentColor)
                                .offset(x: 4, y: 4)
                        }
                    }
                Text(a.name)
                    .font(.system(size: 10.5))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 26, alignment: .top)
            }
            .frame(width: 84, height: 84)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(on ? Color.accentColor.opacity(0.16) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Take \(a.name) out" : "Put \(a.name) in")
    }
}

/// New Collection: name, icon, colour and apps on one sheet.
struct NewCollectionSheet: View {
    @ObservedObject var model: DockModel
    @ObservedObject var nav: SettingsNav
    @ObservedObject var catalog = AppCatalog.shared

    var body: some View {
        let chosenIcons = nav.draftApps.prefix(4).map { catalog.icon($0) }
        VStack(spacing: 0) {
            // Name and a live look at the dock icon.
            HStack(spacing: 14) {
                CollectionIcon(icons: chosenIcons, size: 64, symbol: nav.draftSymbol, tint: nav.draftTint)
                VStack(alignment: .leading, spacing: 6) {
                    Text("New collection").font(.title3.weight(.semibold))
                    TextField("Name, like Games or Work", text: $nav.draftName)
                        .textFieldStyle(.roundedBorder)
                        .font(.body)
                }
            }
            .padding(16)
            // Icon and colour.
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        iconChoice(nil, icons: chosenIcons)
                        ForEach(CollectionStyle.symbols, id: \.self) { symbol in
                            iconChoice(symbol, icons: chosenIcons)
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 2)
                }
                if nav.draftSymbol != nil {
                    HStack(spacing: 8) {
                        ForEach(CollectionStyle.colours, id: \.self) { colour in
                            Button { nav.draftTint = colour } label: {
                                Circle().fill(CollectionStyle.colour(colour).gradient)
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.8),
                                                                   lineWidth: nav.draftTint == colour ? 2 : 0).padding(-3))
                            }
                            .buttonStyle(.plain)
                            .help(colour.capitalized)
                        }
                    }
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 16)
            Divider().padding(.top, 10)
            // The apps.
            AppGridPicker(nav: nav, chosen: Set(nav.draftApps)) { path in
                if let i = nav.draftApps.firstIndex(of: path) {
                    nav.draftApps.remove(at: i)
                } else {
                    nav.draftApps.append(path)
                }
                // Suggest a name from the first app's kind, if you haven't typed one.
                if nav.draftName.isEmpty, nav.draftApps.count == 1,
                   let kind = AppCategory.named(catalog.apps.first(where: { $0.path == path })?.category) {
                    nav.draftName = kind.title
                }
            }
            .padding(12)
            Divider()
            HStack {
                Text(nav.draftApps.count == 1 ? "1 app chosen" : "\(nav.draftApps.count) apps chosen")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { nav.creatingCollection = false }
                    .keyboardShortcut(.cancelAction)
                Button("Create Collection") { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(nav.draftName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(14)
        }
        .frame(width: 560, height: 620)
    }

    private func iconChoice(_ symbol: String?, icons: [NSImage]) -> some View {
        Button { nav.draftSymbol = symbol } label: {
            CollectionIcon(icons: icons, size: 34, symbol: symbol, tint: nav.draftTint)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: nav.draftSymbol == symbol ? 2.5 : 0))
        }
        .buttonStyle(.plain)
        .help(symbol == nil ? "Mini grid of the apps" : "Use this picture")
    }

    private func create() {
        let name = nav.draftName.trimmingCharacters(in: .whitespaces)
        let c = AppCollection(name: name, appPaths: nav.draftApps, symbol: nav.draftSymbol,
                              tint: nav.draftSymbol == nil ? nil : nav.draftTint)
        model.collections.append(c)
        model.saveCollections()
        nav.selectedCollection = c.id
        nav.creatingCollection = false
    }
}
