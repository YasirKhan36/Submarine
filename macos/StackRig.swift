import AppKit
import SpriteKit

// The galvanized steel cradle that lets one buoy ride on another. The lower buoy's lantern comes off and a short
// four-legged tower bolts to its deck collar; a curved saddle strap at the top cups the upper buoy's hull and is
// clamped shut with two bolted lugs. The scene positions the rig on the lower buoy every frame and tilts it with
// the swell, so the pair moves as one rigid body.

/// Rig geometry, shared by the artwork, the layout, and hit testing. All values are in points, measured from the
/// lower buoy's centre with y pointing up.
struct StackRigGeometry: Equatable {
    let bottomR: CGFloat
    let topR: CGFloat

    /// Top of the lower buoy's crown, where the collar sits.
    var deckY: CGFloat { bottomR * 0.97 }
    /// Height of the open tower between the collar and the saddle.
    var tower: CGFloat { max(8, min(bottomR, topR) * 0.62) }
    /// Centre-to-centre distance between the two buoys.
    var lift: CGFloat { deckY + tower + topR * 0.78 }
    /// The saddle strap is an elliptical arc that follows the upper hull's lower curve.
    var saddleCenterY: CGFloat { lift - topR * 0.02 }
    var saddleRX: CGFloat { topR * 1.0 }
    var saddleRY: CGFloat { topR * 0.80 }
    var strap: CGFloat { max(2.4, topR * 0.15) }
    var tube: CGFloat { max(1.8, (bottomR + topR) * 0.045) }
    static let lugAngles: [CGFloat] = [202, 338].map { $0 * .pi / 180 }
    static let legAngles: [CGFloat] = [232, 308].map { $0 * .pi / 180 }

    func saddlePoint(_ angle: CGFloat, inset: CGFloat = 0) -> CGPoint {
        CGPoint(x: (saddleRX + inset) * cos(angle), y: saddleCenterY + (saddleRY + inset) * sin(angle))
    }
    var lugPoints: [CGPoint] { Self.lugAngles.map { saddlePoint($0) } }
}

@MainActor enum StackRigArt {
    private static var cache: [String: (back: SKTexture, front: SKTexture, size: CGSize, anchor: CGPoint)] = [:]

    /// Back (behind both buoys) and front (in front of both) layers, anchored at the deck so the tower can unfold
    /// from the collar.
    static func textures(_ g: StackRigGeometry) -> (back: SKTexture, front: SKTexture, size: CGSize, anchor: CGPoint) {
        let key = "\(Int((g.bottomR * 4).rounded()))-\(Int((g.topR * 4).rounded()))"
        if let hit = cache[key] { return hit }
        let width = ceil(max(g.bottomR * 1.5, g.saddleRX * 2 + g.strap * 2 + 6) + 6)
        let low = g.deckY - max(4, g.bottomR * 0.18)
        let high = g.lift + g.topR * 0.12
        let size = CGSize(width: width, height: ceil(high - low))
        let anchor = CGPoint(x: 0.5, y: (g.deckY - low) / size.height)
        let back = Art.image(size, scale: 3) { ctx, _ in
            ctx.translateBy(x: width / 2, y: -low)
            drawBack(ctx, g)
        }
        let front = Art.image(size, scale: 3) { ctx, _ in
            ctx.translateBy(x: width / 2, y: -low)
            drawFront(ctx, g)
        }
        let result = (back, front, size, anchor)
        cache[key] = result
        return result
    }

    /// A small brass-edged tag over the held buoy: "Let go to stack", or why it can't.
    private static var captions: [String: SKTexture] = [:]
    static func caption(_ text: String, warn: Bool, size points: CGFloat = 11) -> SKTexture {
        let key = (warn ? "!" : "") + "\(points)|" + text
        if let hit = captions[key] { return hit }
        let font = Art.roundedFont(size: points, weight: .semibold)
        let ink = warn ? NSColor(red: 1.0, green: 0.80, blue: 0.70, alpha: 1) : NSColor(red: 1.0, green: 0.93, blue: 0.78, alpha: 1)
        let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
        let textSize = attributed.size()
        let size = CGSize(width: ceil(textSize.width) + 20, height: ceil(textSize.height) + 9)
        let texture = Art.image(size, scale: 3) { ctx, s in
            // No box: glowing type, warm when it can stack, coral when it can't, like every label in the sea.
            let halo = NSShadow(); halo.shadowBlurRadius = 3.5; halo.shadowOffset = .zero
            halo.shadowColor = NSColor(red: 0.0, green: 0.04, blue: 0.10, alpha: 0.95)
            let glowing = NSMutableAttributedString(attributedString: attributed)
            glowing.addAttribute(.shadow, value: halo, range: NSRange(location: 0, length: glowing.length))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            for _ in 0..<2 { glowing.draw(at: CGPoint(x: (s.width - textSize.width) / 2, y: (s.height - textSize.height) / 2)) }
            NSGraphicsContext.restoreGraphicsState()
        }
        captions[key] = texture
        return texture
    }

    // MARK: Palette — hot-dip galvanized steel, with the sea's brass for the nuts

    private static let space = CGColorSpaceCreateDeviceRGB()
    private static func steel(_ shade: CGFloat = 1) -> CGGradient {
        let c: [(CGFloat, CGFloat, CGFloat)] = [(0.18, 0.22, 0.27), (0.47, 0.53, 0.59), (0.88, 0.91, 0.94), (0.63, 0.69, 0.74), (0.27, 0.31, 0.37)]
        return CGGradient(colorsSpace: space, colors: c.map { NSColor(red: $0.0 * shade, green: $0.1 * shade, blue: $0.2 * shade, alpha: 1).cgColor } as CFArray,
                          locations: [0, 0.28, 0.56, 0.78, 1])!
    }
    private static let brass = CGGradient(colorsSpace: space, colors: [
        NSColor(red: 0.98, green: 0.86, blue: 0.55, alpha: 1).cgColor,
        NSColor(red: 0.78, green: 0.57, blue: 0.25, alpha: 1).cgColor,
        NSColor(red: 0.40, green: 0.27, blue: 0.11, alpha: 1).cgColor
    ] as CFArray, locations: [0, 0.5, 1])!
    private static let edge = NSColor(red: 0.08, green: 0.11, blue: 0.15, alpha: 0.7).cgColor

    // MARK: Layers

    private static func drawBack(_ ctx: CGContext, _ g: StackRigGeometry) {
        // The two rear legs, darker and thinner because they sit in the shadow of the saddle.
        let rear = [(-1.0, 250.0), (1.0, 290.0)].map { (side, angle) in
            (CGPoint(x: CGFloat(side) * g.bottomR * 0.24, y: g.deckY + 0.5), g.saddlePoint(CGFloat(angle) * .pi / 180, inset: -g.strap * 0.2))
        }
        for (foot, head) in rear { tube(ctx, foot, head, width: g.tube * 0.82, shade: 0.55) }
        // Rear cross tie.
        let t: CGFloat = 0.45
        tube(ctx, lerp(rear[0].0, rear[0].1, t), lerp(rear[1].0, rear[1].1, t), width: g.tube * 0.55, shade: 0.5)
    }

    private static func drawFront(_ ctx: CGContext, _ g: StackRigGeometry) {
        let legs = StackRigGeometry.legAngles.enumerated().map { (i, angle) -> (CGPoint, CGPoint) in
            let side: CGFloat = i == 0 ? -1 : 1
            return (CGPoint(x: side * g.bottomR * 0.46, y: g.deckY - 0.5), g.saddlePoint(angle, inset: g.strap * 0.15))
        }

        // Soft occlusion on the upper hull just above the strap, so the buoy reads as sitting *in* the saddle.
        ctx.saveGState()
        let aoRect = CGRect(x: -g.saddleRX * 0.9, y: g.saddleCenterY - g.saddleRY - g.strap * 0.2, width: g.saddleRX * 1.8, height: g.saddleRY * 0.75)
        ctx.addEllipse(in: aoRect); ctx.clip()
        let ao = CGGradient(colorsSpace: space, colors: [NSColor(white: 0, alpha: 0.30).cgColor, NSColor(white: 0, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(ao, start: CGPoint(x: 0, y: aoRect.minY), end: CGPoint(x: 0, y: aoRect.minY + aoRect.height * 0.55), options: [])
        ctx.restoreGState()

        // King post from the collar to the bottom of the saddle, with a flanged boss where it meets the strap.
        let postTop = CGPoint(x: 0, y: g.saddleCenterY - g.saddleRY)
        tube(ctx, CGPoint(x: 0, y: g.deckY), postTop, width: g.tube * 1.15, shade: 0.92)

        // X bracing between the front legs, then the legs themselves on top of it.
        let a = (lerp(legs[0].0, legs[0].1, 0.12), lerp(legs[1].0, legs[1].1, 0.12))
        let b = (lerp(legs[0].0, legs[0].1, 0.82), lerp(legs[1].0, legs[1].1, 0.82))
        tube(ctx, a.0, b.1, width: g.tube * 0.5, shade: 0.8)
        tube(ctx, a.1, b.0, width: g.tube * 0.5, shade: 0.8)
        for (foot, head) in legs { tube(ctx, foot, head, width: g.tube, shade: 1) }
        nut(ctx, lerp(a.0, b.1, 0.5), radius: max(1.1, g.tube * 0.5))

        // Saddle strap: an elliptical steel band cupping the hull, lit from above.
        saddle(ctx, g)
        nut(ctx, postTop, radius: max(1.3, g.tube * 0.62))

        // Gusset plates where each leg is welded to the strap.
        for (_, head) in legs {
            ctx.setFillColor(NSColor(red: 0.42, green: 0.48, blue: 0.54, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: head.x - g.tube * 0.8, y: head.y - g.tube * 0.8, width: g.tube * 1.6, height: g.tube * 1.6))
            ctx.setStrokeColor(edge); ctx.setLineWidth(0.5)
            ctx.strokeEllipse(in: CGRect(x: head.x - g.tube * 0.8, y: head.y - g.tube * 0.8, width: g.tube * 1.6, height: g.tube * 1.6))
        }

        // Clamp lugs closing the saddle at both ends, each with a brass nut.
        for p in g.lugPoints {
            let lr = max(2.0, g.strap * 0.78)
            let lug = CGRect(x: p.x - lr, y: p.y - lr, width: lr * 2, height: lr * 2)
            ctx.saveGState()
            ctx.addEllipse(in: lug); ctx.clip()
            ctx.drawLinearGradient(steel(0.85), start: CGPoint(x: p.x - lr, y: p.y - lr), end: CGPoint(x: p.x + lr, y: p.y + lr), options: [])
            ctx.restoreGState()
            ctx.setStrokeColor(edge); ctx.setLineWidth(0.6); ctx.strokeEllipse(in: lug)
            nut(ctx, p, radius: lr * 0.6)
        }

        // Deck collar bolted round the lower buoy's crown, with feet under each leg.
        let collarH = max(2.6, g.bottomR * 0.17)
        let collar = CGRect(x: -g.bottomR * 0.6, y: g.deckY - collarH * 0.62, width: g.bottomR * 1.2, height: collarH)
        let collarPath = CGPath(roundedRect: collar, cornerWidth: collarH * 0.45, cornerHeight: collarH * 0.45, transform: nil)
        ctx.saveGState()
        ctx.addPath(collarPath); ctx.clip()
        ctx.drawLinearGradient(steel(0.95), start: CGPoint(x: 0, y: collar.minY), end: CGPoint(x: 0, y: collar.maxY), options: [])
        ctx.restoreGState()
        ctx.addPath(collarPath); ctx.setStrokeColor(edge); ctx.setLineWidth(0.6); ctx.strokePath()
        for x in [-0.46, 0, 0.46] as [CGFloat] {
            nut(ctx, CGPoint(x: x * g.bottomR, y: collar.midY), radius: max(1.0, collarH * 0.32))
        }
    }

    private static func saddle(_ ctx: CGContext, _ g: StackRigGeometry) {
        let arc = CGMutablePath()
        let from = StackRigGeometry.lugAngles[0], to = StackRigGeometry.lugAngles[1]
        let steps = 28
        for i in 0...steps {
            let p = g.saddlePoint(from + (to - from) * CGFloat(i) / CGFloat(steps))
            if i == 0 { arc.move(to: p) } else { arc.addLine(to: p) }
        }
        let band = arc.copy(strokingWithWidth: g.strap, lineCap: .round, lineJoin: .round, miterLimit: 2)
        ctx.saveGState()
        ctx.addPath(band); ctx.clip()
        // Lit on its upper (inner) rim, falling into shadow on the outer underside.
        let shade = CGGradient(colorsSpace: space, colors: [
            NSColor(red: 0.92, green: 0.95, blue: 0.97, alpha: 1).cgColor,
            NSColor(red: 0.62, green: 0.68, blue: 0.74, alpha: 1).cgColor,
            NSColor(red: 0.30, green: 0.35, blue: 0.41, alpha: 1).cgColor
        ] as CFArray, locations: [0, 0.45, 1])!
        ctx.translateBy(x: 0, y: g.saddleCenterY)
        ctx.scaleBy(x: g.saddleRX / g.saddleRY, y: 1)
        ctx.drawRadialGradient(shade, startCenter: .zero, startRadius: g.saddleRY - g.strap * 0.55,
                               endCenter: .zero, endRadius: g.saddleRY + g.strap * 0.55, options: [])
        ctx.restoreGState()
        ctx.addPath(band); ctx.setStrokeColor(edge); ctx.setLineWidth(0.6); ctx.strokePath()
        // A sharp specular glint on the right shoulder of the strap.
        let glint = CGMutablePath()
        for i in 0...8 {
            let p = g.saddlePoint((300 + CGFloat(i) * 3) * .pi / 180, inset: -g.strap * 0.22)
            if i == 0 { glint.move(to: p) } else { glint.addLine(to: p) }
        }
        ctx.addPath(glint); ctx.setStrokeColor(NSColor(white: 1, alpha: 0.85).cgColor)
        ctx.setLineWidth(max(0.6, g.strap * 0.22)); ctx.setLineCap(.round); ctx.strokePath()
        // Rivets along the strap.
        for deg in [244, 270, 296] as [CGFloat] {
            let p = g.saddlePoint(deg * .pi / 180)
            let rr = max(0.7, g.strap * 0.2)
            ctx.setFillColor(NSColor(red: 0.20, green: 0.24, blue: 0.29, alpha: 0.9).cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2))
            ctx.setFillColor(NSColor(white: 1, alpha: 0.7).cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - rr * 0.2, y: p.y + rr * 0.1, width: rr * 0.7, height: rr * 0.7))
        }
    }

    // MARK: Parts

    private static func tube(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, width: CGFloat, shade: CGFloat) {
        let path = CGMutablePath(); path.move(to: a); path.addLine(to: b)
        let outline = path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
        let length = max(0.001, hypot(b.x - a.x, b.y - a.y))
        let n = CGPoint(x: -(b.y - a.y) / length, y: (b.x - a.x) / length)
        let side: CGFloat = n.x + n.y >= 0 ? 1 : -1   // keep the highlight on the upper-right face
        let mid = lerp(a, b, 0.5)
        ctx.saveGState()
        ctx.addPath(outline); ctx.clip()
        ctx.drawLinearGradient(steel(shade),
                               start: CGPoint(x: mid.x - n.x * side * width / 2, y: mid.y - n.y * side * width / 2),
                               end: CGPoint(x: mid.x + n.x * side * width / 2, y: mid.y + n.y * side * width / 2),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
        ctx.addPath(outline); ctx.setStrokeColor(edge); ctx.setLineWidth(0.5); ctx.strokePath()
    }

    private static func nut(_ ctx: CGContext, _ c: CGPoint, radius r: CGFloat) {
        let hex = CGMutablePath()
        for i in 0..<6 {
            let angle = CGFloat(i) * .pi / 3 + .pi / 6
            let p = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
            if i == 0 { hex.move(to: p) } else { hex.addLine(to: p) }
        }
        hex.closeSubpath()
        ctx.saveGState()
        ctx.addPath(hex); ctx.clip()
        ctx.drawLinearGradient(brass, start: CGPoint(x: c.x + r, y: c.y + r), end: CGPoint(x: c.x - r, y: c.y - r), options: [])
        ctx.restoreGState()
        ctx.addPath(hex); ctx.setStrokeColor(NSColor(red: 0.25, green: 0.16, blue: 0.06, alpha: 0.8).cgColor)
        ctx.setLineWidth(0.4); ctx.strokePath()
    }

    private static func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

/// One cradle, owned by the scene and keyed by the lower buoy. `deploy` springs between folded (0) and standing (1).
@MainActor final class StackRig: SKNode {
    let back = SKSpriteNode()
    let front = SKSpriteNode()
    private(set) var geometry = StackRigGeometry(bottomR: 12, topR: 12)
    var deploy: CGFloat = 0
    var deployV: CGFloat = 0
    var deployTarget: CGFloat = 0
    /// How solid the rig looks: 1 for a real stack, lower while it's only a preview.
    var solidity: CGFloat = 1
    private var shownSolidity: CGFloat = 0

    override init() {
        super.init()
        back.zPosition = -0.6
        front.zPosition = 0.6
        addChild(back); addChild(front)
    }
    required init?(coder: NSCoder) { fatalError() }

    func fit(_ g: StackRigGeometry) {
        guard g != geometry || back.texture == nil else { return }
        geometry = g
        let art = StackRigArt.textures(g)
        for sprite in [back, front] {
            sprite.texture = sprite === back ? art.back : art.front
            sprite.size = art.size
            sprite.anchorPoint = art.anchor
            sprite.position = CGPoint(x: 0, y: g.deckY)
        }
    }

    /// Critically-under-damped spring so the tower overshoots a touch as it stands up, and rings when a buoy lands.
    func step(_ dt: CGFloat) {
        let k: CGFloat = 340, damping: CGFloat = 17
        deployV += ((deployTarget - deploy) * k - deployV * damping) * dt
        deploy += deployV * dt
        shownSolidity += (solidity - shownSolidity) * min(1, dt * 14)
        let d = max(0, deploy)
        for sprite in [back, front] {
            sprite.yScale = d
            sprite.xScale = 0.72 + 0.28 * min(1.1, d)
        }
        alpha = min(1, d * 2.5) * shownSolidity
        isHidden = alpha < 0.01
    }

    var retired: Bool { deployTarget == 0 && deploy < 0.03 && abs(deployV) < 0.2 }

    /// The clamp snaps shut: the tower compresses and rings, the lugs flash and throw a few sparks.
    func clamp(in world: SKNode, impact: CGFloat) {
        deployV -= min(5.5, 1.6 + impact * 0.006)
        for p in geometry.lugPoints {
            let local = CGPoint(x: p.x, y: p.y)
            let flash = SKSpriteNode(texture: Art.softGlow)
            flash.blendMode = .add
            flash.color = NSColor(red: 1, green: 0.9, blue: 0.62, alpha: 1); flash.colorBlendFactor = 1
            flash.size = CGSize(width: geometry.strap * 7, height: geometry.strap * 7)
            flash.position = local; flash.zPosition = 0.8; flash.alpha = 0.95
            addChild(flash)
            let pop = SKAction.group([.scale(to: 1.7, duration: 0.22), .fadeOut(withDuration: 0.22)]); pop.timingMode = .easeOut
            flash.run(.sequence([pop, .removeFromParent()]))
            let worldPoint = convert(local, to: world)
            for _ in 0..<5 {
                let spark = SKSpriteNode(color: NSColor(red: 1, green: 0.86, blue: 0.5, alpha: 1), size: CGSize(width: 1.6, height: 1.6))
                spark.blendMode = .add
                spark.position = worldPoint; spark.zPosition = 7
                world.addChild(spark)
                let outward: CGFloat = p.x < 0 ? -1 : 1
                let dx = outward * CGFloat.random(in: 6...20), dy = CGFloat.random(in: 2...16)
                let fly = SKAction.move(by: CGVector(dx: dx, dy: dy), duration: 0.28); fly.timingMode = .easeOut
                let fall = SKAction.move(by: CGVector(dx: dx * 0.3, dy: -10), duration: 0.22); fall.timingMode = .easeIn
                spark.run(.sequence([fly, .group([fall, .fadeOut(withDuration: 0.22)]), .removeFromParent()]))
            }
        }
    }
}
