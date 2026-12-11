import SwiftUI
import AppKit
import Combine

/// Island popups: a black pill at the top middle of the screen (around the camera
/// notch, if your Mac has one) that shows what's playing, a running timer, and
/// short news like "Charging". Off unless you switch it on in Settings > Features.
/// It never takes clicks, so the menu bar under it keeps working.
final class IslandState: ObservableObject {
    enum Banner: Equatable {
        case song
        case timerDone
        case charger(on: Bool)
    }
    @Published var banner: Banner? = nil
    /// True for the Settings preview, which plays made-up examples.
    var demo = false
}

final class IslandController {
    private var panel: NSPanel?
    private let state = IslandState()
    private var watching = Set<AnyCancellable>()
    private var bannerWork: DispatchWorkItem?
    private weak var widgets: WidgetCenter?

    static let size = NSSize(width: 420, height: 120)

    func setEnabled(_ on: Bool, widgets: WidgetCenter) {
        self.widgets = widgets
        if on { show(widgets) } else { hide() }
        widgets.islandNeedsData = on
    }

    private func show(_ widgets: WidgetCenter) {
        guard panel == nil, let screen = NSScreen.screens.first else { return }
        let f = screen.frame
        let frame = NSRect(x: f.midX - Self.size.width / 2, y: f.maxY - Self.size.height,
                           width: Self.size.width, height: Self.size.height)
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let notch = screen.safeAreaInsets.top
        let view = IslandView(state: state, music: widgets.music, timer: widgets.timer, battery: widgets.battery,
                              barHeight: notch > 0 ? notch : max(24, f.maxY - screen.visibleFrame.maxY))
        p.contentView = NSHostingView(rootView: view)
        p.setFrame(frame, display: true)
        p.orderFrontRegardless()
        panel = p

        // News worth popping open for.
        widgets.music.$title.removeDuplicates().dropFirst()
            .sink { [weak self] title in if !title.isEmpty { self?.pop(.song, for: 4) } }
            .store(in: &watching)
        widgets.timer.$finished.removeDuplicates()
            .sink { [weak self] done in if done { self?.pop(.timerDone, for: 5) } }
            .store(in: &watching)
        widgets.battery.$pluggedIn.removeDuplicates().dropFirst()
            .sink { [weak self] on in
                if widgets.battery.level != nil { self?.pop(.charger(on: on), for: 3) }
            }
            .store(in: &watching)
    }

    private func hide() {
        watching.removeAll()
        bannerWork?.cancel()
        panel?.orderOut(nil)
        panel = nil
        state.banner = nil
    }

    private func pop(_ banner: IslandState.Banner, for seconds: Double) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { state.banner = banner }
        bannerWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) { self?.state.banner = nil }
        }
        bannerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

/// The pill itself: small while something's going on, bigger for a moment for news.
struct IslandView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var music: MusicWidget
    @ObservedObject var timer: TimerWidget
    @ObservedObject var battery: BatteryWidget
    let barHeight: CGFloat

    private var timerRunning: Bool { timer.mode == .timer && timer.running }
    private var playing: Bool { music.isPlaying && music.hasTrack }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let banner = state.banner {
                    expanded(banner)
                } else if timerRunning {
                    compact { Image(systemName: "timer").foregroundStyle(.orange) } trailing: {
                        Text(TimerWidget.format(timer.remaining)).foregroundStyle(.orange).monospacedDigit()
                    }
                } else if playing {
                    compact { art(18) } trailing: { Bars(playing: true, colour: artColour) }
                } else {
                    // Nothing to show: a pill the size of the notch, so it vanishes into it.
                    Capsule().fill(Color.black).frame(width: 190, height: barHeight).opacity(0)
                }
            }
            .background(
                UnevenRoundedRectangle(bottomLeadingRadius: state.banner == nil ? barHeight / 2 : 26,
                                       bottomTrailingRadius: state.banner == nil ? barHeight / 2 : 26,
                                       style: .continuous)
                    .fill(Color.black)
                    .opacity(state.banner == nil && !timerRunning && !playing ? 0 : 1)
            )
            Spacer(minLength: 0)
        }
        .frame(width: IslandController.size.width, height: IslandController.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var artColour: Color { music.artColor.map { Color(nsColor: $0) } ?? .green }

    private func compact<L: View, T: View>(@ViewBuilder _ leading: () -> L, @ViewBuilder trailing: () -> T) -> some View {
        HStack {
            leading()
            Spacer()
            trailing()
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 12)
        .frame(width: 250, height: barHeight)
    }

    private func art(_ side: CGFloat) -> some View {
        Group {
            if let image = music.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack { Color.pink; Image(systemName: "music.note").font(.system(size: side * 0.5)) }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.25, style: .continuous))
    }

    @ViewBuilder
    private func expanded(_ banner: IslandState.Banner) -> some View {
        HStack(spacing: 12) {
            switch banner {
            case .song:
                art(48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(music.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Bars(playing: music.isPlaying, colour: artColour)
            case .timerDone:
                Image(systemName: "timer").font(.system(size: 26)).foregroundStyle(.orange)
                Text("Timer done").font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 0)
            case .charger(let on):
                Image(systemName: on ? "bolt.fill" : "powerplug")
                    .font(.system(size: 22)).foregroundStyle(on ? .green : .secondary)
                Text(on ? "Charging" : "On battery").font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 0)
                if let level = battery.level {
                    Text("\(Int((level * 100).rounded()))%").font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(on ? .green : .primary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, barHeight)
        .padding(.bottom, 14)
        .frame(width: 380)
    }
}

/// Little bouncing sound bars (still when paused).
struct Bars: View {
    let playing: Bool
    let colour: Color

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(colour)
                    .frame(width: 3, height: 12)
                    .phaseAnimator(playing ? [0.35, 1.0] : [0.35]) { bar, h in
                        bar.scaleEffect(y: h, anchor: .center)
                    } animation: { _ in
                        .easeInOut(duration: 0.28 + Double(i) * 0.07)
                    }
            }
        }
        .frame(height: 14)
    }
}

/// Settings preview: plays a made-up song, then a timer, then charging news, so
/// you can see what the island looks like before switching it on.
struct IslandPreview: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.2, green: 0.3, blue: 0.55), Color(red: 0.45, green: 0.25, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.ultraThinMaterial).frame(height: 24)
            PhaseAnimator([0, 1, 2, 3, 4]) { step in
                pill(step)
            } animation: { _ in
                .spring(response: 0.45, dampingFraction: 0.75).delay(1.6)
            }
        }
        .frame(height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func pill(_ step: Int) -> some View {
        let big = step == 1 || step == 3
        Group {
            switch step {
            case 1:
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10).fill(Color.pink.gradient).frame(width: 44, height: 44)
                        .overlay(Image(systemName: "music.note").font(.system(size: 20)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New song starts").font(.system(size: 13, weight: .semibold))
                        Text("It pops open for a moment").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Bars(playing: true, colour: .pink)
                }
            case 2:
                HStack {
                    Image(systemName: "timer").foregroundStyle(.orange)
                    Spacer()
                    Text("4:59").foregroundStyle(.orange).monospacedDigit()
                }
            case 3:
                HStack(spacing: 12) {
                    Image(systemName: "bolt.fill").font(.system(size: 20)).foregroundStyle(.green)
                    Text("Charging").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("54%").font(.system(size: 14, weight: .semibold)).foregroundStyle(.green)
                }
            default:
                HStack {
                    RoundedRectangle(cornerRadius: 4).fill(Color.pink.gradient).frame(width: 16, height: 16)
                    Spacer()
                    Bars(playing: true, colour: .pink)
                }
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, big ? 18 : 12)
        .padding(.top, big ? 26 : 0)
        .padding(.bottom, big ? 12 : 0)
        .frame(width: big ? 330 : 220, height: big ? 86 : 24)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: big ? 24 : 12, bottomTrailingRadius: big ? 24 : 12,
                                           style: .continuous).fill(Color.black))
    }
}
