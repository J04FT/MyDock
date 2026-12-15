import AppKit
import SwiftUI
import EventKit
import IOKit.ps

/// How widgets are coloured.
enum WidgetTheme: String, CaseIterable {
    case auto, dark, light, colorful
    var title: String {
        switch self {
        case .auto: return "Auto"
        case .dark: return "Dark"
        case .light: return "Light"
        case .colorful: return "Colourful"
        }
    }
    /// Light or dark text and cards for this theme.
    func scheme(system: ColorScheme) -> ColorScheme {
        switch self {
        case .auto: return system
        case .dark, .colorful: return .dark
        case .light: return .light
        }
    }
}

private struct WidgetThemeKey: EnvironmentKey {
    static let defaultValue: WidgetTheme = .colorful
}

/// False while the dock is tucked away, so widgets can stop any animation.
private struct DockShowingKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var widgetTheme: WidgetTheme {
        get { self[WidgetThemeKey.self] }
        set { self[WidgetThemeKey.self] = newValue }
    }
    var dockShowing: Bool {
        get { self[DockShowingKey.self] }
        set { self[DockShowingKey.self] = newValue }
    }
}

/// Live widgets that sit in the dock next to your apps.
enum WidgetKind: String, CaseIterable, Codable {
    case music, timer, events, weather, stats, clock, battery, today, actions, clipboard

    var title: String {
        switch self {
        case .music: return "Now Playing"
        case .timer: return "Timer"
        case .events: return "Up Next"
        case .weather: return "Weather"
        case .stats: return "System"
        case .clock: return "Clock"
        case .battery: return "Battery"
        case .today: return "Today"
        case .actions: return "Quick Actions"
        case .clipboard: return "Clipboard"
        }
    }
    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .timer: return "timer"
        case .events: return "calendar.badge.clock"
        case .weather: return "cloud.sun"
        case .stats: return "cpu"
        case .clock: return "clock"
        case .battery: return "battery.75percent"
        case .today: return "sun.max"
        case .actions: return "bolt.fill"
        case .clipboard: return "doc.on.clipboard"
        }
    }
    var detail: String {
        switch self {
        case .music: return "What's playing in Spotify or Music, with play, pause and skip."
        case .timer: return "A countdown timer and a stopwatch."
        case .events: return "Your next events from the Calendar app (including Google calendars added there)."
        case .weather: return "Current weather and the next few days for your town."
        case .stats: return "Processor, memory, disk and battery at a glance."
        case .clock: return "A clock face, with the time around the world in its popup."
        case .battery: return "Battery level and time left, updated the moment it changes."
        case .today: return "Today's date like the Calendar icon, with this month in its popup."
        case .actions: return "One-click dark mode, mute, lock screen, screenshot and screen sleep."
        case .clipboard: return "The last things you copied. Click one to paste it again."
        }
    }
    var dockID: String { "widget-\(rawValue)" }

    /// How many icons wide the wide version is.
    var wideFactor: CGFloat {
        switch self {
        case .music: return 3.4
        case .events: return 3.8
        case .timer: return 2.2
        case .weather: return 2.9
        case .stats: return 2.8
        case .clock: return 2.6
        case .battery: return 2.4
        case .today: return 2.8
        case .actions: return 3.0
        case .clipboard: return 3.2
        }
    }

    init?(dockID: String) {
        guard dockID.hasPrefix("widget-") else { return nil }
        self.init(rawValue: String(dockID.dropFirst("widget-".count)))
    }
}

/// Keeps track of which widgets are in the dock and runs them.
final class WidgetCenter: ObservableObject {
    @Published var enabled: [WidgetKind] {
        didSet {
            UserDefaults.standard.set(enabled.map(\.rawValue), forKey: "widgets")
            startEnabled()
        }
    }

    @Published var theme: WidgetTheme =
        WidgetTheme(rawValue: UserDefaults.standard.string(forKey: "widgetTheme") ?? "") ?? .colorful {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "widgetTheme") }
    }

    @Published var wide: Set<WidgetKind> {
        didSet { UserDefaults.standard.set(wide.map(\.rawValue), forKey: "wideWidgets") }
    }

    let music = MusicWidget()
    let timer = TimerWidget()
    let events = EventsWidget()
    let weather = WeatherWidget()
    let stats = StatsWidget()
    let clock = ClockWidget()
    let battery = BatteryWidget()
    let today = TodayWidget()
    let actions = ActionsWidget()
    let clipboard = ClipboardWidget()
    /// The Drop Box that opens above Finder.
    let shelf = ShelfStore()

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: "widgets") ?? []
        enabled = saved.compactMap(WidgetKind.init(rawValue:))
        wide = Set((UserDefaults.standard.stringArray(forKey: "wideWidgets") ?? []).compactMap(WidgetKind.init(rawValue:)))
        anchors = UserDefaults.standard.dictionary(forKey: "widgetAnchors") as? [String: String] ?? [:]
        itemOrder = UserDefaults.standard.stringArray(forKey: "dockItemOrder") ?? []
        dividers = UserDefaults.standard.stringArray(forKey: "dockDividers") ?? []
        floatOrder = UserDefaults.standard.stringArray(forKey: "dockFloatOrder") ?? []
    }

    /// Dividers you've added to the dock (each one is a thin line, like the native separator).
    @Published var dividers: [String] {
        didSet { UserDefaults.standard.set(dividers, forKey: "dockDividers") }
    }
    /// The left-to-right order of widgets and dividers, so ones next to the same app keep their order.
    @Published var floatOrder: [String] {
        didSet { UserDefaults.standard.set(floatOrder, forKey: "dockFloatOrder") }
    }

    static func isDivider(_ id: String) -> Bool { id.hasPrefix("divider-") }

    func dividerItem(_ id: String) -> DockItem {
        DockItem(id: id, url: URL(fileURLWithPath: "/"), name: "Divider", bundleID: nil, kind: .divider)
    }

    /// A fresh id for a new divider (the dock adds it with applyLayout).
    static func newDividerID() -> String { "divider-" + String(UUID().uuidString.prefix(8)) }

    func removeDivider(_ id: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dividers.removeAll { $0 == id } }
        anchors[id] = nil
        floatOrder.removeAll { $0 == id }
    }

    /// Widgets and dividers, in the order they were last placed.
    private var floaters: [(key: String, item: DockItem)] {
        let all = enabled.map { (key: $0.rawValue, item: item($0)) } + dividers.map { (key: $0, item: dividerItem($0)) }
        var rank: [String: Int] = [:]
        for (i, id) in floatOrder.enumerated() where rank[id] == nil { rank[id] = i }
        return all.enumerated()
            .sorted { (rank[$0.element.item.id] ?? 10_000 + $0.offset) < (rank[$1.element.item.id] ?? 10_000 + $1.offset) }
            .map(\.element)
    }

    /// The order you dragged your apps and collections into (MyDock only; the Apple
    /// Dock keeps its own order, so it never needs restarting).
    @Published var itemOrder: [String] {
        didSet { UserDefaults.standard.set(itemOrder, forKey: "dockItemOrder") }
    }

    /// Puts apps you've moved in your order. Apps you've never moved (like newly
    /// added ones) stay where the Apple Dock has them.
    private func ordered(_ items: [DockItem]) -> [DockItem] {
        guard !itemOrder.isEmpty else { return items }
        var rank: [String: Int] = [:]
        for (i, id) in itemOrder.enumerated() where rank[id] == nil { rank[id] = i }
        let known = items.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
        var next = known.makeIterator()
        return items.map { rank[$0.id] != nil ? (next.next() ?? $0) : $0 }
    }

    /// Where each widget sits: the id of the dock item just before it ("" = very start).
    /// Widgets with no saved place go at the end of your apps.
    @Published var anchors: [String: String] {
        didSet { UserDefaults.standard.set(anchors, forKey: "widgetAnchors") }
    }

    /// Mixes the widgets in among the apps, each after the item it was dropped next to.
    func arrange(_ apps: [DockItem]) -> [DockItem] {
        var list = ordered(apps)
        var leftovers: [DockItem] = []
        for (key, item) in floaters {
            guard let anchor = anchors[key] else { leftovers.append(item); continue }
            var index: Int
            if anchor.isEmpty {
                index = 0
            } else if let i = list.firstIndex(where: { $0.id == anchor }) {
                index = i + 1
            } else {
                leftovers.append(item)
                continue
            }
            // Keep widgets dropped next to the same app in the order they were placed.
            while index < list.count, list[index].kind == .widget || list[index].kind == .divider { index += 1 }
            list.insert(item, at: index)
        }
        return list + leftovers
    }

    /// Saves a new arrangement after a widget is dragged (ids in dock order).
    func applyLayout(_ ids: [String]) {
        var newAnchors: [String: String] = [:]
        var order: [WidgetKind] = []
        var newDividers: [String] = []
        var lastApp = ""
        for id in ids {
            if let kind = WidgetKind(dockID: id) {
                newAnchors[kind.rawValue] = lastApp
                order.append(kind)
            } else if Self.isDivider(id) {
                newAnchors[id] = lastApp
                newDividers.append(id)
            } else {
                lastApp = id
            }
        }
        anchors = newAnchors
        enabled = order + enabled.filter { !order.contains($0) }
        if newDividers != dividers { dividers = newDividers + dividers.filter { !newDividers.contains($0) } }
        floatOrder = ids.filter { WidgetKind(dockID: $0) != nil || Self.isDivider($0) }
        let items = ids.filter { WidgetKind(dockID: $0) == nil && !Self.isDivider($0) }
        if items != itemOrder { itemOrder = items }
    }

    func item(_ kind: WidgetKind) -> DockItem {
        DockItem(id: kind.dockID, url: URL(fileURLWithPath: "/"), name: kind.title, bundleID: nil, kind: .widget)
    }

    /// Wide widgets only fit a bottom dock; on a side dock they show small.
    func isWide(_ kind: WidgetKind) -> Bool { DockUIState.positionNow == .bottom && wide.contains(kind) }

    func setWide(_ kind: WidgetKind, _ on: Bool) {
        if on { wide.insert(kind) } else { wide.remove(kind) }
    }




    func isOn(_ kind: WidgetKind) -> Bool { enabled.contains(kind) }

    func set(_ kind: WidgetKind, on: Bool) {
        if on, !enabled.contains(kind) {
            enabled.append(kind)
        } else if !on {
            enabled.removeAll { $0 == kind }
        }
    }

    /// Only widgets that are in the dock do any work.
    /// The island popups (Island.swift) also need music and battery news.
    var islandNeedsData = false { didSet { startEnabled() } }

    func startEnabled() {
        if isOn(.music) || islandNeedsData { music.start() } else { music.stop() }
        if isOn(.events) { events.start() } else { events.stop() }
        if isOn(.weather) { weather.start() } else { weather.stop() }
        if isOn(.stats) { stats.start() } else { stats.stop() }
        if isOn(.clock) { clock.start() } else { clock.stop() }
        if isOn(.battery) || islandNeedsData { battery.start() } else { battery.stop() }
        if isOn(.today) { today.start() } else { today.stop() }
        if isOn(.clipboard) { clipboard.start() } else { clipboard.stop() }
    }
}

// MARK: - Now Playing

final class MusicWidget: ObservableObject {
    /// The play/pause/skip button under the pointer, for its hover highlight.
    @Published var hoveredButton: String? = nil
    /// How wide the song title is in full (for each text size it's shown at), so the
    /// wide widget knows whether it has to scroll it.
    @Published var titleWidths: [Int: CGFloat] = [:]

    @Published var title = ""
    @Published var artist = ""
    @Published var isPlaying = false
    @Published var artwork: NSImage? = nil {
        didSet { artColor = artwork.flatMap(Self.averageColor) }
    }
    /// The cover art's main colour, for the wide widget's background.
    @Published var artColor: NSColor? = nil
    @Published var playerID: String? = nil
    /// How far into the song (seconds), when that was read, and how long the song is.
    @Published var position: Double = 0
    @Published var positionStamp = Date()
    @Published var duration: Double = 0

    /// Where the song is right now (counts on between checks while it plays).
    func currentPosition(at now: Date = Date()) -> Double {
        let p = isPlaying ? position + now.timeIntervalSince(positionStamp) : position
        return duration > 0 ? min(max(0, p), duration) : max(0, p)
    }

    /// Jumps to a point in the song (0...1 of the way through).
    func seek(to fraction: Double) {
        guard duration > 0 else { return }
        let target = duration * min(max(0, fraction), 1)
        position = target
        positionStamp = Date()
        send("set player position to \(Int(target))")
    }

    private static func averageColor(_ image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                       blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }

    var playerName: String { playerID == "com.spotify.client" ? "Spotify" : "Music" }
    var hasTrack: Bool { !title.isEmpty }

    private var poller: Timer?
    private let queue = DispatchQueue(label: "MyDock.music")
    private var lastArtworkKey = ""
    private static let players = ["com.spotify.client", "com.apple.Music"]

    private var observers: [NSObjectProtocol] = []

    func start() {
        guard poller == nil else { return }
        poll()
        // Spotify and Music announce every change (play, pause, new song), so
        // just listen for that instead of asking every couple of seconds.
        let center = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] n in
                // "Stopped" is also what a player says while it quits. Asking a quitting app anything
                // makes macOS open it again, so leave it alone for a few seconds.
                if (n.userInfo?["Player State"] as? String) == "Stopped" {
                    let id = name.hasPrefix("com.spotify") ? "com.spotify.client" : "com.apple.Music"
                    Self.quietUntil[id] = Date().addingTimeInterval(4)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { self?.poll() }
                    return
                }
                self?.poll()
            })
        }
        // Players opening or quitting.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // Wait a moment so a closing player is not asked anything (that can reopen it).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.poll() }
            })
        }
        // A slow safety check.
        poller = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.poll() }
        poller?.tolerance = 5
    }

    func stop() {
        poller?.invalidate()
        poller = nil
        observers.forEach {
            DistributedNotificationCenter.default().removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers = []
    }

    /// Players that just stopped (maybe quitting) aren't asked anything until this time.
    private static var quietUntil: [String: Date] = [:]

    /// Call when the user quits a player on purpose, so nothing here ever opens it again.
    static func playerIsQuitting(_ id: String?) {
        guard let id, players.contains(id) else { return }
        quietUntil[id] = Date().addingTimeInterval(8)
    }

    private static func isRunning(_ id: String) -> Bool {
        if (quietUntil[id] ?? .distantPast) > Date() { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated }
    }

    /// Runs a little AppleScript. macOS asks once if MyDock may control the player.
    private static func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private func poll() {
        // Only ask players that are already open, so nothing gets launched.
        let running = Self.players.filter(Self.isRunning)
        guard !running.isEmpty else {
            if hasTrack || playerID != nil { clear() }
            return
        }
        queue.async { [weak self] in
            var best: (id: String, state: String, title: String, artist: String, art: String, pos: Double, len: Double)? = nil
            for id in running {
                let artPart = id == "com.spotify.client" ? " & linefeed & (artwork url of current track)" : ""
                // "if ... is running" never opens the app, even if it quits a moment before this runs
                let script = """
                if application id "\(id)" is running then
                    tell application id "\(id)"
                        set s to player state as string
                        if s is "stopped" then return s
                        return s & linefeed & (name of current track) & linefeed & (artist of current track) & linefeed & (player position as string) & linefeed & (duration of current track as string)\(artPart)
                    end tell
                end if
                return "stopped"
                """
                guard let text = Self.run(script)?.stringValue else { continue }
                let parts = text.components(separatedBy: "\n")
                guard parts.count >= 3 else { continue }
                func number(_ i: Int) -> Double {
                    guard parts.count > i else { return 0 }
                    return Double(parts[i].replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
                }
                // Spotify gives the song's length in milliseconds, Music in seconds.
                let len = id == "com.spotify.client" ? number(4) / 1000 : number(4)
                let entry = (id: id, state: parts[0], title: parts[1], artist: parts[2],
                             art: parts.count > 5 ? parts[5] : "", pos: number(3), len: len)
                if entry.state == "playing" { best = entry; break }
                if best == nil { best = entry }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let b = best else { self.clear(); return }
                if self.playerID != b.id { self.playerID = b.id }
                if self.title != b.title { self.title = b.title }
                if self.artist != b.artist { self.artist = b.artist }
                let playing = b.state == "playing"
                if self.isPlaying != playing { self.isPlaying = playing }
                self.position = b.pos
                self.positionStamp = Date()
                if abs(self.duration - b.len) > 0.5 { self.duration = b.len }
                self.loadArtwork(player: b.id, key: b.title + b.artist, url: b.art)
            }
        }
    }

    private func clear() {
        title = ""; artist = ""; isPlaying = false; artwork = nil; playerID = nil
        lastArtworkKey = ""
    }

    private func loadArtwork(player: String, key: String, url: String) {
        guard key != lastArtworkKey else { return }
        lastArtworkKey = key
        if player == "com.spotify.client" {
            guard let u = URL(string: url), u.scheme == "https" else { artwork = nil; return }
            URLSession.shared.dataTask(with: u) { [weak self] data, _, _ in
                let image = data.flatMap(NSImage.init(data:))
                DispatchQueue.main.async { if self?.lastArtworkKey == key { self?.artwork = image } }
            }.resume()
        } else {
            queue.async { [weak self] in
                let data = Self.run("if application id \"com.apple.Music\" is running then tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track")?.data
                let image = data.flatMap(NSImage.init(data:))
                DispatchQueue.main.async { if self?.lastArtworkKey == key { self?.artwork = image } }
            }
        }
    }

    func send(_ command: String) {
        guard let id = playerID else { return }
        queue.async { [weak self] in
            // Never "tell" a player that is closed or closing: that makes macOS open it again.
            guard Self.isRunning(id) else { DispatchQueue.main.async { self?.poll() }; return }
            _ = Self.run("if application id \"\(id)\" is running then tell application id \"\(id)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.poll() }
        }
    }

    func playPause() { isPlaying.toggle(); send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    func openPlayer() {
        guard let id = playerID ?? Self.players.first(where: Self.isRunning),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

// MARK: - Timer & Stopwatch

final class TimerWidget: ObservableObject {
    enum Mode { case timer, stopwatch }
    @Published var mode: Mode = .timer
    @Published var duration: TimeInterval = 5 * 60
    @Published var remaining: TimeInterval = 5 * 60
    @Published var elapsed: TimeInterval = 0
    @Published var running = false
    @Published var finished = false
    /// The quick-start buttons in the popup, in minutes (Settings > Widgets > Timer).
    static let allPresets: [Double] = [1, 2, 3, 5, 10, 15, 20, 25, 30, 45, 60, 90]
    @Published var presets: [Double] = (UserDefaults.standard.array(forKey: "timerPresets") as? [Double])
        ?? [1, 3, 5, 10, 15, 25, 30, 60] {
        didSet { UserDefaults.standard.set(presets, forKey: "timerPresets") }
    }

    private var endDate: Date?
    private var stopwatchStart: Date?
    private var stopwatchBanked: TimeInterval = 0
    private var ticker: Timer?

    var progress: Double { duration > 0 ? max(0, min(1, remaining / duration)) : 0 }
    var isIdle: Bool { !running && !finished && (mode == .timer ? remaining == duration : elapsed == 0) }

    func startTimer(minutes: Double) {
        mode = .timer
        duration = minutes * 60
        remaining = duration
        finished = false
        endDate = Date().addingTimeInterval(duration)
        running = true
        startTicking()
    }

    func toggle() {
        finished = false
        if mode == .timer {
            if running {
                remaining = max(0, endDate?.timeIntervalSinceNow ?? remaining)
                running = false
            } else {
                if remaining <= 0 { remaining = duration }
                endDate = Date().addingTimeInterval(remaining)
                running = true
                startTicking()
            }
        } else {
            if running {
                stopwatchBanked += Date().timeIntervalSince(stopwatchStart ?? Date())
                running = false
            } else {
                stopwatchStart = Date()
                running = true
                startTicking()
            }
        }
    }

    func reset() {
        running = false
        finished = false
        remaining = duration
        elapsed = 0
        stopwatchBanked = 0
        stopwatchStart = nil
        ticker?.invalidate()
        ticker = nil
    }

    func switchMode(_ m: Mode) {
        guard m != mode else { return }
        reset()
        mode = m
    }

    private func startTicking() {
        guard ticker == nil else { return }
        ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    private func tick() {
        guard running else {
            ticker?.invalidate()
            ticker = nil
            return
        }
        if mode == .timer {
            let left = max(0, endDate?.timeIntervalSinceNow ?? 0)
            remaining = left
            if left <= 0 {
                running = false
                finished = true
                ring()
            }
        } else {
            elapsed = stopwatchBanked + Date().timeIntervalSince(stopwatchStart ?? Date())
        }
    }

    private func ring() {
        for i in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.9) {
                NSSound(named: "Glass")?.play()
            }
        }
    }

    static func format(_ t: TimeInterval, tenths: Bool = false) -> String {
        let total = Int(t.rounded(.up))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if tenths {
            let whole = Int(t)
            let tenth = Int((t - Double(whole)) * 10)
            let mm = whole / 60, ss = whole % 60
            return String(format: "%d:%02d.%d", mm, ss, tenth)
        }
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

// MARK: - Up Next (calendar events)

final class EventsWidget: ObservableObject {
    struct Event: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let color: NSColor
        let calendarName: String
    }

    @Published var events: [Event] = []
    @Published var allowed: Bool? = nil

    private let store = EKEventStore()
    private var poller: Timer?
    private var observer: NSObjectProtocol?

    var next: Event? { events.first { !$0.allDay } ?? events.first }

    func start() {
        guard poller == nil else { return }
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess {
            allowed = true
            reload()
        } else if status == .notDetermined {
            store.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.allowed = granted
                    self?.reload()
                }
            }
        } else {
            allowed = false
        }
        poller = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.reload() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
    }

    func stop() {
        poller?.invalidate()
        poller = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    func reload() {
        guard allowed == true else { return }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.startOfDay(for: now)) ?? now
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let list = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(12)
            .map { e in
                Event(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                      title: e.title ?? "Untitled",
                      start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                      color: e.calendar?.color ?? .systemBlue,
                      calendarName: e.calendar?.title ?? "Calendar")
            }
        events = Array(list)
    }

    func openCalendar() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Weather (from Open-Meteo, free and needs no account)

final class WeatherWidget: ObservableObject {
    struct Day: Identifiable {
        let id: String
        let name: String
        let code: Int
        let high: Double
        let low: Double
    }

    @Published var city: String = UserDefaults.standard.string(forKey: "weatherCity") ?? "" {
        didSet {
            UserDefaults.standard.set(city, forKey: "weatherCity")
            place = nil
            refresh()
        }
    }
    @Published var placeName = ""
    @Published var temperature: Double? = nil
    @Published var code = 0
    @Published var isDay = true
    @Published var days: [Day] = []
    @Published var failed = false
    /// For the big popup: feels like, humidity, air quality and the next few hours.
    struct Hour: Identifiable {
        let id: String
        let label: String
        let code: Int
        let isDay: Bool
        let temp: Double
    }
    @Published var feelsLike: Double? = nil
    @Published var humidity: Double? = nil
    /// European air quality index (0 = clean air, 100+ = very poor).
    @Published var airQuality: Int? = nil
    @Published var hours: [Hour] = []
    /// What the popup shows (Settings > Widgets > Weather > Customise…).
    @Published var showHourly: Bool = UserDefaults.standard.object(forKey: "weatherShowHourly") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showHourly, forKey: "weatherShowHourly") }
    }
    @Published var showDetails: Bool = UserDefaults.standard.object(forKey: "weatherShowDetails") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showDetails, forKey: "weatherShowDetails") }
    }

    static func airQualityName(_ aqi: Int) -> String {
        switch aqi {
        case ..<20: return "Good"
        case ..<40: return "Fair"
        case ..<60: return "Moderate"
        case ..<80: return "Poor"
        case ..<100: return "Very poor"
        default: return "Extremely poor"
        }
    }
    static func airQualityColour(_ aqi: Int) -> Color {
        switch aqi {
        case ..<20: return .green
        case ..<40: return .mint
        case ..<60: return .yellow
        case ..<80: return .orange
        default: return .red
        }
    }

    private var place: (lat: Double, lon: Double)? = nil
    private var poller: Timer?

    var unitSymbol: String { useFahrenheit ? "°F" : "°C" }
    /// Auto picks the unit the place itself uses (°F only in the US and a few others),
    /// not your Mac's region, so a Mac set to US English in Scotland still gets °C.
    private var useFahrenheit: Bool {
        if unit == "f" { return true }
        if unit == "c" { return false }
        let fahrenheitPlaces: Set<String> = ["US", "LR", "MM", "BS", "BZ", "KY", "PW", "FM", "MH"]
        if let country = placeCountry { return fahrenheitPlaces.contains(country) }
        return Locale.current.measurementSystem == .us
    }
    /// The country code of the place found (like "GB").
    private var placeCountry: String? = nil
    /// "auto" (follows your Mac), "c" or "f".
    @Published var unit: String = UserDefaults.standard.string(forKey: "weatherUnit") ?? "auto" {
        didSet { UserDefaults.standard.set(unit, forKey: "weatherUnit"); refresh() }
    }
    /// How many days the popup lists (1 to 6).
    @Published var daysShown: Int = UserDefaults.standard.object(forKey: "weatherDays") as? Int ?? 6 {
        didSet { UserDefaults.standard.set(daysShown, forKey: "weatherDays") }
    }

    func start() {
        guard poller == nil else { return }
        refresh()
        poller = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stop() {
        poller?.invalidate()
        poller = nil
    }

    private struct GeoResponse: Decodable {
        struct Place: Decodable {
            let name: String
            let latitude: Double
            let longitude: Double
            let country_code: String?
            let country: String?
            let admin1: String?
        }
        let results: [Place]?
    }

    private struct Forecast: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double; let weather_code: Int; let is_day: Int
            let time: String?; let apparent_temperature: Double?; let relative_humidity_2m: Double?
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double]
            let weather_code: [Int]
            let is_day: [Int]
        }
        let hourly: Hourly?
        struct Daily: Decodable {
            let time: [String]
            let weather_code: [Int]
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
        }
        let current: Current
        let daily: Daily
    }

    func refresh() {
        let name = city.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else {
            temperature = nil; days = []; placeName = ""
            return
        }
        if let place {
            fetchForecast(lat: place.lat, lon: place.lon)
            return
        }
        // "Perth, Scotland" or "Perth, UK": the part after the comma picks which one you mean.
        let parts = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let town = parts.first ?? name
        let hint = parts.count > 1 ? parts[1].lowercased() : ""
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [URLQueryItem(name: "name", value: town), URLQueryItem(name: "count", value: "20"),
                        URLQueryItem(name: "language", value: "en")]
        guard let url = c.url else { return }
        let myCountry = (Locale.current.region?.identifier ?? "").uppercased()
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let results = data.flatMap { try? JSONDecoder().decode(GeoResponse.self, from: $0) }?.results ?? []
            // Many towns share a name (there are lots of Perths and Aberdeens), so pick the right one:
            // first one matching what you typed after the comma, then one in your Mac's country,
            // then the biggest match (the list comes biggest first).
            func matches(_ p: GeoResponse.Place) -> Bool {
                guard !hint.isEmpty else { return false }
                let fields = [p.country, p.admin1, p.country_code].compactMap { $0?.lowercased() }
                let aliases = hint == "uk" ? ["gb", "united kingdom"] : [hint]
                return fields.contains { f in aliases.contains { f.contains($0) || $0.contains(f) && f.count > 1 } }
            }
            let found = results.first(where: matches)
                ?? results.first(where: { ($0.country_code ?? "").uppercased() == myCountry })
                ?? results.first
            DispatchQueue.main.async {
                guard let self else { return }
                guard let p = found else { self.failed = true; return }
                self.place = (p.latitude, p.longitude)
                self.placeCountry = p.country_code?.uppercased()
                self.placeName = [p.name, p.admin1 ?? p.country].compactMap { $0 }.joined(separator: ", ")
                self.fetchForecast(lat: p.latitude, lon: p.longitude)
            }
        }.resume()
    }

    private func fetchForecast(lat: Double, lon: Double) {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            URLQueryItem(name: "latitude", value: String(lat)),
            URLQueryItem(name: "longitude", value: String(lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day,apparent_temperature,relative_humidity_2m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "6"),
            URLQueryItem(name: "temperature_unit", value: useFahrenheit ? "fahrenheit" : "celsius"),
        ]
        guard let url = c.url else { return }
        fetchAirQuality(lat: lat, lon: lon)
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let forecast = data.flatMap { try? JSONDecoder().decode(Forecast.self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let f = forecast else { self.failed = true; return }
                self.failed = false
                self.temperature = f.current.temperature_2m
                self.code = f.current.weather_code
                self.isDay = f.current.is_day == 1
                self.feelsLike = f.current.apparent_temperature
                self.humidity = f.current.relative_humidity_2m
                // The next few hours, every 3 hours from the next one.
                var hourList: [Hour] = []
                if let h = f.hourly, let now = f.current.time {
                    let timeIn = DateFormatter()
                    timeIn.dateFormat = "yyyy-MM-dd'T'HH:mm"
                    let timeOut = DateFormatter()
                    timeOut.dateFormat = "ha"
                    let count = min(h.time.count, h.temperature_2m.count, h.weather_code.count, h.is_day.count)
                    if let first = (0..<count).first(where: { h.time[$0] > now }) {
                        for i in stride(from: first, to: count, by: 3).prefix(5) {
                            let label = timeIn.date(from: h.time[i]).map { timeOut.string(from: $0) } ?? String(h.time[i].suffix(5))
                            hourList.append(Hour(id: h.time[i], label: label, code: h.weather_code[i],
                                                 isDay: h.is_day[i] == 1, temp: h.temperature_2m[i]))
                        }
                    }
                }
                self.hours = hourList
                let parse = DateFormatter()
                parse.dateFormat = "yyyy-MM-dd"
                let show = DateFormatter()
                show.dateFormat = "EEE"
                var list: [Day] = []
                let d = f.daily
                for i in d.time.indices where i < d.weather_code.count && i < d.temperature_2m_max.count && i < d.temperature_2m_min.count {
                    let label = i == 0 ? "Today" : (parse.date(from: d.time[i]).map { show.string(from: $0) } ?? d.time[i])
                    list.append(Day(id: d.time[i], name: label, code: d.weather_code[i],
                                    high: d.temperature_2m_max[i], low: d.temperature_2m_min[i]))
                }
                self.days = list
            }
        }.resume()
    }

    private struct AirResponse: Decodable {
        struct Current: Decodable { let european_aqi: Double? }
        let current: Current?
    }

    /// Air quality from Open-Meteo's free air quality service.
    private func fetchAirQuality(lat: Double, lon: Double) {
        var c = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
        c.queryItems = [URLQueryItem(name: "latitude", value: String(lat)),
                        URLQueryItem(name: "longitude", value: String(lon)),
                        URLQueryItem(name: "current", value: "european_aqi")]
        guard let url = c.url else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let aqi = data.flatMap { try? JSONDecoder().decode(AirResponse.self, from: $0) }?.current?.european_aqi
            DispatchQueue.main.async { self?.airQuality = aqi.map { Int($0.rounded()) } }
        }.resume()
    }

    /// Turns a weather code into an SF Symbol name.
    static func symbol(for code: Int, day: Bool = true) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 80...82: return "cloud.heavyrain.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func describe(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Fog"
        case 51...57: return "Drizzle"
        case 61...67: return "Rain"
        case 71...77: return "Snow"
        case 80...82: return "Showers"
        case 85, 86: return "Snow showers"
        case 95...99: return "Thunderstorms"
        default: return ""
        }
    }
}

// MARK: - System stats

final class StatsWidget: ObservableObject {
    @Published var cpu: Double = 0           // 0...1
    @Published var memory: Double = 0        // 0...1
    @Published var memoryUsedGB: Double = 0
    @Published var memoryTotalGB: Double = 0
    @Published var disk: Double = 0          // 0...1 used
    @Published var diskFreeGB: Double = 0
    @Published var battery: Double? = nil    // 0...1, nil on Macs without one
    @Published var charging = false
    /// Which meters the popup shows: "cpu", "memory", "disk", "battery".
    @Published var shown: [String] = UserDefaults.standard.stringArray(forKey: "statsShown")
        ?? ["cpu", "memory", "disk", "battery"] {
        didSet { UserDefaults.standard.set(shown, forKey: "statsShown") }
    }

    private var poller: Timer?
    private var lastTicks: (used: UInt64, total: UInt64)? = nil

    func start() {
        guard poller == nil else { return }
        update()
        poller = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.update() }
        poller?.tolerance = 1
    }

    func stop() {
        poller?.invalidate()
        poller = nil
    }

    private func update() {
        if let ticks = Self.cpuTicks() {
            if let last = lastTicks, ticks.total > last.total {
                cpu = Double(ticks.used - last.used) / Double(ticks.total - last.total)
            }
            lastTicks = ticks
        }

        let total = Double(ProcessInfo.processInfo.physicalMemory)
        if let used = Self.memoryUsed(), total > 0 {
            memory = min(1, used / total)
            memoryUsedGB = used / 1_073_741_824
            memoryTotalGB = total / 1_073_741_824
        }

        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
           let free = v.volumeAvailableCapacityForImportantUsage, let all = v.volumeTotalCapacity, all > 0 {
            diskFreeGB = Double(free) / 1_000_000_000
            disk = 1 - Double(free) / Double(all)
        }

        let power = Self.batteryInfo()
        battery = power?.level
        charging = power?.charging ?? false
    }

    private static func cpuTicks() -> (used: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        return (user + system + nice, user + system + idle + nice)
    }

    private static func memoryUsed() -> Double? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
        return pages * Double(getpagesize())
    }

    private static func batteryInfo() -> (level: Double, charging: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let now = d["Current Capacity"] as? Int, let max = d["Max Capacity"] as? Int, max > 0 else { continue }
            return (Double(now) / Double(max), d["Is Charging"] as? Bool ?? false)
        }
        return nil
    }

    func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}


// MARK: - Clock

/// The time, updated once a minute right on the minute (no ticking in between).
final class ClockWidget: ObservableObject {
    @Published var now = Date()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    /// Places you can pick for the popup (Settings > Widgets > Clock).
    static let allPlaces: [(name: String, zone: String)] = [
        ("London", "Europe/London"), ("Paris", "Europe/Paris"), ("Berlin", "Europe/Berlin"),
        ("Dubai", "Asia/Dubai"), ("Mumbai", "Asia/Kolkata"), ("Singapore", "Asia/Singapore"),
        ("Hong Kong", "Asia/Hong_Kong"), ("Tokyo", "Asia/Tokyo"), ("Sydney", "Australia/Sydney"),
        ("Auckland", "Pacific/Auckland"), ("Honolulu", "Pacific/Honolulu"), ("Los Angeles", "America/Los_Angeles"),
        ("Denver", "America/Denver"), ("Chicago", "America/Chicago"), ("New York", "America/New_York"),
        ("São Paulo", "America/Sao_Paulo"),
    ]
    /// The places you picked (time zone ids).
    @Published var cities: [String] = UserDefaults.standard.stringArray(forKey: "clockCities")
        ?? ["Europe/London", "America/New_York", "America/Los_Angeles", "Asia/Tokyo", "Australia/Sydney"] {
        didSet { UserDefaults.standard.set(cities, forKey: "clockCities") }
    }
    /// Show 13:45 instead of 1:45 PM.
    @Published var use24Hour: Bool = UserDefaults.standard.bool(forKey: "clock24") {
        didSet { UserDefaults.standard.set(use24Hour, forKey: "clock24") }
    }
    var places: [(name: String, zone: String)] { Self.allPlaces.filter { cities.contains($0.zone) } }

    func time(_ date: Date, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.timeZone = zone
        f.dateFormat = use24Hour ? "HH:mm" : "h:mm a"
        return f.string(from: date)
    }

    func start() {
        guard timer == nil else { return }
        scheduleNext()
        // The clock changed (time zone, daylight saving) or the Mac woke up.
        for (center, name) in [(NotificationCenter.default, Notification.Name.NSSystemClockDidChange),
                               (NotificationCenter.default, Notification.Name.NSSystemTimeZoneDidChange),
                               (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleNext()
            })
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
    }

    private func scheduleNext() {
        timer?.invalidate()
        now = Date()
        let next = Calendar.current.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(60)
        let t = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in self?.scheduleNext() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func openClockApp() {
        let url = URL(fileURLWithPath: "/System/Applications/Clock.app")
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else if let settings = URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension") {
            NSWorkspace.shared.open(settings)
        }
    }
}

// MARK: - Battery

/// Battery level, told by macOS whenever it changes (no checking on a timer).
final class BatteryWidget: ObservableObject {
    @Published var level: Double? = nil      // 0...1, nil on Macs without a battery
    @Published var charging = false
    @Published var pluggedIn = false
    /// Minutes until empty (on battery) or full (charging), when macOS knows.
    @Published var minutesLeft: Int? = nil
    private var source: CFRunLoopSource?

    func start() {
        guard source == nil else { return }
        update()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let me = Unmanaged<BatteryWidget>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { me.update() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            source = src
        }
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
    }

    func update() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { level = nil; return }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                  let now = d["Current Capacity"] as? Int, let max = d["Max Capacity"] as? Int, max > 0 else { continue }
            level = Double(now) / Double(max)
            charging = d["Is Charging"] as? Bool ?? false
            pluggedIn = (d["Power Source State"] as? String) == "AC Power"
            let minutes = charging ? d["Time to Full Charge"] as? Int : d["Time to Empty"] as? Int
            minutesLeft = (minutes ?? -1) > 0 ? minutes : nil
            return
        }
        level = nil
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Today

/// Today's date. Only changes at midnight, which macOS tells us about.
final class TodayWidget: ObservableObject {
    @Published var date = Date()
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        date = Date()
        observers.append(NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            self?.date = Date()
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.date = Date()
        })
    }

    func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
    }

    /// The days to show in this month's grid (nil = blank square before the 1st).
    func monthGrid() -> [Date?] {
        let cal = Calendar.current
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: date)),
              let days = cal.range(of: .day, in: .month, for: date) else { return [] }
        let blanks = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        var grid: [Date?] = Array(repeating: nil, count: blanks)
        for d in days { grid.append(cal.date(byAdding: .day, value: d - 1, to: start)) }
        return grid
    }

    func openCalendar() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

// MARK: - Quick Actions

/// Handy one-click actions. Does nothing until you click one.
final class ActionsWidget: ObservableObject {
    enum Action: String, CaseIterable {
        case darkMode, mute, lock, screenshot, sleepDisplay
        var title: String {
            switch self {
            case .darkMode: return "Dark Mode"
            case .mute: return "Mute"
            case .lock: return "Lock Screen"
            case .screenshot: return "Screenshot"
            case .sleepDisplay: return "Sleep Screen"
            }
        }
        var symbol: String {
            switch self {
            case .darkMode: return "circle.lefthalf.filled"
            case .mute: return "speaker.slash.fill"
            case .lock: return "lock.fill"
            case .screenshot: return "camera.viewfinder"
            case .sleepDisplay: return "moon.zzz.fill"
            }
        }
    }

    /// The actions you picked, in order (Settings > Widgets > Quick Actions).
    @Published var shown: [Action] = (UserDefaults.standard.stringArray(forKey: "quickActions") ?? [])
        .compactMap(Action.init(rawValue:)).nilIfEmpty ?? Action.allCases {
        didSet { UserDefaults.standard.set(shown.map(\.rawValue), forKey: "quickActions") }
    }

    func run(_ action: Action) {
        switch action {
        case .darkMode:
            script("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
        case .mute:
            script("set volume output muted (not (output muted of (get volume settings)))")
        case .lock:
            script("tell application \"System Events\" to keystroke \"q\" using {control down, command down}")
        case .screenshot:
            let url = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        case .sleepDisplay:
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["displaysleepnow"]
            try? p.run()
        }
    }

    private func script(_ source: String) {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
    }
}


extension Array {
    /// nil for an empty list, so `?? default` can step in.
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}


/// How big each widget's popup is (Settings > Widgets > Customise the popup). 1 = normal.
final class PopupSizes: ObservableObject {
    static let shared = PopupSizes()
    @Published var scales: [String: Double] =
        UserDefaults.standard.dictionary(forKey: "popupScales") as? [String: Double] ?? [:] {
        didSet { UserDefaults.standard.set(scales, forKey: "popupScales") }
    }
    /// One size for every widget popup, instead of one each.
    @Published var synced: Bool = UserDefaults.standard.bool(forKey: "popupSizesSynced") {
        didSet { UserDefaults.standard.set(synced, forKey: "popupSizesSynced") }
    }
    private func key(_ kind: WidgetKind) -> String { synced ? "all" : kind.rawValue }
    func scale(_ kind: WidgetKind) -> Double { scales[key(kind)] ?? 1 }
    func set(_ kind: WidgetKind, _ value: Double?) { scales[key(kind)] = value }
}


// MARK: - Clipboard

/// The last few things you copied (kept in memory only, never saved to disk).
/// macOS doesn't announce copies, so this glances at a counter once a second
/// while the widget is in the dock: a tiny check that costs next to nothing.
final class ClipboardWidget: ObservableObject {
    struct Clip: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let files: [URL]
        var title: String { files.isEmpty ? text : files.map(\.lastPathComponent).joined(separator: ", ") }
        static func == (a: Clip, b: Clip) -> Bool { a.text == b.text && a.files == b.files }
    }

    @Published var clips: [Clip] = []
    /// How many to keep (Settings > Widgets > Clipboard).
    @Published var limit: Int = UserDefaults.standard.object(forKey: "clipboardLimit") as? Int ?? 10 {
        didSet { UserDefaults.standard.set(limit, forKey: "clipboardLimit"); trim() }
    }
    private var timer: Timer?
    private var lastCount = NSPasteboard.general.changeCount

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        timer?.tolerance = 0.5
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        let board = NSPasteboard.general
        guard board.changeCount != lastCount else { return }
        lastCount = board.changeCount
        // Password managers mark what they copy as secret: never keep those.
        let types = board.types ?? []
        if types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            || types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) { return }
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let text = board.string(forType: .string) ?? ""
        guard !files.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let clip = Clip(text: text, files: files)
        clips.removeAll { $0 == clip }
        clips.insert(clip, at: 0)
        trim()
    }

    private func trim() { if clips.count > limit { clips = Array(clips.prefix(limit)) } }

    /// Puts a clip back on the clipboard and pastes it into the app in front.
    func paste(_ clip: Clip) {
        let board = NSPasteboard.general
        board.clearContents()
        if !clip.files.isEmpty { board.writeObjects(clip.files as [NSURL]) }
        if !clip.text.isEmpty { board.setString(clip.text, forType: .string) }
        lastCount = board.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"System Events\" to keystroke \"v\" using command down")?
                .executeAndReturnError(&error)
        }
    }

    func clear() { clips = [] }
}

// MARK: - Widget icons (Settings > Widgets > Customise)

/// Each widget's small dock tile can show its live info (the normal look) or a plain
/// icon you pick from a few. Wide tiles always show live info.
final class WidgetIcons: ObservableObject {
    static let shared = WidgetIcons()
    /// Widget -> SF Symbol name. Missing = "Live".
    @Published var picked: [String: String] =
        UserDefaults.standard.dictionary(forKey: "widgetIcons") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(picked, forKey: "widgetIcons") }
    }

    func icon(for kind: WidgetKind) -> String? { picked[kind.rawValue] }

    func set(_ symbol: String?, for kind: WidgetKind) { picked[kind.rawValue] = symbol }

    /// A few icons that suit each widget.
    static func choices(for kind: WidgetKind) -> [String] {
        switch kind {
        case .music: return ["music.note", "headphones", "hifispeaker.fill", "waveform", "music.quarternote.3"]
        case .timer: return ["timer", "stopwatch.fill", "hourglass", "alarm.fill", "clock.badge.checkmark"]
        case .events: return ["calendar.badge.clock", "calendar", "list.bullet.rectangle", "bell.fill", "person.2.fill"]
        case .weather: return ["cloud.sun.fill", "sun.max.fill", "umbrella.fill", "thermometer.sun.fill", "wind"]
        case .stats: return ["cpu", "gauge.with.dots.needle.67percent", "memorychip", "chart.bar.fill", "speedometer"]
        case .clock: return ["clock.fill", "alarm.fill", "globe", "deskclock.fill", "watch.analog"]
        case .battery: return ["battery.75percent", "bolt.fill", "battery.100percent.bolt", "powerplug.fill", "leaf.fill"]
        case .today: return ["calendar", "sun.horizon.fill", "star.fill", "sparkles", "checkmark.circle.fill"]
        case .actions: return ["bolt.fill", "wand.and.stars", "switch.2", "command", "slider.horizontal.3"]
        case .clipboard: return ["doc.on.clipboard", "clipboard.fill", "paperclip", "list.clipboard.fill", "doc.on.doc.fill"]
        }
    }

    /// The tile colour for the Colourful widget theme.
    static func colour(for kind: WidgetKind) -> Color {
        switch kind {
        case .music: return .pink
        case .timer: return .orange
        case .events: return .red
        case .weather: return .blue
        case .stats: return .gray
        case .clock: return .indigo
        case .battery: return .green
        case .today: return .red
        case .actions: return .purple
        case .clipboard: return .teal
        }
    }
}

/// A widget's small tile showing the icon you picked instead of live info.
struct WidgetIconTile: View {
    let kind: WidgetKind
    let symbol: String
    let size: CGFloat

    var body: some View {
        TileCard(size: size, colorful: AnyShapeStyle(WidgetIcons.colour(for: kind).gradient)) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
        }
    }
}
