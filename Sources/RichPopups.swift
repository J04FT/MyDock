import SwiftUI
import AppKit

// ======================= Rich popups for Music, Up Next and Weather =======================
// Bigger, richer popups: artwork and a song scrubber, events grouped by day, and a full
// weather card. They draw in the popup style you pick (PopupStyles.swift).

struct RichMusicPanel: View {
    @ObservedObject var m: MusicWidget
    @Environment(\.popupSkin) private var skin

    var body: some View {
        if m.hasTrack {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    artwork
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.title).font(skin.text(15, bold: true)).lineLimit(1)
                        Text(m.artist).font(skin.text(12)).foregroundStyle(.secondary).lineLimit(1)
                        Button { m.openPlayer() } label: {
                            Text(m.playerName).font(skin.text(10, bold: true))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Open \(m.playerName)")
                    }
                    Spacer(minLength: 0)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let pos = m.currentPosition(at: ctx.date)
                    HStack(spacing: 8) {
                        Text(Self.time(pos)).font(skin.text(10).monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .leading)
                        SkinProgress(fraction: m.duration > 0 ? pos / m.duration : 0) { m.seek(to: $0) }
                        Text(m.duration > 0 ? "-" + Self.time(m.duration - pos) : "")
                            .font(skin.text(10).monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                HStack(spacing: 22) {
                    SkinButton(symbol: "backward.fill") { m.previous() }
                    SkinButton(symbol: m.isPlaying ? "pause.fill" : "play.fill", big: true) { m.playPause() }
                    SkinButton(symbol: "forward.fill") { m.next() }
                }
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note").font(.system(size: 26)).foregroundStyle(.secondary)
                Text("Nothing playing.\nPlay something in Spotify or Music.")
                    .font(skin.text(12)).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var artwork: some View {
        Group {
            if let art = m.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    skin.accent.opacity(0.5)
                    Image(systemName: "music.note").font(.system(size: 26)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if skin.outlined {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(skin.accent, lineWidth: skin.lineWidth)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
    }

    static func time(_ s: Double) -> String {
        let t = max(0, Int(s.rounded()))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }
}

struct RichEventsPanel: View {
    @ObservedObject var e: EventsWidget
    @Environment(\.popupSkin) private var skin

    private struct DayGroup: Identifiable {
        let id: String
        let title: String
        let events: [EventsWidget.Event]
    }

    private var groups: [DayGroup] {
        let cal = Calendar.current
        var result: [DayGroup] = []
        for ev in e.events {
            let day = cal.startOfDay(for: max(ev.start, Date()))
            let key = "\(day.timeIntervalSince1970)"
            let title = cal.isDateInToday(day) ? "Today" : cal.isDateInTomorrow(day) ? "Tomorrow"
                : day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            if let i = result.firstIndex(where: { $0.id == key }) {
                result[i] = DayGroup(id: key, title: title, events: result[i].events + [ev])
            } else {
                result.append(DayGroup(id: key, title: title, events: [ev]))
            }
        }
        return result
    }

    var body: some View {
        if e.allowed == false {
            VStack(spacing: 10) {
                Text("MyDock needs permission to see your calendars.")
                    .font(skin.text(12)).multilineTextAlignment(.center)
                PillButton(title: "Open Privacy Settings", prominent: true) { e.openPrivacySettings() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if e.events.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "calendar").font(.system(size: 26)).foregroundStyle(.secondary)
                Text("Nothing coming up in the next few days.")
                    .font(skin.text(12)).foregroundStyle(.secondary)
                PillButton(title: "Open Calendar") { e.openCalendar() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(groups) { g in
                        Text(g.title).font(skin.text(12, bold: true)).foregroundStyle(.secondary)
                        ForEach(g.events) { ev in row(ev) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { e.openCalendar() }
        }
    }

    private func row(_ ev: EventsWidget.Event) -> some View {
        HStack(alignment: .top, spacing: 9) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(nsColor: ev.color))
                .frame(width: skin.outlined ? max(4, skin.lineWidth) : 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "calendar").font(.system(size: 9))
                    Text(ev.calendarName).lineLimit(1)
                }
                .font(skin.text(10)).foregroundStyle(.secondary)
                Text(ev.title).font(skin.text(13, bold: true)).lineLimit(2)
                Text(when(ev)).font(skin.text(11)).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func when(_ ev: EventsWidget.Event) -> String {
        if ev.allDay { return "All day" }
        let mins = Int(ev.end.timeIntervalSince(ev.start) / 60)
        let length = mins >= 60 ? (mins % 60 == 0 ? "\(mins / 60) hr" : "\(mins / 60) hr \(mins % 60) min") : "\(mins) min"
        return "\(ev.start.formatted(date: .omitted, time: .shortened)) – \(ev.end.formatted(date: .omitted, time: .shortened)) · \(length)"
    }
}

struct RichWeatherPanel: View {
    @ObservedObject var w: WeatherWidget
    let openSettings: () -> Void
    @Environment(\.popupSkin) private var skin

    var body: some View {
        if w.city.trimmingCharacters(in: .whitespaces).isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "location").font(.system(size: 24)).foregroundStyle(.secondary)
                Text("Choose your town in MyDock Settings.").font(skin.text(12)).foregroundStyle(.secondary)
                PillButton(title: "Open Settings", prominent: true, action: openSettings)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let temp = w.temperature {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Int(temp.rounded()))°").font(skin.text(44, bold: true))
                        if let f = w.feelsLike {
                            Text("Feels like \(Int(f.rounded()))°").font(skin.text(12)).foregroundStyle(.secondary)
                        }
                        Text("\(w.placeName) · \(WeatherWidget.describe(w.code))")
                            .font(skin.text(11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    icon(WeatherWidget.symbol(for: w.code, day: w.isDay), size: 46)
                }
                if w.showHourly && !w.hours.isEmpty {
                    line
                    HStack {
                        ForEach(w.hours) { h in
                            VStack(spacing: 5) {
                                Text(h.label).font(skin.text(11, bold: true))
                                icon(WeatherWidget.symbol(for: h.code, day: h.isDay), size: 18)
                                Text("\(Int(h.temp.rounded()))°").font(skin.text(11)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                if w.showDetails && (w.airQuality != nil || w.humidity != nil) {
                    line
                    if let aqi = w.airQuality {
                        detail("Air quality") {
                            HStack(spacing: 5) {
                                Text(WeatherWidget.airQualityName(aqi))
                                Circle().fill(WeatherWidget.airQualityColour(aqi)).frame(width: 8, height: 8)
                            }
                        }
                    }
                    if let hum = w.humidity {
                        detail("Humidity") {
                            HStack(spacing: 4) {
                                Text("\(Int(hum.rounded()))%")
                                Image(systemName: "drop.fill").foregroundStyle(.blue).font(.system(size: 10))
                            }
                        }
                    }
                }
                if !w.days.isEmpty {
                    line
                    HStack {
                        ForEach(Array(w.days.prefix(w.daysShown))) { d in
                            VStack(spacing: 5) {
                                Text(d.name).font(skin.text(11, bold: true)).lineLimit(1)
                                icon(WeatherWidget.symbol(for: d.code), size: 18)
                                Text("\(Int(d.high.rounded()))°").font(skin.text(12, bold: true))
                                Text("\(Int(d.low.rounded()))°").font(skin.text(10)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        } else {
            Text(w.failed ? "Couldn't get the weather for “\(w.city)”. Check the town name in Settings." : "Loading…")
                .font(skin.text(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Real colour weather symbols, or outlines in the widget's colour for Line art.
    @ViewBuilder
    private func icon(_ name: String, size: CGFloat) -> some View {
        if skin.outlined {
            Image(systemName: name.replacingOccurrences(of: ".fill", with: ""))
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(skin.accent)
        } else {
            Image(systemName: name)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: size))
        }
    }

    private var line: some View {
        Group {
            if skin.outlined {
                Capsule().fill(skin.accent.opacity(0.8)).frame(height: max(2, skin.lineWidth * 0.6))
            } else {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            }
        }
    }

    private func detail<V: View>(_ title: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack {
            Text(title).font(skin.text(12, bold: true))
            Spacer()
            value().font(skin.text(12, bold: true))
        }
    }
}
