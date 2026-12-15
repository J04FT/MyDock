import AppKit
import SwiftUI

// ======================= What clicking a widget does =======================
// Each widget can open its popup (the normal way), do something straight away
// (like play/pause music), open its app, or do nothing.
// Set it in Settings > Widgets > Customise… > Click. Right-click a widget > Open
// still opens the popup, whatever you pick.

enum WidgetClickAction: String, CaseIterable {
    case popup, playPause, nextSong, startPause, openApp, nothing
}

final class WidgetClicks: ObservableObject {
    static let shared = WidgetClicks()

    /// widget kind -> action. Widgets not listed open their popup.
    @Published private(set) var actions: [String: String] =
        UserDefaults.standard.dictionary(forKey: "widgetClicks") as? [String: String] ?? [:]

    func action(for kind: WidgetKind) -> WidgetClickAction {
        WidgetClickAction(rawValue: actions[kind.rawValue] ?? "") ?? .popup
    }

    func set(_ action: WidgetClickAction, for kind: WidgetKind) {
        actions[kind.rawValue] = action == .popup ? nil : action.rawValue
        UserDefaults.standard.set(actions, forKey: "widgetClicks")
    }

    /// The choices that make sense for each widget.
    static func choices(for kind: WidgetKind) -> [WidgetClickAction] {
        switch kind {
        case .music: return [.popup, .playPause, .nextSong, .openApp, .nothing]
        case .timer: return [.popup, .startPause, .openApp, .nothing]
        case .actions, .clipboard: return [.popup, .nothing]
        default: return [.popup, .openApp, .nothing]
        }
    }

    /// A short name for a choice, for the picker.
    static func title(_ action: WidgetClickAction, _ kind: WidgetKind, _ center: WidgetCenter) -> String {
        switch action {
        case .popup: return "Open popup"
        case .playPause: return "Play/Pause"
        case .nextSong: return "Next song"
        case .startPause: return "Start/Pause"
        case .openApp: return "Open \(appName(kind, center))"
        case .nothing: return "Nothing"
        }
    }

    static func appName(_ kind: WidgetKind, _ center: WidgetCenter) -> String {
        switch kind {
        case .music: return center.music.playerName
        case .timer, .clock: return "Clock"
        case .events, .today: return "Calendar"
        case .weather: return "Weather"
        case .stats: return "Activity Monitor"
        case .battery: return "Battery Settings"
        case .actions, .clipboard: return "app"
        }
    }

    private static func bundleID(_ kind: WidgetKind, _ center: WidgetCenter) -> String? {
        switch kind {
        case .music: return center.music.playerID ?? "com.apple.Music"
        case .timer, .clock: return "com.apple.clock"
        case .events, .today: return "com.apple.iCal"
        case .weather: return "com.apple.weather"
        case .stats: return "com.apple.ActivityMonitor"
        default: return nil
        }
    }

    /// Does the widget's click. Returns false when the popup should open instead.
    func perform(_ kind: WidgetKind, center: WidgetCenter) -> Bool {
        switch action(for: kind) {
        case .popup:
            return false
        case .nothing:
            return true
        case .playPause:
            center.music.playPause()
        case .nextSong:
            center.music.next()
        case .startPause:
            center.timer.toggle()
        case .openApp:
            if kind == .battery, let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                NSWorkspace.shared.open(url)
            } else if let id = Self.bundleID(kind, center),
                      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } else {
                return false
            }
        }
        return true
    }
}

/// Settings > Widgets > Customise… > Click.
struct WidgetClickOption: View {
    let kind: WidgetKind
    @ObservedObject var center: WidgetCenter
    @ObservedObject var clicks = WidgetClicks.shared

    var body: some View {
        let choices = WidgetClicks.choices(for: kind)
        Picker("Click does", selection: Binding(get: { clicks.action(for: kind) },
                                                set: { clicks.set($0, for: kind) })) {
            ForEach(choices, id: \.self) { a in
                Text(WidgetClicks.title(a, kind, center)).tag(a)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
