import Foundation

/// When a Still Deep idea drifts up through the thermocline for a look around. One outing at a time across both
/// views, and the pacing reads the person rather than a stopwatch:
///
/// - **Watched time, not wall time.** Every wait counts only the seconds a sea is actually on screen. An hour with the
///   popup closed doesn't make every idea "due", so opening the popup for a glance doesn't set one off each time.
/// - **A catch is a "not now" that's remembered.** Each catch of the same idea doubles how long it stays down
///   (1½ minutes of watching, then 3, 6… up to half an hour), and the count survives relaunch. It's forgiven a day
///   after the last catch.
/// - **Never mid-gesture.** The scene passes `interacting` while you're pointing, scrolling, typing or dragging; an
///   outing waits for a few idle seconds instead of being blocked by something as long-lived as a selection.
@MainActor final class FloaterOutings {
    private struct Readiness {
        var at: TimeInterval
        var lastOut: TimeInterval = -.infinity
    }
    private struct Catches: Codable { var count: Int; var last: Date }

    static let catchBase: TimeInterval = 90
    static let catchCap: TimeInterval = 1800
    static let forgiveAfter: TimeInterval = 86_400
    private static let catchesKey = "floaterCatches"

    private let uptime: () -> TimeInterval
    private let delay: (ClosedRange<TimeInterval>) -> TimeInterval
    private let date: () -> Date
    private let defaults: UserDefaults?
    private var ready: [UUID: Readiness] = [:]
    private var visible: [UUID] = []
    private var revealUntil: TimeInterval = 0
    private var restUntil: TimeInterval = 0
    private var catches: [UUID: Catches]
    private(set) var active: (item: UUID, scene: UUID)?

    /// Seconds a sea has been on screen, banked while nothing is showing.
    private var watchedBank: TimeInterval = 0
    private var watchingSince: TimeInterval?
    var watched: TimeInterval { watchedBank + (watchingSince.map { uptime() - $0 } ?? 0) }

    init(uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         delay: @escaping (ClosedRange<TimeInterval>) -> TimeInterval = { .random(in: $0) },
         date: @escaping () -> Date = Date.init,
         defaults: UserDefaults? = .standard) {
        self.uptime = uptime
        self.delay = delay
        self.date = date
        self.defaults = defaults
        let saved = defaults?.data(forKey: Self.catchesKey).flatMap { try? JSONDecoder().decode([String: Catches].self, from: $0) } ?? [:]
        catches = Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
    }

    func sync(_ ids: Set<UUID>) {
        let now = watched
        ready = ready.filter { ids.contains($0.key) }
        for id in ids where ready[id] == nil {
            // A recently caught idea that comes back (relaunch, Undo) is still owed its quiet time.
            ready[id] = Readiness(at: now + max(delay(30...60), cooldown(id) ?? 0))
        }
        if let active, !ids.contains(active.item) { finish(item: active.item, scene: active.scene) }
        let gone = catches.keys.filter { !ids.contains($0) && date().timeIntervalSince(catches[$0]!.last) > Self.forgiveAfter }
        if !gone.isEmpty { for id in gone { catches[id] = nil }; saveCatches() }
    }

    func setVisible(_ scene: UUID, _ showing: Bool) {
        guard visible.contains(scene) != showing else { return }
        let previous = visible.last
        let wasWatching = !visible.isEmpty
        if showing { visible.append(scene) } else { visible.removeAll { $0 == scene } }
        if wasWatching != !visible.isEmpty {
            if visible.isEmpty { watchedBank = watched; watchingSince = nil } else { watchingSince = uptime() }
        }
        guard previous != visible.last else { return }
        if let active { finish(item: active.item, scene: active.scene) }
        revealUntil = watched + delay(5...10)
    }

    func canBegin(scene: UUID, interacting: Bool) -> Bool {
        let now = watched
        return visible.last == scene && !interacting && active == nil && now >= revealUntil && now >= restUntil
    }

    func begin(scene: UUID, candidates: [UUID], interacting: Bool) -> UUID? {
        guard canBegin(scene: scene, interacting: interacting) else { return nil }
        let now = watched
        let next = candidates.filter { (ready[$0]?.at ?? .infinity) <= now }.min {
            let lhs = ready[$0]!, rhs = ready[$1]!
            if lhs.lastOut != rhs.lastOut { return lhs.lastOut < rhs.lastOut }
            if lhs.at != rhs.at { return lhs.at < rhs.at }
            return $0.uuidString < $1.uuidString
        }
        guard let next else { return nil }
        ready[next]?.lastOut = now
        active = (next, scene)
        return next
    }

    func finish(item: UUID, scene: UUID) {
        guard active?.item == item, active?.scene == scene else { return }
        active = nil
        let now = watched
        postpone(item, until: now + delay(30...60))
        restUntil = now + delay(20...40)
    }

    func caught(_ item: UUID) {
        let now = date()
        var record = catches[item] ?? Catches(count: 0, last: now)
        if now.timeIntervalSince(record.last) > Self.forgiveAfter { record.count = 0 }
        record.count += 1
        record.last = now
        catches[item] = record
        saveCatches()
        postpone(item, until: watched + cooldown(item)!)
    }

    func frightened(_ item: UUID) { postpone(item, until: watched + delay(30...60)) }

    /// Watched seconds an idea stays down after its latest catch, or nil if it hasn't been caught lately.
    func cooldown(_ item: UUID) -> TimeInterval? {
        guard let record = catches[item], record.count > 0,
              date().timeIntervalSince(record.last) <= Self.forgiveAfter else { return nil }
        return min(Self.catchCap, Self.catchBase * pow(2, Double(record.count - 1)))
    }

    private func postpone(_ item: UUID, until: TimeInterval) {
        if let existing = ready[item]?.at { ready[item]?.at = max(existing, until) }
    }

    private func saveCatches() {
        guard let defaults else { return }
        let raw = Dictionary(uniqueKeysWithValues: catches.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(raw) { defaults.set(data, forKey: Self.catchesKey) }
    }

    static func canNotice(depth: CGFloat, thermocline: CGFloat, near: Bool) -> Bool {
        near && depth < thermocline
    }
}
