import AppKit
import SpriteKit

// The sea. One scene type, two modes:
//  - .popup: the menu bar panel. A window onto the sky, the surface and the first stretch of water.
//    Everything below is out of sight until you scroll under (the surface pushes back first).
//  - .chart: the full window's Sea tab. The whole depth at once, with a ruler on the right edge.
// Coordinates inside the scene logic are "world" coordinates: x right, y DOWN from the top of the sky.

final class SeaView: SKView {
    private var hoverArea: NSTrackingArea?
    private var occlusionObserver: NSObjectProtocol?
    deinit {
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
    }
    override var isPaused: Bool {
        didSet {
            if isPaused {
                (scene as? SeaScene)?.cancelTransientFeedback()
                (scene as? SeaScene)?.setOutingVisibility(false)
            }
        }
    }
    override var isHidden: Bool {
        didSet {
            if isHidden {
                (scene as? SeaScene)?.cancelTransientFeedback()
                (scene as? SeaScene)?.setOutingVisibility(false)
            }
        }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
            self.occlusionObserver = nil
        }
        if let window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    (self?.scene as? SeaScene)?.syncOutingVisibility()
                }
            }
            (scene as? SeaScene)?.syncOutingVisibility()
        } else {
            (scene as? SeaScene)?.cancelTransientFeedback()
            (scene as? SeaScene)?.setOutingVisibility(false)
        }
    }
    override func scrollWheel(with event: NSEvent) { (scene as? SeaScene)?.scroll(event) }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseMoved(with event: NSEvent) { (scene as? SeaScene)?.hoverMoved(event) }
    override func mouseExited(with event: NSEvent) { (scene as? SeaScene)?.hoverExited() }
}


// A frame-local index. Entries retain the dictionary's iteration order so floating-point
// force accumulation is identical to the original all-pairs pass.
@MainActor private final class SpacingBands {
    private let width: CGFloat = 128
    let nodes: [ThingNode]
    private var buckets: [Int: Set<Int>] = [:]
    private var cells: [Int?]
    private var indices: [UUID: Int] = [:]
    private var unindexed = Set<Int>()
    var maxRadius: CGFloat = 0

    private func cell(_ y: CGFloat) -> Int? {
        guard y.isFinite else { return nil }
        return Int(exactly: floor(y / width))
    }

    init(_ nodes: [ThingNode]) {
        self.nodes = nodes
        cells = Array(repeating: nil, count: nodes.count)
        for (i, node) in nodes.enumerated() {
            indices[node.id] = i
            maxRadius = max(maxRadius, node.r)
            let c = cell(node.y)
            cells[i] = c
            if let c { buckets[c, default: []].insert(i) } else { unindexed.insert(i) }
        }
    }

    func update(_ node: ThingNode) {
        maxRadius = max(maxRadius, node.r)
        guard let i = indices[node.id] else { return }
        let next = cell(node.y), previous = cells[i]
        guard next != previous else { return }
        if let previous { buckets[previous]?.remove(i) } else { unindexed.remove(i) }
        if let next { buckets[next, default: []].insert(i) } else { unindexed.insert(i) }
        cells[i] = next
    }

    func nearby(_ node: ThingNode, bandHeight: CGFloat, scale: CGFloat) -> [ThingNode] {
        // Label repulsion has a vertical band; body repulsion can reach farther.
        let reach = max(bandHeight, node.r + maxRadius + 10 * scale)
        guard reach.isFinite, let lo = cell(node.y - reach), let hi = cell(node.y + reach),
              hi >= lo else { return nodes }
        let (span, overflow) = hi.subtractingReportingOverflow(lo)
        guard !overflow, span < 10_000 else { return nodes }
        var found = unindexed
        for c in lo...hi { if let bucket = buckets[c] { found.formUnion(bucket) } }
        return found.sorted().map { nodes[$0] }
    }
}

@MainActor final class SeaScene: SKScene {
    enum Mode {
        case popup, chart

        var hatchIndex: Int { self == .popup ? 0 : 1 }
    }
    let mode: Mode
    let model: SeaModel

    // MARK: geometry
    private var W: CGFloat { size.width }
    private var H: CGFloat { size.height }
    /// The menu-bar popup's size. The sky keeps its height; the extra room goes to the water.
    static let popupSize = CGSize(width: 400, height: 540)
    private var waterY: CGFloat { mode == .popup ? 210 : 135 }
    private var surfaceLabelDepth: CGFloat = 0
    private var deepTop: CGFloat { waterY + max(mode == .popup ? 110 : 82, surfaceLabelDepth + 56) }
    /// The timed water: from just under the surface down to the thermocline (three months).
    /// Generous vertical depth so days, weeks, and months breathe without compressing together.
    private var timedH: CGFloat { mode == .popup ? popupTimedH : max(760, (H - deepTop) * 1.75) }

    /// How far ahead the popup's resting view reaches before you dive: its zoom. A glance should hold the next few
    /// days, not a few hours or a whole overwhelming week, so it defaults to three. You change it deliberately, by
    /// dragging the depth ruler at the water's right edge (or resetting in Settings); scrolling still dives.
    static let popupReachKey = "popupReachDays"
    static let popupReachDefault: Double = 3
    static let popupReachRange: ClosedRange<Double> = 0.125...90
    static var popupReachDays: Double {
        let saved = UserDefaults.standard.double(forKey: popupReachKey)
        return popupReachRange.contains(saved) ? saved : popupReachDefault
    }
    private static let restingDeepTop: CGFloat = 210 + 110
    private static var restingReachY: CGFloat { popupSize.height - restingDeepTop - 50 }
    /// The timed column (90 days, two-regime log scale) is sized so `days` from now sits just above the popup's
    /// bottom edge at rest, leaving room for its buoy and title.
    static func popupTimedHeight(reach days: Double) -> CGFloat {
        (restingReachY / CGFloat(Sea.depth(days: days))).rounded()
    }
    /// The reach a timed column of this height gives, for dragging the ruler.
    static func popupReach(timedHeight: CGFloat) -> Double {
        let reach = Sea.days(depth: Double(restingReachY / max(1, timedHeight)))
        return min(max(reach, popupReachRange.lowerBound), popupReachRange.upperBound)
    }
    /// Let go within a few points of a tick and the reach settles on it exactly.
    static func snappedReach(_ reach: Double) -> Double {
        let column = popupTimedHeight(reach: reach)
        let near = DepthRuler.ticks.map(\.days).min { abs(Sea.depth(days: $0) - Sea.depth(days: reach)) < abs(Sea.depth(days: $1) - Sea.depth(days: reach)) }!
        return abs(CGFloat(Sea.depth(days: near) - Sea.depth(days: reach))) * column < 7 ? near : reach
    }
    private var popupTimedH = SeaScene.popupTimedHeight(reach: SeaScene.popupReachDays)
    private let ruler = DepthRuler()
    /// While the ruler is held: the depth (0...1 of the timed column) under the finger, which follows it.
    private var rulerGrab: Double?
    private var reachOverride: Double?
    private var rulerReveal: CGFloat = 0
    private var rulerX: CGFloat { W - 9 }

    private func rulerGrabStart(_ wp: CGPoint) -> Bool {
        guard mode == .popup, abs(wp.x - rulerX) < 11, wp.y > deepTop - 6, wp.y < thermoY + 8 else { return false }
        let knobY = deepY(days: reachOverride ?? Self.popupReachDays)
        let onKnob = abs(wp.y - knobY) < 14
        // A floater wandering under the line is still a floater: only the knob outranks it.
        guard onKnob || itemHit(at: wp) == nil else { return false }
        // The knob, or anywhere on the line: that point is then pulled along with the pointer.
        let y = onKnob ? knobY : wp.y
        rulerGrab = max(0.03, fathom(atDeepY: y))
        reachOverride = Self.popupReachDays
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        return true
    }

    private func rulerDragged(_ wp: CGPoint) {
        guard let held = rulerGrab else { return }
        let column = max(40, (wp.y - deepTop) / CGFloat(held))
        let reach = Self.popupReach(timedHeight: column)
        if let old = reachOverride {
            if (old < 1) != (reach < 1) {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                oneDayPulse = 1
            } else if DepthRuler.ticks.contains(where: { (old < $0.days) != (reach < $0.days) }) {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)   // a click past each tick
            }
        }
        reachOverride = reach
    }

    private func rulerReleased() {
        guard rulerGrab != nil, let reach = reachOverride else { return }
        rulerGrab = nil
        let settled = Self.snappedReach(reach)
        UserDefaults.standard.set(settled, forKey: Self.popupReachKey)
        reachOverride = nil
        needsDeepRebuild = true
    }

    private func updateRuler(dt: TimeInterval) {
        guard mode == .popup else { ruler.isHidden = true; return }
        let near = hoverWorld.map { abs($0.x - rulerX) < 28 && $0.y > deepTop - 10 } ?? false
        let want: CGFloat = rulerGrab != nil || near ? 1 : 0
        rulerReveal += (want - rulerReveal) * min(1, CGFloat(dt) * 9)
        ruler.layout(x: rulerX, y: { self.deepY(days: $0) }, reach: reachOverride ?? Self.popupReachDays,
                     reveal: rulerReveal, dragging: rulerGrab != nil)
    }
    /// Where the water stops keeping time. Below it is the Still Deep.
    var thermoY: CGFloat { deepTop + timedH }
    /// The Still Deep grows with what rests in it, so a year (or ten) of ideas never piles up.
    private(set) var stillH: CGFloat = 960
    private var bottomY: CGFloat { thermoY + stillH + (mode == .popup ? 90 : 60) }
    /// While something is being dragged under: the fathom it would land at (0...1 timed water, 1...2 Still Deep).
    /// For the submarine's depth dial; nothing is written in the water.
    private(set) var dragFathom: Double?
    private var needsDeepRebuild = false

    // MARK: the tip bottle
    /// A one-time tip floats on the water as a message in a bottle, in the widest gap between surface buoys.
    private let bottle = SKSpriteNode(texture: Art.bottle)
    private var bottleX: CGFloat = -1, bottleBob: CGFloat = 0, bottleBobV: CGFloat = 0, bottleWiggle: CGFloat = 0
    private var nextBottleNudge: TimeInterval = 3
    private var bottleShowing: Bool { bottle.alpha > 0.5 }
    /// The bottle can be picked up and thrown to the birds, just like a finished task.
    private struct BottleGrab { let start: CGPoint; let offset: CGVector; var moved = false }
    private var bottleGrab: BottleGrab?
    private struct CloudGrab { let id: UUID; let members: [UUID]; let start: CGPoint; let offset: CGVector; var moved = false }
    private var cloudGrab: CloudGrab?
    private var cloudOffsets: [UUID: CGPoint] = [:]
    private var cloudDismissing: [UUID: (vel: CGVector, alpha: CGFloat)] = [:]
    private var lastCloudScrollAt: [UUID: TimeInterval] = [:]
    private var activeCloudScroll: (id: UUID, members: [UUID], until: TimeInterval)?
    private let bottlePerch = BottlePerch()
    private let bottleBird = Bird()
    private var bottleThrown = false
    private var thrownTip: Tip?
    /// The full window glides to an item that was double-clicked in the popup.
    private var revealing: (id: UUID, until: TimeInterval)?
    /// Last time someone touched the sea. A calm sea draws at 30fps; anything moving or touched gets 60.
    private var lastActive: TimeInterval = 0
    private var mindsY: CGFloat { waterY + max(mode == .popup ? 72 : 56, surfaceLabelDepth + 26) }
    private var skyLimit: CGFloat { mode == .popup ? 118 : 78 }
    /// Calling the bird takes crossing `skyLimit`; sending it away takes dropping clearly back below it. The gap keeps a
    /// shaky hand, or the rattle the bird itself causes, from flickering it back and forth.
    private let skyBand: CGFloat = 24
    private var taskInSky = false, bottleInSky = false
    private func inSky(_ y: CGFloat, was: Bool) -> Bool { was ? y < skyLimit + skyBand : y < skyLimit }
    private var dragTop: CGFloat { mode == .popup ? camY + 64 : camY + 44 }
    private var detachLift: CGFloat { mode == .popup ? 74 : 52 }
    private var cloudOffset: CGFloat { mode == .popup ? 86 : 58 }
    private var rightInset: CGFloat { mode == .chart ? 20 : 14 }
    private var leftBound: CGFloat { mode == .chart ? 20 : 12 }
    private var rightBound: CGFloat { W - rightInset - 4 }
    private var usableWidth: CGFloat { max(60, rightBound - leftBound) }
    private var scaleK: CGFloat { mode == .popup ? 1 : 0.7 }
    private let dockHeight: CGFloat = 0
    private let sub = SubmarineNode()
    private var subHomed = false
    private var subY: CGFloat { waterY + max(mode == .popup ? 158 : 120, surfaceLabelDepth + 48) }
    private var dockX: CGFloat { (leftBound + rightBound) / 2 }
    private var isSceneVisible: Bool {
        guard let v = view, let window = v.window else { return false }
        let unoccluded = window.screen == nil || window.occlusionState.contains(.visible)
        return !v.isPaused && !v.isHidden && window.isVisible && unoccluded
    }

    init(mode: Mode, model: SeaModel, size: CGSize) {
        self.mode = mode
        self.model = model
        super.init(size: size)
        anchorPoint = CGPoint(x: 0, y: 1)
        scaleMode = mode == .popup ? .fill : .resizeFill
        backgroundColor = NSColor(red: 0.02, green: 0.05, blue: 0.09, alpha: 1)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: nodes
    private let shakeNode = SKNode()
    private let world = SKNode()
    private let backdrop = SKNode()
    private let farScenery = SKNode()
    private let midScenery = SKNode()
    private let raysLayer = SKNode()
    private let causticsLayer = SKNode()
    private let thingLayer = SKNode()
    private let cloudLayer = SKNode()
    private let fxLayer = SKNode()
    private let overlay = SKNode()
    private let waterSurface = WaterSurface()
    private let thermoclineBand = ThermoclineBand()
    private let oneDayLine = SKSpriteNode(texture: SeaScene.oneDayLineTexture)
    private let oneDayCaption = SKSpriteNode()
    private var oneDayPulse: CGFloat = 0
    private var wasViewBelowOneDay: Bool?
    private var lastThermoHaptic: TimeInterval = -99
    private let sonarFX = SonarFX()
    private let planktonWake = PlanktonWake()
    private let backWaveA = SKSpriteNode(texture: Art.backSwellTile)
    private let backWaveB = SKSpriteNode(texture: Art.backSwellTile)
    private let causticA = SKSpriteNode(texture: Art.causticsTile)
    private let causticB = SKSpriteNode(texture: Art.causticsTile)
    private struct DraftSlotKey: Equatable { let id: UUID; let kind: Kind; let up: Bool; let fathomBucket: Int }
    private var smoothedStorm: CGFloat = 0
    private var hoverViewPoint: CGPoint?
    private var prevHoverWorld: CGPoint?
    private var prevDragWorld: CGPoint?
    private var lastClick: (id: UUID, time: TimeInterval)?
    private var wasViewBelowThermocline: Bool?
    private var wasDragBelowThermocline: Bool?
    private var lastSonarSeq: Int = 0
    private var cachedSonarQuery: String = ""
    private var cachedSonarThings: [Thing] = []
    private var cachedSonarDescriptions: [UUID: String] = [:]
    private var cachedSonarMatches: Set<UUID> = []
    private var lastLayoutPreviewDays: Double = 0
    private var lastLayoutDraftKey: DraftSlotKey?
    private var captureHere: Bool { model.isCapturing(in: mode) }
    private var lastLayoutDraftTitle: String?
    private var lastPublishedHatch = CGPoint(x: -999, y: -999)
    private var foamGlints: [(node: SKSpriteNode, xFrac: CGFloat, phase: Double, baseAlpha: CGFloat)] = []
    private var raySprites: [(node: SKSpriteNode, baseAlpha: CGFloat, phase: Double, baseX: CGFloat)] = []
    private var ambientClouds: [(node: SKSpriteNode, speed: CGFloat, baseY: CGFloat)] = []
    private var stars: [(node: SKSpriteNode, phase: Double)] = []
    /// Sky things that react to the pointer: a startled gull climbs and hurries off, a poked cloud puffs and drifts
    /// away, a tapped moon or sun wobbles and flares (and at night the stars twinkle with it).
    private var gullFX: [(lift: CGFloat, liftV: CGFloat, hurry: CGFloat)] = []
    private var cloudPush: [CGFloat] = []
    private var celDiscNode: SKSpriteNode?, celHaloNode: SKSpriteNode?, celHaloBase: CGFloat = 0
    private var starFlare: CGFloat = 0
    private var twinklePhase: Double = 0   // accumulated, so a faster twinkle never jumps the phase
    private var ventPlumes: [(node: SKSpriteNode, phase: Double, baseAlpha: CGFloat)] = []
    private let skyGlow = SKSpriteNode()
    private var gulls: [(node: SKSpriteNode, wingL: SKSpriteNode, wingR: SKSpriteNode, x: CGFloat, y: CGFloat, speed: CGFloat, flapSpeed: Double, phase: Double)] = []
    private var nodes: [UUID: ThingNode] = [:]
    private var ghost: ThingNode?
    private let bird = Bird()
    private var carries: [(bird: Bird, lead: ThingNode, lower: ThingNode?)] = []
    private var sharks: [Shark] = []
    /// A discard with Reduce Motion on: no shark, just a short fade on the scene clock, so Undo can cancel it.
    private var quietDrifts: [(node: ThingNode, start: TimeInterval, alpha: CGFloat, cloudAlpha: CGFloat)] = []
    /// Tests pin this to exercise both discard paths; nil follows the system setting.
    var discardReduceMotion: Bool?
    /// Steel cradles, keyed by the lower buoy. They stand up under a held buoy before it's dropped, and fold away
    /// when a pair comes apart.
    private var rigs: [UUID: StackRig] = [:]
    /// A buoy falling into its cradle, keyed by the upper buoy: offset from its seat (world, y down) and fall speed.
    private struct StackCatch { var offset: CGPoint; var v: CGFloat; var bounces: Int }
    private var catches: [UUID: StackCatch] = [:]
    /// Where a released buoy was when its stack was saved; turned into a catch once the pair is laid out.
    private var pendingCatch: [UUID: (from: CGPoint, vy: CGFloat, at: TimeInterval)] = [:]
    private var riders: Set<UUID> = []
    /// Hairline leaders from a buoy down to a label that had to step below its neighbours', keyed by the buoy.
    private var leaders: [UUID: SKSpriteNode] = [:]
    private let stackCaption = SKSpriteNode()
    private var stackCaptionText = ""
    private var stackCandidateID: UUID?
    /// Last frame's drop target, so the held buoy can rise and hover over a cradle that can take it.
    private var hoverCandidate: (target: UUID, ok: Bool)?
    private var seenArrivals: Set<UUID> = []
    private var hoveredID: UUID?
    private var labelWidthCache: [String: CGFloat] = [:]
    private var lastTime: TimeInterval = 0
    private var clock: TimeInterval = 0
    private var shakeAmount: CGFloat = 0

    // Performance caches
    private var currentMood = SkyMood.forDate(Date())
    private var lastMoodCheck: TimeInterval = -999
    private var cachedLayout = Layout()
    private var lastLayoutThings: [Thing] = []
    private var lastLayoutStacks: [BuoyStack] = []
    private var lastLayoutDeadlines: [UUID: DeadlineMeta] = [:]
    private var lastLayoutDraftMeta: DeadlineMeta?
    private var lastLayoutSize: CGSize = .zero
    private var lastLayoutClock: TimeInterval = -999
    private var lastSubLabelRefresh: TimeInterval = -999

    override func didMove(to view: SKView) {
        guard shakeNode.parent == nil else { return }
        addChild(shakeNode)
        shakeNode.addChild(world)
        world.addChild(backdrop); backdrop.zPosition = 0
        world.addChild(farScenery); farScenery.zPosition = -5
        world.addChild(midScenery); midScenery.zPosition = -4.2
        world.addChild(raysLayer); raysLayer.zPosition = -3.5
        world.addChild(causticsLayer); causticsLayer.zPosition = -3.0

        // Seamless GPU-warped 1D spring water surface + subtle back swell (zero SKShapeNode path rebuilds!)
        for bw in [backWaveA, backWaveB] {
            bw.anchorPoint = CGPoint(x: 0, y: 0.5)
            bw.zPosition = 1.2
            bw.alpha = 0.28
            world.addChild(bw)
        }
        waterSurface.attach(to: world)

        // Purely visual Thermocline shimmer current (sits behind items at thermoY; zero text or lines)
        thermoclineBand.zPosition = -3.8
        world.addChild(thermoclineBand)

        // Subtle 1-day horizon hairline marking the transition between hourly and multi-day scale
        oneDayLine.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        oneDayLine.zPosition = -2.8
        oneDayLine.alpha = 0
        world.addChild(oneDayLine)
        let oneDayArt = StackRigArt.caption("1 day", warn: false, size: 8.5)
        oneDayCaption.texture = oneDayArt
        oneDayCaption.size = CGSize(width: oneDayArt.size().width / 3, height: oneDayArt.size().height / 3)
        oneDayCaption.anchorPoint = CGPoint(x: 0, y: 0.5)
        oneDayCaption.zPosition = -2.7
        oneDayCaption.alpha = 0
        world.addChild(oneDayCaption)

        for layer in [cloudLayer, thingLayer, fxLayer] { world.addChild(layer) }
        cloudLayer.zPosition = 4; thingLayer.zPosition = 5; fxLayer.zPosition = 7
        sonarFX.zPosition = 6.6; world.addChild(sonarFX)
        planktonWake.zPosition = 6.7; world.addChild(planktonWake)
        lastSonarSeq = model.sonarPingSeq
        world.addChild(bird.node); bird.node.zPosition = 8
        world.addChild(ruler); ruler.zPosition = 4.8
        stackCaption.zPosition = 7.5; stackCaption.alpha = 0; stackCaption.isHidden = true
        world.addChild(stackCaption)
        world.addChild(bottleBird.node); bottleBird.node.zPosition = 8
        // Place submarine behind thingLayer (5) so diving never covers foreground buoys, creatures, or labels.
        world.addChild(sub); sub.zPosition = 4.5; sub.setScale(mode == .popup ? 1 : 0.85)
        world.addChild(bottle); bottle.zPosition = 5.4; bottle.alpha = 0; bottle.size = CGSize(width: 34, height: 16); bottlePerch.sprite = bottle
        if W > 60 {
            sub.home(x: dockX, y: subY)
            subHomed = true
        }
        publishHatch()
        addChild(overlay); overlay.zPosition = 20

        currentMood = SkyMood.forDate(Date())
        lastMoodCheck = 0
        buildBackdrop()
        buildOverlay()
        updateSurface(force: true)
    }

    override func willMove(from view: SKView) {
        setOutingVisibility(false)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard shakeNode.parent != nil, mode == .chart else { return }
        if !subHomed && W > 60 {
            sub.home(x: dockX, y: subY)
            subHomed = true
        }
        lastLayoutSize = .zero
        buildBackdrop()
        buildOverlay()
        updateSurface(force: true)
        publishHatch()
    }

    // MARK: backdrop

    private func buildBackdrop() {
        backdrop.removeAllChildren()
        farScenery.removeAllChildren()
        midScenery.removeAllChildren()
        raysLayer.removeAllChildren()
        causticsLayer.removeAllChildren()
        for f in foamGlints { f.node.removeFromParent() }
        foamGlints.removeAll()
        raySprites.removeAll()
        ambientClouds.removeAll()
        stars.removeAll()
        ventPlumes.removeAll()
        gulls.removeAll()
        gullFX.removeAll()
        cloudPush.removeAll()

        let mood = currentMood

        // 1. Dithered time-of-day sky (extends slightly below waterY so scroll-press bow reveals sky cleanly)
        let skyTex = Art.ditheredLinear([mood.zenith, mood.mid, mood.horizon], [0, 0.56, 1], height: 256)
        let sky = SKSpriteNode(texture: skyTex)
        sky.anchorPoint = CGPoint(x: 0, y: 1)
        sky.size = CGSize(width: max(40, W + 40), height: max(40, waterY + 120))
        sky.position = CGPoint(x: -20, y: 80)
        sky.zPosition = -10
        backdrop.addChild(sky)

        // 2. Subtle high stars (dusk & night only)
        if mood.starAlpha > 0.01 {
            let starPositions: [(CGFloat, CGFloat, CGFloat)] = [
                (0.11, 0.16, 1.8), (0.24, 0.28, 1.3), (0.37, 0.14, 2.0), (0.49, 0.24, 1.4),
                (0.62, 0.15, 1.7), (0.88, 0.22, 1.5), (0.18, 0.42, 1.2), (0.69, 0.36, 1.3),
                (0.92, 0.38, 1.6), (0.31, 0.38, 1.1)
            ]
            for (idx, sp) in starPositions.enumerated() {
                let s = SKSpriteNode(texture: Art.softSpec)
                s.size = CGSize(width: sp.2 * 2.4, height: sp.2 * 2.4)
                s.position = CGPoint(x: W * sp.0, y: -(waterY * sp.1))
                s.color = NSColor(red: 0.96, green: 0.97, blue: 1, alpha: 1)
                s.colorBlendFactor = 1
                s.blendMode = .add
                s.alpha = mood.starAlpha
                s.zPosition = -9.5
                backdrop.addChild(s)
                stars.append((s, Double(idx) * 1.37))
            }
        }

        // 3. Upper-right celestial body (Sun in day/dawn/golden, Crescent Moon in dusk/night)
        let celPos = CGPoint(x: W * 0.78, y: -(mode == .popup ? 52 : 46))
        let haloSize: CGFloat = mode == .popup ? 168 : 112
        let celestialHalo = SKSpriteNode(texture: Art.softGlow)
        celestialHalo.size = CGSize(width: haloSize, height: haloSize)
        celestialHalo.position = celPos
        celestialHalo.color = mood.haloColor
        celestialHalo.colorBlendFactor = 1
        celestialHalo.blendMode = .add
        celestialHalo.alpha = mood.isNight ? 0.35 : 0.65
        celestialHalo.zPosition = -9.1
        backdrop.addChild(celestialHalo)
        celHaloNode = celestialHalo; celHaloBase = celestialHalo.alpha

        let celDiscSize: CGFloat = mode == .popup ? 32 : 21
        let celDisc = SKSpriteNode(texture: mood.isNight ? Art.crescentMoon : Art.sunDisc)
        celDisc.size = CGSize(width: celDiscSize, height: celDiscSize)
        celDisc.position = celPos
        celDisc.color = mood.celestialColor
        celDisc.colorBlendFactor = 0.45
        celDisc.zPosition = -9.0
        backdrop.addChild(celDisc)
        celDiscNode = celDisc

        // 4. Soft distant horizon cloud wisps (low-contrast atmospheric framing)
        let cloudDefs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = mode == .popup
            ? [(0.22, 0.34, 96, 2.2), (0.68, 0.56, 118, 1.4), (0.08, 0.68, 84, 1.8)]
            : [(0.16, 0.32, 112, 2.0), (0.52, 0.46, 134, 1.3), (0.86, 0.36, 98, 1.7)]
        for (idx, c) in cloudDefs.enumerated() {
            let cs = SKSpriteNode(texture: idx % 2 == 0 ? Art.ambientCloudA : Art.ambientCloudB)
            cs.size = CGSize(width: c.2, height: c.2 * 0.34)
            let cy = waterY * c.1
            cs.position = CGPoint(x: W * c.0, y: -cy)
            cs.color = mood.ambientCloudColor
            cs.colorBlendFactor = 1
            cs.alpha = mood.ambientCloudAlpha
            cs.zPosition = -8.5
            backdrop.addChild(cs)
            ambientClouds.append((cs, c.3, cy))
            cloudPush.append(0)
        }

        // 5. Distant gull silhouettes (articulated wing sprites, 2 depth scales — zero per-frame SKShapeNode rebuilds)
        let gullSpecs: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
            (0.14, 0.22, 1.0, 9.5, 4.4),
            (0.24, 0.31, 0.78, 7.2, 5.1),
            (0.56, 0.17, 0.64, 5.8, 4.7)
        ]
        for (i, g) in gullSpecs.enumerated() {
            let root = SKSpriteNode()
            let wingL = SKSpriteNode(texture: Art.distantGullWing)
            let wingR = SKSpriteNode(texture: Art.distantGullWing)
            wingL.anchorPoint = CGPoint(x: 1, y: 0.5)
            wingR.anchorPoint = CGPoint(x: 1, y: 0.5)
            wingR.xScale = -1
            let ws = CGSize(width: 7.5 * g.2, height: 4.5 * g.2)
            wingL.size = ws; wingR.size = ws
            for w in [wingL, wingR] {
                w.color = mood.gullTint
                w.colorBlendFactor = 1
                root.addChild(w)
            }
            let gy = mode == .popup ? waterY * g.1 : waterY * (g.1 * 0.85 + 0.08)
            let gx = W * g.0
            root.position = CGPoint(x: gx, y: -gy)
            root.zPosition = -8.0
            backdrop.addChild(root)
            gulls.append((root, wingL, wingR, gx, gy, g.3, g.4, Double(i) * 1.9))
            gullFX.append((0, 0, 0))
        }

        // 6. Sky settle glow wash
        skyGlow.color = NSColor(red: 1, green: 0.95, blue: 0.82, alpha: 1)
        skyGlow.anchorPoint = CGPoint(x: 0, y: 1)
        skyGlow.size = CGSize(width: max(1, W), height: max(40, waterY + 60))
        skyGlow.position = CGPoint(x: 0, y: 60)
        skyGlow.alpha = 0
        skyGlow.zPosition = -7.0
        backdrop.addChild(skyGlow)

        // 7. Ordered-dithered multi-zone ocean column aligned cleanly to `thermoY`
        let waterStartOffset: CGFloat = 34
        let topWater = mood.waterTopTint
        let seaTop = waterY + waterStartOffset
        let seaSpan = max(120, bottomY - seaTop + 100)
        let thermoFraction = min(0.94, max(0.12, (thermoY - seaTop) / seaSpan))
        let seaTex = Art.oceanColumnTexture(topWater: topWater, thermoFraction: thermoFraction, height: seaSpan > 2400 ? 1024 : 512)
        let sea = SKSpriteNode(texture: seaTex)
        sea.name = "oceanColumn"
        sea.anchorPoint = CGPoint(x: 0, y: 1)
        sea.size = CGSize(width: max(40, W + 40), height: seaSpan)
        sea.position = CGPoint(x: -20, y: -seaTop)
        sea.zPosition = -6.0
        backdrop.addChild(sea)

        // 8. Back swell strip, GPU-warped 1D spring water surface & Thermocline shimmer band
        let tileW: CGFloat = 240
        for (idx, bw) in [backWaveA, backWaveB].enumerated() {
            bw.size = CGSize(width: max(W + tileW, tileW * 2), height: 22)
            bw.color = topWater.blended(withFraction: 0.20, of: NSColor(red: 0.06, green: 0.26, blue: 0.44, alpha: 1)) ?? topWater
            bw.colorBlendFactor = 1
            bw.position = CGPoint(x: CGFloat(idx) * bw.size.width - 20, y: -(waterY + 2))
        }
        waterSurface.configure(width: W, waterY: waterY, topWater: topWater, isChart: mode == .chart)
        thermoclineBand.configure(width: W, thermoY: thermoY)

        // 9. Surface foam caps & celestial surface sparkles (riding waveY along the horizon)
        let sparkleFracs: [(CGFloat, CGFloat)] = [
            (0.14, 0.42), (0.31, 0.35), (0.50, 0.45),
            (0.68, 0.62), (0.75, 0.82), (0.81, 0.78), (0.89, 0.55)
        ]
        for (i, sf) in sparkleFracs.enumerated() {
            let isGlint = sf.0 >= 0.64
            let sp = SKSpriteNode(texture: isGlint ? Art.surfaceGlint : Art.foamWisp)
            let w: CGFloat = isGlint ? (mode == .popup ? 18 : 15) : (mode == .popup ? 22 : 18)
            sp.size = CGSize(width: w, height: isGlint ? 5 : 3.5)
            sp.color = isGlint ? mood.sparkleColor : NSColor(red: 0.94, green: 0.98, blue: 1, alpha: 1)
            sp.colorBlendFactor = 1
            sp.blendMode = isGlint ? .add : .alpha
            sp.zPosition = 6.1
            sp.alpha = sf.1
            world.addChild(sp)
            foamGlints.append((sp, sf.0, Double(i) * 1.15, sf.1))
        }

        // 10. Volumetric crepuscular light shafts angled consistently from upper-right celestial key light
        let rayDefs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = mode == .popup
            ? [(0.24, 66, 330, 0.62), (0.52, 82, 400, 0.82), (0.76, 102, 440, 0.92), (0.91, 62, 310, 0.56)]
            : [(0.20, 74, H * 0.44, 0.58), (0.46, 92, H * 0.52, 0.78), (0.72, 114, H * 0.56, 0.90), (0.88, 68, H * 0.42, 0.54)]
        for (idx, rd) in rayDefs.enumerated() {
            let ray = SKSpriteNode(texture: Art.lightShaft)
            ray.anchorPoint = CGPoint(x: 0.5, y: 1.0)
            ray.size = CGSize(width: max(1, rd.1), height: max(1, rd.2))
            let bx = W * rd.0
            ray.position = CGPoint(x: bx, y: -(waterY + 5))
            ray.zRotation = -0.22 // upper-right -> lower-left, matching the sun/moon
            ray.color = mood.rayColor
            ray.colorBlendFactor = 1
            ray.blendMode = .add
            let ba = mood.rayAlpha * rd.3
            ray.alpha = ba
            raysLayer.addChild(ray)
            raySprites.append((ray, ba, Double(idx) * 1.65, bx))
        }

        // 11. Subtle subsurface water caustics band right under the surface
        let causticH: CGFloat = mode == .popup ? 68 : 48
        for (idx, c) in [causticA, causticB].enumerated() {
            c.anchorPoint = CGPoint(x: 0, y: 1)
            c.size = CGSize(width: max(40, W + 160), height: causticH)
            c.position = CGPoint(x: idx == 0 ? -20 : -90, y: -(waterY + 4))
            c.color = mood.rayColor
            c.colorBlendFactor = 1
            c.blendMode = .add
            c.alpha = mood.isNight ? 0.045 : 0.085
            causticsLayer.addChild(c)
        }

        // 12. Quiet open abyssal trench bed & subtle hydrothermal shimmer (no Krillion rock walls, kelp, wreck, or anglerfish)
        buildDeepScenery()

        // 13. Fine-grained marine snow drifting gently in Twilight/Midnight/Still Deep (restrained & atmospheric)
        let snowTop = mode == .popup ? (waterY + 210) : deepY(days: 7)
        let snowSpan = max(100, bottomY - snowTop)
        let snow = SKEmitterNode()
        snow.particleTexture = Art.softSpec
        snow.particleBirthRate = mode == .popup ? 2.0 : 1.6
        snow.particleLifetime = 26
        snow.particleLifetimeRange = 10
        snow.particlePositionRange = CGVector(dx: W, dy: snowSpan)
        snow.position = CGPoint(x: W / 2, y: -(snowTop + snowSpan / 2))
        snow.emissionAngle = -.pi / 2
        snow.emissionAngleRange = 0.25
        snow.particleSpeed = 4.2
        snow.particleSpeedRange = 2.4
        snow.particleScale = 0.22
        snow.particleScaleRange = 0.14
        snow.particleAlphaSequence = SKKeyframeSequence(keyframeValues: [0.0, 0.18, 0.18, 0.0], times: [0.0, 0.18, 0.82, 1.0])
        snow.particleColor = NSColor(red: 0.78, green: 0.91, blue: 1, alpha: 1)
        snow.particleColorBlendFactor = 1
        snow.zPosition = -2.0
        snow.advanceSimulationTime(26)
        backdrop.addChild(snow)
    }

    private func buildDeepScenery() {
        let isPop = mode == .popup
        let maxScroll = max(0, bottomY - H)
        // farScenery moves by world.y (+camY) and farScenery.y (-camY * 0.13) = +0.87 * camY,
        // so placing floorY at bottomY - maxScroll * 0.13 lands the trench floor cleanly at the viewport bottom when scrolled to maxScroll!
        let floorY = bottomY - maxScroll * 0.13
        let floor = SKSpriteNode(texture: Art.seafloor)
        floor.name = "seafloor"
        floor.anchorPoint = CGPoint(x: 0, y: 0)
        floor.size = CGSize(width: max(40, W + 40), height: isPop ? 84 : 68)
        floor.position = CGPoint(x: -20, y: -floorY - 6)
        floor.color = NSColor(red: 0.005, green: 0.015, blue: 0.042, alpha: 1)
        floor.colorBlendFactor = 1
        floor.alpha = 0.94
        farScenery.addChild(floor)

        // Subtle warm hydrothermal mineral shimmer rising far down on the Still Deep trench floor
        let ventFracs: [(CGFloat, CGFloat, Double)] = [(0.24, 0.13, 0.0), (0.76, 0.11, 2.3)]
        for (xFrac, baseA, ph) in ventFracs {
            let plume = SKSpriteNode(texture: Art.hydrothermalPlume)
            plume.anchorPoint = CGPoint(x: 0.5, y: 0.0)
            plume.size = CGSize(width: isPop ? 76 : 96, height: isPop ? 116 : 132)
            plume.position = CGPoint(x: W * xFrac, y: -(floorY - 14))
            plume.color = NSColor(red: 0.92, green: 0.54, blue: 0.28, alpha: 1)
            plume.colorBlendFactor = 1
            plume.blendMode = .add
            plume.alpha = baseA
            farScenery.addChild(plume)
            ventPlumes.append((plume, ph, baseA))
        }
    }

    private func buildOverlay() {
        overlay.removeAllChildren()
        // No zone names in the water: depth reads from the light, the thermocline and the sub's dial. The popup's one
        // concession is the faint depth ruler on its right edge (`DepthRuler`), which is also its zoom control.
    }

    // MARK: placement (X -> Y)

    private func deepY(fathom f: Double) -> CGFloat {
        f <= 1 ? deepTop + CGFloat(max(0, f)) * timedH : thermoY + CGFloat(min(2, f) - 1) * stillH
    }
    private func fathom(atDeepY y: CGFloat) -> Double {
        y <= thermoY ? Double(max(0, (y - deepTop) / timedH)) : 1 + min(1, Double((y - thermoY) / stillH))
    }
    private func deepY(days: Double) -> CGFloat { deepY(fathom: Sea.depth(days: days)) }
    private func stillHeight(for count: Int) -> CGFloat {
        let base: CGFloat = mode == .popup ? 960 : 760, per: CGFloat = mode == .popup ? 64 : 52
        return max(base, (CGFloat(count) * per / 100).rounded(.up) * 100)
    }

    private static let oneDayLineTexture: SKTexture = Art.image(CGSize(width: 256, height: 3), scale: 2) { ctx, s in
        let colors = [
            NSColor(red: 0.70, green: 0.90, blue: 0.92, alpha: 0).cgColor,
            NSColor(red: 0.70, green: 0.90, blue: 0.92, alpha: 0.85).cgColor,
            NSColor(red: 0.70, green: 0.90, blue: 0.92, alpha: 0.85).cgColor,
            NSColor(red: 0.70, green: 0.90, blue: 0.92, alpha: 0).cgColor,
        ] as CFArray
        let locs: [CGFloat] = [0, 0.14, 0.86, 1]
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locs) {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 1, width: s.width, height: 1))
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 1.5), end: CGPoint(x: s.width, y: 1.5), options: [])
            ctx.restoreGState()
        }
    }

    private func updateOneDayHorizon(dt: TimeInterval) {
        if oneDayPulse > 0.005 {
            oneDayPulse *= CGFloat(pow(0.03, dt))
        } else {
            oneDayPulse = 0
        }
        let y = deepY(days: 1)
        let room = y - deepTop
        guard room >= 22 else {
            oneDayLine.alpha = 0
            oneDayCaption.alpha = 0
            return
        }
        let activeReach = mode == .popup ? (reachOverride ?? Self.popupReachDays) : 7.0
        let inHours = mode == .popup && activeReach <= 1.25
        let zoomBlend: CGFloat = mode == .popup
            ? CGFloat(min(1, max(0, (3.0 - activeReach) / 2.2)))
            : 0.35
        let spanW = max(40, rightBound - leftBound - (mode == .popup ? 14 : 0))
        oneDayLine.size = CGSize(width: spanW, height: 1.5)
        oneDayLine.position = CGPoint(x: leftBound + spanW / 2, y: -y)
        oneDayLine.alpha = min(0.55, (inHours ? 0.24 : 0.10 + 0.10 * zoomBlend) + 0.24 * oneDayPulse)
        oneDayCaption.position = CGPoint(x: leftBound + 6, y: -(y - 7))
        oneDayCaption.alpha = min(0.65, (inHours ? 0.36 : 0.14 + 0.16 * zoomBlend) + 0.26 * oneDayPulse)
    }

    private func checkDepthCrossings(scrolling: Bool) {
        let midY = camY + H * 0.52
        // Thermocline crossing into Still Deep: fire synchronously during fast trackpad scrolls as well as in update().
        let viewBelowThermo = midY > thermoY
        if let prev = wasViewBelowThermocline, prev != viewBelowThermo,
           (scrolling || abs(camV) > 2 || camAnim != nil || clock - lastWheel < 0.6) {
            if clock - lastThermoHaptic > 0.14 {
                lastThermoHaptic = clock
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                if viewBelowThermo && (scrolling || abs(camV) > 360) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                    }
                }
            }
            thermoclineBand.pulse()
        }
        wasViewBelowThermocline = viewBelowThermo

        // Subtle 1-day horizon crossing detent when exploring the hourly scale
        let oneDayY = deepY(days: 1)
        let viewBelowOneDay = midY > oneDayY
        let hourlyFocus = mode == .chart || (reachOverride ?? Self.popupReachDays) <= 1.5
        if let prev = wasViewBelowOneDay, prev != viewBelowOneDay, hourlyFocus,
           (scrolling || abs(camV) > 2 || clock - lastWheel < 0.45) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            oneDayPulse = 1
        }
        wasViewBelowOneDay = viewBelowOneDay
    }
    private func waveY(_ x: CGFloat, _ t: Double) -> CGFloat {
        waterSurface.height(atWorldX: x)
    }

    private struct Layout {
        var restX: [UUID: CGFloat] = [:]
        var buoyTitles: [UUID: BuoyTitle] = [:]
        var surfaceTitleLines = BuoyTitle.maxLines
        var hiddenSurfaceTitles: Set<UUID> = []
        /// Extra drop for titles on the second, staggered line of a crowded surface.
        var titleDrop: [UUID: CGFloat] = [:]
        /// Sideways slide of a surface title off its buoy's centre, so near neighbours don't force a step down.
        var titleNudge: [UUID: CGFloat] = [:]
        var stackOf: [UUID: BuoyStack] = [:]
        var visibleStacks: [BuoyStack] = []
        var labelMaxW: [UUID: CGFloat] = [:]
        var isUp: [UUID: Bool] = [:]
        var daysUntilUp: [UUID: Double] = [:]
        var fathom: [UUID: Double] = [:]
        var depthNorm: [UUID: CGFloat] = [:]
        var storm: [UUID: Double] = [:]
        var raining: [UUID: Bool] = [:]
        var ideaSwim: CGFloat = 28
        var k: CGFloat = 1
    }

    private func naturalLabelWidth(_ title: String) -> CGFloat {
        if let w = labelWidthCache[title] { return w }
        let w = Art.textWidth(title, font: ThingNode.titleFont(scale: scaleK))
        labelWidthCache[title] = w
        return w
    }

    private func stableFrac(_ id: UUID) -> CGFloat {
        let u = id.uuid
        return CGFloat((Int(u.0) * 256 + Int(u.1)) % 1000) / 1000
    }

    /// Distribute a horizontal row of items across [leftBound, rightBound] with water-filled label budgets so neighbours never overlap.
    private func allocateRow(_ items: [Thing], minSlots: [CGFloat], cap: CGFloat, gap: CGFloat, into result: inout Layout) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        let n = items.count
        let totalGap = CGFloat(max(0, n - 1)) * gap
        let budget = max(CGFloat(n) * 24, usableWidth - totalGap)
        let wants = items.enumerated().map { i, t in min(cap, max(minSlots[i], naturalLabelWidth(t.title))) }
        let slots: [CGFloat]
        if wants.reduce(0, +) <= budget {
            slots = wants
        } else {
            var lo: CGFloat = 20, hi = cap
            for _ in 0..<16 {
                let mid = (lo + hi) / 2
                let sum = wants.reduce(0) { $0 + min($1, mid) }
                if sum <= budget { lo = mid } else { hi = mid }
            }
            slots = wants.map { min($0, lo) }
        }
        let totalUsed = slots.reduce(0, +) + totalGap
        let extra = max(0, usableWidth - totalUsed)
        let pad = extra / CGFloat(n + 1)
        var cursor = leftBound + pad
        for (i, t) in items.enumerated() {
            let slot = slots[i]
            result.restX[t.id] = cursor + slot / 2
            result.labelMaxW[t.id] = slot
            cursor += slot + gap + pad
        }
        return totalUsed
    }

    private func layoutIfNeeded(_ things: [Thing], now: Date, liveNow: Date, previewDays: Double, draft: Thing?) -> Layout {
        let draftMeta = draft != nil ? model.draftMeta : nil
        let draftKey: DraftSlotKey? = draft.map { d in
            let up = Sea.isUp(d, meta: draftMeta, now: now)
            return DraftSlotKey(id: d.id, kind: d.kind, up: up, fathomBucket: up ? 0 : Int((Sea.fathom(d, meta: draftMeta, now: now) * 20).rounded()))
        }
        let previewChanged = abs(previewDays - lastLayoutPreviewDays) >= 0.15 || ((previewDays == 0) != (lastLayoutPreviewDays == 0))
        if !previewChanged && draftKey == lastLayoutDraftKey && draftMeta == lastLayoutDraftMeta && things == lastLayoutThings && model.deadlines == lastLayoutDeadlines && model.buoyStacks == lastLayoutStacks && size == lastLayoutSize && (clock - lastLayoutClock) < 15 {
            if let draft, draft.title != lastLayoutDraftTitle,
               cachedLayout.buoyTitles[draft.id] != nil, let width = cachedLayout.labelMaxW[draft.id] {
                lastLayoutDraftTitle = draft.title
                cachedLayout.buoyTitles[draft.id] = BuoyTitle(draft.title, width: width,
                    font: ThingNode.titleFont(scale: scaleK), maxLines: cachedLayout.surfaceTitleLines)
            }
            return cachedLayout
        }
        lastLayoutThings = things
        lastLayoutStacks = model.buoyStacks
        lastLayoutDeadlines = model.deadlines
        lastLayoutDraftMeta = draftMeta
        lastLayoutSize = size
        lastLayoutClock = clock
        lastLayoutPreviewDays = previewDays
        lastLayoutDraftTitle = draft?.title
        lastLayoutDraftKey = draftKey
        cachedLayout = layout(things, now: now, liveNow: liveNow, isPreview: previewDays > 0.01, draft: draft)
        return cachedLayout
    }

    private func layout(_ things: [Thing], now: Date, liveNow: Date, isPreview: Bool = false, draft: Thing? = nil) -> Layout {
        var result = Layout()
        for t in things {
            let meta = model.deadlineMeta(for: t)
            let up = Sea.isUp(t, meta: meta, now: now)
            let d = up ? 0 : Sea.daysUntilUp(t, meta: meta, now: now)
            result.isUp[t.id] = up
            result.daysUntilUp[t.id] = d
            let f = up ? 0 : Sea.fathom(t, meta: meta, now: now)
            result.fathom[t.id] = f
            result.depthNorm[t.id] = CGFloat(min(1, f / 2))
            if up, let s = Sea.storm(t, meta: meta, now: now) { result.storm[t.id] = s }
            result.raining[t.id] = up && Sea.isRaining(t, meta: meta, now: now)
        }
        if !isPreview {
            let wantStill = stillHeight(for: things.filter { (result.fathom[$0.id] ?? 0) > 1 }.count)
            if wantStill != stillH { stillH = wantStill; needsDeepRebuild = true }
        }
        // Include an active capture draft in horizontal slot allocation so existing items gracefully make room
        // and the translucent ghost never overlaps an existing buoy or label.
        let activeDraft: Thing? = (draft != nil && !things.contains { $0.id == draft!.id }) ? draft : nil
        let draftMeta = activeDraft != nil ? model.draftMeta : nil
        let draftUp = activeDraft.map { Sea.isUp($0, meta: draftMeta, now: now) } ?? false
        if let d = activeDraft {
            let f = draftUp ? 0 : Sea.fathom(d, meta: draftMeta, now: now)
            result.isUp[d.id] = draftUp
            result.fathom[d.id] = f
            result.depthNorm[d.id] = CGFloat(min(1, f / 2))
        }

        let urgencyMeta: (Thing) -> DeadlineMeta? = { $0.id == activeDraft?.id ? draftMeta : self.model.deadlineMeta(for: $0) }
        var buoys = things.filter { $0.kind == .task && (result.isUp[$0.id] ?? false) }.sorted {
            Sea.urgency($0, meta: urgencyMeta($0), now: now) > Sea.urgency($1, meta: urgencyMeta($1), now: now)
        }
        if let d = activeDraft, d.kind == .task, draftUp {
            buoys.append(d)
            buoys.sort {
                Sea.urgency($0, meta: urgencyMeta($0), now: now) > Sea.urgency($1, meta: urgencyMeta($1), now: now)
            }
        }
        let liveBuoys = Dictionary(buoys.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for stack in model.buoyStacks {
            guard let top = liveBuoys[stack.top], let bottom = liveBuoys[stack.bottom],
                  stack.surfaced(top, bottom, topMeta: model.deadlineMeta(for: top), bottomMeta: model.deadlineMeta(for: bottom), now: liveNow) else { continue }
            result.visibleStacks.append(stack)
            for id in stack.members { result.stackOf[id] = stack }
        }
        // A pair takes the place of its lower buoy, the one floating in the water. That's the buoy that was dropped
        // onto, so a fresh stack never slides away mid-catch; only the gap the lifted buoy left closes up.
        var placed = Set<UUID>()
        let groups: [[Thing]] = buoys.compactMap { thing in
            if let stack = result.stackOf[thing.id], stack.top == thing.id { return nil }
            guard placed.insert(thing.id).inserted else { return nil }
            if let stack = result.stackOf[thing.id], let top = liveBuoys[stack.top], let bottom = liveBuoys[stack.bottom] {
                placed.formUnion(stack.members)
                return [top, bottom]
            }
            return [thing]
        }
        let crowd: CGFloat = mode == .popup ? 4 : 7
        result.k = max(0.52, groups.count > Int(crowd) ? crowd / CGFloat(groups.count) : 1)
        let cap: CGFloat = mode == .popup ? 130 : 175
        result.surfaceTitleLines = groups.count > 6 ? 2 : BuoyTitle.maxLines
        let wants = groups.map { group -> CGFloat in
            group.map { thing in
                if thing.id == activeDraft?.id { return cap }
                let bodyWidth = max(28, radius(thing, k: result.k, up: true) * 2 + 12)
                return max(bodyWidth, naturalLabelWidth(thing.title) + TitleCard.padX * 2 + 4)
            }.max() ?? 24
        }
        let bodyInset = (groups.flatMap { $0 }.map { radius($0, k: result.k, up: true) }.max() ?? 0) + 4
        let slots = BuoyLayout.row(wants: wants, left: leftBound + bodyInset, width: max(1, usableWidth - 2 * bodyInset), cap: cap, gap: 6)
        let font = ThingNode.titleFont(scale: scaleK)
        var labelDepth: CGFloat = 0
        // Titles wrap at a fixed measure, not at their slot: a short title is never clipped because its neighbours
        // are close. Then each column's block of titles is placed like a label on a chart: on the highest line where
        // it touches no label already placed, scanning left to right. A spaced-out sea stays on one line; only
        // labels that would actually collide step down, and those get a leader line up to their buoy.
        let titleWidth = floor(cap - 2 - TitleCard.padX * 2)
        var labelBlocks: [CGRect] = []
        for (group, slot) in zip(groups, slots) {
            let titles = group.map { BuoyTitle($0.title, width: titleWidth, font: font, maxLines: result.surfaceTitleLines) }
            for (thing, title) in zip(group, titles) {
                result.restX[thing.id] = slot.x
                result.labelMaxW[thing.id] = titleWidth
                result.buoyTitles[thing.id] = title
            }
            let top = BuoyLayout.titleTop(radius: radius(group[group.count - 1], k: result.k, up: true))
            // Reserve the draft's largest label so editing only reshapes its own text.
            let isDraft = group.first?.id == activeDraft?.id
            let height = isDraft
                ? CGFloat(result.surfaceTitleLines) * titles[0].lineHeight + TitleCard.padY * 2 + BuoyLayout.titleGap
                : titles.reduce(CGFloat.zero) { $0 + TitleCard.size($1).height + BuoyLayout.titleGap }
            let width = isDraft ? cap : (titles.map { TitleCard.size($0).width }.max() ?? 24)
            // Same clamp the node applies, so the footprint here is where the label really lands.
            let center = min(max(slot.x, leftBound + width / 2), max(leftBound + width / 2, rightBound - width / 2))
            // A label slides sideways before it steps down: shifted, it still reads as the same row; dropped, it starts
            // a staircase. It may slide only while its buoy stays well inside its span, so ownership stays obvious.
            let maxNudge = min(30, max(0, width / 2 - 12))
            let lowest = leftBound + width / 2, highest = max(lowest, rightBound - width / 2)
            var drop: CGFloat = 0, nudge: CGFloat = 0
            var fitsBudget = true
            while true {
                if top + drop + height > 100 { fitsBudget = false; break }
                let row = CGRect(x: center - width / 2 - 4, y: top + drop, width: width + 8, height: height)
                let hits = labelBlocks.filter { $0.intersects(row) }
                if hits.isEmpty { labelBlocks.append(row); break }
                let right = (hits.map(\.maxX).max() ?? row.minX) - row.minX + 0.5
                let left = row.maxX - (hits.map(\.minX).min() ?? row.maxX) + 0.5
                var placed: CGRect?
                for shift in [right, -left] where abs(shift) <= maxNudge {
                    let c = min(max(center + shift, lowest), highest)
                    guard abs(c - center) <= maxNudge else { continue }
                    let moved = row.offsetBy(dx: c - center, dy: 0)
                    if !labelBlocks.contains(where: { $0.intersects(moved) }) { placed = moved; nudge = c - center; break }
                }
                if let placed { labelBlocks.append(placed); break }
                drop = (hits.map { $0.maxY }.max() ?? row.maxY) - top + 12   // + a little air for the swell
            }
            for thing in group {
                result.titleDrop[thing.id] = fitsBudget ? drop : 0; result.titleNudge[thing.id] = nudge
                if !fitsBudget { result.hiddenSurfaceTitles.insert(thing.id) }
            }
            if fitsBudget { labelDepth = max(labelDepth, top + drop + height) }
        }
        let previousDeepTop = deepTop
        surfaceLabelDepth = labelDepth
        if previousDeepTop != deepTop { needsDeepRebuild = true }

        var minds = things.filter { $0.kind == .idea && (result.isUp[$0.id] ?? false) }
        if let d = activeDraft, d.kind == .idea, draftUp { minds.append(d) }
        let mindMin = minds.map { t -> CGFloat in
            let base = radius(t, k: 1, up: true) * 2 + 8
            return t.id == activeDraft?.id ? max(base, mode == .popup ? 72 : 96) : base
        }
        let mindUsed = allocateRow(minds, minSlots: mindMin, cap: mode == .popup ? 130 : 175, gap: 10, into: &result)
        result.ideaSwim = minds.count <= 1 ? 28 * scaleK : min(22 * scaleK, max(0, (usableWidth - mindUsed) / CGFloat(minds.count * 2 + 2)))

        var deep = things.filter { result.restX[$0.id] == nil }
        if let d = activeDraft, result.restX[d.id] == nil { deep.append(d) }
        if !deep.isEmpty {
            let bandH: CGFloat = mode == .popup ? 54 : 44
            // The popup's depth ruler runs down the right edge of the water; deep buoys keep clear of it.
            let deepWidth = usableWidth - (mode == .popup ? 18 : 0), deepRight = rightBound - (mode == .popup ? 18 : 0)
            let gap: CGFloat = 10
            let deepCap: CGFloat = mode == .popup ? 120 : 160
            let ys = deep.map { deepY(fathom: result.fathom[$0.id] ?? Sea.fathom($0, meta: model.deadlineMeta(for: $0), now: now)) }
            var maxWs: [CGFloat] = []
            var slotWs: [CGFloat] = []
            var xs: [CGFloat] = []
            for (i, t) in deep.enumerated() {
                let overlap = ys.filter { abs($0 - ys[i]) < bandH }.count
                let avail = (deepWidth - CGFloat(max(0, overlap - 1)) * gap) / CGFloat(max(1, overlap))
                let maxW = min(deepCap, max(38, avail))
                let fitW = min(naturalLabelWidth(t.title), maxW)
                let slotW = max(fitW, radius(t, k: 1, up: false) * 2 + 10)
                maxWs.append(maxW)
                slotWs.append(slotW)
                let span = max(0, deepWidth - slotW)
                xs.append(leftBound + slotW / 2 + stableFrac(t.id) * span)
            }
            let passes = isPreview ? 4 : 20
            for _ in 0..<passes {
                for i in 0..<deep.count {
                    for j in (i + 1)..<deep.count where abs(ys[i] - ys[j]) < bandH {
                        let need = (slotWs[i] + slotWs[j]) / 2 + gap
                        let dx = xs[j] - xs[i]
                        if abs(dx) < need {
                            let dir: CGFloat = dx == 0 ? (deep[i].id.uuidString < deep[j].id.uuidString ? 1 : -1) : (dx > 0 ? 1 : -1)
                            let push = (need - abs(dx)) * 0.52
                            xs[i] -= dir * push
                            xs[j] += dir * push
                        }
                    }
                }
                for i in 0..<deep.count {
                    let lo = leftBound + slotWs[i] / 2
                    let hi = max(lo, deepRight - slotWs[i] / 2)
                    xs[i] = min(max(xs[i], lo), hi)
                }
            }
            for (i, t) in deep.enumerated() {
                result.restX[t.id] = xs[i]
                result.labelMaxW[t.id] = maxWs[i]
            }
        }
        return result
    }
    /// Every task buoy is one size, on the surface and under it: depth already says when it comes back, so size
    /// carries nothing extra. A crowded surface shrinks them all together, so the deep never looks bigger.
    /// Creatures keep their buoyancy-sized bodies.
    private func radius(_ t: Thing, k: CGFloat, up: Bool) -> CGFloat {
        if t.kind == .task { return BuoyLayout.taskRadius * scaleK * BuoyLayout.bodyScale * k }
        return (10 + 9 * CGFloat(t.buoyancy)) * scaleK
    }

    private func rest(_ t: Thing, x: CGFloat, r: CGFloat, now: Date, phase: Double, ideaSwim: CGFloat, cachedUp: Bool? = nil, cachedFathom: Double? = nil, allowFloat: Bool = true) -> CGPoint {
        let meta = model.deadlineMeta(for: t)
        let up = cachedUp ?? Sea.isUp(t, meta: meta, now: now)
        if t.kind == .task {
            forgetFloater(t.id)
            return up ? CGPoint(x: x, y: waveY(x, clock) - r * 0.18) : CGPoint(x: x, y: deepY(fathom: cachedFathom ?? Sea.fathom(t, meta: meta, now: now)))
        }
        if up {
            forgetFloater(t.id)
            return CGPoint(x: x + CGFloat(sin(clock * 0.35 + phase)) * ideaSwim, y: mindsY + CGFloat(sin(clock * 0.9 + phase)) * 4)
        }
        let f = cachedFathom ?? Sea.fathom(t, meta: meta, now: now)
        let base = CGPoint(x: x + CGFloat(sin(clock * 0.18 + phase)) * 6 * scaleK, y: deepY(fathom: f) + CGFloat(sin(clock * 0.5 + phase)) * 5)
        guard allowFloat, f >= Sea.mooringEnd, Sea.isTimeless(t) else {
            if allowFloat { forgetFloater(t.id) }   // stopped being a floater: forget its drift and its nerves
            return base
        }
        let curious = Sea.isFloater(t)
        let ceiling = curious ? deepY(days: Sea.floaterCeilingDays) : thermoY + 26
        let floor = bottomY - 54
        let o = floaterOffset(t.id, roomUp: max(0, base.y - ceiling), roomDown: max(0, floor - base.y),
                              curious: curious, base: base)
        if curious { floaterNerves(t.id, base: base, ceiling: ceiling, floor: floor) }
        else if nerves[t.id] != nil { nerves[t.id] = nil; nerveRoom[t.id] = nil }
        return CGPoint(x: min(max(base.x + o.dx, leftBound + 18), rightBound - 18),
                       y: min(max(base.y + o.dy, ceiling), floor))
    }

    // MARK: floaters (Still Deep ideas)

    private enum OutingLeg { case rising, retreating, returning }
    private struct Floater {
        var reachX: CGFloat, reachUp: CGFloat, reachDown: CGFloat
        var from = CGVector.zero, to = CGVector.zero, start: TimeInterval = 0, duration: TimeInterval = 0
        var outing: OutingLeg?
        var lastWasDeepBob = false
    }
    private var floaters: [UUID: Floater] = [:]
    private let outingScene = UUID()

    func syncOutingVisibility() {
        setOutingVisibility(isSceneVisible)
    }

    func setOutingVisibility(_ showing: Bool) {
        model.floaterOutings.setVisible(outingScene, showing)
        if !showing {
            if rulerGrab != nil { rulerReleased() }
            for id in floaters.keys where floaters[id]?.outing != nil { forgetFloater(id) }
            if grab != nil {
                grab = nil
                taskInSky = false
                if bird.state == .approach || bird.state == .ready { bird.retreat(from: clock) }
            }
            hoverExited()
        }
    }

    private func updateOutings(_ things: [Thing], layout: Layout, previewing: Bool) {
        let visible = isSceneVisible
        setOutingVisibility(visible)
        // Any recent input (pointing, scrolling, clicking, typing) holds an outing back; a few idle seconds let one go.
        // A selection alone doesn't: in the window something is nearly always selected.
        let interacting = previewing || grab != nil || bottleGrab != nil || captureHere || clock - lastActive < 4
        guard visible, !model.things.isEmpty,
              model.floaterOutings.canBegin(scene: outingScene, interacting: interacting) else { return }
        let candidates = things.compactMap { thing -> UUID? in
            guard Sea.isFloater(thing), let fl = floaters[thing.id], fl.outing == nil,
                  let node = nodes[thing.id], node.birth == nil, !node.traveling, !node.falling,
                  !node.carried, !node.hauling, !node.leaving,
                  case .calm = nerves[thing.id] ?? .calm,
                  let f = layout.fathom[thing.id] else { return nil }
            // Only spend an outing where the route through the thermocline can be seen.
            let apex = deepY(days: Sea.floaterCeilingDays)
            guard camY <= thermoY, camY + H >= apex, deepY(fathom: f) > thermoY else { return nil }
            return thing.id
        }
        if let id = model.floaterOutings.begin(scene: outingScene, candidates: candidates, interacting: false),
           var fl = floaters[id] {
            fl.from = offsetNow(fl, clock)
            fl.start = clock
            fl.duration = .random(in: 3.5...5)
            fl.outing = .rising
            floaters[id] = fl
        }
    }

    private func floaterOffset(_ id: UUID, roomUp: CGFloat, roomDown: CGFloat, curious: Bool, base: CGPoint) -> CGVector {
        var fl = floaters[id] ?? {
            var made = Floater(reachX: .random(in: 28...130) * scaleK, reachUp: .random(in: 18...60) * scaleK,
                               reachDown: .random(in: 12...46) * scaleK)
            made.start = clock
            made.duration = .random(in: 0.5...4)
            return made
        }()
        let active = model.floaterOutings.active
        let ownsOuting = active?.item == id && active?.scene == outingScene
        let usualUp = curious ? min(fl.reachUp, max(0, base.y - thermoY - 16)) : min(fl.reachUp, roomUp)
        let down = min(fl.reachDown, roomDown)
        let calm: Bool
        if case .calm = nerves[id] ?? .calm { calm = true } else { calm = false }

        if calm && fl.outing == .rising && ownsOuting && clock < fl.start + fl.duration {
            fl.to = CGVector(dx: 0, dy: -roomUp)
        } else if calm && (clock >= fl.start + fl.duration || (fl.outing == .rising && !ownsOuting)) {
            fl.from = offsetNow(fl, clock)
            fl.start = clock
            fl.to = CGVector(dx: .random(in: -1...1) * fl.reachX, dy: .random(in: -usualUp...down))
            if fl.outing == .rising || fl.outing == .retreating {
                fl.outing = .returning
                fl.duration = .random(in: 5...8)
            } else {
                if fl.outing == .returning { model.floaterOutings.finish(item: id, scene: outingScene) }
                fl.outing = nil
                fl.duration = .random(in: 6...13)
                let bobHigh = min(roomUp, 170 * scaleK)
                let bobLow = max(usualUp * 1.35 + 8, roomUp * 0.55)
                let bob = !curious && !fl.lastWasDeepBob && bobHigh > bobLow && Double.random(in: 0...1) < 0.2
                if bob {
                    fl.to.dy = -.random(in: bobLow...bobHigh)
                    fl.duration = .random(in: 2.6...4.2)
                }
                fl.lastWasDeepBob = bob
            }
        }
        floaters[id] = fl
        return offsetNow(fl, clock)
    }

    private func offsetNow(_ fl: Floater, _ now: TimeInterval) -> CGVector {
        let p = CGFloat(min(1, max(0, (now - fl.start) / max(0.001, fl.duration))))
        let e = p * p * (3 - 2 * p)
        return CGVector(dx: fl.from.dx + (fl.to.dx - fl.from.dx) * e, dy: fl.from.dy + (fl.to.dy - fl.from.dy) * e)
    }

    // MARK: a floater's nerves

    /// A floater that notices the pointer close by stops dead and trembles for a beat (it's working out what that
    /// is), flashes once in fright, then bolts: quick darts down and away from the pointer with glides in between,
    /// like a fish. Left alone, it calms and carries on wandering from wherever it ended up. Click it before it gets
    /// away and it's caught: it freezes on the spot until you let it be. The physics for each state lives in
    /// `nervousMotion`; here is only the state and the timing.
    private enum Nerve { case calm, noticing(since: TimeInterval), fleeing(lastNear: TimeInterval, nextDart: TimeInterval, first: Bool), caught(since: TimeInterval) }
    private var nerves: [UUID: Nerve] = [:]
    private var frightGlow: [UUID: CGFloat] = [:]
    /// The water a nervous floater may use: its ceiling (two weeks deep) and the floor.
    private var nerveRoom: [UUID: (ceiling: CGFloat, floor: CGFloat)] = [:]

    /// Everything a floater carries: its wander, its nerves, its glow. Cleared whenever it stops being one.
    private func forgetFloater(_ id: UUID) {
        if floaters.removeValue(forKey: id)?.outing != nil {
            model.floaterOutings.finish(item: id, scene: outingScene)
        }
        if nerves[id] != nil { nerves[id] = nil }
        if frightGlow[id] != nil { frightGlow[id] = nil }
        if nerveRoom[id] != nil { nerveRoom[id] = nil }
    }
    private var hoverWorld: CGPoint? { hoverViewPoint.map { CGPoint(x: $0.x, y: $0.y + camY) } }

    private func floaterNerves(_ id: UUID, base: CGPoint, ceiling: CGFloat, floor: CGFloat) {
        guard var fl = floaters[id], let node = nodes[id], !node.leaving else { return }
        // In your hand it's caught, and stays caught for a moment after you let go.
        if grab?.id == id { nerves[id] = .caught(since: clock); return }
        // Otherwise only a floater that's free in the water notices anything: not one being born, travelling or falling.
        guard node.birth == nil, !node.traveling, !node.falling, !node.carried, !node.hauling else {
            if nerves[id] != nil { nerves[id] = nil }
            // Keep a newly arriving floater anchored at home until it finishes its trip down.
            if fl.outing != nil { model.floaterOutings.finish(item: id, scene: outingScene) }
            fl.from = .zero; fl.to = .zero; fl.start = clock; fl.duration = 1.5; fl.outing = nil
            floaters[id] = fl
            return
        }
        nerveRoom[id] = (ceiling, floor)
        let near: Bool = {
            guard let p = hoverWorld, grab?.id != id else { return false }
            return hypot(p.x - node.x, p.y - node.y) < 70 * scaleK
        }()
        let state = nerves[id] ?? .calm
        let exposed = FloaterOutings.canNotice(depth: node.y, thermocline: thermoY, near: near)
        switch state {
        case .calm:
            let active = model.floaterOutings.active
            if exposed && active?.item == id && active?.scene == outingScene {
                nerves[id] = .noticing(since: clock)
            }
        case .noticing(let since):
            if !exposed { nerves[id] = .calm }
            else if clock - since > 0.55 {
                model.floaterOutings.frightened(id)
                fright(node)
                nerves[id] = .fleeing(lastNear: clock, nextDart: clock, first: true)
            }
        case .fleeing(var lastNear, var nextDart, var first):
            if exposed { lastNear = clock }
            if clock - lastNear > 1.4 { nerves[id] = .calm; break }
            if exposed && clock >= nextDart {
                dart(node, strength: first ? 1.25 : 1, floor: floor)   // the first bolt is the hardest
                first = false; nextDart = clock + .random(in: 0.55...0.85)
            }
            nerves[id] = .fleeing(lastNear: lastNear, nextDart: nextDart, first: first)
        case .caught(let since):
            if clock - since > 2.5 && !near { nerves[id] = .calm }
        }
        // While it's anything but calm its wander follows where it really is, so calming down never snaps it back.
        if case .calm = state, case .calm = nerves[id] ?? .calm { return }
        let actual = CGVector(dx: node.x - base.x, dy: node.y - base.y)
        fl.from = actual; fl.to = actual; fl.start = clock; fl.duration = 0.4
        if fl.outing != nil { fl.outing = .retreating }   // return smoothly from the actual position
        floaters[id] = fl
    }

    /// The one glow of fright: a flash of its own light, swelling and fading, and a shiver of bubbles.
    private func fright(_ node: ThingNode) {
        frightGlow[node.id] = 1
        node.pulseKick = max(node.pulseKick, 0.8)
        let flash = SKSpriteNode(texture: Art.softGlow)
        flash.size = CGSize(width: node.r * 3, height: node.r * 3)
        flash.color = node.bloomColor; flash.colorBlendFactor = 1; flash.blendMode = .add
        flash.position = CGPoint(x: node.x, y: -node.y); flash.zPosition = 4.9; flash.alpha = 0
        world.addChild(flash)
        let swell = SKAction.group([.fadeAlpha(to: 0.95, duration: 0.08), .scale(to: 1.5, duration: 0.08)])
        let fade = SKAction.group([.fadeOut(withDuration: 0.55), .scale(to: 2.4, duration: 0.55)]); fade.timingMode = .easeOut
        flash.run(.sequence([swell, fade, .removeFromParent()]))
        bubbles(at: CGPoint(x: node.x, y: node.y), count: 3, spread: node.r * 0.7)
    }

    /// One burst away from the pointer and down, toward the deep. The glide after it is the water slowing it.
    private func dart(_ node: ThingNode, strength: CGFloat, floor: CGFloat) {
        let p = hoverWorld ?? CGPoint(x: node.x, y: node.y - 60)
        var dx = node.x - p.x, dy = node.y - p.y + 45 * scaleK          // always lean downward, home
        if node.y > floor - 60 * scaleK { dy = min(dy, 0); if abs(dx) < 1 { dx = node.x < (leftBound + rightBound) / 2 ? 1 : -1 } }   // near the floor: sideways
        let len = max(1, hypot(dx, dy)); dx /= len; dy /= len
        if node.x < leftBound + 40 { dx = abs(dx) } else if node.x > rightBound - 40 { dx = -abs(dx) }   // don't bolt into a wall
        let speed = 300 * scaleK * strength * .random(in: 0.9...1.1)
        node.vx = node.vx * 0.3 + dx * speed; node.vy = node.vy * 0.3 + dy * speed
        node.pulseKick = max(node.pulseKick, 0.35)
        bubbles(at: CGPoint(x: node.x - dx * node.r, y: node.y - dy * node.r), count: 2, spread: node.r * 0.4)
    }

    /// The physics for a floater that isn't calm, in place of the usual drift toward its resting point. Nil when it
    /// should move as usual.
    private func nervousMotion(_ node: ThingNode) -> CGVector? {
        guard let nerve = nerves[node.id] else { return nil }
        // Soft walls: it never leaves its water, above its ceiling or into the seabed.
        var wall: CGFloat = 0
        if let room = nerveRoom[node.id] {
            if node.y < room.ceiling { wall = (room.ceiling - node.y) * 40 } else if node.y > room.floor { wall = -(node.y - room.floor) * 40 }
        }
        switch nerve {
        case .calm: return nil
        case .noticing(let since):
            // Stop dead, then a tremble that grows as it realises (as a force, so it never wanders off).
            let tense = CGFloat(min(1, (clock - since) / 0.55))
            return CGVector(dx: -node.vx * 11 + CGFloat(sin(clock * 62)) * 3400 * tense * scaleK, dy: -node.vy * 11 + wall)
        case .fleeing:
            // Glide: the water slows each dart, and a gentle pull keeps it heading down.
            return CGVector(dx: -node.vx * 2.6, dy: -node.vy * 2.6 + 40 * scaleK + wall)
        case .caught:
            return CGVector(dx: -node.vx * 14 + CGFloat(sin(clock * 48)) * 800 * scaleK, dy: -node.vy * 14 + wall)   // a shiver in your hand
        }
    }

    /// Clicked a floater that was noticing or fleeing: caught.
    private func catchFloater(_ node: ThingNode) {
        model.floaterOutings.caught(node.id)
        switch nerves[node.id] {
        case .noticing, .fleeing:
            nerves[node.id] = .caught(since: clock)
            node.vx = 0; node.vy = 0
            bubbles(at: CGPoint(x: node.x, y: node.y), count: 5, spread: node.r * 0.8)
            node.pulseKick = 1
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        default: break
        }
    }

    // MARK: camera (popup dive)

    /// Development aid: `-ScrollScript trackpad|fling|wheel` replays a scripted gesture into the popup and logs the camera.
    @MainActor final class ScrollScript {
        static let shared: ScrollScript? = UserDefaults.standard.string(forKey: "ScrollScript").map(ScrollScript.init)
        let kind: String
        var start: TimeInterval = -1, lastLog: TimeInterval = 0
        init(_ kind: String) {
            self.kind = kind
            DispatchQueue.main.asyncAfter(deadline: .now() + 14) { exit(0) }   // even if the popup was hidden and the scene paused
        }
        func tick(scene: SeaScene, clock: TimeInterval) {
            if start < 0 { start = clock + 1.5 }
            let t = clock - start
            guard t >= 0, t < 9 else { if t >= 9 { exit(0) }; return }
            let frame = Int(t * 60)
            switch kind {
            case "trackpad":   // slow steady two-finger drag down for 3s, then a short drag up
                if t < 3 { scene.feedScroll(deltaY: -6, precise: true, momentum: false, began: frame == 0) }
                else if t > 5, t < 5.6 { scene.feedScroll(deltaY: 6, precise: true, momentum: false, began: t < 5.02) }
            case "fling":      // a quick flick: 0.15s of big deltas, then 1.2s of decaying OS momentum
                if t < 0.15 { scene.feedScroll(deltaY: -40, precise: true, momentum: false, began: frame == 0) }
                else if t < 1.35 { scene.feedScroll(deltaY: -40 * CGFloat(exp(-(t - 0.15) * 3)), precise: true, momentum: true, began: false) }
                else if t > 3, t < 3.15 { scene.feedScroll(deltaY: -40, precise: true, momentum: false, began: t < 3.02) }
                else if t >= 3.15, t < 4.35 { scene.feedScroll(deltaY: -40 * CGFloat(exp(-(t - 3.15) * 3)), precise: true, momentum: true, began: false) }
            case "wheel":      // a mouse wheel, one notch every 80ms for 2s
                if t < 2, frame % 5 == 0 { scene.feedScroll(deltaY: -1, precise: false, momentum: false, began: false) }
            default: break
            }
            if clock - lastLog >= 0.1 { lastLog = clock; FileHandle.standardError.write("SCROLL t=\(String(format: "%.1f", t)) \(scene.cameraReport)\n".data(using: .utf8)!) }
        }
    }
    var cameraReport: String { "mode=\(depthMode == .above ? "above" : "under") camY=\(Int(camY)) press=\(Int(press)) max=\(Int(camMax)) subY=\(Int(sub.y)) subVy=\(Int(sub.vy))" }

    private enum Depth { case above, under }
    private(set) var camY: CGFloat = 0
    private var camV: CGFloat = 0, press: CGFloat = 0
    private var depthMode = Depth.above
    private var camAnim: (from: CGFloat, to: CGFloat, start: TimeInterval, duration: TimeInterval, plunge: Bool)?
    private var breachCueGeneration = 0
    private var fallingWithCue: Set<UUID> = []
    func cancelTransientFeedback() {
        breachCueGeneration += 1
        fallingWithCue.removeAll()
        if let grab { nodes[grab.id]?.grip = 0 }
        endGrab()
        if rulerGrab != nil { rulerReleased() }
        bottleGrab = nil; cloudGrab = nil; taskInSky = false; bottleInSky = false
        if bird.state == .approach || bird.state == .ready { bird.retreat(from: clock) }
        if bottleBird.state == .approach || bottleBird.state == .ready { bottleBird.retreat(from: clock) }
        sub.clearCaptureGlint()
    }
    private var lastWheel: TimeInterval = 0
    private var gestureMayBreach = false
    private var ceilingSince: TimeInterval = 0
    private var camTopUnder: CGFloat { waterY - 26 }
    private var camMax: CGFloat { bottomY - H + dockHeight }
    private var dived = UserDefaults.standard.bool(forKey: "hasDived")

    /// How hard you push against the surface before you go under. The first dive is a little heavier, to teach it.
    private var plungeAt: CGFloat { dived ? 240 : 340 }
    private let breachAt: CGFloat = 280

    func scroll(_ event: NSEvent) {
        if !captureHere {
            let target: (id: UUID, members: [UUID])?
            if let active = activeCloudScroll, clock < active.until,
               event.phase != .began, cloudDismissing[active.id] == nil, nodes[active.id] != nil {
                target = (active.id, active.members)
            } else if let wp = hoverWorld, let hit = cloudHit(at: wp) {
                target = (hit.node.id, hit.members)
            } else {
                target = nil
            }
            if let target {
                let sx = event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1.5 : 22)
                let sy = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1.2 : 18)
                let rawX = abs(event.scrollingDeltaX), rawY = abs(event.scrollingDeltaY)
                // Only hijack scroll over a cloud when horizontal motion dominates (or upward motion at the surface);
                // a downward or slightly slanted downward scroll continues diving the sea.
                let horizontalSwipe = abs(sx) > 0.5 && rawX > rawY
                let upwardSwipe = sy > 0.5 && camY <= 4 && rawY >= rawX
                if horizontalSwipe || upwardSwipe {
                    lastActive = clock
                    activeCloudScroll = (target.id, target.members, clock + 0.35)
                    var off = cloudOffsets[target.id] ?? .zero
                    off.x += sx
                    off.y -= max(0, sy) * 0.85
                    cloudOffsets[target.id] = off
                    lastCloudScrollAt[target.id] = clock
                    if hypot(off.x, off.y) > 58 {
                        activeCloudScroll = nil
                        let dirX: CGFloat = abs(off.x) > 10 ? (off.x > 0 ? 1 : -1) : (sx >= 0 ? 1 : -1)
                        dismissCloud(id: target.id, members: target.members, velocity: CGVector(dx: dirX * 280, dy: -60))
                    }
                    return
                } else if rawY > rawX && sy < -0.5 {
                    activeCloudScroll = nil
                }
            }
            if event.phase == .began { activeCloudScroll = nil }
        }
        feedScroll(deltaY: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas,
                   momentum: event.momentumPhase != [], began: event.phase == .began)
    }

    private func cloudHit(at wp: CGPoint) -> (node: ThingNode, members: [UUID])? {
        var best: (node: ThingNode, dist: CGFloat)?
        for node in nodes.values where !node.leaving && !node.carried && cloudDismissing[node.id] == nil {
            guard let rect = node.cloudWorldRect?.insetBy(dx: -6, dy: -6), rect.contains(wp) else { continue }
            let d = hypot(wp.x - rect.midX, wp.y - rect.midY)
            if best == nil || d < best!.dist { best = (node, d) }
        }
        guard let node = best?.node else { return nil }
        let members = cachedLayout.stackOf[node.id]?.members ?? [node.id]
        return (node, members)
    }

    private func dismissCloud(id: UUID, members: [UUID], velocity: CGVector) {
        cloudDismissing[id] = (vel: velocity, alpha: nodes[id]?.cloud.alpha ?? 1)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        model.setCloudsHidden(true, for: members)
    }

    func feedScroll(deltaY: CGFloat, precise: Bool, momentum: Bool, began: Bool) {
        revealing = nil
        lastActive = clock
        // One event never teleports the camera, whatever the device's acceleration.
        let dy = max(-90, min(90, -deltaY * (precise ? 1 : 22)))
        guard !captureHere else { return }
        if mode == .chart {
            lastWheel = clock
            if precise {
                let over = (camY < 0 && dy < 0) || (camY > chartCamMax && dy > 0)
                camY += dy * (over ? 0.3 : 1); camV = 0
                checkDepthCrossings(scrolling: true)
            } else { camV = max(-1400, min(1400, camV + dy * 11)) }
            return
        }
        let freshGesture = began || (!precise && clock - lastWheel > 0.22)
        lastWheel = clock
        guard camAnim == nil else { return }   // the crossing is short; the gesture's own momentum carries on after it
        switch depthMode {
        case .above:
            // A fling's momentum still pushes, just more softly than a deliberate drag.
            if dy > 0 { press += dy * (momentum ? 0.45 : 1); if press > plungeAt { plunge() } }
            else { press = max(0, press + dy * 2) }
        case .under:
            let atTop = camY <= camTopUnder + 2
            if freshGesture { gestureMayBreach = atTop && clock - ceilingSince > 0.3 }
            if atTop && dy < 0 {
                // Momentum never breaches. Coming up takes a fresh, deliberate push from the ceiling.
                if gestureMayBreach && !momentum { press += -dy; if press > breachAt { breach() } }
            } else {
                press = 0
                if precise {
                    // Trackpad: the water follows your fingers, and macOS supplies the coast. One source of momentum.
                    // Water is heavier than air: a little less travel per finger-point, and the coast is damped.
                    let resist: CGFloat = camY > camMax && dy > 0 ? 0.3 : 1
                    let before = camY
                    camY += dy * resist * (momentum ? 0.5 : 0.85); camV = 0
                    if dy < 0 && camY <= camTopUnder {
                        // Arriving at the ceiling stops here; breaking through needs a fresh push.
                        camY = camTopUnder
                        if before > camTopUnder + 2 { ceilingSince = clock }
                    }
                    checkDepthCrossings(scrolling: true)
                } else {
                    // Wheel: one glide we own, capped so a spun wheel can't fire you to the floor.
                    camV = max(-1400, min(1400, camV + dy * 11))
                }
            }
        }
    }

    private func plunge(playCue: Bool = true) {
        camAnim = (camY, camTopUnder + 30, clock, 0.55, true); press = 0; depthMode = .under
        if !dived { dived = true; UserDefaults.standard.set(true, forKey: "hasDived") }
        NotificationCenter.default.post(name: Tips.didDive, object: nil)
        if playCue { SoundEffects.shared.play(.dive) }
        waterSurface.heave(power: 135)
        splash(at: W / 2, power: 520); shake(7); bubbles(at: CGPoint(x: W / 2, y: waterY + 40), count: 38, spread: 280)
    }
    private func breach(playCue: Bool = true) {
        camAnim = (camY, 0, clock, 0.5, false); press = 0; depthMode = .above; shake(4)
        bubbles(at: CGPoint(x: W / 2, y: waterY + 20), count: 18, spread: 240)
        breachCueGeneration += 1
        let cueGeneration = breachCueGeneration
        let started = ProcessInfo.processInfo.systemUptime
        run(.sequence([.wait(forDuration: 0.38), .run { [weak self] in
            guard let self else { return }
            self.waterSurface.heave(power: -115)
            self.splash(at: self.W / 2, power: 300)
            if playCue && self.breachCueGeneration == cueGeneration && self.isSceneVisible
                && ProcessInfo.processInfo.systemUptime - started < 0.8 {
                SoundEffects.shared.play(.emerge)
            }
        }]))
    }

    // MARK: pointer

    /// A grabbed thing keeps the same spot under the pointer (`offset`), so grabbing it by its label doesn't yank it.
    /// Where it lands is where it started plus how far the pointer moved, which is also what the depth dial shows.
    private struct Grab {
        let id: UUID
        let start: CGPoint
        var startPointerY: CGFloat
        let startNodeY: CGFloat
        let offset: CGVector
        var moved = false
        var attached: Bool
        var secondClick = false
        let titleOnly: Bool
        let surfaceThing: Thing?
        let stack: BuoyStackDrag?

        var movingPair: BuoyStackDrag? { stack?.stack.bottom == id ? stack : nil }
    }
    private var grab: Grab?
    private var assembledStacks: Set<UUID> = []

    private var pointer = CGPoint.zero      // view-local, y down
    private var worldPointer: CGPoint { CGPoint(x: pointer.x, y: pointer.y + camY) }

    /// Single consistent elliptical hit region for the submarine hull (used for both click-to-capture and tow-drop).
    private func isPointOnSubHull(_ wp: CGPoint) -> Bool {
        let s = max(0.5, abs(sub.xScale))
        let rx = 40 * s, ry = 25 * s
        let dx = (wp.x - sub.x) / rx, dy = (wp.y - sub.y) / ry
        return dx * dx + dy * dy <= 1.0
    }

    /// Recompute from the current scene's live node every frame. Selection is
    /// shared, but the camera and buoy positions belong to this particular sea.
    var headlampAim: (point: CGPoint?, followsBuoy: Bool) {
        let diving = mode == .popup ? depthMode == .under : camY > 12
        if diving, isSceneVisible, !captureHere, grab?.moved != true,
           let selected = model.selected, selected.kind == .task,
           let buoy = nodes[selected.id], buoy.kind == .task, !buoy.wasUp, buoy.parent != nil,
           !buoy.isHidden, !buoy.leaving, !buoy.carried, buoy.birth == nil,
           buoy.y >= camY - buoy.r, buoy.y <= camY + H + buoy.r {
            return (CGPoint(x: buoy.x, y: buoy.y), true)
        }
        return (grab?.moved == true ? worldPointer : hoverWorld, false)
    }

    private func canTow(_ node: ThingNode) -> Bool {
        guard !node.wasUp, !node.drifting else { return false }
        if node.kind == .task && bird.state == .ready && bird.targetID == node.id { return false }
        return isPointOnSubHull(worldPointer) || isPointOnSubHull(CGPoint(x: node.x, y: node.y))
    }

    private func endGrab() {
        if let grab, let node = nodes[grab.id], node.drifting {
            node.drifting = false
            node.alpha = node.searchFade
        }
        grab = nil; prevDragWorld = nil; wasDragBelowThermocline = nil
        sub.towReady = false
    }

    private func viewPoint(_ event: NSEvent) -> CGPoint { let p = event.location(in: self); return CGPoint(x: p.x, y: -p.y) }

    func hoverMoved(_ event: NSEvent) {
        guard isSceneVisible else { hoveredID = nil; hoverViewPoint = nil; prevHoverWorld = nil; return }
        lastActive = clock
        let p = viewPoint(event)
        hoverViewPoint = p
        let wp = CGPoint(x: p.x, y: p.y + camY)
        hoveredID = hitTestItem(at: wp)?.id
        if let prev = prevHoverWorld, hypot(wp.x - prev.x, wp.y - prev.y) > 1 { skyBrush(wp, poke: false) }
        // Skimming the pointer across the waterline disturbs the physical spring waves gently!
        if let prev = prevHoverWorld {
            let speed = hypot(wp.x - prev.x, wp.y - prev.y)
            let crossed = (prev.y < waterY) != (wp.y < waterY)
            let skimming = abs(wp.y - waterY) < 16
            if (crossed || skimming) && speed > 1.5 {
                let dir: CGFloat = crossed ? (wp.y > prev.y ? 1 : -1) : 1
                waterSurface.impulse(atWorldX: wp.x, velocity: dir * min(46, 12 + speed * 1.4), radius: 18)
            }
            // Bioluminescent plankton wake when sweeping through Twilight, Midnight & Still Deep
            if wp.y > deepY(days: 14) && speed > 3.5 {
                planktonWake.spawn(at: wp, velocity: CGVector(dx: (wp.x - prev.x) * 16, dy: (wp.y - prev.y) * 16), count: 1)
            }
        }
        prevHoverWorld = wp
    }

    func hoverExited() { hoveredID = nil; hoverViewPoint = nil; prevHoverWorld = nil }

    private func itemHit(at wp: CGPoint) -> (node: ThingNode, title: Bool)? {
        // Expanded nodes have distinct draw priorities (selected above hovered). Test their
        // visible titles and bodies in that same order before ordinary, unexpanded nodes.
        let expanded = nodes.values.filter { !$0.leaving && !$0.carried && !$0.isHidden && $0.zPosition > 0 }
            .sorted { $0.zPosition > $1.zPosition }
        for node in expanded {
            if node.titleVisible && node.labelWorldRect().contains(wp) { return (node, true) }
            let extraMargin = mode == .chart ? max(10, 18 - node.r) : 10
            if let stack = cachedLayout.stackOf[node.id], assembledStacks.contains(stack.id),
               let top = nodes[stack.top], let lower = nodes[stack.bottom] {
                let hit = BuoyLayout.handle(at: wp, top: CGPoint(x: top.x, y: top.y), topRadius: top.r,
                                            bottom: CGPoint(x: lower.x, y: lower.y), bottomRadius: lower.r)
                if hit == (node.id == stack.top) { return (node, false) }
            } else if node.hitDistance(to: wp, extraMargin: extraMargin) != nil {
                return (node, false)
            }
        }
        var best: (node: ThingNode, title: Bool)?
        var bestScore = CGFloat.greatestFiniteMagnitude
        for node in nodes.values where !node.leaving && !node.carried && !node.isHidden {
            let extraMargin = mode == .chart ? max(10, 18 - node.r) : 10
            let dist: CGFloat?
            if let stack = cachedLayout.stackOf[node.id], assembledStacks.contains(stack.id),
               let top = nodes[stack.top], let lower = nodes[stack.bottom] {
                let hit = BuoyLayout.handle(at: wp, top: CGPoint(x: top.x, y: top.y), topRadius: top.r,
                                            bottom: CGPoint(x: lower.x, y: lower.y), bottomRadius: lower.r)
                dist = hit == (node.id == stack.top) ? node.distance(to: wp) : nil
            } else {
                dist = node.hitDistance(to: wp, extraMargin: extraMargin)
            }
            if let dist, dist < bestScore {
                bestScore = dist; best = (node, false)
            } else if dist == nil && node.titleVisible {
                let rect = node.labelWorldRect()
                if rect.contains(wp) {
                    let score = 1000 + hypot(wp.x - rect.midX, wp.y - rect.midY)
                    if score < bestScore { bestScore = score; best = (node, true) }
                }
            }
        }
        return best
    }

    private func hitTestItem(at wp: CGPoint) -> ThingNode? { itemHit(at: wp)?.node }

    override func mouseDown(with event: NSEvent) {
        lastActive = clock
        if mode == .chart && model.previewDaysOffset > 0 { model.previewDaysOffset = 0; model.previewScrubbing = false }
        endGrab()
        pointer = viewPoint(event)
        prevDragWorld = worldPointer
        revealing = nil
        taskInSky = false; bottleInSky = false
        grab = nil
        bottleGrab = nil   // a press always starts fresh, even if the last release never arrived
        cloudGrab = nil
        if rulerGrabStart(worldPointer) { return }
        if bottleGrabStart(worldPointer) { return }
        if Tips.shared.open { Tips.shared.open = false }   // a click elsewhere rolls the tip back up
        if let pick = itemHit(at: worldPointer) {
            let hit = pick.node
            fallingWithCue.remove(hit.id)
            catchFloater(hit)
            model.selectedID = hit.id
            // In the popup a double-click opens anything in the full window. Hauling a deep item up is never a
            // double-click (too easy to do by accident); drag it onto the submarine instead.
            let sameSecondClick = mode == .popup
                && event.clickCount == 2
                && lastClick?.id == hit.id
                && (clock - (lastClick?.time ?? -99)) <= NSEvent.doubleClickInterval
            if !sameSecondClick { lastClick = nil }
            let surfaceThing = hit.kind == .task && hit.wasUp ? model.things.first { $0.id == hit.id } : nil
            let displayedStack = cachedLayout.stackOf[hit.id].flatMap { assembledStacks.contains($0.id) ? $0 : nil }
            let stack = displayedStack.flatMap(model.stackDrag)
            grab = Grab(id: hit.id, start: pointer, startPointerY: worldPointer.y, startNodeY: hit.y,
                        offset: CGVector(dx: worldPointer.x - hit.x, dy: worldPointer.y - hit.y),
                        attached: hit.kind == .task && hit.wasUp,
                        secondClick: sameSecondClick, titleOnly: displayedStack != nil && stack == nil,
                        surfaceThing: surfaceThing, stack: stack)
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let atSurface = hit.kind == .task && hit.wasUp
                hit.vy += atSurface ? 70 : 25
                if atSurface {
                    ripple(at: hit.x)
                    waterSurface.impulse(atWorldX: hit.x, velocity: 72, radius: max(18, hit.r * 1.4))
                }
            }
            return
        }
        lastClick = nil
        if isPointOnSubHull(worldPointer) {
            if mode == .chart { syncHatchNow() }
            model.openCapture(mode); return
        }
        if !captureHere, let hit = cloudHit(at: worldPointer) {
            let c = CGPoint(x: hit.node.cloud.position.x, y: -hit.node.cloud.position.y)
            cloudGrab = CloudGrab(id: hit.node.id, members: hit.members, start: pointer,
                                  offset: CGVector(dx: worldPointer.x - c.x, dy: worldPointer.y - c.y))
            return
        }
        skyBrush(worldPointer, poke: true)
        model.closeCapture(in: mode)
        model.selectedID = nil
    }

    /// The pointer passing through (or clicking) the sky. Gulls startle when it comes close; clouds drift away from
    /// it, and puff when clicked; the moon or sun wobbles and flares when clicked.
    private func skyBrush(_ wp: CGPoint, poke: Bool) {
        guard wp.y < waterY else { return }
        for i in gulls.indices where i < gullFX.count {
            let gp = CGPoint(x: gulls[i].x, y: gulls[i].y + gullFX[i].lift)
            if hypot(wp.x - gp.x, wp.y - gp.y) < (poke ? 30 : 22) && gullFX[i].hurry < 0.35 {
                gullFX[i].liftV -= poke ? 150 : 110; gullFX[i].hurry = 1
            }
        }
        for i in ambientClouds.indices where i < cloudPush.count {
            let n = ambientClouds[i].node
            let rect = CGRect(x: n.position.x - n.size.width / 2, y: -n.position.y - n.size.height / 2, width: n.size.width, height: n.size.height)
            guard rect.contains(wp) else { continue }
            let away: CGFloat = n.position.x >= wp.x ? 1 : -1
            if poke {
                cloudPush[i] = away * 46
                n.removeAction(forKey: "puff")
                let a = SKAction.group([.scaleX(to: 1.16, y: 0.86, duration: 0.11), .fadeAlpha(to: min(1, currentMood.ambientCloudAlpha * 1.5), duration: 0.11)])
                let b = SKAction.scaleX(to: 0.95, y: 1.06, duration: 0.14)
                let c = SKAction.group([.scale(to: 1, duration: 0.3), .fadeAlpha(to: currentMood.ambientCloudAlpha, duration: 0.5)])
                a.timingMode = .easeOut; b.timingMode = .easeInEaseOut; c.timingMode = .easeOut
                n.run(.sequence([a, b, c]), withKey: "puff")
            } else if abs(cloudPush[i]) < 10 {
                cloudPush[i] = away * 14
            }
        }
        if poke, let disc = celDiscNode, hypot(wp.x - disc.position.x, wp.y + disc.position.y) < max(18, disc.size.width * 0.8) {
            disc.removeAction(forKey: "wobble")
            let base: CGFloat = 1
            let wobble = SKAction.sequence([
                .group([.rotate(toAngle: 0.28, duration: 0.09), .scale(to: base * 1.2, duration: 0.09)]),
                .rotate(toAngle: -0.2, duration: 0.12), .rotate(toAngle: 0.1, duration: 0.12),
                .group([.rotate(toAngle: 0, duration: 0.16), .scale(to: base, duration: 0.22)])
            ])
            disc.run(wobble, withKey: "wobble")
            starFlare = 1
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }

    /// Two brass rings spreading out from a point: "this one".
    private func selectBurst(at p: CGPoint, radius r: CGFloat) {
        for i in 0..<2 {
            let ring = SKSpriteNode(texture: Art.pingRing)
            ring.size = CGSize(width: r * 2.4, height: r * 2.4)
            ring.color = NSColor(red: 0.96, green: 0.80, blue: 0.46, alpha: 1)
            ring.colorBlendFactor = 1
            ring.position = CGPoint(x: p.x, y: -p.y)
            ring.zPosition = 6.5
            ring.alpha = 0
            world.addChild(ring)
            let grow = SKAction.group([.scale(to: 2.7, duration: 0.5), .fadeOut(withDuration: 0.5)]); grow.timingMode = .easeOut
            ring.run(.sequence([.wait(forDuration: Double(i) * 0.1), .fadeAlpha(to: 0.95, duration: 0.04), grow, .removeFromParent()]))
        }
    }

    /// Double-click in the popup: the item answers first (a pop, rings, a ripple), then the full window opens on it.
    private func openFromPopup(_ node: ThingNode) {
        node.triggerSonarEcho(); node.pulseKick = 1
        selectBurst(at: CGPoint(x: node.x, y: node.y), radius: node.r)
        if node.wasUp { ripple(at: node.x, scale: 0.8) } else { bubbles(at: CGPoint(x: node.x, y: node.y), count: 6, spread: node.r) }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        let id = node.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in self?.model.openInWindow(id) }
    }

    override func rightMouseDown(with event: NSEvent) {
        lastActive = clock
        lastClick = nil
        guard !captureHere else { return }
        fireSonarPing()
    }

    override func mouseDragged(with event: NSEvent) {
        lastActive = clock
        pointer = viewPoint(event)
        if rulerGrab != nil { rulerDragged(worldPointer); return }
        if var cg = cloudGrab {
            if !cg.moved && hypot(pointer.x - cg.start.x, pointer.y - cg.start.y) > 4 {
                cg.moved = true; cloudGrab = cg
            }
            if let node = nodes[cg.id] {
                let storm = cachedLayout.storm[cg.id] ?? 0
                let restX = node.x, restY = waterY - cloudOffset - CGFloat(storm) * 10
                let targetX = worldPointer.x - cg.offset.dx
                let targetY = min(waterY - 26, worldPointer.y - cg.offset.dy)
                cloudOffsets[cg.id] = CGPoint(x: targetX - restX, y: targetY - restY)
            }
            return
        }
        if var g = grab, !g.titleOnly, !g.moved, hypot(pointer.x - g.start.x, pointer.y - g.start.y) > 5 {
            g.moved = true; g.secondClick = false; grab = g; lastClick = nil
        }
        if var b = bottleGrab, !b.moved, hypot(pointer.x - b.start.x, pointer.y - b.start.y) > 5 {
            b.moved = true; bottleGrab = b; Tips.shared.open = false
        }
        let wp = worldPointer
        if let prev = prevDragWorld, wp.y > deepY(days: 14), hypot(wp.x - prev.x, wp.y - prev.y) > 4.5 {
            planktonWake.spawn(at: wp, velocity: CGVector(dx: (wp.x - prev.x) * 14, dy: (wp.y - prev.y) * 14), count: 1)
            prevDragWorld = wp
        } else if prevDragWorld == nil {
            prevDragWorld = wp
        }
    }

    override func mouseUp(with event: NSEvent) {
        lastActive = clock
        pointer = viewPoint(event)
        defer { endGrab() }
        if rulerGrab != nil { rulerReleased(); return }
        if let cg = cloudGrab {
            cloudGrab = nil
            if let off = cloudOffsets[cg.id], cg.moved {
                let dist = hypot(off.x, off.y)
                let nearEdge = pointer.x < 16 || pointer.x > W - 16 || pointer.y < 14
                if dist > 40 || nearEdge {
                    let dirX: CGFloat = abs(off.x) > 8 ? (off.x > 0 ? 1 : -1) : (pointer.x < W / 2 ? -1 : 1)
                    dismissCloud(id: cg.id, members: cg.members, velocity: CGVector(dx: dirX * 260, dy: min(-40, off.y * 2.5)))
                }
            }
            return
        }
        if let b = bottleGrab { bottleGrab = nil; bottleReleased(b); return }
        guard let g = grab, let node = nodes[g.id] else { lastClick = nil; return }
        if !g.moved {
            let stillOnNode = hitTestItem(at: worldPointer)?.id == node.id
            if g.secondClick && stillOnNode {
                lastClick = nil
                openFromPopup(node)
            } else if stillOnNode {
                lastClick = (node.id, clock)
            } else {
                lastClick = nil
            }
            return
        }
        lastClick = nil
        if let pair = g.movingPair {
            let promptY = max(dragTop, worldPointer.y - g.offset.dy)
            let ready = bird.state == .ready && bird.targetID == pair.stack.top && taskInSky
                && pointer.x >= -6 && pointer.x <= W + 6 && inSky(promptY, was: true)
            if ready, let top = nodes[pair.stack.top], model.settleBuoyStack(pair) {
                animateCarry(top, lower: node, from: bird)
                shake(2)
            } else if bird.state == .approach || bird.state == .ready {
                bird.retreat(from: clock)
            }
            return
        }
        if g.stack != nil, g.movingPair == nil, overOwnCradle(g) != nil {
            // Changed its mind: the buoy drops back into its own cradle and the pair stays together.
            pendingCatch[node.id] = (CGPoint(x: node.x, y: node.y), node.vy, clock)
            if bird.state == .approach || bird.state == .ready { bird.retreat(from: clock) }
            return
        }
        if let peeled = g.stack {
            guard model.peelBuoy(peeled) else {
                if bird.state == .approach || bird.state == .ready { bird.retreat(from: clock) }
                return
            }
            // Relieved of the weight, the lower buoy bobs up while its cradle folds away.
            if let lower = nodes[peeled.stack.bottom] {
                lower.vy -= 110
                ripple(at: lower.x, scale: 0.8)
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }
        if let candidate = stackCandidate(for: g), candidate.reason == nil, let source = g.surfaceThing {
            // Drop and catch: the pair is saved now, and the buoy falls into the cradle that's standing under it.
            let from = CGPoint(x: node.x, y: node.y)
            if model.linkBuoys(top: source, bottom: candidate.target) {
                pendingCatch[source.id] = (from, node.vy, clock)
                if bird.state == .approach || bird.state == .ready { bird.retreat(from: clock) }
                return
            }
        }
        if pointer.x < -6 || pointer.x > W + 6 { letDrift(node); return }
        if node.kind == .task && bird.state == .ready && bird.targetID == node.id { startCarry(node, from: bird); shake(2); return }
        if bird.state == .approach || bird.state == .ready { bird.retreat(from: clock) }
        // Tow-line ballast haul: releasing a dragged deep item directly onto the submarine hull launches it briskly up!
        if canTow(node) {
            haulToSurface(node)
            return
        }
        release(node, detached: !g.attached, grab: g)
    }

    /// The surfaced buoy a held buoy is hovering over, close enough to drop onto. `reason` explains why it can't
    /// take it, so the sea can say so instead of silently refusing.
    private func stackCandidate(for grab: Grab) -> (target: Thing, reason: String?)? {
        guard grab.moved, grab.stack == nil, let source = grab.surfaceThing, let dragged = nodes[source.id],
              !taskInSky, pointer.x >= leftBound, pointer.x <= rightBound else { return nil }
        let aim = CGPoint(x: worldPointer.x - grab.offset.dx, y: worldPointer.y - grab.offset.dy)
        let now = Date()
        var best: (thing: Thing, distance: CGFloat)?
        for target in model.things where target.id != source.id && target.kind == .task && Sea.isUp(target, meta: model.deadlineMeta(for: target), now: now) {
            guard let node = nodes[target.id], node.kind == .task, !node.leaving, !node.falling, !node.traveling,
                  !node.carried, node.birth == nil else { continue }
            let lift = BuoyLayout.lift(top: dragged.r, bottom: node.r)
            // Anywhere on or above it counts: dropping a buoy onto another is the whole gesture. The catch area
            // grows once a cradle is up, so a wobbly hand doesn't lose it.
            let reach = max(26, node.r * 2.2) * (stackCandidateID == target.id ? 1.4 : 1)
            let dx = abs(aim.x - node.x)
            // From the waterline up to the sky line, where the bird takes over.
            guard dx <= reach, aim.y >= min(skyLimit, node.y - lift - 30), aim.y <= node.y + node.r + 14 else { continue }
            let distance = hypot(dx, max(0, aim.y - (node.y - lift)) * 0.5)
            if best == nil || distance < best!.distance { best = (target, distance) }
        }
        guard let target = best?.thing else { return nil }
        if model.buoyStacks.contains(where: { $0.members.contains(target.id) || $0.members.contains(source.id) }) {
            return (target, "Stacks hold two buoys")
        }
        guard BuoyStack.compatible(source, target, calendar: .current) else {
            return (target, (source.due == nil) != (target.due == nil) ? "Dated and undated tasks don't stack" : "Only same-day deadlines stack")
        }
        return (target, nil)
    }

    /// A stacked top buoy, lifted, is back over its own cradle: letting go there re-seats it instead of peeling.
    private func overOwnCradle(_ grab: Grab) -> ThingNode? {
        guard grab.moved, let stack = grab.stack, grab.movingPair == nil, !taskInSky,
              let lower = nodes[stack.stack.bottom], let top = nodes[grab.id] else { return nil }
        let aim = CGPoint(x: worldPointer.x - grab.offset.dx, y: worldPointer.y - grab.offset.dy)
        let lift = BuoyLayout.lift(top: top.r, bottom: lower.r)
        let reach = max(26, lower.r * 2.2) * 1.4
        guard abs(aim.x - lower.x) <= reach, aim.y >= min(skyLimit, lower.y - lift - 30), aim.y <= lower.y + lower.r + 14 else { return nil }
        return lower
    }

    private func showStackCaption(_ text: String?, warn: Bool, above node: ThingNode?) {
        guard let text, let node else {
            stackCaption.alpha = max(0, stackCaption.alpha - 0.12)
            stackCaption.isHidden = stackCaption.alpha <= 0.01
            return
        }
        if text != stackCaptionText {
            stackCaptionText = text
            let art = StackRigArt.caption(text, warn: warn)
            stackCaption.texture = art; stackCaption.size = CGSize(width: art.size().width / 3, height: art.size().height / 3)   // drawn @3x
            stackCaption.setScale(0.8)
            stackCaption.run(.scale(to: 1, duration: 0.16), withKey: "pop")
        }
        stackCaption.isHidden = false
        stackCaption.alpha = min(1, stackCaption.alpha + 0.18)
        let half = stackCaption.size.width / 2
        let x = min(max(node.x, leftBound + half), rightBound - half)
        stackCaption.position = CGPoint(x: x, y: -(node.y - node.r * 1.9 - 16))
    }

    private func positionBuoyStacks(_ layout: Layout, dt: CGFloat) {
        assembledStacks.removeAll(keepingCapacity: true)
        var standing: [UUID: (topR: CGFloat, solidity: CGFloat, height: CGFloat)] = [:]
        var nowRiding: Set<UUID> = []
        for stack in layout.visibleStacks {
            guard let top = nodes[stack.top], let lower = nodes[stack.bottom],
                  !top.leaving, !lower.leaving, !top.falling, !lower.falling,
                  top.birth == nil, lower.birth == nil, !top.traveling, !lower.traveling,
                  top.wasUp, lower.wasUp, let topTitle = layout.buoyTitles[stack.top],
                  grab?.moved != true || grab?.id != top.id else { continue }
            assembledStacks.insert(stack.id)
            standing[lower.id] = (top.r, 1, 1)
            let geometry = StackRigGeometry(bottomR: lower.r, topR: top.r)
            let tilt = lower.bodyTilt
            let seat = CGPoint(x: lower.x - geometry.lift * sin(tilt), y: lower.y - geometry.lift * cos(tilt))
            if let start = pendingCatch.removeValue(forKey: top.id) {
                catches[top.id] = StackCatch(offset: CGPoint(x: start.from.x - seat.x, y: min(-6, start.from.y - seat.y)),
                                             v: max(-120, start.vy), bounces: 0)
            }
            var fall: CGFloat = lower.vy
            if var c = catches[top.id] {
                c.v += 2400 * dt
                c.offset.y += c.v * dt
                c.offset.x *= CGFloat(exp(-16 * Double(dt)))
                if c.offset.y >= 0 && c.v > 0 {
                    c.offset.y = 0
                    if c.bounces == 0 { stackLanded(top: top, lower: lower, speed: c.v) }
                    c.bounces += 1
                    c.v = -c.v * 0.28
                }
                fall = c.v
                if c.bounces >= 3 || (c.bounces > 0 && abs(c.v) < 30 && c.offset.y > -0.5) {
                    catches[top.id] = nil
                } else {
                    catches[top.id] = c
                }
                top.x = seat.x + c.offset.x; top.y = seat.y + c.offset.y
            } else {
                top.x = seat.x; top.y = seat.y
            }
            top.vx = lower.vx; top.vy = fall
            top.riderTilt = tilt
            nowRiding.insert(top.id)
            let titleTop = BuoyLayout.titleTop(radius: lower.r) + (layout.titleDrop[lower.id] ?? 0)
            top.placeBuoyTitle(top: titleTop + geometry.lift)
            lower.placeBuoyTitle(top: titleTop + TitleCard.size(topTitle).height + BuoyLayout.titleGap)
            top.draw(clock: clock, onSurface: false, waveSlope: 0)
            top.clampLabels(leftBound: leftBound, rightBound: rightBound)
            lower.clampLabels(leftBound: leftBound, rightBound: rightBound)
        }
        for id in riders.subtracting(nowRiding) { nodes[id]?.riderTilt = nil; catches[id] = nil }
        pendingCatch = pendingCatch.filter { clock - $0.value.at < 0.5 }   // a pair that never appeared doesn't fall later
        riders = nowRiding

        // While a buoy is held over another, the cradle stands up under it: solid when it can take it, and a
        // caption either way so the rule is never a mystery.
        var candidateNode: ThingNode?
        hoverCandidate = nil
        if let grab, grab.moved, let stack = grab.stack, grab.movingPair == nil, let held = nodes[grab.id] {
            // Lifting a stacked top doesn't fold its cradle at once: it waits, so the buoy can go back.
            if let lower = overOwnCradle(grab) {
                candidateNode = held
                hoverCandidate = (lower.id, true)
                standing[lower.id] = (held.r, 0.7, 1)
                showStackCaption("Let go to put it back", warn: false, above: held)
            } else {
                standing[stack.stack.bottom] = (held.r, 0.3, 0.38)
            }
        } else if let grab, let candidate = stackCandidate(for: grab), let lower = nodes[candidate.target.id], let held = nodes[grab.id] {
            candidateNode = held
            hoverCandidate = (candidate.target.id, candidate.reason == nil)
            if candidate.reason == nil {
                if standing[lower.id] == nil || standing[lower.id]!.solidity < 1 { standing[lower.id] = (held.r, 0.7, 1) }
                showStackCaption("Let go to stack", warn: false, above: held)
            } else {
                showStackCaption(candidate.reason, warn: true, above: held)
            }
            if stackCandidateID != candidate.target.id {
                stackCandidateID = candidate.target.id
                if candidate.reason == nil {
                    lower.vy -= 40
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
            }
        } else {
            stackCandidateID = nil
        }
        if candidateNode == nil { showStackCaption(nil, warn: false, above: nil) }
        // While a single surfaced task is held, every buoy that could take it shows a faint folded cradle.
        if let grab, grab.moved, grab.stack == nil, let source = grab.surfaceThing, let held = nodes[source.id], !taskInSky,
           !model.buoyStacks.contains(where: { $0.members.contains(source.id) }) {
            let now = Date()
            for target in model.things where target.id != source.id && standing[target.id] == nil && target.kind == .task {
                guard Sea.isUp(target, meta: model.deadlineMeta(for: target), now: now), BuoyStack.compatible(source, target, calendar: .current),
                      let node = nodes[target.id], !node.leaving, !node.carried, node.wasUp,
                      !model.buoyStacks.contains(where: { $0.members.contains(target.id) }) else { continue }
                standing[target.id] = (held.r, 0.32, 0.38)
            }
        }

        for (id, want) in standing where rigs[id] == nil {
            guard let lower = nodes[id] else { continue }
            let rig = StackRig()
            rig.fit(StackRigGeometry(bottomR: lower.r, topR: want.topR))
            // A pair that's already together (a fresh launch, an Undo) appears assembled; a new cradle unfolds.
            if want.solidity == 1 && catches.isEmpty && pendingCatch.isEmpty { rig.deploy = want.height }
            thingLayer.addChild(rig)
            rigs[id] = rig
        }
        var retired: [UUID] = []
        for (id, rig) in rigs {
            guard let lower = nodes[id], !lower.leaving else { retired.append(id); continue }
            if let want = standing[id] {
                rig.fit(StackRigGeometry(bottomR: lower.r, topR: want.topR))
                rig.deployTarget = want.height
                rig.solidity = want.solidity
            } else {
                rig.deployTarget = 0
            }
            rig.step(dt)
            rig.position = CGPoint(x: lower.x, y: -lower.y)
            rig.zRotation = lower.bodyTilt
            rig.zPosition = lower.zPosition
            lower.setStackBase(rig.deployTarget >= 0.99 || rig.deploy > 0.7)
            if rig.retired { retired.append(id) }
        }
        for id in retired {
            rigs[id]?.removeFromParent(); rigs[id] = nil
            nodes[id]?.setStackBase(false)
        }
    }

    private func drawLeaders(_ layout: Layout) {
        var wanted: [UUID: (from: CGPoint, to: CGPoint, alpha: CGFloat)] = [:]
        for (id, drop) in layout.titleDrop where drop > 1 {
            let stack = layout.stackOf[id]
            if let stack, stack.bottom != id { continue }   // one leader per column, from the buoy in the water
            guard let buoy = nodes[id], buoy.wasUp, !buoy.leaving, !buoy.carried, grab?.id != id,
                  let labelOwner = nodes[stack?.top ?? id], !labelOwner.isHidden else { continue }
            let label = labelOwner.labelWorldRect()
            let from = CGPoint(x: buoy.x, y: buoy.y + buoy.r * 0.9)
            let to = CGPoint(x: min(max(buoy.x, label.minX + 4), label.maxX - 4), y: label.minY - 1)
            guard to.y - from.y > 4 else { continue }
            wanted[id] = (from, to, 0.3 * labelOwner.alpha)
        }
        for (id, line) in leaders where wanted[id] == nil { line.removeFromParent(); leaders[id] = nil }
        for (id, w) in wanted {
            let line = leaders[id] ?? {
                let l = SKSpriteNode(color: NSColor(red: 0.93, green: 0.95, blue: 0.96, alpha: 1), size: CGSize(width: 0.75, height: 1))
                l.anchorPoint = CGPoint(x: 0.5, y: 0); l.zPosition = -0.5
                thingLayer.addChild(l); leaders[id] = l
                return l
            }()
            let dx = w.to.x - w.from.x, dy = w.to.y - w.from.y
            line.position = CGPoint(x: w.from.x, y: -w.from.y)
            line.size.height = hypot(dx, dy)
            // The sprite grows along +y; world y runs down the screen, so (dx, dy) is (dx, -dy) in scene space.
            line.zRotation = atan2(-dx, -dy)
            line.alpha = w.alpha
        }
    }

    /// A selected or hovered label can grow over its neighbours (the full title, the description underneath). Rather
    /// than a box, the labels it covers step back so the two never read as one.
    private func fadeCoveredTitles() {
        let focused = nodes.values.filter { $0.titleExpanded && !$0.leaving && !$0.carried }
        let rects = focused.map { ($0.id, $0.labelWorldRect().insetBy(dx: -4, dy: -2)) }
        for node in nodes.values {
            let label = node.labelWorldRect()
            let covered = rects.contains { $0.0 != node.id && $0.1.intersects(label) }
            node.fadeTitle(toward: covered ? 0.12 : 1)
        }
    }

    /// The thunk of a buoy dropping into its cradle: the lower buoy ducks under the weight, the water splashes and
    /// rings, and the clamp snaps shut with a flash.
    private func stackLanded(top: ThingNode, lower: ThingNode, speed: CGFloat) {
        let power = max(120, speed)
        lower.vy += min(260, 70 + power * 0.3)
        top.pulseKick = 1
        splash(at: lower.x, power: min(420, power * 0.6))
        ripple(at: lower.x, scale: 1.2)
        waterSurface.impulse(atWorldX: lower.x, velocity: min(110, 30 + power * 0.12), radius: max(18, lower.r * 1.6))
        rigs[lower.id]?.clamp(in: world, impact: power)
        shake(1.4)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    override func keyDown(with event: NSEvent) {
        lastActive = clock
        if event.keyCode == 53 && model.escapeCapture(in: mode) { return }
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        if mods.isEmpty && event.keyCode == 49 && !event.isARepeat && !captureHere {
            fireSonarPing()
            return
        }
        if mods.isEmpty && event.charactersIgnoringModifiers?.lowercased() == "n" {
            if mode == .chart { syncHatchNow() }
            model.openCapture(mode)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Manual acoustic sonar sweep from the submarine's bow: wakes every buoy & creature it crosses.
    private func fireSonarPing() {
        lastActive = clock
        sub.pulseCabin()
        sonarFX.fire(from: sub.bowLensWorld, maxRadius: max(W, H) * 1.2)
        SoundEffects.shared.play(.sonar)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    /// Ballast-tow launch from the deep: submarine flashes, pulses a shimmering tow beam, and fires the item skyward.
    private func haulToSurface(_ node: ThingNode) {
        lastActive = clock
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        sub.release()
        sub.pulseCabin()
        node.breachCharge = 0

        // Brief shimmering sprite tow pulse between submarine cargo bay and item (zero SKShapeNode, fades cleanly)
        let from = sub.bay
        let dx = node.x - from.x, dy = -(node.y - from.y)
        let len = max(8, hypot(dx, dy))
        let cable = SKSpriteNode(texture: Art.softGlow)
        cable.size = CGSize(width: len + 18, height: 10)
        cable.position = CGPoint(x: (from.x + node.x) / 2, y: -((from.y + node.y) / 2))
        cable.zRotation = atan2(dy, dx)
        cable.color = NSColor(red: 0.72, green: 0.94, blue: 0.98, alpha: 1)
        cable.colorBlendFactor = 1
        cable.blendMode = .add
        cable.alpha = 0.85
        fxLayer.addChild(cable)
        cable.run(.sequence([.group([.fadeOut(withDuration: 0.42), .scaleY(to: 0.25, duration: 0.42)]), .removeFromParent()]))

        bubbles(at: CGPoint(x: node.x, y: node.y), count: 14, spread: 18)
        planktonWake.spawn(at: CGPoint(x: node.x, y: node.y), velocity: CGVector(dx: 0, dy: -90), count: 6)
        if model.update(node.id, { Sea.surface(&$0) }) { SoundEffects.shared.play(.lift) }
        node.traveling = true
        node.hauling = true
        node.travelStart = clock
        node.vy = -300
        node.pulseKick = 1
        node.trail.particleBirthRate = node.kind == .idea ? 18 : 26
    }

    /// Y -> X: wherever it ends up, rewrite the answer that would put it there.
    private func release(_ node: ThingNode, detached: Bool, grab g: Grab? = nil) {
        let y = node.y
        node.breachCharge = 0
        wasDragBelowThermocline = nil
        let pointerDy = g.map { worldPointer.y - $0.startPointerY } ?? .infinity
        // Picked up in the deep and only moved sideways (hand wobble included): nothing to rewrite, and a floater keeps drifting.
        if let g, g.startNodeY > waterY + 22, y > waterY + 22, abs(pointerDy) < 4 { return }
        forgetFloater(node.id)   // a real move: it starts a fresh wander from its new resting depth...
        if node.kind == .idea { nerves[node.id] = .caught(since: clock) }   // ...and, just let go of, it stays put a moment
        if node.kind == .idea && y < waterY - 4 {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            if model.update(node.id, { $0.kind = .task; Sea.surface(&$0) }) { SoundEffects.shared.play(.lift) }
            node.vy = -200
            metamorphosisBurst(at: CGPoint(x: node.x, y: waterY))
            waterSurface.impulse(atWorldX: node.x, velocity: -195, radius: 34)
            splash(at: node.x, power: 340)
            return
        }
        if y < waterY - 10 && detached {
            fallingWithCue.insert(node.id)
            node.falling = true
            return
        }
        // Where it started plus the pointer's travel (camera scrolling included): the same depth the dial showed.
        // Past a deadline's cap the pointer may go further than the node; Sea.place clamps that to "on the day".
        // It lands where you see it: `startNodeY` is where it was drawn (a floater's drift included), not its stored rest.
        let dropY = g.map { max(dragTop, $0.startNodeY + pointerDy) } ?? y
        if dropY > waterY + 22 && y > waterY + 22 && !(node.kind == .idea && dropY < mindsY + 18) {
            let f = fathom(atDeepY: dropY)
            model.moveWithSurfaceCueWithDeadline(node.id) { Sea.place(&$0, meta: &$1, atFathom: f) }
            if f >= 0.9 { siltPuff(at: CGPoint(x: node.x, y: node.y)) }
            else { bubbles(at: CGPoint(x: node.x, y: node.y), count: 5, spread: 14) }
            return
        }
        model.moveWithSurfaceCueWithDeadline(node.id) { if !Sea.isUp($0, meta: $1) { Sea.surface(&$0) } }
    }

    private func letDrift(_ node: ThingNode) {
        guard !node.leaving else { return }
        model.remove(node.id, how: .drifted)
        guard !model.things.contains(where: { $0.id == node.id }) else { return }
        node.leaving = true
        nodes[node.id] = nil
        seenArrivals.remove(node.id)
        forgetFloater(node.id)
        if hoveredID == node.id { hoveredID = nil }
        if discardReduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            quietDrifts.append((node, clock, node.alpha, node.cloud.alpha))   // from wherever it is (an edge drag dims it)
            return
        }
        node.isHidden = false
        node.popScale = 1
        node.position = CGPoint(x: node.x, y: -node.y)
        let shark = Shark(prey: node, start: clock, sceneWidth: W, scale: scaleK)
        shark.node.zPosition = 7.8
        world.addChild(shark.node)
        sharks.append(shark)
    }

    private func updateSharks() {
        guard !sharks.isEmpty else { return }
        for shark in sharks {
            shark.update(clock: clock) { [weak self] p in
                guard let self else { return }
                self.bubbles(at: p, count: 16, spread: 18)
                if p.y < self.waterY + 42 {
                    self.splash(at: p.x, power: 260)
                }
                self.shake(2.6)
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }
        sharks.removeAll { $0.done }
    }

    private func updateQuietDrifts() {
        guard !quietDrifts.isEmpty else { return }
        quietDrifts.removeAll { entry in
            let p = CGFloat((clock - entry.start) / 0.25)
            guard p < 1 else {
                entry.node.cloud.removeFromParent()
                entry.node.removeFromParent()
                return true
            }
            entry.node.alpha = entry.alpha * (1 - max(0, p))
            entry.node.cloud.alpha = entry.cloudAlpha * (1 - max(0, p))
            return false
        }
    }

    private func startCarry(_ node: ThingNode, from existingBird: Bird? = nil) {
        guard !node.leaving else { return }
        model.remove(node.id, how: .settled)
        guard !model.things.contains(where: { $0.id == node.id }) else { return }
        animateCarry(node, from: existingBird)
    }

    private func animateCarry(_ node: ThingNode, lower: ThingNode? = nil, from existingBird: Bird? = nil) {
        for member in [node, lower].compactMap({ $0 }) {
            member.leaving = true
            member.carried = true
            member.cloud.removeFromParent()
            nodes[member.id] = nil
            seenArrivals.remove(member.id)
            forgetFloater(member.id)
            if hoveredID == member.id { hoveredID = nil }
        }
        if let lower, let rig = rigs.removeValue(forKey: lower.id) {
            // The cradle goes with the pair, bolted to the lower buoy.
            rig.removeFromParent(); rig.position = .zero; rig.zRotation = 0; rig.zPosition = 0
            lower.addChild(rig)
        }
        let carryBird = Bird()
        carryBird.size = lower == nil ? 1 : 1.55
        world.addChild(carryBird.node)
        carryBird.node.zPosition = 8
        let liftPoint: CGPoint
        if let existingBird {
            liftPoint = existingBird.currentPos
            carryBird.perch(on: node, at: existingBird.currentPos)
            carryBird.carry(from: clock)
            existingBird.reset()
        } else {
            liftPoint = CGPoint(x: node.x, y: node.y - node.r - 7)
            carryBird.perch(on: node, from: clock)
            carryBird.carry(from: clock + 0.05)
        }
        feathers(at: liftPoint)
        carries.append((carryBird, node, lower))
    }

    // MARK: effects (restrained cozy micro-juice)

    private func splash(at x: CGFloat, power: CGFloat) {
        let e = SKEmitterNode()
        e.particleTexture = Art.droplet
        e.numParticlesToEmit = Int(min(15, 5 + power / 45))
        e.particleBirthRate = 550
        e.particleLifetime = 0.65
        e.emissionAngle = .pi / 2
        e.emissionAngleRange = 1.25
        e.particleSpeed = 58 + power * 0.28
        e.particleSpeedRange = power * 0.28
        e.yAcceleration = -880
        e.particleScale = 0.38 * scaleK
        e.particleScaleRange = 0.18
        e.particleAlpha = 0.85
        e.particleAlphaSpeed = -1.35
        e.particleColor = NSColor(red: 0.93, green: 0.98, blue: 1, alpha: 1)
        e.particleColorBlendFactor = 1
        e.position = CGPoint(x: x, y: -waterY)
        fxLayer.addChild(e)
        e.run(.sequence([.wait(forDuration: 1.1), .removeFromParent()]))
        waterSurface.impulse(atWorldX: x, velocity: min(210, 48 + power * 0.45), radius: min(44, 18 + power * 0.05))
        ripple(at: x, scale: 1.25)
        run(.sequence([.wait(forDuration: 0.13), .run { [weak self] in self?.ripple(at: x, scale: 0.85) }]))
        shake(min(4.8, power / 95))
    }

    private func metamorphosisBurst(at p: CGPoint) {
        let e = SKEmitterNode()
        e.particleTexture = Art.softGlow
        e.numParticlesToEmit = 14
        e.particleBirthRate = 480
        e.particleLifetime = 0.72
        e.emissionAngle = .pi / 2
        e.emissionAngleRange = .pi * 1.1
        e.particleSpeed = 95
        e.particleSpeedRange = 55
        e.yAcceleration = -240
        e.particleScale = 0.24 * scaleK
        e.particleScaleRange = 0.12
        e.particleAlpha = 0.92
        e.particleAlphaSpeed = -1.35
        e.particleColor = NSColor(red: 1.0, green: 0.88, blue: 0.50, alpha: 1)
        e.particleColorBlendFactor = 1
        e.particleBlendMode = .add
        e.position = CGPoint(x: p.x, y: -p.y)
        fxLayer.addChild(e)
        e.run(.sequence([.wait(forDuration: 0.95), .removeFromParent()]))
    }

    private func ripple(at x: CGFloat, scale: CGFloat = 1) {
        let r = SKSpriteNode(texture: Art.rippleRing)
        r.size = CGSize(width: 14, height: 4.5)
        r.alpha = 0.72
        r.position = CGPoint(x: x, y: -(waterY + 1.5))
        fxLayer.addChild(r)
        let targetScale = 5.4 * scale
        r.run(.sequence([
            .group([
                .scaleX(to: targetScale, y: targetScale * 0.85, duration: 0.92),
                .fadeOut(withDuration: 0.92)
            ]),
            .removeFromParent()
        ]))
    }

    private func bubbles(at p: CGPoint, count: Int, spread: CGFloat) {
        let e = SKEmitterNode()
        e.particleTexture = Art.bubble
        e.numParticlesToEmit = count
        e.particleBirthRate = 260
        e.particleLifetime = 1.55
        e.particlePositionRange = CGVector(dx: spread, dy: spread * 0.38)
        e.emissionAngle = .pi / 2
        e.emissionAngleRange = 0.34
        e.particleSpeed = 72
        e.particleSpeedRange = 50
        e.particleScale = 0.22
        e.particleScaleRange = 0.14
        e.particleAlpha = 0.82
        e.particleAlphaSpeed = -0.55
        e.position = CGPoint(x: p.x, y: -p.y)
        fxLayer.addChild(e)
        e.run(.sequence([.wait(forDuration: 2.0), .removeFromParent()]))
    }

    private func siltPuff(at p: CGPoint) {
        let e = SKEmitterNode()
        e.particleTexture = Art.softGlow
        e.numParticlesToEmit = 7
        e.particleBirthRate = 80
        e.particleLifetime = 1.45
        e.particlePositionRange = CGVector(dx: 14, dy: 6)
        e.emissionAngle = .pi / 2
        e.emissionAngleRange = .pi * 1.1
        e.particleSpeed = 14
        e.particleSpeedRange = 10
        e.yAcceleration = -6
        e.particleScale = 0.18 * scaleK
        e.particleScaleSpeed = 0.14
        e.particleAlpha = 0.24
        e.particleAlphaSpeed = -0.17
        e.particleColor = NSColor(red: 0.45, green: 0.62, blue: 0.72, alpha: 1)
        e.particleColorBlendFactor = 1
        e.position = CGPoint(x: p.x, y: -p.y)
        fxLayer.addChild(e)
        e.run(.sequence([.wait(forDuration: 1.7), .removeFromParent()]))
    }

    private func feathers(at p: CGPoint) {
        for i in 0..<2 {
            let f = SKSpriteNode(texture: Art.feather)
            f.size = CGSize(width: 9 * max(scaleK, 0.85), height: 4.5 * max(scaleK, 0.85))
            let startX = p.x + CGFloat(i == 0 ? -5 : 6)
            let startY = p.y + CGFloat(i) * 3
            f.position = CGPoint(x: startX, y: -startY)
            f.alpha = 0.88
            f.zRotation = i == 0 ? 0.35 : -0.4
            fxLayer.addChild(f)
            let dir: CGFloat = i == 0 ? -1 : 1
            let dropDist = max(28, waterY - startY)
            let leg1 = min(dropDist * 0.45, 36)
            let leg2 = max(14, dropDist - leg1)
            let sway1 = SKAction.group([
                .moveBy(x: dir * 13, y: -leg1, duration: 0.72),
                .rotate(byAngle: -dir * 0.55, duration: 0.72)
            ])
            sway1.timingMode = .easeInEaseOut
            let sway2 = SKAction.group([
                .moveBy(x: -dir * 10, y: -leg2, duration: 0.88),
                .rotate(byAngle: dir * 0.65, duration: 0.88)
            ])
            sway2.timingMode = .easeInEaseOut
            let landX = startX + dir * 3
            let touchWater = SKAction.run { [weak self] in
                guard let self, startY < self.waterY else { return }
                self.waterSurface.impulse(atWorldX: landX, velocity: 22, radius: 14)
                self.ripple(at: landX, scale: 0.45)
            }
            f.run(.sequence([
                .wait(forDuration: Double(i) * 0.14),
                sway1,
                sway2,
                touchWater,
                .fadeOut(withDuration: 0.32),
                .removeFromParent()
            ]))
        }
    }

    private func shake(_ amount: CGFloat) { shakeAmount = max(shakeAmount, amount) }


    // MARK: frame

    override func update(_ currentTime: TimeInterval) {
        let dt = lastTime == 0 ? 1 / 60 : min(1 / 20, max(0, currentTime - lastTime))   // a calm sea runs at 30fps
        lastTime = currentTime; clock += dt

        // Read-only Optical Tide Scrub elastic spring-back (scoped strictly to the full window chart!)
        let previewDays: Double
        if mode == .chart {
            if !model.previewScrubbing && model.previewDaysOffset > 0 {
                let next = model.previewDaysOffset * exp(-dt * 9.5)
                model.previewDaysOffset = next < 0.08 ? 0 : next
            }
            previewDays = max(0, model.previewDaysOffset)
        } else {
            previewDays = 0
        }
        let realNow = Date()
        let renderNow = previewDays > 0.01 ? realNow.addingTimeInterval(previewDays * 86_400) : realNow

        // Manual Sonar Ping triggered from the full window's Ship's Log bridge button (chart-only, never delayed into popup!)
        if mode == .chart && model.sonarPingSeq != lastSonarSeq {
            lastSonarSeq = model.sonarPingSeq
            if isSceneVisible { fireSonarPing() }
        }

        // Periodically refresh time-of-day sky mood (every 30s)
        if clock - lastMoodCheck > 30 {
            lastMoodCheck = clock
            let freshMood = SkyMood.forDate(realNow)
            if freshMood != currentMood {
                currentMood = freshMood
                buildBackdrop()
                buildOverlay()
                updateSurface(force: true)
            }
        }

        if mode == .popup {
            let reach = Self.popupTimedHeight(reach: reachOverride ?? Self.popupReachDays)
            if reach != popupTimedH {
                popupTimedH = reach; lastLayoutSize = .zero
                if rulerGrab == nil { needsDeepRebuild = true }   // the seabed follows once the ruler is let go
            }
        }
        let things = model.things
        let lay = layoutIfNeeded(things, now: renderNow, liveNow: realNow, previewDays: previewDays, draft: captureHere ? model.draft : nil)
        if needsDeepRebuild {
            // The Still Deep grew or shrank: the seabed and everything placed against it moves with it.
            needsDeepRebuild = false
            buildBackdrop(); buildOverlay(); updateSurface(force: true)
        }
        let refreshSub = (clock - lastSubLabelRefresh) > 5
        if refreshSub { lastSubLabelRefresh = clock }

        if !subHomed && W > 60 {
            sub.home(x: dockX, y: subY)
            subHomed = true
            publishHatch()
        }
        if captureHere && mode == .popup && depthMode == .under && camAnim == nil { breach(playCue: false) }
        if let script = ScrollScript.shared { script.tick(scene: self, clock: clock) }
        updateCamera(dt)
        let targetStorm = CGFloat(lay.storm.filter { !model.isCloudHidden($0.key) }.values.max() ?? 0)
        smoothedStorm += (targetStorm - smoothedStorm) * min(1, CGFloat(dt) * 2.5)
        updateSurface(dt: dt, storminess: smoothedStorm)

        // Diving submarine follows exploration depth smoothly (stays at classic shallow dock at the surface)
        let subTargetY: CGFloat
        if mode == .popup {
            subTargetY = (depthMode == .under && !captureHere)
                ? min(bottomY - 58, max(subY, camY + H * 0.58))
                : subY
        } else {
            if camY > 12 {
                let viewAnchor = min(H - 64, max(180, H * 0.56))
                subTargetY = min(bottomY - 58, max(subY, camY + viewAnchor))
            } else {
                subTargetY = subY
            }
        }

        let subHalfW: CGFloat = 38 * abs(sub.xScale)
        let subMinX = leftBound + subHalfW
        let subMaxX = rightBound - subHalfW
        let subDepthFraction = min(1, max(0, (sub.y - subY) / max(120, thermoY - subY)))
        let subSwellY = (waterSurface.height(atWorldX: sub.x) - waterY) * 0.42 * max(0, 1 - subDepthFraction * 2)
        let subSwellSlope = waterSurface.slope(atWorldX: sub.x)
        let aim = headlampAim
        // In a scrolled chart, even while capture is open, dock in the clearest horizontal lane at subTargetY so the
        // open hatch never parks directly on top of a deep buoy.
        let useClearLane = !captureHere || (mode == .chart && camY > 12)
        let lane = useClearLane
            ? clearSubLane(aroundY: subTargetY, minX: subMinX, maxX: subMaxX, hullHalfW: subHalfW)
            : (homeX: dockX, patrolHalf: 0)
        let lampHomeY = aim.followsBuoy
            ? min(bottomY - 58, max(subY, aim.point?.y ?? subTargetY))
            : subTargetY
        sub.update(clock: clock, dt: dt, docked: captureHere, homeX: lane.homeX, homeY: lampHomeY,
                   patrolHalfWidth: captureHere ? 0 : lane.patrolHalf, minX: subMinX, maxX: subMaxX,
                   swellOffset: subSwellY, swellSlope: subSwellSlope,
                   depthFraction: subDepthFraction,
                   aimPoint: aim.point, followsBuoy: aim.followsBuoy,
                   dragFathom: dragFathom)
        // Softly dim the hull when a dense sea forces any item or label to overlap the sub, keeping items highest-contrast
        let subScale = abs(sub.xScale)
        let subRect = CGRect(x: sub.x - 42 * subScale, y: sub.y - 24 * subScale, width: 84 * subScale, height: 48 * subScale)
        var subOverlapsItem = false
        if !captureHere {
            for node in nodes.values where !node.leaving && !node.carried && !node.isHidden {
                let bodyRect = CGRect(x: node.x - node.r - 4, y: node.y - node.r * 1.4, width: (node.r + 4) * 2, height: node.r * 2.4)
                if subRect.intersects(bodyRect) || (node.titleVisible && subRect.intersects(node.labelWorldRect())) {
                    subOverlapsItem = true
                    break
                }
            }
        }
        let targetSubAlpha: CGFloat = subOverlapsItem ? 0.48 : 1.0
        if abs(sub.alpha - targetSubAlpha) > 0.005 {
            sub.alpha += (targetSubAlpha - sub.alpha) * min(1, CGFloat(dt) * 8)
        } else {
            sub.alpha = targetSubAlpha
        }
        // In the full window chart, anchor the capture box to the submarine's rendered hatch lid in screen space;
        // in the popup, keep the steady surface dock anchor so opening from underwater never jumps after breaching.
        if mode == .chart {
            if captureHere {
                let lid = sub.hatchWorld
                let liveHatch = CGPoint(x: lid.x, y: lid.y - camY)
                if hypot(lastPublishedHatch.x - liveHatch.x, lastPublishedHatch.y - liveHatch.y) > 0.5 {
                    publishHatch(screenPoint: liveHatch)
                }
            } else {
                let resting = CGPoint(x: dockX, y: subY - 20 * abs(sub.yScale))
                if hypot(lastPublishedHatch.x - resting.x, lastPublishedHatch.y - resting.y) > 1 {
                    publishHatch()
                }
            }
        }
        updateAmbient(dt)
        reconcile(things, layout: lay, now: renderNow)
        updateOutings(things, layout: lay, previewing: previewDays > 0.01)
        sonarFX.update(dt: dt, nodes: nodes)
        planktonWake.update(dt: dt)

        // Subtle tactile Thermocline & 1-day horizon crossing detents
        checkDepthCrossings(scrolling: false)
        updateOneDayHorizon(dt: dt)

        let grabbedID = grab?.moved == true ? grab?.id : nil
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        dragFathom = nil

        // Cache Sonar Find match set whenever query or items change (O(1) set lookup per frame)
        let sonarQuery = mode == .chart ? model.sonarQuery.trimmingCharacters(in: .whitespaces) : ""
        let sonarQueryChanged = sonarQuery != cachedSonarQuery
        if sonarQueryChanged || things != cachedSonarThings || model.descriptions != cachedSonarDescriptions {
            cachedSonarDescriptions = model.descriptions
            cachedSonarQuery = sonarQuery
            cachedSonarThings = things
            if sonarQuery.isEmpty {
                cachedSonarMatches.removeAll(keepingCapacity: true)
            } else {
                var matches = Set<UUID>()
                for item in things where item.title.localizedCaseInsensitiveContains(sonarQuery) || item.notes.localizedCaseInsensitiveContains(sonarQuery) || model.description(item.id).localizedCaseInsensitiveContains(sonarQuery) {
                    matches.insert(item.id)
                }
                cachedSonarMatches = matches
            }
        }

        let lens = sub.bowLensWorld
        let beamAng = sub.beamWorldAngle
        let beamRange = 175 * (1 + subDepthFraction * 0.72) * abs(sub.xScale)
        let beamActive = sub.isBeamBright && !captureHere

        let spacingBands = SpacingBands(Array(nodes.values))
        for t in things {
            guard let node = nodes[t.id], !node.leaving else { continue }
            defer { spacingBands.update(node) }
            let meta = model.deadlineMeta(for: t)
            let up = lay.isUp[t.id] ?? Sea.isUp(t, meta: meta, now: renderNow)
            let realUp = previewDays > 0.01 ? Sea.isUp(t, meta: meta, now: realNow) : up
            node.wasUp = realUp
            let r = radius(t, k: lay.k, up: up)
            let isSelected = model.selectedID == t.id
            if node.id != grabbedID, node.drifting { node.drifting = false; node.alpha = 1 }
            node.titleTucked = (node.id == grabbedID && node.kind == .task) || (lay.hiddenSurfaceTitles.contains(t.id) && model.selectedID != t.id && hoveredID != t.id)
            let grouped = grabbedID != nil && grab?.movingPair?.stack.members.contains(t.id) == true
            node.glowGold = grouped || (node.id == grabbedID && bird.state == .ready && bird.targetID == node.id)
            let isHovered = hoveredID == t.id
            let maxW = lay.labelMaxW[t.id] ?? usableWidth
            let stack = lay.stackOf[t.id]
            let storm = stack?.bottom == t.id ? stack?.members.compactMap { lay.storm[$0] }.max() : lay.storm[t.id]
            let raining = stack?.bottom == t.id
                ? (stack?.members.contains { lay.raining[$0] == true } ?? false)
                : (lay.raining[t.id] ?? false)
            let subText: String = (isSelected || refreshSub) ? subLabel(t, up: up, now: renderNow) : node.cachedSubText
            let depthNorm: CGFloat = lay.depthNorm[t.id] ?? 0
            node.apply(t, up: up, r: r, depthNorm: depthNorm, nightSky: currentMood.isNight,
                       selected: isSelected, expanded: !captureHere && (isSelected || isHovered) && t.id != grabbedID,
                       maxLabelWidth: maxW, visibleWidth: usableWidth,
                       storm: storm, raining: raining, sub: subText, buoyTitle: lay.buoyTitles[t.id],
                       description: model.description(t.id))
            if node.carried { continue }
            node.labelNudge = up ? (lay.restX[t.id] ?? node.x) - node.x + (lay.titleNudge[t.id] ?? 0) : 0
            if let drop = lay.titleDrop[t.id], drop > 0, lay.stackOf[t.id] == nil {
                node.placeBuoyTitle(top: BuoyLayout.titleTop(radius: r) + drop)
            }
            let target = rest(t, x: lay.restX[t.id] ?? W / 2, r: r, now: renderNow, phase: node.phase, ideaSwim: lay.ideaSwim, cachedUp: up, cachedFathom: lay.fathom[t.id])
            if let birth = node.birth {
                // Beat 1-2: the bay door opens and it squeezes out under the hull, tiny, then pops to full size.
                let age = clock - birth, bay = sub.bay
                if age < 0 { node.isHidden = true; node.x = bay.x; node.y = bay.y; continue }
                node.isHidden = false
                if !node.bayOpened {
                    node.bayOpened = true
                    sub.openBay(flash: node.fromHatch ? 0.24 : 1)
                    if !node.fromHatch || !reduceMotion { bubbles(at: bay, count: node.fromHatch ? 6 : 9, spread: 10) }
                    if !node.fromHatch { shake(1.2) }
                }
                if age < 0.45 {
                    let p = CGFloat(age / 0.45)
                    node.x = bay.x; node.y = bay.y + p * (8 + r * 0.7); node.vx = 0; node.vy = 0
                    node.popScale = node.fromHatch
                        ? (reduceMotion ? 1 : 0.28 + 0.72 * (1 - pow(1 - p, 3) + 0.06 * sin(p * .pi)))
                        : 0.15 + 0.85 * Self.easeOutBack(p)
                    node.unfurl = node.kind == .idea ? p * 0.3 : 1
                    node.draw(clock: clock, onSurface: false, waveSlope: 0)
                    node.clampLabels(leftBound: leftBound, rightBound: rightBound)
                    node.cloud.alpha = 0
                    continue
                }
                // Release from the bay into the item's normal motion.
                node.birth = nil; node.popScale = 1; node.traveling = true; node.travelStart = clock
                node.vy = up ? -50 : 40; node.vx = -sub.facingSign * 30
                node.trail.particleBirthRate = node.kind == .idea ? 12 : 22
                if !node.fromHatch || !reduceMotion { sub.release(strength: node.fromHatch ? 0.24 : 1) }
            }
            var a = CGVector.zero
            let under = node.y > waterY
            if node.id == grabbedID, var g = grab {
                var p = CGPoint(x: worldPointer.x - g.offset.dx, y: worldPointer.y - g.offset.dy)
                p.y = max(p.y, dragTop)                                    // the bird always stays in view
                let overCradle = node.kind == .task && g.movingPair == nil && hoverCandidate?.ok == true
                if node.kind == .task && g.attached && !overCradle {
                    let lift = waterY - p.y
                    if lift > 0 { p.y = waterY - min(lift * 0.22, 14); if lift > detachLift { g.attached = false; grab = g; node.vy -= 260; splash(at: node.x, power: 260) } }
                }
                if overCradle, let target = hoverCandidate?.target, let lower = nodes[target] {
                    // Held over a buoy that can take it: rise and hover just above the cradle, ready to drop.
                    let seat = lower.y - BuoyLayout.lift(top: node.r, bottom: lower.r)
                    p = CGPoint(x: lower.x + (p.x - lower.x) * 0.2, y: seat - 14 + CGFloat(sin(clock * 6)) * 1.5)
                }
                if node.kind == .idea && p.y < waterY + 12 && p.y > waterY - 24 {
                    // Gentle surface-tension resistance before an idea breaches into a task buoy
                    let pull = waterY + 12 - p.y
                    p.y = waterY + 12 - pull * 0.62
                }
                if node.kind == .idea && node.y < waterY + 38 {
                    let charge = min(1, max(0, (waterY + 38 - node.y) / 42))
                    node.breachCharge += (charge - node.breachCharge) * min(1, CGFloat(dt) * 14)
                    if node.breachCharge > 0.45 && CGFloat.random(in: 0...1) < 0.24 {
                        bubbles(at: CGPoint(x: node.x, y: node.y), count: 1, spread: 8)
                    }
                } else if node.breachCharge > 0.005 {
                    node.breachCharge *= CGFloat(pow(0.002, dt))
                } else {
                    node.breachCharge = 0
                }
                if let due = t.due {
                    let maxUntil = Sea.hasTime(t, meta: meta)
                        ? due.timeIntervalSince(realNow) / 86_400
                        : Sea.surfaceAnchor(for: due).timeIntervalSince(realNow) / 86_400
                    let maxY = maxUntil > 0.02 ? deepY(fathom: Sea.fathom(days: maxUntil)) : waterY
                    if p.y > maxY {
                        let over = p.y - maxY
                        p.y = maxY + min(over * 0.18, 16)
                    }
                }
                let k = (node.kind == .task ? 260 : 200) / node.m
                a.dx += (p.x - node.x) * k; a.dy += (p.y - node.y) * k
                if node.kind == .task && under { a.dy -= min(1, (node.y - waterY) / 50) * 520 / node.m }   // the water pushes back
                node.drifting = g.movingPair == nil && (pointer.x < -6 || pointer.x > W + 6)
                node.alpha = node.drifting ? 0.45 : 1
                let overSea = pointer.x >= -6 && pointer.x <= W + 6
                taskInSky = node.kind == .task && depthMode == .above && overSea && inSky(p.y, was: taskInSky)
                if taskInSky {
                    let perch = g.movingPair.flatMap { nodes[$0.stack.top] } ?? node
                    if bird.state == .away || bird.state == .retreat || bird.targetID != perch.id {
                        bird.size = g.movingPair == nil ? 1 : 1.55
                        bird.approach(perch, from: clock)
                    }
                    let p: CGFloat = bird.state == .approach ? CGFloat(min(1, (clock - bird.start) / 2)) : 0
                    a.dx += CGFloat.random(in: -0.5...0.5) * 2800 * p; a.dy += CGFloat.random(in: -0.5...0.5) * 1900 * p
                } else if bird.state == .approach || bird.state == .ready { bird.retreat(from: clock) }
                let damp: CGFloat = under ? 9 : 6
                a.dx -= node.vx * damp; a.dy -= node.vy * damp
                let dropY = max(dragTop, g.startNodeY + (worldPointer.y - g.startPointerY))   // exactly what release will write
                if g.movingPair == nil && under && !(node.kind == .idea && dropY < mindsY + 18) && dropY > waterY + 22 && node.y > waterY + 22 {
                    let f = fathom(atDeepY: dropY)
                    dragFathom = f
                    let dragBelow = f >= 1.0
                    if let prevBelow = wasDragBelowThermocline, prevBelow != dragBelow {
                        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                        thermoclineBand.pulse()
                    }
                    wasDragBelowThermocline = dragBelow
                } else {
                    wasDragBelowThermocline = nil
                }
            } else if node.falling {
                a.dy += 1100; a.dx -= node.vx * 1.5
                if node.y >= waveY(node.x, clock) - r * 0.18 && node.vy > 0 {
                    node.falling = false; splash(at: node.x, power: min(420, node.vy)); node.vy *= 0.25
                    // Always evaluate landing persistence against real time, never Tide Scrub preview state!
                    let cueIsCurrent = fallingWithCue.remove(t.id) != nil && isSceneVisible
                    if !realUp { model.moveWithSurfaceCue(t.id, playCue: cueIsCurrent) { Sea.surface(&$0) } }
                }
            } else if node.traveling {
                // Beat 4: the journey. Hauled items rocket smoothly up; buoys race up or sway down; blooms swim in pulses.
                let dir: CGFloat = target.y < node.y ? -1 : 1
                if node.hauling && dir < 0 {
                    a.dy -= 680 + CGFloat(t.buoyancy) * 320
                    a.dy -= node.vy * 1.45
                    a.dx += CGFloat(sin(clock * 4.5 + node.phase)) * 45
                    node.unfurl = min(1, node.unfurl + CGFloat(dt) * 1.8)
                } else if node.kind == .task {
                    if dir < 0 { a.dy -= 420 + CGFloat(t.buoyancy) * 420; a.dy -= node.vy * 1.4 }
                    else { a.dy += 320; a.dy -= node.vy * 2.4; a.dx += CGFloat(sin(clock * 3.2 + node.phase)) * 110 }
                } else {
                    let beat = (clock - node.travelStart).truncatingRemainder(dividingBy: 0.62)
                    if beat < dt * 1.5 && !node.pulsedThisBeat { node.vy += dir * 170; node.pulseKick = 1; node.pulsedThisBeat = true }
                    if beat > 0.2 { node.pulsedThisBeat = false }
                    a.dy -= node.vy * 2.6
                    node.unfurl = min(1, node.unfurl + CGFloat(dt) * 1.4)
                }
                a.dx += (target.x - node.x) * 1.6 - node.vx * 1.6
                let arrived = dir < 0 ? node.y <= target.y + 2 : node.y >= target.y - 2
                if arrived || clock - node.travelStart > 7 {
                    node.traveling = false; node.hauling = false; node.trail.particleBirthRate = 0; node.unfurl = 1
                    if node.kind == .task && dir < 0 && up { ripple(at: node.x, scale: 1.4) }
                    else if !up && depthNorm > 0.55 { siltPuff(at: CGPoint(x: node.x, y: node.y)) }
                }
            } else {
                if node.kind == .idea, let nervous = nervousMotion(node) {
                    a = nervous   // a floater that has noticed you moves on its nerves, not toward its rest
                } else {
                    let k: CGFloat = node.kind == .task && up ? 38 : (node.kind == .task ? 14 : 6)
                    a.dx += (target.x - node.x) * k; a.dy += (target.y - node.y) * k
                    let damp: CGFloat = under ? (node.kind == .task ? 6.5 : 3) : 4
                    a.dx -= node.vx * damp; a.dy -= node.vy * damp
                }
                if node.kind == .task && up && depthMode == .above { a.dy += min(1, press / plungeAt) * 260 }   // the surface sags under your scroll
            }
            // spacing: floats nudge sideways on the surface, everything underwater keeps label-aware distance
            let bandH: CGFloat = mode == .popup ? 52 : 42
            spacingBands.maxRadius = max(spacingBands.maxRadius, node.r)
            let neighbors: [ThingNode] = up ? (node.kind == .idea ? spacingBands.nodes : [])
                : (under ? spacingBands.nearby(node, bandHeight: bandH, scale: scaleK) : [])
            for other in neighbors where other !== node && !other.leaving && !other.carried {
                let otherUp = lay.isUp[other.id] ?? other.wasUp
                if node.kind == .task && up && other.kind == .task && otherUp {
                    // Surfaced buoys have assigned slots. Let the held buoy pass
                    // over a neighbor so it can be deliberately stacked there.
                    continue
                } else if node.kind == .idea && up && other.kind == .idea && otherUp {
                    let dx = node.x - other.x
                    let minGap = max(node.r + other.r + 14, (node.restLabelWidth + other.restLabelWidth) / 2 + 10)
                    if abs(dx) < minGap { a.dx += (minGap - abs(dx)) * (dx >= 0 ? 1 : -1) * 14 / node.m }
                } else if !up && !otherUp && under && other.y > waterY {
                    let dx = node.x - other.x, dy = node.y - other.y
                    if abs(dy) < bandH {
                        let minXGap = max(node.r + other.r + 14 * scaleK, (node.restLabelWidth + other.restLabelWidth) / 2 + 10)
                        if abs(dx) < minXGap {
                            let dir: CGFloat = dx == 0 ? (node.id.uuidString < other.id.uuidString ? -1 : 1) : (dx > 0 ? 1 : -1)
                            a.dx += (minXGap - abs(dx)) * dir * 16 / node.m
                        }
                    }
                    let dd = max(1, hypot(dx, dy)), bodyGap = node.r + other.r + 10 * scaleK
                    if dd < bodyGap { let f = (bodyGap - dd) * 10 / node.m; a.dx += dx / dd * f; a.dy += dy / dd * f * 0.35 }
                }
            }
            if node.id != grabbedID && node.breachCharge > 0 {
                node.breachCharge = node.breachCharge > 0.01 ? node.breachCharge * CGFloat(pow(0.002, dt)) : 0
            }

            // Headlamp cone illumination: wakes dormant deep creatures and catches warm brass glints on deep buoys
            var targetLit: CGFloat = 0
            if beamActive && !up && node.y > waterY {
                let dx = node.x - lens.x, dy = node.y - lens.y
                let dist = hypot(dx, dy)
                if dist < beamRange && dist > 6 {
                    let itemAng = atan2(dy, dx)
                    let diff = abs(atan2(sin(itemAng - beamAng), cos(itemAng - beamAng)))
                    let halfCone: CGFloat = 0.44
                    if diff < halfCone {
                        let radial = pow(max(0, 1 - dist / beamRange), 1.1)
                        let angular = pow(max(0, 1 - diff / halfCone), 1.4)
                        targetLit = min(1, radial * angular * (1.25 + subDepthFraction * 0.55))
                    }
                }
            }
            if let fright = frightGlow[t.id] {
                // One glow of fright, fading.
                targetLit = max(targetLit, fright)
                let next = fright * CGFloat(exp(-dt * 1.8))
                frightGlow[t.id] = next < 0.02 ? nil : next
            }
            if abs(targetLit - node.illumination) > 0.004 {
                node.illumination += (targetLit - node.illumination) * min(1, CGFloat(dt) * 8)
            } else {
                node.illumination = targetLit
            }

            // Sonar Find Lock dimming/echo (full window only; O(1) cached match lookup)
            if sonarQuery.isEmpty {
                if node.searchFade < 0.995 {
                    node.searchFade += (1 - node.searchFade) * min(1, CGFloat(dt) * 10)
                } else {
                    node.searchFade = 1
                }
            } else {
                let matched = cachedSonarMatches.contains(t.id)
                let wantFade: CGFloat = matched ? 1.0 : 0.22
                node.searchFade += (wantFade - node.searchFade) * min(1, CGFloat(dt) * 10)
                if sonarQueryChanged && matched { node.triggerSonarEcho() }
            }

            node.pulseKick *= CGFloat(pow(0.01, dt))
            if node.sonarEcho > 0.01 {
                node.sonarEcho *= CGFloat(pow(0.06, dt))
            } else if node.sonarEcho > 0 {
                node.sonarEcho = 0
            }
            let before = node.y
            node.vx += a.dx * dt; node.vy += a.dy * dt; node.x += node.vx * dt; node.y += node.vy * dt
            if node.id != grabbedID && !node.falling {
                let lo = leftBound + node.r + 4, hi = max(lo, rightBound - node.r - 4)
                node.x = min(max(node.x, lo), hi)
            }
            if (before < waterY) != (node.y < waterY) && !(node.id == grabbedID && grab?.attached == true) {
                if abs(node.vy) > 90 {
                    splash(at: node.x, power: abs(node.vy))
                } else if abs(node.vy) > 18 {
                    waterSurface.impulse(atWorldX: node.x, velocity: max(-95, min(95, node.vy * 0.85)), radius: max(16, node.r * 1.2))
                }
            }
            let isHeld = node.id == grabbedID
            if isHeld || node.grip > 0 {
                let target: CGFloat = isHeld && !reduceMotion ? 1 : 0
                node.grip = reduceMotion ? 0 : node.grip + (target - node.grip) * (1 - CGFloat(exp(-dt * 25)))
                if node.grip < 0.01 { node.grip = 0 }
            }
            node.draw(clock: clock, onSurface: up && node.kind == .task && !isHeld, waveSlope: waterSurface.slope(atWorldX: node.x))
            node.clampLabels(leftBound: leftBound, rightBound: rightBound)
            let shareCloud = stack?.top == t.id && grabbedID != t.id
            let cloudHidden = stack?.bottom == t.id
                ? (stack?.members.allSatisfy { model.isCloudHidden($0) } ?? false)
                : model.isCloudHidden(t.id)
            if var dis = cloudDismissing[t.id] {
                node.cloud.position.x += dis.vel.dx * CGFloat(dt)
                node.cloud.position.y -= dis.vel.dy * CGFloat(dt)
                dis.alpha = max(0, dis.alpha - CGFloat(dt) * 2.8)
                node.cloud.alpha = dis.alpha
                node.cloud.isHidden = dis.alpha < 0.01
                if dis.alpha < 0.01 {
                    cloudDismissing.removeValue(forKey: t.id)
                    cloudOffsets.removeValue(forKey: t.id)
                } else {
                    cloudDismissing[t.id] = dis
                }
            } else if cloudHidden {
                let nextAlpha = max(0, node.cloud.alpha - CGFloat(dt) * 5.0)
                node.cloud.alpha = nextAlpha
                node.cloud.isHidden = nextAlpha < 0.01
                cloudOffsets.removeValue(forKey: t.id)
            } else {
                var off = cloudOffsets[t.id] ?? .zero
                if cloudGrab?.id != t.id && (clock - (lastCloudScrollAt[t.id] ?? -99)) > 0.18 {
                    let decay = CGFloat(exp(-dt * 7.0))
                    off.x *= decay; off.y *= decay
                    if hypot(off.x, off.y) < 0.5 { off = .zero; cloudOffsets.removeValue(forKey: t.id) }
                    else { cloudOffsets[t.id] = off }
                }
                let restCloudX = node.x + off.x
                let restCloudY = waterY - cloudOffset - CGFloat(storm ?? 0) * 10 + CGFloat(sin(clock * 0.6 + node.phase)) * 1.6 + off.y
                let follow: CGFloat = cloudGrab?.id == t.id || hypot(off.x, off.y) > 1 ? 0.38 : 0.06
                node.cloud.position = CGPoint(x: node.cloud.position.x + (restCloudX - node.cloud.position.x) * follow,
                                              y: -restCloudY)
                let pushFade: CGFloat = max(0.32, 1 - hypot(off.x, off.y) / 110)
                let baseCloudAlpha: CGFloat = (up && node.kind == .task && t.due != nil && !node.falling && !shareCloud)
                    ? (node.id == grabbedID ? 0.3 : pushFade) : 0
                let cloudAlpha = baseCloudAlpha * node.searchFade
                node.cloud.isHidden = cloudAlpha < 0.01
                node.cloud.alpha = cloudAlpha
            }
        }

        positionBuoyStacks(lay, dt: CGFloat(dt))
        fadeCoveredTitles()
        drawLeaders(lay)
        updateRuler(dt: dt)

        if let grabbedID, let node = nodes[grabbedID], !node.isHidden, !node.leaving, !node.carried, isSceneVisible {
            sub.towReady = canTow(node)
        } else {
            sub.towReady = false
        }

        drawGhost(now: renderNow, layout: lay)
        if isSceneVisible {
            if !model.pendingSettles.isEmpty {
                let ids = model.pendingSettles
                for id in ids {
                    if let node = nodes[id], !node.leaving {
                        if let idx = model.pendingSettles.firstIndex(of: id) { model.pendingSettles.remove(at: idx) }
                        node.isHidden = false
                        node.popScale = 1
                        node.position = CGPoint(x: node.x, y: -node.y)
                        startCarry(node)
                    }
                }
            }
            if !model.pendingDrifts.isEmpty {
                let ids = model.pendingDrifts
                for id in ids {
                    if let node = nodes[id], !node.leaving {
                        if let idx = model.pendingDrifts.firstIndex(of: id) { model.pendingDrifts.remove(at: idx) }
                        letDrift(node)
                    }
                }
            }
        }
        updateBird(dt: dt)
        updateSharks()
        updateQuietDrifts()
        updateBottle(dt: dt, layout: lay)
        if mode == .chart, let id = model.revealID {
            if !model.things.contains(where: { $0.id == id }) { model.revealID = nil }
            else if isSceneVisible, let node = nodes[id], !node.leaving {
                model.revealID = nil
                revealing = (id, clock + 1.1)
                node.triggerSonarEcho(); node.pulseKick = 1
                let p = CGPoint(x: node.x, y: node.y), r = node.r
                run(.sequence([.wait(forDuration: 0.4), .run { [weak self] in self?.selectBurst(at: p, radius: r) }]))
            }
        }
        updateFrameRate()

        shakeAmount *= CGFloat(pow(0.02, dt))
        if shakeAmount > 0.02 {
            shakeNode.position = CGPoint(x: CGFloat.random(in: -0.5...0.5) * shakeAmount, y: CGFloat.random(in: -0.5...0.5) * shakeAmount)
        } else if shakeNode.position != .zero {
            shakeNode.position = .zero
        }
    }

    private func updateFrameRate() {
        guard let view else { return }
        // Anything that left the sea by a path that didn't tidy up after itself is forgotten here.
        if (!nerves.isEmpty || !frightGlow.isEmpty), nerves.keys.contains(where: { nodes[$0] == nil }) || frightGlow.keys.contains(where: { nodes[$0] == nil }) {
            for id in Set(nerves.keys).union(frightGlow.keys) where nodes[id] == nil { forgetFloater(id) }
        }
        let previewActive = mode == .chart && model.previewDaysOffset > 0.01
        let busy = clock - lastActive < 2.5 || grab != nil || cloudGrab != nil || !cloudDismissing.isEmpty || !cloudOffsets.isEmpty || camAnim != nil || abs(camV) > 2 || press > 1
            || captureHere || bird.state != .away || bottleBird.state != .away || bottleGrab != nil || revealing != nil || !frightGlow.isEmpty || nerves.values.contains { switch $0 { case .noticing, .fleeing: return true; default: return false } } || !carries.isEmpty || !sharks.isEmpty || !quietDrifts.isEmpty || shakeAmount > 0.05
            || waterSurface.isActive || thermoclineBand.isActive
            || sonarFX.isActive || planktonWake.isActive || abs(sub.vy) > 18 || previewActive
            || nodes.count < model.things.count
            || nodes.values.contains { $0.traveling || $0.birth != nil || $0.leaving || $0.sonarEcho > 0.02 }
        let fps = busy ? 60 : 30
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
    }

    private func updateBottle(dt: TimeInterval, layout lay: Layout) {
        let tips = Tips.shared
        let held = bottleGrab?.moved == true
        let want = mode == .popup && (tips.current != nil || bottleThrown) && (!captureHere || held || bottleThrown)
        let targetAlpha: CGFloat = want ? 1 : 0
        if bottle.alpha != targetAlpha { bottle.alpha += (targetAlpha - bottle.alpha) * min(1, CGFloat(dt) * 5); if abs(bottle.alpha - targetAlpha) < 0.01 { bottle.alpha = targetAlpha } }
        // A bird is on its way with the bottle, or circling in for one held up in the sky.
        // One glow owner at a time: the main bird, then any carrying bird, then this one.
        if bottleBird.state != .away {
        bottleBird.update(clock: clock, nodes: [bottlePerch.id: bottlePerch], skyGlow: bird.state == .away && carries.isEmpty ? skyGlow : nil) { [weak self] _ in
            guard let self else { return }
            self.bottleThrown = false
            self.bottle.alpha = 0; self.bottle.setScale(1); self.bottleX = -1
            Tips.shared.thrownToBirds(self.thrownTip)
            self.thrownTip = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let self, self.model.popupVisible else { return }
                Tips.shared.evaluate(self.model)
            }
        } onReady: { [weak self] in
            self?.shake(1.8)
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        }
        if bottleThrown { bottle.zRotation *= CGFloat(pow(0.1, dt)); return }
        // A hold can't outlive the bottle, and a bird never waits for a bottle nobody is holding.
        if !want || !model.popupVisible { bottleGrab = nil }
        if bottleGrab?.moved != true && (bottleBird.state == .approach || bottleBird.state == .ready) { bottleBird.retreat(from: clock) }
        guard bottle.alpha > 0 else { bottleX = -1; return }
        if let g = bottleGrab, g.moved {
            // Held up by the pointer: it swings a little, and once it's high in the sky a bird comes for it.
            let p = CGPoint(x: min(max(worldPointer.x - g.offset.dx, leftBound + 26), rightBound - 26),
                            y: min(max(dragTop, worldPointer.y - g.offset.dy), waterY + 40))   // it stays in the sea
            let vx = (p.x - bottlePerch.x) * 0.35
            bottlePerch.x += vx; bottlePerch.y += (p.y - bottlePerch.y) * 0.35
            if bottleBird.state == .approach {
                let q = CGFloat(min(1, (clock - bottleBird.start) / 2))
                bottlePerch.x += CGFloat.random(in: -1...1) * 1.6 * q; bottlePerch.y += CGFloat.random(in: -1...1) * 1.1 * q
            }
            bottle.position = CGPoint(x: bottlePerch.x, y: -bottlePerch.y)
            bottle.zRotation += (max(-0.9, min(0.9, -vx * 0.08)) + 0.35 - bottle.zRotation) * min(1, CGFloat(dt) * 10)
            bottleInSky = depthMode == .above && inSky(p.y, was: bottleInSky)
            if bottleInSky {
                if bottleBird.state == .away || bottleBird.state == .retreat { bottleBird.approach(bottlePerch, from: clock) }
            } else if bottleBird.state == .approach || bottleBird.state == .ready { bottleBird.retreat(from: clock) }
            return
        }
        // Drift toward the widest gap between the buoys on the surface.
        let lo = leftBound + 26, hi = rightBound - 26
        let taken = lay.restX.filter { lay.isUp[$0.key] == true }.map(\.value).sorted()
        var edges = [lo] + taken.filter { $0 > lo && $0 < hi } + [hi]
        if edges.count < 2 { edges = [lo, hi] }
        var best = (lo + hi) / 2, widest: CGFloat = -1
        for i in 0..<(edges.count - 1) where edges[i + 1] - edges[i] > widest { widest = edges[i + 1] - edges[i]; best = (edges[i] + edges[i + 1]) / 2 }
        if bottleX < 0 { bottleX = best }
        bottleX += (best - bottleX) * min(1, CGFloat(dt) * 0.8)
        // Every few seconds, while it's still corked: a little dip, a ripple and a wiggle. Nothing more.
        if clock > nextBottleNudge {
            nextBottleNudge = clock + .random(in: 4.5...7)
            if !tips.open {
                bottleBobV += 46; bottleWiggle = 0.35
                ripple(at: bottleX, scale: 0.45)
                waterSurface.impulse(atWorldX: bottleX, velocity: 26, radius: 14)
            }
        }
        bottleBobV += (-bottleBob * 60 - bottleBobV * 7) * CGFloat(dt); bottleBob += bottleBobV * CGFloat(dt)
        bottleWiggle *= CGFloat(pow(0.04, dt))
        let slope = (waveY(bottleX + 8, clock) - waveY(bottleX - 8, clock)) / 16
        let y = waveY(bottleX, clock) - 3 + bottleBob
        bottle.position = CGPoint(x: bottleX, y: -y)
        bottlePerch.x = bottleX; bottlePerch.y = y
        bottle.zRotation = -atan(slope) * 0.9 + CGFloat(sin(clock * 1.4)) * 0.07 + bottleWiggle * CGFloat(sin(clock * 30))
        if tips.open {
            let a = CGPoint(x: bottleX, y: y - camY)
            if abs(a.x - tips.anchor.x) > 0.75 || abs(a.y - tips.anchor.y) > 0.75 { tips.anchor = a }
        }
    }

    /// Pressed on the bottle: a click unrolls (or rolls up) the tip, a drag picks the bottle up.
    private func bottleGrabStart(_ p: CGPoint) -> Bool {
        guard mode == .popup, bottleShowing, !bottleThrown, Tips.shared.current != nil, !captureHere,
              hypot(p.x - bottle.position.x, p.y + bottle.position.y) < 22 else { return false }
        bottlePerch.x = bottle.position.x; bottlePerch.y = -bottle.position.y
        bottleGrab = BottleGrab(start: pointer, offset: CGVector(dx: p.x - bottlePerch.x, dy: p.y - bottlePerch.y))
        return true
    }

    private func bottleReleased(_ g: BottleGrab) {
        let tips = Tips.shared
        guard g.moved else {
            tips.anchor = CGPoint(x: bottleX, y: -bottle.position.y - camY)
            tips.open.toggle()
            bottleBobV += 60; ripple(at: bottleX, scale: 0.6)
            waterSurface.impulse(atWorldX: bottleX, velocity: 40, radius: 16)
            return
        }
        if bottleBird.state == .ready {
            // Same as a finished task: the bird takes it away for good.
            bottleThrown = true
            thrownTip = tips.current
            tips.open = false
            bottleBird.carry(from: clock)
            feathers(at: bottleBird.currentPos); shake(2)
            return
        }
        if bottleBird.state == .approach { bottleBird.retreat(from: clock) }
        // Let go anywhere else and it drops back into the water.
        bottleX = min(max(bottlePerch.x, leftBound + 26), rightBound - 26)
        bottleBob = min(30, bottlePerch.y - (waveY(bottleX, clock) - 3)); bottleBobV = 0
        ripple(at: bottleX, scale: 0.6)
    }

    static func easeOutBack(_ p: CGFloat) -> CGFloat { let c: CGFloat = 1.9; let q = p - 1; return 1 + (c + 1) * q * q * q + c * q * q }


    private func subLabel(_ t: Thing, up: Bool, now: Date) -> String {
        let meta = model.deadlineMeta(for: t)
        if up { return t.due.map { Say.due($0, hasTime: Sea.hasTime(t, meta: meta), now: now) } ?? "" }
        if Sea.isTimeless(t) { return "Still Deep" }
        return "surfaces \(Say.span(Sea.daysUntilUp(t, meta: meta, now: now)))"
    }


    private func reconcile(_ things: [Thing], layout lay: Layout, now: Date) {
        let ids = Set(things.map(\.id))
        carries.removeAll { carry in
            guard ids.contains(carry.lead.id) || carry.lower.map({ ids.contains($0.id) }) == true else { return false }
            carry.lead.removeFromParent()
            carry.lower?.removeFromParent()
            carry.bird.node.removeFromParent()
            return true
        }
        sharks.removeAll { shark in
            guard ids.contains(shark.prey.id) else { return false }
            shark.prey.cloud.removeFromParent()
            shark.prey.removeFromParent()
            shark.node.removeFromParent()
            return true
        }
        quietDrifts.removeAll { entry in
            guard ids.contains(entry.node.id) else { return false }
            entry.node.cloud.removeFromParent()
            entry.node.removeFromParent()
            return true
        }
        for (id, node) in nodes where !ids.contains(id) && !node.leaving {
            node.cloud.removeFromParent(); node.removeFromParent(); nodes[id] = nil
            fallingWithCue.remove(id)
            forgetFloater(id)
            seenArrivals.remove(id)
            if hoveredID == id { hoveredID = nil }
        }
        // Making a node is the expensive part of a cold start: spread it over frames, arrivals first.
        var budget = 10
        let missing = things.filter { nodes[$0.id] == nil }
        for t in missing.filter({ model.arrivals[$0.id] != nil }) + missing.filter({ model.arrivals[$0.id] == nil }) {
            if !isSceneVisible && model.arrivals[t.id] != nil { continue }
            if budget == 0 { break }
            budget -= 1
            let node = ThingNode(t, scale: scaleK)
            let up = lay.isUp[t.id] ?? Sea.isUp(t, meta: model.deadlineMeta(for: t), now: now)
            let r = radius(t, k: lay.k, up: up)
            let target = rest(t, x: lay.restX[t.id] ?? W / 2, r: r, now: now, phase: node.phase, ideaSwim: lay.ideaSwim, cachedUp: up, cachedFathom: lay.fathom[t.id])
            if isSceneVisible, let arrival = model.arrivals[t.id], !arrival.consumed.contains(mode.hatchIndex) {
                seenArrivals.insert(t.id)
                model.markArrivalShown(t.id, generation: arrival.generation, scene: mode)
                // The submarine releases it from its bay; it floats up or sinks to where it belongs.
                node.birth = clock + (arrival.external ? 0.9 : 0.3)   // from outside: the sub hears it first; from the hatch: let the box close
                node.fromHatch = arrival.captureSource != nil
                // Both seas can animate the arrival, but only the hatch that saved it confirms the action.
                if arrival.captureSource == mode { sub.acknowledgeCapture() }
                if arrival.external { sub.ping() }
                node.x = sub.bay.x; node.y = sub.bay.y; node.isHidden = true
            } else {
                node.x = target.x; node.y = target.y
            }
            thingLayer.addChild(node); cloudLayer.addChild(node.cloud); node.trail.targetNode = fxLayer
            node.cloud.position = CGPoint(x: node.x, y: -(waterY - cloudOffset))
            nodes[t.id] = node
        }
    }

    /// Picks the clearest open horizontal lane at the submarine's current depth so diving and scrolled capture avoid items & labels.
    private func clearSubLane(aroundY targetY: CGFloat, minX: CGFloat, maxX: CGFloat, hullHalfW: CGFloat) -> (homeX: CGFloat, patrolHalf: CGFloat) {
        let defaultPatrol = max(0, (maxX - minX) * 0.35)
        if maxX <= minX { return (dockX, 0) }
        var occupied: [(CGFloat, CGFloat)] = []
        for node in nodes.values where !node.leaving && !node.carried && !node.isHidden {
            guard abs(node.y - targetY) < 64 else { continue }
            let labelRect = node.labelWorldRect()
            let lo = min(node.x - node.r - 12, labelRect.minX - 8)
            let hi = max(node.x + node.r + 12, labelRect.maxX + 8)
            occupied.append((lo, hi))
        }
        if occupied.isEmpty { return (dockX, defaultPatrol) }
        occupied.sort { $0.0 < $1.0 }
        var merged: [(CGFloat, CGFloat)] = []
        for interval in occupied {
            if let last = merged.last, interval.0 <= last.1 + 4 {
                merged[merged.count - 1].1 = max(last.1, interval.1)
            } else {
                merged.append(interval)
            }
        }
        var gaps: [(CGFloat, CGFloat)] = []
        var cursor = leftBound
        for (lo, hi) in merged {
            if lo > cursor { gaps.append((cursor, lo)) }
            cursor = max(cursor, hi)
        }
        if rightBound > cursor { gaps.append((cursor, rightBound)) }
        guard !gaps.isEmpty else { return (dockX, 0) }

        // Prefer the widest open water lane (when capture is open, stay near sub.x if a wide gap fits; otherwise prefer dockX)
        let preferX = captureHere ? sub.x : dockX
        let best = gaps.max { a, b in
            let wa = a.1 - a.0, wb = b.1 - b.0
            let aFits = wa >= hullHalfW * 2.2, bFits = wb >= hullHalfW * 2.2
            if aFits != bFits { return !aFits && bFits }
            if aFits && bFits && captureHere {
                return abs((a.0 + a.1) / 2 - preferX) > abs((b.0 + b.1) / 2 - preferX)
            }
            if abs(wa - wb) > 16 { return wa < wb }
            return abs((a.0 + a.1) / 2 - preferX) > abs((b.0 + b.1) / 2 - preferX)
        }!
        let gapW = best.1 - best.0
        let center = min(max((best.0 + best.1) / 2, minX), maxX)
        let patrol = max(0, min(defaultPatrol * 0.7, (gapW - hullHalfW * 2.2) * 0.36))
        return (center, patrol)
    }

    private func drawGhost(now: Date, layout lay: Layout) {
        guard captureHere, let draft = model.draft else { ghost?.removeFromParent(); ghost?.cloud.removeFromParent(); ghost = nil; return }
        if ghost == nil || ghost?.kind != draft.kind {
            ghost?.removeFromParent(); ghost?.cloud.removeFromParent()
            let g = ThingNode(draft, scale: scaleK); g.searchFade = 0.48; g.alpha = 0.48; thingLayer.addChild(g); cloudLayer.addChild(g.cloud); ghost = g
            g.x = sub.x; g.y = sub.y
        }
        guard let g = ghost else { return }
        // Always compute live surface state and exact fathom for the draft ghost's vertical position so small
        // BuoyancyFader moves smoothly move the ghost without waiting for the horizontal layout bucket to change.
        let draftMeta = model.draftMeta
        let up = Sea.isUp(draft, meta: draftMeta, now: now), r = radius(draft, k: lay.k, up: up)
        let liveFathom = up ? 0 : Sea.fathom(draft, meta: draftMeta, now: now)
        let depthNorm: CGFloat = up ? 0 : CGFloat(min(1, liveFathom / 2))
        let ghostMaxW = lay.labelMaxW[draft.id] ?? (mode == .popup ? 110 : 150)
        g.apply(draft, up: up, r: r, depthNorm: depthNorm, nightSky: currentMood.isNight,
                selected: false, expanded: false, maxLabelWidth: ghostMaxW, visibleWidth: usableWidth,
                storm: up ? Sea.storm(draft, meta: draftMeta, now: now) : nil, raining: up && Sea.isRaining(draft, meta: draftMeta, now: now),
                sub: subLabel(draft, up: up, now: now), buoyTitle: up ? lay.buoyTitles[draft.id] : nil)
        let slotX = lay.restX[draft.id] ?? ((leftBound + rightBound) / 2)
        g.titleTucked = up && lay.hiddenSurfaceTitles.contains(draft.id)
        let target = rest(draft, x: slotX, r: r, now: now, phase: 0, ideaSwim: lay.ideaSwim, cachedUp: up, cachedFathom: liveFathom, allowFloat: false)
        g.x += (target.x - g.x) * 0.14; g.y += (target.y - g.y) * 0.14
        if up && draft.kind == .task {
            g.labelNudge = slotX - g.x + (lay.titleNudge[draft.id] ?? 0)
            if let drop = lay.titleDrop[draft.id], drop > 0 {
                g.placeBuoyTitle(top: BuoyLayout.titleTop(radius: r) + drop)
            }
        } else {
            g.labelNudge = 0
        }
        g.draw(clock: clock, onSurface: up && draft.kind == .task, waveSlope: waterSurface.slope(atWorldX: g.x))
        g.clampLabels(leftBound: leftBound, rightBound: rightBound)
        g.cloud.position = CGPoint(x: g.x, y: -(waterY - cloudOffset))
        let showGhostCloud = model.showWeatherClouds && up && draft.kind == .task && draft.due != nil
        g.cloud.isHidden = !showGhostCloud
        g.cloud.alpha = showGhostCloud ? 0.5 : 0
    }

    private func updateCamera(_ dt: TimeInterval) {
        guard mode == .popup else { updateChartCamera(dt); return }
        if let grab, grab.moved, camAnim == nil {
            // Dragging near an edge pulls the view along, through the surface if needed.
            if pointer.y > H - dockHeight - 30 {
                if depthMode == .above { press += 900 * dt; if press > plungeAt { plunge(playCue: false) } } else { camV += 900 * dt }
            } else if pointer.y < 44 && depthMode == .under {
                if camY <= camTopUnder + 2 { press += 900 * dt; if press > breachAt { breach(playCue: false) } } else { camV -= 900 * dt }
            }
        }
        if let anim = camAnim {
            let p = min(1, (clock - anim.start) / anim.duration)
            let k = anim.plunge ? 1 - pow(1 - p, 4) + sin(p * .pi) * 0.06 : 1 - pow(1 - p, 3)
            camY = anim.from + (anim.to - anim.from) * CGFloat(k); camV = 0
            if p >= 1 { camAnim = nil }
        } else if depthMode == .above {
            if clock - lastWheel > 0.25 && grab == nil { press *= CGFloat(exp(-dt * 2.2)) }
            // The camera visibly leans into the surface in proportion to how close you are to breaking through.
            let dip = 58 * min(1, press / plungeAt); camY += (dip - camY) * 0.25
            if press > 40 { shake(press / plungeAt * 1.4) }
        } else {
            camV *= CGFloat(exp(-dt * 6.5)); camY += camV * CGFloat(dt)
            if clock - lastWheel > 0.25 && grab == nil { press *= CGFloat(exp(-dt * 2.2)) }
            if camY < camTopUnder || (camY <= camTopUnder + 2 && press > 0) {
                if camV < 0 { ceilingSince = clock }
                let lift = 30 * min(1, press / breachAt); camY += (camTopUnder - lift - camY) * 0.3; camV = 0
                if press > 40 { shake(press / breachAt * 1.1) }
            }
            if camY > camMax { camY += (camMax - camY) * 0.2; camV *= 0.5 }
        }
        world.position = CGPoint(x: 0, y: camY)
        // Subtle atmospheric depth parallax for far rock shelves & sunken wreck as you dive
        farScenery.position = CGPoint(x: 0, y: -camY * 0.13)
    }

    /// The full window: the surface sits at the top and you simply scroll down through the whole column. No surface tension
    /// here; the window is for looking around.
    private var chartCamMax: CGFloat { max(0, bottomY - H) }
    private func updateChartCamera(_ dt: TimeInterval) {
        if let r = revealing {
            if clock > r.until || nodes[r.id] == nil { revealing = nil }
            else if let node = nodes[r.id] {
                let target = min(max(0, node.y - H * 0.42), chartCamMax)
                camY += (target - camY) * min(1, CGFloat(dt) * 6); camV = 0
                world.position = CGPoint(x: 0, y: camY)
                farScenery.position = CGPoint(x: 0, y: -camY * 0.13)
                return
            }
        }
        if let grab, grab.moved {
            if pointer.y > H - 40 { camV = max(camV, 520) } else if pointer.y < 40 && camY > 0 { camV = min(camV, -520) }
        }
        camV *= CGFloat(exp(-dt * 6.5)); camY += camV * CGFloat(dt)
        if camY < 0 { camY += (0 - camY) * 0.3; camV *= 0.5 }
        if camY > chartCamMax { camY += (chartCamMax - camY) * 0.3; camV *= 0.5 }
        world.position = CGPoint(x: 0, y: camY)
        farScenery.position = CGPoint(x: 0, y: -camY * 0.13)
    }

    private func updateSurface(dt: TimeInterval = 1.0 / 60.0, storminess: CGFloat = 0, force: Bool = false) {
        // Gate warp-grid uploads when scrolled completely below the surface (saves GPU/CPU deep underwater!)
        guard force || camY <= waterY + 120 || waterSurface.isActive else { return }
        let pressN = depthMode == .above ? min(1, press / plungeAt) : 0
        // Smooth scrolling back-swell (GPU-only sprite shift, zero CPU path rebuild)
        let bwSpan = backWaveA.size.width
        let bwOffset = CGFloat((clock * (14 + Double(storminess) * 5)).truncatingRemainder(dividingBy: Double(bwSpan)))
        backWaveA.position.x = -bwOffset - 20
        backWaveB.position.x = bwSpan - bwOffset - 20
        backWaveA.position.y = -(waterY - 1.0) + CGFloat(sin(clock * 0.9)) * (1.1 + storminess * 0.8)
        backWaveB.position.y = backWaveA.position.y

        // GPU-warped 1D spring-column water surface (handles calm swell, splashes, wakes, and scroll-press bow seamlessly!)
        waterSurface.update(clock: clock, dt: dt, pressN: pressN, storminess: storminess)

        // Ride surface sparkles & foam wisps directly on the live spring-warped wave contour
        for item in foamGlints {
            let sx = W * item.xFrac
            let sy = waterSurface.height(atWorldX: sx)
            item.node.position = CGPoint(x: sx, y: -(sy + 1.2))
            let shimmer = 0.55 + 0.45 * CGFloat(sin(clock * 2.3 + item.phase))
            item.node.alpha = item.baseAlpha * shimmer
        }
    }

    private func updateAmbient(_ dt: TimeInterval) {
        // Distant gulls (GPU sprite rotation only — zero path rebuilds)
        for i in gulls.indices {
            var fx: (lift: CGFloat, liftV: CGFloat, hurry: CGFloat) = i < gullFX.count ? gullFX[i] : (0, 0, 0)
            let fdt = CGFloat(dt)
            let spring: CGFloat = -fx.lift * 2.4 - fx.liftV * 2.2
            fx.liftV += spring * fdt; fx.lift += fx.liftV * fdt
            fx.hurry *= CGFloat(exp(-dt * 0.9))
            if i < gullFX.count { gullFX[i] = fx }
            gulls[i].x += gulls[i].speed * (1 + fx.hurry * 3.2) * CGFloat(dt)
            if gulls[i].x > W + 24 { gulls[i].x = -24 }
            let bob = CGFloat(sin(clock * 1.4 + gulls[i].phase)) * 2.2
            gulls[i].node.position = CGPoint(x: gulls[i].x, y: -(gulls[i].y + bob + fx.lift))
            gulls[i].node.zRotation = max(-0.35, min(0.35, -fx.liftV * 0.004))
            let flapRate: Double = gulls[i].flapSpeed * Double(1 + fx.hurry * 1.8)
            let flap = CGFloat(sin(clock * flapRate + gulls[i].phase)) * (0.42 + fx.hurry * 0.25)
            gulls[i].wingL.zRotation = flap
            gulls[i].wingR.zRotation = -flap
        }

        // Distant horizon clouds
        for i in ambientClouds.indices {
            let n = ambientClouds[i].node
            var push = i < cloudPush.count ? cloudPush[i] : 0
            push *= CGFloat(exp(-dt * 0.8))
            if i < cloudPush.count { cloudPush[i] = push }
            n.position.x += (ambientClouds[i].speed + push) * CGFloat(dt)
            if n.position.x > W + n.size.width * 0.6 { n.position.x = -n.size.width * 0.6 }
            if n.position.x < -n.size.width * 0.6 { n.position.x = W + n.size.width * 0.6 }
        }
        if let halo = celHaloNode, starFlare > 0.002 {
            starFlare *= CGFloat(exp(-dt * 1.6))
            halo.alpha = celHaloBase + starFlare * 0.35
        } else if starFlare != 0 { starFlare = 0; celHaloNode?.alpha = celHaloBase }

        // Subtle star twinkle at night
        twinklePhase += dt * (1.7 + Double(starFlare) * 9)
        if !stars.isEmpty {
            let base = currentMood.starAlpha
            for s in stars {
                let twinkle = 0.62 + 0.38 * CGFloat(sin(twinklePhase + s.phase))
                s.node.alpha = min(1, base * twinkle * (1 + starFlare * 1.2))
            }
        }

        // Crepuscular light shafts breathing slowly
        for r in raySprites {
            let breathe = 0.78 + 0.22 * CGFloat(sin(clock * 0.45 + r.phase))
            r.node.alpha = r.baseAlpha * breathe
            r.node.position.x = r.baseX + CGFloat(sin(clock * 0.25 + r.phase)) * 5
        }

        // Cross-drifting subsurface caustics
        let cSpan: CGFloat = 140
        causticA.position.x = -CGFloat((clock * 10).truncatingRemainder(dividingBy: Double(cSpan)))
        causticB.position.x = -cSpan + CGFloat((clock * 7).truncatingRemainder(dividingBy: Double(cSpan)))

        // Whisper-quiet hydrothermal shimmer breathing on the Still Deep seabed
        for v in ventPlumes {
            v.node.alpha = v.baseAlpha * (0.76 + 0.24 * CGFloat(sin(clock * 0.55 + v.phase)))
            v.node.xScale = 0.96 + 0.05 * CGFloat(sin(clock * 0.38 + v.phase))
        }

        // Purely visual Thermocline shimmer current at `thermoY`
        thermoclineBand.update(clock: clock, dt: dt)
    }

    private func syncHatchNow() {
        let lid = sub.hatchWorld
        let hatch = CGPoint(x: lid.x, y: lid.y - camY)
        lastPublishedHatch = hatch
        let index = mode.hatchIndex
        if model.hatch[index] != hatch { model.hatch[index] = hatch }
    }

    private func publishHatch(screenPoint: CGPoint? = nil) {
        let hatch = screenPoint ?? CGPoint(x: dockX, y: subY - 20 * abs(sub.yScale))
        lastPublishedHatch = hatch
        let index = mode.hatchIndex
        DispatchQueue.main.async { [model] in if model.hatch[index] != hatch { model.hatch[index] = hatch } }
    }

    private func updateBird(dt: TimeInterval) {
        bird.update(clock: clock, nodes: nodes, skyGlow: skyGlow) { [weak self] id in
            guard let self, let node = self.nodes[id] else { return }
            node.leaving = true; node.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()])); node.cloud.removeFromParent()
            self.nodes[id] = nil
            self.seenArrivals.remove(id)
            self.model.remove(id, how: .settled)
        } onReady: { [weak self] in
            self?.shake(1.8)
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }

        var finished: Set<UUID> = []
        let glowForCarry: SKSpriteNode? = bird.state == .away ? skyGlow : nil
        for entry in carries {
            entry.bird.update(clock: clock, nodes: [entry.lead.id: entry.lead], skyGlow: glowForCarry) { id in
                finished.insert(id)
            } onReady: {}
            if let lower = entry.lower {
                lower.x = entry.lead.x
                lower.y = entry.lead.y + BuoyLayout.lift(top: entry.lead.r, bottom: lower.r) * entry.lead.xScale
                lower.carriedAway(scale: entry.lead.xScale)
            }
        }
        if !finished.isEmpty {
            carries.removeAll { entry in
                guard finished.contains(entry.lead.id) else { return false }
                for node in [entry.lead, entry.lower].compactMap({ $0 }) {
                    node.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
                }
                entry.bird.node.removeFromParent()
                return true
            }
        }
    }
}

/// The message bottle, as something a seabird can carry off.
@MainActor private final class BottlePerch: BirdPerch {
    let id = UUID()
    var x: CGFloat = 0, y: CGFloat = 0
    let r: CGFloat = 7
    weak var sprite: SKSpriteNode?
    func carriedAway(scale: CGFloat) {
        sprite?.position = CGPoint(x: x, y: -y); sprite?.setScale(scale)
    }
}
