import Foundation

/// Presentation only. The calendar captures what "same day" meant when the pair was made.
struct BuoyStack: Codable, Equatable, Identifiable {
    let id: UUID
    let top: UUID
    let bottom: UUID
    let calendar: Calendar
    var settledAt: Date? = nil

    var members: [UUID] { [top, bottom] }

    static func compatible(_ top: Thing, _ bottom: Thing, calendar: Calendar) -> Bool {
        guard top.id != bottom.id, top.kind == .task, bottom.kind == .task else { return false }
        switch (top.due, bottom.due) {
        case (nil, nil): return true
        case (let first?, let second?): return calendar.isDate(first, inSameDayAs: second)
        default: return false
        }
    }

    func matches(_ top: Thing, _ bottom: Thing) -> Bool {
        self.top == top.id && self.bottom == bottom.id && Self.compatible(top, bottom, calendar: calendar)
    }

    func surfaced(_ top: Thing, _ bottom: Thing, topMeta: DeadlineMeta? = nil, bottomMeta: DeadlineMeta? = nil, now: Date) -> Bool {
        matches(top, bottom) && Sea.isUp(top, meta: topMeta, now: now) && Sea.isUp(bottom, meta: bottomMeta, now: now)
    }
}

struct BuoyStackDrag {
    let stack: BuoyStack
    let top: Thing
    let bottom: Thing
}

struct BuoyStackSettlement {
    let stack: BuoyStack
    let at: Date
}

enum BuoyStackError: Error { case changed }

extension Store {
    var buoyStacksURL: URL { folder.appendingPathComponent("buoy-stacks.json") }

    /// Falls back to the surface layout of the live tasks when presentation data is unavailable.
    /// Pruning never writes sea.json and runs under the same lock as old CLI/MCP writers.
    func readBuoyStacks() throws -> [BuoyStack] {
        guard FileManager.default.fileExists(atPath: buoyStacksURL.path) else { return [] }
        return try withSeaLock {
            let saved = try loadBuoyStacks()
            let valid = validStacks(saved, in: try loadFile())
            if valid != saved { try saveBuoyStacks(valid) }
            return valid
        }
    }

    func linkBuoys(top: Thing, bottom: Thing, now: Date = .now, calendar: Calendar = .current) throws {
        let stack = BuoyStack(id: UUID(), top: top.id, bottom: bottom.id, calendar: calendar)
        let drag = BuoyStackDrag(stack: stack, top: top, bottom: bottom)
        try withSeaLock {
            let file = try loadFile()
            let saved = validStacks(try loadBuoyStacks(), in: file)
            guard try unchanged(drag, in: file, now: now),
                  !saved.contains(where: { !Set($0.members).isDisjoint(with: stack.members) }) else { throw BuoyStackError.changed }
            try saveBuoyStacks(saved + [stack])
        }
    }

    func peelBuoy(_ drag: BuoyStackDrag, now: Date = .now) throws {
        try withSeaLock {
            let file = try loadFile()
            let saved = validStacks(try loadBuoyStacks(), in: file)
            guard saved.contains(where: { $0.id == drag.stack.id }),
                  try unchanged(drag, in: file, now: now) else { throw BuoyStackError.changed }
            try saveBuoyStacks(saved.filter { $0.id != drag.stack.id })
        }
    }

    func settleBuoyStack(_ drag: BuoyStackDrag, now: Date = .now) throws -> BuoyStackSettlement {
        // Store's ISO 8601 encoder persists seconds. Use that same value for the Undo receipt.
        let at = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970))
        return try transact { file in
            var saved = try loadBuoyStacks()
            guard let index = saved.firstIndex(where: { $0.id == drag.stack.id && $0.members == drag.stack.members }),
                  try unchanged(drag, in: file, now: now) else { throw BuoyStackError.changed }
            // Record intent first. If writing sea.json fails, both members remain
            // live and the next read clears this unused receipt.
            saved[index].settledAt = at
            try saveBuoyStacks(saved)
            for id in drag.stack.members { file.remove(id, how: .settled, now: at) }
            return BuoyStackSettlement(stack: drag.stack, at: at)
        }.result
    }

    func undoBuoyStack(_ settlement: BuoyStackSettlement) throws {
        try transact { file in
            let expected = settlement.stack
            guard let stack = try loadBuoyStacks().first(where: { $0.id == expected.id && $0.members == expected.members }),
                  stack.settledAt == settlement.at, let pair = settledMembers(of: stack, in: file)
            else { throw BuoyStackError.changed }
            for entry in pair {
                file.add(entry.thing)
                file.deleteForever(entry.id)
            }
        }
    }

    private func unchanged(_ drag: BuoyStackDrag, in file: SeaFile, now: Date) throws -> Bool {
        let deadlines = (try? loadDeadlinesLocked()) ?? [:]
        guard let top = file.thing(drag.stack.top), let bottom = file.thing(drag.stack.bottom),
              drag.stack.surfaced(top, bottom, topMeta: deadlines[top.id], bottomMeta: deadlines[bottom.id], now: now) else { return false }
        // Compare canonical persisted fields, including placement and edits. Newly saved in-memory
        // Things may still carry the subsecond precision the existing SeaFile encoder rounds off.
        let encoder = Self.encoder()
        return try encoder.encode(top) == encoder.encode(drag.top) &&
            encoder.encode(bottom) == encoder.encode(drag.bottom)
    }

    private func loadBuoyStacks() throws -> [BuoyStack] {
        guard FileManager.default.fileExists(atPath: buoyStacksURL.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([BuoyStack].self, from: Data(contentsOf: buoyStacksURL))
    }

    private func saveBuoyStacks(_ stacks: [BuoyStack]) throws {
        try Self.encoder().encode(stacks).write(to: buoyStacksURL, options: .atomic)
    }

    private func validStacks(_ saved: [BuoyStack], in file: SeaFile) -> [BuoyStack] {
        var seen = Set<UUID>()
        return saved.compactMap { record in
            var stack = record
            guard seen.isDisjoint(with: stack.members) else { return nil }
            if let top = file.thing(stack.top), let bottom = file.thing(stack.bottom) {
                guard stack.matches(top, bottom) else { return nil }
                stack.settledAt = nil
            } else {
                // Independent removals invalidate the link even when the two
                // writers happened to settle both members in the same second.
                guard settledMembers(of: stack, in: file) != nil else { return nil }
            }
            seen.formUnion(stack.members)
            return stack
        }
    }

    private func settledMembers(of stack: BuoyStack, in file: SeaFile) -> [Gone]? {
        guard let settledAt = stack.settledAt,
              file.thing(stack.top) == nil, file.thing(stack.bottom) == nil,
              let top = file.gone.first(where: { $0.id == stack.top }),
              let bottom = file.gone.first(where: { $0.id == stack.bottom }),
              top.how == .settled, bottom.how == .settled, top.at == settledAt, bottom.at == settledAt,
              stack.matches(top.thing, bottom.thing) else { return nil }
        return [top, bottom]
    }
}
