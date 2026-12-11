import AppKit
import SwiftUI

/// Sound effects (Settings > Features > Sounds). Off until you turn them on.
/// A short sound plays when an app opens from the dock, when an app quits, and when
/// you drop something onto the dock. Each one can use any of the Mac's own alert sounds.
enum DockSound: String, CaseIterable {
    case open, close, drop

    var title: String {
        switch self {
        case .open: return "App opens"
        case .close: return "App quits"
        case .drop: return "Something dropped on the dock"
        }
    }

    /// The sound each one starts with (the first of these this Mac has).
    var preferred: [String] {
        switch self {
        case .open: return ["Pop", "Tink", "Purr"]
        case .close: return ["Bottle", "Blow", "Submarine"]
        case .drop: return ["Purr", "Frog", "Morse"]
        }
    }
}

final class SoundEffects: ObservableObject {
    static let shared = SoundEffects()
    private let store = UserDefaults.standard

    /// How loud, from 0 to 1.
    @Published var volume: Double = UserDefaults.standard.object(forKey: "soundVolume") as? Double ?? 0.5 {
        didSet { store.set(volume, forKey: "soundVolume") }
    }
    /// Which sound each event uses ("None" = silent for that one).
    @Published var choices: [String: String] = UserDefaults.standard.dictionary(forKey: "soundChoices") as? [String: String] ?? [:] {
        didSet { store.set(choices, forKey: "soundChoices") }
    }

    /// The Mac's own alert sounds (from /System/Library/Sounds), by name.
    lazy var available: [String] = {
        var names = Set<String>()
        for dir in ["/System/Library/Sounds", NSHomeDirectory() + "/Library/Sounds"] {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            for file in files where ["aiff", "aif", "wav", "caf", "mp3", "m4a"].contains((file as NSString).pathExtension.lowercased()) {
                names.insert((file as NSString).deletingPathExtension)
            }
        }
        return names.sorted()
    }()

    private var loaded: [String: NSSound] = [:]
    private var closeObserver: NSObjectProtocol?

    private init() {
        // An app quitting (only normal apps with a window, not helpers in the background).
        closeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self?.play(.close)
        }
    }

    /// Turned on in Settings > Features.
    var isOn: Bool { store.object(forKey: "soundsOn") as? Bool ?? false }

    /// The sound picked for an event (or its starting sound).
    func choice(for event: DockSound) -> String {
        if let picked = choices[event.rawValue] { return picked }
        return event.preferred.first(where: { available.contains($0) }) ?? available.first ?? "None"
    }

    func setChoice(_ name: String, for event: DockSound) {
        choices[event.rawValue] = name
        preview(name)
    }

    /// Plays the sound for something that just happened (if sounds are on).
    func play(_ event: DockSound) {
        guard isOn else { return }
        let name = choice(for: event)
        guard name != "None" else { return }
        preview(name)
    }

    /// Plays a sound by name, at the chosen volume.
    func preview(_ name: String) {
        guard name != "None", let sound = sound(named: name) else { return }
        sound.stop()
        sound.volume = Float(max(0, min(1, volume)))
        sound.play()
    }

    private func sound(named name: String) -> NSSound? {
        if let s = loaded[name] { return s }
        let s = NSSound(named: NSSound.Name(name))?.copy() as? NSSound
        loaded[name] = s
        return s
    }
}

/// Settings > Behaviour > Sounds.
struct SoundSettings: View {
    @ObservedObject var sounds = SoundEffects.shared

    var body: some View {
        Section {
            ForEach(DockSound.allCases, id: \.self) { event in
                HStack {
                    Picker(event.title, selection: Binding(get: { sounds.choice(for: event) },
                                                           set: { sounds.setChoice($0, for: event) })) {
                        Text("None").tag("None")
                        ForEach(sounds.available, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                    Button { sounds.preview(sounds.choice(for: event)) } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.borderless)
                    .help("Play it")
                }
            }
            LabeledContent("Volume") {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $sounds.volume, in: 0.05...1, onEditingChanged: { editing in
                        if !editing { sounds.preview(sounds.choice(for: .open)) }
                    })
                    Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Sounds")
        } footer: {
            Text("These are your Mac's own alert sounds. Sounds you add to Library/Sounds in your home folder show up here too.")
                .foregroundStyle(.secondary)
        }
    }
}
