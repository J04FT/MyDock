import AppKit
import Carbon

/// Keyboard control: press Control-Option-D anywhere to bring up the dock, then use
/// the arrow keys to move along it, Return to open, and Escape to leave.
/// The arrow keys are only taken over while the dock is in keyboard mode.
final class KeyboardControl {
    static let shared = KeyboardControl()
    weak var app: AppDelegate?
    private(set) var active = false
    private var mainKey: EventHotKeyRef?
    private var modeKeys: [EventHotKeyRef] = []
    private var handlerInstalled = false
    private var idleWork: DispatchWorkItem?

    private enum Key: UInt32 { case toggle = 1, left, right, up, down, open, escape }

    /// Switches the Control-Option-D shortcut on or off (Settings > Features).
    func setEnabled(_ on: Bool) {
        installHandler()
        if on, mainKey == nil {
            mainKey = register(kVK_ANSI_D, modifiers: UInt32(controlKey | optionKey), .toggle)
        } else if !on {
            if let mainKey { UnregisterEventHotKey(mainKey) }
            mainKey = nil
            stop()
        }
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            DispatchQueue.main.async { KeyboardControl.shared.pressed(id.id) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func register(_ code: Int, modifiers: UInt32 = 0, _ key: Key) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4D59_444B), id: key.rawValue)   // "MYDK"
        RegisterEventHotKey(UInt32(code), modifiers, id, GetApplicationEventTarget(), 0, &ref)
        return ref
    }

    private func pressed(_ raw: UInt32) {
        guard let key = Key(rawValue: raw), let app else { return }
        switch key {
        case .toggle: active ? stop() : start()
        case .left, .up: move(-1)
        case .right, .down: move(1)
        case .open:
            if let id = app.ui.keyboardID { app.ui.openItem(id) }
            stop()
        case .escape: stop()
        }
        if active { stopLater() }
    }

    private func start() {
        guard let app, !active else { return }
        active = true
        app.setDockHidden(false)
        // Take over the arrow keys, Return and Escape just while choosing.
        for (code, key) in [(kVK_LeftArrow, Key.left), (kVK_RightArrow, .right), (kVK_UpArrow, .up),
                            (kVK_DownArrow, .down), (kVK_Return, .open), (kVK_Escape, .escape)] {
            if let ref = register(code, key) { modeKeys.append(ref) }
        }
        let ids = orderedIDs()
        app.ui.keyboardID = ids.first
        app.ui.hoveredID = ids.first
    }

    func stop() {
        guard active else { return }
        active = false
        modeKeys.forEach { UnregisterEventHotKey($0) }
        modeKeys = []
        idleWork?.cancel()
        guard let app else { return }
        app.ui.keyboardID = nil
        app.ui.hoveredID = nil
        if app.autoHide { app.checkMouse() }
    }

    /// Leaves keyboard mode by itself after 10 seconds without a key press.
    private func stopLater() {
        idleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    private func move(_ step: Int) {
        guard let app else { return }
        let ids = orderedIDs()
        guard !ids.isEmpty else { return }
        let i = app.ui.keyboardID.flatMap { ids.firstIndex(of: $0) } ?? 0
        let next = ids[(i + step + ids.count) % ids.count]
        app.ui.keyboardID = next
        app.ui.hoveredID = next
    }

    /// Everything in the dock you can open, left to right (top to bottom on a side dock).
    private func orderedIDs() -> [String] {
        guard let app else { return [] }
        return app.ui.tileFrames
            .filter { !WidgetCenter.isDivider($0.key) && $0.key != "spacer" }
            .sorted { $0.value.minX < $1.value.minX }
            .map(\.key)
    }
}
