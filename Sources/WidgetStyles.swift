import AppKit
import SwiftUI

// MARK: - Widget designs (Settings > Widgets > Customise)
//
// Every small widget tile can wear a different design. The live info (temperature, time,
// battery and so on) stays: only the look changes. Each widget remembers its own design,
// colour, font and symbol style. "Classic" is the original hand-made tile.

enum WidgetDesign: String, CaseIterable, Codable {
    case classic, lineArt, bold, minimal, ring, glass, poster

    var title: String {
        switch self {
        case .classic: return "Classic"
        case .lineArt: return "Line art"
        case .bold: return "Bold"
        case .minimal: return "Minimal"
        case .ring: return "Ring"
        case .glass: return "Glass"
        case .poster: return "Poster"
        }
    }
}

enum WidgetFont: String, CaseIterable, Codable {
    case rounded, standard, serif, mono, thin

    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .standard: return "Plain"
        case .serif: return "Serif"
        case .mono: return "Mono"
        case .thin: return "Thin"
        }
    }

    func font(_ size: CGFloat, bold: Bool = true) -> Font {
        switch self {
        case .rounded: return .system(size: size, weight: bold ? .bold : .medium, design: .rounded)
        case .standard: return .system(size: size, weight: bold ? .semibold : .regular)
        case .serif: return .system(size: size, weight: bold ? .semibold : .regular, design: .serif)
        case .mono: return .system(size: size, weight: bold ? .semibold : .regular, design: .monospaced)
        case .thin: return .system(size: size, weight: .ultraLight)
        }
    }
}

enum WidgetSymbolStyle: String, CaseIterable, Codable {
    case colour, mono, layered

    var title: String {
        switch self {
        case .colour: return "Full colour"
        case .mono: return "One colour"
        case .layered: return "Layered"
        }
    }
}

/// Line art: what sits behind the drawing.
enum LineArtTile: String, CaseIterable, Codable {
    case dark, glass, none

    var title: String {
        switch self {
        case .dark: return "Dark"
        case .glass: return "Glass"
        case .none: return "None"
        }
    }
}

/// One widget's look.
struct WidgetLook: Codable, Equatable {
    var design: WidgetDesign = .classic
    /// A colour name from WidgetLook.colours ("auto" = the widget's own colour).
    var colour: String = "auto"
    var font: WidgetFont = .rounded
    var symbols: WidgetSymbolStyle = .colour
    /// Line art only: how thick the line is (in the 140-point drawing), its ends, and the tile behind it.
    var lineWidth: Double = 11
    var squareEnds: Bool = false
    var lineTile: LineArtTile = .dark

    init() {}

    // Reads saved looks from older versions too (they don't have the Line art settings yet).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        design = (try? c.decode(WidgetDesign.self, forKey: .design)) ?? .classic
        colour = (try? c.decode(String.self, forKey: .colour)) ?? "auto"
        font = (try? c.decode(WidgetFont.self, forKey: .font)) ?? .rounded
        symbols = (try? c.decode(WidgetSymbolStyle.self, forKey: .symbols)) ?? .colour
        lineWidth = (try? c.decode(Double.self, forKey: .lineWidth)) ?? 11
        squareEnds = (try? c.decode(Bool.self, forKey: .squareEnds)) ?? false
        lineTile = (try? c.decode(LineArtTile.self, forKey: .lineTile)) ?? .dark
    }

    static let colours = ["auto", "blue", "indigo", "purple", "pink", "red", "orange", "yellow", "green", "mint", "teal", "graphite", "black", "white"]

    static func swatch(_ name: String, for kind: WidgetKind) -> Color {
        switch name {
        case "blue": return .blue
        case "indigo": return .indigo
        case "purple": return .purple
        case "pink": return .pink
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "mint": return .mint
        case "teal": return .teal
        case "graphite": return .gray
        case "black": return Color(white: 0.08)
        case "white": return Color(white: 0.95)
        default: return WidgetIcons.colour(for: kind)
        }
    }
}

/// Everyone's looks, saved in UserDefaults ("widgetLooks").
final class WidgetLooks: ObservableObject {
    static let shared = WidgetLooks()

    @Published var looks: [String: WidgetLook] = WidgetLooks.load() {
        didSet {
            if let data = try? JSONEncoder().encode(looks) { UserDefaults.standard.set(data, forKey: "widgetLooks") }
        }
    }

    private static func load() -> [String: WidgetLook] {
        guard let data = UserDefaults.standard.data(forKey: "widgetLooks"),
              let saved = try? JSONDecoder().decode([String: WidgetLook].self, from: data) else { return [:] }
        return saved
    }

    func look(for kind: WidgetKind) -> WidgetLook { looks[kind.rawValue] ?? WidgetLook() }

    func set(_ look: WidgetLook, for kind: WidgetKind) { looks[kind.rawValue] = look }

    func update(_ kind: WidgetKind, _ change: (inout WidgetLook) -> Void) {
        var l = look(for: kind)
        change(&l)
        set(l, for: kind)
    }

    /// Gives every widget this one's look.
    func applyToAll(from kind: WidgetKind) {
        let l = look(for: kind)
        var all = looks
        for k in WidgetKind.allCases { all[k.rawValue] = l }
        looks = all
    }
}

/// What a small tile shows, whatever its design.
struct TileData {
    var symbol: String
    var value: String
    var caption: String = ""
    /// 0...1 for things with a level (battery, timer, CPU), nil otherwise.
    var progress: Double? = nil
    /// The time, for the clock's hands in Line art.
    var date: Date? = nil
    /// An extra line the wide tiles show (like today's high and low).
    var detail: String = ""
}

/// Keeps a view up to date with one widget's live info.
struct Observe<O: ObservableObject, Content: View>: View {
    @ObservedObject var object: O
    let content: (O) -> Content
    var body: some View { content(object) }
}

/// A widget tile in the design you picked, with its live info. Small, or wide when factor is set.
struct StyledWidgetTile: View {
    let kind: WidgetKind
    let size: CGFloat
    let center: WidgetCenter
    let look: WidgetLook
    /// An icon you picked in Dock icon (replaces the live symbol).
    var symbolOverride: String? = nil
    /// Set for a wide widget: how many icons wide it is.
    var factor: CGFloat? = nil

    var body: some View {
        switch kind {
        case .music: Observe(object: center.music) { face(Self.music($0)) }
        case .timer: Observe(object: center.timer) { face(Self.timer($0)) }
        case .events: Observe(object: center.events) { face(Self.events($0)) }
        case .weather: Observe(object: center.weather) { face(Self.weather($0)) }
        case .stats: Observe(object: center.stats) { face(Self.stats($0)) }
        case .clock: Observe(object: center.clock) { face(Self.clock($0)) }
        case .battery: Observe(object: center.battery) { face(Self.battery($0)) }
        case .today: Observe(object: center.today) { face(Self.today($0)) }
        case .actions: Observe(object: center.actions) { a in face(TileData(symbol: "bolt.fill", value: "\(a.shown.count)", caption: "Actions")) }
        case .clipboard: Observe(object: center.clipboard) { c in face(TileData(symbol: "doc.on.clipboard", value: "\(c.clips.count)", caption: "Copied")) }
        }
    }

    @ViewBuilder
    private func face(_ data: TileData) -> some View {
        if let factor {
            StyledWideFace(kind: kind, data: data, size: size, factor: factor, look: look,
                           music: kind == .music ? center.music : nil)
        } else {
            StyledFace(kind: kind, data: Self.with(data, symbol: symbolOverride), size: size, look: look)
        }
    }

    private static func with(_ data: TileData, symbol: String?) -> TileData {
        var d = data
        if let symbol { d.symbol = symbol }
        return d
    }

    // MARK: Live info for each widget

    static func music(_ m: MusicWidget) -> TileData {
        TileData(symbol: m.isPlaying ? "waveform" : "music.note",
                 value: m.title.isEmpty ? "Music" : m.title,
                 caption: m.artist.isEmpty ? (m.isPlaying ? "Playing" : "Paused") : m.artist)
    }

    static func timer(_ t: TimerWidget) -> TileData {
        if t.mode == .timer {
            let p = t.duration > 0 ? 1 - t.remaining / t.duration : 0
            return TileData(symbol: t.running ? "timer" : "hourglass", value: TimerWidget.format(t.remaining),
                            caption: t.running ? "Timer" : "Paused", progress: max(0, min(1, p)))
        }
        return TileData(symbol: "stopwatch.fill", value: TimerWidget.format(t.elapsed),
                        caption: "Stopwatch", progress: nil)
    }

    static func events(_ e: EventsWidget) -> TileData {
        guard let next = e.events.first(where: { $0.end > Date() }) else {
            return TileData(symbol: "calendar", value: "Free", caption: "No events")
        }
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return TileData(symbol: "calendar.badge.clock", value: next.allDay ? "All day" : f.string(from: next.start),
                        caption: next.title)
    }

    static func weather(_ w: WeatherWidget) -> TileData {
        TileData(symbol: w.temperature == nil ? "cloud.sun.fill" : WeatherWidget.symbol(for: w.code, day: w.isDay),
                 value: w.temperature.map { "\(Int($0.rounded()))°" } ?? "--°",
                 caption: w.placeName.isEmpty ? "Weather" : w.placeName,
                 detail: w.days.first.map { "H \(Int($0.high.rounded()))°  L \(Int($0.low.rounded()))°" } ?? "")
    }

    static func stats(_ s: StatsWidget) -> TileData {
        TileData(symbol: "cpu", value: "\(Int((s.cpu * 100).rounded()))%", caption: "CPU", progress: s.cpu)
    }

    static func clock(_ c: ClockWidget) -> TileData {
        let f = DateFormatter()
        f.dateFormat = c.use24Hour ? "HH:mm" : "h:mm"
        let day = DateFormatter()
        day.dateFormat = "EEE"
        let full = DateFormatter()
        full.dateFormat = "d MMMM"
        return TileData(symbol: "clock.fill", value: f.string(from: c.now), caption: day.string(from: c.now), date: c.now,
                        detail: full.string(from: c.now))
    }

    static func battery(_ b: BatteryWidget) -> TileData {
        guard let level = b.level else { return TileData(symbol: "powerplug.fill", value: "AC", caption: "Power") }
        let symbol = b.charging ? "battery.100percent.bolt"
            : level > 0.75 ? "battery.100percent" : level > 0.5 ? "battery.75percent"
            : level > 0.25 ? "battery.50percent" : "battery.25percent"
        let left = b.minutesLeft.map { b.charging ? "Full in \(BatteryPanel.time($0))" : "\(BatteryPanel.time($0)) left" } ?? ""
        return TileData(symbol: symbol, value: "\(Int((level * 100).rounded()))%",
                        caption: b.charging ? "Charging" : "Battery", progress: level, detail: left)
    }

    static func today(_ t: TodayWidget) -> TileData {
        let day = DateFormatter()
        day.dateFormat = "d"
        let name = DateFormatter()
        name.dateFormat = "EEE"
        let month = DateFormatter()
        month.dateFormat = "MMMM"
        return TileData(symbol: "calendar", value: day.string(from: t.date), caption: name.string(from: t.date),
                        detail: month.string(from: t.date))
    }
}

/// Draws one design. Everything is sized from the icon size, so it scales with the dock.
struct StyledFace: View {
    let kind: WidgetKind
    let data: TileData
    let size: CGFloat
    let look: WidgetLook

    private var accent: Color { WidgetLook.swatch(look.colour, for: kind) }
    /// Light colours need dark text on top.
    private var lightAccent: Bool { look.colour == "white" || look.colour == "yellow" || look.colour == "mint" }
    private var ink: Color { lightAccent ? Color.black.opacity(0.85) : .white }
    private var inner: CGFloat { size * 0.84 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: inner * 0.225, style: .continuous) }

    var body: some View {
        Group {
            switch look.design {
            case .classic, .bold: bold
            case .lineArt: LineArtFace(kind: kind, data: data, size: size, look: look)
            case .minimal: minimal
            case .ring: ring
            case .glass: glass
            case .poster: poster
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func symbol(_ points: CGFloat, tint: Color) -> some View {
        let image = Image(systemName: data.symbol).font(.system(size: points, weight: .semibold))
        switch look.symbols {
        case .colour: image.symbolRenderingMode(.multicolor).foregroundStyle(tint)
        case .mono: image.symbolRenderingMode(.monochrome).foregroundStyle(tint)
        case .layered: image.symbolRenderingMode(.hierarchical).foregroundStyle(tint)
        }
    }

    private func value(_ points: CGFloat, colour: Color, bold: Bool = true) -> some View {
        Text(data.value)
            .font(look.font.font(points, bold: bold))
            .foregroundStyle(colour)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .monospacedDigit()
    }

    /// A solid gradient card, big number, small symbol in the corner.
    private var bold: some View {
        ZStack(alignment: .topLeading) {
            shape.fill(LinearGradient(colors: [accent.opacity(0.95), accent.opacity(0.7)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center))
            symbol(inner * 0.24, tint: ink)
                .padding(inner * 0.1)
            value(inner * 0.3, colour: ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.horizontal, inner * 0.1)
                .padding(.bottom, inner * 0.08)
        }
        .frame(width: inner, height: inner)
        .shadow(color: .black.opacity(0.22), radius: size * 0.03, y: size * 0.015)
    }

    /// No card at all: a thin number floating on the dock, with a little symbol above.
    private var minimal: some View {
        VStack(spacing: size * 0.02) {
            symbol(inner * 0.26, tint: accent)
            value(inner * 0.28, colour: .primary, bold: look.font != .thin)
        }
        .frame(width: inner, height: inner)
    }

    /// A ring that fills with the level (or a soft full ring), the symbol inside, the value under it.
    private var ring: some View {
        ZStack {
            shape.fill(Color(white: 0.07))
            Circle()
                .stroke(accent.opacity(0.25), lineWidth: inner * 0.07)
                .frame(width: inner * 0.62, height: inner * 0.62)
                .offset(y: -inner * 0.08)
            Circle()
                .trim(from: 0, to: CGFloat(data.progress ?? 1))
                .stroke(accent, style: StrokeStyle(lineWidth: inner * 0.07, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: inner * 0.62, height: inner * 0.62)
                .offset(y: -inner * 0.08)
            symbol(inner * 0.22, tint: accent)
                .offset(y: -inner * 0.08)
            value(inner * 0.16, colour: .white)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, inner * 0.04)
        }
        .frame(width: inner, height: inner)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.22), radius: size * 0.03, y: size * 0.015)
    }

    /// Frosted glass with a soft wash of colour, symbol on top and value below.
    private var glass: some View {
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(LinearGradient(colors: [accent.opacity(0.35), accent.opacity(0.05)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(Color.white.opacity(0.35), lineWidth: 0.6)
            VStack(spacing: inner * 0.02) {
                symbol(inner * 0.3, tint: .white)
                value(inner * 0.2, colour: .white)
            }
        }
        .frame(width: inner, height: inner)
        .shadow(color: .black.opacity(0.18), radius: size * 0.03, y: size * 0.015)
    }

    /// A big symbol filling the tile, the value in a small pill at the bottom.
    private var poster: some View {
        ZStack {
            shape.fill(RadialGradient(colors: [accent.opacity(0.9), accent.opacity(0.45), Color(white: 0.05)],
                                      center: .top, startRadius: 0, endRadius: inner))
            symbol(inner * 0.5, tint: .white)
                .offset(y: -inner * 0.08)
            Text(data.value)
                .font(look.font.font(inner * 0.14))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, inner * 0.08)
                .padding(.vertical, inner * 0.02)
                .background(Capsule().fill(Color.black.opacity(0.4)))
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, inner * 0.07)
        }
        .frame(width: inner, height: inner)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.22), radius: size * 0.03, y: size * 0.015)
    }
}

/// Settings > Widgets > Customise: the design picker, with live mini tiles to choose from.
struct WidgetLookOption: View {
    let kind: WidgetKind
    let center: WidgetCenter
    @ObservedObject var looks = WidgetLooks.shared
    @ObservedObject var icons = WidgetIcons.shared

    var body: some View {
        let look = looks.look(for: kind)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ForEach(WidgetDesign.allCases, id: \.self) { design in
                    Button {
                        looks.update(kind) { $0.design = design }
                    } label: {
                        VStack(spacing: 3) {
                            preview(design, look: look)
                                .frame(width: 50, height: 50)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.accentColor, lineWidth: look.design == design ? 2.5 : 0)
                                    .padding(-2))
                            Text(design.title).font(.caption2)
                                .foregroundStyle(look.design == design ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            if look.design == .lineArt {
                LineArtOptions(kind: kind, look: look)
            }
            if look.design != .classic {
                HStack(spacing: 6) {
                    Text("Colour").font(.caption).frame(width: 52, alignment: .leading)
                    ForEach(WidgetLook.colours, id: \.self) { name in
                        Button { looks.update(kind) { $0.colour = name } } label: {
                            Circle()
                                .fill(name == "auto"
                                      ? AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .blue, .purple, .red], center: .center))
                                      : AnyShapeStyle(WidgetLook.swatch(name, for: kind).gradient))
                                .frame(width: 16, height: 16)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.8),
                                                               lineWidth: look.colour == name ? 2 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .help(name == "auto" ? "The widget's own colour" : name.capitalized)
                    }
                }
                HStack(spacing: 10) {
                    Picker("Font", selection: Binding(get: { look.font },
                                                      set: { v in looks.update(kind) { $0.font = v } })) {
                        ForEach(WidgetFont.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 180)
                    Picker("Symbols", selection: Binding(get: { look.symbols },
                                                         set: { v in looks.update(kind) { $0.symbols = v } })) {
                        ForEach(WidgetSymbolStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 200)
                }
                .font(.caption)
            }
            HStack {
                Text("The live info stays. Only the look changes, small or wide.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Use on All Widgets") { looks.applyToAll(from: kind) }
                    .controlSize(.small)
            }
        }
    }

    private static func with(_ design: WidgetDesign, _ look: WidgetLook) -> WidgetLook {
        var l = look
        l.design = design
        return l
    }

    @ViewBuilder
    private func preview(_ design: WidgetDesign, look: WidgetLook) -> some View {
        if design == .classic {
            WidgetTile(kind: kind, size: 50, wide: false, center: center, classicOnly: true)
                .environment(\.widgetTheme, center.theme)
        } else {
            StyledWidgetTile(kind: kind, size: 50, center: center, look: Self.with(design, look),
                             symbolOverride: icons.icon(for: kind))
        }
    }
}

// MARK: - Line art

/// "Line art": a dark tile with one simple scene drawn in a few thick strokes
/// (a mountain for weather, a battery outline, clock hands...), the live value
/// top-left, and for weather a small outline symbol top-right.
struct LineArtFace: View {
    let kind: WidgetKind
    let data: TileData
    let size: CGFloat
    let look: WidgetLook
    /// Set for the wide version: how many icons wide it is.
    var factor: CGFloat? = nil
    /// The music widget, so the wide version can show play controls.
    var music: MusicWidget? = nil

    private var inner: CGFloat { size * 0.84 }
    private var width: CGFloat { factor.map { size * $0 - size * 0.16 } ?? inner }
    private var wide: Bool { factor != nil }
    /// Everything is drawn in a box 140 tall (and 140 wide, or wider for wide tiles), then scaled.
    private var k: CGFloat { inner / 140 }
    private var boxW: CGFloat { width / k }
    private var ink: Color { look.colour == "auto" ? Color.primary : WidgetLook.swatch(look.colour, for: kind) }
    /// Your thickness and line ends from Customise > Design.
    private var pen: StrokeStyle {
        StrokeStyle(lineWidth: CGFloat(look.lineWidth) * k,
                    lineCap: look.squareEnds ? .square : .round,
                    lineJoin: look.squareEnds ? .miter : .round)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: inner * 0.225, style: .continuous)
        ZStack(alignment: .topLeading) {
            switch look.lineTile {
            case .dark: shape.fill(Color(white: 0.07))
            case .glass:
                shape.fill(.ultraThinMaterial)
                shape.strokeBorder(Color.white.opacity(0.3), lineWidth: 0.6)
            case .none: Color.clear
            }
            drawing.stroke(ink, style: pen)
            if let fill = levelBar {
                fill.stroke(ink, style: pen)
            }
            if wide { wideText } else { smallText }
            if let music {
                HStack(spacing: 2) {
                    TransportButton(symbol: "backward.fill", size: size, compact: true, m: music) { music.previous() }
                    TransportButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: size, main: true, compact: true, m: music) { music.playPause() }
                    TransportButton(symbol: "forward.fill", size: size, compact: true, m: music) { music.next() }
                }
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, 12 * k)
                .padding(.bottom, 10 * k)
            }
        }
        .frame(width: width, height: inner)
        .clipShape(shape)
        .modifier(DarkUnless(off: look.lineTile == .none))
        .shadow(color: .black.opacity(look.lineTile == .none ? 0 : 0.22), radius: size * 0.03, y: size * 0.015)
    }

    private var smallText: some View {
        HStack(alignment: .top) {
            Text(data.value)
                .font(look.font.font(26 * k, bold: false))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .monospacedDigit()
            Spacer(minLength: 2)
            if let corner = cornerSymbol {
                Image(systemName: corner)
                    .font(.system(size: 20 * k, weight: .bold))
                    .foregroundStyle(ink)
            }
        }
        .padding(.horizontal, 18 * k)
        .padding(.top, 16 * k)
    }

    /// Wide: the value with its place/name and one more line, on the left.
    private var wideText: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 1) {
                Text(data.value)
                    .font(look.font.font(30 * k, bold: false))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .monospacedDigit()
                if !data.caption.isEmpty {
                    Text(data.caption)
                        .font(.system(size: max(7, 15 * k), weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.6))
                        .lineLimit(1)
                }
                if !data.detail.isEmpty && music == nil {
                    Text(data.detail)
                        .font(.system(size: max(7, 14 * k), weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: textWidth, alignment: .leading)
            Spacer(minLength: 2)
            if let corner = cornerSymbol {
                Image(systemName: corner)
                    .font(.system(size: 22 * k, weight: .bold))
                    .foregroundStyle(ink)
            }
        }
        .padding(.horizontal, 18 * k)
        .padding(.top, 14 * k)
    }

    /// How much room the wide text gets before it would run into the drawing.
    private var textWidth: CGFloat {
        kind == .weather ? width * 0.4 : max(40 * k, (boxW - 160) * k)
    }

    /// The outline version of the weather symbol (sun, cloud, rain...) for the corner.
    private var cornerSymbol: String? {
        switch kind {
        case .weather: return data.symbol.replacingOccurrences(of: ".fill", with: "")
        case .battery: return data.caption == "Charging" ? "bolt" : nil
        default: return nil
        }
    }

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }

    private func line(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: p(first.0, first.1))
        for pt in points.dropFirst() { path.addLine(to: p(pt.0, pt.1)) }
        return path
    }

    /// Small tiles draw the scene as it is. Wide tiles get a longer mountain range or more
    /// music bars, and every other scene moves over to the right, out of the text's way.
    private var drawing: Path {
        guard wide else { return scene }
        let w = boxW
        switch kind {
        case .weather:
            // A longer range: still only a few thick strokes.
            return line([(24, 124), (w * 0.40, 98), (w * 0.52, 108), (w * 0.68, 62),
                         (w * 0.80, 86), (w * 0.88, 76), (w - 24, 124)])
        case .music:
            var path = Path()
            let heights: [CGFloat] = [16, 34, 22, 44, 28, 38, 14]
            for (i, h) in heights.enumerated() {
                let x = w - 132 + CGFloat(i) * 18
                path.addPath(line([(x, 74 - h / 2), (x, 74 + h / 2)]))
            }
            return path
        default:
            return scene.offsetBy(dx: shift * k, dy: 0)
        }
    }

    /// How far a square scene moves right on a wide tile.
    private var shift: CGFloat { wide ? boxW - 146 : 0 }

    /// The scene for each widget: a few thick strokes, nothing more.
    private var scene: Path {
        switch kind {
        case .weather:
            // The mountain: up, down, up, down.
            return line([(24, 112), (56, 68), (72, 88), (92, 60), (116, 112)])
        case .battery:
            var path = Path(roundedRect: CGRect(x: 30 * k, y: 70 * k, width: 72 * k, height: 40 * k),
                            cornerRadius: 9 * k, style: .continuous)
            path.addPath(line([(112, 84), (112, 96)]))
            return path
        case .clock:
            var path = Path(ellipseIn: CGRect(x: 42 * k, y: 58 * k, width: 56 * k, height: 56 * k))
            let parts = Calendar.current.dateComponents([.hour, .minute], from: data.date ?? Date())
            let minute = Double(parts.minute ?? 0)
            let hour = Double((parts.hour ?? 0) % 12) + minute / 60
            path.addPath(line(Self.hand(hour / 12, 12)))
            path.addPath(line(Self.hand(minute / 60, 19)))
            return path
        case .music:
            // A waveform: five bars.
            var path = Path()
            let bars: [(CGFloat, CGFloat)] = [(38, 14), (54, 30), (70, 20), (86, 36), (102, 12)]
            for (x, h) in bars { path.addPath(line([(x, 92 - h / 2), (x, 92 + h / 2)])) }
            return path
        case .timer:
            // A ring that fills as the timer runs, with a knob on top.
            var path = Path()
            path.addArc(center: p(70, 90), radius: 26 * k, startAngle: .degrees(-90),
                        endAngle: .degrees(-90 + 360 * max(0.02, data.progress ?? 1)), clockwise: false)
            path.addPath(line([(70, 56), (70, 52)]))
            return path
        case .stats:
            // A gauge with its needle at the CPU level.
            var path = Path()
            path.addArc(center: p(70, 106), radius: 38 * k, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            let a = Double.pi + (data.progress ?? 0) * Double.pi
            path.addPath(line([(70, 106), (70 + 26 * CGFloat(cos(a)), 106 + 26 * CGFloat(sin(a)))]))
            return path
        case .events:
            // A calendar page with two rings on top.
            var path = Path(roundedRect: CGRect(x: 36 * k, y: 64 * k, width: 68 * k, height: 48 * k),
                            cornerRadius: 9 * k, style: .continuous)
            path.addPath(line([(54, 56), (54, 70)]))
            path.addPath(line([(86, 56), (86, 70)]))
            return path
        case .today:
            // The sun on the horizon.
            var path = line([(24, 108), (116, 108)])
            path.addArc(center: p(70, 108), radius: 24 * k, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            return path
        case .actions:
            // A lightning bolt.
            return line([(80, 56), (56, 90), (78, 90), (62, 120)])
        case .clipboard:
            var path = Path(roundedRect: CGRect(x: 42 * k, y: 62 * k, width: 56 * k, height: 54 * k),
                            cornerRadius: 9 * k, style: .continuous)
            path.addPath(line([(60, 58), (80, 58)]))
            path.addPath(line([(56, 86), (84, 86)]))
            return path
        }
    }

    /// One clock hand, from the middle of the face.
    private static func hand(_ turns: Double, _ length: CGFloat) -> [(CGFloat, CGFloat)] {
        let a = turns * 2 * .pi - .pi / 2
        return [(70, 86), (70 + length * CGFloat(cos(a)), 86 + length * CGFloat(sin(a)))]
    }

    /// Battery only: a bar inside the outline showing how full it is.
    private var levelBar: Path? {
        guard kind == .battery, let level = data.progress, level > 0.02 else { return nil }
        return line([(44 + shift, 90), (44 + shift + 44 * CGFloat(min(1, level)), 90)])
    }
}

// MARK: - Wide designs

/// A wide widget in the design you picked: the symbol (or drawing) with the value,
/// its name and one more line beside it. Music keeps its play controls.
struct StyledWideFace: View {
    let kind: WidgetKind
    let data: TileData
    let size: CGFloat
    let factor: CGFloat
    let look: WidgetLook
    var music: MusicWidget? = nil

    private var h: CGFloat { size * 0.84 }
    private var w: CGFloat { size * factor - size * 0.16 }
    private var accent: Color { WidgetLook.swatch(look.colour, for: kind) }
    private var lightAccent: Bool { look.colour == "white" || look.colour == "yellow" || look.colour == "mint" }
    private var ink: Color { lightAccent ? Color.black.opacity(0.85) : .white }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: h * 0.225, style: .continuous) }

    var body: some View {
        Group {
            switch look.design {
            case .lineArt: LineArtFace(kind: kind, data: data, size: size, look: look, factor: factor, music: music)
            case .classic, .bold: boldFace
            case .minimal: minimalFace
            case .ring: ringFace
            case .glass: glassFace
            case .poster: posterFace
            }
        }
        .frame(width: size * factor, height: size)
    }

    @ViewBuilder
    private func symbol(_ points: CGFloat, tint: Color) -> some View {
        let image = Image(systemName: data.symbol).font(.system(size: points, weight: .semibold))
        switch look.symbols {
        case .colour: image.symbolRenderingMode(.multicolor).foregroundStyle(tint)
        case .mono: image.symbolRenderingMode(.monochrome).foregroundStyle(tint)
        case .layered: image.symbolRenderingMode(.hierarchical).foregroundStyle(tint)
        }
    }

    /// Name on top, big value, then one more line (or the play controls for music).
    private func texts(_ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !data.caption.isEmpty {
                Text(data.caption)
                    .font(.system(size: max(7, h * 0.13), weight: .bold))
                    .foregroundStyle(colour.opacity(0.7))
                    .lineLimit(1)
            }
            Text(data.value)
                .font(look.font.font(h * (music == nil ? 0.32 : 0.24)))
                .foregroundStyle(colour)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .monospacedDigit()
            if let music {
                HStack(spacing: 2) {
                    TransportButton(symbol: "backward.fill", size: size, compact: true, m: music) { music.previous() }
                    TransportButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: size, main: true, compact: true, m: music) { music.playPause() }
                    TransportButton(symbol: "forward.fill", size: size, compact: true, m: music) { music.next() }
                }
                .foregroundStyle(colour)
            } else if !data.detail.isEmpty {
                Text(data.detail)
                    .font(.system(size: max(7, h * 0.12), weight: .medium))
                    .foregroundStyle(colour.opacity(0.65))
                    .lineLimit(1)
            }
        }
    }

    private func row(_ symbolSize: CGFloat, symbolTint: Color, text: Color) -> some View {
        HStack(spacing: h * 0.16) {
            symbol(symbolSize, tint: symbolTint)
            texts(text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, h * 0.2)
    }

    private var boldFace: some View {
        ZStack {
            shape.fill(LinearGradient(colors: [accent.opacity(0.95), accent.opacity(0.7)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center))
            row(h * 0.42, symbolTint: ink, text: ink)
        }
        .frame(width: w, height: h)
        .environment(\.colorScheme, lightAccent ? .light : .dark)
        .shadow(color: .black.opacity(0.22), radius: size * 0.03, y: size * 0.015)
    }

    private var minimalFace: some View {
        row(h * 0.4, symbolTint: accent, text: .primary)
            .frame(width: w, height: h)
    }

    private var ringFace: some View {
        ZStack {
            shape.fill(Color(white: 0.07))
            HStack(spacing: h * 0.16) {
                ZStack {
                    Circle().stroke(accent.opacity(0.25), lineWidth: h * 0.07)
                    Circle()
                        .trim(from: 0, to: CGFloat(data.progress ?? 1))
                        .stroke(accent, style: StrokeStyle(lineWidth: h * 0.07, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    symbol(h * 0.24, tint: accent)
                }
                .frame(width: h * 0.62, height: h * 0.62)
                texts(.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, h * 0.16)
        }
        .frame(width: w, height: h)
        .clipShape(shape)
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.22), radius: size * 0.03, y: size * 0.015)
    }

    private var glassFace: some View {
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(LinearGradient(colors: [accent.opacity(0.35), accent.opacity(0.05)],
                                      startPoint: .leading, endPoint: .trailing))
            shape.strokeBorder(Color.white.opacity(0.35), lineWidth: 0.6)
            row(h * 0.42, symbolTint: .white, text: .white)
        }
        .frame(width: w, height: h)
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.18), radius: size * 0.03, y: size * 0.015)
    }

    private var posterFace: some View {
        ZStack {
            shape.fill(RadialGradient(colors: [accent.opacity(0.9), accent.opacity(0.45), Color(white: 0.05)],
                                      center: .trailing, startRadius: 0, endRadius: w * 0.8))
            symbol(h * 0.95, tint: .white)
                .opacity(0.9)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .offset(x: h * 0.12)
            HStack {
                texts(.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, h * 0.2)
        }
        .frame(width: w, height: h)
        .clipShape(shape)
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.22), radius: size * 0.03, y: size * 0.015)
    }
}


/// Makes the Line art tile dark-mode (white lines and text), except with no tile behind it,
/// where it follows the dock so the lines stay easy to see.
struct DarkUnless: ViewModifier {
    let off: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if off { content } else { content.environment(\.colorScheme, .dark) }
    }
}

/// Customise > Design, when Line art is picked: thickness, line ends and the tile behind.
struct LineArtOptions: View {
    let kind: WidgetKind
    let look: WidgetLook
    @ObservedObject var looks = WidgetLooks.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Line").font(.caption).frame(width: 52, alignment: .leading)
                Slider(value: Binding(get: { look.lineWidth },
                                      set: { v in looks.update(kind) { $0.lineWidth = v.rounded() } }),
                       in: 4...20) {
                    EmptyView()
                } minimumValueLabel: {
                    Text("Thin").font(.caption)
                } maximumValueLabel: {
                    Text("Chunky").font(.caption)
                }
                Button {
                    looks.update(kind) { $0.lineWidth = 11 }
                } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .opacity(look.lineWidth == 11 ? 0 : 1)
                .help("Back to normal")
            }
            HStack(spacing: 14) {
                Picker("Ends", selection: Binding(get: { look.squareEnds },
                                                  set: { v in looks.update(kind) { $0.squareEnds = v } })) {
                    Text("Round").tag(false)
                    Text("Square").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
                Picker("Tile", selection: Binding(get: { look.lineTile },
                                                  set: { v in looks.update(kind) { $0.lineTile = v } })) {
                    ForEach(LineArtTile.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 230)
            }
            .font(.caption)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}
