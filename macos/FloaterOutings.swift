import Foundation

/// One outing at a time across both views. All deadlines use uptime, while scenes
/// animate at their own pace and explicitly release an outing when they stop showing it.
@MainActor final class FloaterOutings {
    private struct Readiness {
        var at: TimeInterval
        var lastOut: TimeInterval = -.infinity
    }

    private let uptime: () -> TimeInterval
    private let delay: (ClosedRange<TimeInterval>) -> TimeInterval
    private var ready: [UUID: Readiness] = [:]
    private var visible: [UUID] = []
    private var revealUntil: TimeInterval = 0
    private var restUntil: TimeInterval = 0
    private(set) var active: (item: UUID, scene: UUID)?

    init(uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         delay: @escaping (ClosedRange<TimeInterval>) -> TimeInterval = { .random(in: $0) }) {
        self.uptime = uptime
        self.delay = delay
    }

    func sync(_ ids: Set<UUID>) {
        let now = uptime()
        ready = ready.filter { ids.contains($0.key) }
        for id in ids where ready[id] == nil { ready[id] = Readiness(at: now + delay(30...60)) }
        if let active, !ids.contains(active.item) { finish(item: active.item, scene: active.scene) }
    }

    func setVisible(_ scene: UUID, _ showing: Bool) {
        guard visible.contains(scene) != showing else { return }
        let previous = visible.last
        if showing { visible.append(scene) } else { visible.removeAll { $0 == scene } }
        guard previous != visible.last else { return }
        if let active { finish(item: active.item, scene: active.scene) }
        revealUntil = uptime() + delay(5...10)
    }

    func canBegin(scene: UUID, interacting: Bool) -> Bool {
        let now = uptime()
        return visible.last == scene && !interacting && active == nil && now >= revealUntil && now >= restUntil
    }

    func begin(scene: UUID, candidates: [UUID], interacting: Bool) -> UUID? {
        guard canBegin(scene: scene, interacting: interacting) else { return nil }
        let now = uptime()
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
        let now = uptime()
        postpone(item, until: now + delay(30...60))
        restUntil = now + delay(20...40)
    }

    func caught(_ item: UUID) { postpone(item, until: uptime() + delay(60...90)) }
    func frightened(_ item: UUID) { postpone(item, until: uptime() + delay(30...60)) }

    private func postpone(_ item: UUID, until: TimeInterval) {
        if let existing = ready[item]?.at { ready[item]?.at = max(existing, until) }
    }

    static func canNotice(depth: CGFloat, thermocline: CGFloat, near: Bool) -> Bool {
        near && depth < thermocline
    }
}
