import Foundation

// MARK: - Duet parts from a source's singer marks
//
// Apple's TTML marks each line's singer with `ttm:agent` ("v1", "v2"),
// declaring each agent in the head as a person or a group (the group is a
// line both or all sing). Lyrics+ relays the same marks as each entry's
// `element.singer`, with the agents' types in its metadata. These become
// `LyricsFetcher.Line.part`: the first person is the main part, any other
// person the duet part, a group both. A song whose marks name one singer
// only has no parts.

enum LyricParts {
    /// A declared agent: its id ("v1") and type ("person", "group",
    /// "character", "other"), when given.
    struct Agent: Equatable {
        var id: String
        var type: String?
    }

    /// Each line's part, from its agent id (nil for none) and the agents the
    /// source declared, in their order. Nil throughout when the lines name
    /// fewer than two parts.
    static func parts(lines agents: [String?], declared: [Agent]) -> [LyricsFetcher.Line.Part?] {
        var types: [String: String] = [:]
        for agent in declared where types[agent.id] == nil { types[agent.id] = agent.type?.lowercased() ?? "" }
        let sung = Set(agents.compactMap { $0 })
        func isGroup(_ id: String) -> Bool {
            if let type = types[id], !type.isEmpty { return type == "group" }
            // Undeclared: Apple numbers its group agent from 1000 ("v1000").
            guard id.hasPrefix("v"), let number = Int(id.dropFirst()) else { return false }
            return (1000..<2000).contains(number)
        }
        // People in their declared order, then any undeclared in the order
        // they first sing.
        var people = declared.map(\.id).filter { sung.contains($0) && !isGroup($0) }
        for id in agents.compactMap({ $0 }) where !isGroup(id) && !people.contains(id) { people.append(id) }
        let main = people.first
        let parts: [LyricsFetcher.Line.Part?] = agents.map { id in
            guard let id else { return nil }
            if isGroup(id) { return .both }
            return id == main ? .main : .duet
        }
        return Set(parts.compactMap { $0 }).count >= 2 ? parts : agents.map { _ in nil }
    }

    /// Whether any of `lines` is marked as another part than the main one.
    static func hasParts(_ lines: [LyricsFetcher.Line]) -> Bool {
        lines.contains { $0.part == .duet || $0.part == .both }
    }
}
