import Foundation
import CoreGraphics
import CoreText
import AppKit

/// A tiny SVG subset — exactly what MathJax's SVG output uses — parsed into a
/// tree that can be drawn as true vectors into any CGContext (screen or PDF).
final class SVGNode {
    enum Kind { case svg, g, path, rect, line, text, other }

    let kind: Kind
    var attrs: [String: String]
    var children: [SVGNode] = []
    var text = ""
    var path: CGPath?
    var transform: CGAffineTransform = .identity
    var viewBox: CGRect?

    init(kind: Kind, attrs: [String: String]) {
        self.kind = kind
        self.attrs = attrs
    }

    func firstError() -> String? {
        if attrs["data-mml-node"] == "merror" {
            if let t = attrs["data-mjx-error"] ?? attrs["title"], !t.isEmpty { return t }
            return "Could not typeset this formula."
        }
        for c in children { if let e = c.firstError() { return e } }
        return nil
    }

    func num(_ key: String) -> CGFloat {
        guard let s = attrs[key] else { return 0 }
        return SVGParser.number(s)
    }
}

enum SVGParser {
    static func parse(_ svg: String) -> SVGNode? {
        guard let data = svg.data(using: .utf8) else { return nil }
        let delegate = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse() else { return nil }
        return delegate.root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: SVGNode?
        var stack: [SVGNode] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            let kind: SVGNode.Kind
            switch name {
            case "svg": kind = .svg
            case "g": kind = .g
            case "path": kind = .path
            case "rect": kind = .rect
            case "line": kind = .line
            case "text": kind = .text
            default: kind = .other
            }
            let node = SVGNode(kind: kind, attrs: attributes)
            if let t = attributes["transform"] { node.transform = SVGParser.transform(t) }
            if let vb = attributes["viewBox"] {
                let n = SVGParser.numbers(vb)
                if n.count == 4 { node.viewBox = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) }
            }
            if kind == .path, let d = attributes["d"] { node.path = SVGParser.path(d) }
            if let parent = stack.last { parent.children.append(node) } else { root = node }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if let top = stack.last, top.kind == .text { top.text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
            _ = stack.popLast()
        }
    }

    // MARK: Numbers & transforms

    static func number(_ s: String) -> CGFloat {
        var t = s.trimmingCharacters(in: .whitespaces)
        for unit in ["px", "ex", "em", "pt"] where t.hasSuffix(unit) { t.removeLast(unit.count) }
        return CGFloat(Double(t) ?? 0)
    }

    static func numbers(_ s: String) -> [CGFloat] {
        var out: [CGFloat] = []
        var scanner = NumberScanner(Array(s.utf8))
        while let v = scanner.next() { out.append(v) }
        return out
    }

    static func transform(_ s: String) -> CGAffineTransform {
        var result = CGAffineTransform.identity
        var rest = Substring(s)
        while let open = rest.firstIndex(of: "("), let close = rest.firstIndex(of: ")") {
            let name = rest[..<open].trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
            let args = numbers(String(rest[rest.index(after: open)..<close]))
            var t = CGAffineTransform.identity
            switch name {
            case "translate":
                t = CGAffineTransform(translationX: args.first ?? 0, y: args.count > 1 ? args[1] : 0)
            case "scale":
                let sx = args.first ?? 1
                t = CGAffineTransform(scaleX: sx, y: args.count > 1 ? args[1] : sx)
            case "matrix" where args.count == 6:
                t = CGAffineTransform(a: args[0], b: args[1], c: args[2], d: args[3], tx: args[4], ty: args[5])
            case "rotate":
                let a = (args.first ?? 0) * .pi / 180
                if args.count == 3 {
                    t = CGAffineTransform(translationX: args[1], y: args[2]).rotated(by: a).translatedBy(x: -args[1], y: -args[2])
                } else {
                    t = CGAffineTransform(rotationAngle: a)
                }
            case "skewX":
                t = CGAffineTransform(a: 1, b: 0, c: tan((args.first ?? 0) * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY":
                t = CGAffineTransform(a: 1, b: tan((args.first ?? 0) * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default: break
            }
            // SVG applies the list left to right as nested coordinate systems.
            result = t.concatenating(result)
            rest = rest[rest.index(after: close)...]
        }
        return result
    }

    // MARK: Path data

    static func path(_ d: String) -> CGPath {
        let p = CGMutablePath()
        let bytes = Array(d.utf8)
        var i = 0
        var cmd: UInt8 = 0
        var cur = CGPoint.zero, start = CGPoint.zero
        var lastCtrl: CGPoint? = nil      // for S
        var lastQuad: CGPoint? = nil      // for T
        var scanner = NumberScanner(bytes)

        func isCmd(_ c: UInt8) -> Bool {
            switch c { case 65...90, 97...122: return c != 101 && c != 69 // not e/E
            default: return false }
        }

        while true {
            // Skip separators and read a command letter if present.
            while i < bytes.count, bytes[i] == 32 || bytes[i] == 44 || bytes[i] == 10 || bytes[i] == 9 || bytes[i] == 13 { i += 1 }
            if i >= bytes.count { break }
            let loopStart = i
            var readCommand = false
            if isCmd(bytes[i]) { cmd = bytes[i]; i += 1; readCommand = true }
            scanner.pos = i
            func n() -> CGFloat { scanner.next() ?? 0 }
            let rel = cmd >= 97
            let base = rel ? cur : .zero
            switch cmd | 0x20 { // lowercase
            case 109: // m
                let pt = CGPoint(x: base.x + n(), y: base.y + n())
                p.move(to: pt); cur = pt; start = pt
                cmd = rel ? 108 : 76 // implicit lineto
                lastCtrl = nil; lastQuad = nil
            case 108: // l
                let pt = CGPoint(x: base.x + n(), y: base.y + n())
                p.addLine(to: pt); cur = pt; lastCtrl = nil; lastQuad = nil
            case 104: // h
                let x = (rel ? cur.x : 0) + n()
                cur = CGPoint(x: x, y: cur.y); p.addLine(to: cur); lastCtrl = nil; lastQuad = nil
            case 118: // v
                let y = (rel ? cur.y : 0) + n()
                cur = CGPoint(x: cur.x, y: y); p.addLine(to: cur); lastCtrl = nil; lastQuad = nil
            case 99: // c
                let c1 = CGPoint(x: base.x + n(), y: base.y + n())
                let c2 = CGPoint(x: base.x + n(), y: base.y + n())
                let pt = CGPoint(x: base.x + n(), y: base.y + n())
                p.addCurve(to: pt, control1: c1, control2: c2); cur = pt; lastCtrl = c2; lastQuad = nil
            case 115: // s
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = CGPoint(x: base.x + n(), y: base.y + n())
                let pt = CGPoint(x: base.x + n(), y: base.y + n())
                p.addCurve(to: pt, control1: c1, control2: c2); cur = pt; lastCtrl = c2; lastQuad = nil
            case 113: // q
                let c = CGPoint(x: base.x + n(), y: base.y + n())
                let pt = CGPoint(x: base.x + n(), y: base.y + n())
                p.addQuadCurve(to: pt, control: c); cur = pt; lastQuad = c; lastCtrl = nil
            case 116: // t
                let c = lastQuad.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let pt = CGPoint(x: base.x + n(), y: base.y + n())
                p.addQuadCurve(to: pt, control: c); cur = pt; lastQuad = c; lastCtrl = nil
            case 97: // a — approximate arcs by a line (MathJax glyphs don't use them)
                _ = n(); _ = n(); _ = n(); _ = n(); _ = n()
                let pt = CGPoint(x: base.x + n(), y: base.y + n())
                p.addLine(to: pt); cur = pt; lastCtrl = nil; lastQuad = nil
            case 122: // z
                p.closeSubpath(); cur = start; lastCtrl = nil; lastQuad = nil
            default:
                break
            }
            i = max(i, scanner.pos)
            if i == loopStart && !readCommand { i += 1 } // never stall on junk
        }
        return p
    }

    struct NumberScanner {
        let b: [UInt8]
        var pos = 0
        init(_ b: [UInt8]) { self.b = b }

        mutating func next() -> CGFloat? {
            while pos < b.count, b[pos] == 32 || b[pos] == 44 || b[pos] == 10 || b[pos] == 9 || b[pos] == 13 { pos += 1 }
            guard pos < b.count else { return nil }
            let startPos = pos
            if b[pos] == 43 || b[pos] == 45 { pos += 1 }
            var sawDot = false, sawDigit = false
            while pos < b.count {
                let c = b[pos]
                if c >= 48 && c <= 57 { sawDigit = true; pos += 1 }
                else if c == 46 && !sawDot { sawDot = true; pos += 1 }
                else { break }
            }
            if pos < b.count, sawDigit, b[pos] == 101 || b[pos] == 69 {
                var p2 = pos + 1
                if p2 < b.count, b[p2] == 43 || b[p2] == 45 { p2 += 1 }
                if p2 < b.count, b[p2] >= 48 && b[p2] <= 57 {
                    pos = p2
                    while pos < b.count, b[pos] >= 48 && b[pos] <= 57 { pos += 1 }
                }
            }
            guard sawDigit else { pos = startPos; return nil }
            return CGFloat(Double(String(decoding: b[startPos..<pos], as: UTF8.self)) ?? 0)
        }
    }
}

// MARK: - Drawing

enum SVGRenderer {
    /// Draws a formula with its baseline-left corner at `origin` in a y-up
    /// context, at `scale` points per MathJax unit.
    static func draw(_ g: MathGraphic, in ctx: CGContext, origin: CGPoint, scale: CGFloat, ink: CGColor) {
        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: scale, y: -scale) // SVG is y-down
        var state = Style(fill: ink, stroke: nil, strokeWidth: 0, ink: ink)
        for child in g.root.children { draw(child, ctx, &state) }
        ctx.restoreGState()
    }

    struct Style {
        var fill: CGColor?
        var stroke: CGColor?
        var strokeWidth: CGFloat
        let ink: CGColor
    }

    private static func draw(_ node: SVGNode, _ ctx: CGContext, _ inherited: inout Style) {
        var style = inherited
        if let f = node.attrs["fill"] { style.fill = color(f, ink: style.ink) }
        if let s = node.attrs["stroke"] { style.stroke = color(s, ink: style.ink) }
        if let w = node.attrs["stroke-width"] { style.strokeWidth = SVGParser.number(w) }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        if node.transform != .identity { ctx.concatenate(node.transform) }

        switch node.kind {
        case .svg:
            // Nested viewport (used for tables, stretchy pieces, etc.).
            ctx.translateBy(x: node.num("x"), y: node.num("y"))
            if let vb = node.viewBox {
                let w = node.attrs["width"].map(SVGParser.number) ?? vb.width
                let h = node.attrs["height"].map(SVGParser.number) ?? vb.height
                if vb.width > 0, vb.height > 0, node.attrs["width"]?.hasSuffix("ex") != true {
                    ctx.scaleBy(x: w / vb.width, y: h / vb.height)
                }
                ctx.translateBy(x: -vb.minX, y: -vb.minY)
            }
            for c in node.children { draw(c, ctx, &style) }
        case .g, .other:
            for c in node.children { draw(c, ctx, &style) }
        case .path:
            guard let p = node.path else { return }
            fillOrStroke(p, ctx, style)
        case .rect:
            let r = CGRect(x: node.num("x"), y: node.num("y"), width: node.num("width"), height: node.num("height"))
            fillOrStroke(CGPath(rect: r, transform: nil), ctx, style)
        case .line:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: node.num("x1"), y: node.num("y1")))
            p.addLine(to: CGPoint(x: node.num("x2"), y: node.num("y2")))
            ctx.addPath(p)
            ctx.setStrokeColor(style.stroke ?? style.fill ?? style.ink)
            ctx.setLineWidth(max(style.strokeWidth, 1))
            ctx.strokePath()
        case .text:
            drawText(node, ctx, style)
        }
    }

    private static func fillOrStroke(_ p: CGPath, _ ctx: CGContext, _ style: Style) {
        if let f = style.fill {
            ctx.addPath(p)
            ctx.setFillColor(f)
            ctx.fillPath()
        }
        if let s = style.stroke, style.strokeWidth > 0, style.fill == nil {
            ctx.addPath(p)
            ctx.setStrokeColor(s)
            ctx.setLineWidth(style.strokeWidth)
            ctx.strokePath()
        }
    }

    private static func drawText(_ node: SVGNode, _ ctx: CGContext, _ style: Style) {
        let size = max(1, node.attrs["font-size"].map(SVGParser.number) ?? 1000)
        let italic = node.attrs["font-style"] == "italic"
        let bold = (node.attrs["font-weight"] ?? "") == "bold"
        let font = Fonts.text(size: size, bold: bold, italic: italic)
        let attr = NSAttributedString(string: node.text, attributes: [
            .font: font,
            ctColorKey: style.fill ?? style.ink,
        ])
        let line = CTLineCreateWithAttributedString(attr)
        // Local coordinates here are y-down (MathJax flips text back); undo for CoreText.
        GlyphPainter.draw(line, at: CGPoint(x: node.num("x"), y: node.num("y")), in: ctx,
                          fallback: style.fill ?? style.ink, flipped: true)
    }

    private static let named: [String: (CGFloat, CGFloat, CGFloat)] = [
        "black": (0, 0, 0), "white": (1, 1, 1), "red": (0.85, 0.1, 0.1), "green": (0.1, 0.55, 0.15),
        "blue": (0.1, 0.3, 0.85), "cyan": (0, 0.65, 0.75), "magenta": (0.8, 0.1, 0.65), "yellow": (0.85, 0.7, 0),
        "orange": (0.95, 0.5, 0), "purple": (0.5, 0.15, 0.6), "brown": (0.55, 0.3, 0.1), "gray": (0.5, 0.5, 0.5),
        "grey": (0.5, 0.5, 0.5), "darkgray": (0.3, 0.3, 0.3), "lightgray": (0.75, 0.75, 0.75), "violet": (0.55, 0.2, 0.8),
        "teal": (0, 0.5, 0.5), "olive": (0.5, 0.5, 0), "lime": (0.5, 0.85, 0), "pink": (0.95, 0.5, 0.65),
    ]

    static func color(_ s: String, ink: CGColor) -> CGColor? {
        let v = s.trimmingCharacters(in: .whitespaces).lowercased()
        if v == "none" || v == "transparent" { return nil }
        if v == "currentcolor" { return ink }
        if let c = named[v] { return CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1) }
        if v.hasPrefix("#") {
            var hex = String(v.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            if hex.count == 6, let n = UInt32(hex, radix: 16) {
                return CGColor(srgbRed: CGFloat((n >> 16) & 0xff) / 255, green: CGFloat((n >> 8) & 0xff) / 255,
                               blue: CGFloat(n & 0xff) / 255, alpha: 1)
            }
        }
        if v.hasPrefix("rgb") {
            let n = SVGParser.numbers(v)
            if n.count >= 3 {
                let scale: CGFloat = (n[0] > 1 || n[1] > 1 || n[2] > 1) ? 255 : 1
                return CGColor(srgbRed: n[0] / scale, green: n[1] / scale, blue: n[2] / scale, alpha: 1)
            }
        }
        return ink
    }
}
