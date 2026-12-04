// Draws Submarine's app icon at every size macOS asks for and writes an .iconset folder.
// Usage: xcrun swift scripts/generate-icon.swift <out.iconset> [preview.png]
//
// The icon: a sky-to-deep-sea squircle with an ivory-and-brass research submarine crossing the waterline,
// its periscope breaking the surface (the same periscope that lives in the menu bar). Bold shapes, so it still
// reads at 16 px. Everything is drawn here; there are no image assets.

import AppKit

let args = CommandLine.arguments
guard args.count >= 2 else { fputs("usage: generate-icon.swift <out.iconset> [preview.png]\n", stderr); exit(2) }
let outDir = URL(fileURLWithPath: args[1])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

let ivory = rgb(0.98, 0.95, 0.88), brass = rgb(0.91, 0.70, 0.29), brassDeep = rgb(0.62, 0.42, 0.14)
let vermilion = rgb(0.86, 0.33, 0.22), hullShade = rgb(0.74, 0.76, 0.78)

/// Apple's macOS icon grid: an 824 pt rounded square inside 1024, with a soft drop shadow.
func drawIcon(_ ctx: CGContext, _ S: CGFloat) {
    let k = S / 1024
    ctx.saveGState()
    ctx.scaleBy(x: k, y: k)
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35))
    ctx.addPath(shape); ctx.setFillColor(rgb(0.04, 0.09, 0.14)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // Sky (warm, top) to sea (teal) to the deep (navy). CG's y is up: the top of the tile is y = 924.
    let waterY: CGFloat = 600
    let sky = CGGradient(colorsSpace: space, colors: [rgb(0.55, 0.71, 0.84), rgb(0.95, 0.86, 0.70)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: waterY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: 1024, height: waterY))
    let sea = CGGradient(colorsSpace: space, colors: [rgb(0.20, 0.53, 0.64), rgb(0.07, 0.24, 0.37), rgb(0.03, 0.09, 0.17)] as CFArray, locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(sea, start: CGPoint(x: 0, y: waterY), end: CGPoint(x: 0, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // Light shafts slanting down from the upper right.
    for (x, w, a) in [(620.0, 70.0, 0.10), (720.0, 46.0, 0.08), (520.0, 38.0, 0.06)] as [(CGFloat, CGFloat, CGFloat)] {
        let ray = CGMutablePath()
        ray.move(to: CGPoint(x: x, y: waterY)); ray.addLine(to: CGPoint(x: x + w, y: waterY))
        ray.addLine(to: CGPoint(x: x - 150 + w * 1.6, y: 150)); ray.addLine(to: CGPoint(x: x - 150, y: 150)); ray.closeSubpath()
        ctx.addPath(ray); ctx.setFillColor(rgb(0.85, 0.96, 1, a)); ctx.fillPath()
    }
    ctx.restoreGState()

    // The submarine, crossing the waterline from left to right.
    let hull = CGRect(x: 214, y: 470, width: 560, height: 196)
    let hullPath = CGPath(roundedRect: hull, cornerWidth: 98, cornerHeight: 98, transform: nil)
    // Conning tower and periscope (drawn first so the hull overlaps the tower's base).
    let tower = CGPath(roundedRect: CGRect(x: 440, y: 630, width: 150, height: 118), cornerWidth: 34, cornerHeight: 34, transform: nil)
    ctx.addPath(tower); ctx.setFillColor(brass); ctx.fillPath()
    ctx.addPath(CGPath(roundedRect: CGRect(x: 452, y: 712, width: 126, height: 16), cornerWidth: 8, cornerHeight: 8, transform: nil))
    ctx.setFillColor(rgb(1, 0.92, 0.70, 0.55)); ctx.fillPath()
    let scope = CGMutablePath()
    scope.addRoundedRect(in: CGRect(x: 538, y: 740, width: 26, height: 112), cornerWidth: 10, cornerHeight: 10)
    scope.addRoundedRect(in: CGRect(x: 538, y: 830, width: 78, height: 30), cornerWidth: 12, cornerHeight: 12)
    ctx.addPath(scope); ctx.setFillColor(brassDeep); ctx.fillPath()
    ctx.addEllipse(in: CGRect(x: 596, y: 836, width: 16, height: 18)); ctx.setFillColor(rgb(0.70, 0.95, 1)); ctx.fillPath()

    // Hull: ivory, shaded underneath, a vermilion band and a brass rim.
    ctx.saveGState()
    ctx.addPath(hullPath); ctx.clip()
    let hullGrad = CGGradient(colorsSpace: space, colors: [ivory, hullShade] as CFArray, locations: [0.45, 1])!
    ctx.drawLinearGradient(hullGrad, start: CGPoint(x: 0, y: hull.maxY), end: CGPoint(x: 0, y: hull.minY), options: [])
    ctx.setFillColor(vermilion); ctx.fill(CGRect(x: hull.minX, y: 548, width: hull.width, height: 30))
    // The part under the waterline is seen through water: tint it.
    ctx.setFillColor(rgb(0.10, 0.42, 0.55, 0.42)); ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: waterY))
    ctx.restoreGState()
    ctx.addPath(hullPath); ctx.setStrokeColor(brass); ctx.setLineWidth(12); ctx.strokePath()

    // Portholes with a warm cabin glow.
    for cx in [356.0, 470.0, 584.0] as [CGFloat] {
        let r: CGFloat = 38
        ctx.addEllipse(in: CGRect(x: cx - r, y: 590 - r, width: r * 2, height: r * 2)); ctx.setFillColor(brass); ctx.fillPath()
        let glow = CGGradient(colorsSpace: space, colors: [rgb(1, 0.93, 0.62), rgb(0.97, 0.66, 0.24)] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: cx - r + 11, y: 590 - r + 11, width: (r - 11) * 2, height: (r - 11) * 2)); ctx.clip()
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: cx - 6, y: 596), startRadius: 0, endCenter: CGPoint(x: cx, y: 590), endRadius: r, options: [])
        ctx.restoreGState()
    }
    // Propeller housing at the stern, and the headlamp at the bow.
    ctx.addPath(CGPath(roundedRect: CGRect(x: 176, y: 520, width: 52, height: 96), cornerWidth: 16, cornerHeight: 16, transform: nil))
    ctx.setFillColor(brassDeep); ctx.fillPath()
    let lamp = CGGradient(colorsSpace: space, colors: [rgb(1, 0.97, 0.80), rgb(1, 0.80, 0.40, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(lamp, startCenter: CGPoint(x: 768, y: 568), startRadius: 0, endCenter: CGPoint(x: 768, y: 568), endRadius: 120, options: [])
    ctx.addEllipse(in: CGRect(x: 744, y: 546, width: 44, height: 44)); ctx.setFillColor(rgb(1, 0.95, 0.74)); ctx.fillPath()

    // The waterline itself: a bright meniscus across the tile, over the hull.
    ctx.setStrokeColor(rgb(1, 1, 1, 0.75)); ctx.setLineWidth(7)
    ctx.move(to: CGPoint(x: 100, y: waterY))
    for x in stride(from: 100.0, through: 924.0, by: 8.0) { ctx.addLine(to: CGPoint(x: x, y: waterY + 5 * sin(x / 46))) }
    ctx.strokePath()

    // A few bubbles rising from the stern.
    for (x, y, r) in [(170.0, 420.0, 14.0), (204.0, 360.0, 9.0), (150.0, 316.0, 11.0), (190.0, 262.0, 7.0)] as [(CGFloat, CGFloat, CGFloat)] {
        ctx.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        ctx.setStrokeColor(rgb(0.85, 0.96, 1, 0.65)); ctx.setLineWidth(4); ctx.strokePath()
    }
    ctx.restoreGState()

    // A fine highlight around the tile's edge.
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
    ctx.setStrokeColor(rgb(1, 1, 1, 0.22)); ctx.setLineWidth(4); ctx.strokePath()
    ctx.restoreGState()
}

func png(_ pixels: Int) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    drawIcon(ctx, CGFloat(pixels))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: outDir.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size * 2).write(to: outDir.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
if args.count >= 3 { try png(1024).write(to: URL(fileURLWithPath: args[2])) }
