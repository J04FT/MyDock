import Foundation
import AppKit

/// Hides and restores the Apple Dock safely.
/// Nothing here touches system files: it only changes the Dock's own
/// auto-hide settings (the same as running `defaults write com.apple.dock ...`)
/// and remembers what they were before so it can put them back exactly.
final class AppleDockControl {
    private let store = UserDefaults.standard
    private let domain = "com.apple.dock" as CFString

    /// True while the Apple Dock's settings are changed by us and not yet restored.
    var isTakenOver: Bool { store.bool(forKey: "takeoverActive") }

    /// The user's choice from the menu bar: use MyDock instead of the Apple Dock.
    var useMyDock: Bool {
        get { store.bool(forKey: "useMyDock") }
        set { store.set(newValue, forKey: "useMyDock") }
    }

    /// forceLive: used when the Apple Dock showed even though it should be hidden. It writes
    /// the settings again and switches auto-hide on live, without a restart
    /// (a restart would reopen minimised windows).
    func hideAppleDock(forceLive: Bool = false) {
        // Only save the originals the first time, otherwise after a crash we'd
        // "remember" our own changed settings as if they were the user's.
        if !isTakenOver {
            CFPreferencesAppSynchronize(domain)
            let autohide = (CFPreferencesCopyAppValue("autohide" as CFString, domain) as? NSNumber)?.boolValue ?? false
            store.set(autohide, forKey: "savedAutohide")
            if let delay = CFPreferencesCopyAppValue("autohide-delay" as CFString, domain) as? NSNumber {
                store.set(delay.doubleValue, forKey: "savedDelay")
            } else {
                store.removeObject(forKey: "savedDelay")
            }
            if let speed = CFPreferencesCopyAppValue("autohide-time-modifier" as CFString, domain) as? NSNumber {
                store.set(speed.doubleValue, forKey: "savedTimeModifier")
            } else {
                store.removeObject(forKey: "savedTimeModifier")
            }
            store.set(true, forKey: "takeoverActive")
        }
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "true"])
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        // Older versions also made the Dock's slide extremely slow. That made the
        // Apple Dock crawl off screen for ages when switching, and while it crawled
        // it blocked minimising and bringing windows to the front. So put your
        // normal slide speed back.
        if let speed = store.object(forKey: "savedTimeModifier") as? Double {
            run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-time-modifier", "-float", String(speed)])
        } else {
            run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-time-modifier"])
        }

        // Restarting the Apple Dock brings back every minimised window, so avoid it.
        // The long delay above only needs loading into the Dock once (until you
        // log out). If this Dock already has it, just switch auto-hide on live.
        if forceLive {
            // Only ever switch auto-hide ON here. (Version 96 switched it off and back
            // on, and switching it off is exactly what made the Apple Dock pop up.)
            dockPreferences("set autohide to true")
            return
        }
        if let pid = dockPID, store.integer(forKey: "slowDockPID") == Int(pid),
           store.integer(forKey: "slowDockVersion") == Self.settingsVersion,
           dockPreferences("set autohide to true") {
            return
        }
        run("/usr/bin/killall", ["Dock"])
        rememberSlowDock()
    }

    /// Bumped when the settings MyDock loads into the Apple Dock change, so an Apple Dock
    /// that loaded the old ones gets restarted once to pick up the new ones.
    private static let settingsVersion = 2

    /// The running Apple Dock's process number (it changes each time the Dock restarts).
    private var dockPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
    }

    /// Remembers which Dock has the slow auto-hide settings loaded.
    private func rememberSlowDock() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, let pid = self.dockPID else { return }
            self.store.set(Int(pid), forKey: "slowDockPID")
            self.store.set(Self.settingsVersion, forKey: "slowDockVersion")
        }
    }

    /// Changes a Dock setting live through System Events (the same as System Settings
    /// does), without restarting the Dock. Returns false if macOS didn't allow it.
    @discardableResult
    func dockPreferences(_ command: String) -> Bool {
        let source = "tell application \"System Events\" to tell dock preferences to \(command)"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil
    }

    func restoreAppleDock() {
        guard isTakenOver else { return }
        let autohide = store.bool(forKey: "savedAutohide")
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", autohide ? "true" : "false"])
        if let delay = store.object(forKey: "savedDelay") as? Double {
            run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", String(delay)])
        } else {
            run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-delay"])
        }
        if let speed = store.object(forKey: "savedTimeModifier") as? Double {
            run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-time-modifier", "-float", String(speed)])
        } else {
            run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-time-modifier"])
        }
        store.set(false, forKey: "takeoverActive")
        // If you don't use the Apple Dock's own auto-hide, just switch it off live:
        // no restart, so your minimised windows stay put. (The slow settings stay
        // loaded but do nothing while auto-hide is off.)
        if !autohide && dockPreferences("set autohide to false") { return }
        // You do use auto-hide, so the normal speed has to be loaded back in: restart.
        run("/usr/bin/killall", ["Dock"])
        store.removeObject(forKey: "slowDockPID")
    }

    /// Restarts the Apple Dock so it picks up new settings (it comes straight back,
    /// but minimised windows pop back open, so only used when there's no other way).
    func restartDock() {
        run("/usr/bin/killall", ["Dock"])
        if isTakenOver { rememberSlowDock() } else { store.removeObject(forKey: "slowDockPID") }
    }

    @discardableResult
    private func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus
        } catch {
            return -1
        }
    }
}
