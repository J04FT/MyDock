import AppKit

/// Drag a file over the dock and the apps that can open it light up (Settings >
/// Features > Drag highlight). It only does anything while you're dragging.
extension AppDelegate {
    func startDragHighlight() {
        var lastChange = -1
        var openers: Set<String> = []
        let check: () -> Void = { [weak self] in
            guard let self, self.ui.dragHighlightOn else { return }
            let board = NSPasteboard(name: .drag)
            if board.changeCount != lastChange {
                // A new drag: work out once which apps can open the file.
                lastChange = board.changeCount
                let urls = board.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
                openers = Set(urls.first.map { NSWorkspace.shared.urlsForApplications(toOpen: $0).map(\.path) } ?? [])
                if urls.isEmpty { openers = [] ; lastChange = -2 }
            }
            let over = !openers.isEmpty && !self.ui.dockHidden && self.panel.frame.contains(NSEvent.mouseLocation)
                && NSEvent.pressedMouseButtons & 1 != 0
            let wanted: Set<String>? = over ? openers : nil
            if self.ui.dragOpeners != wanted { self.ui.dragOpeners = wanted }
            if over { self.watchDragEnd() }
        }
        let clear: () -> Void = { [weak self] in
            if self?.ui.dragOpeners != nil { self?.ui.dragOpeners = nil }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { _ in check() }) {
            dragMonitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDragged, handler: { e in check(); return e }) {
            dragMonitors.append(m)
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { _ in clear() }) {
            dragMonitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp, handler: { e in clear(); return e }) {
            dragMonitors.append(m)
        }
    }

    /// Drops onto other apps don't always tell MyDock the mouse was let go, so while
    /// the dock is lit up, check now and then (only during a drag).
    private func watchDragEnd() {
        guard dragEndTimer == nil else { return }
        dragEndTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if NSEvent.pressedMouseButtons & 1 == 0 || !self.panel.frame.contains(NSEvent.mouseLocation) {
                self.ui.dragOpeners = nil
                t.invalidate()
                self.dragEndTimer = nil
            }
        }
    }
}
