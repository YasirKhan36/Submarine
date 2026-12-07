import AppKit
import SpriteKit

// The things that live in the sea: maritime buoys and bioluminescent creatures (ThingNode),
// the research submersible (SubmarineNode), and the illustrated seabird (Bird).
// SeaScene owns where they are; these own how they look and move.

// MARK: - A thing in the water: a tapered maritime buoy (task) or a bioluminescent creature (idea)

@MainActor final class ThingNode: SKNode {
    static func labelFontSize(scale: CGFloat) -> CGFloat { 10.5 * max(scale, 0.85) }
    /// Surface titles: a slightly larger humanist face, rendered as a card (see TitleCard).
    static func titleFont(scale: CGFloat) -> NSFont { TitleCard.font(size: 9.5 * max(scale, 0.85)) }
    static func detailFont(scale: CGFloat) -> NSFont { TitleCard.detailFont(size: 8.5 * max(scale, 0.85)) }

    let id: UUID
    var kind: Kind
    var x: CGFloat = 0, y: CGFloat = 0, vx: CGFloat = 0, vy: CGFloat = 0
    var r: CGFloat = 12, m: CGFloat = 1
    var falling = false, carried = false, drifting = false, leaving = false, wasUp = true, glowGold = false
    var birth: TimeInterval?, bayOpened = false, traveling = false, hauling = false, travelStart: TimeInterval = 0, pulsedThisBeat = false
    var fromHatch = false
    var popScale: CGFloat = 1, unfurl: CGFloat = 1, pulseKick: CGFloat = 0
    var grip: CGFloat = 0
    /// Transient illumination from the submarine's headlamp (0..1) and acoustic sonar echo flare (0..1).
    var illumination: CGFloat = 0
    var sonarEcho: CGFloat = 0
    /// Metamorphosis progress (0..1) as a dragged idea creature approaches the surface to become a buoy.
    var breachCharge: CGFloat = 0
    /// Search dimming factor (1 = normal/matched, <1 = dimmed during Sonar Lock).
    var searchFade: CGFloat = 1

    private(set) var restLabelWidth: CGFloat = 30
    private(set) var renderedLabelWidth: CGFloat = 30
    private(set) var labelOffsetX: CGFloat = 0
    private(set) var cachedSubText = ""
    let trail = SKEmitterNode()
    let phase: Double
    let bloomColor: NSColor
    /// 0: Sea Angel, 1: Comb Jelly, 2: Ribbon Medusa, 3: Glass Nautilus
    let creatureSpecies: Int
    let cloud = SKNode()

    private let halo = SKSpriteNode(texture: Art.halo)
    /// A brass ring that pops in around the selected item and breathes, so the selection is obvious at a glance.
    private let selection = SKNode()
    private let selectRing = SKSpriteNode(texture: Art.pingRing)
    private var ringShown = false
    private var ringKey: CGFloat = -1   // radius, plus a kind offset: the ring sits differently on tasks and ideas
    private let echoRing = SKSpriteNode(texture: Art.pingRing)
    // Buoy (task) visual hierarchy
    private let buoy = SKNode()
    private let keelSprite = SKSpriteNode(texture: Art.buoyKeel)
    private let disc = SKSpriteNode()
    private let beaconGlow = SKSpriteNode(texture: Art.softGlow)
    private let lampSpecular = SKSpriteNode(texture: Art.softGlow)
    private let mooringChain = SKSpriteNode(texture: Art.mooringChain)
    private let pennantFlag = SKSpriteNode(texture: Art.pennantFlag)
    // Bioluminescent creature (idea) visual hierarchy
    private let bloom = SKNode()
    private let bodySprite = SKSpriteNode()
    private let wingL = SKSpriteNode(texture: Art.seaAngelWing)
    private let wingR = SKSpriteNode(texture: Art.seaAngelWing)
    private let coreSprite = SKSpriteNode(texture: Art.bloomCore)
    private let aura = SKSpriteNode(texture: Art.softGlow)
    private var tendrils: [SKSpriteNode] = []
    // Labels (9-slice SKSpriteNode pill — zero per-frame SKShapeNode tessellation)
    private var surfaceTitle: BuoyTitle?
    private var surfaceTitleOffset: CGFloat?
    private var surfaceTitleWidth: CGFloat = 0
    private let titleCard = SKSpriteNode()
    private struct CardInputs: Equatable {
        let title: String, sub: String, description: String
        let buoyTitle: BuoyTitle?
        let maxWidth: CGFloat, visibleWidth: CGFloat
        let expanded: Bool, selected: Bool
    }
    private var cardInputs: CardInputs?
    private var titleFade: CGFloat = 1
    /// True while this label shows more than at rest (a full title, or a description underneath).
    private(set) var restTitleLines: [String] = []
    private(set) var titleExpanded = false
    /// Hidden while the buoy is held, so its title doesn't trail under it and cover the buoy it's dropped on.
    var titleVisible: Bool { !titleTucked && !titleCard.isHidden && titleCard.alpha > 0.15 }
    var titleTucked = false {
        didSet { if titleTucked != oldValue { titleCard.alpha = titleTucked ? 0 : titleFade } }
    }

    func placeBuoyTitle(top: CGFloat? = nil) { surfaceTitleOffset = top }
    /// Sideways slide the sea layout gives this title so it clears a neighbour's without dropping a line.
    var labelNudge: CGFloat = 0
    /// Fades this label while a neighbour's expanded label sits over it, so the two never read as one.
    func fadeTitle(toward target: CGFloat) {
        titleFade += (target - titleFade) * 0.3
        titleCard.alpha = titleTucked ? 0 : titleFade
    }
    /// The lower buoy of a stack wears the steel cradle's collar instead of its lantern.
    private(set) var stackBase = false
    func setStackBase(_ on: Bool) {
        guard on != stackBase else { return }
        stackBase = on
        if kind == .task && renderUp { disc.texture = on ? Art.buoySurfaceDeck : Art.buoySurface }
        pennantFlag.isHidden = on || !hasPennant
    }
    /// Set by the scene while this buoy rides in a cradle, so it leans with the buoy underneath.
    var riderTilt: CGFloat?
    var bodyTilt: CGFloat { buoy.zRotation }
    // Weather cloud & rain
    private let cloudSprite = SKSpriteNode()
    private let lightningGlow = SKSpriteNode(texture: Art.softGlow)
    private let rain = SKEmitterNode()

    private let scale: CGFloat
    private var hasPennant = false
    private var hasNotes = false
    /// Rendered surface state (may reflect Tide Scrub preview), separate from real-time `wasUp` used for input/persistence.
    private var renderUp = true
    private var currentBuoyancy: CGFloat = 0.6
    private var currentStorm: Double = 0
    private var currentRaining = false
    private var currentDepthNorm: CGFloat = 0
    private var cachedSource: String? = nil
    private var cachedTitle = ""
    private var cachedMaxW: Int = -1
    private var cachedVisibleW: Int = -1
    private var cachedExpanded = false
    private var cachedBold = false
    private var cachedUp: Bool? = nil
    private var cachedKind: Kind? = nil
    private var cachedSelected: Bool? = nil
    private var cachedNightSky: Bool? = nil
    private var lastCloudBucket: Int = -99
    private var lastRaining = false
    private var isTruncatedAtRest = false

    // Curated marine bioluminescent palette (scientific oceanic pigments, high legibility on deep indigo)
    static let creaturePalette: [NSColor] = [
        NSColor(red: 0.30, green: 0.90, blue: 0.86, alpha: 1), // sea-glass cyan
        NSColor(red: 0.42, green: 0.91, blue: 0.67, alpha: 1), // pelagic mint
        NSColor(red: 0.58, green: 0.68, blue: 1.00, alpha: 1), // moonstone periwinkle
        NSColor(red: 1.00, green: 0.64, blue: 0.56, alpha: 1), // opal coral-peach
        NSColor(red: 0.96, green: 0.80, blue: 0.44, alpha: 1), // lantern amber-gold
        NSColor(red: 0.50, green: 0.88, blue: 0.96, alpha: 1), // ice viridian
        NSColor(red: 0.74, green: 0.60, blue: 0.99, alpha: 1)  // starlight lavender
    ]

    private static func stableSeed(for id: UUID) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        withUnsafeBytes(of: id.uuid) { bytes in
            for b in bytes {
                hash ^= UInt64(b)
                hash &*= 1099511628211
            }
        }
        return hash
    }

    static func creatureSpecies(for id: UUID) -> Int {
        Int((stableSeed(for: id) >> 5) % 4)
    }

    static func creatureColor(for id: UUID) -> NSColor {
        creaturePalette[Int((stableSeed(for: id) >> 11) % UInt64(creaturePalette.count))]
    }

    private static func pennantColor(for source: String) -> NSColor {
        let s = source.lowercased()
        if s.contains("claude") { return NSColor(red: 0.88, green: 0.44, blue: 0.30, alpha: 1) }  // terracotta
        if s.contains("codex") { return NSColor(red: 0.38, green: 0.84, blue: 0.74, alpha: 1) }   // seafoam
        return NSColor(red: 0.91, green: 0.70, blue: 0.29, alpha: 1)                              // brass (CLI)
    }

    init(_ thing: Thing, scale: CGFloat) {
        id = thing.id; kind = thing.kind; self.scale = scale
        phase = Double(Self.stableSeed(for: thing.id) % 1000) / 100
        bloomColor = Self.creatureColor(for: thing.id)
        creatureSpecies = Self.creatureSpecies(for: thing.id)
        super.init()

        addChild(aura); aura.blendMode = .add; aura.colorBlendFactor = 1; aura.zPosition = -0.5
        addChild(halo); halo.alpha = 0; halo.isHidden = true; halo.zPosition = -0.3
        addChild(selection); selection.zPosition = -0.25
        selection.addChild(selectRing); selectRing.alpha = 0; selectRing.isHidden = true
        selectRing.color = NSColor(red: 0.96, green: 0.80, blue: 0.46, alpha: 1); selectRing.colorBlendFactor = 1

        echoRing.blendMode = .add
        echoRing.colorBlendFactor = 1
        echoRing.alpha = 0
        echoRing.isHidden = true
        echoRing.zPosition = 0.4
        addChild(echoRing)

        // Buoy (task) subtree
        addChild(buoy)
        keelSprite.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        keelSprite.zPosition = -0.15
        keelSprite.alpha = 0
        keelSprite.isHidden = true
        buoy.addChild(keelSprite)

        disc.anchorPoint = CGPoint(x: 0.5, y: Art.buoyAnchorY)
        disc.zPosition = 0.0
        buoy.addChild(disc)

        lampSpecular.blendMode = .add
        lampSpecular.color = NSColor(red: 1.0, green: 0.90, blue: 0.62, alpha: 1)
        lampSpecular.colorBlendFactor = 1
        lampSpecular.alpha = 0
        lampSpecular.isHidden = true
        lampSpecular.zPosition = 0.12
        buoy.addChild(lampSpecular)

        beaconGlow.blendMode = .add
        beaconGlow.colorBlendFactor = 1
        beaconGlow.alpha = 0
        beaconGlow.isHidden = true
        beaconGlow.zPosition = 0.18
        buoy.addChild(beaconGlow)

        // Cleanly integrated signal burgee flying from the buoy's own top lantern finial mast
        pennantFlag.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        pennantFlag.colorBlendFactor = 1
        pennantFlag.zPosition = -0.04
        pennantFlag.isHidden = true
        buoy.addChild(pennantFlag)

        // Subtle short mooring chain attached directly to the keel eye beneath sunk buoys (tucked neatly above the label)
        mooringChain.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        mooringChain.zPosition = -0.22
        mooringChain.alpha = 0
        mooringChain.isHidden = true
        buoy.addChild(mooringChain)

        // Bioluminescent creature (idea) subtree
        addChild(bloom)
        let tendrilCount: Int
        switch creatureSpecies {
        case 0: tendrilCount = 0 // Sea Angel uses beating translucent wings instead of tendrils
        case 1: tendrilCount = 2 // Comb Jelly has 2 fine trailing filaments
        case 2: tendrilCount = 5 // Ribbon Medusa has 5 flowing oral ribbons & filaments
        default: tendrilCount = 3 // Glass Nautilus has 3 delicate trailing aperture gossamers
        }
        for k in 0..<tendrilCount {
            let isRibbon = (creatureSpecies == 2 && (k == 1 || k == 2 || k == 3))
            let t = SKSpriteNode(texture: isRibbon ? Art.tendrilRibbon : Art.tendrilFine)
            t.anchorPoint = CGPoint(x: 0.5, y: 1.0)
            t.colorBlendFactor = 1
            t.alpha = isRibbon ? 0.84 : 0.66
            t.zPosition = -0.1
            bloom.addChild(t)
            tendrils.append(t)
        }

        if creatureSpecies == 0 {
            wingL.anchorPoint = CGPoint(x: 0.0, y: 0.5)
            wingR.anchorPoint = CGPoint(x: 0.0, y: 0.5)
            wingL.xScale = -1
            for w in [wingL, wingR] {
                w.colorBlendFactor = 0.82
                w.zPosition = -0.05
                bloom.addChild(w)
            }
        }

        bodySprite.texture = Art.creatureBody(species: creatureSpecies)
        bodySprite.anchorPoint = CGPoint(x: 0.5, y: 0.35)
        bodySprite.colorBlendFactor = 0.82
        bodySprite.zPosition = 0.05
        bloom.addChild(bodySprite)

        coreSprite.blendMode = .add
        coreSprite.colorBlendFactor = 0.32
        coreSprite.zPosition = 0.14
        bloom.addChild(coreSprite)

        // Labels + 9-slice pill sprite

        // Volumetric painterly weather cloud, silent overdue sheet lightning, & fine coastal rain
        cloud.isHidden = true
        cloudSprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        cloud.addChild(cloudSprite)

        lightningGlow.size = CGSize(width: 48, height: 26)
        lightningGlow.position = CGPoint(x: 0, y: -3)
        lightningGlow.color = NSColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 1)
        lightningGlow.colorBlendFactor = 1
        lightningGlow.blendMode = .add
        lightningGlow.alpha = 0
        lightningGlow.isHidden = true
        lightningGlow.zPosition = 0.2
        cloud.addChild(lightningGlow)

        rain.particleTexture = Art.rainDrop; rain.particleBirthRate = 0; rain.particleLifetime = 0.54
        rain.emissionAngle = -.pi / 2 - 0.10
        rain.particleSpeed = 152; rain.particleSpeedRange = 22
        rain.particlePositionRange = CGVector(dx: 34, dy: 0)
        rain.particleAlpha = 0.56; rain.particleAlphaSpeed = -0.45
        rain.particleColor = NSColor(red: 0.78, green: 0.89, blue: 0.97, alpha: 1)
        rain.particleColorBlendFactor = 1; rain.particleScale = 0.44
        rain.position = CGPoint(x: 0, y: -8)
        cloud.addChild(rain)

        // Subtle bubble trail when released from sub
        trail.particleTexture = Art.bubble; trail.particleBirthRate = 0; trail.particleLifetime = 1.25
        trail.particlePositionRange = CGVector(dx: 6, dy: 4); trail.emissionAngle = .pi / 2; trail.emissionAngleRange = 0.45
        trail.particleSpeed = 22; trail.particleSpeedRange = 12; trail.particleScale = 0.14; trail.particleScaleRange = 0.08
        trail.particleAlpha = 0.75; trail.particleAlphaSpeed = -0.58
        addChild(trail)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }

    func distance(to p: CGPoint) -> CGFloat { hypot(p.x - x, p.y - y) }

    /// Exact body hit-test matching the rendered spar buoy (hull + upper brass lattice lantern/finial) or creature.
    func hitDistance(to worldPoint: CGPoint, extraMargin: CGFloat) -> CGFloat? {
        if kind == .task {
            let dx = worldPoint.x - x
            let dyUp = -(worldPoint.y - y)
            let cosR = cos(-buoy.zRotation), sinR = sin(-buoy.zRotation)
            let sx = max(0.5, abs(buoy.xScale)), sy = max(0.5, abs(buoy.yScale))
            let lx = (dx * cosR - dyUp * sinR) / sx
            let ly = (dx * sinR + dyUp * cosR) / sy

            let hullR = r + extraMargin
            let dHull = hypot(lx, ly - r * 0.08)
            if dHull < hullR { return dHull }

            let cageMinY = r * 0.70
            let cageMaxY = r * 1.92 + extraMargin * 0.5
            let cageHalfW = max(10, r * 0.58) + extraMargin * 0.6
            if ly >= cageMinY && ly <= cageMaxY && abs(lx) <= cageHalfW {
                return hypot(lx, ly - r * 1.28)
            }
            return nil
        } else {
            let bodyR = r + extraMargin
            let d = hypot(worldPoint.x - x, worldPoint.y - y)
            return d < bodyR ? d : nil
        }
    }

    private var labelVerticalOffset: CGFloat {
        if kind == .task { return -(surfaceTitleOffset ?? BuoyLayout.titleTop(radius: r)) }
        switch creatureSpecies {
        case 0: return -(r * 1.08 + 4) // Sea Angel
        case 1: return -(r * 1.56 + 4) // Comb Jelly
        case 2: return -(r * 1.72 + 4) // Ribbon Medusa
        default: return -(r * 1.42 + 4) // Glass Nautilus
        }
    }

    func labelWorldRect() -> CGRect {
        let labelY = labelVerticalOffset
        let size = titleCard.size
        return CGRect(x: x + labelOffsetX - size.width / 2, y: y - labelY - TitleCard.padY, width: size.width, height: size.height)
    }

    func clampLabels(leftBound: CGFloat, rightBound: CGFloat) {
        let labelY = labelVerticalOffset
        let halfW = renderedLabelWidth / 2
        let minC = leftBound + halfW
        let maxC = rightBound - halfW
        let cx = minC <= maxC ? min(max(x + labelNudge, minC), maxC) : (leftBound + rightBound) / 2
        labelOffsetX = cx - x
        titleCard.position = CGPoint(x: labelOffsetX, y: labelY + TitleCard.padY)
        if kind == .task && !renderUp {
            mooringChain.position = CGPoint(x: 0, y: -r * 0.78)
        }
    }

    func apply(_ t: Thing, up: Bool, r newR: CGFloat, depthNorm: CGFloat, nightSky: Bool,
               selected: Bool, expanded: Bool, maxLabelWidth: CGFloat, visibleWidth: CGFloat,
               storm: Double?, raining: Bool, sub subText: String, buoyTitle: BuoyTitle? = nil, description: String = "") {
        kind = t.kind
        surfaceTitleOffset = nil
        surfaceTitle = buoyTitle
        surfaceTitleWidth = maxLabelWidth
        renderUp = up
        currentBuoyancy = CGFloat(t.buoyancy)
        currentStorm = storm ?? 0
        currentRaining = raining
        currentDepthNorm = depthNorm
        hasNotes = !t.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let sizeChanged = abs(newR - r) > 0.01 || disc.texture == nil
        if sizeChanged {
            r = newR; m = r * r / 300
            disc.size = CGSize(width: r * Art.buoyWidthFactor, height: r * Art.buoyHeightFactor)
            keelSprite.size = CGSize(width: r * 1.38, height: r * 1.18)
            keelSprite.position = CGPoint(x: 0, y: -r * 0.24)
            beaconGlow.size = CGSize(width: r * 1.65, height: r * 1.65)
            beaconGlow.position = CGPoint(x: 0, y: r * 1.48)
            lampSpecular.size = CGSize(width: r * 2.4, height: r * 2.4)
            lampSpecular.position = CGPoint(x: r * 0.15, y: r * 0.25)

            // Integrated signal burgee flying cleanly from the buoy's top finial mast above the lantern dome
            let pw = max(6.5, r * 0.52), ph = max(3.6, r * 0.28)
            pennantFlag.size = CGSize(width: pw, height: ph)
            pennantFlag.position = CGPoint(x: 0.5, y: r * 1.78)

            // Creature sizing tuned per species so every silhouette has balanced visual presence at 360×420
            switch creatureSpecies {
            case 0: // Sea Angel
                bodySprite.size = CGSize(width: r * 2.05, height: r * 1.80)
                bodySprite.position = CGPoint(x: 0, y: r * 0.04)
                let wingW = r * 1.18, wingH = r * 0.90
                wingL.size = CGSize(width: wingW, height: wingH)
                wingR.size = CGSize(width: wingW, height: wingH)
                wingL.position = CGPoint(x: -r * 0.20, y: r * 0.36)
                wingR.position = CGPoint(x: r * 0.20, y: r * 0.36)
                coreSprite.size = CGSize(width: r * 1.10, height: r * 1.10)
                coreSprite.position = CGPoint(x: 0, y: r * 0.32)
            case 1: // Comb Jelly
                bodySprite.size = CGSize(width: r * 2.08, height: r * 1.82)
                bodySprite.position = CGPoint(x: 0, y: r * 0.10)
                coreSprite.size = CGSize(width: r * 1.32, height: r * 1.32)
                coreSprite.position = CGPoint(x: 0, y: r * 0.36)
            case 2: // Ribbon Medusa
                bodySprite.size = CGSize(width: r * 2.32, height: r * 1.98)
                bodySprite.position = CGPoint(x: 0, y: -r * 0.04)
                coreSprite.size = CGSize(width: r * 1.28, height: r * 1.18)
                coreSprite.position = CGPoint(x: 0, y: r * 0.46)
            default: // Glass Nautilus
                bodySprite.size = CGSize(width: r * 2.06, height: r * 1.80)
                bodySprite.position = CGPoint(x: 0, y: r * 0.12)
                coreSprite.size = CGSize(width: r * 1.25, height: r * 1.25)
                coreSprite.position = CGPoint(x: r * 0.06, y: r * 0.32)
            }
            halo.size = CGSize(width: r * 4.2, height: r * 4.2)
            echoRing.size = CGSize(width: r * 2.6, height: r * 2.6)
        }

        let stateChanged = (cachedUp != up) || (cachedKind != kind) || (cachedSelected != selected) || sizeChanged
        if stateChanged {
            cachedUp = up; cachedKind = kind; cachedSelected = selected
            disc.texture = up ? (stackBase ? Art.buoySurfaceDeck : Art.buoySurface) : Art.buoyDeep
            buoy.isHidden = kind != .task; bloom.isHidden = kind != .idea
            // Subtle water-depth darkening while keeping buoys unmistakably high-contrast
            let deepDim = up ? 1.0 : max(0.84, 1.0 - depthNorm * 0.16)
            buoy.alpha = deepDim

            // Bioluminescent creature colors & wings
            let bBoost = 0.80 + currentBuoyancy * 0.20
            bodySprite.color = bloomColor
            bodySprite.alpha = up ? 0.96 : max(0.78, 0.90 * bBoost)
            if creatureSpecies == 0 {
                wingL.color = bloomColor; wingR.color = bloomColor
                wingL.alpha = up ? 0.90 : 0.78; wingR.alpha = wingL.alpha
            }
            coreSprite.color = bloomColor
            for (k, tend) in tendrils.enumerated() {
                tend.color = bloomColor
                let isInner = (creatureSpecies == 2 && (k == 1 || k == 2 || k == 3))
                tend.alpha = (up ? 0.86 : 0.74) * (isInner ? 1.0 : 0.80)
            }
            aura.color = bloomColor
            let auraMult: CGFloat = (up ? 4.4 : 3.6) + currentBuoyancy * 0.9
            aura.size = CGSize(width: r * auraMult, height: r * auraMult)
            aura.position = CGPoint(x: 0, y: r * 0.36)
            aura.isHidden = kind != .idea

            if kind == .task && !up && !selected {
                let chainH = max(8, r * 0.62)
                mooringChain.size = CGSize(width: 5.5 * max(scale, 0.8), height: chainH)
                mooringChain.position = CGPoint(x: 0, y: -r * 0.78)
                mooringChain.alpha = 0.24 + depthNorm * 0.10
                mooringChain.isHidden = false
            } else {
                mooringChain.alpha = 0
                mooringChain.isHidden = true
            }

        }

        // Source burgee (only for external AI agent or CLI drops)
        let trimmedSource = t.source?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeSource = (kind == .task && trimmedSource?.isEmpty == false) ? trimmedSource : nil
        hasPennant = activeSource != nil
        pennantFlag.isHidden = !hasPennant || stackBase
        if cachedSource != activeSource {
            cachedSource = activeSource
            if let src = activeSource { pennantFlag.color = Self.pennantColor(for: src) }
        }

        // Labels: one boxless card for every kind and depth. Built only when what it shows changes.
        let inputs = CardInputs(title: t.title, sub: subText, description: description, buoyTitle: buoyTitle,
                                maxWidth: maxLabelWidth, visibleWidth: visibleWidth, expanded: expanded, selected: selected)
        if inputs != cardInputs || titleCard.parent == nil {
            cardInputs = inputs
            let full = t.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let focusText = selected ? (description.isEmpty ? (buoyTitle == nil ? subText : "") : description) : ""
            if titleCard.parent == nil {
                titleCard.anchorPoint = CGPoint(x: 0.5, y: 1)
                titleCard.zPosition = 0.7
                addChild(titleCard)
            }
            let font = Self.titleFont(scale: scale)
            let rest = buoyTitle ?? BuoyTitle(full, width: max(24, maxLabelWidth), font: font, maxLines: 2)
            restTitleLines = rest.lines
            let clipped = rest.lines.joined(separator: " ") != full
            isTruncatedAtRest = clipped
            // Selecting or hovering a clipped title shows all of it.
            let room = min(max(rest.width, 170), visibleWidth - 24)
            let shown = expanded && clipped ? BuoyTitle(full, width: room, font: font, maxLines: max(1, full.split(whereSeparator: \.isWhitespace).count)) : rest
            let detail = focusText.isEmpty ? nil
                : BuoyTitle(focusText, width: max(shown.width, room), font: Self.detailFont(scale: scale), maxLines: 2)
            let tint = kind == .task ? nil : (bloomColor.blended(withFraction: 0.74, of: .white) ?? .white)
            titleCard.texture = TitleCard.texture(shown, detail: detail, font: font, detailFont: Self.detailFont(scale: scale),
                                                  lit: selected || expanded, tint: tint)
            titleCard.size = TitleCard.size(shown, detail: detail)
            titleCard.isHidden = false
            renderedLabelWidth = titleCard.size.width
            restLabelWidth = TitleCard.size(rest).width
            titleExpanded = shown != rest || detail != nil
        }
        zPosition = expanded ? (selected ? 51 : 50) : 0
        if kind == .task && !up {
            let showChain = !(selected && titleExpanded)
            mooringChain.alpha = showChain ? (0.24 + depthNorm * 0.16) : 0
            mooringChain.isHidden = !showChain
        }

        if selected != ringShown {
            ringShown = selected
            selectRing.removeAllActions()
            if selected {
                selectRing.isHidden = false; selectRing.alpha = 0; selectRing.setScale(0.55)
                let pop = SKAction.group([.fadeAlpha(to: 0.95, duration: 0.12), .scale(to: 1.14, duration: 0.17)]); pop.timingMode = .easeOut
                let settle = SKAction.scale(to: 1, duration: 0.15); settle.timingMode = .easeInEaseOut
                let breathe = SKAction.sequence([
                    .group([.scale(to: 1.07, duration: 0.95), .fadeAlpha(to: 0.5, duration: 0.95)]),
                    .group([.scale(to: 1, duration: 0.95), .fadeAlpha(to: 0.85, duration: 0.95)])
                ])
                breathe.timingMode = .easeInEaseOut
                selectRing.run(.sequence([pop, settle, .repeatForever(breathe)]))
            } else {
                selectRing.run(.sequence([.group([.fadeOut(withDuration: 0.16), .scale(to: 1.3, duration: 0.16)]), .hide()]))
            }
        }
        let key = r + (kind == .idea ? 10_000 : 0)
        if (ringShown || !selectRing.isHidden) && key != ringKey {
            ringKey = key
            selectRing.size = CGSize(width: r * 2.9, height: r * 2.9)
            selectRing.position = kind == .idea ? CGPoint(x: 0, y: r * 0.36) : CGPoint(x: 0, y: r * 0.12)
        }

        // Selection / bird-ready halo
        let showHalo = selected || glowGold
        halo.alpha = showHalo ? 1 : 0
        halo.isHidden = !showHalo
        if showHalo {
            halo.position = kind == .idea ? CGPoint(x: 0, y: r * 0.36) : CGPoint(x: 0, y: r * 0.12)
            halo.color = glowGold
                ? NSColor(red: 0.96, green: 0.76, blue: 0.32, alpha: 1)
                : (kind == .task
                   ? NSColor(red: 0.99, green: 0.96, blue: 0.89, alpha: 0.92)
                   : bloomColor.blended(withFraction: 0.25, of: .white) ?? bloomColor)
            halo.colorBlendFactor = 1
        }

        // Painterly deadline cloud bucket (4 levels + night rim awareness)
        let bucket: Int
        if let storm {
            bucket = min(3, max(0, Int((storm * 3.4).rounded())))
        } else {
            bucket = -1
        }
        if bucket != lastCloudBucket || cachedNightSky != nightSky {
            lastCloudBucket = bucket
            cachedNightSky = nightSky
            if bucket >= 0, let storm {
                cloudSprite.isHidden = false
                cloudSprite.texture = Art.stormCloud(level: bucket, night: nightSky)
                let k = CGFloat(0.72 + storm * 0.44) * max(scale, 0.78)
                cloudSprite.size = CGSize(width: 74 * k, height: 42 * k)
            } else {
                cloudSprite.isHidden = true
            }
        }
        let shouldRain = storm != nil && raining && !cloud.isHidden && cloud.alpha > 0.15
        if shouldRain != lastRaining {
            lastRaining = shouldRain
            rain.particleBirthRate = shouldRain ? 30 : 0
        }
    }

    /// World-space hit rect (x right, y down) around this buoy's weather cloud, when visible.
    var cloudWorldRect: CGRect? {
        guard !cloud.isHidden, !cloudSprite.isHidden, cloud.alpha > 0.12 else { return nil }
        let w = max(44, cloudSprite.size.width * 0.92)
        let h = max(28, cloudSprite.size.height * 0.92)
        return CGRect(x: cloud.position.x - w / 2, y: -cloud.position.y - h / 2, width: w, height: h)
    }

    func triggerSonarEcho() {
        sonarEcho = 1.0
        pulseKick = max(pulseKick, 0.42)
    }

    func draw(clock: TimeInterval, onSurface: Bool, waveSlope: CGFloat) {
        position = CGPoint(x: x, y: -y)
        setScale(popScale)
        selection.alpha = 1 - grip * 0.55

        // Apply Sonar Lock search dimming cleanly without fighting drifting alpha
        if !drifting {
            alpha = searchFade
        }

        // Harmonic sonar echo ring expansion
        if sonarEcho > 0.01 {
            echoRing.isHidden = false
            let progress = 1.0 - sonarEcho
            echoRing.alpha = sonarEcho * 0.88
            echoRing.setScale(0.75 + progress * 1.45)
            echoRing.position = kind == .idea ? CGPoint(x: 0, y: r * 0.36) : CGPoint(x: 0, y: r * 0.15)
            echoRing.color = kind == .task
                ? NSColor(red: 0.96, green: 0.82, blue: 0.46, alpha: 1)
                : bloomColor
        } else if !echoRing.isHidden {
            echoRing.alpha = 0
            echoRing.isHidden = true
        }

        if !halo.isHidden {
            let breathe = 1 + CGFloat(sin(clock * 2.2 + phase)) * 0.03
            halo.setScale(breathe)
        }

        // Silent distant sheet lightning inside heavy overdue storm clouds
        if currentRaining && currentStorm >= 0.95 && !cloud.isHidden && cloud.alpha > 0.5 {
            let cyc = (clock * 0.34 + phase * 0.7).truncatingRemainder(dividingBy: 1.0)
            let flash = (cyc > 0.92 && cyc < 0.965) ? sin((cyc - 0.92) / 0.045 * .pi) : 0
            lightningGlow.isHidden = flash < 0.01
            lightningGlow.alpha = CGFloat(flash) * 0.72
        } else if !lightningGlow.isHidden {
            lightningGlow.alpha = 0
            lightningGlow.isHidden = true
        }

        let lift = 1 + grip * 0.055
        if kind == .task {
            let tilt = riderTilt ?? (onSurface ? -atan(waveSlope) : -max(-0.42, min(0.42, vx * 0.001)))
            let stretch = 1 + min(0.16, abs(vy) / 2200)
            buoy.zRotation = tilt; buoy.xScale = lift / stretch; buoy.yScale = lift * stretch

            // Refracted submerged keel shows softly only while resting in surface water
            let showKeel = onSurface && !falling && !carried
            keelSprite.isHidden = !showKeel
            keelSprite.alpha = showKeel ? 0.88 : 0

            // Warm headlamp brass glint when illuminated in deep water
            let lit = max(illumination, sonarEcho * 0.8)
            let specAlpha: CGFloat = !renderUp ? lit * 0.48 : 0
            lampSpecular.isHidden = specAlpha < 0.01
            lampSpecular.alpha = specAlpha
            if !renderUp {
                let baseDim = max(0.84, 1.0 - currentDepthNorm * 0.16)
                buoy.alpha = min(1.0, baseDim + lit * 0.18)
            } else if buoy.alpha < 1 {
                buoy.alpha = 1
            }

            // Fresnel lantern beacon: pulses with deadline urgency, glows softly warm when item has notes or headlamp lit
            if currentStorm > 0.08 && renderUp && !stackBase {
                let rate = currentRaining ? 4.4 : (1.5 + currentStorm * 2.0)
                let blink = pow(max(0, sin(clock * rate + phase)), 2.2)
                beaconGlow.isHidden = blink < 0.01
                beaconGlow.alpha = CGFloat(blink) * (currentRaining ? 0.95 : 0.68)
                beaconGlow.color = currentRaining
                    ? NSColor(red: 1.0, green: 0.46, blue: 0.28, alpha: 1)
                    : NSColor(red: 0.98, green: 0.78, blue: 0.36, alpha: 1)
            } else if (hasNotes || lit > 0.05) && !stackBase {
                let warmPulse = 0.26 + 0.08 * CGFloat(sin(clock * 1.4 + phase))
                beaconGlow.isHidden = false
                beaconGlow.alpha = min(0.85, (hasNotes ? warmPulse : 0) + lit * 0.55)
                beaconGlow.color = NSColor(red: 1.0, green: 0.88, blue: 0.58, alpha: 1)
            } else if !beaconGlow.isHidden {
                beaconGlow.alpha = 0
                beaconGlow.isHidden = true
            }

            if hasPennant {
                let speed = onSurface ? 4.2 : 2.0
                let flutter = CGFloat(sin(clock * speed + phase))
                pennantFlag.zRotation = flutter * (onSurface ? 0.14 : 0.08)
                pennantFlag.xScale = 0.94 + flutter * 0.07
            }

            if mooringChain.alpha > 0 {
                mooringChain.zRotation = CGFloat(sin(clock * 0.85 + phase)) * 0.06 - vx * 0.0012
            }
        } else {
            // Bioluminescent creatures: respond organically to buoyancy, headlamp wake-up, sonar echo, and breach charge
            let wakeBoost = max(illumination, sonarEcho)
            let baseRate = (renderUp ? 2.1 : 1.25) + Double(currentBuoyancy) * 0.85 + Double(wakeBoost) * 1.0
            let pulse = sin(clock * baseRate + phase)
            let coil = 1 - breachCharge * 0.14
            let squeeze = (1 + CGFloat(pulse) * (0.055 + currentBuoyancy * 0.03) * unfurl + pulseKick * 0.24) * coil
            bloom.zRotation = -max(-0.48, min(0.48, vx * 0.0024))
            bloom.xScale = lift / squeeze; bloom.yScale = lift * squeeze

            if creatureSpecies == 0 {
                // Sea Angel translucent wings beat in graceful rhythmic strokes
                let beat = CGFloat(sin(clock * (baseRate * 1.15) + phase))
                let flapAngle = 0.16 + beat * (0.42 + wakeBoost * 0.18)
                wingR.zRotation = flapAngle
                wingL.zRotation = -flapAngle
                let stretchW = 0.86 + abs(beat) * 0.18
                wingR.xScale = stretchW
                wingL.xScale = -stretchW
            }

            if !tendrils.isEmpty {
                let lenFactor: CGFloat = creatureSpecies == 2 ? 1.38 : (creatureSpecies == 1 ? 1.22 : 1.02)
                let length = r * (lenFactor + currentBuoyancy * 0.24) * (0.24 + unfurl * 0.76) * (1 + pulseKick * 0.20) * (1 - breachCharge * 0.35)
                let dragRot = max(-0.42, min(0.42, -vx * 0.0024))
                let midIdx = CGFloat(tendrils.count - 1) / 2.0
                for (k, tend) in tendrils.enumerated() {
                    let frac = CGFloat(k) - midIdx
                    let x0: CGFloat
                    let y0: CGFloat
                    if creatureSpecies == 3 {
                        // Glass Nautilus: delicate filaments trail cleanly from lower-left shell aperture
                        x0 = -r * 0.28 + frac * r * 0.16
                        y0 = -r * 0.14
                    } else {
                        x0 = frac * r * (creatureSpecies == 1 ? 0.36 : 0.30) * (0.5 + unfurl * 0.5)
                        y0 = -r * 0.06
                    }
                    let isInner = (creatureSpecies == 2 && (k == 1 || k == 2 || k == 3))
                    let lenK: CGFloat = (abs(frac) < 0.1) ? 1.06 : (isInner ? 0.94 : 0.80)
                    let widthK: CGFloat = isInner ? max(3.6, r * 0.25) : max(2.1, r * 0.15)
                    tend.position = CGPoint(x: x0, y: y0)
                    tend.size = CGSize(width: widthK, height: length * lenK)
                    let sway = CGFloat(sin(clock * (1.55 + Double(currentBuoyancy) * 0.55) + Double(k) * 0.88 + phase)) * (0.14 + currentBuoyancy * 0.06)
                    tend.zRotation = sway + dragRot
                }
            }

            let notesGlow: CGFloat = hasNotes ? 0.14 : 0
            let glowBase: CGFloat = (renderUp ? 0.24 : 0.15) + currentBuoyancy * 0.12 + notesGlow + wakeBoost * 0.34 + breachCharge * 0.38
            aura.alpha = min(0.95, glowBase + CGFloat(pulse) * 0.065)
            // Breach metamorphosis shifts aura & core toward golden sunlight as creature nears surface!
            if breachCharge > 0.05 {
                let sunGold = NSColor(red: 1.0, green: 0.86, blue: 0.44, alpha: 1)
                aura.color = bloomColor.blended(withFraction: breachCharge * 0.85, of: sunGold) ?? sunGold
                coreSprite.color = aura.color
            } else {
                aura.color = bloomColor
                coreSprite.color = bloomColor
            }
            coreSprite.alpha = min(1.0, (renderUp ? 0.82 : 0.60) + currentBuoyancy * 0.18 + notesGlow + wakeBoost * 0.28 + breachCharge * 0.30 + CGFloat(pulse) * 0.12)
            bodySprite.alpha = min(1.0, (renderUp ? 0.96 : max(0.78, 0.88 * (0.80 + currentBuoyancy * 0.20))) + wakeBoost * 0.16)
        }
    }
}

// MARK: - The research submersible: matte-ivory & brass craft patrolling and diving with you

@MainActor final class SubmarineNode: SKNode {
    var x: CGFloat = 0, y: CGFloat = 0
    private var vx: CGFloat = 0
    private(set) var vy: CGFloat = 0
    private var facing: CGFloat = 1, openness: CGFloat = 0, recoil: CGFloat = 0
    private var bayOpen: CGFloat = 0, flash: CGFloat = 0, spin: CGFloat = 0, propAngle: Double = 0
    private var beamAngle: CGFloat = 0
    private var dialVis: CGFloat = 0
    private var dialNeedleAngle: CGFloat = .pi * 0.75

    var facingSign: CGFloat { body.xScale >= 0 ? 1 : -1 }
    /// Where new things come out: under the middle of the hull.
    var bay: CGPoint { CGPoint(x: x + 2 * facingSign, y: y + 13) }
    /// Rendered top hatch coaming center in world coordinates (y-DOWN) so CapturePanel anchors directly to the physical lid.
    var hatchWorld: CGPoint {
        guard let world = parent else { return CGPoint(x: x, y: y - 20 * abs(yScale)) }
        let p = body.convert(CGPoint(x: -3, y: 22.5), to: world)
        return CGPoint(x: p.x, y: -p.y)
    }
    /// Bow lens world origin derived from the rendered headlamp transform (exact through pitch, recoil, and turns).
    var bowLensWorld: CGPoint {
        guard let world = parent else { return CGPoint(x: x + 37 * facingSign * abs(xScale), y: y + 0.5 * abs(yScale)) }
        let p = beam.convert(.zero, to: world)
        return CGPoint(x: p.x, y: -p.y)
    }
    /// Current world-space aim angle of the headlamp beam (radians, y-DOWN world coordinates), derived from rendered transform.
    var beamWorldAngle: CGFloat {
        guard let world = parent else {
            let localUp = beamAngle + body.zRotation
            let worldUp = facingSign >= 0 ? localUp : (.pi - localUp)
            return -worldUp
        }
        let p0 = beam.convert(.zero, to: world)
        let p1 = beam.convert(CGPoint(x: 40, y: 0), to: world)
        return atan2(-(p1.y - p0.y), p1.x - p0.x)
    }
    var isBeamBright: Bool { beam.alpha > 0.22 }

    private let body = SKNode()
    private let beam = SKSpriteNode(texture: Art.headlampBeam)
    private let hullSprite = SKSpriteNode(texture: Art.submarineHull)
    private let divePlane = SKSpriteNode(texture: Art.submarineDivePlane)
    private let periscope = SKSpriteNode(texture: Art.submarinePeriscope)
    private let hatchLid = SKSpriteNode(texture: Art.submarineHatch)
    private let hatchGlint = SKSpriteNode(texture: Art.softGlow)
    private let bayDoor = SKSpriteNode(texture: Art.submarineBayDoor)
    private let bayGlow = SKSpriteNode(texture: Art.softGlow)
    private let towLamp = SKSpriteNode(texture: Art.softGlow)
    var towReady: Bool {
        get { !towLamp.isHidden }
        set { towLamp.isHidden = !newValue }
    }
    private let propBlades = SKSpriteNode(texture: Art.submarinePropeller)
    private let propBlur = SKSpriteNode(texture: Art.softGlow)
    private let bowGlow = SKSpriteNode(texture: Art.softGlow)
    private var portGlows: [SKSpriteNode] = []
    private let wake = SKEmitterNode()

    // On-hull brass bathometer drag dial (replaces all text/leader-line callouts in the water)
    private let dialGroup = SKNode()
    private let dialFace = SKSpriteNode(texture: Art.subDialFace)
    private let dialNeedle = SKSpriteNode(texture: Art.subDialNeedle)

    override init() {
        super.init()
        // Volumetric warm tungsten headlamp cone projecting from bow acrylic dome
        beam.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        beam.size = CGSize(width: 175, height: 92)
        beam.position = CGPoint(x: 36, y: -0.5)
        beam.color = NSColor(red: 1.0, green: 0.91, blue: 0.68, alpha: 1)
        beam.colorBlendFactor = 1
        beam.blendMode = .add
        beam.alpha = 0.18
        beam.zPosition = -0.3
        body.addChild(beam)
        addChild(body)

        // Telescoping oxidized-brass optical periscope behind sail rim
        periscope.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        periscope.size = CGSize(width: 14, height: 24)
        periscope.position = CGPoint(x: -3, y: 15.5)
        periscope.zPosition = -0.1
        body.addChild(periscope)

        // Belly cargo bay lantern glow & hinged door
        bayGlow.size = CGSize(width: 36, height: 18)
        bayGlow.position = CGPoint(x: 0, y: -12.5)
        bayGlow.color = NSColor(red: 0.55, green: 0.95, blue: 1, alpha: 1)
        bayGlow.colorBlendFactor = 1
        bayGlow.blendMode = .add
        bayGlow.alpha = 0
        bayGlow.zPosition = -0.05
        body.addChild(bayGlow)

        bayDoor.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        bayDoor.size = CGSize(width: 20, height: 5.0)
        bayDoor.position = CGPoint(x: -10, y: -12.0)
        bayDoor.zPosition = 0.02
        body.addChild(bayDoor)

        // Shrouded stern twin-blade brass propeller + spin-up blur halo
        propBlur.size = CGSize(width: 12, height: 19)
        propBlur.position = CGPoint(x: -41, y: 0)
        propBlur.color = NSColor(red: 0.96, green: 0.82, blue: 0.46, alpha: 1)
        propBlur.colorBlendFactor = 1
        propBlur.blendMode = .add
        propBlur.alpha = 0
        propBlur.zPosition = -0.02
        body.addChild(propBlur)

        propBlades.size = CGSize(width: 7.5, height: 16.5)
        propBlades.position = CGPoint(x: -41, y: 0)
        propBlades.zPosition = 0.05
        body.addChild(propBlades)

        // Main outline-free Bathysphere hull sprite (canvas center (58,29) at (0,5) -> local origin at (58,24))
        hullSprite.size = CGSize(width: 116, height: 58)
        hullSprite.position = CGPoint(x: 0, y: 5)
        hullSprite.zPosition = 0.1
        body.addChild(hullSprite)

        // Articulated forward brass dive plane
        divePlane.anchorPoint = CGPoint(x: 0.35, y: 0.5)
        divePlane.size = CGSize(width: 15, height: 5.5)
        divePlane.position = CGPoint(x: 17, y: -6.5)
        divePlane.zPosition = 0.16
        body.addChild(divePlane)

        // Hinged brass hatch lid anchored at aft hinge pin atop conning tower
        hatchLid.anchorPoint = CGPoint(x: 0.12, y: 0.5)
        hatchLid.size = CGSize(width: 18, height: 5.5)
        hatchLid.position = CGPoint(x: -11.5, y: 21.5)
        hatchLid.zPosition = 0.15
        body.addChild(hatchLid)

        hatchGlint.size = CGSize(width: 14, height: 6)
        hatchGlint.position = CGPoint(x: 6, y: 0)
        hatchGlint.color = NSColor(red: 1, green: 0.84, blue: 0.5, alpha: 1)
        hatchGlint.colorBlendFactor = 1
        hatchGlint.blendMode = .add
        hatchGlint.alpha = 0
        hatchGlint.zPosition = 0.01
        hatchLid.addChild(hatchGlint)

        towLamp.size = CGSize(width: 17, height: 8)
        towLamp.position = CGPoint(x: 2, y: -11.5)
        towLamp.color = NSColor(red: 0.58, green: 0.95, blue: 0.89, alpha: 1)
        towLamp.colorBlendFactor = 1
        towLamp.blendMode = .add
        towLamp.isHidden = true
        towLamp.zPosition = 0.2
        body.addChild(towLamp)

        // Warm tungsten glow inside the bow observation dome & midship brass portholes
        bowGlow.size = CGSize(width: 24, height: 24)
        bowGlow.position = CGPoint(x: 32, y: 0.5)
        bowGlow.color = NSColor(red: 1.0, green: 0.88, blue: 0.56, alpha: 1)
        bowGlow.colorBlendFactor = 1
        bowGlow.blendMode = .add
        bowGlow.alpha = 0.36
        bowGlow.zPosition = 0.2
        body.addChild(bowGlow)

        for (px, sz) in [(-15.5, 14.0), (0.0, 17.5), (14.0, 14.0)] as [(CGFloat, CGFloat)] {
            let g = SKSpriteNode(texture: Art.softGlow)
            g.size = CGSize(width: sz, height: sz)
            g.position = CGPoint(x: px, y: -0.8)
            g.color = NSColor(red: 1.0, green: 0.87, blue: 0.56, alpha: 1)
            g.colorBlendFactor = 1
            g.blendMode = .add
            g.alpha = 0.30
            g.zPosition = 0.2
            body.addChild(g)
            portGlows.append(g)
        }

        // On-hull brass bathometer drag gauge (mounted outside `body` so it never mirrors when sub faces left!)
        dialFace.size = CGSize(width: 30, height: 30)
        dialGroup.addChild(dialFace)
        dialNeedle.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        dialNeedle.size = CGSize(width: 22, height: 8)
        dialNeedle.zPosition = 0.1
        dialGroup.addChild(dialNeedle)
        dialGroup.position = CGPoint(x: 0, y: 27)
        dialGroup.alpha = 0
        dialGroup.zPosition = 0.5
        addChild(dialGroup)

        // Propeller wake bubble stream
        wake.particleTexture = Art.bubble
        wake.particleBirthRate = 2.2
        wake.particleLifetime = 1.4
        wake.emissionAngle = .pi / 2 + .pi / 5
        wake.emissionAngleRange = 0.32
        wake.particleSpeed = 26
        wake.particleSpeedRange = 10
        wake.particleScale = 0.13
        wake.particleScaleRange = 0.07
        wake.particleAlpha = 0.68
        wake.particleAlphaSpeed = -0.50
        wake.position = CGPoint(x: -44, y: 0.5)
        body.addChild(wake)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Something arrived from outside (an agent, the command line): the periscope pops up and a radio ring goes out.
    func ping() {
        flash = 1
        for i in 0..<2 {
            let ring = SKSpriteNode(texture: Art.pingRing)
            ring.size = CGSize(width: 12, height: 12)
            ring.color = NSColor(red: 0.55, green: 0.92, blue: 1, alpha: 1)
            ring.colorBlendFactor = 1
            ring.position = CGPoint(x: 0, y: 38)
            ring.alpha = 0
            body.addChild(ring)
            ring.run(.sequence([
                .wait(forDuration: Double(i) * 0.25),
                .fadeAlpha(to: 0.9, duration: 0.05),
                .group([.scale(to: 3.8, duration: 0.72), .fadeOut(withDuration: 0.72)]),
                .removeFromParent()
            ]))
        }
        periscope.run(.sequence([.moveBy(x: 0, y: 6, duration: 0.12), .wait(forDuration: 0.5), .moveBy(x: 0, y: -6, duration: 0.2)]))
    }

    /// Releasing something from the bay or hauling an item: recoil and propeller spin-up burst.
    func release(strength: CGFloat = 1) { recoil = strength; spin = strength; flash = max(flash, strength * 0.65) }
    /// The bay door swings open under the hull and the portholes flash.
    func openBay(flash strength: CGFloat = 1) { bayOpen = 1; flash = max(flash, strength) }
    func acknowledgeCapture() {
        hatchGlint.removeAllActions()
        hatchGlint.alpha = 0.8
        hatchGlint.run(.sequence([.wait(forDuration: 0.10), .fadeOut(withDuration: 0.23)]))
    }
    func clearCaptureGlint() {
        hatchGlint.removeAllActions()
        hatchGlint.alpha = 0
    }
    /// Brief cabin flash when firing a manual Sonar Ping or tow-line launch.
    func pulseCabin() { flash = max(flash, 0.9); spin = max(spin, 0.45) }

    /// Top dive/climb speed (pt/s) and how hard it can change speed (pt/s²): the camera can outrun it.
    static let maxDiveSpeed: CGFloat = 680
    static let maxDiveAccel: CGFloat = 1900

    func home(x: CGFloat, y: CGFloat) {
        self.x = x; self.y = y; vx = 0; vy = 0
        position = CGPoint(x: x, y: -y)
    }

    func update(clock: TimeInterval, dt: TimeInterval, docked: Bool, homeX: CGFloat, homeY: CGFloat,
                patrolHalfWidth: CGFloat, minX: CGFloat, maxX: CGFloat,
                swellOffset: CGFloat, swellSlope: CGFloat,
                depthFraction: CGFloat = 0,
                aimPoint: CGPoint? = nil, followsBuoy: Bool = false,
                dragFathom: Double? = nil) {
        if wake.targetNode == nil, let world = parent { wake.targetNode = world }

        // Horizontal patrol (or gentle dock when capture box is open)
        let hasBounds = maxX >= minX
        let clampedHome = hasBounds ? min(max(homeX, minX), maxX) : homeX
        // Deep down it moves the way it is looking.
        let aimX: CGFloat? = (!docked && (followsBuoy || depthFraction > 0.12)) ? aimPoint?.x : nil
        let targetX: CGFloat
        if docked { targetX = clampedHome }
        else if followsBuoy, let aimX {
            let side: CGFloat = aimX >= (minX + maxX) / 2 ? -1 : 1
            targetX = min(max(aimX + side * 105, minX), maxX)
        }
        else if let aimX { targetX = clampedHome + max(-patrolHalfWidth, min(patrolHalfWidth, aimX - clampedHome)) }
        else { targetX = clampedHome + CGFloat(sin(clock * 0.13)) * patrolHalfWidth }
        let ax = (targetX - x) * (docked ? 6 : aimX != nil ? 1.6 : 0.8) - vx * (docked ? 4 : aimX != nil ? 2.2 : 1.2)
        vx += ax * CGFloat(dt)
        if !docked && vx * facing < -4 { vx *= CGFloat(exp(-dt * 3.5)) }   // brake when it has turned to face the other way
        x += vx * CGFloat(dt)
        if hasBounds {
            let clamped = min(max(x, minX), maxX)
            if clamped != x { x = clamped; vx = 0 }
        }

        // Smooth vertical dive-follow toward homeY (stays weighted, never teleports!)
        let targetY = homeY + swellOffset + CGFloat(sin(clock * 1.05)) * 1.4 - (docked ? 4 : 0)
        // A sub has a top speed. Scroll faster than it can dive and it falls behind, nose down, prop racing,
        // then catches up; it never jumps. (Placement on launch goes through `home`, not here.)
        let ay = max(-Self.maxDiveAccel, min(Self.maxDiveAccel, (targetY - y) * 9.5 - vy * 5.2))
        vy = max(-Self.maxDiveSpeed, min(Self.maxDiveSpeed, vy + ay * CGFloat(dt)))
        y += vy * CGFloat(dt)

        // Facing: turn toward cursor aim when actively exploring deep water, otherwise follow patrol velocity
        if docked {
            facing = 1
        } else if let aimX {
            if followsBuoy || abs(aimX - x) > 26 { facing = aimX >= x ? 1 : -1 }   // close to the pointer: keep looking the same way
        } else if abs(vx) > 4 {
            facing = vx > 0 ? 1 : -1
        }

        openness += ((docked ? 1 : 0) - openness) * min(1, CGFloat(dt) * 8)
        recoil *= CGFloat(pow(0.02, dt))
        bayOpen *= CGFloat(pow(0.12, dt)); flash *= CGFloat(pow(0.05, dt)); spin *= CGFloat(pow(0.1, dt))

        bayDoor.zRotation = -bayOpen * 1.15
        bayGlow.alpha = bayOpen * 0.88

        if followsBuoy && !docked && body.xScale * facing < 0 { body.xScale = facing }
        else { body.xScale += (facing - body.xScale) * min(1, CGFloat(dt) * 6) }

        // Pitch hull subtly with vertical dive velocity & surface swell
        let divePitch = max(-0.24, min(0.24, -vy * 0.00055)) * (body.xScale >= 0 ? 1 : -1)
        let swellPitch = -atan(swellSlope) * 0.24 * (1 - openness * 0.5) * max(0, 1 - depthFraction * 2)
        body.zRotation = swellPitch + divePitch + CGFloat(sin(clock * 0.85)) * 0.018 - recoil * 0.10 * body.xScale - vx * 0.0005

        // Articulated forward dive plane pivots cleanly into climbs & dives
        divePlane.zRotation = max(-0.42, min(0.42, -vy * 0.0014))

        if !periscope.hasActions() { periscope.position = CGPoint(x: -3, y: 15.5 + openness * 7.5) }
        hatchLid.zRotation = openness * 1.38
        // Raise ONLY the brass hatch lid above thingLayer (4.5 + 0.95 = 5.45 > 5) while open,
        // keeping the submarine hull (4.6) behind foreground items at all times.
        let wantLidZ: CGFloat = (docked || openness > 0.05) ? 0.95 : 0.15
        if hatchLid.zPosition != wantLidZ { hatchLid.zPosition = wantLidZ }

        position = CGPoint(x: x, y: -(y + recoil * 4))
        // Track from the rendered lens. Keep the beam forward while the submarine
        // moves into range, then aim directly as the buoy bobs or the hull pitches.
        var desiredBeamAngle: CGFloat = 0
        var buoyInCone = false
        if let aim = aimPoint, !docked, followsBuoy, let world = parent {
            let target = body.convert(CGPoint(x: aim.x, y: -aim.y), from: world)
            let dx = target.x - beam.position.x
            if dx > 0 {
                let angle = atan2(target.y - beam.position.y, dx)
                buoyInCone = abs(angle) <= 0.62
                desiredBeamAngle = max(-0.62, min(0.62, angle))
            }
        } else if let aim = aimPoint, !docked {
            let dxWorld = (aim.x - x) * facingSign
            let dyUp = -(aim.y - y) // SpriteKit y is UP
            if dxWorld > 12 {
                desiredBeamAngle = max(-0.62, min(0.62, atan2(dyUp, dxWorld)))
            }
        } else {
            desiredBeamAngle = CGFloat(sin(clock * 0.42)) * (0.06 + depthFraction * 0.14)
        }
        if followsBuoy && !docked {
            beamAngle = desiredBeamAngle
        } else {
            let delta = desiredBeamAngle - beamAngle
            beamAngle += atan2(sin(delta), cos(delta)) * min(1, CGFloat(dt) * 7.5)
        }
        beam.zRotation = beamAngle
        let deepLight = min(1, max(0, depthFraction))
        let beamScaleW: CGFloat = 1.0 + deepLight * 0.72
        let beamScaleH: CGFloat = 1.0 + deepLight * 0.58
        beam.size = CGSize(width: 165 * beamScaleW, height: 86 * beamScaleH)
        let aimBoost: CGFloat = (aimPoint != nil && deepLight > 0.10 && (!followsBuoy || buoyInCone)) ? 0.14 : 0
        beam.alpha = min(0.68, 0.16 + deepLight * 0.30 + openness * 0.20 + flash * 0.18 + aimBoost)

        let bowBreath = 0.34 + 0.08 * CGFloat(sin(clock * 1.7))
        bowGlow.alpha = min(1, bowBreath + deepLight * 0.24 + openness * 0.22 + flash * 0.48)

        for (i, glow) in portGlows.enumerated() {
            let breath = 0.28 + 0.08 * CGFloat(sin(clock * 1.9 + Double(i) * 0.9))
            glow.alpha = min(1, breath + deepLight * 0.18 + openness * 0.22 + flash * 0.50)
        }

        // On-hull brass bathometer drag gauge (illuminates smoothly while dragging underwater)
        let showDial = dragFathom != nil
        dialVis += ((showDial ? 1 : 0) - dialVis) * min(1, CGFloat(dt) * 11)
        dialGroup.isHidden = dialVis < 0.01
        dialGroup.alpha = dialVis
        if let f = dragFathom {
            // Map fathom 0..2 clockwise across 270°: 0 -> +135° (3π/4), 1 (thermocline) -> 0°, 2 -> -135° (-3π/4)
            let clamped = CGFloat(min(2, max(0, f)))
            let targetAngle = CGFloat.pi * 0.75 - clamped * CGFloat.pi * 0.75
            dialNeedleAngle += (targetAngle - dialNeedleAngle) * min(1, CGFloat(dt) * 16)
            dialNeedle.zRotation = dialNeedleAngle
            dialGroup.setScale(0.86 + dialVis * 0.14)
        }

        // Propeller spin-up & wake bubbles (also kicks gently during vertical diving!)
        let diveThrust = min(1.0, abs(vy) / 260)
        let angularSpeed = (docked ? 4.5 : 12.0) * (1 + Double(spin) * 3.4 + Double(diveThrust) * 1.4)
        propAngle += angularSpeed * dt
        propBlades.yScale = max(0.14, CGFloat(abs(sin(propAngle))))
        propBlur.alpha = min(0.55, spin * 0.52 + diveThrust * 0.18)
        wake.particleBirthRate = docked ? 0 : (1.8 + spin * 9.0 + diveThrust * 4.5)
    }
}

// MARK: - The illustrated seabird that carries settled tasks into the sky

/// Anything a seabird can land on and carry off: a task buoy, or a message bottle.
@MainActor protocol BirdPerch: AnyObject {
    var id: UUID { get }
    var x: CGFloat { get set }
    var y: CGFloat { get set }
    var r: CGFloat { get }
    /// Called every frame of the carry with where the bird is holding it and how small it has become.
    func carriedAway(scale: CGFloat)
}

extension ThingNode: BirdPerch {
    func carriedAway(scale: CGFloat) {
        carried = true; position = CGPoint(x: x, y: -y); setScale(scale); cloud.alpha = 0
    }
}

@MainActor final class Bird {
    enum State { case away, approach, ready, retreat, carry }
    let node = SKNode()
    private(set) var state = State.away
    private(set) var targetID: UUID?
    private(set) var start: TimeInterval = 0
    var currentPos: CGPoint { pos }
    var size: CGFloat = 1
    private var from = CGPoint(x: -40, y: 30), pos = CGPoint(x: -40, y: 30), carryFrom = CGPoint.zero
    /// The sky glow when the current phase began, so turning back mid-way fades from where it is instead of jumping.
    private var glowFrom: CGFloat?
    private let wingBack = SKSpriteNode(texture: Art.birdWing)
    private let wingFront = SKSpriteNode(texture: Art.birdWing)
    private let bodySprite = SKSpriteNode(texture: Art.birdBody)
    private let feet = SKSpriteNode(texture: Art.birdFeet)

    init() {
        wingBack.anchorPoint = CGPoint(x: 0.15, y: 0.35)
        wingBack.size = CGSize(width: 21, height: 11)
        wingBack.position = CGPoint(x: -1, y: 1.5)
        wingBack.color = NSColor(red: 0.72, green: 0.78, blue: 0.84, alpha: 1)
        wingBack.colorBlendFactor = 0.35
        wingBack.zPosition = -0.1
        node.addChild(wingBack)

        feet.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        feet.size = CGSize(width: 10, height: 8)
        feet.position = CGPoint(x: 0, y: -2.2)
        feet.alpha = 0
        feet.zPosition = -0.05
        node.addChild(feet)

        bodySprite.size = CGSize(width: 26, height: 12.5)
        bodySprite.zPosition = 0.0
        node.addChild(bodySprite)

        wingFront.anchorPoint = CGPoint(x: 0.15, y: 0.35)
        wingFront.size = CGSize(width: 22, height: 12)
        wingFront.position = CGPoint(x: -2, y: 1.0)
        wingFront.zPosition = 0.1
        node.addChild(wingFront)

        node.alpha = 0
    }

    func approach(_ target: some BirdPerch, from clock: TimeInterval) {
        state = .approach; targetID = target.id; start = clock; from = pos.x < 0 ? CGPoint(x: -40, y: 30) : pos; node.alpha = 1; glowFrom = nil
    }
    func perch(on target: some BirdPerch, from clock: TimeInterval) {
        perch(on: target, at: CGPoint(x: target.x, y: target.y - target.r * 1.4 - 6))
    }
    func perch(on target: some BirdPerch, at p: CGPoint) {
        targetID = target.id; state = .ready; pos = p; node.alpha = 1; feet.alpha = 1
    }
    func retreat(from clock: TimeInterval) { state = .retreat; start = clock; from = pos; targetID = nil; feet.alpha = 0; glowFrom = nil }
    func carry(from clock: TimeInterval) { state = .carry; start = clock; from = pos; feet.alpha = 1; glowFrom = nil }
    func reset() {
        state = .away; targetID = nil; node.alpha = 0; feet.alpha = 0; pos = CGPoint(x: -40, y: 30)
    }

    func update<P: BirdPerch>(clock: TimeInterval, nodes: [UUID: P], skyGlow: SKSpriteNode?, onCarried: (UUID) -> Void, onReady: () -> Void) {
        let ease = { (t: Double) in 1 - pow(1 - t, 3) }
        var flapSpeed = 10.0
        if glowFrom == nil { glowFrom = skyGlow?.alpha ?? 0 }
        let g0 = glowFrom ?? 0
        switch state {
        case .away: return
        case .approach:
            guard let id = targetID, let t = nodes[id] else { retreat(from: clock); return }
            let p = min(1, max(0, (clock - start) / 2)), ang = p * .pi * 2.4, rad = (1 - ease(p)) * 70
            pos.x = from.x + (t.x - from.x) * CGFloat(ease(p)) + CGFloat(cos(ang) * rad * 0.7)
            pos.y = max(14, from.y + (t.y - t.r * 1.4 - 11 - from.y) * CGFloat(ease(p)) + CGFloat(sin(ang) * rad * 0.28))
            skyGlow?.alpha = g0 + (0.30 - g0) * CGFloat(p)
            if p >= 1 { state = .ready; feet.alpha = 1; onReady() }
        case .ready:
            guard let id = targetID, let t = nodes[id] else { retreat(from: clock); return }
            flapSpeed = 6
            pos.x += (t.x - pos.x) * 0.4; pos.y += (t.y - t.r * 1.4 - 6 - pos.y) * 0.4
        case .retreat:
            let p = min(1, max(0, (clock - start) / 0.65))
            pos.x = from.x + (-40 - from.x) * CGFloat(ease(p)); pos.y = from.y + (16 - from.y) * CGFloat(ease(p))
            skyGlow?.alpha = g0 * CGFloat(1 - p)
            if p >= 1 { state = .away; node.alpha = 0 }
        case .carry:
            flapSpeed = 16
            guard let id = targetID, let t = nodes[id] else { state = .away; node.alpha = 0; return }
            let p = min(1, max(0, (clock - start) / 1.5))
            if p < 0.12 { let q = ease(p / 0.12); pos.x = from.x + (t.x - from.x) * CGFloat(q); pos.y = from.y + (t.y - t.r * 1.4 - 5 - from.y) * CGFloat(q); carryFrom = pos }
            else {
                let q = (p - 0.12) / 0.88
                pos.x = carryFrom.x + 500 * CGFloat(ease(q))
                pos.y = carryFrom.y + (-60 - carryFrom.y) * CGFloat(q * q * 0.7 + q * 0.3) + CGFloat(sin(q * 7) * 4)
                t.x = pos.x; t.y = pos.y + t.r * 1.3 * CGFloat(1 - q * 0.5) + 5
                t.carriedAway(scale: CGFloat(1 - q * 0.5))
            }
            skyGlow?.alpha = max(0, g0 * CGFloat(1 - p))
            if p >= 1 { state = .away; node.alpha = 0; feet.alpha = 0; targetID = nil; onCarried(id) }
        }
        let flap = CGFloat(sin(clock * flapSpeed))
        wingFront.zRotation = 0.22 + flap * 0.72
        wingFront.yScale = 0.68 + abs(flap) * 0.42
        wingBack.zRotation = 0.34 - flap * 0.58
        wingBack.yScale = 0.65 + abs(flap) * 0.35
        node.position = CGPoint(x: pos.x, y: -pos.y)
        node.xScale = state == .retreat ? -size : size
        node.yScale = size
    }
}

// MARK: - Pelagic shark that swims in to eat a discarded buoy or creature

@MainActor final class Shark {
    let node = SKNode()
    private let body = SKSpriteNode(texture: Art.sharkBody)
    private let jaw = SKSpriteNode(texture: Art.sharkJaw)
    private let tail = SKSpriteNode(texture: Art.sharkTail)
    let prey: ThingNode
    let start: TimeInterval
    let fromX: CGFloat
    let toX: CGFloat
    let targetPos: CGPoint
    let dir: CGFloat
    let baseScale: CGFloat
    var chomped = false
    var done = false

    init(prey: ThingNode, start: TimeInterval, sceneWidth: CGFloat, scale: CGFloat) {
        self.prey = prey
        self.start = start
        self.targetPos = CGPoint(x: prey.x, y: prey.y)
        self.dir = prey.x < sceneWidth * 0.5 ? 1 : -1
        self.fromX = dir > 0 ? -96 : sceneWidth + 96
        self.toX = dir > 0 ? sceneWidth + 110 : -110
        self.baseScale = max(0.76, scale)
        node.name = "shark"

        body.size = CGSize(width: 96, height: 52)
        body.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        body.zPosition = 0.1
        node.addChild(body)

        jaw.size = CGSize(width: 32, height: 26)
        jaw.anchorPoint = CGPoint(x: 6.0 / 32.0, y: 10.0 / 26.0)
        jaw.position = CGPoint(x: 16, y: -9.5)
        jaw.zPosition = 0.05
        node.addChild(jaw)

        tail.size = CGSize(width: 34, height: 42)
        tail.anchorPoint = CGPoint(x: 0.94, y: 0.50)
        tail.position = CGPoint(x: -41.5, y: -5.5)
        tail.zPosition = 0.04
        node.addChild(tail)

        node.xScale = dir * baseScale
        node.yScale = baseScale
        node.position = CGPoint(x: fromX, y: -(targetPos.y + 24))
    }

    func update(clock: TimeInterval, onChomp: (CGPoint) -> Void) {
        guard !done else { return }
        let elapsed = clock - start
        let approachDur: TimeInterval = 0.40
        let swallowDur: TimeInterval = 0.16
        let exitDur: TimeInterval = 0.68
        let tailWave = CGFloat(sin(clock * 19))
        tail.zRotation = tailWave * 0.24
        tail.xScale = 0.90 + abs(tailWave) * 0.14

        // Nose reaches the prey at end of approach; shark surges forward over the prey to swallow it whole.
        let approachCenterX = targetPos.x - dir * 34 * baseScale
        let swallowCenterX = targetPos.x - dir * 4 * baseScale

        if elapsed < approachDur {
            let p = max(0, min(1, elapsed / approachDur))
            let ease = 1 - pow(1 - p, 2.2)
            let x = fromX + (approachCenterX - fromX) * CGFloat(ease)
            let y = (targetPos.y + 22) + (targetPos.y - (targetPos.y + 22)) * CGFloat(ease)
            node.position = CGPoint(x: x, y: -y)
            node.xScale = dir * baseScale
            node.yScale = baseScale
            node.zRotation = dir * CGFloat(0.14 * (1 - p) + 0.04)
            // Jaw opens wide as the shark closes in on the prey.
            let openAmt = p < 0.22 ? 0.06 : min(1, (p - 0.22) / 0.66)
            jaw.zRotation = -CGFloat(openAmt) * 0.54
            if p > 0.72 {
                let jitter = CGFloat(sin(clock * 55)) * 1.8
                prey.position = CGPoint(x: prey.x + jitter, y: -prey.y)
            }
            return
        }

        if elapsed < approachDur + swallowDur {
            let s = max(0, min(1, (elapsed - approachDur) / swallowDur))
            let glide = CGFloat(s * (2 - s))
            let x = approachCenterX + (swallowCenterX - approachCenterX) * glide
            let y = targetPos.y
            node.position = CGPoint(x: x, y: -y)
            node.xScale = dir * baseScale
            node.yScale = baseScale
            node.zRotation = dir * CGFloat(0.04 * (1 - s))
            // Keep jaws wide open as prey is drawn inside, then snap cleanly shut over it.
            let closeAmt = s < 0.42 ? 0.0 : min(1.0, (s - 0.42) / 0.58)
            jaw.zRotation = -0.54 * CGFloat(1 - closeAmt) + 0.04 * CGFloat(closeAmt)
            // Draw prey straight into the open mouth and shrink it away as the shark swallows it.
            let pull = CGFloat(s * s)
            let mouthX = x + dir * 20 * baseScale
            let mouthY = y + 2 * baseScale
            prey.position = CGPoint(
                x: targetPos.x + (mouthX - targetPos.x) * pull,
                y: -(targetPos.y + (mouthY - targetPos.y) * pull)
            )
            prey.setScale(max(0.14, 1 - 0.86 * pull))
            prey.alpha = CGFloat(max(0, 1 - max(0, (s - 0.45) / 0.55)))
            prey.cloud.alpha = CGFloat(max(0, 1 - s * 2.4))
            return
        }

        if !chomped {
            chomped = true
            jaw.zRotation = 0.04
            prey.cloud.removeFromParent()
            prey.removeFromParent()
            onChomp(targetPos)
        }

        let q = max(0, min(1, (elapsed - approachDur - swallowDur) / exitDur))
        let exitEase = q * q * 0.35 + q * 0.65
        let x = swallowCenterX + (toX - swallowCenterX) * CGFloat(exitEase)
        let y = targetPos.y + CGFloat(exitEase) * 44
        node.position = CGPoint(x: x, y: -y)
        node.zRotation = -dir * CGFloat(0.12 * min(1, q * 1.6))
        // Subtle satisfied gulp pulse right after swallowing before gliding away.
        let gulp = q < 0.28 ? CGFloat(sin((q / 0.28) * .pi)) : 0
        node.xScale = dir * baseScale * (1 - 0.05 * gulp)
        node.yScale = baseScale * (1 + 0.11 * gulp)
        jaw.zRotation = 0.04 * CGFloat(max(0, 1 - q * 5))
        if q > 0.72 {
            node.alpha = CGFloat(max(0, 1 - (q - 0.72) / 0.28))
        }
        if q >= 1 {
            done = true
            node.removeFromParent()
        }
    }
}

// MARK: - GPU-warped 1D spring-column water surface (zero per-frame SKShapeNode path rebuilds)

@MainActor final class WaterSurface {
    let fillSprite = SKSpriteNode(texture: Art.springWaterFill)
    let meniscusSprite = SKSpriteNode(texture: Art.springWaterMeniscus)
    let membraneSprite = SKSpriteNode(texture: Art.springWaterMeniscus)
    // Calm-idle GPU-scrolling wave tiles: 0 SKWarpGeometryGrid allocations, dynamically sized to any viewport width!
    private var calmFills: [SKSpriteNode] = []
    private var calmMenisci: [SKSpriteNode] = []
    private weak var attachedWorld: SKNode?
    private var lastTopWater: NSColor = NSColor(red: 0.08, green: 0.30, blue: 0.45, alpha: 1)

    private let columns = 32
    private var springH: [Float]
    private var springV: [Float]
    private var leftDelta: [Float]
    private var rightDelta: [Float]
    private var totalOffset: [Float]
    private let sourcePositions: [SIMD2<Float>]
    private var destFill: [SIMD2<Float>]
    private var destMen: [SIMD2<Float>]

    private var width: CGFloat = 360
    private var waterY: CGFloat = 190
    private var isChart = false
    private let marginX: CGFloat = 24
    private let fillH: CGFloat = 84
    private let menH: CGFloat = 22
    private let calmPeriod: CGFloat = 377
    private var usingWarp = false
    private var lastClock: TimeInterval = 0
    private var lastStorm: CGFloat = 0
    private(set) var waveEnergy: Float = 0

    var isActive: Bool { waveEnergy > 0.04 }

    init() {
        let count = columns + 1
        springH = [Float](repeating: 0, count: count)
        springV = [Float](repeating: 0, count: count)
        leftDelta = [Float](repeating: 0, count: count)
        rightDelta = [Float](repeating: 0, count: count)
        totalOffset = [Float](repeating: 0, count: count)

        var src = [SIMD2<Float>](repeating: .zero, count: count * 2)
        for i in 0..<count {
            let u = Float(i) / Float(columns)
            src[i] = SIMD2<Float>(u, 0)
            src[count + i] = SIMD2<Float>(u, 1)
        }
        sourcePositions = src
        destFill = src
        destMen = src

        fillSprite.anchorPoint = .zero
        fillSprite.colorBlendFactor = 1
        fillSprite.zPosition = -5.6
        fillSprite.subdivisionLevels = 1
        fillSprite.isHidden = true

        meniscusSprite.anchorPoint = .zero
        meniscusSprite.color = NSColor(red: 0.97, green: 0.98, blue: 0.96, alpha: 1)
        meniscusSprite.colorBlendFactor = 1
        meniscusSprite.alpha = 0.88
        meniscusSprite.zPosition = 6.0
        meniscusSprite.subdivisionLevels = 1
        meniscusSprite.isHidden = true

        membraneSprite.anchorPoint = .zero
        membraneSprite.color = NSColor(red: 0.84, green: 0.96, blue: 1.0, alpha: 1)
        membraneSprite.colorBlendFactor = 1
        membraneSprite.blendMode = .add
        membraneSprite.alpha = 0
        membraneSprite.isHidden = true
        membraneSprite.zPosition = 6.2
        membraneSprite.subdivisionLevels = 1

        ensureCalmTiles(count: 4)
    }

    private func ensureCalmTiles(count needed: Int) {
        while calmFills.count < needed {
            let cf = SKSpriteNode(texture: Art.calmWaveFillTile)
            cf.anchorPoint = .zero
            cf.colorBlendFactor = 1
            cf.color = lastTopWater
            cf.size = CGSize(width: calmPeriod, height: fillH)
            cf.zPosition = -5.6
            cf.isHidden = usingWarp
            calmFills.append(cf)
            attachedWorld?.addChild(cf)

            let cm = SKSpriteNode(texture: Art.calmWaveMeniscusTile)
            cm.anchorPoint = .zero
            cm.color = NSColor(red: 0.97, green: 0.98, blue: 0.96, alpha: 1)
            cm.colorBlendFactor = 1
            cm.alpha = 0.88
            cm.size = CGSize(width: calmPeriod, height: 26)
            cm.zPosition = 6.0
            cm.isHidden = usingWarp
            calmMenisci.append(cm)
            attachedWorld?.addChild(cm)
        }
    }

    func attach(to world: SKNode) {
        attachedWorld = world
        for cf in calmFills { if cf.parent == nil { world.addChild(cf) } }
        for cm in calmMenisci { if cm.parent == nil { world.addChild(cm) } }
        world.addChild(fillSprite)
        world.addChild(meniscusSprite)
        world.addChild(membraneSprite)
    }

    func configure(width: CGFloat, waterY: CGFloat, topWater: NSColor, isChart: Bool) {
        self.width = max(40, width)
        self.waterY = waterY
        self.isChart = isChart
        self.lastTopWater = topWater
        let spanW = self.width + marginX * 2

        fillSprite.size = CGSize(width: spanW, height: fillH)
        fillSprite.position = CGPoint(x: -marginX, y: -(waterY + fillH))
        fillSprite.color = topWater

        meniscusSprite.size = CGSize(width: spanW, height: menH)
        meniscusSprite.position = CGPoint(x: -marginX, y: -(waterY + menH - 2.6))

        membraneSprite.size = CGSize(width: spanW, height: menH)
        membraneSprite.position = meniscusSprite.position

        let neededTiles = max(4, Int(ceil(self.width / calmPeriod)) + 2)
        ensureCalmTiles(count: neededTiles)
        for cf in calmFills {
            cf.size = CGSize(width: calmPeriod, height: fillH)
            cf.color = topWater
        }
        for cm in calmMenisci {
            cm.size = CGSize(width: calmPeriod, height: 26)
        }
    }

    /// Injects a physical vertical velocity ripple into the 1D spring water columns.
    /// Positive `velocity` pushes water down (trough); negative pulls a crest upward.
    func impulse(atWorldX x: CGFloat, velocity dv: CGFloat, radius: CGFloat = 24) {
        let spanW = width + marginX * 2
        guard spanW > 1 else { return }
        let count = columns + 1
        let clampedV = Float(max(-240, min(240, dv)))
        let colSpacing = spanW / CGFloat(columns)
        let rad = max(10, max(radius, colSpacing * 1.35))
        var injected = false
        for i in 0..<count {
            let wx = -marginX + (CGFloat(i) / CGFloat(columns)) * spanW
            let d = abs(wx - x)
            if d < rad {
                let w = Float(0.5 * (1.0 + cos(.pi * Double(d / rad))))
                springV[i] = max(-280, min(280, springV[i] + clampedV * w))
                injected = true
            }
        }
        if injected { waveEnergy = max(waveEnergy, abs(clampedV) * 0.12 + 0.5) }
    }

    /// Injects a gentle full-width heave (e.g., when plunging through or breaching the surface).
    func heave(power: CGFloat) {
        let count = columns + 1
        let p = Float(max(-160, min(160, power)))
        for i in 0..<count {
            let frac = Float(i) / Float(columns)
            let w = sin(Float.pi * frac)
            springV[i] = max(-240, min(240, springV[i] + p * w))
        }
        waveEnergy = max(waveEnergy, abs(p) * 0.12 + 0.5)
    }

    private func setWarpMode(_ enabled: Bool) {
        guard usingWarp != enabled else { return }
        usingWarp = enabled
        fillSprite.isHidden = !enabled
        meniscusSprite.isHidden = !enabled
        if !enabled {
            fillSprite.warpGeometry = nil
            meniscusSprite.warpGeometry = nil
            membraneSprite.warpGeometry = nil
            membraneSprite.isHidden = true
            membraneSprite.alpha = 0
        }
        for cf in calmFills { cf.isHidden = enabled }
        for cm in calmMenisci { cm.isHidden = enabled }
    }

    func update(clock: TimeInterval, dt: TimeInterval, pressN: CGFloat, storminess: CGFloat) {
        lastClock = clock
        let storm = min(1, max(0, storminess))
        lastStorm = storm
        let count = columns + 1

        // 1. Step 1D spring wave columns only when awake (zero physics CPU at calm idle!)
        if waveEnergy > 0.025 {
            let clampedDt = min(Float(dt), 1.0 / 24.0)
            let substeps = clampedDt > 0.022 ? 2 : 1
            let subDt = clampedDt / Float(substeps)
            let tension: Float = 155.0
            let damping: Float = 3.15
            let spread: Float = 0.24

            for _ in 0..<substeps {
                for i in 0..<count {
                    let acc = -tension * springH[i] - damping * springV[i]
                    springV[i] += acc * subDt
                    springH[i] += springV[i] * subDt
                    springH[i] = max(-18, min(18, springH[i]))
                }
                for _ in 0..<2 {
                    for i in 0..<count {
                        if i > 0 {
                            leftDelta[i] = spread * (springH[i] - springH[i - 1])
                            springV[i - 1] += leftDelta[i] * 22.0 * subDt
                        }
                        if i < count - 1 {
                            rightDelta[i] = spread * (springH[i] - springH[i + 1])
                            springV[i + 1] += rightDelta[i] * 22.0 * subDt
                        }
                    }
                    for i in 0..<count {
                        if i > 0 { springH[i - 1] += leftDelta[i] * 0.35 }
                        if i < count - 1 { springH[i + 1] += rightDelta[i] * 0.35 }
                    }
                }
                springH[0] *= 0.86; springV[0] *= 0.86
                springH[count - 1] *= 0.86; springV[count - 1] *= 0.86
            }

            var maxE: Float = 0
            for i in 0..<count {
                let e = abs(springH[i]) + abs(springV[i]) * 0.09
                if e > maxE { maxE = e }
            }
            waveEnergy = maxE
            if waveEnergy <= 0.025 {
                for i in 0..<count { springH[i] = 0; springV[i] = 0 }
                waveEnergy = 0
            }
        }

        let needWarp = waveEnergy > 0.025 || pressN > 0.004
        if !needWarp {
            // Calm idle fast-path: pure GPU-scrolling Retina tiles matching exact sine wavelength (λ = 2π·30 = 188.5px, 2 waves = 377px)
            setWarpMode(false)
            let speedPx: Double = 48.6 * (1.0 + Double(storm) * 0.25)
            let shift = CGFloat((clock * speedPx).truncatingRemainder(dividingBy: Double(calmPeriod)))
            let bob = CGFloat(sin(clock * 1.05)) * (isChart ? 0.55 : 0.95) * (1 + storm * 0.45)
            let neededTiles = max(4, Int(ceil(width / calmPeriod)) + 2)
            if calmFills.count < neededTiles { ensureCalmTiles(count: neededTiles) }
            let visibleTiles = min(calmFills.count, neededTiles)
            for i in 0..<calmFills.count {
                let show = i < visibleTiles
                calmFills[i].isHidden = !show
                calmMenisci[i].isHidden = !show
                guard show else { continue }
                let xPos = CGFloat(i) * calmPeriod - shift
                calmFills[i].position = CGPoint(x: xPos, y: -(waterY + fillH - 6.0) + bob)
                calmMenisci[i].position = CGPoint(x: xPos, y: -(waterY + 20.0) + bob)
            }
            return
        }

        // Active reactive surface path: 32-column GPU warp grid for physical splashes, cursor wakes & scroll-press bow
        setWarpMode(true)
        let spanW = width + marginX * 2
        let baseAmp: Float = 2.45 * (isChart ? 0.82 : 1.0) * (1.0 + Float(storm) * 0.45)
        let speedScale: Double = 1.0 + Double(storm) * 0.25
        let pressBowMax = Float(pressN * 16.5)
        let invFillH = 1.0 / Float(fillH)
        let invMenH = 1.0 / Float(menH)

        for i in 0..<count {
            let u = Float(i) / Float(columns)
            let wx = -marginX + CGFloat(u) * spanW
            let swell = baseAmp * Float(sin(Double(wx) / 30.0 + clock * 1.62 * speedScale))
            let bow: Float
            if pressBowMax > 0.01 {
                let normX = min(1, max(0, Float(wx / max(1, width))))
                bow = pressBowMax * sin(Float.pi * normX)
            } else {
                bow = 0
            }
            let off = swell + springH[i] + bow
            totalOffset[i] = off

            destFill[count + i].y = max(0.06, 1.0 - off * invFillH)
            let menShift = -off * invMenH
            destMen[i].y = menShift
            destMen[count + i].y = 1.0 + menShift
        }

        fillSprite.warpGeometry = SKWarpGeometryGrid(columns: columns, rows: 1,
                                                     sourcePositions: sourcePositions,
                                                     destinationPositions: destFill)
        let menGrid = SKWarpGeometryGrid(columns: columns, rows: 1,
                                         sourcePositions: sourcePositions,
                                         destinationPositions: destMen)
        meniscusSprite.warpGeometry = menGrid

        if pressN > 0.004 {
            membraneSprite.isHidden = false
            membraneSprite.warpGeometry = menGrid
            membraneSprite.alpha = min(0.88, pressN * 0.84)
        } else if !membraneSprite.isHidden {
            membraneSprite.isHidden = true
            membraneSprite.alpha = 0
        }
    }

    func height(atWorldX x: CGFloat) -> CGFloat {
        if !usingWarp {
            let amp: Double = 2.45 * (isChart ? 0.82 : 1.0) * (1.0 + Double(lastStorm) * 0.45)
            let speedScale: Double = 1.0 + Double(lastStorm) * 0.25
            let bob = sin(lastClock * 1.05) * (isChart ? 0.55 : 0.95) * (1 + Double(lastStorm) * 0.45)
            return waterY + CGFloat(amp * sin(Double(x) / 30.0 + lastClock * 1.62 * speedScale) - bob)
        }
        let spanW = width + marginX * 2
        guard spanW > 1 else { return waterY }
        let f = max(0, min(CGFloat(columns), ((x + marginX) / spanW) * CGFloat(columns)))
        let i0 = Int(f)
        let i1 = min(columns, i0 + 1)
        let frac = Float(f - CGFloat(i0))
        let off = totalOffset[i0] * (1 - frac) + totalOffset[i1] * frac
        return waterY + CGFloat(off)
    }

    func slope(atWorldX x: CGFloat) -> CGFloat {
        (height(atWorldX: x + 6) - height(atWorldX: x - 6)) / 12
    }
}

// MARK: - Purely visual Thermocline shimmer current (zero text or chart lines)

@MainActor final class ThermoclineBand: SKNode {
    private let ribbonA1 = SKSpriteNode(texture: Art.thermoclineRibbon)
    private let ribbonA2 = SKSpriteNode(texture: Art.thermoclineRibbon)
    private let ribbonB1 = SKSpriteNode(texture: Art.thermoclineRibbon)
    private let ribbonB2 = SKSpriteNode(texture: Art.thermoclineRibbon)
    private let pulseRibbon = SKSpriteNode(texture: Art.thermoclineRibbon)

    private var tileW: CGFloat = 520
    private var pulseEnergy: CGFloat = 0

    var isActive: Bool { pulseEnergy > 0.015 }

    override init() {
        super.init()
        let tintA = NSColor(red: 0.42, green: 0.78, blue: 0.90, alpha: 1)
        let tintB = NSColor(red: 0.48, green: 0.56, blue: 0.94, alpha: 1)
        for s in [ribbonA1, ribbonA2] {
            s.anchorPoint = CGPoint(x: 0, y: 0.5)
            s.color = tintA
            s.colorBlendFactor = 1
            s.blendMode = .add
            s.alpha = 0.24
            addChild(s)
        }
        for s in [ribbonB1, ribbonB2] {
            s.anchorPoint = CGPoint(x: 0, y: 0.5)
            s.color = tintB
            s.colorBlendFactor = 1
            s.blendMode = .add
            s.alpha = 0.18
            s.yScale = -1
            addChild(s)
        }
        pulseRibbon.anchorPoint = CGPoint(x: 0, y: 0.5)
        pulseRibbon.color = NSColor(red: 0.76, green: 0.94, blue: 1.0, alpha: 1)
        pulseRibbon.colorBlendFactor = 1
        pulseRibbon.blendMode = .add
        pulseRibbon.alpha = 0
        addChild(pulseRibbon)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(width: CGFloat, thermoY: CGFloat) {
        tileW = max(420, width + 80)
        position = CGPoint(x: 0, y: -thermoY)
        for s in [ribbonA1, ribbonA2] { s.size = CGSize(width: tileW, height: 42) }
        for s in [ribbonB1, ribbonB2] { s.size = CGSize(width: tileW, height: 34) }
        pulseRibbon.size = CGSize(width: max(40, width + 40), height: 36)
        pulseRibbon.position = CGPoint(x: -20, y: 0)
    }

    func pulse() {
        pulseEnergy = 1.0
    }

    func update(clock: TimeInterval, dt: TimeInterval) {
        let shiftA = CGFloat((clock * 9.5).truncatingRemainder(dividingBy: Double(tileW)))
        let shiftB = CGFloat((clock * 6.2).truncatingRemainder(dividingBy: Double(tileW)))
        let bobA = CGFloat(sin(clock * 0.7)) * 2.2
        let bobB = CGFloat(cos(clock * 0.55 + 1.2)) * 2.0

        ribbonA1.position = CGPoint(x: -shiftA - 20, y: bobA)
        ribbonA2.position = CGPoint(x: tileW - shiftA - 20, y: bobA)
        ribbonB1.position = CGPoint(x: shiftB - tileW - 20, y: bobB - 3)
        ribbonB2.position = CGPoint(x: shiftB - 20, y: bobB - 3)

        let breathe = 0.82 + 0.18 * CGFloat(sin(clock * 0.85))
        ribbonA1.alpha = 0.24 * breathe
        ribbonA2.alpha = 0.24 * breathe
        ribbonB1.alpha = 0.19 * breathe
        ribbonB2.alpha = 0.19 * breathe

        if pulseEnergy > 0.005 {
            pulseEnergy *= CGFloat(pow(0.04, dt))
            pulseRibbon.isHidden = false
            pulseRibbon.alpha = pulseEnergy * 0.44
        } else if !pulseRibbon.isHidden {
            pulseEnergy = 0
            pulseRibbon.alpha = 0
            pulseRibbon.isHidden = true
        }
    }
}

// MARK: - Manual Acoustic Sonar Sweep (zero CPU when idle; fires only on explicit user trigger)

@MainActor final class SonarFX: SKNode {
    private let wave = SKSpriteNode(texture: Art.sonarWave)
    private var origin = CGPoint.zero
    private var radius: CGFloat = 0
    private var prevRadius: CGFloat = 0
    private var maxRadius: CGFloat = 520
    private var elapsed: TimeInterval = 0
    private let duration: TimeInterval = 1.35
    private var hitIDs: Set<UUID> = []
    private(set) var isActive = false

    override init() {
        super.init()
        wave.color = NSColor(red: 0.56, green: 0.94, blue: 0.98, alpha: 1)
        wave.colorBlendFactor = 1
        wave.blendMode = .add
        wave.alpha = 0
        wave.isHidden = true
        addChild(wave)
    }
    required init?(coder: NSCoder) { fatalError() }

    func fire(from worldOrigin: CGPoint, maxRadius: CGFloat) {
        origin = worldOrigin
        self.maxRadius = max(240, maxRadius)
        radius = 0
        prevRadius = 0
        elapsed = 0
        hitIDs.removeAll()
        isActive = true
        wave.isHidden = false
        wave.position = CGPoint(x: worldOrigin.x, y: -worldOrigin.y)
        wave.size = CGSize(width: 16, height: 16)
        wave.alpha = 0.85
    }

    func update(dt: TimeInterval, nodes: [UUID: ThingNode]) {
        guard isActive else { return }
        prevRadius = radius
        elapsed += dt
        let p = min(1.0, elapsed / duration)
        let eased = 1.0 - pow(1.0 - p, 2.4)
        radius = 8 + CGFloat(eased) * maxRadius
        let diameter = radius * 2
        wave.size = CGSize(width: diameter, height: diameter)
        wave.alpha = CGFloat(pow(1.0 - p, 1.35)) * 0.78

        for (id, node) in nodes where !node.leaving && !node.carried && !hitIDs.contains(id) {
            let d = hypot(node.x - origin.x, node.y - origin.y)
            if d <= radius + 14 && d >= max(0, prevRadius - 14) {
                hitIDs.insert(id)
                node.triggerSonarEcho()
            }
        }

        if p >= 1.0 {
            isActive = false
            wave.isHidden = true
            wave.alpha = 0
            hitIDs.removeAll()
        }
    }
}

// MARK: - Pooled Bioluminescent Plankton Wake (28 pre-allocated sprites; 0% idle CPU)

@MainActor final class PlanktonWake: SKNode {
    private struct Mote {
        let sprite: SKSpriteNode
        var x: CGFloat = 0, y: CGFloat = 0
        var vx: CGFloat = 0, vy: CGFloat = 0
        var age: CGFloat = 0, life: CGFloat = 1
        var baseScale: CGFloat = 1
        var active = false
    }

    private static let palette: [NSColor] = [
        NSColor(red: 0.34, green: 0.94, blue: 0.92, alpha: 1),
        NSColor(red: 0.46, green: 0.96, blue: 0.74, alpha: 1),
        NSColor(red: 0.62, green: 0.76, blue: 1.00, alpha: 1),
        NSColor(red: 0.96, green: 0.86, blue: 0.54, alpha: 1)
    ]

    private var pool: [Mote] = []
    private var cursor = 0
    private(set) var activeCount = 0

    var isActive: Bool { activeCount > 0 }

    override init() {
        super.init()
        pool.reserveCapacity(28)
        for i in 0..<28 {
            let sp = SKSpriteNode(texture: Art.softSpec)
            sp.size = CGSize(width: 8, height: 8)
            sp.color = Self.palette[i % Self.palette.count]
            sp.colorBlendFactor = 1
            sp.blendMode = .add
            sp.alpha = 0
            sp.isHidden = true
            addChild(sp)
            pool.append(Mote(sprite: sp))
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func spawn(at worldPoint: CGPoint, velocity: CGVector, count: Int = 2) {
        for _ in 0..<count {
            let idx = cursor
            cursor = (cursor + 1) % pool.count
            if !pool[idx].active { activeCount += 1 }
            pool[idx].active = true
            pool[idx].age = 0
            pool[idx].life = CGFloat.random(in: 0.62...1.15)
            pool[idx].x = worldPoint.x + CGFloat.random(in: -7...7)
            pool[idx].y = worldPoint.y + CGFloat.random(in: -7...7)
            pool[idx].vx = velocity.dx * 0.14 + CGFloat.random(in: -16...16)
            pool[idx].vy = velocity.dy * 0.14 + CGFloat.random(in: -18...10)
            pool[idx].baseScale = CGFloat.random(in: 0.42...1.05)
            let sp = pool[idx].sprite
            sp.isHidden = false
            sp.position = CGPoint(x: pool[idx].x, y: -pool[idx].y)
            sp.setScale(pool[idx].baseScale * 0.6)
            sp.alpha = 0.01
        }
    }

    func update(dt: TimeInterval) {
        guard activeCount > 0 else { return }
        let fdt = CGFloat(dt)
        let drag = CGFloat(pow(0.18, dt))
        var alive = 0
        for i in pool.indices where pool[i].active {
            pool[i].age += fdt
            if pool[i].age >= pool[i].life {
                pool[i].active = false
                pool[i].sprite.isHidden = true
                pool[i].sprite.alpha = 0
                continue
            }
            alive += 1
            pool[i].vx *= drag
            pool[i].vy = pool[i].vy * drag - 6 * fdt // whisper-gentle buoyant drift upward
            pool[i].x += pool[i].vx * fdt
            pool[i].y += pool[i].vy * fdt
            let p = pool[i].age / pool[i].life
            let fadeIn = min(1, p * 5.0)
            let fadeOut = pow(max(0, 1 - p), 1.55)
            let sp = pool[i].sprite
            sp.position = CGPoint(x: pool[i].x, y: -pool[i].y)
            sp.alpha = fadeIn * fadeOut * 0.85
            sp.setScale(pool[i].baseScale * (0.65 + 0.55 * sin(p * .pi)))
        }
        activeCount = alive
    }
}
