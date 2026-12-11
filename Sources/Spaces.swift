import AppKit
import SwiftUI

/// The id of the desktop (Space) you're on. macOS has no public way to ask, so this
/// uses the same private call window managers use. It only reads a number.
@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSGetActiveSpace") private func CGSGetActiveSpace(_ connection: Int32) -> Int

/// A different dock for each desktop: the apps you keep, remove and the order they're
/// in are remembered per desktop (Settings > Features > Dock per desktop).
extension AppDelegate {
    private static let perSpaceKeys = ["myDockKept", "myDockRemoved", "myDockKeptOthers",
                                       "myDockRemovedOthers", "dockItemOrder"]

    static func currentSpaceID() -> String { String(CGSGetActiveSpace(CGSMainConnectionID())) }

    func startPerSpaceDocks() {
        currentSpace = Self.currentSpaceID()
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.spaceChanged()
        }
    }

    private func spaceChanged() {
        let new = Self.currentSpaceID()
        guard new != currentSpace else { return }
        let old = currentSpace
        currentSpace = new
        guard ui.perSpaceOn else { return }
        let d = UserDefaults.standard
        var all = d.dictionary(forKey: "spaceDocks") as? [String: [String: Any]] ?? [:]
        // Remember this desktop's dock...
        var saved: [String: Any] = [:]
        for key in Self.perSpaceKeys { if let v = d.object(forKey: key) { saved[key] = v } }
        all[old] = saved
        d.set(all, forKey: "spaceDocks")
        // ...and bring back the new desktop's (a desktop you haven't set up yet starts
        // as a copy of the one you came from).
        guard let next = all[new] else { return }
        for key in Self.perSpaceKeys {
            if let v = next[key] { d.set(v, forKey: key) } else { d.removeObject(forKey: key) }
        }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            widgets.itemOrder = d.stringArray(forKey: "dockItemOrder") ?? []
            model.reload()
        }
    }
}
