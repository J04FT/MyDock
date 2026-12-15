import AppKit
import Combine

/// Wallpaper tint: finds the main colour of your desktop picture so the dock can
/// take on a wash of it. Only looks again when something could have changed it
/// (switching desktops, changing screens, the dock showing), never on a timer.
extension AppDelegate {
    func startWallpaperTint() {
        let refresh: (Notification) -> Void = { [weak self] _ in self?.refreshWallpaperColour() }
        let ws = NSWorkspace.shared.notificationCenter
        wallpaperObservers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                 object: nil, queue: .main, using: refresh))
        wallpaperObservers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: refresh))
        ui.$wallpaperTintOn.removeDuplicates().sink { [weak self] on in
            if on { self?.refreshWallpaperColour() }
        }.store(in: &cancellables)
        // Liquid Glass tinted "From wallpaper" needs the colour too.
        ui.$liquidTint.removeDuplicates().sink { [weak self] id in
            if id == "wallpaper" { DispatchQueue.main.async { self?.refreshWallpaperColour() } }
        }.store(in: &cancellables)
        ui.$liquidLook.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshWallpaperColour() }
        }.store(in: &cancellables)
        ui.$dockHidden.removeDuplicates().sink { [weak self] hidden in
            if !hidden { self?.refreshWallpaperColour() }
        }.store(in: &cancellables)
    }

    func refreshWallpaperColour() {
        let liquidWantsIt = ui.appearance == .realGlass && ui.liquidLook == .tinted && ui.liquidTint == "wallpaper"
        guard ui.wallpaperTintOn || liquidWantsIt, let screen = DockUIState.dockScreen ?? NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return }
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let key = url.path + "\(stamp.timeIntervalSince1970)"
        guard key != wallpaperKey else { return }
        wallpaperKey = key
        // Shrinking a big picture takes a moment, so do it in the background.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let colour = Self.mainColour(of: url)
            DispatchQueue.main.async { self?.ui.wallpaperColour = colour }
        }
    }

    /// The picture's average colour, made a little richer so it reads as a tint.
    private static func mainColour(of url: URL) -> NSColor? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 64,
              ] as CFDictionary) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(thumb, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let c = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                        blue: CGFloat(pixel[2]) / 255, alpha: 1)
        return NSColor(hue: c.hueComponent, saturation: min(1, c.saturationComponent * 1.4),
                       brightness: c.brightnessComponent, alpha: 1)
    }
}
