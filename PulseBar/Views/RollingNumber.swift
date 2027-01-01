import AppKit
import SwiftUI

/// Draws a value whose digits roll to their new number, like an odometer.
///
/// Each digit is a layer showing one row of a tall 0–9 strip, and Core Animation
/// slides the strip in the render server. `.contentTransition(.numericText())`
/// looks similar but makes SwiftUI redraw the dashboard on the CPU every frame.
struct RollingNumber: NSViewRepresentable {
    let text: String
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func font(size: CGFloat) -> NSFont {
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    func makeNSView(context: Context) -> RollingNumberView { RollingNumberView() }

    func updateNSView(_ view: RollingNumberView, context: Context) {
        // Resolved here because glass can give its content another color scheme.
        let color = Color.primary.resolve(in: context.environment).cgColor
        view.show(text, size: size, color: color, animated: !reduceMotion)
    }
}

final class RollingNumberView: NSView {
    private static let duration: CFTimeInterval = 0.35

    /// One character. Matched from the right, so units stay units when a digit is added.
    private final class Slot {
        let clip = CALayer()
        let content = CALayer()
        var character: Character?

        init() {
            clip.masksToBounds = true
            content.anchorPoint = .zero
            clip.addSublayer(content)
        }
    }

    private let row = CALayer()
    private var slots: [Slot] = []
    private var text = ""
    private var size: CGFloat = 0
    private var color: CGColor?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        row.anchorPoint = .zero
        layer?.addSublayer(row)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Purely visual: clicks and tooltips belong to the tile.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        render(animated: false)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        render(animated: false)
    }

    func show(_ text: String, size: CGFloat, color: CGColor, animated: Bool) {
        guard text != self.text || size != self.size || color != self.color else { return }
        // Roll only for a new number, not on first display or a color change.
        let rolls = animated && !self.text.isEmpty && size == self.size && window != nil
        self.text = text
        self.size = size
        self.color = color
        render(animated: rolls)
    }

    private func render(animated: Bool) {
        guard let color, !text.isEmpty else { return }
        let glyphs = GlyphImages.shared(size: size, color: color, scale: window?.backingScaleFactor ?? 2)
        let characters = Array(text)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        while slots.count > characters.count { slots.removeLast().clip.removeFromSuperlayer() }
        while slots.count < characters.count {
            let slot = Slot()
            row.addSublayer(slot.clip)
            slots.append(slot)
        }

        var x: CGFloat = 0
        for (index, character) in characters.enumerated() {
            let slot = slots[characters.count - 1 - index]
            let image = glyphs.image(for: character)
            slot.clip.frame = CGRect(x: x, y: 0, width: image.cell.width, height: image.cell.height)
            x += image.advance

            slot.content.contents = image.image
            slot.content.bounds = CGRect(origin: .zero, size: image.size)
            let digit = character.wholeNumberValue
            let y = digit.map { -CGFloat(DigitStrip.restingRow(for: $0)) * image.cell.height } ?? 0
            slot.content.position = CGPoint(x: 0, y: y)

            if character != slot.character {
                slot.content.removeAnimation(forKey: "roll")
                if animated, let digit, let old = slot.character?.wholeNumberValue {
                    let roll = CABasicAnimation(keyPath: "position.y")
                    roll.fromValue = y + CGFloat(DigitStrip.steps(from: old, to: digit)) * image.cell.height
                    roll.toValue = y
                    roll.duration = Self.duration
                    roll.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                    slot.content.add(roll, forKey: "roll")
                }
                slot.character = character
            }
        }

        // Shrink rather than spill out of a narrow tile.
        let fit = bounds.width > 0 && x > bounds.width + 0.5 ? bounds.width / x : 1
        row.setAffineTransform(CGAffineTransform(scaleX: fit, y: fit))
        // At full size the cell and the text share their bottom edge, so baselines match.
        row.position = CGPoint(x: 0, y: fit < 1 ? (bounds.height - glyphs.lineHeight * fit) / 2 : 0)
    }
}

/// Row layout of the digit strip: 0–9 repeated, so 9 → 0 rolls one step forward
/// instead of back through every digit.
enum DigitStrip {
    static let rows = 25

    static func digit(inRow row: Int) -> Int { row % 10 }

    /// The middle copy, with at least five rows on either side.
    static func restingRow(for digit: Int) -> Int { digit + 10 }

    /// Signed number of rows to travel, the short way round (-4...5).
    static func steps(from old: Int, to new: Int) -> Int {
        let forward = (new - old + 10) % 10
        return forward > 5 ? forward - 10 : forward
    }
}

/// Glyph bitmaps for one size, color and scale, shared by every number that uses them.
@MainActor
private final class GlyphImages {
    struct Glyph {
        let image: CGImage?
        /// Full image: one cell, or the whole strip for digits.
        let size: CGSize
        let cell: CGSize
        let advance: CGFloat
    }

    private struct Key: Hashable {
        let size: CGFloat
        let color: CGColor
        let scale: CGFloat
    }

    private static var cache: [Key: GlyphImages] = [:]

    static func shared(size: CGFloat, color: CGColor, scale: CGFloat) -> GlyphImages {
        let key = Key(size: size, color: color, scale: scale)
        if let hit = cache[key] { return hit }
        // Two sizes in light and dark; anything beyond that is stale.
        if cache.count >= 6 { cache.removeAll() }
        let images = GlyphImages(key)
        cache[key] = images
        return images
    }

    let lineHeight: CGFloat
    /// Whole points, like SwiftUI's text, so glyphs stay sharp.
    private let baseline: CGFloat
    private let key: Key
    private let font: NSFont
    private var glyphs: [Character: Glyph] = [:]
    private lazy var strip: Glyph = draw((0..<DigitStrip.rows).map { String(DigitStrip.digit(inRow: $0)) })

    private init(_ key: Key) {
        self.key = key
        font = RollingNumber.font(size: key.size)
        baseline = ceil(-font.descender)
        lineHeight = ceil(font.ascender) + baseline
    }

    func image(for character: Character) -> Glyph {
        if character.isASCII, character.isNumber { return strip }
        if let hit = glyphs[character] { return hit }
        let glyph = draw([String(character)])
        glyphs[character] = glyph
        return glyph
    }

    /// Draws `rows` from the bottom up, one line each.
    private func draw(_ rows: [String]) -> Glyph {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: key.color) ?? .labelColor
        ]
        let advance = (rows[0] as NSString).size(withAttributes: attributes).width
        let cell = CGSize(width: ceil(advance), height: lineHeight)
        let size = CGSize(width: cell.width, height: lineHeight * CGFloat(rows.count))

        guard let context = CGContext(
            data: nil,
            width: Int(size.width * key.scale),
            height: Int(size.height * key.scale),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return Glyph(image: nil, size: size, cell: cell, advance: advance) }
        context.scaleBy(x: key.scale, y: key.scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, text) in rows.enumerated() {
            // Without line-fragment options the rect's origin is the baseline.
            (text as NSString).draw(
                with: CGRect(x: 0, y: CGFloat(index) * lineHeight + baseline, width: cell.width, height: lineHeight),
                options: [],
                attributes: attributes
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        return Glyph(image: context.makeImage(), size: size, cell: cell, advance: advance)
    }
}
