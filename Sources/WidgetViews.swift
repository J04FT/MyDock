import SwiftUI
import AppKit

// MARK: - Dock tiles

/// The little live tile a widget shows in the dock.
struct WidgetTile: View {
    let kind: WidgetKind
    let size: CGFloat
    var wide = false
    let center: WidgetCenter
    /// Settings' design picker uses this to show the original look.
    var classicOnly = false
    @ObservedObject var icons = WidgetIcons.shared
    @ObservedObject var looks = WidgetLooks.shared

    var body: some View {
        let look = looks.look(for: kind)
        if !classicOnly && look.design != .classic {
            // A design you picked (Settings > Widgets > Customise): same live info, new look.
            // Wide widgets get the wide version of the design.
            StyledWidgetTile(kind: kind, size: size, center: center, look: look,
                             symbolOverride: wide ? nil : icons.icon(for: kind),
                             factor: wide ? kind.wideFactor : nil)
        } else if !wide, !classicOnly, let symbol = icons.icon(for: kind) {
            // You picked a plain icon for this widget.
            WidgetIconTile(kind: kind, symbol: symbol, size: size)
        } else {
            liveTile
        }
    }

    @ViewBuilder
    private var liveTile: some View {
        switch kind {
        case .music: MusicTile(m: center.music, size: size, wide: wide)
        case .timer: TimerTile(t: center.timer, size: size, wide: wide)
        case .events: EventsTile(e: center.events, size: size, wide: wide)
        case .weather: WeatherTile(w: center.weather, size: size, wide: wide)
        case .stats: StatsTile(s: center.stats, size: size, wide: wide)
        case .clock: ClockTile(c: center.clock, size: size, wide: wide)
        case .battery: BatteryTile(b: center.battery, size: size, wide: wide)
        case .today: TodayTile(t: center.today, size: size, wide: wide)
        case .actions: ActionsTile(a: center.actions, size: size, wide: wide)
        case .clipboard: ClipboardTile(c: center.clipboard, size: size, wide: wide)
        }
    }
}

/// The small square card: same size and corners as an app icon, with a soft
/// shine on top and a fine edge. Its colours follow the widget theme.
struct TileCard<Content: View>: View {
    let size: CGFloat
    var colorful: AnyShapeStyle = AnyShapeStyle(Color.gray)
    @ViewBuilder let content: () -> Content
    @Environment(\.widgetTheme) private var theme
    @Environment(\.colorScheme) private var system

    var body: some View {
        let scheme = theme.scheme(system: system)
        let fill: AnyShapeStyle = theme == .colorful ? colorful
            : AnyShapeStyle(scheme == .dark ? Color(white: 0.06) : Color(white: 0.97))
        let inner = size * 0.84
        let shape = RoundedRectangle(cornerRadius: inner * 0.225, style: .continuous)
        ZStack {
            shape.fill(fill)
            content()
                .foregroundStyle(scheme == .dark ? Color.white : Color.black)
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.05), Color.clear],
                                      startPoint: .top, endPoint: .center))
                .allowsHitTesting(false)
        }
        .frame(width: inner, height: inner)
        .clipShape(shape)
        .overlay(shape.strokeBorder(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.07), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.22), radius: size * 0.03, y: size * 0.015)
        .environment(\.colorScheme, scheme)
        .frame(width: size, height: size)
    }
}

/// The wide card: a calm pill as tall as an icon, with room for real text.
struct WideCard<Content: View>: View {
    let size: CGFloat
    let factor: CGFloat
    var colorful: AnyShapeStyle = AnyShapeStyle(Color(white: 0.08))
    /// A colour to use instead (like the album's colour), softened to suit the theme.
    var tint: NSColor? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.widgetTheme) private var theme
    @Environment(\.colorScheme) private var system

    var body: some View {
        let scheme = theme.scheme(system: system)
        let h = size * 0.84
        let w = size * factor - size * 0.16
        // Same corners as an app icon, so it sits in the dock like one.
        let shape = RoundedRectangle(cornerRadius: h * 0.225, style: .continuous)
        ZStack {
            shape.fill(fill(scheme))
            content()
                .foregroundStyle(scheme == .dark ? Color.white : Color.black)
        }
        .frame(width: w, height: h)
        .clipShape(shape)
        .overlay(shape.strokeBorder(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: size * 0.03, y: size * 0.015)
        .environment(\.colorScheme, scheme)
        .frame(width: size * factor, height: size)
    }

    private func fill(_ scheme: ColorScheme) -> AnyShapeStyle {
        if let tint {
            return AnyShapeStyle(Color(nsColor: albumColour(tint, dark: scheme == .dark)))
        }
        if theme == .colorful { return colorful }
        return AnyShapeStyle(scheme == .dark ? Color(white: 0.06) : Color(white: 0.97))
    }

    /// A rich, solid colour from the album art (black for grey or white covers).
    private func albumColour(_ colour: NSColor, dark: Bool) -> NSColor {
        guard let c = colour.usingColorSpace(.sRGB) else { return dark ? .black : .white }
        if c.saturationComponent < 0.18 { return dark ? NSColor(white: 0.06, alpha: 1) : NSColor(white: 0.97, alpha: 1) }
        let rich = NSColor(hue: c.hueComponent, saturation: max(0.65, c.saturationComponent),
                           brightness: dark ? min(0.72, max(0.5, c.brightnessComponent)) : 0.95, alpha: 1)
        return readable(rich, dark: dark)
    }
}

/// Darkens (or lightens) a colour until white (or black) text on it is easy to read.
func readable(_ colour: NSColor, dark: Bool) -> NSColor {
    func channel(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    func luminance(_ c: NSColor) -> CGFloat {
        0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
    }
    guard var out = colour.usingColorSpace(.sRGB) else { return dark ? .black : .white }
    for _ in 0..<16 {
        let l = luminance(out)
        if dark ? l <= 0.08 : l >= 0.5 { break }
        out = out.blended(withFraction: 0.18, of: dark ? .black : .white)?.usingColorSpace(.sRGB) ?? out
    }
    return out
}

private struct MarqueeWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A song title that slides along to show the whole name when it's too long to fit:
/// it waits, scrolls to the end, waits, then slides back. It only moves while music
/// is playing and the title doesn't fit, so it costs nothing otherwise.
struct MarqueeText: View {
    let text: String
    let fontSize: CGFloat
    let scrolling: Bool
    @ObservedObject var m: MusicWidget
    @Environment(\.dockShowing) private var dockShowing

    private var font: Font { .system(size: fontSize, weight: .bold) }
    private var sizeKey: Int { Int((fontSize * 10).rounded()) }

    var body: some View {
        GeometryReader { g in
            let overflow = (m.titleWidths[sizeKey] ?? 0) - g.size.width
            Group {
                if scrolling && dockShowing && overflow > 1 {
                    PhaseAnimator([false, true]) { atEnd in
                        fullText.offset(x: atEnd ? -overflow : 0)
                    } animation: { atEnd in
                        atEnd ? .linear(duration: Double(overflow) / 22).delay(1.6)
                              : .easeInOut(duration: 0.6).delay(1.6)
                    }
                    .id(text)   // a new song starts again from the beginning
                } else {
                    Text(text).font(font).lineLimit(1).truncationMode(.tail)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: fontSize * 1.3)
        .background(alignment: .leading) {
            // Measures the full title without taking up any space.
            fullText.hidden()
                .background(GeometryReader { g in
                    Color.clear.preference(key: MarqueeWidthKey.self, value: g.size.width)
                })
        }
        .onPreferenceChange(MarqueeWidthKey.self) { w in
            if abs((m.titleWidths[sizeKey] ?? -10) - w) > 0.5 { m.titleWidths[sizeKey] = w }
        }
    }

    private var fullText: some View {
        Text(text).font(font).lineLimit(1).fixedSize()
    }
}

/// Play, pause and skip: big enough to hit easily, with a highlight under the pointer.
struct TransportButton: View {
    let symbol: String
    let size: CGFloat
    var main = false
    /// Smaller, wider buttons for the compact music widget.
    var compact = false
    /// Which button the pointer is over is kept in the music widget (not @State),
    /// so MyDock builds with just the Command Line Tools.
    @ObservedObject var m: MusicWidget
    let action: () -> Void
    private var hovering: Bool { m.hoveredButton == symbol }

    var body: some View {
        let side = max(28, size * 0.56)
        // Compact buttons are wide and short, so they're still easy to hit.
        let w = compact ? max(16, size * 0.29) : side
        let h = compact ? max(16, size * 0.27) : side
        let shape = RoundedRectangle(cornerRadius: h / 2, style: .continuous)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? (main ? max(8.5, size * 0.13) : max(7.5, size * 0.11))
                                            : (main ? max(14, size * 0.26) : max(11, size * 0.2)), weight: .heavy))
                .frame(width: w, height: h)
                .background(shape.fill(.primary.opacity(hovering ? 0.22 : (main && !compact ? 0.12 : 0))))
                .contentShape(shape)
        }
        .buttonStyle(DockButtonStyle())
        .onHover { on in
            if on { m.hoveredButton = symbol } else if m.hoveredButton == symbol { m.hoveredButton = nil }
        }
        .help(symbol.contains("backward") ? "Previous" : symbol.contains("forward") ? "Next" : "Play or pause")
    }
}

private func gradient(_ top: Color, _ bottom: Color) -> AnyShapeStyle {
    AnyShapeStyle(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
}

struct MusicTile: View {
    @ObservedObject var m: MusicWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.music.wideFactor,
                     colorful: gradient(Color(red: 1, green: 0.33, blue: 0.45), Color(red: 0.86, green: 0.1, blue: 0.3)),
                     tint: m.artColor) {
                // Compact: cover on the left, the song above small controls on the right.
                // Cover on the left; title on top; artist and small controls on one row below.
                HStack(spacing: size * 0.09) {
                    cover(size * 0.84 * 0.7)
                    VStack(alignment: .leading, spacing: size * 0.02) {
                        MarqueeText(text: m.hasTrack ? m.title : "Not playing",
                                    fontSize: max(8.5, size * 0.135),
                                    scrolling: m.hasTrack && m.isPlaying, m: m)
                        HStack(spacing: size * 0.04) {
                            Text(m.hasTrack ? m.artist : "Spotify or Music")
                                .font(.system(size: max(7.5, size * 0.11), weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 0)
                            HStack(spacing: 0) {
                                TransportButton(symbol: "backward.fill", size: size, compact: true, m: m) { m.previous() }
                                TransportButton(symbol: m.isPlaying ? "pause.fill" : "play.fill", size: size, main: true, compact: true, m: m) { m.playPause() }
                                TransportButton(symbol: "forward.fill", size: size, compact: true, m: m) { m.next() }
                            }
                            .disabled(!m.hasTrack)
                            .opacity(m.hasTrack ? 1 : 0.4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, size * 0.84 * 0.15)
                .padding(.trailing, size * 0.07)
            }
        } else {
            TileCard(size: size,
                     colorful: gradient(Color(red: 1, green: 0.33, blue: 0.45), Color(red: 0.86, green: 0.1, blue: 0.3))) {
                if let art = m.artwork {
                    Image(nsImage: art).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.36, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if m.hasTrack {
                    Image(systemName: m.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: size * 0.13, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: size * 0.28, height: size * 0.28)
                        .background(Circle().fill(.ultraThinMaterial))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.5))
                        .offset(x: -size * 0.06, y: -size * 0.06)
                }
            }
        }
    }

    private func cover(_ side: CGFloat) -> some View {
        Group {
            if let art = m.artwork {
                Image(nsImage: art).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Rectangle().fill(.quaternary)
                    Image(systemName: "music.note").font(.system(size: side * 0.4, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous))
    }
}

struct TimerTile: View {
    @ObservedObject var t: TimerWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.timer.wideFactor, colorful: AnyShapeStyle(Color.black)) {
                ZStack {
                    // A thin edge fills up (and empties) as the timer runs.
                    let h = size * 0.84
                    let edge = RoundedRectangle(cornerRadius: h * 0.225, style: .continuous).inset(by: size * 0.02)
                    if t.mode == .timer && !t.isIdle {
                        edge.trim(from: 0, to: t.progress)
                            .stroke(t.finished ? Color.red : Color.orange,
                                    style: StrokeStyle(lineWidth: size * 0.03, lineCap: .round))
                    }
                    VStack(spacing: -size * 0.01) {
                        Text(t.finished ? "Done" : (t.mode == .timer ? "Timer" : "Stopwatch"))
                            .font(.system(size: max(7.5, size * 0.1), weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(t.isIdle && t.mode == .timer ? "00:00" : timeText)
                            .font(.system(size: size * 0.3, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(t.finished ? AnyShapeStyle(Color.red) : AnyShapeStyle(.primary))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    .padding(.horizontal, size * 0.12)
                }
            }
        } else {
            // Small: black tile with a tiny label and big digits; the edge fills as it runs.
            TileCard(size: size, colorful: AnyShapeStyle(Color.black)) {
                ZStack {
                    let inner = size * 0.84
                    let edge = RoundedRectangle(cornerRadius: inner * 0.225, style: .continuous).inset(by: size * 0.025)
                    if t.mode == .timer && !t.isIdle {
                        edge.trim(from: 0, to: t.progress)
                            .stroke(t.finished ? Color.red : Color.orange,
                                    style: StrokeStyle(lineWidth: size * 0.035, lineCap: .round))
                    }
                    VStack(spacing: 0) {
                        Text(t.finished ? "Done" : (t.mode == .timer ? "Timer" : "Watch"))
                            .font(.system(size: max(7, size * 0.1), weight: .semibold))
                            .foregroundStyle(t.finished ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
                        Text(t.isIdle && t.mode == .timer ? "00:00" : timeText)
                            .font(.system(size: size * 0.2, weight: .bold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, size * 0.08)
                }
            }
        }
    }

    private var timeText: String { TimerWidget.format(t.mode == .timer ? t.remaining : t.elapsed) }
}

struct EventsTile: View {
    @ObservedObject var e: EventsWidget
    let size: CGFloat
    let wide: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.events.wideFactor, colorful: eventsColour) {
                HStack(spacing: size * 0.1) {
                    Capsule()
                        .fill(Color(nsColor: e.next?.color ?? .systemGray))
                        .frame(width: size * 0.045)
                        .padding(.vertical, size * 0.16)
                    VStack(alignment: .leading, spacing: size * 0.015) {
                        if let next = e.next {
                            Text("\(header(next)) · \(next.calendarName)")
                                .font(.system(size: max(7, size * 0.095), weight: .bold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(next.title)
                                .font(.system(size: max(8.5, size * 0.135), weight: .bold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(when(next))
                                .font(.system(size: max(7, size * 0.1), weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("UP NEXT")
                                .font(.system(size: max(7, size * 0.095), weight: .bold))
                                .foregroundStyle(.secondary)
                            Text("Nothing else today")
                                .font(.system(size: max(8.5, size * 0.135), weight: .bold))
                                .foregroundStyle(.primary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, size * 0.11)
            }
        } else {
            // Small: like a calendar page. The day in red, then the next event's time and name.
            TileCard(size: size, colorful: AnyShapeStyle(Color(white: 0.07))) {
                VStack(spacing: 0) {
                    if let next = e.next {
                        Text(dayLabel(next.start))
                            .font(.system(size: max(7, size * 0.1), weight: .heavy))
                            .foregroundStyle(Color(red: 1, green: 0.27, blue: 0.23))
                        Text(next.allDay ? "All day" : next.start.formatted(.dateTime.hour().minute()))
                            .font(.system(size: size * 0.17, weight: .bold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(.primary)
                        Text(next.title)
                            .font(.system(size: max(7, size * 0.095), weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        // Nothing coming up: a "you're free" look, so it doesn't copy the Today widget.
                        Text("UP NEXT")
                            .font(.system(size: max(7, size * 0.09), weight: .heavy))
                            .foregroundStyle(Color(red: 1, green: 0.27, blue: 0.23))
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.hierarchical)
                            .font(.system(size: size * 0.24, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.vertical, size * 0.01)
                        Text("Free")
                            .font(.system(size: max(7, size * 0.11), weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, size * 0.07)
            }
        }
    }

    /// "TODAY", "TMRW" or the weekday, short enough for the small tile.
    private func dayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "TODAY" }
        if Calendar.current.isDateInTomorrow(date) { return "TMRW" }
        return date.formatted(.dateTime.weekday(.abbreviated)).uppercased()
    }

    @Environment(\.widgetTheme) private var theme
    private var eventsColour: AnyShapeStyle {
        gradient(Color(red: 1, green: 0.36, blue: 0.33), Color(red: 0.85, green: 0.12, blue: 0.16))
    }
    private var accent: Color {
        theme == .colorful ? Color.white.opacity(0.85) : Color(red: 1, green: 0.23, blue: 0.19)
    }

    private func header(_ ev: EventsWidget.Event) -> String {
        if !ev.allDay && ev.start <= Date() { return "NOW" }
        if Calendar.current.isDateInToday(ev.start) { return "UP NEXT" }
        if Calendar.current.isDateInTomorrow(ev.start) { return "TOMORROW" }
        return ev.start.formatted(.dateTime.weekday(.wide)).uppercased()
    }

    private func when(_ ev: EventsWidget.Event) -> String {
        if ev.allDay { return "All day" }
        let time = ev.start.formatted(date: .omitted, time: .shortened)
        let mins = Int(ev.start.timeIntervalSinceNow / 60)
        if ev.start <= Date() { return "\(time) · now" }
        if mins < 60 { return "\(time) · in \(max(1, mins))m" }
        if mins < 24 * 60 { return "\(time) · in \(mins / 60)h \(mins % 60)m" }
        return time
    }
}

struct WeatherTile: View {
    @ObservedObject var w: WeatherWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.weather.wideFactor,
                     colorful: w.isDay ? gradient(Color(red: 0.2, green: 0.47, blue: 0.9), Color(red: 0.07, green: 0.27, blue: 0.7))
                                       : gradient(Color(red: 0.13, green: 0.17, blue: 0.4), Color(red: 0.04, green: 0.05, blue: 0.16))) {
                HStack(spacing: size * 0.1) {
                    Image(systemName: w.temperature == nil ? "cloud.sun.fill" : WeatherWidget.symbol(for: w.code, day: w.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: size * 0.3))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(w.placeName.isEmpty ? "Weather" : w.placeName)
                            .font(.system(size: max(7, size * 0.095), weight: .bold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(w.temperature.map { "\(Int($0.rounded()))°" } ?? "--°")
                            .font(.system(size: size * 0.22, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                        if let today = w.days.first {
                            Text("H \(Int(today.high.rounded()))°  L \(Int(today.low.rounded()))°")
                                .font(.system(size: max(7, size * 0.095), weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, size * 0.12)
            }
        } else {
            // Small: the weather symbol with the temperature under it, on a deep sky colour.
            TileCard(size: size,
                     colorful: AnyShapeStyle(w.isDay ? Color(red: 0.1, green: 0.32, blue: 0.72)
                                                     : Color(red: 0.05, green: 0.07, blue: 0.2))) {
                VStack(spacing: size * 0.005) {
                    Image(systemName: w.temperature == nil ? "cloud.sun.fill" : WeatherWidget.symbol(for: w.code, day: w.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: size * 0.24))
                    Text(w.temperature.map { "\(Int($0.rounded()))°" } ?? "--°")
                        .font(.system(size: size * 0.17, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                }
            }
        }
    }
}

struct StatsTile: View {
    @ObservedObject var s: StatsWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.stats.wideFactor,
                     colorful: gradient(Color(white: 0.22), Color(white: 0.08))) {
                HStack(spacing: size * 0.1) {
                    gauge(s.cpu, "CPU", .green)
                    gauge(s.memory, "MEM", .cyan)
                    if let b = s.battery {
                        gauge(b, s.charging ? "CHG" : "BAT", b < 0.2 ? .red : .yellow)
                    } else {
                        gauge(s.disk, "DISK", .purple)
                    }
                }
            }
        } else {
            // Small: two rings, processor outside and memory inside, with the processor % in the middle.
            TileCard(size: size, colorful: AnyShapeStyle(Color.black)) {
                ZStack {
                    ring(s.cpu, .green, diameter: size * 0.6)
                    ring(s.memory, .cyan, diameter: size * 0.43)
                    VStack(spacing: -size * 0.01) {
                        Text("\(Int((s.cpu * 100).rounded()))")
                            .font(.system(size: size * 0.12, weight: .bold, design: .rounded).monospacedDigit())
                        Text("CPU")
                            .font(.system(size: size * 0.06, weight: .heavy))
                            .opacity(0.6)
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
    }

    private func ring(_ value: Double, _ color: Color, diameter: CGFloat) -> some View {
        let line = size * 0.055
        return ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: line)
            Circle().trim(from: 0, to: max(0.02, min(1, value)))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: diameter, height: diameter)
    }

    private func gauge(_ value: Double, _ label: String, _ color: Color, scale: CGFloat = 1) -> some View {
        let d = size * 0.5 * scale
        return ZStack {
            Circle().stroke(.quaternary, lineWidth: size * 0.05)
            Circle().trim(from: 0, to: max(0.02, min(1, value)))
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: d * 0.3, weight: .bold).monospacedDigit())
                Text(label)
                    .font(.system(size: d * 0.19, weight: .bold))
                    .opacity(0.7)
            }
            .foregroundStyle(.primary)
        }
        .frame(width: d, height: d)
    }
}

// MARK: - Popup panels

/// How big each widget's popup is.
func widgetPanelSize(_ kind: WidgetKind) -> NSSize {
    switch kind {
    case .music: return NSSize(width: 330, height: 225)
    case .timer: return NSSize(width: 300, height: 290)
    case .events: return NSSize(width: 320, height: 400)
    case .weather: return NSSize(width: 320, height: 450)
    case .stats: return NSSize(width: 300, height: 270)
    case .clock: return NSSize(width: 300, height: 330)
    case .battery: return NSSize(width: 280, height: 220)
    case .today: return NSSize(width: 300, height: 320)
    case .actions: return NSSize(width: 300, height: 240)
    case .clipboard: return NSSize(width: 320, height: 360)
    }
}

/// The glass bubble a widget's popup sits in (same look as stacks).
struct PopupChrome<Content: View>: View {
    @ObservedObject var state: StackPopupState
    let title: String
    /// The spot (as a share of the popup's size) it grows out of: the icon.
    let growFrom: UnitPoint
    let look: DockLook
    /// Squeeze the contents to fit when there isn't room (widget popups).
    var squeezeToFit = false
    /// The popup style (Styled, Glass, Line art…). Stacks keep the dock's look.
    var skin = PopupSkin()
    /// Remembers how tall the contents want to be (made once per popup).
    @ObservedObject var fit = FitMeasure()
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 10) {
                Text(title)
                    .font(skin.style == .poster ? skin.text(20, bold: true) : skin.text(15, bold: true))
                    .frame(maxWidth: .infinity, alignment: skin.style == .dock ? .center : .leading)
                if squeezeToFit {
                    FitToSpace(fit: fit, content: content)
                } else {
                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .padding(16)
            .frame(width: geo.size.width, height: geo.size.height)
            .background(PopupBackground(skin: skin, look: look))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .environment(\.popupSkin, skin)
            .modifier(DarkUnless(off: skin.style == .dock))
            .modifier(PopupReveal(shown: state.shown, anchor: growFrom))
        }
    }
}

/// A round button for the popups.
struct PillButton: View {
    let title: String
    var symbol: String? = nil
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                if !title.isEmpty { Text(title) }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(prominent ? Color.accentColor : Color.primary.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(DockButtonStyle())
    }
}

struct WidgetPanel: View {
    let kind: WidgetKind
    let center: WidgetCenter
    let openSettings: () -> Void
    var close: () -> Void = {}

    var body: some View {
        switch kind {
        case .music: RichMusicPanel(m: center.music)
        case .timer: TimerPanel(t: center.timer)
        case .events: RichEventsPanel(e: center.events)
        case .weather: RichWeatherPanel(w: center.weather, openSettings: openSettings)
        case .stats: StatsPanel(s: center.stats)
        case .clock: ClockPanel(c: center.clock)
        case .battery: BatteryPanel(b: center.battery)
        case .today: TodayPanel(t: center.today)
        case .actions: ActionsPanel(a: center.actions)
        case .clipboard: ClipboardPanel(c: center.clipboard, close: close)
        }
    }
}

struct MusicPanel: View {
    @ObservedObject var m: MusicWidget

    var body: some View {
        if m.hasTrack {
            HStack(spacing: 14) {
                Group {
                    if let art = m.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            Color.pink.opacity(0.5)
                            Image(systemName: "music.note").font(.system(size: 30)).foregroundStyle(.white)
                        }
                    }
                }
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(m.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(m.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: 18) {
                        control("backward.fill") { m.previous() }
                        control(m.isPlaying ? "pause.fill" : "play.fill", big: true) { m.playPause() }
                        control("forward.fill") { m.next() }
                    }
                    .padding(.top, 6)
                    Button("Open \(m.playerName)") { m.openPlayer() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note").font(.system(size: 26)).foregroundStyle(.secondary)
                Text("Nothing playing.\nPlay something in Spotify or Music.")
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func control(_ symbol: String, big: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: big ? 22 : 16, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(DockButtonStyle())
    }
}

struct TimerPanel: View {
    @ObservedObject var t: TimerWidget

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                PillButton(title: "Timer", prominent: t.mode == .timer) { t.switchMode(.timer) }
                PillButton(title: "Stopwatch", prominent: t.mode == .stopwatch) { t.switchMode(.stopwatch) }
            }
            Text(t.mode == .timer ? TimerWidget.format(t.remaining) : TimerWidget.format(t.elapsed, tenths: true))
                .font(.system(size: 40, weight: .light).monospacedDigit())
                .foregroundStyle(t.finished ? Color.red : Color.primary)
            if t.mode == .timer && !t.running {
                let presets = t.presets
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(presets, id: \.self) { mins in
                        PillButton(title: mins == 60 ? "1 hr" : "\(Int(mins)) min") { t.startTimer(minutes: mins) }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                PillButton(title: "Reset", symbol: "arrow.counterclockwise") { t.reset() }
                PillButton(title: t.running ? "Pause" : "Start", symbol: t.running ? "pause.fill" : "play.fill",
                           prominent: true) { t.toggle() }
            }
        }
    }
}

struct EventsPanel: View {
    @ObservedObject var e: EventsWidget

    var body: some View {
        if e.allowed == false {
            VStack(spacing: 10) {
                Text("MyDock needs permission to see your calendars.")
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                PillButton(title: "Open Privacy Settings", prominent: true) { e.openPrivacySettings() }
            }
        } else if e.events.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "calendar").font(.system(size: 26)).foregroundStyle(.secondary)
                Text("Nothing coming up in the next few days.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                PillButton(title: "Open Calendar") { e.openCalendar() }
            }
        } else {
            VStack(spacing: 8) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(e.events) { ev in row(ev) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                PillButton(title: "Open Calendar") { e.openCalendar() }
            }
        }
    }

    private func row(_ ev: EventsWidget.Event) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: ev.color)).frame(width: 4, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(ev.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(when(ev)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private func when(_ ev: EventsWidget.Event) -> String {
        let cal = Calendar.current
        let day = cal.isDateInToday(ev.start) ? "Today" : cal.isDateInTomorrow(ev.start) ? "Tomorrow"
            : ev.start.formatted(.dateTime.weekday(.wide))
        if ev.allDay { return "\(day), all day" }
        return "\(day), \(ev.start.formatted(date: .omitted, time: .shortened)) – \(ev.end.formatted(date: .omitted, time: .shortened))"
    }
}

struct WeatherPanel: View {
    @ObservedObject var w: WeatherWidget
    let openSettings: () -> Void

    var body: some View {
        if w.city.trimmingCharacters(in: .whitespaces).isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "location").font(.system(size: 24)).foregroundStyle(.secondary)
                Text("Choose your town in MyDock Settings.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                PillButton(title: "Open Settings", prominent: true, action: openSettings)
            }
        } else if let temp = w.temperature {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: WeatherWidget.symbol(for: w.code, day: w.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 40))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Int(temp.rounded()))\(w.unitSymbol)").font(.system(size: 30, weight: .light))
                        Text("\(w.placeName) · \(WeatherWidget.describe(w.code))")
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Divider()
                ForEach(Array(w.days.prefix(w.daysShown))) { d in
                    HStack {
                        Text(d.name).font(.system(size: 12, weight: .medium)).frame(width: 50, alignment: .leading)
                        Image(systemName: WeatherWidget.symbol(for: d.code))
                            .symbolRenderingMode(.multicolor)
                            .frame(width: 28)
                        Spacer()
                        Text("\(Int(d.low.rounded()))°").foregroundStyle(.secondary).font(.system(size: 12).monospacedDigit())
                        Text("\(Int(d.high.rounded()))°").font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
        } else {
            Text(w.failed ? "Couldn't get the weather for “\(w.city)”. Check the town name in Settings." : "Loading…")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

struct StatsPanel: View {
    @ObservedObject var s: StatsWidget

    var body: some View {
        VStack(spacing: 12) {
            if s.shown.contains("cpu") {
                meter("Processor", s.cpu, "\(Int((s.cpu * 100).rounded()))%", .green)
            }
            if s.shown.contains("memory") {
                meter("Memory", s.memory, String(format: "%.1f of %.0f GB", s.memoryUsedGB, s.memoryTotalGB), .blue)
            }
            if s.shown.contains("disk") {
                meter("Disk", s.disk, String(format: "%.0f GB free", s.diskFreeGB), .purple)
            }
            if s.shown.contains("battery"), let b = s.battery {
                meter(s.charging ? "Battery (charging)" : "Battery", b, "\(Int((b * 100).rounded()))%",
                      b < 0.2 ? .red : .green)
            }
            Spacer(minLength: 0)
            PillButton(title: "Open Activity Monitor") { s.openActivityMonitor() }
        }
    }

    private func meter(_ name: String, _ value: Double, _ text: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(text).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule().fill(color).frame(width: g.size.width * max(0.02, min(1, value)))
                }
            }
            .frame(height: 6)
        }
    }
}


// MARK: - Clock

/// A clock face with hour and minute hands.
struct ClockFace: View {
    let date: Date
    let diameter: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let cal = Calendar.current
        let h = Double(cal.component(.hour, from: date) % 12)
        let m = Double(cal.component(.minute, from: date))
        let ink: Color = scheme == .dark ? .white : .black
        ZStack {
            Circle().fill(scheme == .dark ? Color(white: 0.12) : Color.white)
            ForEach(0..<12, id: \.self) { i in
                Capsule()
                    .fill(ink.opacity(i % 3 == 0 ? 0.9 : 0.35))
                    .frame(width: diameter * (i % 3 == 0 ? 0.035 : 0.02), height: diameter * 0.08)
                    .offset(y: -diameter * 0.4)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            hand(angle: (h + m / 60) * 30, length: 0.24, width: 0.055, colour: ink)
            hand(angle: m * 6, length: 0.36, width: 0.035, colour: ink)
            Circle().fill(Color.orange).frame(width: diameter * 0.07, height: diameter * 0.07)
        }
        .frame(width: diameter, height: diameter)
    }

    private func hand(angle: Double, length: CGFloat, width: CGFloat, colour: Color) -> some View {
        Capsule()
            .fill(colour)
            .frame(width: diameter * width, height: diameter * length)
            .offset(y: -diameter * length / 2)
            .rotationEffect(.degrees(angle))
    }
}

struct ClockTile: View {
    @ObservedObject var c: ClockWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.clock.wideFactor,
                     colorful: gradient(Color(white: 0.2), Color(white: 0.05))) {
                HStack(spacing: size * 0.12) {
                    ClockFace(date: c.now, diameter: size * 0.6)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.time(c.now))
                            .font(.system(size: size * 0.22, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(c.now.formatted(.dateTime.weekday(.wide)))
                            .font(.system(size: max(7, size * 0.1), weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, size * 0.1)
            }
        } else {
            TileCard(size: size, colorful: AnyShapeStyle(Color.black)) {
                ClockFace(date: c.now, diameter: size * 0.7)
            }
        }
    }
}

struct ClockPanel: View {
    @ObservedObject var c: ClockWidget

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                ClockFace(date: c.now, diameter: 70)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.time(c.now))
                        .font(.system(size: 30, weight: .light).monospacedDigit())
                    Text(c.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Divider()
            ForEach(c.places.filter { $0.zone != TimeZone.current.identifier }, id: \.zone) { place in
                row(place.name, zone: TimeZone(identifier: place.zone) ?? .current)
            }
            Spacer(minLength: 0)
            PillButton(title: "Open Clock") { c.openClockApp() }
        }
    }

    private func row(_ name: String, zone: TimeZone) -> some View {
        let diff = (zone.secondsFromGMT(for: c.now) - TimeZone.current.secondsFromGMT(for: c.now)) / 3600
        return HStack {
            Text(name).font(.system(size: 12, weight: .medium))
            Text(diff == 0 ? "same time" : diff > 0 ? "+\(diff) hrs" : "\(diff) hrs")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Text(c.time(c.now, zone: zone)).font(.system(size: 13, weight: .semibold).monospacedDigit())
        }
    }
}

// MARK: - Battery

struct BatteryTile: View {
    @ObservedObject var b: BatteryWidget
    let size: CGFloat
    let wide: Bool

    private var colour: Color {
        guard let l = b.level else { return .gray }
        if b.charging || b.pluggedIn { return .green }
        return l < 0.2 ? .red : l < 0.4 ? .yellow : .green
    }
    private var percent: String { b.level.map { "\(Int(($0 * 100).rounded()))%" } ?? "--" }

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.battery.wideFactor,
                     colorful: gradient(Color(white: 0.2), Color(white: 0.05))) {
                HStack(spacing: size * 0.12) {
                    ring(diameter: size * 0.56)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(percent)
                            .font(.system(size: size * 0.22, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(status)
                            .font(.system(size: max(7, size * 0.095), weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, size * 0.1)
            }
        } else {
            TileCard(size: size, colorful: AnyShapeStyle(Color.black)) {
                ZStack {
                    ring(diameter: size * 0.6)
                    VStack(spacing: 0) {
                        if b.charging || b.pluggedIn {
                            Image(systemName: "bolt.fill").font(.system(size: size * 0.1)).foregroundStyle(colour)
                        }
                        Text(b.level.map { "\(Int(($0 * 100).rounded()))" } ?? "--")
                            .font(.system(size: size * 0.14, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    private var status: String {
        if b.level == nil { return "No battery" }
        if b.charging { return b.minutesLeft.map { "Full in \(BatteryPanel.time($0))" } ?? "Charging" }
        if b.pluggedIn { return "Plugged in" }
        return b.minutesLeft.map { "\(BatteryPanel.time($0)) left" } ?? "On battery"
    }

    private func ring(diameter: CGFloat) -> some View {
        let line = size * 0.06
        return ZStack {
            Circle().stroke(colour.opacity(0.22), lineWidth: line)
            Circle().trim(from: 0, to: max(0.02, min(1, b.level ?? 0)))
                .stroke(colour, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: diameter, height: diameter)
    }
}

struct BatteryPanel: View {
    @ObservedObject var b: BatteryWidget

    static func time(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
    }

    var body: some View {
        VStack(spacing: 12) {
            if let level = b.level {
                Text("\(Int((level * 100).rounded()))%")
                    .font(.system(size: 40, weight: .light).monospacedDigit())
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.12))
                        Capsule().fill(level < 0.2 && !b.pluggedIn ? Color.red : Color.green)
                            .frame(width: g.size.width * max(0.02, min(1, level)))
                    }
                }
                .frame(height: 8)
                Text(b.charging ? (b.minutesLeft.map { "Charging, full in \(Self.time($0))" } ?? "Charging")
                     : b.pluggedIn ? "Plugged in, not charging"
                     : (b.minutesLeft.map { "About \(Self.time($0)) left" } ?? "On battery"))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                Image(systemName: "powerplug").font(.system(size: 26)).foregroundStyle(.secondary)
                Text("This Mac doesn't have a battery.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            PillButton(title: "Battery Settings") { b.openSettings() }
        }
    }
}

// MARK: - Today

struct TodayTile: View {
    @ObservedObject var t: TodayWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.today.wideFactor,
                     colorful: gradient(Color(red: 0.95, green: 0.27, blue: 0.23), Color(red: 0.75, green: 0.12, blue: 0.12))) {
                HStack(spacing: size * 0.12) {
                    Text(t.date.formatted(.dateTime.day()))
                        .font(.system(size: size * 0.4, weight: .light, design: .rounded))
                        .foregroundStyle(.primary)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.date.formatted(.dateTime.weekday(.wide)))
                            .font(.system(size: size * 0.15, weight: .bold))
                            .foregroundStyle(.primary)
                        Text(t.date.formatted(.dateTime.month(.wide).year()))
                            .font(.system(size: max(7, size * 0.1), weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, size * 0.12)
            }
        } else {
            // Like the Calendar app's icon: the day in red, the date big underneath.
            TileCard(size: size, colorful: AnyShapeStyle(Color.white)) {
                VStack(spacing: -size * 0.03) {
                    Text(t.date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(.system(size: size * 0.12, weight: .semibold))
                        .foregroundStyle(Color.red)
                    Text(t.date.formatted(.dateTime.day()))
                        .font(.system(size: size * 0.38, weight: .light))
                        .foregroundStyle(.primary)
                }
            }
            .environment(\.colorScheme, .light)
        }
    }
}

struct TodayPanel: View {
    @ObservedObject var t: TodayWidget

    var body: some View {
        let cal = Calendar.current
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        let heads = Array(symbols[first...] + symbols[..<first])
        VStack(spacing: 10) {
            Text(t.date.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(heads.indices, id: \.self) { i in
                    Text(heads[i]).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
                let grid = t.monthGrid()
                ForEach(grid.indices, id: \.self) { i in
                    if let day = grid[i] {
                        let isToday = cal.isDate(day, inSameDayAs: t.date)
                        Text(day.formatted(.dateTime.day()))
                            .font(.system(size: 12, weight: isToday ? .bold : .regular).monospacedDigit())
                            .foregroundStyle(isToday ? Color.white : Color.primary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(isToday ? Color.red : Color.clear))
                    } else {
                        Color.clear.frame(width: 26, height: 26)
                    }
                }
            }
            Spacer(minLength: 0)
            PillButton(title: "Open Calendar") { t.openCalendar() }
        }
    }
}

// MARK: - Quick Actions

struct ActionsTile: View {
    @ObservedObject var a: ActionsWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.actions.wideFactor,
                     colorful: gradient(Color(red: 0.36, green: 0.3, blue: 0.95), Color(red: 0.2, green: 0.14, blue: 0.7))) {
                HStack(spacing: size * 0.08) {
                    ForEach(Array(a.shown.prefix(3)), id: \.self) { action in
                        Button { a.run(action) } label: {
                            Image(systemName: action.symbol)
                                .font(.system(size: size * 0.2, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: size * 0.62, height: size * 0.62)
                                .background(Circle().fill(Color.primary.opacity(0.14)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(DockButtonStyle())
                        .help(action.title)
                    }
                }
            }
        } else {
            TileCard(size: size, colorful: gradient(Color(red: 0.42, green: 0.36, blue: 1), Color(red: 0.24, green: 0.16, blue: 0.75))) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.3, weight: .semibold))
            }
        }
    }
}

struct ActionsPanel: View {
    @ObservedObject var a: ActionsWidget

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                ForEach(a.shown, id: \.self) { action in
                    Button { a.run(action) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: action.symbol)
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 46, height: 46)
                                .background(Circle().fill(Color.primary.opacity(0.12)))
                            Text(action.title).font(.system(size: 11)).lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(DockButtonStyle())
                }
            }
            Spacer(minLength: 0)
            Text("Dark Mode and Lock Screen use System Events, so macOS may ask once.")
                .font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}


/// How tall a popup's contents want to be.
final class FitMeasure: ObservableObject {
    @Published var height: CGFloat = 0
}

private struct FitHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Shows a popup's contents normally when they fit. When there's less room than
/// they need (a smaller popup, or lots of rows), they're squeezed down to fit
/// instead of being cut off.
struct FitToSpace<Content: View>: View {
    @ObservedObject var fit: FitMeasure
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { g in
            let squeeze = fit.height > g.size.height + 0.5 ? max(0.4, g.size.height / fit.height) : 1
            content()
                .frame(width: g.size.width / squeeze, height: g.size.height / squeeze, alignment: .top)
                .scaleEffect(squeeze, anchor: .topLeading)
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .background(alignment: .topLeading) {
                    // An invisible copy, measured at its natural height.
                    content()
                        .frame(width: g.size.width)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .background(GeometryReader { m in
                            Color.clear.preference(key: FitHeightKey.self, value: m.size.height)
                        })
                }
        }
        .onPreferenceChange(FitHeightKey.self) { h in
            if abs(fit.height - h) > 0.5 { fit.height = h }
        }
    }
}


// MARK: - Clipboard

struct ClipboardTile: View {
    @ObservedObject var c: ClipboardWidget
    let size: CGFloat
    let wide: Bool

    var body: some View {
        if wide {
            WideCard(size: size, factor: WidgetKind.clipboard.wideFactor,
                     colorful: gradient(Color(red: 0.15, green: 0.55, blue: 0.5), Color(red: 0.05, green: 0.32, blue: 0.3))) {
                HStack(spacing: size * 0.1) {
                    Image(systemName: "doc.on.clipboard.fill").font(.system(size: size * 0.24))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Last copied")
                            .font(.system(size: max(7, size * 0.095), weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(c.clips.first?.title ?? "Nothing yet")
                            .font(.system(size: size * 0.13, weight: .semibold))
                            .lineLimit(2)
                            .foregroundStyle(.primary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, size * 0.12)
            }
        } else {
            TileCard(size: size, colorful: gradient(Color(red: 0.2, green: 0.62, blue: 0.56), Color(red: 0.06, green: 0.36, blue: 0.33))) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: size * 0.3))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !c.clips.isEmpty {
                        Text("\(c.clips.count)")
                            .font(.system(size: size * 0.12, weight: .bold).monospacedDigit())
                            .padding(.horizontal, size * 0.05)
                            .background(Capsule().fill(Color.black.opacity(0.35)))
                            .padding(size * 0.08)
                    }
                }
            }
        }
    }
}

struct ClipboardPanel: View {
    @ObservedObject var c: ClipboardWidget
    let close: () -> Void

    var body: some View {
        if c.clips.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard").font(.system(size: 26)).foregroundStyle(.secondary)
                Text("Copy something and it'll show up here.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        } else {
            VStack(spacing: 8) {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(c.clips) { clip in
                            Button {
                                close()
                                c.paste(clip)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: clip.files.isEmpty ? "text.alignleft" : "doc")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16)
                                    Text(clip.title)
                                        .font(.system(size: 12))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(DockButtonStyle())
                        }
                    }
                }
                HStack {
                    Text("Click to paste").font(.system(size: 10)).foregroundStyle(.secondary)
                    Spacer()
                    PillButton(title: "Clear") { c.clear() }
                }
            }
        }
    }
}

