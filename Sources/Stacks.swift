import SwiftUI
import AppKit

/// The grid that opens above a collection or folder, like an Apple Dock stack
/// set to "Grid". It lives in its own little window so it's never cut off by
/// the dock or the bottom of the screen, and never covers the other icons.
final class StackPopupController {
    private var window: DockPanel?
    private let state = StackPopupState()

    var isOpen: Bool { window?.isVisible == true }

    /// Which edge the dock is on, so popups open beside it rather than above.
    static var side: DockPosition = .bottom

    /// Where a popup of this size goes: above the icon for a bottom dock, beside it for a
    /// side dock, slid along to stay on screen. Also gives the spot it grows out of.
    static func place(_ size: NSSize, anchor: NSPoint, screen: NSScreen) -> (NSRect, UnitPoint) {
        let gap: CGFloat = 6
        let vf = screen.visibleFrame
        if Self.side == .bottom {
            let minX = vf.minX + 8
            let maxX = vf.maxX - 8 - size.width
            let x = min(max(anchor.x - size.width / 2, minX), max(minX, maxX))
            let frame = NSRect(x: x, y: anchor.y + gap, width: size.width, height: size.height)
            return (frame, UnitPoint(x: size.width > 0 ? (anchor.x - x) / size.width : 0.5, y: 1))
        }
        let minY = vf.minY + 8
        let maxY = vf.maxY - 8 - size.height
        let y = min(max(anchor.y - size.height / 2, minY), max(minY, maxY))
        let x = Self.side == .left ? anchor.x + gap : anchor.x - gap - size.width
        let frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        // SwiftUI measures from the top, the screen from the bottom.
        let fromTop = size.height > 0 ? 1 - (anchor.y - y) / size.height : 0.5
        return (frame, UnitPoint(x: Self.side == .left ? 0 : 1, y: fromTop))
    }

    func contains(_ event: NSEvent) -> Bool { window != nil && event.window === window }

    /// - anchor: the icon's top-centre point on screen.
    func show(title: String, items: [DockItem], folder: DockItem?, anchor: NSPoint,
              screen: NSScreen, look: DockLook, model: DockModel, style: StackStyle = .grid,
              removeFromCollection: ((DockItem) -> Void)?, close: @escaping () -> Void,
              subtitle: String? = nil, headerIcon: AnyView? = nil,
              openAll: (() -> Void)? = nil, edit: (() -> Void)? = nil) {
        hide()
        // A fan only makes sense rising up from a bottom dock; on a side dock it shows as a list.
        let style = (style == .fan && Self.side != .bottom) ? .list : style

        if style == .fan {
            let vf = screen.visibleFrame
            let room = Int((vf.maxY - anchor.y - 20) / StackFan.step) - (folder != nil ? 1 : 0)
            let fanItems = Array(items.prefix(max(1, min(StackFan.maxItems, room))))
            let size = NSSize(width: StackFan.width, height: StackFan.height(count: fanItems.count, folder: folder != nil))
            let x = min(max(anchor.x - StackFan.column, vf.minX), vf.maxX - size.width)
            let frame = NSRect(x: x, y: anchor.y + 2, width: size.width, height: size.height)
            state.hovered = nil
            state.shown = false
            present(StackFan(items: fanItems, folder: folder, model: model, state: state,
                             growFrom: UnitPoint(x: (anchor.x - x) / size.width, y: 1),
                             removeFromCollection: removeFromCollection, close: close), frame: frame)
            return
        }
        if style == .list {
            let limit = Self.side == .bottom ? screen.visibleFrame.maxY - anchor.y - 16 : screen.visibleFrame.height - 20
            let size = NSSize(width: StackList.width,
                              height: StackList.height(count: items.count, folder: folder != nil, limit: limit))
            let (frame, growFrom) = Self.place(size, anchor: anchor, screen: screen)
            state.hovered = nil
            state.shown = false
            present(StackList(items: items, folder: folder, look: look, model: model, state: state,
                              growFrom: growFrom, removeFromCollection: removeFromCollection, close: close),
                    frame: frame)
            return
        }

        // Grid size: roughly square, never wider than the screen.
        let n = items.count
        let maxCols = max(1, Int((screen.visibleFrame.width - 80) / StackGrid.cellWidth))
        let cols = n == 0 ? 1 : min(maxCols, 7, max(min(n, 3), Int(ceil(Double(n).squareRoot() * 1.25))))
        let rows = n == 0 ? 0 : Int(ceil(Double(n) / Double(cols)))
        var gridWidth = n == 0 ? 260 : CGFloat(cols) * StackGrid.cellWidth + CGFloat(cols - 1) * StackGrid.hSpacing
        // Collections get a bigger header (icon, name, Open All), so they need a little more room.
        if headerIcon != nil { gridWidth = max(gridWidth, 270) }
        let fullGridHeight = rows == 0 ? 60 : CGFloat(rows) * StackGrid.cellHeight + CGFloat(rows - 1) * StackGrid.vSpacing
        let header = headerIcon != nil ? StackGrid.richHeaderHeight : StackGrid.headerHeight
        let chrome = header + (folder != nil || edit != nil ? StackGrid.footerHeight : 0) + StackGrid.padding * 2

        let gap: CGFloat = 6
        let maxHeight = Self.side == .bottom ? screen.visibleFrame.maxY - anchor.y - gap - 10 : screen.visibleFrame.height - 20
        let gridHeight = min(fullGridHeight, max(StackGrid.cellHeight, maxHeight - chrome))
        let size = NSSize(width: gridWidth + StackGrid.padding * 2, height: gridHeight + chrome)

        // Next to the icon, but slid along so it stays fully on screen.
        let (frame, growFrom) = Self.place(size, anchor: anchor, screen: screen)

        state.hovered = nil
        state.shown = false
        let view = StackGrid(title: title, items: items, folder: folder, columns: cols,
                             gridHeight: gridHeight, scrolls: fullGridHeight > gridHeight,
                             look: look, model: model, state: state,
                             growFrom: growFrom,
                             removeFromCollection: removeFromCollection, close: close,
                             subtitle: subtitle, headerIcon: headerIcon, openAll: openAll, edit: edit)

        present(view, frame: frame)
    }

    /// Opens a widget's popup above its tile.
    func showPanel<V: View>(_ content: V, title: String, size: NSSize, anchor: NSPoint,
                            screen: NSScreen, look: DockLook, scale: CGFloat = 1, squeezeToFit: Bool = false,
                            skin: PopupSkin = PopupSkin()) {
        hide()
        // Laid out at its normal size, then zoomed, so everything inside grows or shrinks together.
        let shown = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let (frame, growFrom) = Self.place(shown, anchor: anchor, screen: screen)
        state.hovered = nil
        state.shown = false
        let view = PopupChrome(state: state, title: title, growFrom: growFrom, look: look,
                               squeezeToFit: squeezeToFit, skin: skin) { content }
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: shown.width, height: shown.height)
        present(view, frame: frame)
    }

    private func present<V: View>(_ view: V, frame: NSRect) {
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
        host.sizingOptions = []   // the window size is worked out above; don't let SwiftUI change it
        panel.contentView = host
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        window = panel

        // Springs up out of the icon.
        DispatchQueue.main.async { [state] in
            withAnimation(PopupAnimation.current.animation(speed: PopupAnimation.currentSpeed)) { state.shown = true }
        }
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }
}

final class StackPopupState: ObservableObject {
    @Published var hovered: String? = nil
    @Published var shown = false
}

struct StackGrid: View {
    static let iconSize: CGFloat = 64
    static let cellWidth: CGFloat = 96
    static let cellHeight: CGFloat = 104
    static let hSpacing: CGFloat = 4
    static let vSpacing: CGFloat = 6
    static let headerHeight: CGFloat = 34
    static let richHeaderHeight: CGFloat = 46
    static let footerHeight: CGFloat = 34
    static let padding: CGFloat = 14

    let title: String
    let items: [DockItem]
    let folder: DockItem?
    let columns: Int
    let gridHeight: CGFloat
    let scrolls: Bool
    let look: DockLook
    let model: DockModel
    @ObservedObject var state: StackPopupState
    /// The spot (as a share of the popup's size) it grows out of: the icon.
    let growFrom: UnitPoint
    let removeFromCollection: ((DockItem) -> Void)?
    let close: () -> Void
    // Collections only: a line under the name, the collection's icon, and its buttons.
    var subtitle: String? = nil
    var headerIcon: AnyView? = nil
    var openAll: (() -> Void)? = nil
    var edit: (() -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            content
                .frame(width: geo.size.width, height: geo.size.height)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .modifier(PopupReveal(shown: state.shown, anchor: growFrom))
        }
    }

    private var background: some View {
        // Exactly the same look as the dock bar.
        DockBackground(appearance: look.appearance, cornerRadius: 24,
                       variant: look.variant, scrim: look.scrim, subdued: look.subdued)
    }

    private var content: some View {
        VStack(spacing: 0) {
            if let headerIcon {
                richHeader(headerIcon)
            } else {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .frame(height: Self.headerHeight)
            }
            if items.isEmpty {
                Text(folder == nil ? "Drag apps onto this icon in the dock to add them."
                                   : "This folder is empty.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(height: gridHeight)
            } else if scrolls {
                ScrollView(.vertical, showsIndicators: true) { grid }
                    .frame(height: gridHeight)
            } else {
                grid.frame(height: gridHeight, alignment: .top)
            }
            if let folder {
                Button {
                    close()
                    NSWorkspace.shared.open(folder.url)
                } label: {
                    HStack(spacing: 4) {
                        Text("Open in Finder")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(state.hovered == "finder" ? 0.18 : 0.10)))
                    .contentShape(Capsule())
                }
                .buttonStyle(DockButtonStyle())
                .onHover { inside in
                    if inside { state.hovered = "finder" } else if state.hovered == "finder" { state.hovered = nil }
                }
                .frame(height: Self.footerHeight)
            } else if let edit {
                pill("Edit Collection…", symbol: "slider.horizontal.3", id: "edit") {
                    close()
                    edit()
                }
                .frame(height: Self.footerHeight)
            }
        }
        .padding(Self.padding)
    }

    /// The collection header: its icon, name and app count, with Open All on the right.
    private func richHeader(_ icon: AnyView) -> some View {
        HStack(spacing: 10) {
            icon.frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let openAll, !items.isEmpty {
                pill("Open All", symbol: "arrow.up.forward.app", id: "openAll") {
                    close()
                    openAll()
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.richHeaderHeight, alignment: .center)
    }

    /// A small rounded button, like the Apple Dock's "Open in Finder".
    private func pill(_ text: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(text)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(state.hovered == id ? 0.18 : 0.10)))
            .contentShape(Capsule())
        }
        .buttonStyle(DockButtonStyle())
        .onHover { inside in
            if inside { state.hovered = id } else if state.hovered == id { state.hovered = nil }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cellWidth), spacing: Self.hSpacing), count: columns),
                  spacing: Self.vSpacing) {
            ForEach(items) { item in cell(item) }
        }
    }

    private func cell(_ item: DockItem) -> some View {
        Button {
            close()
            model.open(item)
        } label: {
            VStack(spacing: 4) {
                Image(nsImage: model.icon(for: item)).resizable().interpolation(.high)
                    .frame(width: Self.iconSize, height: Self.iconSize)
                    .scaleEffect(state.hovered == item.id ? 1.07 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.7), value: state.hovered == item.id)
                Text(item.name)
                    .font(.system(size: 11.5))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .frame(width: Self.cellWidth - 8, height: 30, alignment: .top)
                Circle().fill(Color.primary.opacity(0.8))
                    .frame(width: 4, height: 4)
                    .opacity(model.isRunning(item) ? 1 : 0)
            }
            .frame(width: Self.cellWidth, height: Self.cellHeight)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(state.hovered == item.id ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(DockButtonStyle())
        .onHover { inside in
            if inside { state.hovered = item.id } else if state.hovered == item.id { state.hovered = nil }
        }
        .contextMenu {
            Button("Open") { close(); model.open(item) }
            Button("Show in Finder") {
                close()
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            if let removeFromCollection {
                Divider()
                Button("Remove from Collection") { removeFromCollection(item) }
            }
        }
    }
}

/// How a popup appears, following Settings > Behaviour > Animations.
struct PopupReveal: ViewModifier {
    let shown: Bool
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        let style = PopupAnimation.current
        return content
            .scaleEffect(shown ? 1 : style.startScale, anchor: anchor)
            .offset(y: shown ? 0 : style.startOffset)
            .opacity(shown ? 1 : 0)
    }
}

// MARK: - Folder styles (Grid, Fan, List), like the Apple Dock's "Display as"

/// How a folder or collection opens: a grid, a fan curving up from the icon, or a list.
enum StackStyle: String, CaseIterable {
    case grid, fan, list
    var title: String {
        switch self {
        case .grid: return "Grid"
        case .fan: return "Fan"
        case .list: return "List"
        }
    }

    /// The style for one folder: its own choice (right-click > Display as), or the default
    /// from Settings > Appearance.
    static func style(for id: String) -> StackStyle {
        let own = (UserDefaults.standard.dictionary(forKey: "stackStyles") as? [String: String])?[id]
        return StackStyle(rawValue: own ?? "") ?? defaultStyle
    }

    static var defaultStyle: StackStyle {
        StackStyle(rawValue: UserDefaults.standard.string(forKey: "stackStyle") ?? "") ?? .grid
    }

    /// Whether this folder has its own style rather than using the default.
    static func hasOwnStyle(_ id: String) -> Bool {
        (UserDefaults.standard.dictionary(forKey: "stackStyles") as? [String: String])?[id] != nil
    }

    static func set(_ style: StackStyle?, for id: String) {
        var all = UserDefaults.standard.dictionary(forKey: "stackStyles") as? [String: String] ?? [:]
        all[id] = style?.rawValue
        UserDefaults.standard.set(all, forKey: "stackStyles")
    }
}

/// The right-click menu on an item inside a stack (same for every style).
struct StackItemMenu: View {
    let item: DockItem
    let model: DockModel
    let removeFromCollection: ((DockItem) -> Void)?
    let close: () -> Void

    var body: some View {
        Button("Open") { close(); model.open(item) }
        Button("Show in Finder") {
            close()
            NSWorkspace.shared.activateFileViewerSelecting([item.url])
        }
        if let removeFromCollection {
            Divider()
            Button("Remove from Collection") { removeFromCollection(item) }
        }
    }
}

/// Fan: icons curving up out of the dock icon, each with its name beside it.
struct StackFan: View {
    static let step: CGFloat = 56
    static let icon: CGFloat = 48
    static let labelRoom: CGFloat = 220
    static let width: CGFloat = labelRoom + 12 + icon + 60
    /// Where the bottom icon's centre sits, across the popup.
    static let column: CGFloat = labelRoom + 12 + icon / 2
    static let maxItems = 15

    static func height(count: Int, folder: Bool) -> CGFloat {
        CGFloat(min(count, maxItems) + (folder ? 1 : 0)) * step + 12
    }

    let items: [DockItem]
    let folder: DockItem?
    let model: DockModel
    @ObservedObject var state: StackPopupState
    let growFrom: UnitPoint
    let removeFromCollection: ((DockItem) -> Void)?
    let close: () -> Void

    /// How far up the fan each row is (0 = just above the dock), and how much it leans.
    private func bend(_ i: Int) -> CGFloat { 0.16 * CGFloat(i * i) }

    var body: some View {
        GeometryReader { geo in
            let shown = Array(items.prefix(Self.maxItems))
            ZStack(alignment: .topLeading) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, item in
                    fanRow(name: item.name, image: model.icon(for: item), id: item.id, index: i, height: geo.size.height) {
                        close(); model.open(item)
                    }
                    .contextMenu {
                        StackItemMenu(item: item, model: model, removeFromCollection: removeFromCollection, close: close)
                    }
                }
                if let folder {
                    fanRow(name: "Open in Finder", image: NSWorkspace.shared.icon(forFile: folder.url.path),
                           id: "finder", index: shown.count, height: geo.size.height) {
                        close(); NSWorkspace.shared.open(folder.url)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .modifier(PopupReveal(shown: state.shown, anchor: growFrom))
        }
    }

    private func fanRow(name: String, image: NSImage, id: String, index i: Int, height: CGFloat,
                        action: @escaping () -> Void) -> some View {
        let rowWidth = Self.labelRoom + 12 + Self.icon
        let hovered = state.hovered == id
        return Button(action: action) {
                HStack(spacing: 12) {
                    Text(name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(hovered ? Color.accentColor : Color.black.opacity(0.62)))
                        .frame(width: Self.labelRoom, alignment: .trailing)
                    Image(nsImage: image).resizable().interpolation(.high)
                        .frame(width: Self.icon, height: Self.icon)
                        .brightness(hovered ? 0.08 : 0)
                }
                .frame(width: rowWidth, height: Self.step)
                .contentShape(Rectangle())
            }
            .buttonStyle(DockButtonStyle())
            .onHover { inside in
                if inside { state.hovered = id } else if state.hovered == id { state.hovered = nil }
            }
            .rotationEffect(.degrees(Double(i) * 0.9), anchor: .trailing)
            .position(x: Self.column + bend(i) - (rowWidth / 2 - Self.icon / 2),
                      y: height - 6 - Self.step * (CGFloat(i) + 0.5))
    }
}

/// List: a simple menu of names with small icons.
struct StackList: View {
    static let rowHeight: CGFloat = 30
    static let width: CGFloat = 280
    static let padding: CGFloat = 8

    static func height(count: Int, folder: Bool, limit: CGFloat) -> CGFloat {
        let full = CGFloat(max(count, 1)) * rowHeight + padding * 2 + (folder ? rowHeight + 9 : 0)
        return min(full, max(rowHeight * 4, limit))
    }

    let items: [DockItem]
    let folder: DockItem?
    let look: DockLook
    let model: DockModel
    @ObservedObject var state: StackPopupState
    let growFrom: UnitPoint
    let removeFromCollection: ((DockItem) -> Void)?
    let close: () -> Void

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 0) {
                        if items.isEmpty {
                            Text(folder == nil ? "Drag apps onto this icon to add them." : "This folder is empty.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(height: Self.rowHeight)
                        }
                        ForEach(items) { item in
                            row(name: item.name, image: model.icon(for: item), id: item.id) {
                                close(); model.open(item)
                            }
                            .contextMenu {
                                StackItemMenu(item: item, model: model, removeFromCollection: removeFromCollection, close: close)
                            }
                        }
                    }
                }
                if let folder {
                    Divider().padding(.vertical, 4)
                    row(name: "Open in Finder", image: NSWorkspace.shared.icon(forFile: folder.url.path), id: "finder") {
                        close(); NSWorkspace.shared.open(folder.url)
                    }
                }
            }
            .padding(Self.padding)
            .frame(width: geo.size.width, height: geo.size.height)
            .background(DockBackground(appearance: look.appearance, cornerRadius: 14,
                                       variant: look.variant, scrim: look.scrim, subdued: look.subdued))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .modifier(PopupReveal(shown: state.shown, anchor: growFrom))
        }
    }

    private func row(name: String, image: NSImage, id: String, action: @escaping () -> Void) -> some View {
        let hovered = state.hovered == id
        return Button(action: action) {
            HStack(spacing: 8) {
                Image(nsImage: image).resizable().interpolation(.high)
                    .frame(width: 20, height: 20)
                Text(name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovered ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .frame(height: Self.rowHeight)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hovered ? Color.accentColor : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { state.hovered = id } else if state.hovered == id { state.hovered = nil }
        }
    }
}
