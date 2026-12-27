import Foundation

/// Layouts that were cut, and the layout each became.
///
/// Saved data names layouts by their stored names. A cut layout's name is
/// read back as its heir wherever a layout is parsed
/// (`LyricComposition.saved`), and `LayoutCutMigration` moves, once, what
/// cannot be read through: the rotation counts, the per-layout entrance,
/// reveal and preview choices, and the saved Looks.
enum RetiredLayouts {
    struct Retirement: Equatable {
        /// The stored name.
        let name: String
        let heir: LyricComposition
        /// The entrance "Match the style" gave it, so a user who had it
        /// chosen keeps the entrance they saw. `automatic` where that was a
        /// move of the layout's own: the heir's own takes its place.
        let matchTheStyle: WordArrival
        /// The layout a lyric card set in it takes, where that is not its heir.
        var cardHeir: LyricComposition? = nil
        /// Whether its songs in the rotation go to its heir, as they do where
        /// one layout was merged into another. The songs of one that was
        /// taken out (26 Dec 2026) are only dropped.
        var joinsRotation = true
        /// It was out of the rotation until it was added (`LyricComposition.optIn`): one that the counts do not name had no songs.
        var optIn = false
        /// Older names that read as it, and used its per-layout entries.
        var aliases: [String] = []
        /// Its entries in the shipped per-layout choices
        /// (`ShippedDefaults.wordArrivalByStyle` and the rest) before the
        /// cut: what an install that never changed them was seeing.
        var shippedArrival: String? = nil
        var shippedReveal: Bool? = nil
        var shippedPreview: Bool? = nil
        /// Its own settings, which go with it.
        var retiredKeys: [String] = []

        var names: [String] { [name] + aliases }
    }

    /// Layouts merged into another or taken out, in the order they were cut.
    /// (`Retirement.names`: its own name and its aliases.)
    static let merged: [Retirement] = [
        // 27 Nov 2026: one moving column of words, as Spoken is.
        Retirement(name: "cascade", heir: .spoken, matchTheStyle: .lift, shippedArrival: "glide"),
        // 27 Nov 2026: with its links off (the shipped value), a sparser,
        // smaller Scattered. Spread and Links go with it.
        Retirement(name: "constellation", heir: .scattered, matchTheStyle: .orbit,
                   aliases: ["constellationEditorial"], shippedArrival: "lift",
                   shippedReveal: true, shippedPreview: true,
                   retiredKeys: ["constellationSpread", "constellationLinkOpacity"]),
        // 26 Dec 2026, the owner: "i lowk want out with portal echo and
        // mozaic and fable". Echo was Scattered's line with repeats behind it,
        // and their strength goes with it.
        Retirement(name: "echo", heir: .scattered, matchTheStyle: .lift, joinsRotation: false,
                   shippedReveal: true, shippedPreview: true, retiredKeys: ["echoStrength"]),
        // Both bring the line round to the word being sung, each its own way.
        Retirement(name: "portal", heir: .carousel, matchTheStyle: .automatic, joinsRotation: false),
        // Both set words on tiles of the album's colours.
        Retirement(name: "mosaic", heir: .cutout, matchTheStyle: .automatic, joinsRotation: false,
                   shippedArrival: "cutoutHighlight"),
        // Both grow the words that matter. A card ends with its whole line on
        // it, as Fable's page did; Spoken has a word or two there at a time.
        Retirement(name: "fable", heir: .spoken, matchTheStyle: .fade, cardHeir: .scattered, joinsRotation: false),
        // 27 Dec 2026, the owner: "The hold layout looks bad on long held words, lowk just get rid of it". Both give a word its
        // shape by how it is sung.
        Retirement(name: "hold", heir: .swell, matchTheStyle: .automatic, joinsRotation: false, optIn: true),
        // 27 Dec 2026, the owner: "i dont actually like pleat nor vantage, those can go". Shear cuts a word into strips as well,
        // and in Dive a camera flies through the letters too.
        Retirement(name: "pleat", heir: .shear, matchTheStyle: .automatic, joinsRotation: false, optIn: true),
        Retirement(name: "vantage", heir: .dive, matchTheStyle: .automatic, joinsRotation: false, optIn: true),
    ]

    /// Names cut in 2.2, read back as their nearest. Nothing of theirs is
    /// migrated: their per-layout entries are left as they were.
    static let older: [String: LyricComposition] = [
        "constellationEditorial": .scattered,
        "editorial": .scattered,
        "broadside": .hinge,
    ]

    /// The layout a retired name reads as; nil for a name that is not one.
    static func heir(of raw: String) -> LyricComposition? {
        if let merged = merged.first(where: { $0.name == raw }) { return merged.heir }
        return older[raw]
    }
}

/// Moves a cut layout's stored settings to its heir, once per cut layout.
///
/// - The layout chosen and the backing-vocal choice, at the top level (the
///   style being edited), in the kept Desktop and Floating styles and in
///   every monitor's style, where the cut layout's own settings are
///   removed.
/// - The per-layout choices (entrance, Reveal sung words, Faint next-word
///   preview) in each of those: where the cut layout was the one chosen,
///   the heir takes what the cut layout showed (its "Match the style"
///   entrance written out), so nothing on screen changes but the layout.
///   Otherwise the heir keeps its own and the cut layout's entry goes.
/// - The rotation counts: a merged layout's songs in a row are added to its
///   heir's (a layout missing from the counts had 1), at most
///   `LyricLayoutRotation.maximumCount`; those of one taken out are dropped
///   (`Retirement.joinsRotation`), and a rotation of nothing else goes back
///   to the shipped one.
/// - Saved Looks naming the cut layout name its heir, with "Match the
///   style" written out as the entrance it gave.
/// - The lyric card's layout (`Retirement.cardHeir`).
@MainActor
enum LayoutCutMigration {
    /// The names already moved, so a count is never added twice.
    static let doneKey = "custom.defaults.layoutCuts"
    static let arrivalKey = "custom.wordArrivalByStyle"
    static let revealKey = "custom.wordRevealByStyle"
    static let previewKey = "custom.nextWordPreviewByStyle"
    static let compositionKey = "lyricComposition"
    static let backingKey = BackingVocals.styleKey

    /// Returns the names moved this time.
    @discardableResult
    static func run(_ defaults: UserDefaults, cuts: [RetiredLayouts.Retirement] = RetiredLayouts.merged) -> [String] {
        let done = Set(defaults.stringArray(forKey: doneKey) ?? [])
        let pending = cuts.filter { !done.contains($0.name) }
        guard !pending.isEmpty else { return [] }
        migrateCounts(defaults, pending)
        migrateTopLevel(defaults, pending)
        for key in styleKeys(defaults) {
            guard var style = defaults.dictionary(forKey: key) else { continue }
            if migrateStyle(&style, pending) { defaults.set(style, forKey: key) }
        }
        migrateLooks(defaults, pending)
        let card = LunalyrExtras.Keys.lyricCardComposition
        if let cut = pending.first(where: { $0.names.contains(defaults.string(forKey: card) ?? "") }) {
            defaults.set((cut.cardHeir ?? cut.heir).rawValue, forKey: card)
        }
        defaults.set((defaults.stringArray(forKey: doneKey) ?? []) + pending.map(\.name), forKey: doneKey)
        return pending.map(\.name)
    }

    /// The kept Desktop and Floating styles, and every monitor's.
    static func styleKeys(_ defaults: UserDefaults) -> [String] {
        let monitors = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix("custom.look.") && ($0.hasSuffix(".desktop") || $0.hasSuffix(".floating"))
        }
        return LyricsSurface.allCases.map(LyricStyleProfiles.storeKey) + monitors.sorted()
    }

    // MARK: Rotation counts

    static func migrateCounts(_ defaults: UserDefaults, _ cuts: [RetiredLayouts.Retirement]) {
        // Nothing stored reads the shipped counts, which already have none.
        guard var counts = defaults.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int] else { return }
        var dropped = 0
        for cut in cuts {
            let retired: Int = counts[cut.name] ?? (cut.optIn ? 0 : 1)
            if cut.joinsRotation {
                let heir: Int = counts[cut.heir.rawValue] ?? 1
                counts[cut.heir.rawValue] = min(heir + retired, LyricLayoutRotation.maximumCount)
            } else {
                dropped += retired
            }
            counts.removeValue(forKey: cut.name)
        }
        defaults.set(counts, forKey: LyricLayoutRotation.countsKey)
        // (One that was empty already stays so: every layout was switched off.)
        if dropped > 0, LyricLayoutRotation(defaults: defaults).sequence.isEmpty {
            defaults.removeObject(forKey: LyricLayoutRotation.countsKey)
        }
    }

    // MARK: Styles

    /// The style being edited is kept at the top level.
    static func migrateTopLevel(_ defaults: UserDefaults, _ cuts: [RetiredLayouts.Retirement]) {
        let keys = [compositionKey, backingKey, arrivalKey, revealKey, previewKey] + cuts.flatMap(\.retiredKeys)
        var style: [String: Any] = [:]
        for key in keys { if let value = defaults.object(forKey: key) { style[key] = value } }
        guard migrateStyle(&style, cuts) else { return }
        for key in keys {
            if let value = style[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    /// One style's values. Returns whether anything changed.
    static func migrateStyle(_ style: inout [String: Any], _ cuts: [RetiredLayouts.Retirement]) -> Bool {
        var changed = false
        for cut in cuts {
            let chosen = cut.names.contains(style[compositionKey] as? String ?? "")
            if chosen {
                style[compositionKey] = cut.heir.rawValue
                changed = true
            }
            if (style[backingKey] as? String) == cut.name {
                style[backingKey] = cut.heir.rawValue
                changed = true
            }
            for key in cut.retiredKeys where style[key] != nil {
                style.removeValue(forKey: key)
                changed = true
            }
            // Entrance: "Match the style" (or none) is written out as the
            // entrance it gave the cut layout.
            let arrivals = style[arrivalKey] as? [String: String]
            if let moved = move(arrivals, shipped: ShippedDefaults.wordArrivalByStyle, cut: cut, chosen: chosen,
                                retiredValue: { entries in
                                    let raw = entries?[cut.name] ?? (entries == nil ? cut.shippedArrival : nil)
                                    let arrival = WordArrival(rawValue: raw ?? "") ?? .automatic
                                    return (arrival == .automatic ? cut.matchTheStyle : arrival).rawValue
                                }) {
                style[arrivalKey] = moved
                changed = true
            }
            for (key, shipped, shippedValue) in [(revealKey, ShippedDefaults.wordRevealByStyle, cut.shippedReveal),
                                                 (previewKey, ShippedDefaults.nextWordPreviewByStyle, cut.shippedPreview)] {
                let entries = style[key] as? [String: Bool]
                if let moved = move(entries, shipped: shipped, cut: cut, chosen: chosen, retiredValue: { entries in
                    entries?[cut.name] ?? (entries == nil ? shippedValue : nil) ?? true
                }) {
                    style[key] = moved
                    changed = true
                }
            }
        }
        return changed
    }

    /// A per-layout dictionary with the cut layout's entry moved, or nil
    /// when it needs no change. `retiredValue` is what the cut layout
    /// showed, from the stored entries (nil: nothing stored, the shipped
    /// ones were read).
    private static func move<Value>(_ stored: [String: Value]?, shipped: [String: Value],
                                    cut: RetiredLayouts.Retirement, chosen: Bool,
                                    retiredValue: ([String: Value]?) -> Value) -> [String: Value]? {
        if chosen {
            var entries = stored ?? shipped
            entries[cut.heir.rawValue] = retiredValue(stored)
            entries.removeValue(forKey: cut.name)
            return entries
        }
        guard var entries = stored, entries[cut.name] != nil else { return nil }
        entries.removeValue(forKey: cut.name)
        return entries
    }

    // MARK: Looks

    static func migrateLooks(_ defaults: UserDefaults, _ cuts: [RetiredLayouts.Retirement]) {
        guard let data = defaults.data(forKey: LookStore.Keys.saved),
              var looks = try? JSONDecoder().decode([StoredLook].self, from: data) else { return }
        var changed = false
        for index in looks.indices {
            guard let cut = cuts.first(where: { $0.names.contains(looks[index].layout ?? "") }) else { continue }
            looks[index].layout = cut.heir.rawValue
            if looks[index].entrance == WordArrival.automatic.rawValue {
                looks[index].entrance = cut.matchTheStyle.rawValue
            }
            changed = true
        }
        if changed, let encoded = try? JSONEncoder().encode(looks) {
            defaults.set(encoded, forKey: LookStore.Keys.saved)
        }
    }
}
