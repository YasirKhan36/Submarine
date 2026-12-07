import Foundation

/// Optional clock-time and sub-day lead metadata for dated things.
///
/// Stored beside `sea.json` in `deadlines.json`, keyed by id, rather than as new fields in `sea.json`: long-lived
/// v1.0.0 MCP processes rewrite `sea.json` with only v1.0.0 `Thing` fields and would erase any new field on their
/// next write. `Thing.due` itself stays a canonical ISO-8601 UTC timestamp in `sea.json`; if an older writer changes
/// `Thing.due` directly, the recorded timestamp no longer matches and the sidecar entry is reconciled on read.
struct DeadlineMeta: Codable, Equatable {
    var due: Date
    var hasTime: Bool
    /// Explicit lead time in minutes (for sub-day leads like 30m, 1h, 3h, or `0` for "At time"). When nil,
    /// `Thing.earlyDays` or buoyancy-derived automatic lead time applies.
    var leadMinutes: Int?

    func matches(_ thing: Thing) -> Bool {
        guard let thingDue = thing.due else { return false }
        guard leadMinutes == nil || thing.earlyDays == nil else { return false }
        return abs(thingDue.timeIntervalSince(due)) < 1.5
    }
}

extension Store {
    var deadlinesURL: URL { folder.appendingPathComponent("deadlines.json") }

    func readDeadlines() throws -> [UUID: DeadlineMeta] {
        guard FileManager.default.fileExists(atPath: deadlinesURL.path) else { return [:] }
        return try withSeaLock {
            let saved = try loadDeadlines()
            let file = try loadFile()
            var byID: [UUID: Thing] = [:]
            for t in file.things { byID[t.id] = t }
            for g in file.gone where byID[g.id] == nil { byID[g.id] = g.thing }
            let valid = saved.filter { id, meta in
                guard let thing = byID[id] else { return false }
                return meta.matches(thing)
            }
            if valid.count != saved.count { try saveDeadlines(valid) }
            return valid
        }
    }

    /// Never call from inside `transact`: both take the sea lock.
    func setDeadline(_ meta: DeadlineMeta?, for id: UUID) throws {
        try setDeadlines([id: meta])
    }

    /// Applies a batch of deadline metadata updates in one locked, atomic sidecar write.
    func setDeadlines(_ updates: [UUID: DeadlineMeta?]) throws {
        guard !updates.isEmpty else { return }
        try withSeaLock {
            var saved = try loadDeadlines()
            for (id, meta) in updates {
                if let meta { saved[id] = meta } else { saved[id] = nil }
            }
            try saveDeadlines(saved)
        }
    }

    /// The same write for use inside `transact`'s `beforeWrite`, which already holds the sea lock.
    func deadlineWrite(_ meta: DeadlineMeta?, for id: UUID) -> () throws -> Void {
        {
            var saved = try loadDeadlines()
            if let meta { saved[id] = meta } else { saved[id] = nil }
            try saveDeadlines(saved)
        }
    }

    func loadDeadlinesLocked() throws -> [UUID: DeadlineMeta] {
        try loadDeadlines()
    }

    private func loadDeadlines() throws -> [UUID: DeadlineMeta] {
        guard FileManager.default.fileExists(atPath: deadlinesURL.path) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let raw = try decoder.decode([String: DeadlineMeta].self, from: Data(contentsOf: deadlinesURL))
        var result: [UUID: DeadlineMeta] = [:]
        for (key, value) in raw { if let id = UUID(uuidString: key) { result[id] = value } }
        return result
    }

    private func saveDeadlines(_ deadlines: [UUID: DeadlineMeta]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let raw = Dictionary(uniqueKeysWithValues: deadlines.map { ($0.key.uuidString, $0.value) })
        try Self.encoder().encode(raw).write(to: deadlinesURL, options: .atomic)
    }
}
