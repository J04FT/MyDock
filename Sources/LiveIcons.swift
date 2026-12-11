import SwiftUI
import AppKit

/// Live icons: the Clock app's icon shows the real time, and the Downloads folder
/// shows a progress bar while something is downloading (Settings > Features).
/// The clock updates once a minute; Downloads is only watched for changes, and
/// only checked every second while a download is actually going.
final class LiveIcons: ObservableObject {
    static let shared = LiveIcons()

    @Published var enabled = false
    @Published var now = Date()
    /// nil = nothing downloading, -1 = downloading (size unknown), 0...1 = how far along.
    @Published var download: Double? = nil

    static let downloadsPath = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path
    private static let partialEndings = [".download", ".crdownload", ".part", ".partial"]

    private var minuteTimer: Timer?
    private var folderWatch: DispatchSourceFileSystemObject?
    private var progressTimer: Timer?

    func setEnabled(_ on: Bool) {
        enabled = on
        if on { start() } else { stop() }
    }

    private func start() {
        scheduleMinute()
        watchDownloads()
        scanDownloads()
    }

    private func stop() {
        minuteTimer?.invalidate(); minuteTimer = nil
        folderWatch?.cancel(); folderWatch = nil
        progressTimer?.invalidate(); progressTimer = nil
        download = nil
    }

    private func scheduleMinute() {
        minuteTimer?.invalidate()
        now = Date()
        let next = Calendar.current.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(60)
        let t = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in self?.scheduleMinute() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        minuteTimer = t
    }

    private func watchDownloads() {
        guard folderWatch == nil else { return }
        let fd = open(Self.downloadsPath, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.scanDownloads() }
        source.setCancelHandler { close(fd) }
        source.resume()
        folderWatch = source
    }

    private func scanDownloads() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.downloadsPath)) ?? []
        let partial = names.filter { n in Self.partialEndings.contains { n.hasSuffix($0) } }
        guard !partial.isEmpty else {
            progressTimer?.invalidate(); progressTimer = nil
            if download != nil { download = nil }
            return
        }
        // Safari, Chrome and Finder note how far along a download is on the file itself.
        let fractions = partial.compactMap { Self.fraction(Self.downloadsPath + "/" + $0) }
        let value = fractions.isEmpty ? -1 : fractions.reduce(0, +) / Double(fractions.count)
        if download != value { download = value }
        if progressTimer == nil {
            progressTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.scanDownloads() }
            progressTimer?.tolerance = 0.3
        }
    }

    private static func fraction(_ path: String) -> Double? {
        let name = "com.apple.progress.fractionCompleted"
        var buffer = [UInt8](repeating: 0, count: 64)
        let length = getxattr(path, name, &buffer, buffer.count, 0, 0)
        guard length > 0, let text = String(bytes: buffer[0..<length], encoding: .utf8),
              let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))) else { return nil }
        return min(1, max(0, value))
    }
}

/// The Clock app's icon with hands that show the real time.
struct LiveClockIcon: View {
    let icon: NSImage
    let size: CGFloat
    @ObservedObject var live = LiveIcons.shared

    var body: some View {
        ZStack {
            Image(nsImage: icon).resizable().interpolation(.high)
            if live.enabled {
                ClockFace(date: live.now, diameter: size * 0.74)
                    .environment(\.colorScheme, .light)
            }
        }
        .frame(width: size, height: size)
    }
}

/// A small progress bar under the Downloads folder while something downloads.
struct DownloadProgressBar: View {
    let size: CGFloat
    @ObservedObject var live = LiveIcons.shared

    var body: some View {
        if live.enabled, let value = live.download {
            let width = size * 0.7
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.55))
                Capsule().fill(Color.accentColor)
                    .frame(width: value < 0 ? width * 0.35 : max(4, width * value))
                    .phaseAnimator(value < 0 ? [false, true] : [false]) { bar, right in
                        bar.offset(x: value < 0 && right ? width * 0.65 : 0)
                    } animation: { _ in .easeInOut(duration: 0.8) }
            }
            .frame(width: width, height: max(4, size * 0.08))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))
            .padding(.bottom, size * 0.06)
        }
    }
}
