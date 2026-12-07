import Foundation

/// A one-line description for a task or creature: what the short title means, shown under it in the sea when you
/// click it. The longer, free-form "Details" stay in `Thing.notes`.
///
/// Stored beside `sea.json` in `descriptions.json`, keyed by id, rather than as a new field in the sea file: v1.0.0
/// processes (an agent's MCP server can keep running for days after an upgrade) rewrite `sea.json` with only the
/// fields they know, and would erase every description on their next write. Entries for settled or drifted things
/// are kept so Undo and Restore bring the description back; they're pruned once the thing is gone for good.
extension Store {
    var descriptionsURL: URL { folder.appendingPathComponent("descriptions.json") }
    static let descriptionLimit = 120

    /// One line, trimmed, at most `descriptionLimit` characters.
    static func cleanDescription(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(line.prefix(descriptionLimit))
    }

    func readDescriptions() throws -> [UUID: String] {
        guard FileManager.default.fileExists(atPath: descriptionsURL.path) else { return [:] }
        return try withSeaLock {
            let saved = try loadDescriptions()
            let file = try loadFile()
            let known = Set(file.things.map(\.id)).union(file.gone.map(\.id))
            let valid = saved.filter { known.contains($0.key) }
            if valid.count != saved.count { try saveDescriptions(valid) }
            return valid
        }
    }

    /// An empty description removes the entry. Never call from inside `transact`: both take the sea lock.
    func setDescription(_ text: String, for id: UUID) throws {
        try setDescriptions([id: text])
    }

    /// Applies a batch of description updates in one locked, atomic sidecar write.
    func setDescriptions(_ updates: [UUID: String]) throws {
        guard !updates.isEmpty else { return }
        try withSeaLock {
            var saved = try loadDescriptions()
            for (id, text) in updates {
                let clean = Self.cleanDescription(text)
                if clean.isEmpty { saved[id] = nil } else { saved[id] = clean }
            }
            try saveDescriptions(saved)
        }
    }

    /// The same write for use as a `transact` `beforeWrite`, which already holds the sea lock. `transact` puts it back
    /// if the sea write then fails; one left by a crash in between names no thing and is pruned by the next `readDescriptions`.
    func descriptionWrite(_ text: String, for id: UUID) -> () throws -> Void {
        {
            var saved = try loadDescriptions()
            let clean = Self.cleanDescription(text)
            if clean.isEmpty { saved[id] = nil } else { saved[id] = clean }
            try saveDescriptions(saved)
        }
    }

    private func loadDescriptions() throws -> [UUID: String] {
        guard FileManager.default.fileExists(atPath: descriptionsURL.path) else { return [:] }
        let raw = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: descriptionsURL))
        var result: [UUID: String] = [:]
        for (key, value) in raw { if let id = UUID(uuidString: key) { result[id] = value } }
        return result
    }

    private func saveDescriptions(_ descriptions: [UUID: String]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let raw = Dictionary(uniqueKeysWithValues: descriptions.map { ($0.key.uuidString, $0.value) })
        try Self.encoder().encode(raw).write(to: descriptionsURL, options: .atomic)
    }
}
