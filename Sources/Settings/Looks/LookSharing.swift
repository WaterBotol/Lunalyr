import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Share a Look
//
// A Look as a small file (`.lunalyrlook`, JSON) or a one-line code, to send
// to someone else or keep as a backup of a Look. It lives where Looks
// already are: each Look tile's context menu (Export…, Copy Look Code,
// Import Look…) and the Looks grid, which takes a dropped file or code.
//
// What travels is exactly what a Look covers (`LookValues`): the wallpaper
// type, layout, typeface (and its family name), entrance, entrance mix and
// highlight colour. Never a path, an imported wallpaper file, a token or a
// per-machine setting.
//
// Reading is tolerant, because a file may come from a newer or older
// Lunalyr, or from someone's hand: unknown keys are ignored, and a value
// this version doesn't know falls back to a safe one, field by field, so the
// rest of the Look still comes in. Only something that isn't a Look at all
// is refused. An import adds a Look of the person's own; it never applies it.

/// The file and code format, version 1.
struct LookShare: Equatable {
    /// One Look to share: its name and values.
    struct Entry: Equatable {
        var name: String
        var values: LookValues
    }

    var looks: [Entry]

    static let format = "lunalyr.look"
    static let version = 1
    /// A code starts with this, so a code is told from any other text.
    static let codePrefix = "lunalyr-look:"
    static let fileExtension = "lunalyrlook"
    /// Larger than any real file by far; anything bigger is refused unread.
    static let maximumBytes = 64 * 1024
    /// At most this many Looks come in from one file.
    static let maximumLooks = 50

    enum Failure: Error, Equatable {
        case notALook
        case tooLarge
        case empty

        var message: String {
            switch self {
            case .notALook: return "That isn’t a Lunalyr Look."
            case .tooLarge: return "That file is too large to be a Look."
            case .empty: return "That Look file has no Looks in it."
            }
        }
    }

    // MARK: Writing

    /// Pretty JSON, for a file a person might open and read.
    func fileData() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(Wire(self))) ?? Data()
    }

    /// "lunalyr-look:" and base64url of compact JSON: one line to paste
    /// into a message.
    func code() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(Wire(self))) ?? Data()
        let base64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return Self.codePrefix + base64
    }

    /// The file name a Look is offered under: its name, made safe.
    static func fileName(for name: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters)
        let cleaned = name.unicodeScalars.map { unsafe.contains($0) ? "-" : String($0) }.joined()
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty ? "Look" : trimmed) + "." + fileExtension
    }

    // MARK: Reading

    /// A file's contents or a code (with surrounding text trimmed).
    static func read(_ data: Data) -> Result<LookShare, Failure> {
        guard data.count <= maximumBytes else { return .failure(.tooLarge) }
        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix(codePrefix) { return read(code: trimmed) }
        }
        return decode(json: data)
    }

    static func read(code raw: String) -> Result<LookShare, Failure> {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= maximumBytes else { return .failure(.tooLarge) }
        guard text.hasPrefix(codePrefix) else { return .failure(.notALook) }
        var base64 = String(text.dropFirst(codePrefix.count))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 = base64.filter { !$0.isWhitespace }
        while base64.count % 4 != 0 { base64.append("=") }
        guard let data = Data(base64Encoded: base64) else { return .failure(.notALook) }
        return decode(json: data)
    }

    private static func decode(json data: Data) -> Result<LookShare, Failure> {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              root["format"] as? String == format else { return .failure(.notALook) }
        let raw = (root["looks"] as? [Any]) ?? []
        let looks = raw.prefix(maximumLooks).compactMap { ($0 as? [String: Any]).flatMap(entry(from:)) }
        return looks.isEmpty ? .failure(.empty) : .success(LookShare(looks: looks))
    }

    /// One Look from its fields. A field that is missing, of the wrong type
    /// or not a value this version knows takes its safe stand-in; nil only
    /// when the entry names no wallpaper, layout or typeface it can read at
    /// all (nothing to show of it).
    static func entry(from fields: [String: Any]) -> Entry? {
        let wallpaper = (fields["wallpaper"] as? String).flatMap(Settings.BackgroundMode.init(rawValue:))
        let layoutRaw = fields["layout"] as? String
        let layout = layoutRaw.flatMap(LyricComposition.saved)
        let typefaceRaw = (fields["typeface"] as? String).flatMap(Settings.FontChoice.init(rawValue:))
        guard wallpaper != nil || layout != nil || typefaceRaw != nil else { return nil }

        var typeface = typefaceRaw ?? ShippedDefaults.fontChoice
        var family: String?
        if typeface.takesFamily {
            family = (fields["fontFamily"] as? String).flatMap(Settings.normalizedFontFamily)
            switch typeface {
            case .google:
                // Choosing a Google font downloads it, so only the catalogue's
                // families come in from someone else's file.
                if let name = family, GoogleFontsCatalog.allFamilies.contains(name) { break }
                typeface = ShippedDefaults.fontChoice
                family = nil
            default:
                // An installed family missing on this Mac draws the default
                // and comes back if the font is installed (`resolveInstalledFont`).
                if family == nil { typeface = ShippedDefaults.fontChoice }
            }
        }

        // Entrances read through `WordArrival.saved`/`savedMix`, as every
        // stored entrance does, so a retired one comes in as its heir.
        var entrance = (fields["entrance"] as? String).map { WordArrival.saved($0) ?? .automatic } ?? .automatic
        var mix: [String]?
        if entrance == .mix {
            let known = Set(WordArrival.mixChoices.map(\.rawValue))
            let stored = ((fields["entranceMix"] as? [Any]) ?? []).compactMap { $0 as? String }
            let unique = WordArrival.savedMix(stored).filter(known.contains)
            if unique.isEmpty { entrance = .automatic } else { mix = unique }
        }

        var highlight = (fields["highlight"] as? String).flatMap(LyricHighlightMode.init(rawValue:)) ?? .album
        var hex: String?
        if highlight == .custom {
            hex = (fields["highlightCustomHex"] as? String).flatMap(Self.hex)
            if hex == nil { highlight = .album }
        }

        // (A mix of layouts this version does not know comes in as Custom Mix.)
        let turns = (fields["mix"] as? String).flatMap { LyricMix.title($0) == nil ? nil : $0 }
        let values = LookValues(wallpaper: wallpaper ?? .auto, layout: layout, mix: turns, typeface: typeface, fontFamily: family,
                                entrance: entrance, entranceMix: mix, highlight: highlight, highlightCustomHex: hex)
        return Entry(name: Self.name(fields["name"] as? String), values: values)
    }

    /// "#RRGGBB" in capitals, or nil.
    static func hex(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard text.count == 7, text.hasPrefix("#"),
              text.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
        return text.uppercased()
    }

    /// The name, tidied and cut to what the name sheet allows; "Shared Look"
    /// when there is none.
    static func name(_ raw: String?) -> String {
        let words = (raw ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let tidy = String(String.UnicodeScalarView(words)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let cut = String(tidy.prefix(LookNameSheet.maximumLength)).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? "Shared Look" : cut
    }

    // MARK: Wire format

    /// What is written. Raw values, so a reader on another version can
    /// still make sense of what it knows.
    private struct Wire: Encodable {
        struct Entry: Encodable {
            var name: String
            var wallpaper: String
            var layout: String?
            var mix: String?
            var typeface: String
            var fontFamily: String?
            var entrance: String?
            var entranceMix: [String]?
            var highlight: String
            var highlightCustomHex: String?
        }

        var format = LookShare.format
        var version = LookShare.version
        var looks: [Entry]

        init(_ share: LookShare) {
            looks = share.looks.map { entry in
                let values = entry.values
                return Entry(name: entry.name, wallpaper: values.wallpaper.rawValue, layout: values.layout?.rawValue, mix: values.mix,
                             typeface: values.typeface.rawValue, fontFamily: values.fontFamily,
                             entrance: values.entrance?.rawValue, entranceMix: values.entranceMix,
                             highlight: values.highlight.rawValue, highlightCustomHex: values.highlightCustomHex)
            }
        }
    }
}

extension UTType {
    /// A shared Look: JSON underneath.
    static var lunalyrLook: UTType {
        UTType(filenameExtension: LookShare.fileExtension, conformingTo: .json) ?? .json
    }
}

// MARK: - Store

extension LookStore {
    /// Adds every Look in `share` as one of the person's own, under a
    /// name not in use, with a new id. Settings are left as they are.
    @discardableResult
    func importLooks(_ share: LookShare) -> [Look] {
        share.looks.map { add(values: $0.values, named: $0.name) }
    }
}

// MARK: - The Looks grid's sharing actions

/// Export, copy and import for the Looks in Settings: the tile context
/// menu's items and the grid's drop handling.
@MainActor
enum LookSharing {
    /// Saves `look` to a file the person names.
    static func export(_ look: Look) {
        let panel = NSSavePanel()
        panel.title = "Export Look"
        panel.message = "A small file with this Look’s wallpaper, layout, typeface, entrance and highlight colour."
        panel.nameFieldStringValue = LookShare.fileName(for: look.name)
        panel.allowedContentTypes = [.lunalyrLook]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = LookShare(looks: [.init(name: look.name, values: look.values)]).fileData()
        try? data.write(to: url, options: .atomic)
    }

    /// Puts the Look's code on the clipboard.
    static func copyCode(_ look: Look, pasteboard: NSPasteboard = .general) {
        let code = LookShare(looks: [.init(name: look.name, values: look.values)]).code()
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
    }

    /// Asks for Look files and adds what they hold. The message to show
    /// afterwards, or nil when cancelled.
    static func importFromPanel(into store: LookStore) -> String? {
        let panel = NSOpenPanel()
        panel.title = "Import Look"
        panel.allowedContentTypes = [.lunalyrLook]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return nil }
        return importFiles(panel.urls, into: store)
    }

    static func importFiles(_ urls: [URL], into store: LookStore) -> String {
        var added: [Look] = []
        var failure: LookShare.Failure?
        for url in urls {
            switch read(url) {
            case .success(let share): added += store.importLooks(share)
            case .failure(let problem): failure = failure ?? problem
            }
        }
        return summary(added: added, failure: failure)
    }

    static func importCode(_ text: String, into store: LookStore) -> String {
        switch LookShare.read(code: text) {
        case .success(let share): return summary(added: store.importLooks(share), failure: nil)
        case .failure(let problem): return problem.message
        }
    }

    /// A file's contents, refused unread when it is too large.
    static func read(_ url: URL) -> Result<LookShare, LookShare.Failure> {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= LookShare.maximumBytes else { return .failure(.tooLarge) }
        guard let data = try? Data(contentsOf: url) else { return .failure(.notALook) }
        return LookShare.read(data)
    }

    /// "Added “Late night” to your Looks." or why nothing came in.
    static func summary(added: [Look], failure: LookShare.Failure?) -> String {
        switch added.count {
        case 0: return (failure ?? .notALook).message
        case 1: return "Added “\(added[0].name)” to your Looks."
        default: return "Added \(added.count) Looks to your Looks."
        }
    }

    /// What the grid accepts dropped: Look files and codes.
    static let dropTypes: [UTType] = [.fileURL, .plainText, .utf8PlainText]

    /// Reads dropped items; `done` gets the message once all are read.
    static func accept(_ providers: [NSItemProvider], into store: LookStore, done: @escaping @MainActor (String) -> Void) -> Bool {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        let texts = providers.filter { !$0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            && $0.canLoadObject(ofClass: NSString.self) }
        guard !files.isEmpty || !texts.isEmpty else { return false }
        if let file = files.first {
            _ = file.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in
                    guard let url, url.pathExtension.lowercased() == LookShare.fileExtension || url.pathExtension.lowercased() == "json"
                    else { done(LookShare.Failure.notALook.message); return }
                    done(importFiles([url], into: store))
                }
            }
        } else if let text = texts.first {
            _ = text.loadObject(ofClass: NSString.self) { string, _ in
                let value = (string as? NSString).map(String.init) ?? ""
                Task { @MainActor in done(importCode(value, into: store)) }
            }
        }
        return true
    }
}

/// The context menu items every Look tile gets.
struct LookShareMenuItems: View {
    let look: Look
    let store: LookStore
    /// Opens the sheet a code is pasted into.
    let addCode: () -> Void
    let report: (String) -> Void

    var body: some View {
        Button("Export “\(look.name)”…") { LookSharing.export(look) }
        Button("Copy Look Code") {
            LookSharing.copyCode(look)
            report("Copied the code for “\(look.name)”.")
        }
        Divider()
        Button("Import Look…") {
            if let message = LookSharing.importFromPanel(into: store) { report(message) }
        }
        Button("Add Look from Code…", action: addCode)
    }
}

/// What the last export, copy or import said, under the grid, for a few
/// seconds; nothing (and no height) otherwise.
struct LookShareCaption: View {
    @Binding var message: String?

    static let hold: Duration = .seconds(6)

    var body: some View {
        if let message {
            Text(message)
                .font(LunalyrDesign.Studio.TypeScale.caption)
                .foregroundStyle(Color.studio(.ink2))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
                .onAppear { LunalyrExtras.announceToVoiceOver(message) }
                .task(id: message) {
                    try? await Task.sleep(for: Self.hold)
                    guard !Task.isCancelled else { return }
                    self.message = nil
                }
        }
    }
}

/// One field to paste a Look code into, and Add.
struct LookCodeSheet: View {
    let commit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @FocusState private var focused: Bool

    /// Why `code` can't be added, or nil (nothing typed yet is not a problem).
    static func problem(with code: String) -> String? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if case .failure(let failure) = LookShare.read(code: trimmed) { return failure.message }
        return nil
    }

    var body: some View {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let problem = Self.problem(with: code)
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Look from Code")
                .font(LunalyrDesign.Studio.TypeScale.section)
            TextField("Code", text: $code, prompt: Text(verbatim: LookShare.codePrefix + "…"))
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(add)
                .frame(width: 320)
            Text(problem ?? "Paste a code someone copied from their Looks. It’s added to your Looks; nothing changes until you choose it.")
                .font(LunalyrDesign.Studio.TypeScale.caption)
                .foregroundStyle(Color.studio(.ink2))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 320, alignment: .leading)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty || problem != nil)
            }
        }
        .padding(20)
        .onAppear { focused = true }
    }

    private func add() {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, Self.problem(with: trimmed) == nil else { return }
        commit(trimmed)
        dismiss()
    }
}

/// Lets the Looks grid take a dropped Look file or code, ringing the grid
/// while one is held over it.
struct LookDropTarget: ViewModifier {
    let store: LookStore
    let report: (String) -> Void
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.studio(.accent), style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                        .padding(-4)
                        .accessibilityHidden(true)
                }
            }
            .onDrop(of: LookSharing.dropTypes, isTargeted: $targeted) { providers in
                LookSharing.accept(providers, into: store) { report($0) }
            }
    }
}
