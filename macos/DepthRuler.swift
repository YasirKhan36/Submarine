import SpriteKit

/// The popup's depth ruler: a faint hairline down the right edge of the water with a tick at each familiar span, and
/// a small brass knob marking how far ahead the resting view reaches. Drag the knob (or any part of the line) and the
/// scale stretches under your finger: up fits more time in view, down spreads things apart. Labels only show while
/// you're near it, so the water stays clean the rest of the time. `SeaScene` owns the input; this only draws.
final class DepthRuler: SKNode {
    static let ticks: [(days: Double, name: String)] = [
        (1, "1 day"), (3, "3 days"), (7, "1 week"), (14, "2 weeks"), (30, "1 month"), (90, "3 months"),
    ]

    private let line = SKSpriteNode(color: NSColor(red: 0.93, green: 0.95, blue: 0.96, alpha: 1), size: CGSize(width: 1, height: 1))
    private var marks: [(tick: SKSpriteNode, label: SKSpriteNode)] = []
    private let knob = SKSpriteNode(texture: DepthRuler.knobTexture)
    var knobWorldY: CGFloat { -knob.position.y }
    private let readout = SKSpriteNode()
    private var readoutText = ""

    override init() {
        super.init()
        line.anchorPoint = CGPoint(x: 0.5, y: 1)
        addChild(line)
        for tick in Self.ticks {
            let mark = SKSpriteNode(color: NSColor(red: 0.93, green: 0.95, blue: 0.96, alpha: 1), size: CGSize(width: 5, height: 1))
            mark.anchorPoint = CGPoint(x: 1, y: 0.5)
            let art = StackRigArt.caption(tick.name, warn: false, size: 9)
            let label = SKSpriteNode(texture: art, size: CGSize(width: art.size().width / 3, height: art.size().height / 3))
            label.anchorPoint = CGPoint(x: 1, y: 0.5)
            addChild(mark); addChild(label)
            marks.append((mark, label))
        }
        knob.size = CGSize(width: 11, height: 11)
        knob.zPosition = 0.2
        addChild(knob)
        readout.anchorPoint = CGPoint(x: 1, y: 0.5)
        addChild(readout)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `y(days)` is the world depth of a span from now (world y runs down the screen).
    func layout(x: CGFloat, y: (Double) -> CGFloat, reach: Double, reveal: CGFloat, dragging: Bool) {
        let top = y(0), bottom = y(90)
        line.position = CGPoint(x: x, y: -top)
        line.size.height = bottom - top
        line.alpha = 0.13 + 0.12 * reveal
        let knobY = y(reach)
        for (tick, mark) in zip(Self.ticks, marks) {
            let ty = y(tick.days)
            mark.tick.position = CGPoint(x: x + 0.5, y: -ty)
            mark.tick.alpha = 0.28 + 0.4 * reveal
            mark.label.position = CGPoint(x: x - 7, y: -ty)
            // The readout replaces a label it would sit on.
            mark.label.alpha = reveal * (dragging && abs(ty - knobY) < 12 ? 0 : 0.85)
        }
        knob.position = CGPoint(x: x, y: -knobY)
        knob.alpha = 0.55 + 0.45 * reveal
        knob.setScale(dragging ? 1.25 : 1)
        let text = "Next " + Self.name(reach)
        if text != readoutText {
            readoutText = text
            let art = StackRigArt.caption(text, warn: false, size: 10)
            readout.texture = art
            readout.size = CGSize(width: art.size().width / 3, height: art.size().height / 3)
        }
        readout.position = CGPoint(x: x - 7, y: -knobY)
        readout.alpha = dragging ? 1 : 0
    }

    /// "3 days", "2 weeks", "1 month": the span named the way you'd say it.
    static func name(_ days: Double) -> String {
        func plural(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
        switch days {
        case ..<10.5: return plural(max(1, Int(days.rounded())), "day")
        case ..<25: return plural(Int((days / 7).rounded()), "week")
        default: return plural(Int((days / 30).rounded()), "month")
        }
    }

    private static let knobTexture: SKTexture = Art.image(CGSize(width: 11, height: 11), scale: 3) { ctx, s in
        let rect = CGRect(origin: .zero, size: s).insetBy(dx: 1.5, dy: 1.5)
        ctx.setShadow(offset: CGSize(width: 0, height: -0.6), blur: 1.4, color: NSColor(red: 0, green: 0.04, blue: 0.1, alpha: 0.8).cgColor)
        ctx.setFillColor(NSColor(red: 0.80, green: 0.62, blue: 0.32, alpha: 1).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setShadow(offset: .zero, blur: 0)
        ctx.setFillColor(NSColor(red: 1.0, green: 0.90, blue: 0.66, alpha: 0.9).cgColor)
        ctx.fillEllipse(in: CGRect(x: rect.minX + 2, y: rect.midY, width: rect.width * 0.38, height: rect.height * 0.32))
        ctx.setStrokeColor(NSColor(red: 0.42, green: 0.30, blue: 0.14, alpha: 1).cgColor)
        ctx.setLineWidth(0.7)
        ctx.strokeEllipse(in: rect)
    }
}
