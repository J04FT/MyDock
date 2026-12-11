import SwiftUI
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// The Drop Box: a little shelf that pops up above Finder when you drag files over it.
/// It keeps a note of the files (it doesn't move or copy them), so you can drag them
/// out again later into any app or folder. It's remembered when MyDock restarts.
final class ShelfStore: ObservableObject {
    /// The id used for the Drop Box popup (it opens above Finder's icon).
    static let popupID = "shelf"

    @Published private(set) var files: [URL] = []
    /// Little previews of the files (made in the background).
    @Published private(set) var thumbnails: [URL: NSImage] = [:]
    /// True while you're dragging files over the open Drop Box.
    @Published var dropHover = false
    /// A short note on the last drag out (helps track down drag problems).
    @Published var dragStatus = ""

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: "shelfFiles") ?? []
        files = saved.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        files.forEach(makeThumbnail)
    }

    func add(_ urls: [URL]) {
        // Finder sometimes hands over a special "file reference" link (file:///.file/id=…).
        // Turn every link into a plain path link so it can be dragged out again later.
        let plain = urls.filter(\.isFileURL).map { URL(fileURLWithPath: $0.path).standardizedFileURL }
        var new: [URL] = []
        for u in plain where !files.contains(u) && !new.contains(u) { new.append(u) }
        guard !new.isEmpty else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { files += new }
        new.forEach(makeThumbnail)
        save()
    }

    func remove(_ url: URL) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { files.removeAll { $0 == url } }
        thumbnails[url] = nil
        icons[url] = nil
        save()
    }

    /// Drops files that have been moved or deleted since they were added
    /// (a file that isn't there any more can't be dragged anywhere).
    func prune() {
        let gone = files.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard !gone.isEmpty else { return }
        gone.forEach(remove)
        dragStatus = gone.count == 1 ? "Removed 1 file that had moved" : "Removed \(gone.count) files that had moved"
    }

    func clear() {
        withAnimation(.easeOut(duration: 0.2)) { files = [] }
        thumbnails = [:]
        icons = [:]
        save()
    }

    /// Finder icons for files with no preview, kept so they're only looked up once.
    private var icons: [URL: NSImage] = [:]

    func image(for url: URL) -> NSImage {
        if let thumb = thumbnails[url] { return thumb }
        if let icon = icons[url] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[url] = icon
        return icon
    }

    private func save() {
        UserDefaults.standard.set(files.map(\.path), forKey: "shelfFiles")
    }

    private func makeThumbnail(_ url: URL) {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 96, height: 96),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                   representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let image = rep?.nsImage else { return }
            DispatchQueue.main.async { self?.thumbnails[url] = image }
        }
    }

    /// Reads the file links out of a drag.
    static func loadFiles(_ providers: [NSItemProvider], then done: @escaping ([URL]) -> Void) {
        final class Box { var urls: [URL] = [] }
        let box = Box()
        let group = DispatchGroup()
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { u, _ in
                DispatchQueue.main.async {
                    if let url = u, url.isFileURL { box.urls.append(url) }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { done(box.urls) }
    }
}

/// What's inside the Drop Box popup: a grid of your files. Drag them out to use them,
/// click to open, right-click for more.
struct ShelfPanel: View {
    @ObservedObject var shelf: ShelfStore
    /// Closes the Drop Box (after you've dragged a file out somewhere).
    var close: () -> Void = {}

    private let columns = Array(repeating: GridItem(.fixed(70), spacing: 6), count: 4)

    var body: some View {
        VStack(spacing: 8) {
            if shelf.files.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Drop files here to keep them handy")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(shelf.files, id: \.self) { url in
                            cell(url)
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 4)
                }
                HStack {
                    Text(shelf.files.count == 1 ? "1 item" : "\(shelf.files.count) items")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    if !shelf.dragStatus.isEmpty {
                        Text(shelf.dragStatus)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    PillButton(title: "Clear", symbol: "xmark") { shelf.clear() }
                }
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .foregroundStyle(shelf.dropHover ? Color.accentColor : Color.primary.opacity(0.2))
        )
        .onDrop(of: [.fileURL], isTargeted: $shelf.dropHover) { providers in
            ShelfStore.loadFiles(providers) { shelf.add($0) }
            SoundEffects.shared.play(.drop)
            return true
        }
    }

    private func cell(_ url: URL) -> some View {
        VStack(spacing: 3) {
            Image(nsImage: shelf.image(for: url))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 46, height: 46)
            Text(url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 68)
        }
        .frame(width: 70, height: 76)
        // Same drag, open and right-click code as RoomPanel's shelf.
        .contentShape(Rectangle())
        // Double-click to open. Done "alongside" the drag so a drag starts the moment
        // you move, instead of first waiting to see if it's a double-click.
        .simultaneousGesture(TapGesture(count: 2).onEnded { NSWorkspace.shared.open(url) })
        .onDrag {
            // hand over the real file (not a copy of its data), so it keeps its name
            let p = NSItemProvider(object: url as NSURL)
            p.suggestedName = url.lastPathComponent
            return p
        }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Remove from Drop Box") { withAnimation { shelf.remove(url) } }
        }
        .help(url.path)
    }
}

/// A small count on Finder's icon while the Drop Box holds files. Click it to open the Drop Box.
struct ShelfBadge: View {
    @ObservedObject var shelf: ShelfStore
    let size: CGFloat
    let open: () -> Void

    var body: some View {
        if !shelf.files.isEmpty {
            HStack(spacing: 2) {
                Image(systemName: "tray.full.fill")
                Text("\(shelf.files.count)")
            }
            .font(.system(size: max(8, size * 0.17), weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.4), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .contentShape(Capsule())
            .onTapGesture { open() }
            .help("Open the Drop Box")
            .transition(.scale.combined(with: .opacity))
        }
    }
}

/// Lets you drag a Drop Box file out into any app or folder, click it to open it,
/// or right-click it for more.
struct FileDragSource: NSViewRepresentable {
    let url: URL
    let image: NSImage
    let remove: () -> Void
    let status: (String) -> Void
    /// Called after a successful drop somewhere (true if the file was moved).
    let dropped: (Bool) -> Void

    func makeNSView(context: Context) -> FileDragView { FileDragView() }

    func updateNSView(_ view: FileDragView, context: Context) {
        view.url = url
        view.image = image
        view.remove = remove
        view.status = status
        view.dropped = dropped
    }
}

final class FileDragView: NSView, NSDraggingSource {
    var url: URL?
    var image: NSImage?
    var remove: () -> Void = {}
    var status: (String) -> Void = { _ in }
    var dropped: (Bool) -> Void = { _ in }
    private var downEvent: NSEvent?
    private var dragging = false
    /// Writes the file into wherever you drop it (kept here because the drag only holds it weakly).
    private var writer: ShelfPromiseWriter?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Pressing here must start a drag, never move the popup window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragging = false
        status("Pressed")
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let url, let down = downEvent else { return }
        // (Don't block the drag if MyDock can't see the file: macOS may just be hiding
        // a private folder like Documents from MyDock. Finder can still move it.)
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard dx * dx + dy * dy > 16 else { return }   // moved more than 4 points
        dragging = true
        // The simplest, standard way: the file's own link, like dragging from Finder.
        let plain = URL(fileURLWithPath: url.path).standardizedFileURL
        let item = NSDraggingItem(pasteboardWriter: plain as NSURL)
        NSLog("MyDock Drop Box: dragging %@", plain.path)
        let picture = image ?? NSWorkspace.shared.icon(forFile: url.path)
        let side: CGFloat = 48
        let p = convert(down.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: p.x - side / 2, y: p.y - side / 2, width: side, height: side),
                              contents: picture)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        status("Dragging…")
    }

    override func mouseUp(with event: NSEvent) {
        if !dragging, let url { NSWorkspace.shared.open(url) }
        downEvent = nil
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Outside MyDock: allow anything (copy, move, link…) and let the other app choose.
        context == .outsideApplication ? [.copy, .move, .generic, .link] : [.copy, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        downEvent = nil
        NSLog("MyDock Drop Box: drag ended, operation %lu", operation.rawValue)
        if operation == [] {
            let exists = url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            status(exists ? "Drag cancelled: where you dropped it didn't take it. Try right-click > Move to…"
                          : "Drag cancelled: MyDock can't see this file (moved, or macOS is blocking the folder)")
        } else {
            status("Dropped")
        }
        guard operation != [] else { return }
        let moved = operation.contains(.move)
        DispatchQueue.main.async { [dropped] in dropped(moved) }
    }

    // Right-click menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Open", #selector(openFile)), ("Show in Finder", #selector(revealFile))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for (title, action) in [("Move to…", #selector(moveTo)), ("Copy to…", #selector(copyTo))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let removeItem = NSMenuItem(title: "Remove from Drop Box", action: #selector(removeFile), keyEquivalent: "")
        removeItem.target = self
        menu.addItem(removeItem)
        return menu
    }

    @objc private func openFile() { if let url { NSWorkspace.shared.open(url) } }
    @objc private func revealFile() { if let url { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    @objc private func removeFile() { remove() }
    @objc private func moveTo() { sendTo(move: true) }
    @objc private func copyTo() { sendTo(move: false) }

    /// Asks which folder, then moves or copies the file there.
    private func sendTo(move: Bool) {
        guard let url else { return }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = move ? "Move Here" : "Copy Here"
        panel.message = "Choose where to \(move ? "move" : "copy") “\(url.lastPathComponent)”"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        if folder.resolvingSymlinksInPath().standardizedFileURL
            == url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL {
            status("It's already in \(folder.lastPathComponent)")
            return
        }
        let dest = ShelfPromiseWriter.freeName(url.lastPathComponent, in: folder)
        status("\(move ? "Moving" : "Copying") to \(folder.lastPathComponent)…")
        do {
            try ShelfPromiseWriter.transfer(url, to: dest, move: move)
            status("\(move ? "Moved" : "Copied") to \(folder.lastPathComponent)")
            if move { remove() }
        } catch {
            status("Couldn't \(move ? "move" : "copy"): \(ShelfPromiseWriter.describe(error))")
        }
    }
}

/// Moves a Drop Box file into the place you dropped it.
final class ShelfPromiseWriter: NSObject, NSFilePromiseProviderDelegate {
    let source: URL
    /// (was it moved?, a short note for the Drop Box) — called on the main thread.
    var finished: (Bool, String) -> Void = { _, _ in }
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        return q
    }()

    init(source: URL) { self.source = source }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        source.lastPathComponent
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                             completionHandler: @escaping (Error?) -> Void) {
        let folder = url.deletingLastPathComponent().lastPathComponent
        NSLog("MyDock Drop Box: asked to put %@ at %@", source.path, url.path)
        // Dropped into the folder it's already in: nothing to do.
        let fromFolder = source.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let toFolder = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        if fromFolder == toFolder {
            DispatchQueue.main.async { self.finished(false, "It's already in \(folder)") }
            completionHandler(nil)
            return
        }
        DispatchQueue.main.async { self.finished(false, "Putting it in \(folder)…") }
        do {
            // Move it, like dragging a file between folders in Finder.
            try Self.transfer(source, to: url, move: true)
            DispatchQueue.main.async { self.finished(true, "Moved to \(folder)") }
            completionHandler(nil)
        } catch let moveError {
            do {
                // Couldn't move: copy instead and keep it in the Drop Box.
                try Self.transfer(source, to: url, move: false)
                DispatchQueue.main.async { self.finished(false, "Copied to \(folder)") }
                completionHandler(nil)
            } catch {
                NSLog("MyDock Drop Box: couldn't write %@: %@ / %@", url.path, "\(moveError)", "\(error)")
                let text = Self.describe(moveError)
                DispatchQueue.main.async { self.finished(false, "Couldn't move it: \(text)") }
                completionHandler(error)
            }
        }
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { queue }

    /// Moves or copies a file the careful way: through macOS's file coordinator, so
    /// synced folders (iCloud Desktop & Documents, OneDrive) are told about it properly.
    static func transfer(_ source: URL, to dest: URL, move: Bool) throws {
        var coordinationError: NSError?
        var workError: Error?
        let coordinator = NSFileCoordinator()
        if move {
            coordinator.coordinate(writingItemAt: source, options: .forMoving,
                                   writingItemAt: dest, options: .forReplacing,
                                   error: &coordinationError) { from, to in
                do { try FileManager.default.moveItem(at: from, to: to) } catch { workError = error }
            }
        } else {
            coordinator.coordinate(readingItemAt: source, options: [],
                                   writingItemAt: dest, options: .forReplacing,
                                   error: &coordinationError) { from, to in
                do { try FileManager.default.copyItem(at: from, to: to) } catch { workError = error }
            }
        }
        if let e = coordinationError ?? workError { throw e }
    }

    /// The error in words, plus its code (useful for tracking problems down).
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        var text = ns.localizedDescription
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " (\(under.domain) \(under.code))"
        } else {
            text += " (\(ns.domain) \(ns.code))"
        }
        return text
    }

    /// "Name.mov", or "Name 2.mov" if that's already taken, like Finder.
    static func freeName(_ name: String, in folder: URL) -> URL {
        var dest = folder.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return dest
    }
}

/// A file promise that also carries the file's normal link, so apps that don't
/// understand promises (and Finder, if it prefers) can still take the file.
final class FilePromiseWithURL: NSFilePromiseProvider {
    var fileURL: URL?

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        var types = super.writableTypes(for: pasteboard)
        if fileURL != nil { types.append(.fileURL) }
        return types
    }

    override func writingOptions(forType type: NSPasteboard.PasteboardType,
                                 pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        type == .fileURL ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        if type == .fileURL, let fileURL { return (fileURL as NSURL).pasteboardPropertyList(forType: .fileURL) }
        return super.pasteboardPropertyList(forType: type)
    }
}
