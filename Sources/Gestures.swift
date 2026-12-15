import AppKit

/// Clicks & gestures (Settings > Features):
///  - Scroll on icons: scroll up on an open app to bring all its windows forward,
///    scroll down to hide it.
///  - Middle-click to quit: click an app with the scroll wheel to quit it.
/// Both only listen to the mouse while it's over MyDock's own dock, so they cost nothing otherwise.
final class GestureMonitors {
    static let shared = GestureMonitors()
    var scroll: Any?
    var middle: Any?
    /// When the last scroll did something, so one swipe only does one thing.
    var lastScroll = Date.distantPast
    /// Scroll distance gathered in the current swipe, and whether it has already acted.
    var acc: CGFloat = 0
    var fired = false
    /// When any gesture last touched the dock (it keeps the dock showing for a moment).
    var lastAction = Date.distantPast
}

extension AppDelegate {
    func startGestures() {
        let g = GestureMonitors.shared
        g.scroll = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            guard let self, self.ui.scrollGesturesOn, event.window === self.panel,
                  let item = self.appItem(at: event), let bid = item.bundleID,
                  let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first else {
                GestureMonitors.shared.acc = 0
                return event
            }
            // Ignore the trackpad's coasting after the fingers lift, so one swipe = one action.
            if event.momentumPhase != [] { return nil }
            // A new swipe starts: forget the old one and allow a new action.
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                g.acc = 0
                g.fired = false
            }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                g.acc = 0
                g.fired = false
                return nil
            }
            guard !g.fired else { return nil }
            // "Up" means the fingers or wheel moving up, whichever way natural scrolling is set.
            let dy = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
            g.acc += dy
            // A mouse wheel has no phases, so also limit it with a short cooldown.
            let isWheel = event.phase == [] && event.momentumPhase == []
            if isWheel && Date().timeIntervalSince(g.lastScroll) < 0.4 { g.acc = 0; return nil }
            guard abs(g.acc) > (event.hasPreciseScrollingDeltas ? 12 : 1) else { return nil }
            let up = g.acc > 0
            g.acc = 0
            g.fired = !isWheel
            g.lastScroll = Date()
            g.lastAction = Date()
            if up {
                app.unhide()
                NSApp.yieldActivation(to: app)
                app.activate(options: [.activateAllWindows])
            } else {
                app.hide()
            }
            return nil
        }
        g.middle = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown]) { [weak self] event in
            guard let self, self.ui.middleQuitOn, event.buttonNumber == 2, event.window === self.panel,
                  let item = self.appItem(at: event), item.bundleID != "com.apple.finder" else { return event }
            GestureMonitors.shared.lastAction = Date()
            self.model.quit(item)
            return nil
        }
    }
}
