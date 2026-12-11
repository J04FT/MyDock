import AppKit
import UniformTypeIdentifiers

/// Backup and restore: saves your whole MyDock setup (looks, apps, collections,
/// widgets, presets...) to one file, and loads it back, on this Mac or another one.
extension AppDelegate {
    /// Things that describe this Mac right now, not your setup, so they're never
    /// saved or loaded (loading them could leave the Apple Dock hidden).
    private static let notBackedUp: Set<String> = [
        "takeoverActive", "savedAutohide", "savedDelay", "savedTimeModifier",
        "slowDockPID", "slowDockVersion", "keepDockHiddenOnQuit", "useMyDock", "sourceFolder",
    ]

    private static func backupKeys(_ all: [String: Any]) -> [String: Any] {
        all.filter { key, _ in
            !notBackedUp.contains(key) && !key.hasPrefix("NS") && !key.hasPrefix("Apple")
                && !key.hasPrefix("com.apple") && !key.hasPrefix("MyDockSettings")
        }
    }

    func exportBackup() {
        let panel = NSSavePanel()
        panel.title = "Back Up MyDock"
        panel.nameFieldStringValue = "MyDock Backup \(Date().formatted(.dateTime.day().month(.abbreviated).year())).mydock"
        panel.allowedContentTypes = [UTType(filenameExtension: "mydock") ?? .propertyList]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let domain = Bundle.main.bundleIdentifier ?? "com.j04ft.mydock"
        model.saveCollections()
        var values = Self.backupKeys(UserDefaults.standard.persistentDomain(forName: domain) ?? [:])
        values["mydockBackupVersion"] = AppDelegate.version
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            try data.write(to: url)
        } catch {
            showAlert("Couldn't save the backup", error.localizedDescription)
        }
    }

    func importBackup() {
        let panel = NSOpenPanel()
        panel.title = "Restore a MyDock Backup"
        panel.allowedContentTypes = [UTType(filenameExtension: "mydock") ?? .propertyList, .propertyList]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              values["mydockBackupVersion"] != nil else {
            showAlert("That isn't a MyDock backup", "Choose a file made with Back Up MyDock.")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Restore this backup?"
        alert.informativeText = "Your current MyDock setup will be replaced by the one in the backup, and MyDock will restart."
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let d = UserDefaults.standard
        let domain = Bundle.main.bundleIdentifier ?? "com.j04ft.mydock"
        // Clear the current setup (but keep how the Apple Dock is being hidden), then load the backup.
        for key in Self.backupKeys(d.persistentDomain(forName: domain) ?? [:]).keys { d.removeObject(forKey: key) }
        for (key, value) in Self.backupKeys(values) where key != "mydockBackupVersion" { d.set(value, forKey: key) }
        d.synchronize()
        restartMyDock()
    }

    /// Opens a fresh copy of MyDock and closes this one, leaving the Apple Dock hidden
    /// in between (so it isn't restarted and your minimised windows stay put).
    func restartMyDock() {
        // build.sh records where it installed the new copy; reopen that one (it may have
        // moved from ~/Applications to /Applications).
        var path = Bundle.main.bundlePath
        if let saved = UserDefaults.standard.string(forKey: "installedAppPath"),
           FileManager.default.fileExists(atPath: saved) { path = saved }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? p.run()
        exit(0)
    }

    private func showAlert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
