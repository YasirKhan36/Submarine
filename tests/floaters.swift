import Foundation

@main struct FloaterChecks {
    @MainActor static func main() {
        var now: TimeInterval = 0
        var today = Date(timeIntervalSince1970: 1_800_000_000)
        let schedule = FloaterOutings(uptime: { now }, delay: { $0.lowerBound }, date: { today }, defaults: nil)
        let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let popup = UUID(), chart = UUID()
        let ideas = [first, second]
        schedule.sync(Set(ideas))
        schedule.setVisible(popup, true)
        func pick(_ scene: UUID, _ candidates: [UUID] = ideas, interacting: Bool = false) -> UUID? {
            schedule.begin(scene: scene, candidates: candidates, interacting: interacting)
        }

        // First outing after half a minute on screen; a catch keeps that idea down for 90 watched seconds.
        now = 29.99
        precondition(pick(popup) == nil)
        now = 30
        precondition(pick(popup) == first)
        schedule.caught(first)
        precondition(schedule.cooldown(first) == 90)
        schedule.finish(item: first, scene: popup)
        now = 50
        precondition(pick(popup, interacting: true) == nil, "recent input holds an outing back")
        precondition(pick(popup) == second)
        precondition(pick(popup) == nil, "one outing at a time")
        // Another sea coming to the front ends the outing and waits a beat before the next.
        schedule.setVisible(chart, true)
        precondition(schedule.active == nil)
        precondition(pick(popup) == nil && pick(chart) == nil)
        schedule.setVisible(chart, false)
        schedule.setVisible(popup, false)

        // Time with no sea on screen doesn't count: 950 hidden seconds later, nothing is suddenly due.
        precondition(schedule.watched == 50)
        now = 1000
        schedule.setVisible(chart, true)
        precondition(schedule.watched == 50)
        now = 1019.99
        precondition(pick(chart) == nil)
        now = 1029.99   // 79.99 watched: second rests until 80, first (caught) until 120
        precondition(pick(chart) == nil)
        now = 1030
        precondition(pick(chart) == second)
        schedule.finish(item: second, scene: chart)
        now = 1069.99   // 119.99 watched
        precondition(pick(chart, [first]) == nil)
        now = 1070
        precondition(pick(chart, [first]) == first)

        // Catching the same idea again doubles its quiet time, up to half an hour; a day later it's forgiven.
        schedule.caught(first)
        precondition(schedule.cooldown(first) == 180)
        for _ in 0..<8 { schedule.caught(first) }
        precondition(schedule.cooldown(first) == FloaterOutings.catchCap)
        today += FloaterOutings.forgiveAfter + 1
        precondition(schedule.cooldown(first) == nil)
        schedule.caught(first)
        precondition(schedule.cooldown(first) == 90)
        schedule.finish(item: first, scene: chart)

        // The catch count survives relaunch, and a remembered idea isn't due the moment it's seen again.
        let suite = "submarine.floater-test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        now = 0
        let before = FloaterOutings(uptime: { now }, delay: { $0.lowerBound }, date: { today }, defaults: defaults)
        before.caught(first); before.caught(first)
        let after = FloaterOutings(uptime: { now }, delay: { $0.lowerBound }, date: { today }, defaults: defaults)
        precondition(after.cooldown(first) == 180)
        after.sync([first])
        after.setVisible(popup, true)
        now = 179.99
        precondition(after.begin(scene: popup, candidates: [first], interacting: false) == nil)
        now = 180
        precondition(after.begin(scene: popup, candidates: [first], interacting: false) == first)
        after.sync([])
        precondition(after.active == nil)

        // A fright sends it down for a while too; waiting floaters take turns.
        let single = FloaterOutings(uptime: { now }, delay: { $0.lowerBound }, date: { today }, defaults: nil)
        now = 0
        single.sync([first, second])
        single.setVisible(popup, true)
        single.frightened(first)
        now = 30
        precondition(single.begin(scene: popup, candidates: [first, second], interacting: false) == first)
        single.finish(item: first, scene: popup)
        now = 60
        precondition(single.begin(scene: popup, candidates: [first, second], interacting: false) == second)

        // Only above the thermocline: in the abyss ideas are at home and never afraid.
        precondition(!FloaterOutings.canNotice(depth: 1100, thermocline: 1000, near: true))
        precondition(!FloaterOutings.canNotice(depth: 1000, thermocline: 1000, near: true))
        precondition(!FloaterOutings.canNotice(depth: 999, thermocline: 1000, near: false))
        precondition(FloaterOutings.canNotice(depth: 999, thermocline: 1000, near: true))
        print("PASS: waits count watched time only, catches escalate and persist then are forgiven, input holds outings back, one outing has the sea, fear starts above the thermocline")
    }
}
