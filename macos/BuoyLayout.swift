import AppKit
import CoreText
import SpriteKit

struct BuoyTitle: Equatable {
    /// At rest a surface title wraps to up to three lines at whole words; clicking or hovering shows the whole title.
    static let maxLines = 3
    let lines: [String]
    let width: CGFloat
    let lineHeight: CGFloat
    var height: CGFloat { CGFloat(lines.count) * lineHeight }

    /// Word-wraps a surface title into at most `maxLines` lines. Words are never split: a word too wide for the slot is
    /// shortened with an ellipsis instead, and anything past the last line ends in one.
    @MainActor init(_ title: String, width: CGFloat, font: NSFont, maxLines: Int = BuoyTitle.maxLines) {
        let words = title.split(whereSeparator: \.isWhitespace).map(String.init)
        let limit = max(1, width - 2) // Art.textWidth includes two points of rendering allowance.
        func fits(_ text: String) -> Bool { Art.textWidth(text, font: font) - 2 <= limit }
        var lines: [String] = []
        var index = 0
        while index < words.count && lines.count < maxLines {
            var line = words[index]
            index += 1
            if !fits(line) {
                // A word wider than the slot ends the title: fragments after a clipped word read as noise.
                lines.append(Art.truncate(line, maxWidth: limit + 2, font: font).text)
                break
            }
            while index < words.count, fits(line + " " + words[index]) {
                line += " " + words[index]; index += 1
            }
            if lines.count == maxLines - 1 && index < words.count {
                line = Art.truncate(line + " " + words[index...].joined(separator: " "), maxWidth: limit + 2, font: font).text
                index = words.count
            }
            lines.append(line)
        }
        self.lines = lines.isEmpty ? [""] : lines
        self.width = self.lines.map { Art.textWidth($0, font: font) }.max() ?? 0
        lineHeight = ceil(font.ascender - font.descender) + 1
    }
}

/// Every label in the sea, drawn the same way: SF Rounded in ivory (or a creature's own glow) with a soft dark halo,
/// never a box. A selected thing's label grows a second, quieter line underneath: its description, or for something
/// in the deep with no description, when it comes back.
@MainActor enum TitleCard {
    static let padX: CGFloat = 3, padY: CGFloat = 1, lineGap: CGFloat = 1

    static func font(size: CGFloat) -> NSFont { Art.roundedFont(size: size, weight: .semibold) }
    static func detailFont(size: CGFloat) -> NSFont { Art.roundedFont(size: size, weight: .medium) }

    static func size(_ title: BuoyTitle, detail: BuoyTitle? = nil) -> CGSize {
        let width = max(title.width, detail?.width ?? 0)
        let height = title.height + (detail.map { $0.height + lineGap } ?? 0)
        return CGSize(width: ceil(width) + padX * 2, height: ceil(height) + padY * 2)
    }

    private static var cache: [String: SKTexture] = [:]
    /// `lit` warms the title for the selected or hovered thing. `tint` colours a creature's name with its glow.
    static func texture(_ title: BuoyTitle, detail: BuoyTitle?, font: NSFont, detailFont: NSFont, lit: Bool, tint: NSColor?) -> SKTexture {
        let tintKey = tint.map { c -> String in
            let rgb = c.usingColorSpace(.deviceRGB) ?? c
            return String(format: "%.2f,%.2f,%.2f", rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
        } ?? "-"
        let key = "\(lit)|\(tintKey)|\(font.pointSize)|\(title.width)|" + title.lines.joined(separator: "\n")
            + "|" + (detail?.lines.joined(separator: "\n") ?? "")
        if let hit = cache[key] { return hit }
        if cache.count > 400 { cache.removeAll() }
        let size = size(title, detail: detail)
        let texture = Art.image(size, scale: 3) { ctx, s in
            let base = tint ?? NSColor(red: 0.97, green: 0.96, blue: 0.92, alpha: 1)
            let ink = lit ? (tint.map { $0.blended(withFraction: 0.45, of: .white) ?? $0 } ?? NSColor(red: 1.0, green: 0.92, blue: 0.74, alpha: 1)) : base
            let quiet = (tint ?? NSColor(red: 0.86, green: 0.93, blue: 0.96, alpha: 1)).withAlphaComponent(0.86)
            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center
            let halo = NSShadow(); halo.shadowBlurRadius = 3.2; halo.shadowOffset = .zero
            halo.shadowColor = NSColor(red: 0.0, green: 0.04, blue: 0.10, alpha: 0.95)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            var top = s.height - padY
            func draw(_ block: BuoyTitle, font: NSFont, color: NSColor) {
                for line in block.lines {
                    let rect = CGRect(x: 0, y: top - block.lineHeight + 0.5, width: s.width, height: block.lineHeight)
                    // Two passes of the halo hold the letters up over bright foam and rain without a box.
                    for _ in 0..<2 {
                        NSAttributedString(string: line, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph, .shadow: halo]).draw(in: rect)
                    }
                    top -= block.lineHeight
                }
            }
            draw(title, font: font, color: ink)
            if let detail { top -= lineGap; draw(detail, font: detailFont, color: quiet) }
            NSGraphicsContext.restoreGraphicsState()
        }
        cache[key] = texture
        return texture
    }
}

enum BuoyLayout {
    struct Slot { let x: CGFloat; let width: CGFloat }

    static let bodyScale: CGFloat = 0.7
    /// A task buoy's radius before scaling: the old size at the default buoyancy (0.6).
    static let taskRadius: CGFloat = 17.6
    static let titleGap: CGFloat = 2
    static func titleTop(radius: CGFloat) -> CGFloat { radius * 1.02 + 4 }

    /// Water-fill slot widths so long titles share the remaining space. A pair supplies
    /// a single desired width (its wider title), and both titles get that same slot.
    static func row(wants: [CGFloat], left: CGFloat, width: CGFloat, cap: CGFloat, gap: CGFloat) -> [Slot] {
        guard !wants.isEmpty else { return [] }
        let gap = min(gap, width / CGFloat(max(1, wants.count * 2)))
        let gaps = CGFloat(wants.count - 1) * gap
        let budget = max(0, width - gaps)
        let bounded = wants.map { min(cap, max(24, $0)) }
        let slots: [CGFloat]
        if bounded.reduce(0, +) <= budget {
            slots = bounded
        } else {
            var low: CGFloat = 0, high = cap
            for _ in 0..<16 {
                let middle = (low + high) / 2
                if bounded.reduce(CGFloat.zero, { $0 + min($1, middle) }) <= budget { low = middle }
                else { high = middle }
            }
            slots = bounded.map { min($0, low) }
        }
        let pad = max(0, width - gaps - slots.reduce(0, +)) / CGFloat(slots.count + 1)
        var cursor = left + pad
        return slots.map { slot in
            defer { cursor += slot + gap + pad }
            return Slot(x: cursor + slot / 2, width: slot)
        }
    }

    static func lift(top: CGFloat, bottom: CGFloat) -> CGFloat { StackRigGeometry(bottomR: bottom, topR: top).lift }

    /// Clip the normal handle zones at the middle of the gap. Both bodies retain
    /// separate targets even when their lanterns and hulls overlap visually.
    static func handle(at point: CGPoint, top: CGPoint, topRadius: CGFloat,
                       bottom: CGPoint, bottomRadius: CGFloat) -> Bool? {
        let divider = (top.y + bottom.y) / 2
        let isTop = point.y < divider
        let center = isTop ? top : bottom
        let radius = isTop ? topRadius : bottomRadius
        let halfWidth = max(13, radius + 5)
        let upper = isTop ? center.y - max(16, radius * 1.9) : divider
        let lower = isTop ? divider : center.y + max(10, radius * 0.9)
        guard abs(point.x - center.x) <= halfWidth, point.y >= upper, point.y < lower else { return nil }
        return isTop
    }
}
