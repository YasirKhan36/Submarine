import Foundation

@main struct FloaterChecks {
    @MainActor static func main() {
        var now: TimeInterval = 0
        let schedule = FloaterOutings(uptime: { now }, delay: { $0.lowerBound })
        let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let popup = UUID(), chart = UUID(), rebuiltChart = UUID()
        let ideas = [first, second]
        schedule.sync(Set(ideas))
        schedule.setVisible(popup, true)
        func pick(_ scene: UUID, _ candidates: [UUID] = ideas, interacting: Bool = false) -> UUID? {
            schedule.begin(scene: scene, candidates: candidates, interacting: interacting)
        }

        now = 29.99
        precondition(pick(popup) == nil)
        now = 30
        precondition(pick(popup) == first)
        schedule.caught(first)
        schedule.finish(item: first, scene: popup)
        now = 50
        precondition(pick(popup, interacting: true) == nil)
        precondition(pick(popup) == second)
        precondition(pick(popup) == nil)
        schedule.setVisible(chart, true)
        precondition(schedule.active == nil)
        precondition(pick(popup) == nil && pick(chart) == nil)
        schedule.setVisible(chart, false)
        schedule.setVisible(popup, false)
        now = 89.99
        schedule.setVisible(rebuiltChart, true)
        precondition(pick(rebuiltChart) == nil)
        now = 94.99
        precondition(pick(rebuiltChart) == first)
        schedule.finish(item: first, scene: rebuiltChart)

        let single = FloaterOutings(uptime: { now }, delay: { $0.lowerBound })
        now = 0
        single.sync([first])
        single.setVisible(popup, true)
        now = 35
        precondition(single.begin(scene: popup, candidates: [first], interacting: false) == first)
        single.caught(first)
        single.setVisible(popup, false)
        now = 40
        single.setVisible(rebuiltChart, true)
        now = 94.99
        precondition(single.begin(scene: rebuiltChart, candidates: [first], interacting: false) == nil)
        now = 95
        precondition(single.begin(scene: rebuiltChart, candidates: [first], interacting: false) == first)
        single.sync([])
        precondition(single.active == nil)
        single.sync([first, second])
        single.frightened(first)
        now = 124.99
        precondition(single.begin(scene: rebuiltChart, candidates: [first], interacting: false) == nil)
        now = 125
        precondition(single.begin(scene: rebuiltChart, candidates: [first], interacting: false) == first)
        single.finish(item: first, scene: rebuiltChart)
        now = 200
        precondition(single.begin(scene: rebuiltChart, candidates: [first, second], interacting: false) == second)

        precondition(!FloaterOutings.canNotice(depth: 1100, thermocline: 1000, near: true))
        precondition(!FloaterOutings.canNotice(depth: 1000, thermocline: 1000, near: true))
        precondition(!FloaterOutings.canNotice(depth: 999, thermocline: 1000, near: false))
        precondition(FloaterOutings.canNotice(depth: 999, thermocline: 1000, near: true))
        print("PASS: cooldowns survive scene switches, one outing has the sea, waiting floaters take turns, fear starts above the thermocline")
    }
}
