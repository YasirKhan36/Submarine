import AppKit
import SpriteKit

@main struct BuoyChecks {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("submarine-buoys-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try storage(root.appendingPathComponent("storage"))
        try scene(root.appendingPathComponent("scene"))
        try headlamp(root.appendingPathComponent("headlamp-popup"), mode: .popup)
        try headlamp(root.appendingPathComponent("headlamp-chart"), mode: .chart)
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
        let top = task("Map the upper harbor before the ferry departs", due: day.addingTimeInterval(3600), pinned: false)
        let bottom = task("Ask about the breakwater repairs at the west pier", due: day.addingTimeInterval(21 * 3600))
        let unmatched = task("An undated task")
        try store.transact { $0.add(top); $0.add(bottom); $0.add(unmatched) }
        let seaBefore = try Data(contentsOf: store.url)
        try expectChanged { try store.linkBuoys(top: top, bottom: unmatched, now: now, calendar: calendar) }
        try store.linkBuoys(top: top, bottom: bottom, now: now, calendar: calendar)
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
        print("PASS: stack-only writes, recorded calendar, exact live identity, stale-write cancellation, atomic settle/Undo, and lazy pruning")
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
        var deep = task("Haul the tide charts", due: Date() + 3600, pinned: false)
        deep.earlyDays = 0
        for thing in tops + bottoms + [loneA, loneB, deep] { try store.transact { $0.add(thing) } }
        for (top, bottom) in zip(tops, bottoms) { try store.linkBuoys(top: top, bottom: bottom) }

        let model = SeaModel(store: store)
        let viewport = CGRect(x: -5000, y: -5000, width: 360, height: 420)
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
        func click(_ point: CGPoint) { send(.leftMouseDown, at: point); send(.leftMouseUp, at: point) }

        advance(90)
        let hatch = find(SubmarineNode.self, in: ocean) { _ in true }!.hatchWorld
        var titleRects: [CGRect] = []
        for (top, bottom) in zip(tops, bottoms) {
            let upper = buoy(top), lower = buoy(bottom)
            let topTitle = upper.labelWorldRect(), bottomTitle = lower.labelWorldRect()
            precondition(abs(upper.x - lower.x) < 0.1 && upper.y < lower.y - 25)
            precondition(topTitle.maxY < bottomTitle.minY && bottomTitle.maxY + 16 < hatch.y)
            precondition(topTitle.height > 32 && bottomTitle.height > 32)
            titleRects += [topTitle, bottomTitle]
            for (thing, point) in [(top, center(upper)), (bottom, center(lower)),
                                  (top, CGPoint(x: topTitle.midX, y: topTitle.midY)),
                                  (bottom, CGPoint(x: bottomTitle.midX, y: bottomTitle.midY))] {
                click(point)
                precondition(model.selectedID == thing.id, "Wrong buoy selected at \(point)")
            }
        }
        titleRects += [buoy(loneA).labelWorldRect(), buoy(loneB).labelWorldRect()]
        for (index, rect) in titleRects.enumerated() {
            precondition(rect.minX >= 6 && rect.maxX <= 348)
            precondition(!titleRects.dropFirst(index + 1).contains(where: { rect.intersects($0) }))
        }
        precondition(model.buoyStacks.count == 4 && model.things.count == 11)
        if let imagePath = ProcessInfo.processInfo.environment["SUBMARINE_BUOY_TEST_CAPTURE"],
           let image = view.texture(from: ocean)?.cgImage() {
            let bitmap = NSBitmapImageRep(cgImage: image)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: imagePath))
        }
        let font = Art.font(size: ThingNode.labelFontSize(scale: 1))
        let wrapped = BuoyTitle("Read a tide map", width: 50, font: font)
        precondition(wrapped.lines == ["Read a", "tide map"])
        let denseSlot = BuoyLayout.row(wants: Array(repeating: 120, count: 6), left: 8, width: 334, cap: 130, gap: 6)[0]
        let wholeWords = BuoyTitle("Collect reference photographs", width: floor(denseSlot.width - 2), font: font)
        precondition(wholeWords.lines[0] == "Collect" && wholeWords.lines[1] == "reference")
        let clipped = BuoyTitle("Arrange a replacement for the kitchen cabinet hinge with the supplier", width: 50, font: font)
        precondition(clipped.lines.count == 3 && clipped.lines.last!.hasSuffix("…"))
        precondition(!clipped.lines.dropLast().contains { $0.contains("…") })
        print("PASS: 360pt sea rendered four pairs and two singles with distinct handles, separate word-wrapped title hit areas, and hatch clearance")

        // A quick surface drag and a hold that slides away must never join the two tasks.
        let aim = center(buoy(loneB))
        send(.leftMouseDown, at: center(buoy(loneA))); send(.leftMouseDragged, at: aim)
        advance(8); send(.leftMouseUp, at: aim)
        precondition(model.buoyStacks.count == 4)
        advance(55)
        send(.leftMouseDown, at: center(buoy(loneA))); send(.leftMouseDragged, at: center(buoy(loneB)))
        let aim2 = center(buoy(loneB))
        advance(19); send(.leftMouseDragged, at: CGPoint(x: aim2.x + 8, y: aim2.y))
        advance(14); send(.leftMouseUp, at: CGPoint(x: aim2.x + 8, y: aim2.y))
        precondition(model.buoyStacks.count == 4)
        advance(55)
        let hold = center(buoy(loneB))
        send(.leftMouseDown, at: center(buoy(loneA))); send(.leftMouseDragged, at: hold)
        advance(37); send(.leftMouseUp, at: hold)
        precondition(model.buoyStacks.contains { $0.top == loneA.id && $0.bottom == loneB.id })
        advance(70)
        let upper = center(buoy(loneA))
        send(.leftMouseDown, at: upper)
        send(.leftMouseDragged, at: CGPoint(x: upper.x + 24, y: upper.y))
        advance(12); send(.leftMouseUp, at: CGPoint(x: upper.x + 24, y: upper.y))
        precondition(model.buoyStacks.count == 4 && model.things.count == 11)
        advance(75)

        let top = tops[0], bottom = bottoms[0]
        let sky = CGPoint(x: buoy(bottom).x + 20, y: 70)
        send(.leftMouseDown, at: center(buoy(bottom))); send(.leftMouseDragged, at: sky)
        advance(150)
        precondition(abs(buoy(top).x - buoy(bottom).x) < 0.1 && buoy(top).y < buoy(bottom).y)
        try store.transact { $0.update(top.id) { $0.notes = "Written by an external client during the drag" } }
        send(.leftMouseUp, at: sky)
        precondition(try! store.loadFile().gone.isEmpty)
        advance(80)
        send(.leftMouseDown, at: center(buoy(bottom))); send(.leftMouseDragged, at: sky)
        advance(155); send(.leftMouseUp, at: sky)
        precondition(model.things.count == 9 && model.gone.count == 2 && model.lastGone?.stack != nil)
        model.undo()
        precondition(model.things.count == 11 && model.gone.isEmpty && model.buoyStacks.count == 4)
        advance(80)

        let vessel = find(SubmarineNode.self, in: ocean) { _ in true }!
        let drop = CGPoint(x: vessel.x, y: vessel.y)
        send(.leftMouseDown, at: center(buoy(deep))); send(.leftMouseDragged, at: drop)
        advance(12); send(.leftMouseUp, at: CGPoint(x: vessel.x, y: vessel.y))
        precondition(model.things.first(where: { $0.id == deep.id })?.pinned == true)
        advance(210)
        let singleSky = CGPoint(x: buoy(loneA).x, y: 70)
        send(.leftMouseDown, at: center(buoy(loneA))); send(.leftMouseDragged, at: singleSky)
        advance(150); send(.leftMouseUp, at: singleSky)
        precondition(model.gone.map(\.id) == [loneA.id] && model.lastGone?.stack == nil)
        model.undo()
        precondition(model.things.count == 11 && model.gone.isEmpty)
        print("PASS: quick/sliding drags leave singles, hold creates a pair, top peels, bottom moves both, conflicting settle cancels, group Undo, ordinary tow and settle/Undo")
    }

    @MainActor static func headlamp(_ root: URL, mode: SeaScene.Mode) throws {
        let store = Store(url: root.appendingPathComponent("sea.json"))
        var first = task("Check the weather station", due: Date() + 86_400 * 12, pinned: false)
        var second = task("Locate the replacement sensor", due: Date() + 86_400 * 28, pinned: false)
        var creature = task("An underwater idea", due: Date() + 86_400 * 19, pinned: false)
        first.earlyDays = 0; second.earlyDays = 0; creature.earlyDays = 0; creature.kind = .idea
        try store.transact { $0.add(first); $0.add(second); $0.add(creature) }
        let model = SeaModel(store: store)
        let size = CGSize(width: 360, height: 420)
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
        scroll(-90, 5); advance(85)
        verifiesTarget(first)
        let before = ocean.headlampAim.point!
        movePointer(318, 360)
        verifiesTarget(first)
        live(first).vy = 165
        advance(4)
        verifiesTarget(first)
        precondition(abs(ocean.headlampAim.point!.y - before.y) > 0.5)
        scroll(-65, 2); advance(120)
        verifiesTarget(first)
        let ship = descendents(ocean).compactMap { $0 as? SubmarineNode }.first!
        let target = ocean.headlampAim.point!, origin = ship.bowLensWorld
        let expected = atan2(target.y - origin.y, target.x - origin.x)
        let error = ship.beamWorldAngle - expected
        precondition(abs(atan2(sin(error), cos(error))) < 0.35, "Beam failed to turn toward the buoy")

        model.selectedID = second.id
        verifiesTarget(second)
        model.selectedID = creature.id
        precondition(!ocean.headlampAim.followsBuoy)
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
        scroll(90, 24); advance(45)
        if mode == .popup { scroll(90, 5); advance(55) }
        precondition(model.selectedID == first.id && !ocean.headlampAim.followsBuoy)
        print("PASS: \(mode) headlamp follows the live buoy through motion and scrolling, retargets, and returns to pointer aim")
    }

}
