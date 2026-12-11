import SwiftUI
import AppKit

/// Drives the moving demo on the Behaviour settings page. It's a simple clock
/// that ticks 60 times a second while the page is open. Kept in a class (not
/// @State) so MyDock builds with just the Command Line Tools.
final class PreviewAnimator: ObservableObject {
    /// Clock for the automatic demo (only runs while your mouse is outside the preview).
    @Published var time: Double = 0
    @Published var playing = true
    /// Always-running clock, used to time bounces you start by clicking.
    @Published var clock: Double = 0
    private var timer: Timer?
    private var last = Date()

    // MARK: Following your real mouse

    /// Where your mouse is inside the preview, or nil when it's outside (then the demo plays).
    @Published var mouse: CGPoint? = nil
    @Published var magnify: CGFloat = 0
    @Published var hide: CGFloat = 0
    @Published var popupProgress: CGFloat = 0
    var popupOpen = false
    var hiddenTarget = false
    /// Which icon you clicked last, and when.
    @Published var launchIndex: Int? = nil
    /// Magnification shown in the preview only (nil = same as your real setting).
    @Published var magnifyOverride: Bool? = nil
    var launchStart: Double = 0
    /// Icons you've clicked, which now show the open-app mark.
    @Published var opened: Set<Int> = []
    private var edgeTime: Double = 0
    private var awayTime: Double = 0

    // Set by the preview so the mouse logic knows your settings and the size.
    var ui: DockUIState?
    var autoHide = true
    var size: CGSize = .zero
    var barHeight: CGFloat = 50

    var interactive: Bool { mouse != nil }

    func start() {
        guard timer == nil else { return }
        last = Date()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        // .common keeps it moving while you drag a slider.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func replay() {
        time = 0
        playing = true
    }

    func mouseMoved(_ p: CGPoint) {
        // Only start fresh if you've been away for a while, so slipping off
        // the bottom edge and straight back in doesn't reset everything.
        if mouse == nil && clock - leftAt > 1.5 {
            // Fresh start when you come in: dock showing, nothing open.
            magnify = 0; hide = 0; hiddenTarget = false
            popupOpen = false; popupProgress = 0
            launchIndex = nil; opened = []
            edgeTime = 0; awayTime = 0
        }
        mouse = p
        lastMove = clock
        leaveAt = nil
    }

    /// When your mouse last moved over the preview.
    private var lastMove: Double = 0

    /// macOS sometimes says the mouse left for a moment while it's still inside
    /// (e.g. passing over an icon), so wait a little before going back to the demo.
    func mouseLeft() {
        // Leaving through the bottom is like pushing against the bottom of a real
        // screen: keep the pointer pinned to the edge instead of leaving.
        if let m = mouse, m.y >= size.height - 16 {
            mouse = CGPoint(x: m.x, y: size.height - 1)
            leaveAt = clock + 2.5
        } else {
            leaveAt = clock + 0.35
        }
    }

    /// When the preview last went back to the demo.
    private var leftAt: Double = -10
    /// When the dock last finished changing between shown and hidden.
    private var lastFlip: Double = -10

    private var leaveAt: Double? = nil

    private func reallyLeave() {
        leaveAt = nil
        leftAt = clock
        mouse = nil
        time = 0   // the demo starts again from the beginning
    }

    /// The top of the dock bar inside the preview.
    var dockTop: CGFloat { size.height - 8 - (ui?.edgeGap ?? 2) - barHeight }

    /// True when your mouse is over the (showing) dock.
    var overDock: Bool {
        guard let m = mouse else { return false }
        return m.y >= dockTop - 4 && !hiddenTarget && hide < 0.3
    }

    func click(slot: Int?, isCollection: Bool) {
        guard hide < 0.5 else { return }
        if isCollection {
            popupOpen.toggle()
        } else if let slot {
            popupOpen = false
            launchIndex = slot
            launchStart = clock
            opened.insert(slot)
        } else {
            popupOpen = false
        }
    }

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(last), 0.1)
        last = now
        clock += dt
        guard let ui else { if playing { time += dt }; return }
        let speed = max(0.25, ui.animationSpeed)

        // If the mouse stops sending moves (e.g. the window went to the back), go back to the demo.
        if let t = leaveAt, clock >= t { reallyLeave() }
        if leaveAt == nil, let m = mouse, clock - lastMove > 5, m.y < size.height - 16 { reallyLeave() }

        if let m = mouse {
            // Magnify while over the dock, at your grow speed.
            let target: CGFloat = overDock ? 1 : 0
            let step = CGFloat(dt / max(0.02, ui.magnifySpeed))
            if magnify < target { magnify = min(target, magnify + step) }
            else if magnify > target { magnify = max(target, magnify - step) }

            // Auto-hide with your show and hide delays.
            if autoHide {
                if hiddenTarget {
                    // Show zone: the bottom strip. Ignored just after hiding so it can't bounce.
                    let atEdge = m.y >= size.height - 14 && clock - lastFlip > 0.3
                    if atEdge { edgeTime += dt } else { edgeTime = 0 }
                    if edgeTime >= ui.showDelay { hiddenTarget = false; edgeTime = 0; lastFlip = clock }
                } else {
                    // Hide zone: well above the dock, and only once it has properly shown.
                    let away = m.y < dockTop - 12 && !popupOpen && hide == 0 && clock - lastFlip > 0.6
                    if away { awayTime += dt } else { awayTime = 0 }
                    if awayTime >= ui.hideDelay { hiddenTarget = true; awayTime = 0; lastFlip = clock }
                }
            } else {
                hiddenTarget = false
            }
            let slide = CGFloat(dt / max(0.02, ui.slideDuration))
            if hiddenTarget { hide = min(1, hide + slide) } else { hide = max(0, hide - slide) }
            if hide > 0.5 { popupOpen = false }

            // Popup opening and closing.
            let pop = CGFloat(dt * speed / 0.3)
            if popupOpen { popupProgress = min(1, popupProgress + pop) }
            else { popupProgress = max(0, popupProgress - pop * 1.5) }
        } else if playing {
            time += dt
        }
    }
}

/// One moment of the demo.
private struct DemoFrame {
    /// Pointer across the dock, 0 = left end, 1 = right end.
    var pointerX: CGFloat = 0.5
    /// Pointer height: 0 = on the dock, 1 = up on the desktop, -1 = at the bottom edge of the screen.
    var pointerY: CGFloat = 1
    /// 0 = icons flat, 1 = fully magnified.
    var magnify: CGFloat = 0
    /// 0 = dock showing, 1 = slid away.
    var hide: CGFloat = 0
    /// How high the opening app is bouncing, 0...1.
    var bounce: CGFloat = 0
    /// True once the demo app has been clicked (its open mark shows).
    var launched = false
    /// How far open the demo popup is, 0...1 (it plays your popup animation).
    var popup: CGFloat = 0
    /// Which icon is bouncing (in the demo it's always the third).
    var bounceIndex = 2
    /// Icons opened by your clicks (they show the open-app mark).
    var opened: Set<Int> = []
    /// Your real mouse position across the preview, when it's inside it.
    var mouseX: CGFloat? = nil
    /// True when following your mouse (no pretend pointer is drawn).
    var live = false
    var caption = ""
}

/// A mini dock that follows your real mouse (magnify, names, click to open,
/// auto-hide). While your mouse is outside it, it acts out your settings on a loop: the pointer
/// sweeps across (magnification and names), leaves (auto-hide slides it away),
/// comes back to the bottom edge (it slides back), then opens an app (bounce).
struct BehaviourPreview: View {
    @ObservedObject var model: DockModel
    @ObservedObject var ui: DockUIState
    @ObservedObject var anim: PreviewAnimator
    let autoHide: Bool
    /// Turns magnification on (it's the Apple Dock's own setting).
    var turnOnMagnification: () -> Void = {}

    private let tile: CGFloat = 36
    private let launchIndex = 2

    private var items: [DockItem] { Array(model.pinned.prefix(6)) }
    /// Number of spots in the mini dock: your first apps, then one App Collection.
    private var slotCount: Int { items.count + 1 }
    /// The collection at the end of the mini dock: your first real one, or a sample.
    private var demoCollection: AppCollection? { model.collections.first }
    private var collectionName: String { demoCollection?.name ?? "Sample Collection" }
    private var collectionApps: [DockItem] {
        if let c = demoCollection, let apps = model.collectionApps[c.dockID], !apps.isEmpty {
            return Array(apps.prefix(6))
        }
        return Array(model.pinned.dropFirst(1).prefix(6))
    }
    private var gap: CGFloat { 4 + ui.iconSpacing * 0.6 }
    private var barHeight: CGFloat { ui.barHeight(tile: tile) }
    /// Whether the preview shows magnification. The button in the preview changes
    /// this just for the preview; your real setting is in Size & Magnification.
    private var magnifyOn: Bool { anim.magnifyOverride ?? model.magnification }
    private var maxScale: CGFloat {
        guard magnifyOn, model.tileSize > 0 else { return 1 }
        let real = model.largeSize / model.tileSize
        return min(2.2, real > 1.1 ? real : 1.6)
    }

    var body: some View {
        // Always the auto-playing demo (following your real mouse was too fiddly to get right).
        let f = demo(anim.time)
        GeometryReader { g in
            let lay = layout(f, width: g.size.width)
            ZStack(alignment: .topLeading) {
                backdrop
                dock(f, lay)
                    .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
                popup(f, lay, width: g.size.width, height: g.size.height)
                label(f, lay, height: g.size.height)
                if !f.live {
                    pointer(f, lay, height: g.size.height)
                }
            }
            .overlay(alignment: .top) {
                overlayBar(f)
            }
        }
        .frame(height: 190)
        .onAppear {
            anim.ui = ui
            anim.autoHide = autoHide
            anim.start()
        }
        .onChange(of: autoHide) { _, on in anim.autoHide = on }
        .onDisappear { anim.stop() }
    }

    /// Which dock spot is under a point across the preview (nil = none).
    private func slotAt(_ x: CGFloat, _ lay: DemoLayout) -> Int? {
        for (i, c) in lay.centers.enumerated() {
            let half = (tile * lay.scales[i] + gap) / 2
            if abs(x - c) <= half { return i }
        }
        return nil
    }

    /// What the preview shows while it follows your real mouse.
    private func liveFrame() -> DemoFrame {
        var f = DemoFrame()
        f.live = true
        f.mouseX = anim.mouse?.x
        f.pointerY = anim.overDock ? 0 : 1
        f.magnify = anim.magnify
        f.hide = anim.hide
        f.popup = anim.popupProgress
        f.opened = anim.opened
        if let i = anim.launchIndex {
            f.bounceIndex = i
            let speed = max(0.25, ui.animationSpeed)
            let b = anim.clock - anim.launchStart
            let d = 1.6 / speed
            if ui.launchAnimation != .none && b < d {
                f.bounce = CGFloat(abs(sin(b * speed * .pi * 1.9))) * CGFloat(1 - b / d)
            }
        }
        if anim.hide > 0.5 {
            f.caption = "Push your pointer to the bottom edge to bring the dock back"
        } else if !magnifyOn {
            f.caption = "Magnification is off. Click an app or the collection, or move up to hide the dock"
        } else {
            f.caption = "Try it: point at the dock, click an app or the collection"
        }
        return f
    }

    // MARK: The pieces

    @ViewBuilder
    private var backdrop: some View {
        if let image = DockPreview.wallpaper {
            GeometryReader { g in
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
                    .clipped()
            }
        } else {
            LinearGradient(colors: [.indigo, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func dock(_ f: DemoFrame, _ lay: DemoLayout) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 0) {
                    icon(item)
                        .frame(width: tile * lay.scales[i], height: tile * lay.scales[i])
                        .modifier(LaunchEffect(style: ui.launchAnimation, amount: i == f.bounceIndex ? f.bounce : 0, tile: tile))
                    RunningMark(style: ui.indicator, size: tile)
                        .opacity(model.isRunning(item) || (i == launchIndex && f.launched) || f.opened.contains(i) ? 1 : 0)
                        .frame(height: 6)
                }
                .padding(.horizontal, gap / 2)
            }
            // The App Collection that the popup opens from
            VStack(spacing: 0) {
                CollectionIcon(icons: collectionApps.prefix(4).map { model.icon(for: $0) },
                               size: tile * lay.scales[items.count],
                               symbol: demoCollection?.symbol, tint: demoCollection?.tint)
                Color.clear.frame(width: 4, height: 6)   // fixed width, so the dock doesn't stretch
            }
            .padding(.horizontal, gap / 2)
        }
        .padding(.horizontal, ui.appearance.tahoeLayout ? 2 : 10)
        .padding(.top, ui.topPad)
        .padding(.bottom, ui.bottomPad)
        .background(alignment: .bottom) {
            DockBackground(appearance: ui.appearance, cornerRadius: barHeight * ui.cornerRoundness,
                           variant: ui.glassVariant, scrim: ui.glassScrim, subdued: ui.glassSubdued,
                           glass: ui.glassAmount, shine: ui.shineEdges)
                .frame(height: barHeight)
                .id("\(ui.appearance.rawValue)-\(ui.glassKey)")
        }
        .offset(x: lay.shift, y: ui.hideAnimation == .fade ? 0 : f.hide * (barHeight + 24 + ui.edgeGap))
        .opacity(ui.hideAnimation == .slide ? 1 : 1 - f.hide)
        .padding(.bottom, 8 + ui.edgeGap)
    }

    @ViewBuilder
    private func icon(_ item: DockItem) -> some View {
        if item.bundleID == "com.apple.iCal" {
            GeometryReader { g in CalendarIcon(size: g.size.width) }
        } else {
            Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
        }
    }

    /// The App Collection popup above the last icon, opening with your popup animation.
    @ViewBuilder
    private func popup(_ f: DemoFrame, _ lay: DemoLayout, width: CGFloat, height: CGFloat) -> some View {
        if f.popup > 0, let last = lay.centers.last {
            let style = ui.popupAnimation
            let p = f.popup
            let e: CGFloat = (style == .spring || style == .pop) ? backOut(p, overshoot: style == .pop ? 2.4 : 1.2) : p * p * (3 - 2 * p)
            let scale = style.startScale + (1 - style.startScale) * e
            let apps = collectionApps
            // Centred over the collection icon, but kept inside the preview.
            let popupWidth = max(90, CGFloat(apps.count) * 28 - 6 + 20)
            VStack(spacing: 6) {
                Text(collectionName)
                    .font(.system(size: 10, weight: .semibold))
                HStack(spacing: 6) {
                    ForEach(apps) { a in
                        Image(nsImage: model.icon(for: a)).resizable().interpolation(.high)
                            .frame(width: 22, height: 22)
                    }
                }
            }
            .padding(10)
            .background(DockBackground(appearance: ui.look.appearance, cornerRadius: 14,
                                       variant: ui.glassVariant, scrim: ui.glassScrim, subdued: ui.glassSubdued))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(max(0.01, scale), anchor: .bottom)
            .offset(y: style.startOffset * (1 - e))
            .opacity(Double(min(1, p * 3)))
            .fixedSize()
            .allowsHitTesting(false)
            .position(x: min(max(last, popupWidth / 2 + 8), width - popupWidth / 2 - 8),
                      y: height - 8 - ui.edgeGap - barHeight - 40)
        }
    }

    private func backOut(_ p: CGFloat, overshoot c: CGFloat) -> CGFloat {
        let x = p - 1
        return 1 + (c + 1) * x * x * x + c * x * x
    }

    /// The app's name above the icon under the pointer, if names are turned on.
    @ViewBuilder
    private func label(_ f: DemoFrame, _ lay: DemoLayout, height: CGFloat) -> some View {
        if ui.showLabels, f.magnify > 0.5 || !magnifyOn, f.pointerY < 0.3, f.pointerY > -0.3,
           f.hide < 0.1, f.popup == 0, let i = lay.hovered, i < slotCount {
            let top = height - 8 - ui.edgeGap - barHeight - tile * (lay.scales[i] - 1)
            Text(i < items.count ? items[i].name : collectionName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(.regularMaterial))
                .fixedSize()
                .allowsHitTesting(false)
                .position(x: lay.centers[i], y: top - 14)
        }
    }

    private func pointer(_ f: DemoFrame, _ lay: DemoLayout, height: CGFloat) -> some View {
        let onDock = height - 8 - ui.edgeGap - barHeight / 2
        let away = height * 0.3
        let edge = height - 3
        let y = f.pointerY >= 0 ? onDock + (away - onDock) * f.pointerY : onDock + (edge - onDock) * -f.pointerY
        return Image(systemName: "cursorarrow")
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
            .position(x: lay.pointerX + 5, y: y + 8)
            .allowsHitTesting(false)
    }

    /// What's happening, plus play/pause and replay buttons.
    private func overlayBar(_ f: DemoFrame) -> some View {
        HStack(spacing: 8) {
            Text(f.caption)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.black.opacity(0.4)))
                .allowsHitTesting(false)
            Button(magnifyOn ? "Hide Magnification" : "Show Magnification") {
                anim.magnifyOverride = !magnifyOn
            }
            .controlSize(.small)
            .help("Only changes this preview. Your real setting is in Size & Magnification.")
            Spacer()
            if !f.live {
            HStack(spacing: 2) {
                Button { anim.playing.toggle() } label: {
                    Image(systemName: anim.playing ? "pause.fill" : "play.fill")
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .help(anim.playing ? "Pause" : "Play")
                Button { anim.replay() } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .help("Start again")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .background(Capsule().fill(.black.opacity(0.4)))
            }
        }
        .padding(10)
    }

    // MARK: DemoLayout (same maths as the real dock's magnification)

    private struct DemoLayout {
        var scales: [CGFloat]
        var centers: [CGFloat]
        var shift: CGFloat
        var pointerX: CGFloat
        var hovered: Int?
    }

    private func layout(_ f: DemoFrame, width: CGFloat) -> DemoLayout {
        let n = slotCount
        let base = tile + gap
        let flat = base * CGFloat(n)
        let x0 = (width - flat) / 2
        let px = f.mouseX ?? (x0 + flat * f.pointerX)
        let range = base * CGFloat(ui.magnifyRange)
        let a = f.magnify
        let amount = a * a * (3 - 2 * a)
        var scales = Array(repeating: CGFloat(1), count: n)
        var leftExtra: CGFloat = 0, rightExtra: CGFloat = 0
        let onDock = f.pointerY < 0.3 && f.pointerY > -0.3
        var hovered: Int? = nil
        for i in 0..<n {
            let lo = x0 + base * CGFloat(i), hi = lo + base
            if onDock && px >= lo && px < hi { hovered = i }
            let d = abs(px - (lo + hi) / 2)
            if d < range && maxScale > 1 {
                scales[i] = 1 + (maxScale - 1) * amount * (1 + cos(.pi * d / range)) / 2
            }
            let extra = tile * (scales[i] - 1)
            if px >= hi { leftExtra += extra }
            else if px <= lo { rightExtra += extra }
            else {
                let k = (px - lo) / (hi - lo)
                leftExtra += extra * k
                rightExtra += extra * (1 - k)
            }
        }
        let shift = (rightExtra - leftExtra) / 2
        let total = scales.reduce(0) { $0 + tile * $1 + gap }
        var x = width / 2 - total / 2 + shift
        var centers: [CGFloat] = []
        for s in scales {
            let w = tile * s + gap
            centers.append(x + w / 2)
            x += w
        }
        return DemoLayout(scales: scales, centers: centers, shift: shift, pointerX: px, hovered: hovered)
    }

    // MARK: The script

    private func demo(_ time: Double) -> DemoFrame {
        let ramp = max(0.02, ui.magnifySpeed)
        let sweep = 2.8
        let leave = autoHide ? 0.3 + ui.hideDelay + ui.slideDuration + 0.8 : 1.0
        let show = autoHide ? 0.3 + ui.showDelay + ui.slideDuration + 0.5 : 0
        let speed = max(0.25, ui.animationSpeed)
        let launch = 0.6 + 1.6 / speed + 0.4
        let popupTime = 2.4
        let total = sweep + leave + show + launch + popupTime
        let target = (CGFloat(launchIndex) + 0.5) / CGFloat(slotCount)
        var t = time.truncatingRemainder(dividingBy: total)
        var f = DemoFrame()

        // 1. Pointer glides along the dock.
        if t < sweep {
            let p = CGFloat(t / sweep)
            f.pointerX = 0.04 + 0.92 * p * p * (3 - 2 * p)
            f.pointerY = 0
            f.magnify = CGFloat(min(1, t / ramp))
            f.caption = magnifyOn
                ? "Magnification: \(String(format: "%.1f", ui.magnifyRange)) icons grow"
                : (ui.showLabels ? "App names (magnification is off)" : "Magnification is off")
            return f
        }
        t -= sweep

        // 2. Pointer leaves; with auto-hide on, the dock slides away.
        if t < leave {
            let m = CGFloat(min(1, t / 0.3))
            f.pointerX = 0.96
            f.pointerY = m
            f.magnify = CGFloat(max(0, 1 - t / ramp))
            if autoHide {
                f.hide = eased((t - 0.3 - ui.hideDelay) / max(0.01, ui.slideDuration))
                f.caption = "Hides after \(seconds(ui.hideDelay)), slides in \(seconds(ui.slideDuration))"
            } else {
                f.caption = "Auto-hide is off (turn it on in General)"
            }
            return f
        }
        t -= leave

        // 3. Pointer goes to the bottom edge; the dock slides back up.
        if t < show {
            let m = CGFloat(min(1, t / 0.3))
            f.pointerX = 0.96 + (0.5 - 0.96) * m
            f.pointerY = 1 - 2 * m
            f.hide = 1 - eased((t - 0.3 - ui.showDelay) / max(0.01, ui.slideDuration))
            f.caption = "Shows after \(seconds(ui.showDelay))"
            return f
        }
        t -= show

        // 5. Pointer clicks the last icon and a popup opens.
        if t >= launch {
            let u = t - launch
            let lastX = (CGFloat(slotCount) - 0.5) / CGFloat(slotCount)
            let m = CGFloat(min(1, u / 0.4))
            let e = m * m * (3 - 2 * m)
            f.pointerX = target + (lastX - target) * e
            f.pointerY = 0
            f.launched = true
            let open = (u - 0.5) * speed / 0.35
            let close = (u - 2.0) * speed / 0.2
            f.popup = CGFloat(max(0, min(1, open) - max(0, min(1, close))))
            f.caption = "Opening an App Collection: \(ui.popupAnimation.title.lowercased())"
            return f
        }

        // 4. Pointer clicks an app, which bounces while it opens.
        let startX: CGFloat = autoHide ? 0.5 : 0.96
        let startY: CGFloat = autoHide ? -1 : 1
        let m = CGFloat(min(1, t / 0.45))
        let e = m * m * (3 - 2 * m)
        f.pointerX = startX + (target - startX) * e
        f.pointerY = startY * (1 - e)
        f.magnify = t > 0.45 ? CGFloat(min(1, (t - 0.45) / ramp)) : 0
        if t > 0.6 {
            f.launched = true
            let b = t - 0.6
            let d = 1.6 / speed
            if ui.launchAnimation != .none && b < d {
                f.bounce = CGFloat(abs(sin(b * speed * .pi * 1.9))) * CGFloat(1 - b / d)
            }
        }
        f.caption = "Opening an app: \(ui.launchAnimation.title.lowercased())"
        return f
    }

    private func eased(_ v: Double) -> CGFloat {
        let x = CGFloat(min(1, max(0, v)))
        return x * x * (3 - 2 * x)
    }

    private func seconds(_ v: Double) -> String { String(format: "%.2fs", v) }
}

/// Shows the opening-app animation you picked: bounce up, pulse in size or wiggle.
private struct LaunchEffect: ViewModifier {
    let style: LaunchAnimation
    let amount: CGFloat
    let tile: CGFloat

    func body(content: Content) -> some View {
        content
            .offset(y: style == .bounce || style == .glow ? -amount * tile * 0.55
                       : style == .jelly ? -amount * tile * 0.4 : 0)
            .scaleEffect(x: style == .jelly ? 1 - amount * 0.12 : 1, y: style == .jelly ? 1 + amount * 0.14 : 1, anchor: .bottom)
            .scaleEffect(style == .pulse ? 1 + amount * 0.2 : 1)
            .rotation3DEffect(.degrees(style == .spin ? Double(amount) * 360 : 0), axis: (x: 0, y: 1, z: 0))
            .shadow(color: Color.accentColor.opacity(style == .glow ? Double(amount) * 0.9 : 0), radius: tile * 0.3 * amount)
            .rotationEffect(.degrees(style == .wiggle ? Double(amount) * 12 * (amount > 0.5 ? 1 : -1) : 0))
    }
}
