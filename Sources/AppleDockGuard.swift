import AppKit

/// Keeps the Apple Dock away in full-screen apps.
///
/// MyDock hides the Apple Dock by making it wait 1000 seconds before showing. That works
/// on the normal desktop, but in full-screen apps macOS ignores the wait: the Apple Dock
/// comes up as soon as the pointer presses against the screen edge. (We checked: the
/// settings were all correct while it still popped up in Roblox.)
///
/// So MyDock stops the pointer from touching the very last row of pixels on the Apple
/// Dock's edge (except in the corners, so Hot Corners still work). If it gets there, it's
/// moved back by 2 points, which you won't notice, and the Apple Dock never gets its
/// "push". MyDock's own dock still opens, because it only needs the pointer within
/// 3 points of the edge. This happens everywhere, not just in full screen: on the normal
/// desktop the Apple Dock is hidden anyway, so nothing changes there.
///
/// It only runs when the mouse moves.
/// Switch it off in Settings > Features > Hide Apple Dock in full screen.
final class AppleDockGuard {
    static let shared = AppleDockGuard()
    weak var app: AppDelegate?

    private var monitor: Any?
    private var localMonitor: Any?
    /// Which edge the Apple Dock lives on ("bottom", "left" or "right"), read when starting.
    private var edge = "bottom"
    private var lastLog = Date.distantPast

    /// Watches while "Use MyDock" is on and the setting is on; stops otherwise.
    func setEnabled(_ on: Bool) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        monitor = nil
        localMonitor = nil
        guard on else { return }
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        edge = CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String ?? "bottom"
        log("Started: keeping the pointer off the Apple Dock's \(edge) edge.")
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.mouseMoved()
        }
        // Moves over MyDock's own windows only reach this one.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.mouseMoved()
            return event
        }
    }

    private func mouseMoved() {
        guard let app, app.appleDock.useMyDock else { return }
        let p = NSEvent.mouseLocation
        guard let f = NSScreen.screens.map(\.frame).first(where: { $0.insetBy(dx: -1, dy: -1).contains(p) }) else { return }
        // Leave the corners alone, so Hot Corners still work.
        let corner: CGFloat = 12
        switch edge {
        case "left", "right": if p.y < f.minY + corner || p.y > f.maxY - corner { return }
        default: if p.x < f.minX + corner || p.x > f.maxX - corner { return }
        }
        var target = p
        switch edge {
        case "left": if p.x < f.minX + 1.5 { target.x = f.minX + 3 }
        case "right": if p.x > f.maxX - 2 { target.x = f.maxX - 3 }
        default: if p.y < f.minY + 1.5 { target.y = f.minY + 3 }
        }
        guard target != p else { return }
        // Window-server coordinates count down from the top of the main screen.
        let mainHeight = NSScreen.screens.first?.frame.height ?? f.height
        CGWarpMouseCursorPosition(CGPoint(x: target.x, y: mainHeight - target.y))
        // Without this, macOS freezes the pointer for a moment after moving it.
        CGAssociateMouseAndMouseCursorPosition(1)
        if Date().timeIntervalSince(lastLog) > 60 {
            lastLog = Date()
            log("Kept the pointer off the Apple Dock's edge.")
        }
    }

    private func log(_ text: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MyDock.log")
        let line = "\(ISO8601DateFormatter().string(from: Date()))  \(text)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
            try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
