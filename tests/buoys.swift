import AppKit
import SpriteKit

@main struct BuoyChecks {
    @MainActor static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)   // CI shows how far it got before a failure
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("submarine-buoys-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try storage(root.appendingPathComponent("storage"))
        try failedDescriptionRetry(root.appendingPathComponent("retry"))
        try sidecarRollback(root.appendingPathComponent("rollback"))
        try arrivals(root.appendingPathComponent("arrivals"))
        try scene(root.appendingPathComponent("scene"))
        try denseScene(root.appendingPathComponent("dense"))
        try headlamp(root.appendingPathComponent("headlamp-popup"), mode: .popup)
        try headlamp(root.appendingPathComponent("headlamp-chart"), mode: .chart)
        reach()
        try deadlinesAndSubDay(root.appendingPathComponent("deadlines"))
        try rulerDrag(root.appendingPathComponent("ruler"))
        try cloudsAndShark(root.appendingPathComponent("clouds-shark"))
    }

    /// A sea write that fails must leave the deadline and description sidecars as they were.
    @MainActor static func sidecarRollback(_ root: URL) throws {
        let store = Store(url: root.appendingPathComponent("sea.json"))
        let due = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 86_400).rounded())   // whole seconds survive ISO 8601
        let item = task("Timed", due: due)
        let meta = DeadlineMeta(due: due, hasTime: true, leadMinutes: 60)
        try store.transact(beforeWrite: {
            try store.deadlineWrite(meta, for: item.id)()
            try store.descriptionWrite("Kept", for: item.id)()
        }) { $0.add(item) }
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: store.url.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: store.url.path) }
        var failed = false
        do {
            try store.transact(beforeWrite: {
                try store.deadlineWrite(nil, for: item.id)()
                try store.descriptionWrite("Lost", for: item.id)()
            }) { file in file.update(item.id) { $0.due = Sea.deadline(on: due) } }
        } catch { failed = true }
        precondition(failed, "Writing over an immutable sea file must fail")
        let keptMeta = try store.readDeadlines()[item.id], keptText = try store.readDescriptions()[item.id]
        precondition(keptMeta == meta, "A refused sea write must keep the deadline's time and lead")
        precondition(keptText == "Kept", "A refused sea write must keep the description")
        print("PASS: a refused sea write leaves the deadline and description sidecars as they were")
    }

    @MainActor static func failedDescriptionRetry(_ root: URL) throws {
        let store = Store(url: root.appendingPathComponent("sea.json"))
        let item = task("Before")
        try store.transact { $0.add(item) }
        let model = SeaModel(store: store)
        try FileManager.default.createDirectory(at: store.descriptionsURL, withIntermediateDirectories: true)
        model.setDescriptionDebounced(item.id, "Unsaved description")
        model.updateDebounced(item.id) { $0.title = "After" }
        precondition(!model.flushPendingWrites())
        precondition(model.problem != nil && model.description(item.id) == "Unsaved description")
        let savedFile = try store.loadFile()
        precondition(savedFile.things.first?.title == "After")
        // An unrelated successful transaction must neither erase the draft nor hide the failure.
        precondition(model.update(item.id) { $0.notes = "Other edit" })
        model.reload()
        precondition(model.problem != nil && model.description(item.id) == "Unsaved description")
        try FileManager.default.removeItem(at: store.descriptionsURL)
        precondition(model.flushPendingWrites())
        let savedDescriptions = try store.readDescriptions()
        precondition(savedDescriptions[item.id] == "Unsaved description")
        // An unrelated apply (such as Calendar bookkeeping) during the description debounce must not cancel autosave.
        model.setDescriptionDebounced(item.id, "Autosaved past apply")
        model.recordCalendarEvents([item.id: "cal-event-1"])
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        precondition(try! store.readDescriptions()[item.id] == "Autosaved past apply", "Unrelated apply cancelled description autosave")
        print("PASS: failed description autosave survives unrelated writes and succeeds on retry")
    }

    @MainActor static func arrivals(_ root: URL) throws {
        let model = SeaModel(store: Store(url: root.appendingPathComponent("sea.json")))
        let id = UUID()
        model.popupVisible = true
        let first = SeaModel.Arrival(external: false, captureSource: .popup)
        model.arrivals[id] = first
        model.markArrivalShown(id, generation: first.generation, scene: .chart)
        model.markArrivalShown(id, generation: first.generation, scene: .chart)
        RunLoop.main.run(until: Date().addingTimeInterval(0.65))
        precondition(model.arrivals[id]?.generation == first.generation, "wait for the visible source")
        let next = SeaModel.Arrival(external: false, captureSource: .popup)
        model.arrivals[id] = next
        model.markArrivalShown(id, generation: first.generation, scene: .popup)
        RunLoop.main.run(until: Date().addingTimeInterval(0.65))
        precondition(model.arrivals[id]?.generation == next.generation, "old timers cannot retire a new arrival")
        model.markArrivalShown(id, generation: next.generation, scene: .popup)
        RunLoop.main.run(until: Date().addingTimeInterval(0.65))
        precondition(model.arrivals[id] == nil, "the source consumed the current arrival")
        print("PASS: per-scene arrival consumption and generation-safe retirement")
    }

    /// Dragging the knob up fits more days into the glance, saves it, never selects or moves a buoy; letting go near a
    /// tick settles on it.
    @MainActor static func rulerDrag(_ root: URL) throws {
        UserDefaults.standard.removeObject(forKey: SeaScene.popupReachKey)
        defer { UserDefaults.standard.removeObject(forKey: SeaScene.popupReachKey) }
        let store = Store(url: root.appendingPathComponent("sea.json"))
        var soon = task("Dentist", due: Date() + 86_400 * 2, pinned: false); soon.earlyDays = 0
        try store.transact { $0.add(soon) }
        let model = SeaModel(store: store)
        let size = SeaScene.popupSize
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.alphaValue = 0
        let view = SeaView(frame: CGRect(origin: .zero, size: size))
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }
        let ocean = SeaScene(mode: .popup, model: model, size: size)
        view.presentScene(ocean)
        var now: TimeInterval = 1
        func advance(_ frames: Int) { for _ in 0..<frames { now += 1 / 60; ocean.update(now) } }
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            let local = ocean.convertPoint(toView: CGPoint(x: x, y: -y))
            let event = NSEvent.mouseEvent(with: type, location: view.convert(local, to: nil), modifierFlags: [], timestamp: now,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            switch type {
            case .leftMouseDown: ocean.mouseDown(with: event)
            case .leftMouseDragged: ocean.mouseDragged(with: event)
            default: ocean.mouseUp(with: event)
            }
        }
        advance(60)
        let x = size.width - 9, knob = size.height - 50   // 3 days rests just above the bottom edge
        send(.leftMouseDown, x, knob)
        precondition(model.selectedID == nil)
        send(.leftMouseDragged, x, knob - 60); advance(2)
        send(.leftMouseUp, x, knob - 60); advance(2)
        let widened = SeaScene.popupReachDays
        precondition(widened > 5 && UserDefaults.standard.double(forKey: SeaScene.popupReachKey) == widened, "dragging up shows more days: \(widened)")
        precondition(model.selectedID == nil && model.things.first?.pinned == false)
        // The knob always marks the bottom of the resting view; the scale is what moves. Pull the 3-day tick back
        // down to it, letting go a hair off: it settles exactly on 3 days.
        let column = SeaScene.popupTimedHeight(reach: widened)
        let threeDays = 210 + 110 + CGFloat(Sea.depth(days: 3)) * column
        send(.leftMouseDown, x, threeDays)
        send(.leftMouseDragged, x, knob + 3); send(.leftMouseUp, x, knob + 3); advance(2)
        precondition(SeaScene.popupReachDays == 3, "let go near the 3-day tick: \(SeaScene.popupReachDays)")

        // Regression: dragging down to the 3-hour minimum (0.125d) while updating frames mid-drag must still
        // rebuild the ocean backdrop column, thermocline band, and abyssal seafloor on release.
        func descendants(_ n: SKNode) -> [SKNode] { [n] + n.children.flatMap(descendants) }
        send(.leftMouseDown, x, 340)
        send(.leftMouseDragged, x, 4000); advance(4)
        send(.leftMouseUp, x, 4000); advance(4)
        precondition(SeaScene.popupReachDays == 0.125, "expected 3-hour clamp, got \(SeaScene.popupReachDays)")
        let expectedBottomY = ocean.thermoY + ocean.stillH + 90
        let seaSprite = descendants(ocean).compactMap { $0 as? SKSpriteNode }.first { $0.name == "oceanColumn" }!
        let seaBottomY = -seaSprite.position.y + seaSprite.size.height
        precondition(seaBottomY >= expectedBottomY, "ocean column must cover full 3-hour abyss (\(seaBottomY) < \(expectedBottomY))")
        let thermo = descendants(ocean).compactMap { $0 as? ThermoclineBand }.first!
        precondition(abs(-thermo.position.y - ocean.thermoY) < 1, "thermocline band must rebuild to thermoY (\(-thermo.position.y) vs \(ocean.thermoY))")
        let floor = descendants(ocean).compactMap { $0 as? SKSpriteNode }.first { $0.name == "seafloor" }!
        let expectedFloorY = expectedBottomY - max(0, expectedBottomY - size.height) * 0.13
        precondition(abs(-floor.position.y - (expectedFloorY + 6)) < 1, "seafloor must rebuild to abyssal bottom (\(-floor.position.y) vs \(expectedFloorY + 6))")
        print("PASS: dragging the depth ruler zooms the menu bar sea, saves it, snaps to ticks, rebuilds the 3-hour abyss, and never grabs a buoy")
    }

    /// The menu bar sea's resting view reaches the chosen horizon: that day is in view with room for its title and
    /// twice as far needs a dive; dragging the ruler inverts exactly; letting go near a tick settles on it.
    @MainActor static func reach() {
        let restingDeepTop: CGFloat = 210 + 110, bottom = SeaScene.popupSize.height
        var previous = CGFloat.infinity
        for days in DepthRuler.ticks.map(\.days) {
            let column = SeaScene.popupTimedHeight(reach: days)
            let y = restingDeepTop + CGFloat(Sea.depth(days: days)) * column
            precondition(y <= bottom - 49 && y >= bottom - 51, "\(days) days rests at \(y)")
            if days <= 7 { precondition(restingDeepTop + CGFloat(Sea.depth(days: days * 2)) * column > bottom, "\(days * 2) days should need a dive") }
            precondition(column < previous)
            previous = column
            precondition(abs(SeaScene.popupReach(timedHeight: column) - days) < days * 0.02)
            precondition(SeaScene.snappedReach(days * 1.04) == days, "close to \(days) settles on it")
        }
        precondition(SeaScene.snappedReach(4.6) == 4.6, "between ticks stays where it was let go")
        precondition(abs(SeaScene.popupReach(timedHeight: 100_000) - 0.125) < 0.001 && abs(SeaScene.popupReach(timedHeight: 10) - 90) < 0.001, "the ruler stops at three hours and at three months")
        precondition(DepthRuler.name(0.125) == "3 hours" && DepthRuler.name(0.25) == "6 hours" && DepthRuler.name(0.5) == "12 hours"
                     && DepthRuler.name(1) == "1 day" && DepthRuler.name(4.6) == "5 days" && DepthRuler.name(14) == "2 weeks"
                     && DepthRuler.name(30) == "1 month" && DepthRuler.name(90) == "3 months")
        UserDefaults.standard.set(400.0, forKey: SeaScene.popupReachKey)
        precondition(SeaScene.popupReachDays == 3, "an out-of-range saved value falls back to 3 days")
        UserDefaults.standard.removeObject(forKey: SeaScene.popupReachKey)
        precondition(SeaScene.popupReachDays == 3)
        print("PASS: the menu bar sea reaches 3 days by default, the ruler zooms it from 3 hours to three months, inverts exactly and snaps to its ticks")
    }

    /// Optional clock times, EOD date-only deadlines, sub-day surfacing/sinking, 1-day depth curve round-trip,
    /// and deadlines.json sidecar reconciliation with v1.0.0 writers.
    @MainActor static func deadlinesAndSubDay(_ root: URL) throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        let ref = cal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 10, minute: 0))!

        // Two-regime depth curve round-trips cleanly across the 1-day boundary.
        for d in [0.125, 0.25, 0.5, 1.0, 3.0, 7.0, 14.0, 30.0, 90.0] {
            let depth = Sea.depth(days: d)
            let back = Sea.days(depth: depth)
            precondition(abs(back - d) < 1e-6, "Sea.depth/days round-trip failed for \(d): \(back)")
        }
        precondition(abs(Sea.depth(days: 1.0) - Sea.oneDayDepth) < 1e-9)

        // Date-only deadline stores 17:00 local (v1.0.0 timezone tolerance), derives EOD (23:59:59) for countdowns,
        // and surfaces at morning 09:00 local (so notifications and calendar alarms never fire at midnight).
        let dateOnlyToday = Sea.deadline(on: ref, calendar: cal)
        let storedComps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: dateOnlyToday)
        precondition(storedComps.hour == 17 && storedComps.minute == 0 && storedComps.second == 0, "Expected 17:00 storage, got \(storedComps)")
        // Moving eastward by +1h (London -> Paris) must keep a date-only deadline on the exact same calendar day.
        var london = Calendar(identifier: .gregorian); london.timeZone = TimeZone(identifier: "Europe/London")!
        var paris = Calendar(identifier: .gregorian); paris.timeZone = TimeZone(identifier: "Europe/Paris")!
        let londonDay = london.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12, minute: 0))!
        let londonDue = Sea.deadline(on: londonDay, calendar: london)
        precondition(paris.component(.day, from: londonDue) == 11, "Eastward timezone shift must not push date-only deadline to next day")
        var onDay = Thing(title: "Pay rent")
        onDay.due = dateOnlyToday; onDay.earlyDays = 0; onDay.pinned = false
        let onDaySurfaces = cal.dateComponents([.hour, .minute, .second], from: Sea.surfacesAt(onDay, calendar: cal))
        precondition(onDaySurfaces.hour == 9 && onDaySurfaces.minute == 0 && onDaySurfaces.second == 0, "Expected 09:00 morning surface, got \(onDaySurfaces)")
        precondition(Sea.isUp(onDay, now: ref, calendar: cal), "Date-only 'On day' must surface by 10am (09:00 anchor)")
        precondition(!Sea.canSink(onDay, now: ref, calendar: cal), "Date-only task due today stays on the surface")
        // Date-only countdown derives EOD (23:59:59) so at 10:00am ~14 hours remain (not 7 hours to 17:00).
        let hoursLeftToday = (Sea.daysUntilDue(onDay, now: ref, calendar: cal) ?? 0) * 24
        precondition(hoursLeftToday > 13.9 && hoursLeftToday < 14.1, "Expected EOD countdown (~14h from 10am), got \(hoursLeftToday)")
        // Date-only task due Friday with earlyDays=1 surfaces Thursday at 09:00:00 (not midnight).
        var dueFriday = Thing(title: "Submit report")
        dueFriday.due = Sea.deadline(on: cal.date(byAdding: .day, value: 4, to: ref)!, calendar: cal)
        dueFriday.earlyDays = 1; dueFriday.pinned = false
        let friSurfaceComps = cal.dateComponents([.day, .hour, .minute, .second], from: Sea.surfacesAt(dueFriday, calendar: cal))
        precondition(friSurfaceComps.day == 18 && friSurfaceComps.hour == 9 && friSurfaceComps.minute == 0, "Expected 09:00 morning anchor, got \(friSurfaceComps)")

        // Timed deadline later today can sink below the surface and resurface at its sub-day lead.
        let todayFivePM = Sea.deadline(on: ref, hour: 17, minute: 0, calendar: cal)
        var timed = Thing(title: "Ship build")
        timed.created = ref; timed.due = todayFivePM; timed.pinned = false
        var timedMeta: DeadlineMeta? = DeadlineMeta(due: todayFivePM, hasTime: true, leadMinutes: 60)
        precondition(!Sea.isUp(timed, meta: timedMeta, now: ref, calendar: cal), "Due 5pm with 1h lead should be sunk at 10am")
        precondition(Sea.canSink(timed, meta: timedMeta, now: ref, calendar: cal))
        precondition(abs(Sea.daysUntilUp(timed, meta: timedMeta, now: ref, calendar: cal) - 6.0 / 24.0) < 0.001)
        let atFourThirty = Sea.deadline(on: ref, hour: 16, minute: 30, calendar: cal)
        precondition(Sea.isUp(timed, meta: timedMeta, now: atFourThirty, calendar: cal), "Should surface by 4pm")
        Sea.letSink(&timed, meta: &timedMeta, now: atFourThirty, calendar: cal)
        precondition(!Sea.isUp(timed, meta: timedMeta, now: atFourThirty, calendar: cal), "Timed task can sink again before 5pm")
        precondition((timedMeta?.leadMinutes ?? -1) < 30, "letSink should step timed lead below remaining 30m: \(String(describing: timedMeta))")

        // Parser coverage: date + time, 24h, relative hours/mins, bare time, partial edit grace, 1m = 1 month preserved.
        let fri3 = Capture.deadline(from: "fri 3pm", now: ref, calendar: cal)
        precondition(fri3?.hasTime == true && cal.component(.hour, from: fri3!.date) == 15)
        let t24 = Capture.deadline(from: "today 14:30", now: ref, calendar: cal)
        precondition(t24?.hasTime == true && cal.component(.hour, from: t24!.date) == 14 && cal.component(.minute, from: t24!.date) == 30)
        let relH = Capture.deadline(from: "in 2h", now: ref, calendar: cal)
        precondition(relH?.hasTime == true && abs(relH!.date.timeIntervalSince(ref) - 7200) < 5)
        let relM = Capture.deadline(from: "45min", now: ref, calendar: cal)
        precondition(relM?.hasTime == true && abs(relM!.date.timeIntervalSince(ref) - 2700) < 5)
        let barePast = Capture.deadline(from: "9am", now: ref, calendar: cal)
        precondition(barePast?.hasTime == true && Sea.calendarDays(from: ref, to: barePast!.date, calendar: cal) == 1, "Past bare time rolls to tomorrow")
        let bareFuture = Capture.deadline(from: "3pm", now: ref, calendar: cal)
        precondition(bareFuture?.hasTime == true && Sea.calendarDays(from: ref, to: bareFuture!.date, calendar: cal) == 0, "Future bare time stays today")
        let jan31 = cal.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 10, minute: 0))!
        precondition(Capture.deadline(from: "1m", now: jan31, calendar: cal)?.hasTime == false)
        precondition(Capture.date(from: "1m", now: jan31, calendar: cal) == Capture.date(from: "in 1 month", now: jan31, calendar: cal))
        precondition(Capture.isPartialTimeEdit("Dec 18 3", now: ref, calendar: cal))
        precondition(Capture.isPartialTimeEdit("Dec 18 14:", now: ref, calendar: cal))
        precondition(!Capture.isPartialTimeEdit("Dec 18 banana", now: ref, calendar: cal))
        let inlineTimed = Capture.parse("Call dentist due tomorrow 3:30pm", now: ref, calendar: cal)
        precondition(inlineTimed.title == "Call dentist" && inlineTimed.hasTime && inlineTimed.due != nil)
        let literalAt = Capture.parse("Meet at 3:30", now: ref, calendar: cal)
        precondition(literalAt.title == "Meet at 3:30" && literalAt.due == nil)

        // Sidecar persistence + reconciliation when an older writer changes Thing.due or Thing.earlyDays directly.
        let store = Store(url: root.appendingPathComponent("sea.json"))
        let savedMeta = DeadlineMeta(due: todayFivePM, hasTime: true, leadMinutes: 60)
        try store.transact(beforeWrite: store.deadlineWrite(savedMeta, for: timed.id)) { $0.add(timed) }
        let loadedDeadlines = try store.readDeadlines()
        precondition(loadedDeadlines[timed.id] == savedMeta)
        // Simulated v1.0.0 writer setting earlyDays directly must clear only the stale leadMinutes while preserving hasTime.
        try store.transact { $0.update(timed.id) { $0.earlyDays = 3 } }
        let afterOldLeadEdit = try store.readDeadlines()
        precondition(afterOldLeadEdit[timed.id] == DeadlineMeta(due: todayFivePM, hasTime: true, leadMinutes: nil),
                     "v1.0.0 earlyDays edit must clear stale leadMinutes while keeping hasTime: \(String(describing: afterOldLeadEdit[timed.id]))")
        let reloadedTimed = try store.load().first { $0.id == timed.id }!
        precondition(Sea.hasTime(reloadedTimed, meta: afterOldLeadEdit[timed.id]))
        precondition(Sea.leadMinutes(reloadedTimed, meta: afterOldLeadEdit[timed.id]) == 3 * 1440)
        // Restore timed sidecar (clearing earlyDays) and verify changing due also reconciles it.
        try store.transact(beforeWrite: store.deadlineWrite(savedMeta, for: timed.id)) { $0.update(timed.id) { $0.earlyDays = nil } }
        let restoredDeadlines = try store.readDeadlines()
        precondition(restoredDeadlines[timed.id] == savedMeta)
        let shiftedDue = Sea.deadline(on: cal.date(byAdding: .day, value: 2, to: ref)!, calendar: cal)
        try store.transact { $0.update(timed.id) { $0.due = shiftedDue } }
        let reconciledDeadlines = try store.readDeadlines()
        precondition(reconciledDeadlines[timed.id] == nil, "Mismatched due must reconcile stale sidecar metadata")

        // Weather cloud dismissal and per-task / global toggle persistence without touching sea.json.
        let savedShowClouds = UserDefaults.standard.object(forKey: SeaModel.showWeatherCloudsKey)
        let savedHiddenClouds = UserDefaults.standard.object(forKey: SeaModel.hiddenCloudsKey)
        defer {
            if let savedShowClouds { UserDefaults.standard.set(savedShowClouds, forKey: SeaModel.showWeatherCloudsKey) }
            else { UserDefaults.standard.removeObject(forKey: SeaModel.showWeatherCloudsKey) }
            if let savedHiddenClouds { UserDefaults.standard.set(savedHiddenClouds, forKey: SeaModel.hiddenCloudsKey) }
            else { UserDefaults.standard.removeObject(forKey: SeaModel.hiddenCloudsKey) }
        }
        UserDefaults.standard.removeObject(forKey: SeaModel.showWeatherCloudsKey)
        UserDefaults.standard.removeObject(forKey: SeaModel.hiddenCloudsKey)
        let cloudModel = SeaModel(store: store)
        precondition(cloudModel.showWeatherClouds && !cloudModel.isCloudHidden(timed.id))
        cloudModel.setCloudHidden(true, for: timed.id)
        precondition(cloudModel.isCloudHidden(timed.id))
        cloudModel.setCloudHidden(false, for: timed.id)
        precondition(!cloudModel.isCloudHidden(timed.id))
        cloudModel.showWeatherClouds = false
        precondition(cloudModel.isCloudHidden(timed.id))
        cloudModel.showWeatherClouds = true
        precondition(!cloudModel.isCloudHidden(timed.id))
        print("PASS: optional times, EOD start-of-day surfacing, sub-day sinking, 1-day curve, deadlines.json reconciliation, and cloud toggles all hold")
    }

    static func task(_ title: String, due: Date? = nil, pinned: Bool = true) -> Thing {
        var thing = Thing(title: title)
        thing.due = due
        thing.pinned = pinned
        return thing
    }

    static func expectChanged(_ operation: () throws -> Void) throws {
        do { try operation(); fatalError("Expected the changed pair to cancel") }
        catch BuoyStackError.changed {}
    }

    static func storage(_ root: URL) throws {
        let store = Store(url: root.appendingPathComponent("sea.json"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
        let now = Date()
        let past = Date(timeIntervalSince1970: 1_768_000_000)
        let day = calendar.startOfDay(for: past)
        var top = task("Map the upper harbor before the ferry departs", due: day.addingTimeInterval(3600), pinned: false)
        var bottom = task("Ask about the breakwater repairs at the west pier", due: day.addingTimeInterval(21 * 3600))
        top.calendarEventID = "cal-top-1"
        bottom.calendarEventID = "cal-bottom-1"
        let unmatched = task("An undated task")
        try store.transact { $0.add(top); $0.add(bottom); $0.add(unmatched) }
        let seaBefore = try Data(contentsOf: store.url)
        try expectChanged { try store.linkBuoys(top: top, bottom: unmatched, now: now, calendar: calendar) }
        // Link the saved copies, as the app does: saving stamps `updated`, so an in-memory copy can be a second stale.
        let savedPair = try store.loadFile()
        try store.linkBuoys(top: savedPair.thing(top.id)!, bottom: savedPair.thing(bottom.id)!, now: now, calendar: calendar)
        let seaAfter = try Data(contentsOf: store.url)
        precondition(seaBefore == seaAfter)
        let stack = try store.readBuoyStacks()[0]
        var otherZone = calendar
        otherZone.timeZone = TimeZone(secondsFromGMT: 0)!
        precondition(!BuoyStack.compatible(top, bottom, calendar: otherZone))
        precondition(stack.surfaced(top, bottom, now: now))
        let snapshot = try store.loadFile()
        let drag = BuoyStackDrag(stack: stack, top: snapshot.thing(top.id)!, bottom: snapshot.thing(bottom.id)!)
        let sidecar = try Data(contentsOf: store.buoyStacksURL)
        try store.transact { $0.update(top.id) { $0.title += " (updated elsewhere)" } }
        try expectChanged { _ = try store.settleBuoyStack(drag, now: now) }
        let edited = try store.loadFile()
        precondition(edited.things.count == 3 && edited.gone.isEmpty)
        precondition(try! Data(contentsOf: store.buoyStacksURL) == sidecar)
        let liveDrag = BuoyStackDrag(stack: stack, top: edited.thing(top.id)!, bottom: edited.thing(bottom.id)!)
        let settlement = try store.settleBuoyStack(liveDrag, now: now)
        let settled = try store.loadFile()
        precondition(settled.things.map(\.id) == [unmatched.id] && settled.gone.count == 2)
        let goneStack = try store.readBuoyStacks().first
        precondition(goneStack?.id == stack.id && goneStack?.settledAt == settlement.at)
        try store.undoBuoyStack(settlement)
        let restored = try store.loadFile()
        precondition(restored.gone.isEmpty && restored.thing(top.id)?.pinned == false)
        precondition(restored.thing(top.id)?.due == liveDrag.top.due)
        precondition(restored.thing(top.id)?.calendarEventID == "cal-top-1"
                     && restored.thing(bottom.id)?.calendarEventID == "cal-bottom-1",
                     "Group Undo must preserve Calendar event IDs")
        precondition(try! store.readBuoyStacks() == [stack])

        try store.transact { $0.update(bottom.id) { $0.pinned = false; $0.earlyDays = 1 } }
        let changedPlacement = try store.loadFile().thing(bottom.id)!
        precondition(try! store.readBuoyStacks().count == 1)
        precondition(stack.matches(top, changedPlacement))
        try store.transact { $0.update(bottom.id) { $0.due = day.addingTimeInterval(86_400 + 52) } }
        precondition(try! store.readBuoyStacks().isEmpty)
        try store.transact { $0.update(bottom.id) { $0.due = top.due } }
        precondition(try! store.readBuoyStacks().isEmpty)

        let fresh = try store.loadFile()
        try store.linkBuoys(top: fresh.thing(top.id)!, bottom: fresh.thing(bottom.id)!, now: now, calendar: calendar)
        try store.transact { $0.remove(top.id, how: .settled) }
        precondition(try! store.readBuoyStacks().isEmpty)
        try store.transact { $0.restore(top.id) }
        precondition(try! store.readBuoyStacks().isEmpty)

        let bothLive = try store.loadFile()
        try store.linkBuoys(top: bothLive.thing(top.id)!, bottom: bothLive.thing(bottom.id)!, now: now, calendar: calendar)
        try store.transact { $0.remove(top.id, how: .settled, now: now) }
        try store.transact { $0.remove(bottom.id, how: .settled, now: now) }
        precondition(try! store.readBuoyStacks().isEmpty)
        try store.transact { $0.restore(top.id); $0.restore(bottom.id) }

        try Data("corrupt stack file".utf8).write(to: store.buoyStacksURL)
        let beforeFailure = try Data(contentsOf: store.url)
        do {
            try store.linkBuoys(top: top, bottom: bottom)
            fatalError("Corrupted sidecar was overwritten")
        } catch DecodingError.dataCorrupted {}
        precondition(try! Data(contentsOf: store.url) == beforeFailure)
        // Descriptions live beside the sea file: they survive settle and restore, and go once the thing is gone for good.
        let described = task("Described")
        try store.transact { $0.add(described) }
        try store.setDescription("  one line\nnot two  ", for: described.id)
        precondition(try! store.readDescriptions()[described.id] == "one line not two")
        try store.transact { $0.remove(described.id, how: .settled) }
        precondition(try! store.readDescriptions()[described.id] == "one line not two")
        try store.transact { $0.restore(described.id) }
        precondition(try! store.readDescriptions()[described.id] == "one line not two")
        try store.transact { $0.remove(described.id, how: .drifted); $0.deleteForever(described.id) }
        precondition(try! store.readDescriptions()[described.id] == nil)
        // Bare spans read like the quick picks; a day-first date still parses as a date.
        let base = Calendar.current.startOfDay(for: .now)
        precondition(Capture.date(from: "3d") == Capture.date(from: "in 3 days") && Capture.date(from: "3d")! > base + 86_400 * 2)
        precondition(Capture.date(from: "2w") == Capture.date(from: "in 2 weeks") && Capture.date(from: "1m") == Capture.date(from: "in 1 month"))
        precondition(Capture.date(from: "4 dec") != nil && Capture.date(from: "3x") == nil && Capture.date(from: "0d") == nil)
        precondition(Capture.parse("Rent due 3d").title == "Rent" && Capture.parse("Rent due 3d").due == Capture.date(from: "3d"))
        // Month-end 1m / 1 month both use calendar months (Jan 31 -> Feb, not March).
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let jan31 = utc.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 12))!
        let mShort = Capture.date(from: "1m", now: jan31, calendar: utc)!
        let mLong = Capture.date(from: "1 month", now: jan31, calendar: utc)!
        precondition(mShort == mLong && utc.component(.month, from: mShort) == 2, "1m and 1 month must land in February from Jan 31")
        // Replacing an edited-invalid shorthand token removes its clause while keeping title, description, and markers.
        let badTitle = Capture.parse("Rent due fri").inlineDue!
        precondition(Capture.strippingInlineDue("Rent due frix", inlineDue: badTitle) == "Rent")
        precondition(Capture.strippingInlineDue("Dentist due frix: bring card", inlineDue: Capture.parse("Dentist due fri: bring card").inlineDue!) == "Dentist: bring card")
        precondition(Capture.strippingInlineDue("Call bank: ask fee due frix", inlineDue: Capture.parse("Call bank: ask fee due fri").inlineDue!) == "Call bank: ask fee")
        precondition(Capture.strippingInlineDue("~ Idea due frix !", inlineDue: Capture.parse("~ Idea due fri !").inlineDue!) == "~ Idea !")
        print("PASS: stack-only writes, recorded calendar, exact live identity, stale-write cancellation, atomic settle/Undo, lazy pruning, and descriptions that follow settle/restore")
    }

    @MainActor static func scene(_ root: URL) throws {
        _ = NSApplication.shared
        let store = Store(url: root.appendingPathComponent("sea.json"))
        let today = Calendar.current.startOfDay(for: .now)
        let dates: [Date?] = [nil, today + 3600, nil, today + 7200]
        let tops = [
            "Review the remaining questions from the winter planning meeting",
            "Arrange a replacement for the kitchen cabinet hinge with the supplier",
            "Collect reference photographs for the neighborhood walking map",
            "Check the transit schedule for the last ferry on Saturday"
        ].enumerated().map { task($0.element, due: dates[$0.offset]) }
        let bottoms = [
            "Write down the library renewal instructions for the family",
            "Send the updated draft to the committee for feedback",
            "Compare the bridge repair estimates and available materials",
            "Pack the camera equipment before the volunteer afternoon shift"
        ].enumerated().map { task($0.element, due: dates[$0.offset]) }
        let loneA = task("Prepare questions for the appointment at the community centre")
        let loneB = task("Look over the monthly report before the afternoon meeting")
        var deep = task("Haul the tide charts", due: Date() + 86_400 * 3, pinned: false)
        deep.earlyDays = 0
        for thing in tops + bottoms + [loneA, loneB, deep] { try store.transact { $0.add(thing) } }
        let savedPairs = try store.loadFile()   // the saved copies, as the app links them (saving stamps `updated`)
        for (top, bottom) in zip(tops, bottoms) { try store.linkBuoys(top: savedPairs.thing(top.id)!, bottom: savedPairs.thing(bottom.id)!) }

        let model = SeaModel(store: store)
        let viewport = CGRect(origin: CGPoint(x: -5000, y: -5000), size: SeaScene.popupSize)
        let window = NSWindow(contentRect: viewport, styleMask: .borderless, backing: .buffered, defer: false)
        window.alphaValue = 0
        let view = SeaView(frame: CGRect(origin: .zero, size: viewport.size))
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let ocean = SeaScene(mode: .popup, model: model, size: viewport.size)
        view.presentScene(ocean)
        var currentTime: TimeInterval = 1
        func advance(_ frames: Int) {
            for _ in 0..<frames { currentTime += 1 / 60; ocean.update(currentTime) }
        }
        func find<N: SKNode>(_ type: N.Type, in layer: SKNode, where match: (N) -> Bool) -> N? {
            if let result = layer as? N, match(result) { return result }
            for child in layer.children {
                if let result = find(type, in: child, where: match) { return result }
            }
            return nil
        }
        func buoy(_ thing: Thing) -> ThingNode { find(ThingNode.self, in: ocean) { $0.id == thing.id }! }
        func center(_ node: ThingNode) -> CGPoint { CGPoint(x: node.x, y: node.y) }
        func send(_ type: NSEvent.EventType, at point: CGPoint) {
            let position = ocean.convertPoint(toView: CGPoint(x: point.x, y: -point.y))
            let event = NSEvent.mouseEvent(with: type, location: view.convert(position, to: nil), modifierFlags: [],
                                           timestamp: currentTime, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            switch type {
            case .leftMouseDown: ocean.mouseDown(with: event)
            case .leftMouseDragged: ocean.mouseDragged(with: event)
            default: ocean.mouseUp(with: event)
            }
        }
        /// The upper buoy rides rigidly in the cradle: one lift away, leaning with the lower buoy.
        func seated(_ upper: ThingNode, on lower: ThingNode) -> Bool {
            let lift = BuoyLayout.lift(top: upper.r, bottom: lower.r)
            return abs(hypot(upper.x - lower.x, upper.y - lower.y) - lift) < 0.5 && upper.y < lower.y - 20
        }
        func click(_ point: CGPoint) { send(.leftMouseDown, at: point); send(.leftMouseUp, at: point) }

        advance(90)
        precondition(tops.map { buoy($0).restTitleLines.count }.contains(3), "Sparse titles should use three lines")
        let hatch = find(SubmarineNode.self, in: ocean) { _ in true }!.hatchWorld
        var titleRects: [CGRect] = []
        for (top, bottom) in zip(tops, bottoms) {
            let upper = buoy(top), lower = buoy(bottom)
            let topTitle = upper.labelWorldRect(), bottomTitle = lower.labelWorldRect()
            precondition(seated(upper, on: lower))
            if upper.titleVisible && lower.titleVisible {
                precondition(topTitle.maxY < bottomTitle.minY && bottomTitle.maxY + 16 < hatch.y)
                precondition(topTitle.height > 12 && bottomTitle.height > 12)
            }
            for (thing, node) in [(top, upper), (bottom, lower)] {
                click(center(node))
                precondition(model.selectedID == thing.id, "Wrong buoy selected")
                if node.titleVisible {
                    let rect = node.labelWorldRect()
                    titleRects.append(rect)
                    click(CGPoint(x: rect.midX, y: rect.midY))
                    precondition(model.selectedID == thing.id, "Wrong title selected")
                }
            }
        }
        for node in [buoy(loneA), buoy(loneB)] where node.titleVisible { titleRects.append(node.labelWorldRect()) }
        precondition(titleRects.count >= 2, "No useful titles visible")
        for (index, rect) in titleRects.enumerated() {
            precondition(rect.minX >= 6 && rect.maxX <= SeaScene.popupSize.width - 12, "\(rect) leaves the sea")
            precondition(!titleRects.dropFirst(index + 1).contains(where: { rect.intersects($0) }), "\(index) \(rect) overlaps \(titleRects.dropFirst(index + 1).filter { rect.intersects($0) })")
        }
        precondition(model.buoyStacks.count == 4 && model.things.count == 11)
        if let imagePath = ProcessInfo.processInfo.environment["SUBMARINE_BUOY_TEST_CAPTURE"],
           let image = view.texture(from: ocean)?.cgImage() {
            let bitmap = NSBitmapImageRep(cgImage: image)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: imagePath))
        }
        let font = ThingNode.titleFont(scale: 1)
        let wrapped = BuoyTitle("Read a tide map", width: 50, font: font, maxLines: 2)
        precondition(wrapped.lines == ["Read a", "tide map"])
        let crowded = BuoyLayout.row(wants: Array(repeating: 120, count: 24), left: 24, width: 352, cap: 130, gap: 6)
        precondition(crowded.count == 24 && zip(crowded, crowded.dropFirst()).allSatisfy { pair in pair.0.x < pair.1.x })
        precondition(crowded.first!.x >= 24 && crowded.last!.x <= 376)
        let denseSlot = BuoyLayout.row(wants: Array(repeating: 120, count: 6), left: 8, width: 334, cap: 130, gap: 6)[0]
        let wholeWords = BuoyTitle("Collect reference photographs", width: floor(denseSlot.width - 2), font: font, maxLines: 2)
        precondition(wholeWords.lines[0] == "Collect" && wholeWords.lines[1].hasPrefix("refer"), "\(wholeWords.lines)")
        let clipped = BuoyTitle("Arrange a replacement for the kitchen cabinet hinge with the supplier", width: 50, font: font, maxLines: 2)
        precondition(clipped.lines.count == 2 && clipped.lines.last!.hasSuffix("…"))
        precondition(!clipped.lines.dropLast().contains { $0.contains("…") })
        // Words are never split across lines; a word too wide for the slot is shortened instead.
        let source = "Prepare questions for the appointment at the community centre"
        let narrow = BuoyTitle(source, width: 44, font: font, maxLines: 2)
        let words = Set(source.split(separator: " ").map(String.init))
        for token in narrow.lines.flatMap({ $0.split(separator: " ").map(String.init) }) {
            precondition(words.contains(token) || token.hasSuffix("…"), "Split word: \(token) in \(narrow.lines)")
        }
        // The capture parser never drops what was typed.
        func parsed(_ text: String) -> (String, String, Bool) { let c = Capture.parse(text); return (c.title, c.description, c.due != nil) }
        precondition(parsed("Dentist due fri: bring insurance card") == ("Dentist", "bring insurance card", true))
        precondition(parsed("Call the bank: ask about the fee due fri") == ("Call the bank", "ask about the fee", true))
        precondition(parsed("Call bank due fri ask about fee") == ("Call bank due fri ask about fee", "", false))
        precondition(parsed("Re: budget numbers for Q3") == ("Re: budget numbers for Q3", "", false))
        precondition(parsed("Pick up Anne - Marie from school") == ("Pick up Anne - Marie from school", "", false))
        precondition(parsed("Q3 - Q4 planning") == ("Q3 - Q4 planning", "", false))
        precondition(parsed("Meet at 3:30") == ("Meet at 3:30", "", false))
        precondition(parsed("Feed the monster due monday") == ("Feed the monster", "", true))
        let titleDeadline = Capture.parse("Dentist due fri: bring insurance card").inlineDue
        precondition(titleDeadline?.isPresent(in: "Dentist due frix: bring insurance card") == true)
        precondition(titleDeadline?.isPresent(in: "Dentist: bring insurance card") == false)
        let descriptionDeadline = Capture.parse("Call the bank: ask about the fee due fri").inlineDue
        precondition(descriptionDeadline?.isPresent(in: "Call the bank: ask about the fee due frix") == true)
        precondition(descriptionDeadline?.isPresent(in: "Call the bank: ask about the fee") == false)
        precondition(Capture.parse("Look up a book about due process").inlineDue == nil)
        precondition(Capture.date(from: "fri: bring the card") == nil && Capture.date(from: "monster") == nil)
        print("PASS: popup-size sea rendered four pairs and two singles with distinct handles, separate word-wrapped title hit areas, and hatch clearance")

        // Force a body underneath the selected, foreground title; the visible title wins.
        model.selectedID = loneA.id; advance(2)
        let foreground = buoy(loneA).labelWorldRect()
        let underneath = buoy(loneB)
        let savedPosition = CGPoint(x: underneath.x, y: underneath.y)
        underneath.x = foreground.midX; underneath.y = foreground.midY
        click(CGPoint(x: foreground.midX, y: foreground.midY))
        precondition(model.selectedID == loneA.id, "foreground title must win over the body beneath")
        underneath.x = savedPosition.x; underneath.y = savedPosition.y
        advance(10)
        // A plain title click selects; dragging the same title moves the surfaced buoy.
        let title = buoy(loneA).labelWorldRect()
        let titlePoint = CGPoint(x: title.midX, y: title.midY)
        click(titlePoint)
        precondition(model.selectedID == loneA.id)
        let oldX = buoy(loneA).x
        send(.leftMouseDown, at: titlePoint)
        let shifted = CGPoint(x: titlePoint.x + 45, y: titlePoint.y)
        send(.leftMouseDragged, at: shifted); advance(20)
        precondition(abs(buoy(loneA).x - oldX) > 5, "title drag must move the buoy")
        send(.leftMouseDragged, at: titlePoint); advance(20)
        send(.leftMouseUp, at: titlePoint); advance(70)
        precondition(model.buoyStacks.count == 4, "title drag must leave the singles separate")
        // A pair dragged underwater never advertises a per-buoy depth placement.
        model.selectedID = nil; advance(3)
        let pairStart = center(buoy(bottoms[0]))
        let pairDeep = CGPoint(x: pairStart.x, y: pairStart.y + 100)
        send(.leftMouseDown, at: pairStart)
        precondition(model.selectedID == bottoms[0].id, "pair test must grab its bottom")
        send(.leftMouseDragged, at: pairDeep)
        advance(30)
        precondition(ocean.dragFathom == nil, "pairs cannot preview a sink")
        send(.leftMouseUp, at: pairDeep); advance(180)
        precondition(model.buoyStacks.count == 4, "pair release must keep the stack")
        precondition(seated(buoy(tops[0]), on: buoy(bottoms[0])), "pair must reseat")

        // Sliding across a buoy and letting go somewhere else leaves both single.
        let passing = center(buoy(loneB))
        send(.leftMouseDown, at: center(buoy(loneA))); send(.leftMouseDragged, at: passing)
        advance(10); send(.leftMouseDragged, at: CGPoint(x: passing.x - 90, y: passing.y))
        advance(14); send(.leftMouseUp, at: CGPoint(x: passing.x - 90, y: passing.y))
        precondition(model.buoyStacks.count == 4)
        advance(55)
        // Dropping one buoy straight onto another stacks them: the held buoy rises over the cradle, then falls in.
        let over = center(buoy(loneB))
        send(.leftMouseDown, at: center(buoy(loneA))); send(.leftMouseDragged, at: over)
        advance(24)
        precondition(buoy(loneA).y < buoy(loneB).y - 20, "The held buoy should hover over the cradle")
        if let path = ProcessInfo.processInfo.environment["SUBMARINE_BUOY_TEST_FRAMES"],
           let image = view.texture(from: ocean)?.cgImage() {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(path)-hover.png"))
        }
        send(.leftMouseUp, at: over)
        precondition(model.buoyStacks.contains { $0.top == loneA.id && $0.bottom == loneB.id })
        advance(1)
        precondition(buoy(loneA).y < buoy(loneB).y - 20, "The dropped buoy should still be falling into the cradle")
        if let path = ProcessInfo.processInfo.environment["SUBMARINE_BUOY_TEST_FRAMES"] {
            for frame in 0..<10 {
                if let image = view.texture(from: ocean)?.cgImage() {
                    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: "\(path)-\(frame).png"))
                }
                advance(2)
            }
        }
        advance(70)
        precondition(seated(buoy(loneA), on: buoy(loneB)), "The dropped buoy should sit in its cradle")
        // A jiggle, or lifting the top off and letting go back over its cradle, keeps the pair together.
        var upper = center(buoy(loneA))
        send(.leftMouseDown, at: upper); send(.leftMouseDragged, at: CGPoint(x: upper.x + 7, y: upper.y))
        advance(6); send(.leftMouseUp, at: CGPoint(x: upper.x + 7, y: upper.y))
        precondition(model.buoyStacks.count == 5, "A jiggle must not peel")
        advance(40)
        upper = center(buoy(loneA))
        send(.leftMouseDown, at: upper); send(.leftMouseDragged, at: CGPoint(x: upper.x + 110, y: upper.y))
        advance(14); send(.leftMouseDragged, at: CGPoint(x: upper.x + 4, y: upper.y - 10))
        advance(14); send(.leftMouseUp, at: CGPoint(x: upper.x + 4, y: upper.y - 10))
        precondition(model.buoyStacks.count == 5, "Letting go back over its own cradle must re-seat it")
        advance(70)
        precondition(seated(buoy(loneA), on: buoy(loneB)))
        // Taking it well away peels it.
        upper = center(buoy(loneA))
        let away = CGPoint(x: upper.x > 200 ? upper.x - 130 : upper.x + 130, y: upper.y)
        send(.leftMouseDown, at: upper); send(.leftMouseDragged, at: away)
        advance(14); send(.leftMouseUp, at: away)
        precondition(model.buoyStacks.count == 4 && model.things.count == 11)
        advance(75)

        let top = tops[0], bottom = bottoms[0]
        let sky = CGPoint(x: buoy(bottom).x + 20, y: 70)
        send(.leftMouseDown, at: center(buoy(bottom))); send(.leftMouseDragged, at: sky)
        advance(150)
        precondition(seated(buoy(top), on: buoy(bottom)))
        try store.transact { $0.update(top.id) { $0.notes = "Written by an external client during the drag" } }
        send(.leftMouseUp, at: sky)
        precondition(try! store.loadFile().gone.isEmpty)
        advance(80)
        send(.leftMouseDown, at: center(buoy(bottom))); send(.leftMouseDragged, at: sky)
        advance(155); send(.leftMouseUp, at: sky)
        precondition(model.things.count == 9 && model.gone.count == 2 && model.lastGone?.stack != nil)
        model.undo()
        precondition(model.things.count == 11 && model.gone.isEmpty && model.buoyStacks.count == 4)
        precondition(model.arrivals[top.id]?.external == false && model.arrivals[bottom.id]?.external == false,
                     "Group Undo must arrive locally rather than as an external radio ping")
        advance(80)

        let vessel = find(SubmarineNode.self, in: ocean) { _ in true }!
        let drop = CGPoint(x: vessel.x, y: vessel.y)
        send(.leftMouseDown, at: center(buoy(deep))); send(.leftMouseDragged, at: drop)
        // The camera follows the selection while it's held, so aim at where the hull is now, as a hand would.
        advance(12); send(.leftMouseDragged, at: CGPoint(x: vessel.x, y: vessel.y))
        advance(2); send(.leftMouseUp, at: CGPoint(x: vessel.x, y: vessel.y))
        precondition(model.things.first(where: { $0.id == deep.id })?.pinned == true)
        advance(210)
        let singleSky = CGPoint(x: buoy(loneA).x, y: 70)
        send(.leftMouseDown, at: center(buoy(loneA))); send(.leftMouseDragged, at: singleSky)
        advance(150); send(.leftMouseUp, at: singleSky)
        precondition(model.gone.map(\.id) == [loneA.id] && model.lastGone?.stack == nil)
        model.undo()
        precondition(model.things.count == 11 && model.gone.isEmpty)
        print("PASS: sliding past leaves singles, dropping onto a buoy is caught in a cradle, top peels, bottom moves both, conflicting settle cancels, group Undo, ordinary tow and settle/Undo")
    }

    @MainActor static func denseScene(_ root: URL) throws {
        let store = Store(url: root.appendingPathComponent("sea.json"))
        let tasks = (0..<24).map { task("Task \($0) prepare a detailed report for the meeting") }
        for item in tasks { try store.transact { $0.add(item) } }
        let model = SeaModel(store: store), size = SeaScene.popupSize
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.alphaValue = 0
        let view = SeaView(frame: CGRect(origin: .zero, size: size))
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }
        let ocean = SeaScene(mode: .popup, model: model, size: size)
        view.presentScene(ocean)
        var now: TimeInterval = 1
        func advance(_ frames: Int) { for _ in 0..<frames { now += 1 / 60; ocean.update(now) } }
        func descendants(_ n: SKNode) -> [SKNode] { [n] + n.children.flatMap(descendants) }
        advance(120)
        let nodes = descendants(ocean).compactMap { $0 as? ThingNode }.filter { item in tasks.contains { $0.id == item.id } }
        precondition(nodes.count == 24 && nodes.allSatisfy { abs($0.r - nodes[0].r) < 0.01 })
        let centers = nodes.map(\.x).sorted()
        precondition(centers[0] > 6 && centers[23] < size.width - 12)
        precondition(zip(centers, centers.dropFirst()).allSatisfy { $1 - $0 > 1 }, "Buoy centers must stay distinct")
        precondition(nodes.allSatisfy { $0.restTitleLines.count <= 2 })
        let visible = nodes.filter(\.titleVisible).map { $0.labelWorldRect() }
        precondition(!visible.isEmpty && visible.count < 24)
        let hatch = descendants(ocean).compactMap { $0 as? SubmarineNode }.first!.hatchWorld
        for (i, rect) in visible.enumerated() {
            precondition(rect.minX >= 6 && rect.maxX <= size.width - 12 && rect.maxY + 16 < hatch.y)
            precondition(!visible.dropFirst(i + 1).contains { rect.intersects($0) }, "Dense visible titles overlap")
        }
        let ruler = descendants(ocean).compactMap { $0 as? DepthRuler }.first!
        precondition(!ruler.isHidden && ruler.knobWorldY < size.height - 5, "Ruler knob must remain visible")
        var draft = task("Short")
        model.openCapture(.popup)
        model.draft = draft
        advance(2)
        let ghost = descendants(ocean).compactMap { $0 as? ThingNode }.first { $0.id == draft.id }!
        precondition(ghost.restTitleLines == ["Short"])
        draft.title = "A longer draft title which changes its footprint substantially"
        model.draft = draft
        advance(2)
        precondition(ghost.restTitleLines != ["Short"] && ghost.restTitleLines.count <= 2)
        print("PASS: 24 live buoys, visible label rectangles, hatch and ruler clearance, and refreshed draft")
    }

    @MainActor static func headlamp(_ root: URL, mode: SeaScene.Mode) throws {
        let store = Store(url: root.appendingPathComponent("sea.json"))
        var first = task("Check the weather station", due: Date() + 86_400 * 12, pinned: false)
        var second = task("Locate the replacement sensor", due: Date() + 86_400 * 28, pinned: false)
        var creature = task("An underwater idea", due: Date() + 86_400 * 19, pinned: false)
        let surfaced = task("Clear the deck hatch", pinned: true)
        first.earlyDays = 0; second.earlyDays = 0; creature.earlyDays = 0; creature.kind = .idea
        try store.transact { $0.add(first); $0.add(second); $0.add(creature); $0.add(surfaced) }
        let model = SeaModel(store: store)
        let size = SeaScene.popupSize
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.alphaValue = 0
        let view = SeaView(frame: CGRect(origin: .zero, size: size))
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }
        let ocean = SeaScene(mode: mode, model: model, size: size)
        view.presentScene(ocean)
        var now: TimeInterval = 1
        func advance(_ frames: Int) {
            for _ in 0..<frames { now += 1 / 60; ocean.update(now) }
        }
        func descendents(_ node: SKNode) -> [SKNode] { [node] + node.children.flatMap(descendents) }
        func live(_ thing: Thing) -> ThingNode {
            descendents(ocean).compactMap { $0 as? ThingNode }.first { $0.id == thing.id }!
        }
        func movePointer(_ x: CGFloat, _ y: CGFloat) {
            let local = ocean.convertPoint(toView: CGPoint(x: x, y: -y))
            let event = NSEvent.mouseEvent(with: .mouseMoved, location: view.convert(local, to: nil),
                                           modifierFlags: [], timestamp: now, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 1, clickCount: 0, pressure: 0)!
            ocean.hoverMoved(event)
        }
        func scroll(_ delta: CGFloat, _ count: Int) {
            for i in 0..<count { ocean.feedScroll(deltaY: delta, precise: true, momentum: false, began: i == 0) }
        }
        func verifiesTarget(_ thing: Thing) {
            let item = live(thing), aim = ocean.headlampAim
            precondition(aim.followsBuoy && aim.point == CGPoint(x: item.x, y: item.y))
        }
        advance(80)
        model.selectedID = first.id
        movePointer(23, 115)
        precondition(!ocean.headlampAim.followsBuoy && abs(ocean.headlampAim.point!.x - 23) < 0.1)
        if mode == .popup { scroll(-90, 5) } else { scroll(-75, 4) }
        advance(85)
        verifiesTarget(first)
        let before = ocean.headlampAim.point!
        movePointer(318, 360)
        verifiesTarget(first)
        live(first).vy = 165
        advance(4)
        verifiesTarget(first)
        precondition(abs(ocean.headlampAim.point!.y - before.y) > 0.5)
        if mode == .popup { scroll(-65, 2) } else { scroll(-20, 1) }
        advance(120)
        verifiesTarget(first)
        let ship = descendents(ocean).compactMap { $0 as? SubmarineNode }.first!
        // The sub glides to a spot beside the buoy; where it starts depends on how the creatures happened to wander,
        // so give it time to arrive instead of checking at a fixed frame (it may still be passing beneath the buoy).
        func lensBehindTarget() -> Bool {
            let t = ocean.headlampAim.point!, o = ship.bowLensWorld
            return (t.x - o.x) * (ship.x < t.x ? 1 : -1) > 0
        }
        for _ in 0..<360 where !lensBehindTarget() { advance(1) }
        // Once the buoy is ahead of the lens the beam still has to swing round, so let it settle before measuring.
        func beamError() -> CGFloat {
            let target = ocean.headlampAim.point!, origin = ship.bowLensWorld
            let error = ship.beamWorldAngle - atan2(target.y - origin.y, target.x - origin.x)
            return abs(atan2(sin(error), cos(error)))
        }
        for _ in 0..<120 where !(lensBehindTarget() && beamError() < 0.35) { advance(1) }
        verifiesTarget(first)
        precondition(lensBehindTarget(), "Buoy must be beyond the lens")
        precondition(beamError() < 0.35, "Beam failed to turn toward the buoy")

        model.selectedID = second.id
        verifiesTarget(second)
        for _ in 0..<180 {
            advance(1)
            precondition(cos(ship.beamWorldAngle) * ship.facingSign > 0, "The beam must stay forward while turning")
        }
        let secondTarget = ocean.headlampAim.point!
        let secondLens = ship.bowLensWorld
        let secondError = ship.beamWorldAngle - atan2(secondTarget.y - secondLens.y, secondTarget.x - secondLens.x)
        precondition((secondTarget.x - secondLens.x) * ship.facingSign > 0
                     && abs(atan2(sin(secondError), cos(secondError))) < 0.35,
                     "Beam failed to acquire the newly selected buoy")
        model.selectedID = creature.id
        precondition(!ocean.headlampAim.followsBuoy)
        model.selectedID = surfaced.id
        precondition(!ocean.headlampAim.followsBuoy, "Diving headlamp must not follow a surfaced task")
        advance(45)
        precondition(ship.y > live(surfaced).y + 80,
                     "Selecting a surface task while diving must not pull the submarine up to the waterline")
        model.selectedID = nil
        precondition(!ocean.headlampAim.followsBuoy && abs(ocean.headlampAim.point!.x - 318) < 0.1)
        model.selectedID = second.id
        try store.transact { $0.remove(second.id, how: .settled) }
        model.reload()
        precondition(model.selectedID == second.id && !ocean.headlampAim.followsBuoy)

        model.selectedID = first.id
        model.update(first.id) { $0.kind = .idea }
        precondition(!ocean.headlampAim.followsBuoy)
        model.update(first.id) { $0.kind = .task }
        advance(30)
        verifiesTarget(first)
        // Scrolling away so the selected buoy leaves the viewport returns the submarine to camera-relative patrol.
        scroll(-140, 16); advance(120)
        precondition(live(first).y < ocean.camY - live(first).r, "Test scroll must move selected buoy above the viewport")
        precondition(!ocean.headlampAim.followsBuoy, "Offscreen selected buoy must not keep headlamp locked")
        precondition(ship.y >= ocean.camY && ship.y <= ocean.camY + size.height, "Submarine must stay in the viewport when scrolling away")
        scroll(90, 32); advance(60)
        if mode == .popup { scroll(90, 5); advance(55) }
        precondition(model.selectedID == first.id && !ocean.headlampAim.followsBuoy)
        print("PASS: \(mode) headlamp follows the live buoy through motion and scrolling, retargets, and returns to pointer aim")
    }

    @MainActor static func cloudsAndShark(_ root: URL) throws {
        let prevShow = UserDefaults.standard.object(forKey: SeaModel.showWeatherCloudsKey)
        let prevHidden = UserDefaults.standard.object(forKey: SeaModel.hiddenCloudsKey)
        defer {
            if let prevShow { UserDefaults.standard.set(prevShow, forKey: SeaModel.showWeatherCloudsKey) }
            else { UserDefaults.standard.removeObject(forKey: SeaModel.showWeatherCloudsKey) }
            if let prevHidden { UserDefaults.standard.set(prevHidden, forKey: SeaModel.hiddenCloudsKey) }
            else { UserDefaults.standard.removeObject(forKey: SeaModel.hiddenCloudsKey) }
        }
        UserDefaults.standard.set(true, forKey: SeaModel.showWeatherCloudsKey)
        UserDefaults.standard.removeObject(forKey: SeaModel.hiddenCloudsKey)

        let store = Store(url: root.appendingPathComponent("sea.json"))
        let stormy = task("Ship release", due: Date().addingTimeInterval(86_400), pinned: true)
        let extra = task("Spare buoy", pinned: true)
        try store.transact { $0.add(stormy); $0.add(extra) }

        let model = SeaModel(store: store)
        let size = SeaScene.popupSize
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.alphaValue = 0
        let view = SeaView(frame: CGRect(origin: .zero, size: size))
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }
        let ocean = SeaScene(mode: .popup, model: model, size: size)
        view.presentScene(ocean)

        var now: TimeInterval = 1
        func advance(_ frames: Int) { for _ in 0..<frames { now += 1 / 60; ocean.update(now) } }
        func descendants(_ n: SKNode) -> [SKNode] { [n] + n.children.flatMap(descendants) }
        func live(_ id: UUID) -> ThingNode? {
            descendants(ocean).compactMap { $0 as? ThingNode }.first { $0.id == id }
        }
        func sharks() -> [SKNode] {
            descendants(ocean).filter { $0.name == "shark" }
        }
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            let local = ocean.convertPoint(toView: CGPoint(x: x, y: -y))
            let event = NSEvent.mouseEvent(with: type, location: view.convert(local, to: nil), modifierFlags: [], timestamp: now,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            switch type {
            case .leftMouseDown: ocean.mouseDown(with: event)
            case .leftMouseDragged: ocean.mouseDragged(with: event)
            case .mouseMoved: ocean.hoverMoved(event)
            default: ocean.mouseUp(with: event)
            }
        }

        advance(60)
        let stormyNode = live(stormy.id)!
        precondition(!model.isCloudHidden(stormy.id) && stormyNode.cloudWorldRect != nil, "Dated surfaced task must show a weather cloud")

        // 1. Drag weather cloud away horizontally past dismissal threshold.
        let rect1 = stormyNode.cloudWorldRect!
        send(.leftMouseDown, rect1.midX, rect1.midY)
        send(.leftMouseDragged, rect1.midX + 75, rect1.midY - 8); advance(2)
        send(.leftMouseUp, rect1.midX + 75, rect1.midY - 8); advance(45)
        precondition(model.isCloudHidden(stormy.id), "Dragging a cloud away must hide it for that task")
        precondition(stormyNode.cloudWorldRect == nil, "Dismissed weather cloud must disappear from the scene")

        // 2. Restore the cloud: a slightly slanted downward scroll over the cloud must NOT hijack/hide it (still dives),
        // while a dominant horizontal two-finger swipe dismisses it cleanly.
        model.setCloudsHidden(false, for: [stormy.id])
        advance(12)
        let rect2 = stormyNode.cloudWorldRect!
        send(.mouseMoved, rect2.midX, rect2.midY)
        for i in 0..<8 {
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: -24, wheel2: 2, wheel3: 0) {
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : 2)
                if let ev = NSEvent(cgEvent: cg) { ocean.scroll(ev) }
            }
            advance(1)
        }
        advance(8)
        precondition(!model.isCloudHidden(stormy.id) && stormyNode.cloudWorldRect != nil,
                     "Slightly slanted downward scroll over a cloud must not hide it")
        // Reset surface scroll pressure, then swipe horizontally to dismiss the cloud.
        advance(40)
        send(.mouseMoved, rect2.midX, rect2.midY)
        for i in 0..<6 {
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 18, wheel3: 0) {
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : 2)
                if let ev = NSEvent(cgEvent: cg) { ocean.scroll(ev) }
            }
            advance(1)
        }
        advance(45)
        precondition(model.isCloudHidden(stormy.id), "Scrolling horizontally on a cloud must dismiss it")
        precondition(stormyNode.cloudWorldRect == nil, "Scroll-dismissed weather cloud must hide")

        // 3–4. Discard, with and without Reduce Motion: Undo mid-animation cancels and restores cleanly,
        // and a completed discard leaves no buoy, shark or orphaned node behind.
        for quiet in [false, true] {
            ocean.discardReduceMotion = quiet
            func copies() -> Int { descendants(ocean).compactMap { $0 as? ThingNode }.filter { $0.id == extra.id }.count }
            // Let an earlier Undo's re-arrival finish, so the fade below is of a buoy you can actually see.
            for _ in 0..<120 where live(extra.id).map({ $0.isHidden || $0.alpha < 1 }) ?? true { advance(1) }
            precondition(live(extra.id).map { !$0.isHidden && $0.alpha == 1 } == true, "The buoy must be visible before it is discarded")
            model.requestDrift(extra.id)
            advance(2)   // consumes pendingDrift
            precondition(!model.things.contains { $0.id == extra.id } && model.gone.first?.id == extra.id && model.gone.first?.how == .drifted)
            advance(quiet ? 6 : 12)   // mid-approach / mid-fade
            precondition(sharks().count == (quiet ? 0 : 1), quiet ? "Reduce Motion discard must not launch a shark" : "Discard must launch a shark toward the discarded item")
            if quiet { precondition(copies() == 1 && !live(extra.id)!.isHidden && live(extra.id)!.alpha < 1 && live(extra.id)!.alpha > 0, "Reduce Motion discard must fade on the scene clock") }
            model.undo()
            advance(8)
            precondition(model.things.contains { $0.id == extra.id } && model.gone.isEmpty, "Undo mid-animation must restore the discarded item")
            precondition(sharks().isEmpty, "Undo mid-approach must cancel and remove the active shark")
            precondition(copies() == 1 && live(extra.id)!.alpha == 1, "Undo must leave exactly one fully visible buoy")

            model.requestDrift(extra.id)
            advance(2)
            if !quiet {
                precondition(sharks().count == 1, "Second discard must launch a shark")
                advance(30)  // mid-swallow (~0.50s)
            }
            advance(80)  // exit complete (> 1.24s) / fade complete (0.25s)
            precondition(!model.things.contains { $0.id == extra.id } && model.gone.first?.how == .drifted)
            precondition(copies() == 0 && sharks().isEmpty, "Discarded buoy and shark must both clean up after exit (reduceMotion: \(quiet))")
            model.undo()
            advance(8)
            precondition(copies() == 1, "Undo after a finished discard must bring the buoy back once")
        }
        ocean.discardReduceMotion = nil
        print("PASS: weather clouds drag and scroll away cleanly, and discard cleans up with and without Reduce Motion, including mid-animation Undo")
    }

}
