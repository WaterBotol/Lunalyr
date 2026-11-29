import Foundation

// MARK: - The Microphones menu
//
// One list for the menu-bar panel's Microphones › and Karaoke Controls'
// Add Microphone ›, as designed (score-notes/panel-mics-two-menu.png):
//
//     Microphones                       (header)
//     ✓ Shure MV7                 Mic 1
//       MacBook Air Microphone
//     ──────────
//     Scarlett 4i4 (4 inputs)           (header)
//       Scarlett 4i4 · Input 1
//     ✓ Scarlett 4i4 · Input 2    Mic 2
//     …
//
// Plain devices (built-in mics, Bluetooth headsets, USB mics) are picked
// whole; an audio interface (`KaraokeInputDevice.isInterface`) is picked an
// input at a time, under a header of its own. A picked device that is
// unplugged stays picked: it is listed at the end, greyed, "(not
// connected)". Numbers follow the pick order, as the engine's do.

enum KaraokeMicMenu {
    enum Mode: Equatable {
        /// The panel: choosing an item picks it, or unpicks it.
        case toggle
        /// Add Microphone: picked items are checked and can't be chosen.
        case add
    }

    struct Entry: Equatable, Identifiable {
        enum Kind: Equatable { case header, item, separator }

        var id: String
        var kind: Kind
        var title = ""
        var checked = false
        var enabled = true
        var greyed = false
        /// "Mic 2" for a picked item.
        var badge: String?
        /// What choosing it adds or removes.
        var pick: KaraokeMicPick?

        static func header(_ title: String, id: String) -> Entry { Entry(id: "header.\(id)", kind: .header, title: title) }
        static func separator(_ id: String) -> Entry { Entry(id: "separator.\(id)", kind: .separator, enabled: false) }
    }

    static let heading = "Microphones"
    static let noneFound = "No Microphones Found"

    /// "Scarlett 4i4 (4 inputs)".
    static func interfaceHeading(_ device: KaraokeInputDevice) -> String { "\(device.name) (\(device.channels) inputs)" }

    /// The menu for `devices` (as Core Audio lists them) and the `picks`.
    static func entries(devices: [KaraokeInputDevice], picks: [KaraokeMicPick], mode: Mode) -> [Entry] {
        let picks = KaraokeMicPick.unique(picks)
        var listed = Set<String>()
        func item(_ pick: KaraokeMicPick, title: String) -> Entry {
            listed.insert(pick.id)
            let index = picks.firstIndex { $0.id == pick.id }
            return Entry(id: pick.id, kind: .item, title: title, checked: index != nil,
                         enabled: mode == .toggle || index == nil,
                         badge: index.map(KaraokeMicPick.defaultName(index:)),
                         pick: index.map { picks[$0] } ?? pick)
        }
        var entries: [Entry] = [.header(heading, id: "microphones")]
        let plain = devices.filter { !$0.isInterface }, interfaces = devices.filter(\.isInterface)
        for device in plain {
            entries.append(item(KaraokeMicPick(uid: device.uid, device: device.name), title: device.name))
            // An input of a plain device picked before (the temporary list
            // offered them): listed under it, so it can be unpicked.
            for pick in picks where pick.uid == device.uid {
                guard let channel = pick.channel, channel < device.channels else { continue }
                entries.append(item(KaraokeMicPick(uid: device.uid, channel: channel, device: device.name),
                                    title: device.inputName(channel)))
            }
        }
        for device in interfaces {
            entries.append(.separator(device.uid))
            entries.append(.header(interfaceHeading(device), id: device.uid))
            // The whole interface, mixed, picked before (a migrated pick).
            if picks.contains(where: { $0.uid == device.uid && $0.channel == nil }) {
                entries.append(item(KaraokeMicPick(uid: device.uid, device: device.name), title: "\(device.name) · All Inputs"))
            }
            for channel in 0..<device.channels {
                entries.append(item(KaraokeMicPick(uid: device.uid, channel: channel, device: device.name),
                                    title: device.inputName(channel)))
            }
        }
        let missing = picks.filter { !listed.contains($0.id) }
        if !missing.isEmpty {
            entries.append(.separator("missing"))
            for pick in missing {
                let index = picks.firstIndex(of: pick) ?? 0
                entries.append(Entry(id: pick.id, kind: .item, title: "\(pick.sourceName()) (not connected)",
                                     checked: true, enabled: mode == .toggle, greyed: true,
                                     badge: KaraokeMicPick.defaultName(index: index), pick: pick))
            }
        }
        if devices.isEmpty && missing.isEmpty {
            entries.append(Entry(id: "none", kind: .item, title: noneFound, enabled: false))
        }
        return entries
    }

    /// The ids of the picks whose device is connected with that input.
    static func connected(_ picks: [KaraokeMicPick], devices: [KaraokeInputDevice]) -> Set<String> {
        Set(picks.filter { pick in
            guard let device = devices.first(where: { $0.uid == pick.uid }) else { return false }
            return pick.channel.map { $0 < device.channels } ?? true
        }.map(\.id))
    }

    /// The entries as the panel's menu items; choosing one runs `choose`.
    @MainActor
    static func menuItems(_ entries: [Entry], choose: @escaping (Entry) -> Void) -> [MenuPanelMenuItem] {
        entries.map { entry in
            switch entry.kind {
            case .separator: return .separator(entry.id)
            case .header: return .header(entry.title, id: entry.id)
            case .item:
                return MenuPanelMenuItem(id: entry.id, title: entry.title, checked: entry.checked, enabled: entry.enabled,
                                         badge: entry.badge, greyed: entry.greyed) { choose(entry) }
            }
        }
    }

    /// Choosing an entry: an unpicked one is added (the next Mic number), a
    /// picked one removed (with its effects).
    @MainActor
    static func choose(_ entry: Entry, options: KaraokeOptions) {
        guard let pick = entry.pick else { return }
        if entry.checked { options.removeMicrophone(id: pick.id) } else { options.addMicrophone(pick) }
    }
}
