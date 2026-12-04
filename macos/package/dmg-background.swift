// Draws the installer window's background (640 × 440 pt, at 1x and 2x).
// Usage: xcrun swift package/dmg-background.swift <out@1x.png> <out@2x.png>
// Icons sit at (170, 196) and (470, 196) with 104 pt icons (see dmg-settings.py). Finder draws the icon labels
// in dark text, so everything behind the labels stays light.

import AppKit

let args = CommandLine.arguments
guard args.count >= 3 else { fputs("usage: dmg-background.swift <1x.png> <2x.png>\n", stderr); exit(2) }
let W: CGFloat = 640, H: CGFloat = 440
let appC = CGPoint(x: 170, y: 196), appsC = CGPoint(x: 470, y: 196)

func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

let navy = c(0.06, 0.12, 0.18)
let brassDeep = c(0.58, 0.40, 0.14)
let ink = c(0.20, 0.27, 0.33)

func text(_ ctx: CGContext, _ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, y: CGFloat, width: CGFloat = W - 80) {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineSpacing = 2
    let attr = NSAttributedString(string: s, attributes: [.font: rounded, .foregroundColor: color, .paragraphStyle: style])
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: 0, yBy: y * 2 + 200)
    t.scaleX(by: 1, yBy: -1)
    t.concat()
    attr.draw(with: NSRect(x: (W - width) / 2, y: y, width: width, height: 200), options: [.usesLineFragmentOrigin])
    NSGraphicsContext.restoreGraphicsState()
}

func wave(y: CGFloat, amp: CGFloat, len: Double, phase: Double, from: CGFloat = -10, to: CGFloat = W + 10) -> CGMutablePath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: from, y: y + amp * CGFloat(sin(Double(from) / len + phase))))
    for x in stride(from: Double(from) + 4, through: Double(to), by: 4) {
        p.addLine(to: CGPoint(x: x, y: y + amp * CGFloat(sin(x / len + phase))))
    }
    return p
}

func quadPoint(_ a: CGPoint, _ ctrl: CGPoint, _ b: CGPoint, t: CGFloat) -> CGPoint {
    let u = 1 - t
    return CGPoint(
        x: u * u * a.x + 2 * u * t * ctrl.x + t * t * b.x,
        y: u * u * a.y + 2 * u * t * ctrl.y + t * t * b.y
    )
}

func arrow(_ ctx: CGContext, color: NSColor, lift: CGFloat = 34) {
    let a = CGPoint(x: appC.x + 72, y: appC.y - 6)
    let b = CGPoint(x: appsC.x - 74, y: appsC.y - 6)
    let ctrl = CGPoint(x: (a.x + b.x) / 2, y: a.y - lift)

    // Evenly spaced dots that stop cleanly before the arrowhead base.
    ctx.setFillColor(color.cgColor)
    let dots = 11
    for i in 0..<dots {
        let t = CGFloat(i) / CGFloat(dots - 1) * 0.87
        let p = quadPoint(a, ctrl, b, t: t)
        let r: CGFloat = 2.35
        ctx.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
    }
    ctx.fillPath()

    // Arrowhead aligned with the curve's tangent at the tip.
    let dir = CGVector(dx: b.x - ctrl.x, dy: b.y - ctrl.y)
    let len = hypot(dir.dx, dir.dy)
    let ux = dir.dx / len, uy = dir.dy / len
    let head = CGMutablePath()
    head.move(to: CGPoint(x: b.x + ux * 9, y: b.y + uy * 9))
    head.addLine(to: CGPoint(x: b.x - ux * 7 - uy * 8, y: b.y - uy * 7 + ux * 8))
    head.addLine(to: CGPoint(x: b.x - ux * 7 + uy * 8, y: b.y - uy * 7 - ux * 8))
    head.closeSubpath()
    ctx.addPath(head)
    ctx.fillPath()
}

func note(_ ctx: CGContext, y: CGFloat, fill: NSColor, stroke: NSColor) {
    let r = NSRect(x: 64, y: y, width: W - 128, height: 88)
    let box = CGPath(roundedRect: r, cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: c(0.05, 0.12, 0.20, 0.16).cgColor)
    ctx.addPath(box)
    ctx.setFillColor(fill.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(box)
    ctx.setStrokeColor(stroke.cgColor)
    ctx.setLineWidth(1)
    ctx.strokePath()
    text(ctx, "3. Allow Submarine if macOS blocks it", 13, .bold, navy, y: y + 11, width: r.width - 30)
    text(ctx, "Dismiss the alert. Open System Settings → Privacy & Security.\nScroll to Security, click Open Anyway, then confirm Open.\nUse Touch ID or your Mac password if prompted.", 11, .regular, ink, y: y + 32, width: r.width - 30)
}

func drawDawn(_ ctx: CGContext) {
    let seaTop: CGFloat = 272

    // Pale dawn sky over a calm sea — kept light where Finder draws the dark icon labels.
    let sky = NSGradient(colors: [c(0.80, 0.88, 0.94), c(0.97, 0.92, 0.84), c(0.99, 0.90, 0.78)], atLocations: [0, 0.7, 1], colorSpace: .sRGB)!
    sky.draw(in: NSRect(x: 0, y: 0, width: W, height: seaTop + 8), angle: 90)

    // A low sun with a soft halo behind the horizon.
    let halo = NSGradient(colors: [c(1, 0.93, 0.74, 0.9), c(1, 0.93, 0.74, 0)])!
    halo.draw(fromCenter: NSPoint(x: 320, y: seaTop), radius: 0, toCenter: NSPoint(x: 320, y: seaTop), radius: 150, options: [])
    ctx.addEllipse(in: CGRect(x: 296, y: seaTop - 24, width: 48, height: 48))
    ctx.setFillColor(c(1, 0.90, 0.66, 0.92).cgColor)
    ctx.fillPath()

    // Distant gulls clear of both icons.
    ctx.setStrokeColor(c(0.30, 0.38, 0.46, 0.45).cgColor)
    ctx.setLineWidth(1.4)
    ctx.setLineCap(.round)
    for (x, y, s) in [(96.0, 118.0, 1.0), (122.0, 104.0, 0.75), (540.0, 128.0, 0.85)] as [(CGFloat, CGFloat, CGFloat)] {
        ctx.move(to: CGPoint(x: x - 8 * s, y: y))
        ctx.addQuadCurve(to: CGPoint(x: x, y: y + 1), control: CGPoint(x: x - 4 * s, y: y - 5 * s))
        ctx.addQuadCurve(to: CGPoint(x: x + 8 * s, y: y), control: CGPoint(x: x + 4 * s, y: y - 5 * s))
        ctx.strokePath()
    }

    // The sea below the wavy horizon: sunlit sea-glass near the surface, deepening gently toward the bottom.
    let horizon = wave(y: seaTop, amp: 1.6, len: 40, phase: 0)
    let seaFill = horizon.mutableCopy()!
    seaFill.addLine(to: CGPoint(x: W + 10, y: H + 10))
    seaFill.addLine(to: CGPoint(x: -10, y: H + 10))
    seaFill.closeSubpath()

    ctx.saveGState()
    ctx.addPath(seaFill)
    ctx.clip()
    // Flipped CGContext: angle 90 draws top-to-bottom.
    let sea = NSGradient(colors: [c(0.56, 0.78, 0.82), c(0.38, 0.62, 0.72), c(0.26, 0.47, 0.60)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
    sea.draw(in: NSRect(x: 0, y: seaTop - 4, width: W, height: H - seaTop + 8), angle: 90)

    // Soft sun shimmer on the top swells.
    for (dy, halfW, a) in [(8.0, 34.0, 0.34), (17.0, 24.0, 0.24), (28.0, 16.0, 0.16)] as [(CGFloat, CGFloat, CGFloat)] {
        ctx.addPath(CGPath(roundedRect: CGRect(x: 320 - halfW, y: seaTop + dy, width: halfW * 2, height: 3), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
        ctx.setFillColor(c(1, 0.94, 0.76, a).cgColor)
        ctx.fillPath()
    }

    for (i, y) in [280.0, 302.0, 336.0, 374.0].enumerated() {
        ctx.addPath(wave(y: y, amp: 2.2 + CGFloat(i), len: 34 + Double(i) * 10, phase: Double(i)))
        ctx.setStrokeColor(c(1, 1, 1, 0.36 - CGFloat(i) * 0.07).cgColor)
        ctx.setLineWidth(1.4)
        ctx.strokePath()
    }
    ctx.restoreGState()

    // Crisp bright waterline along the horizon crest.
    ctx.addPath(horizon)
    ctx.setStrokeColor(c(1, 1, 1, 0.92).cgColor)
    ctx.setLineWidth(2)
    ctx.strokePath()

    text(ctx, "1. Drag Submarine into Applications", 21, .bold, navy, y: 37)
    text(ctx, "2. Open Applications and double-click Submarine.", 13, .medium, ink, y: 69)
    text(ctx, "Look for the submarine icon in your menu bar.", 12, .regular, ink, y: 91)
    arrow(ctx, color: brassDeep)
    // Leave 86 pt below the card for Finder's optional bars and variations in window chrome.
    note(ctx, y: 266, fill: c(1, 0.99, 0.96, 0.90), stroke: c(1, 1, 1, 0.95))
}

func draw(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.translateBy(x: 0, y: H)
    ctx.scaleBy(x: 1, y: -1)
    drawDawn(ctx)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try draw(scale: 1).write(to: URL(fileURLWithPath: args[1]))
try draw(scale: 2).write(to: URL(fileURLWithPath: args[2]))
