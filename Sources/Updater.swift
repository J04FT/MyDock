import AppKit
import SwiftUI

/// The Update MyDock button: rebuilds MyDock from its folder and reopens it, so you
/// don't need Terminal. It runs the same build.sh you'd run by hand.
/// "Checking" compares the code in the folder with the copy of MyDock that's running:
/// if any file in the folder is newer, there's an update waiting to be built.
final class Updater: ObservableObject {
    static let shared = Updater()
    private let store = UserDefaults.standard

    enum Status: Equatable {
        case unknown, upToDate, ready, building, failed(String), noFolder
    }
    @Published var status: Status = .unknown
    @Published var lastChecked: Date?
    private var process: Process?

    /// Where the build log goes (handy if something goes wrong).
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MyDock-update.log")

    /// The MyDock folder (with build.sh in it). build.sh notes where it is each time it runs.
    var folder: URL? {
        let fm = FileManager.default
        // build.sh saves its own folder here each time it runs, wherever you keep it.
        guard let path = store.string(forKey: "sourceFolder"),
              fm.fileExists(atPath: (path as NSString).appendingPathComponent("build.sh")) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    var folderName: String { folder.map { $0.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") } ?? "Not found" }

    /// Where downloaded copies get new versions
    static let releasesURL = URL(string: "https://github.com/J04FT/MyDock/releases/latest")!

    /// Lets you point MyDock at its folder, if it can't find it.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Where is your MyDock folder?"
        panel.message = "Pick the folder that has build.sh in it."
        panel.prompt = "Use Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.set(url.path, forKey: "sourceFolder")
        check()
    }

    /// When the running copy of MyDock was built. Read once, when MyDock opens: if a new
    /// copy is put on disk but this old one is still running, it still counts as out of date.
    private let builtDate: Date = {
        let url = Bundle.main.executableURL ?? Bundle.main.bundleURL
        let v = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return v?.contentModificationDate ?? .distantPast
    }()

    /// The newest change to MyDock's code in the folder.
    private func newestChange(in folder: URL) -> Date {
        let fm = FileManager.default
        var newest = Date.distantPast
        var files = ["build.sh", "Info.plist", "AppIcon.icns"].map { folder.appendingPathComponent($0) }
        let sources = folder.appendingPathComponent("Sources")
        if let list = try? fm.contentsOfDirectory(at: sources, includingPropertiesForKeys: [.contentModificationDateKey]) {
            files += list.filter { $0.pathExtension == "swift" }
        }
        for url in files {
            if let d = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, d > newest {
                newest = d
            }
        }
        return newest
    }

    /// Looks for an update. Returns true if one is waiting.
    @discardableResult
    func check() -> Bool {
        if status == .building { return false }
        lastChecked = Date()
        guard let folder else { status = .noFolder; return false }
        let ready = newestChange(in: folder) > builtDate.addingTimeInterval(2)
        status = ready ? .ready : .upToDate
        return ready
    }

    /// Builds the new version. When it's done, build.sh closes this copy and opens the new one.
    func update() {
        guard status != .building else { return }
        guard let folder else { status = .noFolder; return }
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: Self.logURL.path, contents: nil)
        guard let log = FileHandle(forWritingAtPath: Self.logURL.path) else {
            status = .failed("Couldn't write the update log.")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [folder.appendingPathComponent("build.sh").path]
        p.currentDirectoryURL = folder
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
        // Tells build.sh to just install the new copy; MyDock reopens itself below.
        env["MYDOCK_UPDATER"] = "1"
        p.environment = env
        p.standardOutput = log
        p.standardError = log
        p.terminationHandler = { [weak self] proc in
            // Only reached if the build stopped before swapping MyDock over (a mistake in
            // the code, or Swift missing). The working copy keeps running.
            let code = proc.terminationStatus
            DispatchQueue.main.async {
                try? log.close()
                guard let self else { return }
                self.store.removeObject(forKey: "updatingFromVersion")
                if code == 0 {
                    // The new copy is in place: reopen as it. (The note above stays, so
                    // the new copy can say "Updated".)
                    self.store.set(AppDelegate.version, forKey: "updatingFromVersion")
                    self.store.synchronize()
                    if let app = NSApp.delegate as? AppDelegate {
                        app.restartMyDock()
                    } else {
                        self.status = .upToDate
                    }
                } else {
                    let why = Self.lastLines()
                    self.status = .failed(why)
                    // Say so, wherever the update was started from.
                    let alert = NSAlert()
                    alert.messageText = "The update didn't work"
                    alert.informativeText = why + "\n\nMyDock is still running the version you had. The full details are in Library/Logs/MyDock-update.log."
                    alert.alertStyle = .warning
                    _ = Self.run(alert)
                }
                self.process = nil
            }
        }
        // Noted so the new copy can say "Updated" when it opens.
        store.set(AppDelegate.version, forKey: "updatingFromVersion")
        do {
            try p.run()
            process = p
            status = .building
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// The end of the build log, to show what went wrong.
    static func lastLines() -> String {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return "Something went wrong." }
        let lines = text.split(separator: "\n").suffix(4).joined(separator: "\n")
        return lines.isEmpty ? "Something went wrong." : lines
    }

    // MARK: From the menu bar

    /// Shows an alert in front of everything (MyDock lives in the menu bar, so its
    /// alerts could otherwise open behind other windows and look like nothing happened).
    @discardableResult
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .floating
        return alert.runModal()
    }

    /// Called when MyDock opens: if it was just updated, say so.
    func announceIfUpdated() {
        guard let old = store.object(forKey: "updatingFromVersion") as? Int else { return }
        store.removeObject(forKey: "updatingFromVersion")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            let alert = NSAlert()
            let now = AppDelegate.version
            alert.messageText = now == old ? "MyDock was rebuilt" : "MyDock updated"
            alert.informativeText = now == old ? "You're on version \(AppDelegate.versionText)."
                : "You're now on version \(AppDelegate.versionText) (you had build \(old)). Everything new is listed in Settings > General."
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "See What's New")
            if Self.run(alert) == .alertSecondButtonReturn {
                (NSApp.delegate as? AppDelegate)?.ui.openSettingsPage(.general)
            }
        }
    }

    /// Check for Updates… in the menu bar menu: looks, then asks before building.
    func checkFromMenu() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        if status == .building {
            alert.messageText = "MyDock is updating"
            alert.informativeText = "It will close and open again by itself in a minute or so."
            Self.run(alert)
            return
        }
        let ready = check()
        if status == .noFolder {
            // Downloaded from GitHub Releases (no code folder on this Mac): new versions come from Releases
            alert.messageText = "Get the newest MyDock"
            alert.informativeText = "You're on version \(AppDelegate.versionText). New versions are on MyDock's GitHub page.\n\nBuilt MyDock yourself from its code? Choose your MyDock folder instead."
            alert.addButton(withTitle: "Open GitHub")
            alert.addButton(withTitle: "Choose Folder…")
            alert.addButton(withTitle: "Cancel")
            let answer = Self.run(alert)
            if answer == .alertFirstButtonReturn { NSWorkspace.shared.open(Updater.releasesURL) }
            else if answer == .alertSecondButtonReturn { chooseFolder() }
            return
        }
        if ready {
            alert.messageText = "An update is ready"
            alert.informativeText = "MyDock will build the new version, then close and open again by itself. This takes about a minute."
            alert.addButton(withTitle: "Update Now")
            alert.addButton(withTitle: "Later")
        } else {
            alert.messageText = "MyDock is up to date"
            alert.informativeText = "You have version \(AppDelegate.versionText). You can still rebuild it if you like."
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Rebuild Anyway")
        }
        let answer = Self.run(alert)
        if (ready && answer == .alertFirstButtonReturn) || (!ready && answer == .alertSecondButtonReturn) {
            update()
        }
    }
}

/// Settings > General > Updates.
struct UpdateSettings: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        if updater.folder == nil {
            downloaded
        } else {
            built
        }
    }

    /// Downloaded from GitHub Releases: there's no code folder on this Mac, so new versions come from Releases.
    private var downloaded: some View {
        Section {
            LabeledContent("Version", value: AppDelegate.versionText)
            HStack {
                Text("New versions are on MyDock's GitHub page.").foregroundStyle(.secondary)
                Spacer()
                Button("Get the Newest Version") { NSWorkspace.shared.open(Updater.releasesURL) }
            }
        } header: {
            Text("Updates")
        } footer: {
            HStack(spacing: 4) {
                Text("Built MyDock yourself from its code?").foregroundStyle(.secondary)
                Button("Find Your MyDock Folder…") { updater.chooseFolder() }.buttonStyle(.link)
            }
        }
    }

    /// Built from the code (build.sh remembers its folder): updates in one click.
    private var built: some View {
        Section {
            LabeledContent("Version", value: AppDelegate.versionText)
            LabeledContent("MyDock folder") {
                HStack(spacing: 8) {
                    Text(updater.folderName).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Button("Change…") { updater.chooseFolder() }
                }
            }
            HStack(spacing: 10) {
                statusView
                Spacer()
                switch updater.status {
                case .ready:
                    Button("Update Now") { updater.update() }.buttonStyle(.borderedProminent)
                case .building:
                    ProgressView().controlSize(.small)
                default:
                    Button("Check for Updates") { updater.check() }
                    if updater.status == .upToDate {
                        Button("Rebuild Anyway") { updater.update() }
                    }
                }
            }
        } header: {
            Text("Updates")
        } footer: {
            Text("When new MyDock code arrives in your MyDock folder, Update Now builds it and reopens MyDock. No Terminal needed. If it goes wrong, the details are in Library/Logs/MyDock-update.log.")
                .foregroundStyle(.secondary)
        }
        .onAppear { updater.check() }
    }

    @ViewBuilder
    private var statusView: some View {
        switch updater.status {
        case .unknown:
            Text("Not checked yet").foregroundStyle(.secondary)
        case .upToDate:
            Label("Up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .ready:
            Label("An update is ready", systemImage: "arrow.down.circle.fill").foregroundStyle(.blue)
        case .building:
            Text("Building the new version… MyDock will reopen by itself.").foregroundStyle(.secondary)
        case .failed(let why):
            VStack(alignment: .leading, spacing: 2) {
                Label("The update didn't work", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(why).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(4)
            }
        case .noFolder:
            Label("Couldn't find the MyDock folder", systemImage: "questionmark.folder").foregroundStyle(.orange)
        }
    }
}
