import SwiftUI
import AppKit

/// The moving preview at the top of Settings > Size & Magnification. It plays like a short
/// video on a loop: a pointer glides along a mini dock of your own apps and the icons grow
/// under it, using your real Magnified size and "Icons that grow", so you see each change live.
struct MagnifyPreview: View {
    @ObservedObject var model: DockModel
    @ObservedObject var ui: DockUIState
    @ObservedObject var player = MagnifyPreviewPlayer.shared
    var turnOn: () -> Void = {}

    private let tile: CGFloat = 40
    private let gap: CGFloat = 4

    private var items: [DockItem] {
        Array((model.pinned + model.unpinnedRunning).filter { $0.kind == .app }.prefix(8))
    }
    private var maxScale: CGFloat {
        guard model.tileSize > 0 else { return 1.6 }
        return min(2.6, max(1.0, model.largeSize / model.tileSize))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !model.magnification || !player.playing)) { ctx in
            scene(ctx.date.timeIntervalSinceReferenceDate)
        }
        .frame(height: 170)
    }

    private func scene(_ t: Double) -> some View {
        let n = items.count
        let step = tile + gap
        let rowW = CGFloat(n) * step
        // The pointer glides left to right and back every 7 seconds.
        let sweep = CGFloat((sin(t * 2 * .pi / 7) + 1) / 2)
        let px = -0.12 * rowW + sweep * rowW * 1.24
        let reach = CGFloat(ui.magnifyRange) * 0.6 + 0.3
        let scales: [CGFloat] = (0..<n).map { i in
            guard model.magnification else { return 1 }
            let centre = (CGFloat(i) + 0.5) * step
            let k = max(0, 1 - abs(px - centre) / step / reach)
            return 1 + (maxScale - 1) * (1 - cos(k * .pi)) / 2
        }
        let widths = scales.map { tile * $0 + gap }
        let total = widths.reduce(0, +)
        // Where the pointer is over the grown icons.
        let slot = min(max(0, Int(floor(px / step))), max(0, n - 1))
        let frac = min(max(0, px / step - CGFloat(slot)), 1)
        let before = widths.prefix(slot).reduce(0, +)
        let pointerInRow = px < 0 ? px : (px > rowW ? total + (px - rowW) : before + frac * (widths.isEmpty ? 0 : widths[slot]))
        let barH = tile + 12

        return GeometryReader { g in
            let startX = (g.size.width - total) / 2
            ZStack(alignment: .bottom) {
                backdrop
                DockBackground(appearance: ui.appearance, cornerRadius: barH * ui.cornerRoundness,
                               glass: ui.glassAmount, shine: ui.shineEdges, liquid: ui.liquidStyle)
                    .frame(width: total + 14, height: barH)
                    .padding(.bottom, 10)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(items.indices), id: \.self) { i in
                        Image(nsImage: model.icon(for: items[i]))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: tile * scales[i], height: tile * scales[i])
                            .frame(width: widths[i])
                    }
                }
                .padding(.bottom, 16)
                if model.magnification {
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 17))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
                        .position(x: startX + pointerInRow + 5, y: g.size.height - 16 - tile / 2 + 8)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .overlay(alignment: .top) { topBar }
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Text(model.magnification
                 ? "Icons grow to \(Int(model.largeSize)) pt"
                 : "Magnification is off")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.black.opacity(0.4)))
            if !model.magnification {
                Button("Turn On", action: turnOn).controlSize(.small)
            }
            Spacer()
            if model.magnification {
                Button { player.playing.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .help(player.playing ? "Pause" : "Play")
            }
        }
        .padding(10)
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.24, blue: 0.45), Color(red: 0.42, green: 0.32, blue: 0.62)],
                           startPoint: .top, endPoint: .bottom)
            if let wall = MagnifyPreviewPlayer.shared.wallpaper {
                Image(nsImage: wall).resizable().aspectRatio(contentMode: .fill)
            }
        }
        .clipped()
    }
}

/// Play/pause for the preview, and your wallpaper as its background (loaded once).
final class MagnifyPreviewPlayer: ObservableObject {
    static let shared = MagnifyPreviewPlayer()
    @Published var playing = true
    lazy var wallpaper: NSImage? = {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 900,
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height))
    }()
}
