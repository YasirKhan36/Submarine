import AppKit
import SpriteKit

// Bathysphere Monograph artwork: real-clock maritime sky palettes and procedural Retina (@2x) CoreGraphics textures.
// Outline-free volumetric illustration with a unified upper-right key light and cool underwater bounce fill.

// MARK: - Real-clock sky palette (consistent upper-right celestial light)

struct SkyMood: Equatable {
    let zenith: NSColor
    let mid: NSColor
    let horizon: NSColor
    let celestialColor: NSColor
    let haloColor: NSColor
    let sparkleColor: NSColor
    let rayColor: NSColor
    let rayAlpha: CGFloat
    let gullTint: NSColor
    let ambientCloudColor: NSColor
    let ambientCloudAlpha: CGFloat
    let starAlpha: CGFloat
    let isNight: Bool
    let darkSurfaceText: Bool
    let waterTopTint: NSColor

    static func forDate(_ date: Date) -> SkyMood {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let demoHour = UserDefaults.standard.string(forKey: "DemoHour").flatMap(Double.init)
        let h = demoHour ?? (Double(comps.hour ?? 12) + Double(comps.minute ?? 0) / 60.0)

        // Calibrated maritime palettes across 24h: luminous, painterly, never muddy, keeping buoys & clouds high-contrast.
        let night = SkyMood(
            zenith: NSColor(red: 0.032, green: 0.072, blue: 0.145, alpha: 1),
            mid: NSColor(red: 0.072, green: 0.142, blue: 0.245, alpha: 1),
            horizon: NSColor(red: 0.145, green: 0.252, blue: 0.372, alpha: 1),
            celestialColor: NSColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 1),
            haloColor: NSColor(red: 0.62, green: 0.80, blue: 0.98, alpha: 1),
            sparkleColor: NSColor(red: 0.84, green: 0.92, blue: 1.0, alpha: 1),
            rayColor: NSColor(red: 0.66, green: 0.84, blue: 1.0, alpha: 1),
            rayAlpha: 0.070,
            gullTint: NSColor(red: 0.70, green: 0.80, blue: 0.90, alpha: 0.50),
            ambientCloudColor: NSColor(red: 0.28, green: 0.42, blue: 0.58, alpha: 1),
            ambientCloudAlpha: 0.24,
            starAlpha: 0.78,
            isNight: true,
            darkSurfaceText: false,
            waterTopTint: NSColor(red: 0.075, green: 0.248, blue: 0.388, alpha: 1)
        )
        let dawn = SkyMood(
            zenith: NSColor(red: 0.31, green: 0.48, blue: 0.66, alpha: 1),
            mid: NSColor(red: 0.64, green: 0.77, blue: 0.85, alpha: 1),
            horizon: NSColor(red: 0.97, green: 0.80, blue: 0.66, alpha: 1),
            celestialColor: NSColor(red: 1.0, green: 0.96, blue: 0.87, alpha: 1),
            haloColor: NSColor(red: 1.0, green: 0.83, blue: 0.60, alpha: 1),
            sparkleColor: NSColor(red: 1.0, green: 0.92, blue: 0.78, alpha: 1),
            rayColor: NSColor(red: 1.0, green: 0.94, blue: 0.82, alpha: 1),
            rayAlpha: 0.11,
            gullTint: NSColor(red: 0.24, green: 0.32, blue: 0.42, alpha: 0.64),
            ambientCloudColor: NSColor(red: 1.0, green: 0.93, blue: 0.86, alpha: 1),
            ambientCloudAlpha: 0.44,
            starAlpha: 0.04,
            isNight: false,
            darkSurfaceText: true,
            waterTopTint: NSColor(red: 0.125, green: 0.435, blue: 0.585, alpha: 1)
        )
        let day = SkyMood(
            zenith: NSColor(red: 0.35, green: 0.59, blue: 0.78, alpha: 1),
            mid: NSColor(red: 0.66, green: 0.82, blue: 0.89, alpha: 1),
            horizon: NSColor(red: 0.95, green: 0.92, blue: 0.84, alpha: 1),
            celestialColor: NSColor(red: 1.0, green: 0.99, blue: 0.94, alpha: 1),
            haloColor: NSColor(red: 1.0, green: 0.93, blue: 0.74, alpha: 1),
            sparkleColor: NSColor(red: 1.0, green: 0.97, blue: 0.88, alpha: 1),
            rayColor: NSColor(red: 0.86, green: 0.98, blue: 1.0, alpha: 1),
            rayAlpha: 0.135,
            gullTint: NSColor(red: 0.22, green: 0.33, blue: 0.44, alpha: 0.58),
            ambientCloudColor: NSColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 1),
            ambientCloudAlpha: 0.46,
            starAlpha: 0,
            isNight: false,
            darkSurfaceText: true,
            waterTopTint: NSColor(red: 0.115, green: 0.465, blue: 0.625, alpha: 1)
        )
        let golden = SkyMood(
            zenith: NSColor(red: 0.25, green: 0.41, blue: 0.60, alpha: 1),
            mid: NSColor(red: 0.76, green: 0.67, blue: 0.65, alpha: 1),
            horizon: NSColor(red: 0.98, green: 0.70, blue: 0.44, alpha: 1),
            celestialColor: NSColor(red: 1.0, green: 0.95, blue: 0.80, alpha: 1),
            haloColor: NSColor(red: 1.0, green: 0.74, blue: 0.38, alpha: 1),
            sparkleColor: NSColor(red: 1.0, green: 0.87, blue: 0.58, alpha: 1),
            rayColor: NSColor(red: 1.0, green: 0.89, blue: 0.66, alpha: 1),
            rayAlpha: 0.115,
            gullTint: NSColor(red: 0.23, green: 0.24, blue: 0.34, alpha: 0.66),
            ambientCloudColor: NSColor(red: 1.0, green: 0.86, blue: 0.70, alpha: 1),
            ambientCloudAlpha: 0.42,
            starAlpha: 0.04,
            isNight: false,
            darkSurfaceText: true,
            waterTopTint: NSColor(red: 0.108, green: 0.385, blue: 0.535, alpha: 1)
        )
        let dusk = SkyMood(
            zenith: NSColor(red: 0.10, green: 0.16, blue: 0.30, alpha: 1),
            mid: NSColor(red: 0.28, green: 0.32, blue: 0.48, alpha: 1),
            horizon: NSColor(red: 0.74, green: 0.45, blue: 0.44, alpha: 1),
            celestialColor: NSColor(red: 0.97, green: 0.95, blue: 0.92, alpha: 1),
            haloColor: NSColor(red: 0.85, green: 0.70, blue: 0.74, alpha: 1),
            sparkleColor: NSColor(red: 0.96, green: 0.82, blue: 0.74, alpha: 1),
            rayColor: NSColor(red: 0.74, green: 0.82, blue: 0.96, alpha: 1),
            rayAlpha: 0.080,
            gullTint: NSColor(red: 0.16, green: 0.20, blue: 0.32, alpha: 0.60),
            ambientCloudColor: NSColor(red: 0.84, green: 0.60, blue: 0.60, alpha: 1),
            ambientCloudAlpha: 0.30,
            starAlpha: 0.36,
            isNight: true,
            darkSurfaceText: false,
            waterTopTint: NSColor(red: 0.085, green: 0.285, blue: 0.435, alpha: 1)
        )

        let stops: [(Double, SkyMood)] = [
            (0.0, night), (4.75, night), (6.5, dawn), (8.75, day),
            (15.75, day), (17.75, golden), (19.6, dusk), (21.25, night), (24.0, night)
        ]
        for i in 0..<(stops.count - 1) {
            let (h0, m0) = stops[i], (h1, m1) = stops[i + 1]
            if h >= h0 && h <= h1 {
                let t = CGFloat((h - h0) / max(0.001, h1 - h0))
                let smooth = t * t * (3 - 2 * t)
                return blend(m0, m1, t: smooth)
            }
        }
        return day
    }

    private static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let ca = a.usingColorSpace(.deviceRGB) ?? a
        let cb = b.usingColorSpace(.deviceRGB) ?? b
        return NSColor(
            red: ca.redComponent + (cb.redComponent - ca.redComponent) * t,
            green: ca.greenComponent + (cb.greenComponent - ca.greenComponent) * t,
            blue: ca.blueComponent + (cb.blueComponent - ca.blueComponent) * t,
            alpha: ca.alphaComponent + (cb.alphaComponent - ca.alphaComponent) * t
        )
    }

    private static func blend(_ a: SkyMood, _ b: SkyMood, t: CGFloat) -> SkyMood {
        SkyMood(
            zenith: mix(a.zenith, b.zenith, t),
            mid: mix(a.mid, b.mid, t),
            horizon: mix(a.horizon, b.horizon, t),
            celestialColor: mix(a.celestialColor, b.celestialColor, t),
            haloColor: mix(a.haloColor, b.haloColor, t),
            sparkleColor: mix(a.sparkleColor, b.sparkleColor, t),
            rayColor: mix(a.rayColor, b.rayColor, t),
            rayAlpha: a.rayAlpha + (b.rayAlpha - a.rayAlpha) * t,
            gullTint: mix(a.gullTint, b.gullTint, t),
            ambientCloudColor: mix(a.ambientCloudColor, b.ambientCloudColor, t),
            ambientCloudAlpha: a.ambientCloudAlpha + (b.ambientCloudAlpha - a.ambientCloudAlpha) * t,
            starAlpha: a.starAlpha + (b.starAlpha - a.starAlpha) * t,
            isNight: t < 0.5 ? a.isNight : b.isNight,
            darkSurfaceText: t < 0.5 ? a.darkSurfaceText : b.darkSurfaceText,
            waterTopTint: mix(a.waterTopTint, b.waterTopTint, t)
        )
    }
}

// MARK: - Procedural Retina (@2x) CoreGraphics artwork & labels

@MainActor enum Art {
    // Tapered maritime buoy sprite mapping:
    // Logical canvas 104×132, waterline/float-waist pivot at (52, 54), nominal radius R = 36.
    static let buoyWidthFactor: CGFloat = 104.0 / 36.0
    static let buoyHeightFactor: CGFloat = 132.0 / 36.0
    static let buoyAnchorY: CGFloat = 54.0 / 132.0

    static let buoySurface: SKTexture = makeBuoyTexture(surface: true)
    static let buoyDeep: SKTexture = makeBuoyTexture(surface: false)
    /// The lower buoy of a stack: the lantern comes off so the steel cradle can bolt to its deck.
    static let buoySurfaceDeck: SKTexture = makeBuoyTexture(surface: true, lantern: false)
    static let buoyKeel: SKTexture = makeBuoyKeelTexture()

    // 4 bespoke bioluminescent creature species (0: Sea Angel, 1: Comb Jelly, 2: Ribbon Medusa, 3: Glass Nautilus)
    private static var creatureCache: [Int: SKTexture] = [:]
    static func creatureBody(species: Int) -> SKTexture {
        let idx = ((species % 4) + 4) % 4
        if let t = creatureCache[idx] { return t }
        let t = makeCreatureBodyTexture(species: idx)
        creatureCache[idx] = t
        return t
    }

    static let seaAngelWing: SKTexture = makeSeaAngelWingTexture()

    private static var stormCloudCache: [Int: SKTexture] = [:]
    static func stormCloud(level: Int, night: Bool) -> SKTexture {
        let key = level + (night ? 10 : 0)
        if let t = stormCloudCache[key] { return t }
        let t = makeStormCloudTexture(level: level, night: night)
        stormCloudCache[key] = t
        return t
    }

    /// Dithered ocean column aligned cleanly to the real Thermocline fraction (0..1) so light extinction marks depth naturally.
    static func oceanColumnTexture(topWater: NSColor, thermoFraction: CGFloat, height: Int = 512) -> SKTexture {
        let tf = min(0.94, max(0.12, thermoFraction))
        let colors: [NSColor] = [
            topWater,
            NSColor(red: 0.082, green: 0.345, blue: 0.505, alpha: 1),      // sunlit coastal shallows
            NSColor(red: 0.044, green: 0.212, blue: 0.365, alpha: 1),      // pelagic twilight
            NSColor(red: 0.022, green: 0.095, blue: 0.205, alpha: 1),      // midnight approaching thermocline
            NSColor(red: 0.011, green: 0.042, blue: 0.105, alpha: 1),      // just across thermocline -> Still Deep
            NSColor(red: 0.006, green: 0.019, blue: 0.052, alpha: 1),      // velvet Still Deep
            NSColor(red: 0.004, green: 0.011, blue: 0.030, alpha: 1)       // abyssal trench bed
        ]
        let stops: [CGFloat] = [
            0.0,
            tf * 0.22,
            tf * 0.56,
            tf * 0.94,
            min(0.97, tf + min(0.05, (1 - tf) * 0.25)),
            min(0.99, tf + (1 - tf) * 0.58),
            1.0
        ]
        return ditheredLinear(colors, stops, height: height)
    }

    // MARK: Tapered Maritime Spar/Bell Buoy (outline-free enameled seamark + brass lattice lantern)

    private static func makeBuoyTexture(surface: Bool, lantern: Bool = true) -> SKTexture {
        image(CGSize(width: 104, height: 132), scale: 2) { ctx, _ in
            let cx: CGFloat = 52, cy: CGFloat = 54, R: CGFloat = 36

            // 1. Sculpted maritime buoy silhouette: broad buoyant oblate float base + tapered conical bell upper shell
            let hull = CGMutablePath()
            hull.move(to: CGPoint(x: cx, y: cy - R * 0.78))
            // Rounded buoyant lower hull swelling to wide equatorial chime
            hull.addCurve(to: CGPoint(x: cx + R * 0.96, y: cy - R * 0.06),
                          control1: CGPoint(x: cx + R * 0.62, y: cy - R * 0.78),
                          control2: CGPoint(x: cx + R * 0.98, y: cy - R * 0.44))
            // Crisp maritime shoulder tapering smoothly inward to upper deck cap
            hull.addCurve(to: CGPoint(x: cx + R * 0.54, y: cy + R * 0.94),
                          control1: CGPoint(x: cx + R * 0.94, y: cy + R * 0.34),
                          control2: CGPoint(x: cx + R * 0.76, y: cy + R * 0.76))
            // Slightly crowned top deck
            hull.addQuadCurve(to: CGPoint(x: cx - R * 0.54, y: cy + R * 0.94),
                              control: CGPoint(x: cx, y: cy + R * 1.08))
            // Mirror left taper down to buoyant keel
            hull.addCurve(to: CGPoint(x: cx - R * 0.96, y: cy - R * 0.06),
                          control1: CGPoint(x: cx - R * 0.76, y: cy + R * 0.76),
                          control2: CGPoint(x: cx - R * 0.94, y: cy + R * 0.34))
            hull.addCurve(to: CGPoint(x: cx, y: cy - R * 0.78),
                          control1: CGPoint(x: cx - R * 0.98, y: cy - R * 0.44),
                          control2: CGPoint(x: cx - R * 0.62, y: cy - R * 0.78))
            hull.closeSubpath()

            // Subtle mooring eye loop peeking beneath hull bottom
            ctx.saveGState()
            ctx.setStrokeColor(NSColor(red: 0.68, green: 0.53, blue: 0.28, alpha: surface ? 0.72 : 0.88).cgColor)
            ctx.setLineWidth(2.4)
            ctx.strokeEllipse(in: CGRect(x: cx - 5.2, y: cy - R * 0.78 - 5.2, width: 10.4, height: 8.6))
            ctx.restoreGState()

            // 2. Top brass lattice beacon cage & Fresnel lantern (crown of the buoy)
            if lantern {
            ctx.saveGState()
            let baseY = cy + R * 0.96
            // Brass deck flange collar
            let flange = CGPath(roundedRect: CGRect(x: cx - 14.5, y: baseY - 2.5, width: 29, height: 5.5), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
            let brassGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(red: 0.96, green: 0.83, blue: 0.50, alpha: 1).cgColor,
                NSColor(red: 0.75, green: 0.54, blue: 0.23, alpha: 1).cgColor,
                NSColor(red: 0.38, green: 0.26, blue: 0.11, alpha: 1).cgColor
            ] as CFArray, locations: [0, 0.55, 1])!
            ctx.saveGState()
            ctx.addPath(flange); ctx.clip()
            ctx.drawLinearGradient(brassGrad, start: CGPoint(x: cx + 15, y: baseY + 3), end: CGPoint(x: cx - 15, y: baseY - 2), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()

            // Delicate tapered lattice struts holding the lantern head
            ctx.setStrokeColor(NSColor(red: 0.72, green: 0.54, blue: 0.25, alpha: surface ? 0.94 : 0.76).cgColor)
            ctx.setLineWidth(1.9); ctx.setLineCap(.round)
            let towerTop = baseY + 14.5
            ctx.move(to: CGPoint(x: cx - 9.5, y: baseY + 2)); ctx.addLine(to: CGPoint(x: cx - 5.5, y: towerTop)); ctx.strokePath()
            ctx.move(to: CGPoint(x: cx + 9.5, y: baseY + 2)); ctx.addLine(to: CGPoint(x: cx + 5.5, y: towerTop)); ctx.strokePath()
            ctx.setLineWidth(1.3)
            ctx.move(to: CGPoint(x: cx - 7.5, y: baseY + 8)); ctx.addLine(to: CGPoint(x: cx + 7.5, y: baseY + 8)); ctx.strokePath()

            // Frosted Fresnel glass lens inside cage
            let lensRect = CGRect(x: cx - 5.2, y: towerTop - 1.5, width: 10.4, height: 10.2)
            let lensColors: [CGColor] = surface ? [
                NSColor(red: 1.00, green: 0.97, blue: 0.84, alpha: 0.98).cgColor,
                NSColor(red: 0.94, green: 0.78, blue: 0.44, alpha: 0.95).cgColor
            ] : [
                NSColor(red: 0.86, green: 0.97, blue: 1.00, alpha: 0.92).cgColor,
                NSColor(red: 0.42, green: 0.76, blue: 0.88, alpha: 0.88).cgColor
            ]
            let lensGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: lensColors as CFArray, locations: [0, 1])!
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: lensRect, cornerWidth: 3.2, cornerHeight: 3.2, transform: nil)); ctx.clip()
            ctx.drawRadialGradient(lensGrad, startCenter: CGPoint(x: cx + 1.5, y: towerTop + 4.5), startRadius: 0, endCenter: CGPoint(x: cx, y: towerTop + 3.5), endRadius: 7, options: [.drawsAfterEndLocation])
            ctx.restoreGState()

            // Sculpted brass lantern cap dome + short finial mast
            let cap = CGMutablePath()
            cap.move(to: CGPoint(x: cx - 7.2, y: towerTop + 8.0))
            cap.addQuadCurve(to: CGPoint(x: cx + 7.2, y: towerTop + 8.0), control: CGPoint(x: cx, y: towerTop + 14.5))
            cap.closeSubpath()
            ctx.saveGState()
            ctx.addPath(cap); ctx.clip()
            ctx.drawLinearGradient(brassGrad, start: CGPoint(x: cx + 7, y: towerTop + 13), end: CGPoint(x: cx - 7, y: towerTop + 8), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
            ctx.setStrokeColor(NSColor(red: 0.84, green: 0.66, blue: 0.34, alpha: 0.92).cgColor)
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: cx, y: towerTop + 11.2)); ctx.addLine(to: CGPoint(x: cx, y: towerTop + 16.5)); ctx.strokePath()
            ctx.restoreGState()
            }

            // 3. Main enameled hull fill & painterly lighting (NO thick cartoon ink outline!)
            ctx.saveGState()
            ctx.addPath(hull); ctx.clip()

            // Base weathered ivory-ceramic (surface) or ocean-absorbed frosted celadon-ivory (deep)
            let bodyColors: [CGColor] = surface ? [
                NSColor(red: 0.99, green: 0.97, blue: 0.92, alpha: 1).cgColor,
                NSColor(red: 0.92, green: 0.90, blue: 0.84, alpha: 1).cgColor,
                NSColor(red: 0.72, green: 0.76, blue: 0.80, alpha: 1).cgColor,
                NSColor(red: 0.44, green: 0.56, blue: 0.65, alpha: 1).cgColor
            ] : [
                NSColor(red: 0.86, green: 0.95, blue: 0.98, alpha: 1).cgColor,
                NSColor(red: 0.56, green: 0.79, blue: 0.89, alpha: 1).cgColor,
                NSColor(red: 0.25, green: 0.48, blue: 0.65, alpha: 1).cgColor,
                NSColor(red: 0.12, green: 0.27, blue: 0.42, alpha: 1).cgColor
            ]
            let bodyGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bodyColors as CFArray, locations: [0, 0.36, 0.76, 1])!
            ctx.drawLinearGradient(bodyGrad,
                                   start: CGPoint(x: cx + R * 0.78, y: cy + R * 0.80),
                                   end: CGPoint(x: cx - R * 0.85, y: cy - R * 0.62),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

            // Lower painted signal band wrapping the wide buoyant belly (international vermilion on surface, sea-glass underwater)
            let band = CGMutablePath()
            band.move(to: CGPoint(x: cx - R * 1.05, y: cy + R * 0.18))
            band.addQuadCurve(to: CGPoint(x: cx + R * 1.05, y: cy + R * 0.18), control: CGPoint(x: cx, y: cy - R * 0.04))
            band.addLine(to: CGPoint(x: cx + R * 1.05, y: cy - R * 0.42))
            band.addQuadCurve(to: CGPoint(x: cx - R * 1.05, y: cy - R * 0.42), control: CGPoint(x: cx, y: cy - R * 0.64))
            band.closeSubpath()

            ctx.saveGState()
            ctx.addPath(band); ctx.clip()
            let bandColors: [CGColor] = surface ? [
                NSColor(red: 0.94, green: 0.44, blue: 0.28, alpha: 1).cgColor,
                NSColor(red: 0.83, green: 0.31, blue: 0.20, alpha: 1).cgColor,
                NSColor(red: 0.56, green: 0.19, blue: 0.15, alpha: 1).cgColor
            ] : [
                NSColor(red: 0.36, green: 0.82, blue: 0.80, alpha: 1).cgColor,
                NSColor(red: 0.19, green: 0.58, blue: 0.66, alpha: 1).cgColor,
                NSColor(red: 0.09, green: 0.32, blue: 0.45, alpha: 1).cgColor
            ]
            let bandGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bandColors as CFArray, locations: [0, 0.48, 1])!
            ctx.drawLinearGradient(bandGrad,
                                   start: CGPoint(x: cx + R * 0.82, y: cy + R * 0.16),
                                   end: CGPoint(x: cx - R * 0.86, y: cy - R * 0.44),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

            // Subtle salt-weathered brushed grain lines across enamel band
            ctx.setStrokeColor(NSColor(white: 1, alpha: surface ? 0.11 : 0.09).cgColor)
            ctx.setLineWidth(1.0)
            for dy in stride(from: -14.0, through: 2.0, by: 4.8) {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: cx - R, y: cy + CGFloat(dy)))
                p.addQuadCurve(to: CGPoint(x: cx + R, y: cy + CGFloat(dy)), control: CGPoint(x: cx, y: cy + CGFloat(dy) - 7))
                ctx.addPath(p); ctx.strokePath()
            }
            ctx.restoreGState()

            // Narrow slate-navy keel waterline trim at very bottom of hull
            let keelBand = CGMutablePath()
            keelBand.move(to: CGPoint(x: cx - R * 1.05, y: cy - R * 0.42))
            keelBand.addQuadCurve(to: CGPoint(x: cx + R * 1.05, y: cy - R * 0.42), control: CGPoint(x: cx, y: cy - R * 0.64))
            keelBand.addLine(to: CGPoint(x: cx + R, y: cy - R))
            keelBand.addLine(to: CGPoint(x: cx - R, y: cy - R))
            keelBand.closeSubpath()
            ctx.addPath(keelBand)
            ctx.setFillColor((surface
                ? NSColor(red: 0.16, green: 0.25, blue: 0.34, alpha: 0.86)
                : NSColor(red: 0.07, green: 0.17, blue: 0.28, alpha: 0.90)).cgColor)
            ctx.fillPath()

            // Oxidized brass riveted waist collar along top of signal band
            let seam = CGMutablePath()
            seam.move(to: CGPoint(x: cx - R * 1.02, y: cy + R * 0.18))
            seam.addQuadCurve(to: CGPoint(x: cx + R * 1.02, y: cy + R * 0.18), control: CGPoint(x: cx, y: cy - R * 0.04))
            ctx.setStrokeColor(NSColor(red: 0.90, green: 0.72, blue: 0.36, alpha: surface ? 0.86 : 0.62).cgColor)
            ctx.setLineWidth(2.2)
            ctx.addPath(seam); ctx.strokePath()

            // Tiny brass rivets along equatorial seam
            ctx.setFillColor(NSColor(red: 0.28, green: 0.19, blue: 0.09, alpha: 0.40).cgColor)
            for rx in [-24.0, -12.0, 0.0, 12.0, 24.0] as [CGFloat] {
                let t = (rx + R) / (2 * R)
                let sy = cy + R * 0.18 - 4 * t * (1 - t) * (R * 0.11)
                ctx.fillEllipse(in: CGRect(x: cx + rx - 1.2, y: sy - 1.2, width: 2.4, height: 2.4))
            }

            // Soft cool water-bounce fill along lower-left curve
            let bounceGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(red: 0.44, green: 0.86, blue: 0.95, alpha: surface ? 0.24 : 0.34).cgColor,
                NSColor(red: 0.44, green: 0.86, blue: 0.95, alpha: 0).cgColor
            ] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(bounceGrad,
                                   startCenter: CGPoint(x: cx - R * 0.58, y: cy - R * 0.52), startRadius: 0,
                                   endCenter: CGPoint(x: cx - R * 0.32, y: cy - R * 0.28), endRadius: R * 0.78,
                                   options: [.drawsBeforeStartLocation])

            // Crisp painterly upper-right vertical enamel sheen (gives sculptural 3D bell form, not marble!)
            ctx.saveGState()
            let sheen = CGMutablePath()
            sheen.move(to: CGPoint(x: cx + R * 0.30, y: cy + R * 0.86))
            sheen.addCurve(to: CGPoint(x: cx + R * 0.62, y: cy - R * 0.22),
                           control1: CGPoint(x: cx + R * 0.56, y: cy + R * 0.54),
                           control2: CGPoint(x: cx + R * 0.68, y: cy + R * 0.14))
            sheen.addCurve(to: CGPoint(x: cx + R * 0.42, y: cy - R * 0.24),
                           control1: CGPoint(x: cx + R * 0.54, y: cy - R * 0.26),
                           control2: CGPoint(x: cx + R * 0.48, y: cy - R * 0.26))
            sheen.addCurve(to: CGPoint(x: cx + R * 0.16, y: cy + R * 0.82),
                           control1: CGPoint(x: cx + R * 0.48, y: cy + R * 0.14),
                           control2: CGPoint(x: cx + R * 0.36, y: cy + R * 0.54))
            sheen.closeSubpath()
            ctx.addPath(sheen)
            let sheenGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(white: 1, alpha: surface ? 0.68 : 0.56).cgColor,
                NSColor(white: 1, alpha: surface ? 0.18 : 0.14).cgColor,
                NSColor(white: 1, alpha: 0).cgColor
            ] as CFArray, locations: [0, 0.62, 1])!
            ctx.clip()
            ctx.drawLinearGradient(sheenGrad, start: CGPoint(x: cx + R * 0.4, y: cy + R * 0.88), end: CGPoint(x: cx + R * 0.5, y: cy - R * 0.28), options: [])
            ctx.restoreGState()

            // Thin atmospheric light-catching rim on upper-right edge (separates cleanly from bright or dark backgrounds)
            ctx.addPath(hull)
            ctx.setStrokeColor(NSColor(white: 1, alpha: surface ? 0.36 : 0.40).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// Refracted underwater counterweight & keel softly visible beneath a floating surface buoy.
    private static func makeBuoyKeelTexture() -> SKTexture {
        image(CGSize(width: 48, height: 42), scale: 2) { ctx, s in
            let cx = s.width / 2
            let p = CGMutablePath()
            p.move(to: CGPoint(x: cx - 14, y: s.height - 2))
            p.addLine(to: CGPoint(x: cx + 14, y: s.height - 2))
            p.addQuadCurve(to: CGPoint(x: cx + 4.5, y: 12), control: CGPoint(x: cx + 11, y: 24))
            p.addLine(to: CGPoint(x: cx + 3, y: 4))
            p.addQuadCurve(to: CGPoint(x: cx - 3, y: 4), control: CGPoint(x: cx, y: 1))
            p.addLine(to: CGPoint(x: cx - 4.5, y: 12))
            p.addQuadCurve(to: CGPoint(x: cx - 14, y: s.height - 2), control: CGPoint(x: cx - 11, y: 24))
            p.closeSubpath()
            ctx.addPath(p); ctx.clip()
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(red: 0.08, green: 0.28, blue: 0.38, alpha: 0.52).cgColor,
                NSColor(red: 0.04, green: 0.16, blue: 0.26, alpha: 0.32).cgColor,
                NSColor(red: 0.02, green: 0.10, blue: 0.18, alpha: 0.0).cgColor
            ] as CFArray, locations: [0, 0.58, 1])!
            ctx.drawLinearGradient(grad, start: CGPoint(x: cx, y: s.height), end: CGPoint(x: cx, y: 0), options: [])
        }
    }

    // MARK: Four Bespoke Bioluminescent Creature Species (ideas)

    private static func makeCreatureBodyTexture(species: Int) -> SKTexture {
        image(CGSize(width: 112, height: 96), scale: 2) { ctx, _ in
            let cx: CGFloat = 56, cy: CGFloat = 46

            switch species {
            case 0:
                // Species 0 — Sea Angel (Clione): luminous teardrop body + delicate cephalic crown (wings animated separately)
                let body = CGMutablePath()
                body.move(to: CGPoint(x: cx, y: 10)) // delicate trailing tail tip
                body.addCurve(to: CGPoint(x: cx + 18, y: 54), control1: CGPoint(x: cx + 9, y: 26), control2: CGPoint(x: cx + 22, y: 38))
                body.addCurve(to: CGPoint(x: cx + 10, y: 80), control1: CGPoint(x: cx + 16, y: 68), control2: CGPoint(x: cx + 14, y: 76))
                // Two subtle ear-like cephalic buds at crown
                body.addQuadCurve(to: CGPoint(x: cx + 3, y: 75), control: CGPoint(x: cx + 6, y: 82))
                body.addQuadCurve(to: CGPoint(x: cx - 3, y: 75), control: CGPoint(x: cx, y: 77))
                body.addQuadCurve(to: CGPoint(x: cx - 10, y: 80), control: CGPoint(x: cx - 6, y: 82))
                body.addCurve(to: CGPoint(x: cx - 18, y: 54), control1: CGPoint(x: cx - 14, y: 76), control2: CGPoint(x: cx - 16, y: 68))
                body.addCurve(to: CGPoint(x: cx, y: 10), control1: CGPoint(x: cx - 22, y: 38), control2: CGPoint(x: cx - 9, y: 26))
                body.closeSubpath()

                ctx.saveGState()
                ctx.addPath(body); ctx.clip()
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(white: 1.0, alpha: 0.96).cgColor,
                    NSColor(white: 0.92, alpha: 0.72).cgColor,
                    NSColor(white: 0.78, alpha: 0.40).cgColor,
                    NSColor(white: 0.96, alpha: 0.84).cgColor
                ] as CFArray, locations: [0, 0.34, 0.76, 1])!
                ctx.drawRadialGradient(grad, startCenter: CGPoint(x: cx + 3, y: 58), startRadius: 0, endCenter: CGPoint(x: cx, y: 48), endRadius: 36, options: [.drawsAfterEndLocation])
                // Warm bright internal visceral ember core
                let heart = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(white: 1.0, alpha: 0.98).cgColor,
                    NSColor(white: 1.0, alpha: 0.45).cgColor,
                    NSColor(white: 1.0, alpha: 0.0).cgColor
                ] as CFArray, locations: [0, 0.45, 1])!
                ctx.drawRadialGradient(heart, startCenter: CGPoint(x: cx, y: 56), startRadius: 0, endCenter: CGPoint(x: cx, y: 54), endRadius: 14, options: [])
                ctx.restoreGState()

                ctx.addPath(body)
                ctx.setStrokeColor(NSColor(white: 1, alpha: 0.78).cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokePath()

            case 1:
                // Species 1 — Comb Jelly (Ctenophore): crystalline ribbed lantern ovoid with glowing cilia bead-rows
                let rx: CGFloat = 34, ry: CGFloat = 36
                let shell = CGMutablePath()
                shell.move(to: CGPoint(x: cx, y: cy + ry))
                shell.addCurve(to: CGPoint(x: cx + rx, y: cy - 4), control1: CGPoint(x: cx + rx * 0.82, y: cy + ry), control2: CGPoint(x: cx + rx * 1.08, y: cy + 16))
                shell.addCurve(to: CGPoint(x: cx + 10, y: cy - ry + 6), control1: CGPoint(x: cx + rx * 0.92, y: cy - 24), control2: CGPoint(x: cx + 22, y: cy - ry + 6))
                shell.addQuadCurve(to: CGPoint(x: cx - 10, y: cy - ry + 6), control: CGPoint(x: cx, y: cy - ry + 13))
                shell.addCurve(to: CGPoint(x: cx - rx, y: cy - 4), control1: CGPoint(x: cx - 22, y: cy - ry + 6), control2: CGPoint(x: cx - rx * 0.92, y: cy - 24))
                shell.addCurve(to: CGPoint(x: cx, y: cy + ry), control1: CGPoint(x: cx - rx * 1.08, y: cy + 16), control2: CGPoint(x: cx - rx * 0.82, y: cy + ry))
                shell.closeSubpath()

                ctx.saveGState()
                ctx.addPath(shell); ctx.clip()
                let fillGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(white: 1.0, alpha: 0.88).cgColor,
                    NSColor(white: 0.88, alpha: 0.56).cgColor,
                    NSColor(white: 0.76, alpha: 0.34).cgColor,
                    NSColor(white: 0.98, alpha: 0.82).cgColor
                ] as CFArray, locations: [0, 0.38, 0.78, 1])!
                ctx.drawRadialGradient(fillGrad, startCenter: CGPoint(x: cx + 7, y: cy + 12), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: rx * 1.15, options: [.drawsAfterEndLocation])

                // 4 luminous longitudinal ctenophore comb-rows (curved ribs + glowing cilia dots)
                for frac in [-0.72, -0.26, 0.26, 0.72] as [CGFloat] {
                    let rib = CGMutablePath()
                    rib.move(to: CGPoint(x: cx, y: cy + ry - 3))
                    rib.addQuadCurve(to: CGPoint(x: cx + frac * 14, y: cy - ry + 9),
                                     control: CGPoint(x: cx + frac * rx * 1.12, y: cy + 4))
                    ctx.addPath(rib)
                    ctx.setStrokeColor(NSColor(white: 1, alpha: 0.42).cgColor)
                    ctx.setLineWidth(1.4); ctx.strokePath()

                    // Shimmering cilia beads along each comb row
                    ctx.setFillColor(NSColor(white: 1, alpha: 0.86).cgColor)
                    for step in 1...6 {
                        let t = CGFloat(step) / 7.0
                        let p0 = CGPoint(x: cx, y: cy + ry - 3)
                        let cp = CGPoint(x: cx + frac * rx * 1.12, y: cy + 4)
                        let p1 = CGPoint(x: cx + frac * 14, y: cy - ry + 9)
                        let bx = (1 - t) * (1 - t) * p0.x + 2 * (1 - t) * t * cp.x + t * t * p1.x
                        let by = (1 - t) * (1 - t) * p0.y + 2 * (1 - t) * t * cp.y + t * t * p1.y
                        let br: CGFloat = 1.65 - abs(t - 0.45) * 0.9
                        ctx.fillEllipse(in: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2))
                    }
                }
                ctx.restoreGState()

                ctx.addPath(shell)
                ctx.setStrokeColor(NSColor(white: 1, alpha: 0.78).cgColor)
                ctx.setLineWidth(1.55)
                ctx.strokePath()

            case 2:
                // Species 2 — Ribbon Medusa: sculpted pelagic lantern bell with radial canal highlights & scalloped margin
                let baseY: CGFloat = 24, rx: CGFloat = 44, topY: CGFloat = 84
                let bell = CGMutablePath()
                bell.move(to: CGPoint(x: cx - rx * 0.96, y: baseY + 4))
                bell.addCurve(to: CGPoint(x: cx, y: topY), control1: CGPoint(x: cx - rx * 1.02, y: topY - 12), control2: CGPoint(x: cx - rx * 0.44, y: topY))
                bell.addCurve(to: CGPoint(x: cx + rx * 0.96, y: baseY + 4), control1: CGPoint(x: cx + rx * 0.44, y: topY), control2: CGPoint(x: cx + rx * 1.02, y: topY - 12))
                let scallops = 5
                let step = (rx * 1.92) / CGFloat(scallops)
                for i in 0..<scallops {
                    let x0 = cx + rx * 0.96 - CGFloat(i) * step
                    let x1 = x0 - step
                    bell.addQuadCurve(to: CGPoint(x: x1, y: baseY + 4), control: CGPoint(x: (x0 + x1) / 2, y: baseY - 5.5))
                }
                bell.closeSubpath()

                ctx.saveGState()
                ctx.addPath(bell); ctx.clip()
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(white: 1.0, alpha: 0.94).cgColor,
                    NSColor(white: 0.90, alpha: 0.72).cgColor,
                    NSColor(white: 0.76, alpha: 0.42).cgColor,
                    NSColor(white: 0.98, alpha: 0.86).cgColor
                ] as CFArray, locations: [0, 0.34, 0.76, 1])!
                ctx.drawRadialGradient(grad, startCenter: CGPoint(x: cx + 6, y: baseY + 34), startRadius: 0, endCenter: CGPoint(x: cx, y: baseY + 28), endRadius: rx * 1.06, options: [.drawsAfterEndLocation])

                ctx.setStrokeColor(NSColor(white: 1, alpha: 0.36).cgColor)
                ctx.setLineWidth(1.4)
                for frac in [-0.58, -0.22, 0.22, 0.58] as [CGFloat] {
                    let rib = CGMutablePath()
                    rib.move(to: CGPoint(x: cx, y: topY - 6))
                    rib.addQuadCurve(to: CGPoint(x: cx + frac * rx * 0.88, y: baseY + 2),
                                     control: CGPoint(x: cx + frac * rx * 0.70, y: baseY + 36))
                    ctx.addPath(rib); ctx.strokePath()
                }
                // Scattered bioluminescent rim pearls
                ctx.setFillColor(NSColor(white: 1, alpha: 0.82).cgColor)
                for (sx, sy, sr) in [(-24.0, 12.0, 1.8), (-10, 18, 1.4), (11, 18, 1.5), (24, 12, 1.8), (0, 14, 1.6)] as [(CGFloat, CGFloat, CGFloat)] {
                    ctx.fillEllipse(in: CGRect(x: cx + sx - sr, y: baseY + sy - sr, width: sr * 2, height: sr * 2))
                }
                ctx.restoreGState()

                ctx.addPath(bell)
                ctx.setStrokeColor(NSColor(white: 1, alpha: 0.76).cgColor)
                ctx.setLineWidth(1.55)
                ctx.strokePath()

            default:
                // Species 3 — Glass Nautilus (Argonauta): luminous opalescent pelagic spiral shell with chamber ribs
                let rOuter: CGFloat = 35
                let shell = CGMutablePath()
                shell.move(to: CGPoint(x: cx - rOuter * 0.92, y: cy - 6))
                shell.addCurve(to: CGPoint(x: cx + 2, y: cy + rOuter), control1: CGPoint(x: cx - rOuter, y: cy + 20), control2: CGPoint(x: cx - 18, y: cy + rOuter))
                shell.addCurve(to: CGPoint(x: cx + rOuter * 0.96, y: cy + 2), control1: CGPoint(x: cx + 24, y: cy + rOuter), control2: CGPoint(x: cx + rOuter, y: cy + 22))
                shell.addCurve(to: CGPoint(x: cx + 6, y: cy - rOuter * 0.72), control1: CGPoint(x: cx + rOuter * 0.92, y: cy - 18), control2: CGPoint(x: cx + 24, y: cy - rOuter * 0.72))
                shell.addCurve(to: CGPoint(x: cx - rOuter * 0.92, y: cy - 6), control1: CGPoint(x: cx - 14, y: cy - rOuter * 0.72), control2: CGPoint(x: cx - rOuter * 0.84, y: cy - 22))
                shell.closeSubpath()

                ctx.saveGState()
                ctx.addPath(shell); ctx.clip()
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(white: 1.0, alpha: 0.95).cgColor,
                    NSColor(white: 0.90, alpha: 0.76).cgColor,
                    NSColor(white: 0.74, alpha: 0.46).cgColor,
                    NSColor(white: 0.96, alpha: 0.84).cgColor
                ] as CFArray, locations: [0, 0.36, 0.76, 1])!
                ctx.drawRadialGradient(grad, startCenter: CGPoint(x: cx + 10, y: cy + 12), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: rOuter * 1.15, options: [.drawsAfterEndLocation])

                // Logarithmic opalescent spiral & chamber septa
                let spiral = CGMutablePath()
                let sc = CGPoint(x: cx - 2, y: cy + 2)
                for step in 0...44 {
                    let t = CGFloat(step) / 44.0
                    let ang = t * .pi * 3.1 - 0.5
                    let rad = 3.2 + pow(t, 1.45) * (rOuter * 0.76)
                    let pt = CGPoint(x: sc.x + cos(ang) * rad, y: sc.y + sin(ang) * rad)
                    if step == 0 { spiral.move(to: pt) } else { spiral.addLine(to: pt) }
                }
                ctx.addPath(spiral)
                ctx.setStrokeColor(NSColor(white: 1, alpha: 0.68).cgColor)
                ctx.setLineWidth(1.65); ctx.setLineCap(.round); ctx.strokePath()

                // Delicate radiating septa arcs
                ctx.setStrokeColor(NSColor(white: 1, alpha: 0.34).cgColor)
                ctx.setLineWidth(1.15)
                for i in 0..<7 {
                    let ang = CGFloat(i) * 0.56 - 0.35
                    let p0 = CGPoint(x: sc.x + cos(ang) * 11, y: sc.y + sin(ang) * 11)
                    let p1 = CGPoint(x: sc.x + cos(ang + 0.22) * rOuter * 0.94, y: sc.y + sin(ang + 0.22) * rOuter * 0.94)
                    let cp = CGPoint(x: sc.x + cos(ang + 0.04) * rOuter * 0.58, y: sc.y + sin(ang + 0.04) * rOuter * 0.58)
                    let sPath = CGMutablePath()
                    sPath.move(to: p0); sPath.addQuadCurve(to: p1, control: cp)
                    ctx.addPath(sPath); ctx.strokePath()
                }
                ctx.restoreGState()

                ctx.addPath(shell)
                ctx.setStrokeColor(NSColor(white: 1, alpha: 0.80).cgColor)
                ctx.setLineWidth(1.6)
                ctx.strokePath()
            }
        }
    }

    /// Translucent beating wing for Sea Angel creatures (anchored at inner root x=0, y=0.5).
    private static func makeSeaAngelWingTexture() -> SKTexture {
        image(CGSize(width: 44, height: 34), scale: 2) { ctx, s in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 2, y: s.height * 0.52))
            p.addCurve(to: CGPoint(x: s.width - 3, y: s.height * 0.72),
                       control1: CGPoint(x: s.width * 0.34, y: s.height * 0.98),
                       control2: CGPoint(x: s.width * 0.78, y: s.height * 0.96))
            p.addCurve(to: CGPoint(x: 2, y: s.height * 0.38),
                       control1: CGPoint(x: s.width * 0.78, y: s.height * 0.26),
                       control2: CGPoint(x: s.width * 0.32, y: s.height * 0.14))
            p.closeSubpath()
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(white: 1, alpha: 0.84).cgColor,
                NSColor(white: 1, alpha: 0.44).cgColor,
                NSColor(white: 1, alpha: 0.16).cgColor
            ] as CFArray, locations: [0, 0.52, 1])!
            ctx.drawLinearGradient(grad, start: CGPoint(x: 2, y: s.height * 0.5), end: CGPoint(x: s.width, y: s.height * 0.5), options: [])
            ctx.restoreGState()
            ctx.addPath(p)
            ctx.setStrokeColor(NSColor(white: 1, alpha: 0.68).cgColor)
            ctx.setLineWidth(1.2)
            ctx.strokePath()
        }
    }

    static let bloomCore: SKTexture = image(CGSize(width: 64, height: 64), scale: 2) { ctx, s in
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0.80).cgColor,
            NSColor(white: 1, alpha: 0.44).cgColor,
            NSColor(white: 1, alpha: 0.12).cgColor,
            NSColor(white: 1, alpha: 0).cgColor
        ] as CFArray, locations: [0, 0.28, 0.62, 1])!
        ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: s.width * 0.48, options: [])
    }

    static let tendrilRibbon: SKTexture = image(CGSize(width: 16, height: 68), scale: 2) { ctx, s in
        let cx = s.width / 2
        for step in 0..<26 {
            let t0 = CGFloat(step) / 26, t1 = CGFloat(step + 1) / 26
            let y0 = s.height * (1 - t0), y1 = s.height * (1 - t1)
            let x0 = cx + sin(t0 * .pi * 2.4) * 3.0 * t0
            let x1 = cx + sin(t1 * .pi * 2.4) * 3.0 * t1
            let w = (1 - t0 * 0.72) * 3.0
            let alpha = (1 - t0 * 0.65) * 0.86
            ctx.setStrokeColor(NSColor(white: 1, alpha: alpha).cgColor)
            ctx.setLineWidth(w); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: x0, y: y0)); ctx.addLine(to: CGPoint(x: x1, y: y1)); ctx.strokePath()
        }
        ctx.setFillColor(NSColor(white: 1, alpha: 0.82).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 1.4, y: 1.5, width: 2.8, height: 2.8))
    }

    static let tendrilFine: SKTexture = image(CGSize(width: 14, height: 68), scale: 2) { ctx, s in
        let cx = s.width / 2
        for step in 0..<24 {
            let t0 = CGFloat(step) / 24, t1 = CGFloat(step + 1) / 24
            let y0 = s.height * (1 - t0), y1 = s.height * (1 - t1)
            let x0 = cx + sin(t0 * .pi * 2.8 + 0.7) * 3.2 * t0
            let x1 = cx + sin(t1 * .pi * 2.8 + 0.7) * 3.2 * t1
            ctx.setStrokeColor(NSColor(white: 1, alpha: (1 - t0 * 0.72) * 0.74).cgColor)
            ctx.setLineWidth((1 - t0 * 0.68) * 1.7); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: x0, y: y0)); ctx.addLine(to: CGPoint(x: x1, y: y1)); ctx.strokePath()
        }
    }

    // MARK: Mooring chain & antique bronze fathom weight (sunk buoys)

    static let mooringChain: SKTexture = image(CGSize(width: 14, height: 56), scale: 2) { ctx, s in
        let cx = s.width / 2
        for i in 0..<7 {
            let y = s.height - 4 - CGFloat(i) * 6.2
            let a = 0.82 - CGFloat(i) * 0.08
            ctx.setStrokeColor(NSColor(red: 0.76, green: 0.66, blue: 0.44, alpha: a).cgColor)
            ctx.setLineWidth(1.2)
            ctx.strokeEllipse(in: CGRect(x: cx - 1.8, y: y - 3.0, width: 3.6, height: 5.2))
        }
        let wPath = CGMutablePath()
        wPath.move(to: CGPoint(x: cx - 2.4, y: 11))
        wPath.addLine(to: CGPoint(x: cx + 2.4, y: 11))
        wPath.addLine(to: CGPoint(x: cx + 3.5, y: 4))
        wPath.addQuadCurve(to: CGPoint(x: cx - 3.5, y: 4), control: CGPoint(x: cx, y: 1))
        wPath.closeSubpath()
        ctx.addPath(wPath)
        ctx.setFillColor(NSColor(red: 0.74, green: 0.58, blue: 0.32, alpha: 0.76).cgColor)
        ctx.fillPath()
    }

    // MARK: Integrated mast signal burgee (for AI agent sources)

    static let pennantFlag: SKTexture = image(CGSize(width: 22, height: 12), scale: 2) { ctx, s in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0.5, y: s.height - 1.2))
        p.addQuadCurve(to: CGPoint(x: s.width - 1.2, y: s.height * 0.56), control: CGPoint(x: s.width * 0.52, y: s.height * 0.88))
        p.addLine(to: CGPoint(x: s.width * 0.72, y: s.height * 0.50))
        p.addLine(to: CGPoint(x: s.width - 1.2, y: s.height * 0.42))
        p.addQuadCurve(to: CGPoint(x: 0.5, y: 1.2), control: CGPoint(x: s.width * 0.50, y: s.height * 0.16))
        p.closeSubpath()
        ctx.addPath(p)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
    }

    // MARK: Research Submersible (matte ivory & slate hull, vermilion stripe, brass tower, acrylic bow dome — zero cartoon outlines!)

    static let submarineHull: SKTexture = image(CGSize(width: 116, height: 58), scale: 2) { ctx, _ in
        // hullSprite.position = (0, 5), size = (116, 58) => local (0, 0) maps to canvas (58, 24).
        let ox: CGFloat = 58, oy: CGFloat = 24
        let brassHi = NSColor(red: 0.96, green: 0.82, blue: 0.48, alpha: 1)
        let brassMid = NSColor(red: 0.80, green: 0.59, blue: 0.25, alpha: 1)
        let brassDeep = NSColor(red: 0.48, green: 0.33, blue: 0.13, alpha: 1)
        let ivoryTop = NSColor(red: 0.96, green: 0.94, blue: 0.88, alpha: 1)
        let ivoryMid = NSColor(red: 0.82, green: 0.85, blue: 0.87, alpha: 1)
        let steelLow = NSColor(red: 0.32, green: 0.44, blue: 0.54, alpha: 1)
        let keelNavy = NSColor(red: 0.11, green: 0.20, blue: 0.29, alpha: 1)
        let vermilionHi = NSColor(red: 0.95, green: 0.45, blue: 0.29, alpha: 1)
        let vermilionLow = NSColor(red: 0.72, green: 0.24, blue: 0.16, alpha: 1)

        // 1. Sculpted stern stabilizer fins & brass propeller shroud ring
        ctx.saveGState()
        let finTop = CGMutablePath()
        finTop.move(to: CGPoint(x: ox - 25, y: oy + 6.5))
        finTop.addQuadCurve(to: CGPoint(x: ox - 38.5, y: oy + 14.0), control: CGPoint(x: ox - 33, y: oy + 13.5))
        finTop.addLine(to: CGPoint(x: ox - 36.0, y: oy + 3.0))
        finTop.closeSubpath()
        ctx.saveGState()
        ctx.addPath(finTop); ctx.clip()
        let fTopGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [vermilionHi.cgColor, vermilionLow.cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(fTopGrad, start: CGPoint(x: ox - 28, y: oy + 14), end: CGPoint(x: ox - 38, y: oy + 3), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()

        let finBot = CGMutablePath()
        finBot.move(to: CGPoint(x: ox - 25, y: oy - 6.5))
        finBot.addQuadCurve(to: CGPoint(x: ox - 37.5, y: oy - 12.5), control: CGPoint(x: ox - 33, y: oy - 12.5))
        finBot.addLine(to: CGPoint(x: ox - 35.5, y: oy - 2.5))
        finBot.closeSubpath()
        ctx.addPath(finBot); ctx.setFillColor(keelNavy.cgColor); ctx.fillPath()

        // Shroud duct around stern propeller
        let shroud = CGPath(roundedRect: CGRect(x: ox - 44.5, y: oy - 9.0, width: 7.2, height: 18.0), cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
        ctx.addPath(shroud)
        ctx.setStrokeColor(brassMid.cgColor); ctx.setLineWidth(1.9); ctx.strokePath()
        ctx.restoreGState()

        // 2. Oxidized-brass conning tower (streamlined sail)
        let tower = CGMutablePath()
        tower.move(to: CGPoint(x: ox - 15.5, y: oy + 8))
        tower.addCurve(to: CGPoint(x: ox - 12.5, y: oy + 22.0), control1: CGPoint(x: ox - 15.5, y: oy + 16), control2: CGPoint(x: ox - 14.5, y: oy + 22.0))
        tower.addLine(to: CGPoint(x: ox + 6.5, y: oy + 22.0))
        tower.addCurve(to: CGPoint(x: ox + 11.5, y: oy + 8), control1: CGPoint(x: ox + 10.2, y: oy + 22.0), control2: CGPoint(x: ox + 11.5, y: oy + 14.5))
        tower.closeSubpath()

        ctx.saveGState()
        ctx.addPath(tower); ctx.clip()
        let tGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [brassHi.cgColor, brassMid.cgColor, brassDeep.cgColor] as CFArray, locations: [0, 0.52, 1])!
        ctx.drawLinearGradient(tGrad, start: CGPoint(x: ox + 10, y: oy + 23), end: CGPoint(x: ox - 14, y: oy + 8), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // Forward bridge observation slit (warm illuminated glass)
        let slit = CGPath(roundedRect: CGRect(x: ox + 1.8, y: oy + 14.6, width: 6.4, height: 2.6), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
        ctx.addPath(slit); ctx.setFillColor(NSColor(red: 1.0, green: 0.91, blue: 0.66, alpha: 0.96).cgColor); ctx.fillPath()
        // Hatch coaming rim
        ctx.setFillColor(brassDeep.withAlphaComponent(0.75).cgColor)
        ctx.fill(CGRect(x: ox - 13, y: oy + 20.2, width: 20, height: 2.0))
        ctx.restoreGState()
        // Subtle sunlit top rim on sail
        ctx.addPath(tower)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.30).cgColor); ctx.setLineWidth(0.9); ctx.strokePath()
        // Brass aft hinge pin
        ctx.setFillColor(brassHi.cgColor)
        ctx.fillEllipse(in: CGRect(x: ox - 12.6, y: oy + 20.6, width: 3.0, height: 3.0))

        // 3. Sculpted Bathysphere teardrop hull (ivory enamel upper deck -> steel mid -> deep keel)
        let hull = CGMutablePath()
        hull.move(to: CGPoint(x: ox + 37.5, y: oy))
        hull.addCurve(to: CGPoint(x: ox + 14.0, y: oy + 12.5), control1: CGPoint(x: ox + 37.5, y: oy + 9.2), control2: CGPoint(x: ox + 26.5, y: oy + 12.5))
        hull.addLine(to: CGPoint(x: ox - 19.0, y: oy + 11.4))
        hull.addCurve(to: CGPoint(x: ox - 37.5, y: oy), control1: CGPoint(x: ox - 30.5, y: oy + 10.6), control2: CGPoint(x: ox - 37.5, y: oy + 5.8))
        hull.addCurve(to: CGPoint(x: ox - 19.0, y: oy - 11.4), control1: CGPoint(x: ox - 37.5, y: oy - 5.8), control2: CGPoint(x: ox - 30.5, y: oy - 10.6))
        hull.addLine(to: CGPoint(x: ox + 14.0, y: oy - 12.5))
        hull.addCurve(to: CGPoint(x: ox + 37.5, y: oy), control1: CGPoint(x: ox + 26.5, y: oy - 12.5), control2: CGPoint(x: ox + 37.5, y: oy - 9.2))
        hull.closeSubpath()

        ctx.saveGState()
        ctx.addPath(hull); ctx.clip()

        let hGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            ivoryTop.cgColor, ivoryMid.cgColor, steelLow.cgColor, keelNavy.cgColor
        ] as CFArray, locations: [0.0, 0.44, 0.60, 1.0])!
        ctx.drawLinearGradient(hGrad, start: CGPoint(x: ox, y: oy + 12.8), end: CGPoint(x: ox, y: oy - 12.8), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        // Iconic international-vermilion research trim band along mid-deck
        let stripeRect = CGRect(x: ox - 39, y: oy + 2.2, width: 66, height: 3.6)
        ctx.saveGState()
        ctx.clip(to: stripeRect)
        let sGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [vermilionHi.cgColor, vermilionLow.cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sGrad, start: CGPoint(x: ox + 26, y: oy + 5.8), end: CGPoint(x: ox - 38, y: oy + 2.2), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()

        // Clean sunlit upper deck specular bar
        let sheen = CGPath(roundedRect: CGRect(x: ox - 20, y: oy + 8.0, width: 44, height: 2.5), cornerWidth: 1.25, cornerHeight: 1.25, transform: nil)
        ctx.addPath(sheen); ctx.setFillColor(NSColor(white: 1, alpha: 0.56).cgColor); ctx.fillPath()

        // Delicate hull panel seams (no heavy strokes)
        ctx.setStrokeColor(NSColor(red: 0.14, green: 0.22, blue: 0.30, alpha: 0.22).cgColor)
        ctx.setLineWidth(0.85)
        for sx in [-21.0, -7.0, 9.0, 23.0] as [CGFloat] {
            ctx.move(to: CGPoint(x: ox + sx, y: oy + 13)); ctx.addLine(to: CGPoint(x: ox + sx, y: oy - 13)); ctx.strokePath()
        }

        // Cool water-bounce rim along lower keel
        ctx.setStrokeColor(NSColor(red: 0.44, green: 0.86, blue: 0.96, alpha: 0.44).cgColor)
        ctx.setLineWidth(1.8)
        ctx.move(to: CGPoint(x: ox - 20, y: oy - 10.8)); ctx.addLine(to: CGPoint(x: ox + 16, y: oy - 11.4)); ctx.strokePath()

        // 4. Hemispherical acrylic bow observation dome (warm tungsten interior glow + crisp glass reflection!)
        let domeClip = CGRect(x: ox + 25.0, y: oy - 9.2, width: 15.0, height: 18.4)
        ctx.saveGState()
        ctx.addEllipse(in: domeClip); ctx.clip()
        let domeGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: 1.00, green: 0.96, blue: 0.82, alpha: 1).cgColor,
            NSColor(red: 0.96, green: 0.77, blue: 0.42, alpha: 1).cgColor,
            NSColor(red: 0.42, green: 0.35, blue: 0.26, alpha: 1).cgColor
        ] as CFArray, locations: [0, 0.55, 1])!
        ctx.drawRadialGradient(domeGrad, startCenter: CGPoint(x: ox + 32.5, y: oy + 2.5), startRadius: 0, endCenter: CGPoint(x: ox + 32, y: oy), endRadius: 9.5, options: [.drawsAfterEndLocation])
        // Crisp curved glass specular arc on upper-right bow dome
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.86).cgColor)
        ctx.setLineWidth(1.5); ctx.setLineCap(.round)
        ctx.addArc(center: CGPoint(x: ox + 31.5, y: oy + 0.5), radius: 6.4, startAngle: 0.12, endAngle: 1.25, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()

        // Brass retaining ring separating bow acrylic dome from hull
        ctx.setStrokeColor(brassMid.cgColor); ctx.setLineWidth(2.0)
        ctx.move(to: CGPoint(x: ox + 25.5, y: oy + 9.8)); ctx.addQuadCurve(to: CGPoint(x: ox + 25.5, y: oy - 9.8), control: CGPoint(x: ox + 23.2, y: oy))
        ctx.strokePath()
        ctx.restoreGState()

        // Thin luminous rim around top of hull so sub stays crisp against dark abyss
        ctx.addPath(hull)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.26).cgColor); ctx.setLineWidth(1.0); ctx.strokePath()

        // 5. Recessed brass midship portholes (aft port + central larger bathometer bezel + forward port)
        let ports: [(CGFloat, CGFloat)] = [(-15.5, 3.8), (0.0, 5.0), (14.0, 3.8)]
        for (px, pr) in ports {
            let pCenter = CGPoint(x: ox + px, y: oy - 0.8)
            ctx.setFillColor(brassDeep.cgColor)
            ctx.fillEllipse(in: CGRect(x: pCenter.x - pr - 1.3, y: pCenter.y - pr - 1.3, width: (pr + 1.3) * 2, height: (pr + 1.3) * 2))
            ctx.setStrokeColor(brassHi.withAlphaComponent(0.86).cgColor); ctx.setLineWidth(0.9)
            ctx.strokeEllipse(in: CGRect(x: pCenter.x - pr - 0.6, y: pCenter.y - pr - 0.6, width: (pr + 0.6) * 2, height: (pr + 0.6) * 2))

            ctx.saveGState()
            let glass = CGRect(x: pCenter.x - pr, y: pCenter.y - pr, width: pr * 2, height: pr * 2)
            ctx.addEllipse(in: glass); ctx.clip()
            let gGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(red: 1.00, green: 0.96, blue: 0.80, alpha: 1).cgColor,
                NSColor(red: 0.86, green: 0.72, blue: 0.42, alpha: 1).cgColor,
                NSColor(red: 0.22, green: 0.36, blue: 0.46, alpha: 1).cgColor
            ] as CFArray, locations: [0, 0.56, 1])!
            ctx.drawRadialGradient(gGrad, startCenter: CGPoint(x: pCenter.x + pr * 0.28, y: pCenter.y + pr * 0.28), startRadius: 0,
                                   endCenter: pCenter, endRadius: pr * 1.15, options: [.drawsAfterEndLocation])
            ctx.setFillColor(NSColor(white: 1, alpha: 0.88).cgColor)
            ctx.fillEllipse(in: CGRect(x: pCenter.x + pr * 0.16, y: pCenter.y + pr * 0.22, width: pr * 0.44, height: pr * 0.34))
            ctx.restoreGState()
        }
    }

    static let submarineDivePlane: SKTexture = image(CGSize(width: 16, height: 6), scale: 2) { ctx, s in
        let p = CGPath(roundedRect: CGRect(x: 1, y: 1, width: s.width - 2, height: s.height - 2), cornerWidth: 2, cornerHeight: 2, transform: nil)
        ctx.saveGState()
        ctx.addPath(p); ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: 0.94, green: 0.78, blue: 0.42, alpha: 1).cgColor,
            NSColor(red: 0.58, green: 0.40, blue: 0.16, alpha: 1).cgColor
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: s.width / 2, y: s.height), end: CGPoint(x: s.width / 2, y: 0), options: [])
        ctx.restoreGState()
    }

    static let submarinePeriscope: SKTexture = image(CGSize(width: 14, height: 24), scale: 2) { ctx, _ in
        let brass = NSColor(red: 0.84, green: 0.64, blue: 0.30, alpha: 1)
        let dark = NSColor(red: 0.38, green: 0.26, blue: 0.11, alpha: 1)
        ctx.setFillColor(brass.cgColor)
        ctx.fill(CGRect(x: 4.2, y: 0, width: 3.0, height: 19.5))
        ctx.setFillColor(dark.cgColor)
        ctx.fill(CGRect(x: 3.4, y: 9.5, width: 4.6, height: 1.6))
        let head = CGPath(roundedRect: CGRect(x: 3.6, y: 17.5, width: 8.6, height: 4.6), cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
        ctx.addPath(head); ctx.setFillColor(brass.cgColor); ctx.fillPath()
        ctx.setFillColor(NSColor(red: 0.78, green: 0.97, blue: 1, alpha: 0.96).cgColor)
        ctx.fillEllipse(in: CGRect(x: 10.4, y: 18.3, width: 2.2, height: 2.8))
    }

    static let submarineHatch: SKTexture = image(CGSize(width: 18, height: 6), scale: 2) { ctx, _ in
        let lid = CGPath(roundedRect: CGRect(x: 1, y: 1, width: 16, height: 4), cornerWidth: 2, cornerHeight: 2, transform: nil)
        ctx.addPath(lid); ctx.setFillColor(NSColor(red: 0.62, green: 0.44, blue: 0.18, alpha: 1).cgColor); ctx.fillPath()
        ctx.setFillColor(NSColor(red: 0.98, green: 0.86, blue: 0.56, alpha: 0.72).cgColor)
        ctx.fill(CGRect(x: 3, y: 3.4, width: 12, height: 1.1))
    }

    static let submarineBayDoor: SKTexture = image(CGSize(width: 20, height: 5), scale: 2) { ctx, _ in
        let r = CGPath(roundedRect: CGRect(x: 0.5, y: 0.5, width: 19, height: 4), cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
        ctx.addPath(r); ctx.setFillColor(NSColor(red: 0.22, green: 0.30, blue: 0.38, alpha: 1).cgColor); ctx.fillPath()
        ctx.setFillColor(NSColor(red: 0.80, green: 0.62, blue: 0.30, alpha: 0.65).cgColor)
        ctx.fill(CGRect(x: 2, y: 3.2, width: 16, height: 0.8))
    }

    static let submarinePropeller: SKTexture = image(CGSize(width: 8, height: 18), scale: 2) { ctx, _ in
        let brass = NSColor(red: 0.90, green: 0.69, blue: 0.32, alpha: 1)
        let dark = NSColor(red: 0.42, green: 0.29, blue: 0.12, alpha: 1)
        for y in [1.0, 10.2] as [CGFloat] {
            ctx.setFillColor(brass.cgColor); ctx.fillEllipse(in: CGRect(x: 1.5, y: y, width: 5.0, height: 6.8))
        }
        ctx.setFillColor(dark.cgColor)
        ctx.fillEllipse(in: CGRect(x: 2.2, y: 7.2, width: 3.6, height: 3.6))
    }

    /// Volumetric warm tungsten headlamp cone projecting from bow acrylic dome.
    static let headlampBeam: SKTexture = {
        let w = 160, h = 96
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for row in 0..<h {
            let yNorm = (CGFloat(row) / CGFloat(h - 1) - 0.5) * 2.0 // -1..1
            for col in 0..<w {
                let u = CGFloat(col) / CGFloat(w - 1) // 0 at bow -> 1 far tip
                let coneHalf = 0.08 + u * 0.88
                let dist = abs(yNorm) / coneHalf
                let angular = dist < 1.0 ? pow(1.0 - dist * dist, 1.8) : 0.0
                let radial = pow(max(0, 1.0 - u), 1.35) * min(1.0, u / 0.05)
                let a = min(1, max(0, angular * radial * 0.92))
                let px = UInt8((a * 255.0).rounded())
                let base = (row * w + col) * 4
                bytes[base + 0] = px
                bytes[base + 1] = px
                bytes[base + 2] = px
                bytes[base + 3] = px
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return SKTexture(cgImage: cg)
    }()

    /// On-hull brass bathometer dial face (shown when dragging an item underwater; zero text in the sea!).
    static let subDialFace: SKTexture = image(CGSize(width: 44, height: 44), scale: 2) { ctx, s in
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        // Outer brass bezel
        let bezelGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: 0.96, green: 0.82, blue: 0.48, alpha: 1).cgColor,
            NSColor(red: 0.62, green: 0.43, blue: 0.16, alpha: 1).cgColor
        ] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: 2, y: 2, width: 40, height: 40)); ctx.clip()
        ctx.drawLinearGradient(bezelGrad, start: CGPoint(x: 38, y: 38), end: CGPoint(x: 6, y: 6), options: [])
        ctx.restoreGState()

        // Deep enamel dial face
        ctx.setFillColor(NSColor(red: 0.04, green: 0.09, blue: 0.14, alpha: 0.96).cgColor)
        ctx.fillEllipse(in: CGRect(x: 5, y: 5, width: 34, height: 34))

        // Colored depth arcs (sweep clockwise from top-left 135° to bottom-right -45° -> actually top 150° down through right to -150°)
        // Timed water arc (fathom 0..1): luminous sea-glass teal
        ctx.setLineWidth(2.6); ctx.setLineCap(.round)
        ctx.setStrokeColor(NSColor(red: 0.36, green: 0.80, blue: 0.78, alpha: 0.88).cgColor)
        ctx.addArc(center: c, radius: 13.0, startAngle: .pi * 0.75, endAngle: .pi * 0.0, clockwise: true)
        ctx.strokePath()

        // Still Deep arc (fathom 1..2): quiet luminous indigo-violet
        ctx.setStrokeColor(NSColor(red: 0.56, green: 0.52, blue: 0.92, alpha: 0.88).cgColor)
        ctx.addArc(center: c, radius: 13.0, startAngle: .pi * 0.0, endAngle: -.pi * 0.75, clockwise: true)
        ctx.strokePath()

        // Engraved brass Thermocline notch at 3 o'clock (angle 0 = fathom 1.0)
        ctx.setStrokeColor(NSColor(red: 0.96, green: 0.80, blue: 0.42, alpha: 1).cgColor)
        ctx.setLineWidth(1.8)
        ctx.move(to: CGPoint(x: c.x + 9.5, y: c.y)); ctx.addLine(to: CGPoint(x: c.x + 15.8, y: c.y)); ctx.strokePath()

        // Subtle fine ticks along the timed arc
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.42).cgColor); ctx.setLineWidth(0.9)
        for deg in [135.0, 90.0, 45.0, -45.0, -90.0, -135.0] {
            let rad = CGFloat(deg * .pi / 180)
            ctx.move(to: CGPoint(x: c.x + cos(rad) * 10.5, y: c.y + sin(rad) * 10.5))
            ctx.addLine(to: CGPoint(x: c.x + cos(rad) * 14.5, y: c.y + sin(rad) * 14.5))
            ctx.strokePath()
        }
    }

    static let subDialNeedle: SKTexture = image(CGSize(width: 28, height: 10), scale: 2) { ctx, s in
        let cy = s.height / 2
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 11, y: cy - 1.6))
        p.addLine(to: CGPoint(x: s.width - 2, y: cy))
        p.addLine(to: CGPoint(x: 11, y: cy + 1.6))
        p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(NSColor(red: 0.99, green: 0.86, blue: 0.48, alpha: 1).cgColor); ctx.fillPath()
        ctx.setFillColor(NSColor(red: 0.95, green: 0.48, blue: 0.30, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 11.5, y: cy - 2.3, width: 4.6, height: 4.6))
    }

    // MARK: Painterly Gouache Deadline Clouds & Rain

    private static func makeStormCloudTexture(level: Int, night: Bool) -> SKTexture {
        image(CGSize(width: 112, height: 66), scale: 2) { ctx, _ in
            let s = CGFloat(level) / 3.0 // 0 (fair cumulus) ... 1 (heavy rainstorm)
            let topLum: CGFloat = night ? (0.64 - s * 0.20) : (0.98 - s * 0.42)
            let midLum: CGFloat = night ? (0.44 - s * 0.16) : (0.86 - s * 0.40)
            let botLum: CGFloat = night ? (0.26 - s * 0.09) : (0.64 - s * 0.36)

            // Soft feathered multi-puff painterly cluster (generous margin so zero puff ever clips at canvas edges)
            let puffs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (31, 28, 14.5, 0.92), (45, 37, 18.0, 0.96), (62, 39, 19.5, 1.0),
                (77, 33, 15.5, 0.95), (86, 27, 11.5, 0.88), (55, 26, 15.5, 0.94)
            ]

            // 1. Soft atmospheric under-belly wash
            for (px, py, pr, a) in puffs {
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(red: botLum * 0.88, green: botLum * 0.93, blue: min(1, botLum + 0.10), alpha: a * 0.90).cgColor,
                    NSColor(red: botLum * 0.86, green: botLum * 0.91, blue: min(1, botLum + 0.08), alpha: 0).cgColor
                ] as CFArray, locations: [0, 1])!
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: px, y: py - 1.5), startRadius: pr * 0.20,
                                       endCenter: CGPoint(x: px, y: py - 1.5), endRadius: pr * 1.15, options: [])
            }

            // 2. Sculpted mid-body cloud puffs
            for (px, py, pr, a) in puffs {
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(red: midLum * 0.96, green: midLum * 0.98, blue: min(1, midLum + 0.06), alpha: a * 0.95).cgColor,
                    NSColor(red: botLum * 0.92, green: botLum * 0.95, blue: min(1, botLum + 0.08), alpha: a * 0.72).cgColor,
                    NSColor(red: botLum * 0.90, green: botLum * 0.94, blue: min(1, botLum + 0.08), alpha: 0).cgColor
                ] as CFArray, locations: [0, 0.68, 1])!
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: px + 2.5, y: py + 3.5), startRadius: 0,
                                       endCenter: CGPoint(x: px, y: py), endRadius: pr, options: [])
            }

            // 3. Sunlit / twilight-kissed upper-right crown crests
            let crests: [(CGFloat, CGFloat, CGFloat)] = [(49, 43, 13.5), (65, 45, 15.5), (78, 38, 12.0)]
            for (px, py, pr) in crests {
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(red: topLum, green: min(1, topLum + 0.02), blue: min(1, topLum + 0.05), alpha: night ? 0.68 : (0.86 - s * 0.24)).cgColor,
                    NSColor(red: topLum, green: topLum, blue: min(1, topLum + 0.03), alpha: 0).cgColor
                ] as CFArray, locations: [0, 1])!
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: px + 2, y: py + 2.5), startRadius: 0,
                                       endCenter: CGPoint(x: px, y: py), endRadius: pr, options: [])
            }
        }
    }

    static let rainDrop: SKTexture = image(CGSize(width: 4, height: 18), scale: 2) { ctx, s in
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0.0).cgColor,
            NSColor(white: 1, alpha: 0.65).cgColor,
            NSColor(white: 1, alpha: 0.95).cgColor
        ] as CFArray, locations: [0, 0.55, 1])!
        ctx.addPath(CGPath(roundedRect: CGRect(x: 1.35, y: 0.5, width: 1.3, height: s.height - 1), cornerWidth: 0.65, cornerHeight: 0.65, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s.height), end: .zero, options: [])
    }

    // MARK: Illustrated Seabird (outline-free coastal tern/gull)

    static let birdBody: SKTexture = image(CGSize(width: 30, height: 14), scale: 2) { ctx, _ in
        let slate = NSColor(red: 0.24, green: 0.32, blue: 0.42, alpha: 1)
        let ivory = NSColor(red: 0.99, green: 0.98, blue: 0.95, alpha: 1)
        let amber = NSColor(red: 0.92, green: 0.62, blue: 0.22, alpha: 1)

        // Forked maritime tern tail
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: 8, y: 7.2))
        tail.addLine(to: CGPoint(x: 1.0, y: 10.6))
        tail.addLine(to: CGPoint(x: 5.0, y: 7.0))
        tail.addLine(to: CGPoint(x: 1.8, y: 4.0))
        tail.addLine(to: CGPoint(x: 8.5, y: 5.8))
        tail.closeSubpath()
        ctx.addPath(tail); ctx.setFillColor(slate.cgColor); ctx.fillPath()

        // Sculpted ivory chest & slate mantle
        let body = CGRect(x: 6.5, y: 3.4, width: 15.5, height: 7.6)
        ctx.saveGState()
        ctx.addEllipse(in: body); ctx.clip()
        ctx.setFillColor(ivory.cgColor); ctx.fill(body)
        let mantleGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            slate.cgColor, slate.withAlphaComponent(0.0).cgColor
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(mantleGrad, start: CGPoint(x: 14, y: 11.5), end: CGPoint(x: 14, y: 6.8), options: [])
        ctx.restoreGState()

        // Slender warm amber beak
        let beak = CGMutablePath()
        beak.move(to: CGPoint(x: 21.5, y: 8.0))
        beak.addLine(to: CGPoint(x: 28.0, y: 6.6))
        beak.addLine(to: CGPoint(x: 21.4, y: 5.6))
        beak.closeSubpath()
        ctx.addPath(beak); ctx.setFillColor(amber.cgColor); ctx.fillPath()

        ctx.setFillColor(NSColor(red: 0.14, green: 0.20, blue: 0.28, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 19.0, y: 7.4, width: 1.4, height: 1.4))
    }

    static let birdWing: SKTexture = image(CGSize(width: 26, height: 14), scale: 2) { ctx, _ in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 3.0, y: 4.8))
        p.addQuadCurve(to: CGPoint(x: 24.5, y: 10.6), control: CGPoint(x: 13.5, y: 13.6))
        p.addQuadCurve(to: CGPoint(x: 13.0, y: 3.2), control: CGPoint(x: 20.5, y: 5.8))
        p.addQuadCurve(to: CGPoint(x: 3.0, y: 4.8), control: CGPoint(x: 7.5, y: 2.2))
        p.closeSubpath()
        ctx.saveGState()
        ctx.addPath(p); ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: 0.98, green: 0.97, blue: 0.95, alpha: 1).cgColor,
            NSColor(red: 0.48, green: 0.57, blue: 0.66, alpha: 1).cgColor,
            NSColor(red: 0.18, green: 0.24, blue: 0.34, alpha: 1).cgColor
        ] as CFArray, locations: [0, 0.62, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 4, y: 5), end: CGPoint(x: 24, y: 10.5), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    static let birdFeet: SKTexture = image(CGSize(width: 12, height: 10), scale: 2) { ctx, _ in
        ctx.setStrokeColor(NSColor(red: 0.92, green: 0.64, blue: 0.24, alpha: 1).cgColor)
        ctx.setLineWidth(1.4); ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 4, y: 9)); ctx.addLine(to: CGPoint(x: 3, y: 2.5))
        ctx.move(to: CGPoint(x: 8, y: 9)); ctx.addLine(to: CGPoint(x: 9, y: 2.5))
        ctx.strokePath()
    }

    /// A message in a bottle, lying on its side: green sea-glass, a cork, a rolled note inside, a glint on top.
    static let bottle: SKTexture = image(CGSize(width: 34, height: 16), scale: 3) { ctx, _ in
        let glass = CGMutablePath()
        glass.addRoundedRect(in: CGRect(x: 1.5, y: 2, width: 22, height: 12), cornerWidth: 5.5, cornerHeight: 5.5)
        glass.addRoundedRect(in: CGRect(x: 21, y: 5, width: 7, height: 6), cornerWidth: 2, cornerHeight: 2)
        ctx.addPath(glass); ctx.setFillColor(NSColor(red: 0.42, green: 0.74, blue: 0.66, alpha: 0.62).cgColor); ctx.fillPath()
        // The rolled note inside.
        ctx.addPath(CGPath(roundedRect: CGRect(x: 6, y: 5, width: 12, height: 6), cornerWidth: 2.6, cornerHeight: 2.6, transform: nil))
        ctx.setFillColor(NSColor(red: 0.98, green: 0.93, blue: 0.80, alpha: 0.95).cgColor); ctx.fillPath()
        ctx.setStrokeColor(NSColor(red: 0.80, green: 0.36, blue: 0.24, alpha: 0.8).cgColor); ctx.setLineWidth(0.9)
        ctx.move(to: CGPoint(x: 12, y: 5)); ctx.addLine(to: CGPoint(x: 12, y: 11)); ctx.strokePath()
        // Cork.
        ctx.addPath(CGPath(roundedRect: CGRect(x: 27.5, y: 5.4, width: 5, height: 5.2), cornerWidth: 1.4, cornerHeight: 1.4, transform: nil))
        ctx.setFillColor(NSColor(red: 0.66, green: 0.46, blue: 0.26, alpha: 1).cgColor); ctx.fillPath()
        // Rim of the glass and a glint along the top (the light comes from the upper right).
        ctx.addPath(glass); ctx.setStrokeColor(NSColor(red: 0.86, green: 0.98, blue: 0.94, alpha: 0.75).cgColor); ctx.setLineWidth(0.9); ctx.strokePath()
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.85).cgColor); ctx.setLineWidth(1.3); ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 7, y: 12.2)); ctx.addLine(to: CGPoint(x: 17, y: 12.2)); ctx.strokePath()
    }

    static let feather: SKTexture = image(CGSize(width: 14, height: 6), scale: 2) { ctx, _ in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 1, y: 3))
        p.addQuadCurve(to: CGPoint(x: 13, y: 3.5), control: CGPoint(x: 7, y: 6.4))
        p.addQuadCurve(to: CGPoint(x: 1, y: 3), control: CGPoint(x: 7, y: 0.7))
        p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(NSColor(red: 0.99, green: 0.98, blue: 0.94, alpha: 0.96).cgColor); ctx.fillPath()
    }

    // MARK: Sky, Surface, Caustics, Light Shafts & Quiet Bathymetry textures

    static let sunDisc: SKTexture = image(CGSize(width: 48, height: 48), scale: 2) { ctx, s in
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: 1, green: 0.99, blue: 0.95, alpha: 1).cgColor,
            NSColor(red: 1, green: 0.96, blue: 0.86, alpha: 0.94).cgColor,
            NSColor(red: 1, green: 0.92, blue: 0.72, alpha: 0).cgColor
        ] as CFArray, locations: [0, 0.68, 1])!
        ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: s.width * 0.48, options: [])
    }

    static let crescentMoon: SKTexture = image(CGSize(width: 48, height: 48), scale: 2) { ctx, s in
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        ctx.setFillColor(NSColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 0.96).cgColor)
        ctx.fillEllipse(in: CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28))
        ctx.setBlendMode(.clear)
        ctx.fillEllipse(in: CGRect(x: c.x - 19, y: c.y - 10, width: 25, height: 25))
    }

    static let ambientCloudA: SKTexture = makeAmbientCloud(seed: 0)
    static let ambientCloudB: SKTexture = makeAmbientCloud(seed: 1)
    private static func makeAmbientCloud(seed: Int) -> SKTexture {
        image(CGSize(width: 176, height: 48), scale: 2) { ctx, _ in
            // Cohesive maritime stratus/cumulus wash (horizontally stretched overlapping bands, never polka-dots!)
            let bands: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = seed == 0
                ? [(88, 16, 68, 12, 0.34), (62, 22, 36, 15, 0.32), (96, 25, 42, 17, 0.38), (124, 19, 32, 12, 0.26)]
                : [(86, 16, 64, 11, 0.32), (56, 21, 38, 14, 0.30), (92, 24, 44, 16, 0.36), (122, 18, 30, 11, 0.25)]
            for (px, py, rx, ry, alpha) in bands {
                ctx.saveGState()
                ctx.translateBy(x: px, y: py)
                ctx.scaleBy(x: rx, y: ry)
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    NSColor(white: 1, alpha: alpha).cgColor,
                    NSColor(white: 1, alpha: alpha * 0.45).cgColor,
                    NSColor(white: 1, alpha: 0).cgColor
                ] as CFArray, locations: [0, 0.55, 1])!
                ctx.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1.0, options: [])
                ctx.restoreGState()
            }
        }
    }

    static let distantGullWing: SKTexture = image(CGSize(width: 12, height: 7), scale: 2) { ctx, s in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: s.width - 0.5, y: s.height * 0.42))
        p.addQuadCurve(to: CGPoint(x: 1, y: s.height * 0.48), control: CGPoint(x: s.width * 0.52, y: s.height * 0.92))
        ctx.addPath(p)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.45); ctx.setLineCap(.round)
        ctx.strokePath()
    }

    static let backSwellTile: SKTexture = image(CGSize(width: 240, height: 22), scale: 2) { ctx, s in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 0))
        for x in stride(from: 0.0, through: s.width, by: 4.0) {
            let phase = (x / s.width) * .pi * 4.0
            let y = 13.0 + sin(phase) * 3.2 + sin(phase * 2.0 + 1.1) * 1.0
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.addLine(to: CGPoint(x: s.width, y: 0))
        p.closeSubpath()
        ctx.addPath(p); ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0.72).cgColor,
            NSColor(white: 1, alpha: 0.0).cgColor
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 17), end: CGPoint(x: 0, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Seamless 377px (2 full sine waves at λ = 2π·30) calm-idle water fill tile matching WaterSurface's ambient swell.
    static let calmWaveFillTile: SKTexture = image(CGSize(width: 377, height: 84), scale: 2) { ctx, s in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 0))
        let steps = 96
        for i in 0...steps {
            let frac = CGFloat(i) / CGFloat(steps)
            let x = frac * s.width
            let dy = sin(frac * .pi * 4.0) * 2.45
            p.addLine(to: CGPoint(x: x, y: s.height - 6.0 - dy))
        }
        p.addLine(to: CGPoint(x: s.width, y: 0))
        p.closeSubpath()
        ctx.saveGState()
        ctx.addPath(p); ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 1.0).cgColor,
            NSColor(white: 1, alpha: 1.0).cgColor,
            NSColor(white: 1, alpha: 0.0).cgColor
        ] as CFArray, locations: [0, 0.56, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s.height), end: .zero, options: [])
        ctx.restoreGState()
    }

    /// Seamless 377px calm-idle luminous meniscus & soft subsurface seafoam tile matching WaterSurface's ambient swell.
    static let calmWaveMeniscusTile: SKTexture = image(CGSize(width: 377, height: 26), scale: 2) { ctx, s in
        let steps = 96
        // Soft subsurface cyan foam wash hanging 14pt below the crest
        let wash = CGMutablePath()
        wash.move(to: CGPoint(x: 0, y: 0))
        for i in 0...steps {
            let frac = CGFloat(i) / CGFloat(steps)
            let x = frac * s.width
            let dy = sin(frac * .pi * 4.0) * 2.45
            wash.addLine(to: CGPoint(x: x, y: s.height - 6.0 - dy))
        }
        wash.addLine(to: CGPoint(x: s.width, y: 0))
        wash.closeSubpath()
        ctx.saveGState()
        ctx.addPath(wash); ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: 0.72, green: 0.95, blue: 1.0, alpha: 0.42).cgColor,
            NSColor(red: 0.72, green: 0.95, blue: 1.0, alpha: 0.0).cgColor
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s.height - 4), end: CGPoint(x: 0, y: 2), options: [])
        ctx.restoreGState()

        // Crisp translucent white waterline crest ribbon
        let crest = CGMutablePath()
        for i in 0...steps {
            let frac = CGFloat(i) / CGFloat(steps)
            let x = frac * s.width
            let dy = sin(frac * .pi * 4.0) * 2.45
            let pt = CGPoint(x: x, y: s.height - 6.0 - dy)
            if i == 0 { crest.move(to: pt) } else { crest.addLine(to: pt) }
        }
        ctx.addPath(crest)
        ctx.setStrokeColor(NSColor(red: 0.78, green: 0.96, blue: 1, alpha: 0.34).cgColor)
        ctx.setLineWidth(3.6); ctx.setLineCap(.round); ctx.strokePath()
        ctx.addPath(crest)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.92).cgColor)
        ctx.setLineWidth(1.55); ctx.setLineCap(.round); ctx.strokePath()
    }

    /// Texture for the GPU-warped 1D spring water surface (feathered crest + smooth dissolve into ocean column).
    static let springWaterFill: SKTexture = image(CGSize(width: 64, height: 96), scale: 2) { ctx, s in
        // Solid white across the crest/trough zone (top 56%), then dissolves softly to alpha 0 over the bottom band
        // so it blends seamlessly with zero step into the vertical ocean column beneath it.
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0.0).cgColor,
            NSColor(white: 1, alpha: 1.0).cgColor,
            NSColor(white: 1, alpha: 1.0).cgColor,
            NSColor(white: 1, alpha: 0.0).cgColor
        ] as CFArray, locations: [0, 0.03, 0.56, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s.height), end: .zero, options: [])
    }

    /// Texture for the GPU-warped luminous surface meniscus & soft subsurface seafoam sheen.
    static let springWaterMeniscus: SKTexture = image(CGSize(width: 64, height: 24), scale: 2) { ctx, s in
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0.0).cgColor,
            NSColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 0.95).cgColor,
            NSColor(red: 0.72, green: 0.95, blue: 1.0, alpha: 0.40).cgColor,
            NSColor(red: 0.72, green: 0.95, blue: 1.0, alpha: 0.0).cgColor
        ] as CFArray, locations: [0, 0.14, 0.36, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s.height), end: .zero, options: [])
    }

    static let surfaceGlint: SKTexture = image(CGSize(width: 24, height: 8), scale: 2) { ctx, s in
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: 1.0, y: 0.28)
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0.95).cgColor,
            NSColor(white: 1, alpha: 0.30).cgColor,
            NSColor(white: 1, alpha: 0).cgColor
        ] as CFArray, locations: [0, 0.45, 1])!
        ctx.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: s.width * 0.48, options: [])
        ctx.restoreGState()
    }

    static let foamWisp: SKTexture = image(CGSize(width: 26, height: 6), scale: 2) { ctx, s in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 2, y: s.height * 0.48))
        p.addQuadCurve(to: CGPoint(x: s.width - 2, y: s.height * 0.48), control: CGPoint(x: s.width / 2, y: s.height * 0.85))
        ctx.addPath(p)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.72).cgColor)
        ctx.setLineWidth(1.4); ctx.setLineCap(.round)
        ctx.strokePath()
    }

    static let lightShaft: SKTexture = {
        let w = 96, h = 220
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for row in 0..<h {
            let v = CGFloat(row) / CGFloat(h - 1)
            let vTop = min(1, v / 0.08)
            let vBot = pow(max(0, 1 - v), 1.65)
            let vAlpha = vTop * vBot * 0.90
            let halfSigma = 0.14 + v * 0.24
            for col in 0..<w {
                let u = (CGFloat(col) / CGFloat(w - 1) - 0.5) / halfSigma
                let hAlpha = exp(-u * u * 1.45)
                let a = min(1, max(0, vAlpha * hAlpha))
                let px = UInt8((a * 255.0).rounded())
                let base = (row * w + col) * 4
                bytes[base + 0] = px
                bytes[base + 1] = px
                bytes[base + 2] = px
                bytes[base + 3] = px
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return SKTexture(cgImage: cg)
    }()

    /// Soft organic dappled underwater caustic ellipses (no hard pen zig-zags).
    static let causticsTile: SKTexture = image(CGSize(width: 160, height: 72), scale: 1) { ctx, s in
        let spots: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (22, 50, 26, 8), (64, 54, 32, 9), (116, 48, 28, 8), (150, 52, 22, 7),
            (40, 34, 24, 7), (92, 36, 30, 8), (138, 32, 22, 6), (12, 34, 18, 6)
        ]
        for (x, y, rw, rh) in spots {
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: 1.0, y: rh / rw)
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(white: 1, alpha: 0.44).cgColor,
                NSColor(white: 1, alpha: 0.16).cgColor,
                NSColor(white: 1, alpha: 0.0).cgColor
            ] as CFArray, locations: [0, 0.55, 1])!
            ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rw, options: [])
            ctx.restoreGState()
        }
        ctx.setBlendMode(.destinationIn)
        let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0).cgColor,
            NSColor(white: 1, alpha: 1).cgColor,
            NSColor(white: 1, alpha: 0.45).cgColor,
            NSColor(white: 1, alpha: 0).cgColor
        ] as CFArray, locations: [0, 0.22, 0.65, 1])!
        ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: s.height), end: .zero, options: [])
    }

    /// Shimmering horizontal refractive current ribbon marking the Thermocline purely visually.
    static let thermoclineRibbon: SKTexture = image(CGSize(width: 240, height: 48), scale: 2) { ctx, s in
        // Soft luminous cold-current veil
        let veil = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0).cgColor,
            NSColor(white: 1, alpha: 0.34).cgColor,
            NSColor(white: 1, alpha: 0.55).cgColor,
            NSColor(white: 1, alpha: 0.28).cgColor,
            NSColor(white: 1, alpha: 0).cgColor
        ] as CFArray, locations: [0, 0.32, 0.50, 0.68, 1])!
        ctx.drawLinearGradient(veil, start: CGPoint(x: 0, y: s.height), end: .zero, options: [])

        // Delicate wavy internal current strands
        for strand in 0..<3 {
            let yBase = s.height * (0.34 + CGFloat(strand) * 0.16)
            let p = CGMutablePath()
            for i in 0...48 {
                let frac = CGFloat(i) / 48.0
                let x = frac * s.width
                let y = yBase + sin(frac * .pi * 4.0 + CGFloat(strand) * 1.9) * 3.4
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.addPath(p)
            ctx.setStrokeColor(NSColor(white: 1, alpha: strand == 1 ? 0.55 : 0.30).cgColor)
            ctx.setLineWidth(strand == 1 ? 1.25 : 0.85)
            ctx.strokePath()
        }
    }

    /// Quiet, minimal undulating basaltic trench floor (replaces Krillion rock shelves, kelp, shipwreck, anglerfish).
    static let seafloor: SKTexture = image(CGSize(width: 320, height: 72), scale: 1) { ctx, s in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 0, y: 34))
        p.addCurve(to: CGPoint(x: 112, y: 24), control1: CGPoint(x: 42, y: 46), control2: CGPoint(x: 78, y: 18))
        p.addCurve(to: CGPoint(x: 224, y: 38), control1: CGPoint(x: 152, y: 30), control2: CGPoint(x: 188, y: 46))
        p.addQuadCurve(to: CGPoint(x: s.width, y: 34), control: CGPoint(x: 274, y: 28))
        p.addLine(to: CGPoint(x: s.width, y: 0))
        p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(NSColor.white.cgColor); ctx.fillPath()
    }

    /// Whisper-quiet warm hydrothermal mineral plume haze rising softly at the absolute trench bed.
    static let hydrothermalPlume: SKTexture = image(CGSize(width: 96, height: 140), scale: 1) { ctx, s in
        let cx = s.width / 2
        let puffs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0, 14, 24, 0.72), (-6, 44, 28, 0.45), (7, 78, 32, 0.28), (-4, 110, 34, 0.14)
        ]
        for (dx, y, r, a) in puffs {
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(white: 1, alpha: a).cgColor,
                NSColor(white: 1, alpha: 0).cgColor
            ] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx + dx, y: y), startRadius: 0, endCenter: CGPoint(x: cx + dx, y: y), endRadius: r, options: [])
        }
    }

    // MARK: Particle, FX & UI textures

    /// 9-slice hover pill texture for expanded truncated labels (eliminates per-frame SKShapeNode path tessellation!).
    static let labelPill: SKTexture = image(CGSize(width: 24, height: 18), scale: 2) { ctx, s in
        let r = CGRect(x: 0.75, y: 0.75, width: s.width - 1.5, height: s.height - 1.5)
        let p = CGPath(roundedRect: r, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(p); ctx.setFillColor(NSColor(red: 0.035, green: 0.078, blue: 0.118, alpha: 0.84).cgColor); ctx.fillPath()
        ctx.addPath(p); ctx.setStrokeColor(NSColor(red: 0.91, green: 0.71, blue: 0.34, alpha: 0.30).cgColor); ctx.setLineWidth(0.8); ctx.strokePath()
    }

    static let halo: SKTexture = image(CGSize(width: 160, height: 160), scale: 1) { ctx, size in
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let rings: [(r: CGFloat, width: CGFloat, alpha: CGFloat, blur: CGFloat)] = [
            (46, 2.6, 0.78, 4.5),
            (64, 1.5, 0.34, 3.5),
        ]
        for ring in rings {
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: ring.blur, color: NSColor(white: 1, alpha: ring.alpha * 0.75).cgColor)
            ctx.setStrokeColor(NSColor(white: 1, alpha: ring.alpha).cgColor)
            ctx.setLineWidth(ring.width)
            ctx.strokeEllipse(in: CGRect(x: c.x - ring.r, y: c.y - ring.r, width: ring.r * 2, height: ring.r * 2))
            ctx.restoreGState()
        }
    }

    /// Expanding acoustic sonar wavefront ring.
    static let sonarWave: SKTexture = image(CGSize(width: 192, height: 192), scale: 2) { ctx, s in
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        let r: CGFloat = s.width * 0.45
        // Soft outer glow band
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 7, color: NSColor(white: 1, alpha: 0.65).cgColor)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.92).cgColor)
        ctx.setLineWidth(2.4)
        ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
        // Faint trailing inner harmonic ring
        let r2 = r * 0.90
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.30).cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: CGRect(x: c.x - r2, y: c.y - r2, width: r2 * 2, height: r2 * 2))
    }

    static let softGlow: SKTexture = radialStops([
        NSColor(white: 1, alpha: 0.92),
        NSColor(white: 1, alpha: 0.36),
        NSColor(white: 1, alpha: 0.08),
        NSColor(white: 1, alpha: 0)
    ], [0, 0.28, 0.62, 1], center: CGPoint(x: 0.5, y: 0.5))

    static let dot = softGlow

    static let softSpec: SKTexture = image(CGSize(width: 16, height: 16), scale: 1) { ctx, s in
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 1, alpha: 0.95).cgColor,
            NSColor(white: 1, alpha: 0.45).cgColor,
            NSColor(white: 1, alpha: 0).cgColor
        ] as CFArray, locations: [0, 0.45, 1])!
        ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: s.width / 2, options: [])
    }

    static let bubble: SKTexture = image(CGSize(width: 24, height: 24), scale: 2) { ctx, s in
        let rect = CGRect(origin: .zero, size: s).insetBy(dx: 2.5, dy: 2.5)
        ctx.setFillColor(NSColor(red: 0.78, green: 0.94, blue: 1, alpha: 0.16).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setStrokeColor(NSColor(red: 0.88, green: 0.97, blue: 1, alpha: 0.92).cgColor)
        ctx.setLineWidth(1.6)
        ctx.strokeEllipse(in: rect)
        ctx.setFillColor(NSColor(white: 1, alpha: 0.95).cgColor)
        ctx.fillEllipse(in: CGRect(x: s.width * 0.58, y: s.height * 0.58, width: 3.4, height: 2.8))
    }

    static let droplet: SKTexture = image(CGSize(width: 10, height: 16), scale: 2) { ctx, s in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: s.width / 2, y: s.height - 1))
        p.addQuadCurve(to: CGPoint(x: s.width - 1.5, y: 4.5), control: CGPoint(x: s.width - 1, y: 9.5))
        p.addArc(center: CGPoint(x: s.width / 2, y: 4.5), radius: 3.5, startAngle: 0, endAngle: .pi, clockwise: true)
        p.addQuadCurve(to: CGPoint(x: s.width / 2, y: s.height - 1), control: CGPoint(x: 1, y: 9.5))
        p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(NSColor.white.cgColor); ctx.fillPath()
    }

    static let rippleRing: SKTexture = image(CGSize(width: 48, height: 16), scale: 2) { ctx, s in
        ctx.setStrokeColor(NSColor(red: 0.96, green: 0.99, blue: 1, alpha: 0.9).cgColor)
        ctx.setLineWidth(1.6)
        ctx.strokeEllipse(in: CGRect(origin: .zero, size: s).insetBy(dx: 2, dy: 2))
    }

    static let pingRing: SKTexture = image(CGSize(width: 32, height: 32), scale: 2) { ctx, s in
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.8)
        ctx.strokeEllipse(in: CGRect(origin: .zero, size: s).insetBy(dx: 2.5, dy: 2.5))
    }

    static func radial(_ color: NSColor) -> SKTexture {
        radialStops([color, color.withAlphaComponent(0.35), color.withAlphaComponent(0)], [0, 0.3, 1], center: CGPoint(x: 0.5, y: 0.5))
    }

    static func radialStops(_ colors: [NSColor], _ stops: [CGFloat], center: CGPoint) -> SKTexture {
        image(CGSize(width: 96, height: 96), scale: 1) { ctx, size in
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray, locations: stops)!
            ctx.addEllipse(in: CGRect(origin: .zero, size: size)); ctx.clip()
            ctx.drawRadialGradient(gradient, startCenter: CGPoint(x: size.width * center.x, y: size.height * center.y), startRadius: 0,
                                   endCenter: CGPoint(x: size.width / 2, y: size.height / 2), endRadius: size.width / 2, options: [.drawsAfterEndLocation])
        }
    }

    /// Vertical gradient with fine per-pixel triangular-PDF dithering (no horizontal banding).
    static func ditheredLinear(_ colors: [NSColor], _ stops: [CGFloat], height: Int) -> SKTexture {
        let w = 64, h = max(16, height)
        let rgba = colors.map { c -> (CGFloat, CGFloat, CGFloat, CGFloat) in
            let rgb = c.usingColorSpace(.deviceRGB) ?? c
            return (rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent)
        }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        var rng: UInt64 = 0x9E3779B97F4A7C15
        for row in 0..<h {
            let t = CGFloat(row) / CGFloat(max(1, h - 1))
            var idx = 0
            while idx + 1 < stops.count && t > stops[idx + 1] { idx += 1 }
            let i0 = min(idx, rgba.count - 1), i1 = min(idx + 1, rgba.count - 1)
            let s0 = stops[i0], s1 = stops[i1]
            let f = s1 > s0 ? min(1, max(0, (t - s0) / (s1 - s0))) : 0
            let c0 = rgba[i0], c1 = rgba[i1]
            let r = c0.0 + (c1.0 - c0.0) * f
            let g = c0.1 + (c1.1 - c0.1) * f
            let b = c0.2 + (c1.2 - c0.2) * f
            let a = c0.3 + (c1.3 - c0.3) * f
            for col in 0..<w {
                rng ^= rng >> 12; rng ^= rng << 25; rng ^= rng >> 27
                let u1 = CGFloat((rng & 0xFFFF)) / 65535.0
                let u2 = CGFloat(((rng >> 16) & 0xFFFF)) / 65535.0
                let d = (u1 + u2 - 1.0) * (0.75 / 255.0)
                let base = (row * w + col) * 4
                bytes[base + 0] = UInt8(min(255, max(0, Int(((r + d) * 255.0).rounded()))))
                bytes[base + 1] = UInt8(min(255, max(0, Int(((g + d) * 255.0).rounded()))))
                bytes[base + 2] = UInt8(min(255, max(0, Int(((b + d) * 255.0).rounded()))))
                bytes[base + 3] = UInt8(min(255, max(0, Int((a * 255.0).rounded()))))
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return SKTexture(cgImage: cg)
    }

    /// Volumetric painterly pelagic shark (facing right) with separate hinged lower jaw and caudal tail fin.
    static let sharkBody: SKTexture = image(CGSize(width: 96, height: 52), scale: 2) { ctx, _ in
        let cs = CGColorSpaceCreateDeviceRGB()

        // Tall swept-back dorsal fin (drawn behind body highlight seam)
        let dorsal = CGMutablePath()
        dorsal.move(to: CGPoint(x: 42, y: 31))
        dorsal.addQuadCurve(to: CGPoint(x: 34, y: 50), control: CGPoint(x: 42, y: 44))
        dorsal.addQuadCurve(to: CGPoint(x: 56, y: 31), control: CGPoint(x: 48, y: 43))
        dorsal.closeSubpath()
        ctx.saveGState()
        ctx.addPath(dorsal)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: [
            NSColor(red: 0.28, green: 0.45, blue: 0.56, alpha: 1).cgColor,
            NSColor(red: 0.14, green: 0.27, blue: 0.38, alpha: 1).cgColor
        ] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 44, y: 50), end: CGPoint(x: 44, y: 30), options: [])
        }
        ctx.restoreGState()

        // Small second dorsal fin
        let smallFin = CGMutablePath()
        smallFin.move(to: CGPoint(x: 19, y: 25.5))
        smallFin.addQuadCurve(to: CGPoint(x: 13.5, y: 32.5), control: CGPoint(x: 17.5, y: 30.5))
        smallFin.addLine(to: CGPoint(x: 24.5, y: 26))
        smallFin.closeSubpath()
        ctx.setFillColor(NSColor(red: 0.17, green: 0.31, blue: 0.42, alpha: 1).cgColor)
        ctx.addPath(smallFin)
        ctx.fillPath()

        // Streamlined counter-shaded torpedo body with smooth underslung snout & rounded jaw cheek
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 5, y: 21))
        body.addCurve(to: CGPoint(x: 52, y: 34), control1: CGPoint(x: 18, y: 26.5), control2: CGPoint(x: 36, y: 35))
        body.addCurve(to: CGPoint(x: 93, y: 22.8), control1: CGPoint(x: 70, y: 33.2), control2: CGPoint(x: 86, y: 28.2))
        // Underslung snout back into the mouth corner
        body.addQuadCurve(to: CGPoint(x: 66, y: 18.0), control: CGPoint(x: 82, y: 18.6))
        // Smooth cheek curve down to belly hinge line (matches lower jaw ivory belly seamlessly)
        body.addQuadCurve(to: CGPoint(x: 62, y: 12.8), control: CGPoint(x: 65, y: 14.8))
        // Belly tapering smoothly back to tail peduncle
        body.addCurve(to: CGPoint(x: 5, y: 19.6), control1: CGPoint(x: 44, y: 11.4), control2: CGPoint(x: 20, y: 14.6))
        body.addQuadCurve(to: CGPoint(x: 5, y: 21), control: CGPoint(x: 3.5, y: 20.3))
        body.closeSubpath()

        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: [
            NSColor(red: 0.30, green: 0.49, blue: 0.60, alpha: 1).cgColor,
            NSColor(red: 0.18, green: 0.34, blue: 0.46, alpha: 1).cgColor,
            NSColor(red: 0.84, green: 0.90, blue: 0.92, alpha: 1).cgColor,
            NSColor(red: 0.90, green: 0.94, blue: 0.95, alpha: 1).cgColor
        ] as CFArray, locations: [0, 0.47, 0.74, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 52, y: 35), end: CGPoint(x: 52, y: 11.5), options: [])
        }
        // Subtle upper-right key light along dorsal brow
        ctx.setFillColor(NSColor(red: 0.76, green: 0.91, blue: 0.96, alpha: 0.22).cgColor)
        ctx.fillEllipse(in: CGRect(x: 38, y: 27, width: 44, height: 7))
        ctx.restoreGState()

        // Crisp little upper teeth curving neatly along the snout line
        ctx.setFillColor(NSColor(red: 0.98, green: 0.97, blue: 0.93, alpha: 0.96).cgColor)
        for (tx, ty) in [(70.5, 18.4), (75.0, 18.8), (79.5, 19.4), (84.0, 20.2)] as [(CGFloat, CGFloat)] {
            let tooth = CGMutablePath()
            tooth.move(to: CGPoint(x: tx - 1.4, y: ty + 0.4))
            tooth.addLine(to: CGPoint(x: tx + 1.4, y: ty + 0.7))
            tooth.addLine(to: CGPoint(x: tx - 0.2, y: ty - 2.6))
            tooth.closeSubpath()
            ctx.addPath(tooth)
            ctx.fillPath()
        }

        // Pectoral fin sweeping down and back
        let pec = CGMutablePath()
        pec.move(to: CGPoint(x: 57, y: 16.5))
        pec.addQuadCurve(to: CGPoint(x: 36, y: 3.5), control: CGPoint(x: 50, y: 5.5))
        pec.addQuadCurve(to: CGPoint(x: 46, y: 16.5), control: CGPoint(x: 41, y: 10.5))
        pec.closeSubpath()
        ctx.saveGState()
        ctx.addPath(pec)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: [
            NSColor(red: 0.20, green: 0.36, blue: 0.48, alpha: 1).cgColor,
            NSColor(red: 0.11, green: 0.22, blue: 0.32, alpha: 1).cgColor
        ] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 53, y: 16.5), end: CGPoint(x: 37, y: 3.5), options: [])
        }
        ctx.restoreGState()

        // Three subtle gill slits
        ctx.setStrokeColor(NSColor(red: 0.09, green: 0.20, blue: 0.29, alpha: 0.55).cgColor)
        ctx.setLineWidth(1.0)
        ctx.setLineCap(.round)
        for gx in [57.5, 60.5, 63.5] as [CGFloat] {
            ctx.move(to: CGPoint(x: gx, y: 24.5))
            ctx.addQuadCurve(to: CGPoint(x: gx - 0.8, y: 18.2), control: CGPoint(x: gx + 0.8, y: 21.5))
            ctx.strokePath()
        }

        // Eye with lively glint
        ctx.setFillColor(NSColor(red: 0.04, green: 0.08, blue: 0.13, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 75.5, y: 23.8, width: 4.2, height: 4.2))
        ctx.setFillColor(NSColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 0.92).cgColor)
        ctx.fillEllipse(in: CGRect(x: 77.4, y: 26.0, width: 1.4, height: 1.4))
    }

    /// Hinged lower jaw (pivot at (6, 10) -> body (64, 16.5)). Includes an upward throat cavity fan that stays
    /// hidden behind `sharkBody` when closed and smoothly fills the open mouth when rotated open.
    static let sharkJaw: SKTexture = image(CGSize(width: 32, height: 26), scale: 2) { ctx, _ in
        let cs = CGColorSpaceCreateDeviceRGB()

        // Dark crimson-slate mouth interior fan (hidden behind opaque body at zRotation == 0, revealed as jaw opens)
        let mouth = CGMutablePath()
        mouth.move(to: CGPoint(x: 5, y: 10))
        mouth.addLine(to: CGPoint(x: 20.4, y: 19.0))
        mouth.addQuadCurve(to: CGPoint(x: 27.5, y: 12.2), control: CGPoint(x: 24.5, y: 15.8))
        mouth.addQuadCurve(to: CGPoint(x: 5, y: 8.5), control: CGPoint(x: 16, y: 9.2))
        mouth.closeSubpath()
        ctx.saveGState()
        ctx.addPath(mouth)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: [
            NSColor(red: 0.18, green: 0.08, blue: 0.11, alpha: 1).cgColor,
            NSColor(red: 0.36, green: 0.15, blue: 0.18, alpha: 1).cgColor
        ] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 6, y: 14), end: CGPoint(x: 26, y: 12), options: [])
        }
        ctx.restoreGState()

        // Lower pale ivory jaw contour seamlessly extending the shark's belly curve
        let jaw = CGMutablePath()
        jaw.move(to: CGPoint(x: 1.5, y: 11.2))
        jaw.addQuadCurve(to: CGPoint(x: 29.0, y: 12.8), control: CGPoint(x: 16.5, y: 10.6))
        jaw.addQuadCurve(to: CGPoint(x: 4.0, y: 6.3), control: CGPoint(x: 18.5, y: 6.4))
        jaw.addQuadCurve(to: CGPoint(x: 1.5, y: 11.2), control: CGPoint(x: 0.5, y: 8.4))
        jaw.closeSubpath()
        ctx.saveGState()
        ctx.addPath(jaw)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: [
            NSColor(red: 0.84, green: 0.90, blue: 0.92, alpha: 1).cgColor,
            NSColor(red: 0.90, green: 0.94, blue: 0.95, alpha: 1).cgColor
        ] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 15, y: 13), end: CGPoint(x: 15, y: 6), options: [])
        }
        ctx.restoreGState()

        // Small lower teeth along the gum line
        ctx.setFillColor(NSColor(red: 0.98, green: 0.97, blue: 0.93, alpha: 0.96).cgColor)
        for (tx, ty) in [(12.0, 10.8), (16.8, 11.0), (21.6, 11.5)] as [(CGFloat, CGFloat)] {
            let tooth = CGMutablePath()
            tooth.move(to: CGPoint(x: tx - 1.3, y: ty - 0.3))
            tooth.addLine(to: CGPoint(x: tx + 1.3, y: ty - 0.1))
            tooth.addLine(to: CGPoint(x: tx + 0.2, y: ty + 2.9))
            tooth.closeSubpath()
            ctx.addPath(tooth)
            ctx.fillPath()
        }
    }

    static let sharkTail: SKTexture = image(CGSize(width: 34, height: 42), scale: 2) { ctx, _ in
        let cs = CGColorSpaceCreateDeviceRGB()
        let fin = CGMutablePath()
        fin.move(to: CGPoint(x: 33.5, y: 22.8))
        fin.addQuadCurve(to: CGPoint(x: 2, y: 40), control: CGPoint(x: 21, y: 36))
        fin.addQuadCurve(to: CGPoint(x: 18, y: 21), control: CGPoint(x: 14, y: 28))
        fin.addQuadCurve(to: CGPoint(x: 9, y: 4), control: CGPoint(x: 16, y: 12))
        fin.addQuadCurve(to: CGPoint(x: 33.5, y: 19.2), control: CGPoint(x: 22, y: 12))
        fin.closeSubpath()
        ctx.saveGState()
        ctx.addPath(fin)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: [
            NSColor(red: 0.25, green: 0.42, blue: 0.54, alpha: 1).cgColor,
            NSColor(red: 0.13, green: 0.26, blue: 0.37, alpha: 1).cgColor
        ] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 16, y: 40), end: CGPoint(x: 16, y: 4), options: [])
        }
        ctx.restoreGState()
    }

    static func image(_ size: CGSize, scale: CGFloat = 1, draw: (CGContext, CGSize) -> Void) -> SKTexture {
        let pw = max(1, Int((size.width * scale).rounded()))
        let ph = max(1, Int((size.height * scale).rounded()))
        let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: scale, y: scale)
        draw(ctx, size)
        return SKTexture(cgImage: ctx.makeImage()!)
    }

    static func roundedFont(size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.rounded), let rounded = NSFont(descriptor: desc, size: size) {
            return rounded
        }
        return base
    }

    static func roundedLabel(_ text: String, size: CGFloat, weight: NSFont.Weight = .semibold, color: NSColor) -> SKLabelNode {
        let l = SKLabelNode()
        l.attributedText = NSAttributedString(string: text, attributes: [
            .font: roundedFont(size: size, weight: weight),
            .foregroundColor: color,
        ])
        return l
    }

    static func label(_ text: String, size: CGFloat, mono: Bool = false) -> SKLabelNode {
        let l = SKLabelNode(text: text); l.fontName = mono ? "Menlo" : "HelveticaNeue-Medium"; l.fontSize = size; return l
    }

    static func font(size: CGFloat, bold: Bool = false, mono: Bool = false) -> NSFont {
        let name = mono ? "Menlo" : (bold ? "HelveticaNeue-Bold" : "HelveticaNeue-Medium")
        return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
    }

    static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
    }

    static func truncate(_ text: String, maxWidth: CGFloat, font: NSFont) -> (text: String, width: CGFloat, truncated: Bool) {
        let fullW = textWidth(text, font: font)
        if fullW <= maxWidth { return (text, fullW, false) }
        let chars = Array(text)
        var lo = 1, hi = chars.count
        var best = "…", bestW = textWidth("…", font: font)
        while lo <= hi {
            let mid = (lo + hi) / 2
            let candidate = String(chars[0..<mid]).trimmingCharacters(in: .whitespaces) + "…"
            let w = textWidth(candidate, font: font)
            if w <= maxWidth {
                best = candidate; bestW = w; lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return (best, bestW, true)
    }
}
