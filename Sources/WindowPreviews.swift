import SwiftUI
import AppKit
import ScreenCaptureKit
import ApplicationServices

/// Gives the window number behind an Accessibility window handle, so the right
/// window is always picked. (Not in Apple's public headers, but long used by
/// window managers.)
@_silgen_name("_AXUIElementGetWindow")
func axGetWindowID(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// What the little traffic-light buttons on a preview do.
enum WindowAction { case close, minimise, zoom }

/// One of an app's windows, for the hover previews.
struct AppWindow: Identifiable, Equatable {
    let id: CGWindowID
    let title: String
    let frame: CGRect
    let onScreen: Bool
}

/// What the preview popup is showing. Only does work while you hover an app,
/// so it uses no CPU the rest of the time.
final class WindowPreviewModel: ObservableObject {
    @Published var app: DockItem?
    @Published var windows: [AppWindow] = []
    @Published var images: [CGWindowID: NSImage] = [:]
    @Published var hovered: CGWindowID?
    /// True while the pointer is over the preview popup.
    var mouseInside = false
    var onLeave: () -> Void = {}
    var onPick: (AppWindow) -> Void = { _ in }
    /// The red, yellow and green buttons on a preview.
    var onAction: (AppWindow, WindowAction) -> Void = { _, _ in }
    var appIcon = NSImage()
}

/// Shows little pictures of an app's open windows when you hover its dock icon.
/// Click one to bring that window to the front.
final class WindowPreviewController {
    let model = WindowPreviewModel()
    private var window: DockPanel?
    private let state = StackPopupState()

    var isOpen: Bool { window?.isVisible == true }
    var showingID: String? { isOpen ? model.app?.id : nil }
    /// Tells the dock which app's preview is open (nil = none), so it can hide that app's name.
    var onShowingChange: (String?) -> Void = { _ in }

    /// Preview size, from Settings > Behaviour > Window previews (1 = normal).
    static var scale: CGFloat {
        CGFloat(UserDefaults.standard.object(forKey: "previewScale") as? Double ?? 1)
    }
    static var thumbWidth: CGFloat { (200 * scale).rounded() }
    static var thumbHeight: CGFloat { (130 * scale).rounded() }
    static var showTitles: Bool { UserDefaults.standard.object(forKey: "previewTitles") as? Bool ?? true }
    static var showButtons: Bool { UserDefaults.standard.object(forKey: "previewButtons") as? Bool ?? true }

    /// Lists the app's normal windows (including minimised ones and ones on other desktops).
    static func windows(pid: pid_t) -> [AppWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        var result: [AppWindow] = []
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let b = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: b),
                  frame.width > 120, frame.height > 80 else { continue }
            let title = info[kCGWindowName as String] as? String ?? ""
            let onScreen = info[kCGWindowIsOnscreen as String] as? Bool ?? false
            // Hidden helper windows have no title and aren't on screen: skip those.
            guard onScreen || !title.isEmpty else { continue }
            result.append(AppWindow(id: id, title: title, frame: frame, onScreen: onScreen))
        }
        return Array(result.prefix(8))
    }

    /// Takes a small picture of each window. Needs Screen Recording permission; without it
    /// the popup just shows the app's icon and the window names.
    static func capture(_ windows: [AppWindow], each: @escaping (CGWindowID, NSImage) -> Void) {
        guard #available(macOS 14.0, *) else { return }
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { content, _ in
            guard let content else { return }
            for w in windows {
                guard let sc = content.windows.first(where: { $0.windowID == w.id }) else { continue }
                let filter = SCContentFilter(desktopIndependentWindow: sc)
                let config = SCStreamConfiguration()
                let ratio = sc.frame.height / max(sc.frame.width, 1)
                config.width = 400
                config.height = max(40, Int(400 * ratio))
                config.showsCursor = false
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, _ in
                    guard let image else { return }
                    let ns = NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
                    DispatchQueue.main.async { each(w.id, ns) }
                }
            }
        }
    }

    /// Closes, minimises or zooms a window, like its own traffic-light buttons.
    static func perform(_ action: WindowAction, on w: AppWindow, pid: pid_t) {
        guard let win = axWindow(for: w, pid: pid) else { return }
        switch action {
        case .minimise:
            AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        case .close, .zoom:
            let key = action == .close ? kAXCloseButtonAttribute : kAXZoomButtonAttribute
            var button: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, key as CFString, &button) == .success, let button {
                AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
            }
        }
    }

    /// Finds the Accessibility handle for one window (matched by its name and position).
    static func axWindow(for w: AppWindow, pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let wins = value as? [AXUIElement] else { return nil }
        // Exact match by window number first.
        for win in wins {
            var id: CGWindowID = 0
            if axGetWindowID(win, &id) == .success, id == w.id { return win }
        }
        // Otherwise the closest match by name, position and size.
        var best: AXUIElement?
        var bestScore = -1.0
        for win in wins {
            var score = 0.0
            var t: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &t) == .success,
               let title = t as? String, !title.isEmpty, title == w.title { score += 2 }
            var p: CFTypeRef?
            var pos = CGPoint.zero
            if AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &p) == .success, let p {
                AXValueGetValue(p as! AXValue, .cgPoint, &pos)
                if abs(pos.x - w.frame.minX) < 4 && abs(pos.y - w.frame.minY) < 4 { score += 1 }
            }
            var sz: CFTypeRef?
            var size = CGSize.zero
            if AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sz) == .success, let sz {
                AXValueGetValue(sz as! AXValue, .cgSize, &size)
                if abs(size.width - w.frame.width) < 4 && abs(size.height - w.frame.height) < 4 { score += 1 }
            }
            if score > bestScore { bestScore = score; best = win }
        }
        return best
    }

    /// Brings one window to the front (un-minimising it if needed), using Accessibility.
    static func focus(_ w: AppWindow, pid: pid_t) {
        if let win = axWindow(for: w, pid: pid) {
            AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(win, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        if let app = NSRunningApplication(processIdentifier: pid) {
            NSApp.yieldActivation(to: app)
            app.activate()
        }
    }

    /// Opens the previews for a running app. Returns false if it has no windows to show.
    @discardableResult
    func show(app item: DockItem, icon: NSImage, anchor: NSPoint, screen: NSScreen, look: DockLook) -> Bool {
        guard let bid = item.bundleID,
              let running = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first else { return false }
        let pid = running.processIdentifier
        let wins = Self.windows(pid: pid)
        guard !wins.isEmpty else { hide(); return false }
        if model.app?.id != item.id || !isOpen { model.images = [:] }
        model.app = item
        model.appIcon = icon
        model.windows = wins
        model.hovered = nil
        model.onPick = { [weak self] w in
            Self.focus(w, pid: pid)
            self?.hide()
        }
        model.onAction = { [weak self] w, action in
            Self.perform(action, on: w, pid: pid)
            // Look again once the window has closed or moved, and update the popup.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                guard let self, self.isOpen, self.model.app?.id == item.id else { return }
                let now = Self.windows(pid: pid)
                if now.isEmpty { self.hide() } else { self.model.windows = now }
            }
        }
        let size = NSSize(width: CGFloat(wins.count) * (Self.thumbWidth + 10) + 22,
                          height: Self.thumbHeight + (Self.showTitles ? 62 : 40))
        let (frame, growFrom) = StackPopupController.place(size, anchor: anchor, screen: screen)
        if isOpen, let window {
            window.setFrame(frame, display: true)
        } else {
            hide()
            state.shown = false
            let view = WindowPreviewPanel(model: model, state: state, look: look, growFrom: growFrom)
            let panel = DockPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            let host = FirstClickHostingView(rootView: view)
            host.sizingOptions = []
            panel.contentView = host
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            window = panel
            DispatchQueue.main.async { [state] in
                withAnimation(PopupAnimation.current.animation(speed: PopupAnimation.currentSpeed)) { state.shown = true }
            }
        }
        Self.capture(wins) { [weak self] id, image in
            guard let self, self.model.app?.id == item.id else { return }
            self.model.images[id] = image
        }
        onShowingChange(item.id)
        return true
    }

    func hide() {
        let wasOpen = window != nil
        window?.orderOut(nil)
        window = nil
        model.mouseInside = false
        if wasOpen { onShowingChange(nil) }
    }
}

/// The popup: a row of window pictures with their names.
struct WindowPreviewPanel: View {
    @ObservedObject var model: WindowPreviewModel
    @ObservedObject var state: StackPopupState
    let look: DockLook
    let growFrom: UnitPoint

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 10) {
                ForEach(model.windows) { w in card(w) }
            }
            .padding(11)
            .frame(width: geo.size.width, height: geo.size.height)
            .background(DockBackground(appearance: look.appearance, cornerRadius: 18,
                                       variant: look.variant, scrim: look.scrim, subdued: look.subdued))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .modifier(PopupReveal(shown: state.shown, anchor: growFrom))
            .onHover { inside in
                model.mouseInside = inside
                if !inside { model.onLeave() }
            }
        }
    }

    /// One traffic-light button.
    private func light(_ colour: Color, symbol: String, action: @escaping () -> Void) -> some View {
        // A high-priority tap, so clicking a button doesn't also count as clicking the
        // picture behind it (which opened the window instead).
        Circle()
            .fill(colour)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5))
            .overlay(Image(systemName: symbol)
                .font(.system(size: 6.5, weight: .bold))
                .foregroundStyle(Color.black.opacity(0.55)))
            .frame(width: 13, height: 13)
            .padding(2)
            .contentShape(Circle())
            .highPriorityGesture(TapGesture().onEnded(action))
    }

    private func card(_ w: AppWindow) -> some View {
        let hovered = model.hovered == w.id
        // A tap (not a button), so the little traffic-light buttons on top still work.
        return VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                    if let image = model.images[w.id] {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(4)
                    } else {
                        Image(nsImage: model.appIcon)
                            .resizable()
                            .frame(width: 48, height: 48)
                            .opacity(w.onScreen ? 1 : 0.6)
                    }
                }
                .frame(width: WindowPreviewController.thumbWidth, height: WindowPreviewController.thumbHeight)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: hovered ? 2.5 : 0))
                .overlay(alignment: .topLeading) {
                    // Close, minimise and zoom, like the buttons on every Mac window.
                    if hovered && WindowPreviewController.showButtons {
                        HStack(spacing: 6) {
                            light(Color(red: 1, green: 0.37, blue: 0.34), symbol: "xmark") { model.onAction(w, .close) }
                            light(Color(red: 1, green: 0.74, blue: 0.18), symbol: "minus") { model.onAction(w, .minimise) }
                            light(Color(red: 0.16, green: 0.79, blue: 0.25), symbol: "arrow.up.left.and.arrow.down.right") {
                                model.onAction(w, .zoom)
                            }
                        }
                        .padding(6)
                    }
                }
                if WindowPreviewController.showTitles {
                    Text(w.title.isEmpty ? (model.app?.name ?? "Window") : w.title)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(width: WindowPreviewController.thumbWidth)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.onPick(w) }
        .onHover { inside in
            if inside { model.hovered = w.id } else if model.hovered == w.id { model.hovered = nil }
        }
    }
}
