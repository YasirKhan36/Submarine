import AppKit
import CoreText

struct BuoyTitle: Equatable {
    let lines: [String]
    let width: CGFloat
    let lineHeight: CGFloat
    var height: CGFloat { CGFloat(lines.count) * lineHeight }

    @MainActor init(_ title: String, width: CGFloat, font: NSFont) {
        let clean = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let string = clean as NSString
        let text = NSAttributedString(string: clean, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        let textWidth = max(1, width - 2) // Art.textWidth includes two points of rendering allowance.
        var lines: [String] = []
        var start = 0
        while start < string.length && lines.count < 3 {
            var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(textWidth))
            if count == 0 { count = string.rangeOfComposedCharacterSequence(at: start).length }
            if lines.count == 2 && start + count < string.length {
                lines.append(Art.truncate(string.substring(from: start), maxWidth: width, font: font).text)
                break
            }
            let line = string.substring(with: NSRange(location: start, length: count)).trimmingCharacters(in: .whitespaces)
            lines.append(line)
            start += count
            while start < string.length && string.character(at: start) == 32 { start += 1 }
        }
        self.lines = lines.isEmpty ? [""] : lines
        self.width = self.lines.map { Art.textWidth($0, font: font) }.max() ?? 0
        lineHeight = ceil(font.ascender - font.descender) + 1
    }
}

enum BuoyLayout {
    struct Slot { let x: CGFloat; let width: CGFloat }

    static let bodyScale: CGFloat = 0.85
    static let titleGap: CGFloat = 4
    static func titleTop(radius: CGFloat) -> CGFloat { radius * 1.02 + 4 }

    /// Water-fill slot widths so long titles share the remaining space. A pair supplies
    /// a single desired width (its wider title), and both titles get that same slot.
    static func row(wants: [CGFloat], left: CGFloat, width: CGFloat, cap: CGFloat, gap: CGFloat) -> [Slot] {
        guard !wants.isEmpty else { return [] }
        let gaps = CGFloat(wants.count - 1) * gap
        let budget = max(CGFloat(wants.count) * 24, width - gaps)
        let bounded = wants.map { min(cap, max(24, $0)) }
        let slots: [CGFloat]
        if bounded.reduce(0, +) <= budget {
            slots = bounded
        } else {
            var low: CGFloat = 24, high = cap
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

    static func lift(top: CGFloat, bottom: CGFloat) -> CGFloat { max(29, (top + bottom) * 1.23 + 6) }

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

/// Dwell while held over a second buoy. Movement beyond the slop starts a new hold.
struct BuoyStackHold {
    static let duration: TimeInterval = 0.42
    let target: Thing
    let anchor: CGPoint
    let began: TimeInterval

    func matches(_ id: UUID, at point: CGPoint) -> Bool {
        id == target.id && hypot(point.x - anchor.x, point.y - anchor.y) <= 5
    }

    func progress(at now: TimeInterval) -> CGFloat {
        min(1, max(0, (now - began) / Self.duration))
    }
}
