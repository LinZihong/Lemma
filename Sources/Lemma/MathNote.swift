import AppKit
import PDFKit

/// Lemma's colours. A comment has one colour, shared by its highlight on the
/// page and its card; the one interface accent is a deep rubric red.
enum Palette {
    static let ink = CGColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1)
    static let faint = CGColor(srgbRed: 0.50, green: 0.50, blue: 0.52, alpha: 1)
    static let rubric = NSColor(srgbRed: 0.66, green: 0.20, blue: 0.16, alpha: 1)
    /// The rubric, adapted for chrome in dark mode.
    static let rubricUI = NSColor(name: "LemmaRubric") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.93, green: 0.42, blue: 0.36, alpha: 1)
            : NSColor(srgbRed: 0.66, green: 0.20, blue: 0.16, alpha: 1)
    }
}

enum NoteColor: String, CaseIterable {
    case yellow, green, blue, pink, purple

    var title: String {
        switch self {
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .blue: return "Blue"
        case .pink: return "Pink"
        case .purple: return "Purple"
        }
    }

    /// The saturated hue: swatches, sticky-note icons, card edges.
    var accent: NSColor {
        switch self {
        case .yellow: return NSColor(srgbRed: 0.93, green: 0.72, blue: 0.10, alpha: 1)
        case .green: return NSColor(srgbRed: 0.40, green: 0.70, blue: 0.33, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.27, green: 0.53, blue: 0.93, alpha: 1)
        case .pink: return NSColor(srgbRed: 0.91, green: 0.38, blue: 0.53, alpha: 1)
        case .purple: return NSColor(srgbRed: 0.60, green: 0.42, blue: 0.88, alpha: 1)
        }
    }

    /// The highlight on the page: an opaque pastel (the tint laid over white paper), as
    /// Preview stores its highlight colours. PDF keeps no alpha in a highlight's colour, so
    /// an opaque colour looks the same live, after reopening and in other readers; PDFKit
    /// also draws the note icon in this colour.
    var highlight: NSColor {
        let (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat)
        switch self {
        case .yellow: (r, g, b, a) = (1.0, 0.86, 0.30, 0.45)
        case .green: (r, g, b, a) = (0.55, 0.84, 0.45, 0.40)
        case .blue: (r, g, b, a) = (0.45, 0.68, 1.0, 0.38)
        case .pink: (r, g, b, a) = (1.0, 0.55, 0.68, 0.38)
        case .purple: (r, g, b, a) = (0.74, 0.58, 1.0, 0.38)
        }
        return NSColor(srgbRed: 1 - a * (1 - r), green: 1 - a * (1 - g), blue: 1 - a * (1 - b), alpha: 1)
    }

    /// The card: the same hue, very light, so a card visibly belongs to its highlight.
    var cardFill: CGColor {
        let a = accent.usingColorSpace(.sRGB)!
        let t: CGFloat = self == .yellow ? 0.16 : 0.10
        return CGColor(srgbRed: 1 - t * (1 - a.redComponent), green: 1 - t * (1 - a.greenComponent),
                       blue: 1 - t * (1 - a.blueComponent), alpha: 1)
    }

    var cardEdge: CGColor { accent.withAlphaComponent(0.38).cgColor }

    /// The closest of Lemma's colours to an annotation colour from another app.
    static func nearest(to color: NSColor?) -> NoteColor {
        guard let c = color?.usingColorSpace(.sRGB) else { return .yellow }
        // Black, grey or white (a note with no real colour) reads as the default yellow.
        if c.saturationComponent < 0.12 { return .yellow }
        var best = NoteColor.yellow, dist = CGFloat.infinity
        for n in allCases {
            for ref in [n.accent, n.highlight] {
                guard let a = ref.usingColorSpace(.sRGB) else { continue }
                let d = pow(a.redComponent - c.redComponent, 2) + pow(a.greenComponent - c.greenComponent, 2)
                    + pow(a.blueComponent - c.blueComponent, 2)
                if d < dist { dist = d; best = n }
            }
        }
        return best
    }
}

/// How a typeset comment card looks, on screen and in a reading copy.
/// The small point on a card that reaches toward its note's icon (page space).
struct CardTail: Equatable {
    enum Edge { case left, right, top, bottom }
    var edge: Edge
    var tip: CGPoint
    static let halfWidth: CGFloat = 4.5
    /// How far a card may sit from its icon and still reach toward it.
    static let reach: CGFloat = 9

    /// The point toward the first anchor (the icon, then the passage's lines) that the card sits
    /// right beside, if any; nil when the card has been moved away.
    static func toward(_ anchors: [CGRect], from card: CGRect) -> CardTail? {
        let inset = CardStyle.radius + halfWidth + 1.5
        for a in anchors {
            // Overlap along the edge, kept clear of the corners (a one-letter card has only its middle).
            let side = min(inset, card.width / 2)
            let xs = (max(a.minX, card.minX + side), min(a.maxX, card.maxX - side))
            let ys = (max(a.minY, card.minY + inset), min(a.maxY, card.maxY - inset))
            let tipLen: (CGFloat) -> CGFloat = { gap in min(gap - 1.5, 6.5) }
            if ys.0 <= ys.1 {
                let y = min(max(a.midY, ys.0), ys.1)
                let gl = card.minX - a.maxX, gr = a.minX - card.maxX
                if gl >= 3 && gl <= reach { return CardTail(edge: .left, tip: CGPoint(x: card.minX - tipLen(gl), y: y)) }
                if gr >= 3 && gr <= reach { return CardTail(edge: .right, tip: CGPoint(x: card.maxX + tipLen(gr), y: y)) }
            }
            if xs.0 <= xs.1 {
                let x = min(max(a.midX, xs.0), xs.1)
                let gt = a.minY - card.maxY, gb = card.minY - a.maxY
                if gt >= 3 && gt <= reach { return CardTail(edge: .top, tip: CGPoint(x: x, y: card.maxY + tipLen(gt))) }
                if gb >= 3 && gb <= reach { return CardTail(edge: .bottom, tip: CGPoint(x: x, y: card.minY - tipLen(gb))) }
            }
        }
        return nil
    }
}

enum CardStyle {
    static let padX: CGFloat = 7
    static let padY: CGFloat = 6
    static let radius: CGFloat = 4
    /// Taken off the bottom, in em: the eye measures from the last baseline, not from the
    /// descenders below it, so equal margins look wider at the bottom.
    static let bottomTrim: CGFloat = 0.12

    static func authorLine(_ author: String?, fontSize: CGFloat) -> CTLine? {
        guard let author, !author.isEmpty else { return nil }
        return CTLineCreateWithAttributedString(NSAttributedString(string: author, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize * 0.78, weight: .semibold), ctColorKey: Palette.faint,
        ]))
    }

    static func size(for layout: NoteLayout, author: String?, fontSize: CGFloat) -> CGSize {
        let content = layout.isEmpty || layout.size == .zero ? CGSize(width: fontSize * 6, height: fontSize * 1.2) : layout.size
        var w = content.width, h = content.height - layout.topSlack
        if let line = authorLine(author, fontSize: fontSize) {
            w = max(w, CTLineGetTypographicBounds(line, nil, nil, nil))
            h += fontSize * 1.15
        }
        return CGSize(width: ceil(w + 2 * padX), height: ceil(h + 2 * padY - bottomTrim * fontSize))
    }

    /// The card's outline: a rounded rectangle, with a small soft point reaching toward its
    /// note's icon when the card sits right beside it.
    static func outline(_ rect: CGRect, tail: CardTail?, radius r: CGFloat = radius) -> CGPath {
        guard let tail else { return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil) }
        let p = CGMutablePath()
        let hw = CardTail.halfWidth
        func point(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) {
            // The base meets the edge with a soft curve, and the point itself is rounded.
            p.addLine(to: a)
            p.addArc(tangent1End: b, tangent2End: c, radius: 1.6)
            p.addLine(to: c)
        }
        let t = tail.tip
        p.move(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        if tail.edge == .top { point(CGPoint(x: t.x - hw, y: rect.maxY), t, CGPoint(x: t.x + hw, y: rect.maxY)) }
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: r)
        if tail.edge == .right { point(CGPoint(x: rect.maxX, y: t.y + hw), t, CGPoint(x: rect.maxX, y: t.y - hw)) }
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: r)
        if tail.edge == .bottom { point(CGPoint(x: t.x + hw, y: rect.minY), t, CGPoint(x: t.x - hw, y: rect.minY)) }
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: r)
        if tail.edge == .left { point(CGPoint(x: rect.minX, y: t.y - hw), t, CGPoint(x: rect.minX, y: t.y + hw)) }
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: r)
        p.closeSubpath()
        return p
    }

    static func draw(layout: NoteLayout, color: NoteColor, author: String?, in ctx: CGContext, rect: CGRect,
                     fontSize: CGFloat, tail: CardTail? = nil) {
        ctx.saveGState()
        let path = outline(rect.insetBy(dx: 0.25, dy: 0.25), tail: tail)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.setFillColor(color.cardFill)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(color.cardEdge)
        ctx.setLineWidth(0.6)
        ctx.strokePath()
        var top = rect.maxY - padY
        if let line = authorLine(author, fontSize: fontSize) {
            GlyphPainter.draw(line, at: CGPoint(x: rect.minX + padX, y: top - fontSize * 0.6), in: ctx, fallback: Palette.faint)
            top -= fontSize * 1.15
        }
        if layout.isEmpty {
            let attr = NSAttributedString(string: "Empty note", attributes: [
                .font: Fonts.text(size: fontSize, italic: true), ctColorKey: Palette.faint,
            ])
            GlyphPainter.draw(CTLineCreateWithAttributedString(attr), at: CGPoint(x: rect.minX + padX, y: top - fontSize * 0.9),
                              in: ctx, fallback: Palette.faint)
        } else {
            layout.draw(in: ctx, topLeft: CGPoint(x: rect.minX + padX, y: top + layout.topSlack), ink: Palette.ink)
        }
        ctx.restoreGState()
    }
}

/// A typeset card baked into a PDF as a Stamp's appearance: used only for
/// reading copies, where a comment should be readable without clicking.
final class BakedCard: PDFAnnotation {
    private let layout: NoteLayout
    private let tint: NoteColor
    private let author: String?
    private let fontSize: CGFloat

    init(layout: NoteLayout, color: NoteColor, author: String?, fontSize: CGFloat, topLeft: CGPoint, source: String) {
        self.layout = layout
        self.tint = color
        self.author = author
        self.fontSize = fontSize
        let size = CardStyle.size(for: layout, author: author, fontSize: fontSize)
        super.init(bounds: CGRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height),
                   forType: .stamp, withProperties: nil)
        contents = source
        shouldPrint = true
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        CardStyle.draw(layout: layout, color: tint, author: author, in: context, rect: bounds, fontSize: fontSize)
    }
}

extension Notification.Name {
    static let lemmaNotesChanged = Notification.Name("LemmaNotesChanged")
    static let lemmaSettingsChanged = Notification.Name("LemmaSettingsChanged")
}
