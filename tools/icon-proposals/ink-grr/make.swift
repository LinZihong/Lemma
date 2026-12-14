// Lemma icon proposal "ink-grr": an original, hand-inked homage to the
// Grothendieck-Riemann-Roch square on a cream notebook sheet, with scratchy
// ink grass and one small imp (our own design) poking the diagram with a hay
// fork. A Liquid Glass rim and sheen give the macOS 26 tile feel; a tiny amber
// Halmos tombstone closes the imp's exclamation.
// Usage: swift make.swift <fontsDir> <out.png>
import AppKit
import CoreText
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { print("usage: swift make.swift <fontsDir> <out.png>"); exit(1) }
let fontsDir = URL(fileURLWithPath: a[1])
let urls = try! FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "otf" }
CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)

let S: CGFloat = 1024
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// ---------- Deterministic randomness ----------
struct RNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        s = s &+ 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func u() -> CGFloat { CGFloat(Double(next() >> 11) / Double(1 << 53)) }
    mutating func r(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat { lo + (hi - lo) * u() }
}
var rng = RNG(1971)

// Smooth 1-D noise in [-1, 1]: a seeded sum of sines.
struct Wobble {
    var f: [CGFloat] = [], p: [CGFloat] = [], w: [CGFloat] = []
    init(_ g: inout RNG, base: CGFloat = 1) {
        for k in 0..<3 {
            f.append(base * CGFloat(k + 1) * g.r(0.8, 1.6))
            p.append(g.r(0, 2 * .pi))
            w.append(1 / CGFloat(k + 1))
        }
    }
    func at(_ t: CGFloat) -> CGFloat {
        var v: CGFloat = 0
        for k in 0..<3 { v += w[k] * sin(f[k] * t * 2 * .pi + p[k]) }
        return v / 1.83
    }
}

// ---------- Geometry helpers ----------
func add(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x + q.x, y: p.y + q.y) }
func sub(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x - q.x, y: p.y - q.y) }
func mul(_ p: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
func len(_ p: CGPoint) -> CGFloat { hypot(p.x, p.y) }
func norm(_ p: CGPoint) -> CGPoint { let l = max(len(p), 1e-6); return CGPoint(x: p.x / l, y: p.y / l) }
func cubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    let a0 = u * u * u, a1 = 3 * u * u * t, a2 = 3 * u * t * t, a3 = t * t * t
    let x = a0 * p0.x + a1 * p1.x + a2 * p2.x + a3 * p3.x
    let y = a0 * p0.y + a1 * p1.y + a2 * p2.y + a3 * p3.y
    return CGPoint(x: x, y: y)
}
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

let inkColor = rgb(0.10, 0.085, 0.075)
let amber = rgb(0.93, 0.60, 0.12)

// A variable-width, slightly wobbly ink stroke along a cubic Bezier.
// `prof` maps t in [0,1] to a width multiplier (pen pressure).
func inkStroke(_ ctx: CGContext, _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint,
               width: CGFloat, prof: (CGFloat) -> CGFloat = { t in 0.55 + 0.45 * sin(.pi * t) },
               jitter: CGFloat = 2.0, blot: Bool = false, color: NSColor = inkColor) {
    let n = 64
    let wc = Wobble(&rng, base: 1.3), ww = Wobble(&rng, base: 2.2)
    var left: [CGPoint] = [], right: [CGPoint] = []
    for i in 0...n {
        let t = CGFloat(i) / CGFloat(n)
        let c = cubic(p0, p1, p2, p3, t)
        let t0 = max(t - 0.01, 0), t1 = min(t + 0.01, 1)
        let d = norm(sub(cubic(p0, p1, p2, p3, t1), cubic(p0, p1, p2, p3, t0)))
        let nrm = CGPoint(x: -d.y, y: d.x)
        let cc = add(c, mul(nrm, jitter * wc.at(t)))
        let w = width * prof(t) * (1 + 0.16 * ww.at(t)) / 2
        left.append(add(cc, mul(nrm, w)))
        right.append(sub(cc, mul(nrm, w)))
    }
    let path = CGMutablePath()
    path.move(to: left[0])
    for q in left.dropFirst() { path.addLine(to: q) }
    for q in right.reversed() { path.addLine(to: q) }
    path.closeSubpath()
    ctx.setFillColor(color.cgColor)
    ctx.addPath(path)
    ctx.fillPath()
    // Round caps (filled separately so winding never punches holes).
    let w0 = width * prof(0) / 2, w1 = width * prof(1) / 2
    ctx.fillEllipse(in: CGRect(x: left[0].x / 2 + right[0].x / 2 - w0, y: left[0].y / 2 + right[0].y / 2 - w0, width: 2 * w0, height: 2 * w0))
    ctx.fillEllipse(in: CGRect(x: left[n].x / 2 + right[n].x / 2 - w1, y: left[n].y / 2 + right[n].y / 2 - w1, width: 2 * w1, height: 2 * w1))
    if blot {
        let r = width * rng.r(0.55, 0.75)
        ctx.addEllipse(in: CGRect(x: p0.x - r, y: p0.y - r * 0.92, width: 2 * r, height: 1.84 * r))
        ctx.fillPath()
    }
}
// Straight-ish stroke with a gentle bow.
func inkLine(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, width: CGFloat, bow: CGFloat = 0,
             prof: @escaping (CGFloat) -> CGFloat = { t in 0.62 + 0.38 * sin(.pi * t) }, jitter: CGFloat = 2, blot: Bool = false) {
    let d = sub(b, a)
    let nrm = norm(CGPoint(x: -d.y, y: d.x))
    let p1 = add(add(a, mul(d, 1.0 / 3)), mul(nrm, bow))
    let p2 = add(add(a, mul(d, 2.0 / 3)), mul(nrm, bow))
    inkStroke(ctx, a, p1, p2, b, width: width, prof: prof, jitter: jitter, blot: blot)
}
// A hand-drawn arrow: shaft with pressure, plus two curved barbs at the tip.
func inkArrow(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, width: CGFloat, bow: CGFloat, head: CGFloat) {
    inkLine(ctx, a, b, width: width, bow: bow, prof: { t in 0.86 + 0.14 * sin(.pi * t) - 0.12 * t }, jitter: 1.2, blot: false)
    let dir = norm(sub(b, a))
    for s in [CGFloat(1), -1] {
        let ang: CGFloat = 0.50 * s
        let back = CGPoint(x: -dir.x * cos(ang) + dir.y * sin(ang) * 1, y: -dir.y * cos(ang) - dir.x * sin(ang) * 1)
        let end = add(b, mul(back, head))
        let nrm = CGPoint(x: -back.y, y: back.x)
        let c1 = add(add(b, mul(back, head * 0.35)), mul(nrm, -4 * s))
        let c2 = add(add(b, mul(back, head * 0.7)), mul(nrm, -6 * s))
        inkStroke(ctx, b, c1, c2, end, width: width * 0.80, prof: { t in 1.0 - 0.70 * t }, jitter: 0.8)
    }
}

// ---------- Glyphs (Latin Modern), roughened to look pen-inked ----------
func glyphPath(_ s: String, font: String, size: CGFloat) -> CGPath {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    let name = CTFontCopyPostScriptName(f) as String
    precondition(name == font, "font \(font) not found, got \(name)")
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f]))
    let runs = CTLineGetGlyphRuns(line) as! [CTRun]
    let path = CGMutablePath()
    for run in runs {
        let attrs = CTRunGetAttributes(run) as NSDictionary
        let rf = attrs[kCTFontAttributeName] as! CTFont
        precondition((CTFontCopyPostScriptName(rf) as String) == font, "glyph fallback for \(s)")
        let n = CTRunGetGlyphCount(run)
        var gl = [CGGlyph](repeating: 0, count: n); var pos = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(location: 0, length: n), &gl)
        CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
        for i in 0..<n {
            if let gp = CTFontCreatePathForGlyph(rf, gl[i], nil) {
                path.addPath(gp, transform: CGAffineTransform(translationX: pos[i].x, y: pos[i].y))
            }
        }
    }
    return path
}
// Flatten (own subdivision) and displace outline points with smooth noise: wobbly pen edge.
func flattenPoints(_ p: CGPath) -> [[CGPoint]] {
    var polys: [[CGPoint]] = []
    var cur: [CGPoint] = []
    var last = CGPoint.zero, start = CGPoint.zero
    func dens(_ a: CGPoint, _ b: CGPoint) -> Int { max(4, min(40, Int(len(sub(b, a)) / 3))) }
    p.applyWithBlock { ep in
        let e = ep.pointee
        switch e.type {
        case .moveToPoint:
            if cur.count > 2 { polys.append(cur) }
            cur = [e.points[0]]; last = e.points[0]; start = last
        case .addLineToPoint:
            let q = e.points[0]
            let n = max(1, Int(len(sub(q, last)) / 6))
            for i in 1...n { let t = CGFloat(i) / CGFloat(n); cur.append(add(last, mul(sub(q, last), t))) }
            last = q
        case .addQuadCurveToPoint:
            let c = e.points[0], q = e.points[1]
            let n = dens(last, q)
            for i in 1...n {
                let t = CGFloat(i) / CGFloat(n), u = 1 - t
                cur.append(CGPoint(x: u * u * last.x + 2 * u * t * c.x + t * t * q.x, y: u * u * last.y + 2 * u * t * c.y + t * t * q.y))
            }
            last = q
        case .addCurveToPoint:
            let c1 = e.points[0], c2 = e.points[1], q = e.points[2]
            let n = dens(last, q)
            for i in 1...n { cur.append(cubic(last, c1, c2, q, CGFloat(i) / CGFloat(n))) }
            last = q
        case .closeSubpath:
            if cur.count > 2 { polys.append(cur) }
            cur = []; last = start
        @unknown default: break
        }
    }
    if cur.count > 2 { polys.append(cur) }
    return polys
}
func roughen(_ p: CGPath, amp: CGFloat) -> CGPath {
    let wx = Wobble(&rng, base: 0.013), wy = Wobble(&rng, base: 0.011)
    let out = CGMutablePath()
    for poly in flattenPoints(p) {
        let js = poly.map { q in CGPoint(x: q.x + amp * wx.at(q.x + 0.7 * q.y), y: q.y + amp * wy.at(q.y - 0.5 * q.x)) }
        out.addLines(between: js)
        out.closeSubpath()
    }
    return out
}
struct Piece { var text: String; var font: String; var size: CGFloat; var dx: CGFloat = 0; var dy: CGFloat = 0 }
// Lay out pieces left to right; returns a path in local coords (baseline y=0).
func setPieces(_ ps: [Piece], tracking: CGFloat = 0) -> CGPath {
    let out = CGMutablePath()
    var x: CGFloat = 0
    for p in ps {
        let g = glyphPath(p.text, font: p.font, size: p.size)
        let bb = g.boundingBoxOfPath
        let rot = rng.r(-0.04, 0.04)
        var tr = CGAffineTransform(translationX: x - bb.minX + p.dx, y: p.dy)
        tr = tr.translatedBy(x: bb.midX, y: bb.midY).rotated(by: rot).translatedBy(x: -bb.midX, y: -bb.midY)
        out.addPath(g, transform: tr)
        x += bb.width + tracking + p.dx
    }
    return out
}
func drawInked(_ ctx: CGContext, _ path: CGPath, center: CGPoint, amp: CGFloat = 2.2, edge: CGFloat = 3.5) {
    let bb = path.boundingBoxOfPath
    var tr = CGAffineTransform(translationX: center.x - bb.midX, y: center.y - bb.midY)
    let placed = path.copy(using: &tr)!
    let rough = roughen(placed, amp: amp)
    ctx.saveGState()
    ctx.setFillColor(inkColor.cgColor)
    ctx.setStrokeColor(inkColor.cgColor)
    ctx.setLineWidth(edge)
    ctx.setLineJoin(.round)
    ctx.addPath(rough)
    ctx.drawPath(using: .fillStroke)
    ctx.restoreGState()
}

let IT = "LMRoman10-Italic", RM = "LMRoman10-Regular", BI = "LMRoman10-BoldItalic", BD = "LMRoman10-Bold"

// ---------- Canvas ----------
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
let tileCG = tile.cgPath

// Drop shadow.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.32).cgColor)
rgb(0.80, 0.70, 0.52).setFill()
tile.fill()
ctx.restoreGState()

ctx.saveGState()
tile.addClip()
// Cream paper.
NSGradient(colors: [rgb(0.985, 0.955, 0.885), rgb(0.965, 0.925, 0.835), rgb(0.925, 0.865, 0.745)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tile, angle: -90)
// Paper grain: seeded specks and short fibres.
var grng = RNG(7)
for _ in 0..<9000 {
    let x = grng.r(100, 924), y = grng.r(100, 924)
    let r = grng.r(0.6, 1.8)
    let dark = grng.u() < 0.6
    let c = dark ? rgb(0.45, 0.34, 0.20, grng.r(0.03, 0.09)) : rgb(1, 1, 1, grng.r(0.10, 0.30))
    ctx.setFillColor(c.cgColor)
    ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
}
for _ in 0..<260 {
    let x = grng.r(100, 924), y = grng.r(100, 924)
    let ang = grng.r(0, .pi), l = grng.r(8, 26)
    ctx.setStrokeColor(rgb(0.55, 0.42, 0.25, grng.r(0.05, 0.10)).cgColor)
    ctx.setLineWidth(grng.r(0.6, 1.2))
    ctx.move(to: pt(x, y))
    ctx.addQuadCurve(to: pt(x + l * cos(ang), y + l * sin(ang)), control: pt(x + l * 0.5 * cos(ang) + 3, y + l * 0.5 * sin(ang) - 3))
    ctx.strokePath()
}
// Warm vignette toward the edges (paper thickness).
NSGradient(colors: [rgb(0.60, 0.42, 0.20, 0.0), rgb(0.60, 0.42, 0.20, 0.0), rgb(0.55, 0.38, 0.18, 0.22)],
           atLocations: [0, 0.62, 1], colorSpace: .sRGB)!
    .draw(fromCenter: NSPoint(x: 512, y: 560), radius: 0, toCenter: NSPoint(x: 512, y: 560), radius: 620, options: [])

// ---------- The GRR square ----------
let labSize: CGFloat = 112
let kx = setPieces([Piece(text: "K", font: BI, size: labSize), Piece(text: "(", font: BD, size: labSize, dx: 4),
                    Piece(text: "X", font: BI, size: labSize, dx: 2), Piece(text: ")", font: BD, size: labSize, dx: 4)], tracking: 3)
let ky = setPieces([Piece(text: "K", font: BI, size: labSize), Piece(text: "(", font: BD, size: labSize, dx: 4),
                    Piece(text: "Y", font: BI, size: labSize, dx: 2), Piece(text: ")", font: BD, size: labSize, dx: 4)], tracking: 3)
let hx = setPieces([Piece(text: "H", font: BI, size: labSize), Piece(text: "(", font: BD, size: labSize, dx: 4),
                    Piece(text: "X", font: BI, size: labSize, dx: 2), Piece(text: ")", font: BD, size: labSize, dx: 4)], tracking: 3)
let hy = setPieces([Piece(text: "H", font: BI, size: labSize), Piece(text: "(", font: BD, size: labSize, dx: 4),
                    Piece(text: "Y", font: BI, size: labSize, dx: 2), Piece(text: ")", font: BD, size: labSize, dx: 4)], tracking: 3)

let colL: CGFloat = 288, colR: CGFloat = 728
let rowT: CGFloat = 800, rowB: CGFloat = 538
let cKX = pt(colL, rowT), cKY = pt(colR, rowT), cHX = pt(colL, rowB), cHY = pt(colR, rowB)
func half(_ p: CGPath) -> CGSize { let b = p.boundingBoxOfPath; return CGSize(width: b.width / 2, height: b.height / 2) }
drawInked(ctx, kx, center: cKX)
drawInked(ctx, ky, center: cKY)
drawInked(ctx, hx, center: cHX)
drawInked(ctx, hy, center: cHY)

let aw: CGFloat = 24   // arrow shaft width
let gapH: CGFloat = 22, gapV: CGFloat = 20
// Top: f_!
inkArrow(ctx, pt(cKX.x + half(kx).width + gapH, rowT - 4), pt(cKY.x - half(ky).width - gapH, rowT + 2), width: aw, bow: 7, head: 60)
// Bottom: f_*
inkArrow(ctx, pt(cHX.x + half(hx).width + gapH, rowB - 2), pt(cHY.x - half(hy).width - gapH, rowB - 6), width: aw, bow: -6, head: 60)
// Left & right: ch.Td
inkArrow(ctx, pt(colL - 4, rowT - half(kx).height - gapV), pt(colL + 2, rowB + half(hx).height + gapV), width: aw, bow: 5, head: 56)
inkArrow(ctx, pt(colR + 2, rowT - half(ky).height - gapV), pt(colR - 3, rowB + half(hy).height + gapV), width: aw, bow: -5, head: 56)

// Arrow labels.
let smallSz: CGFloat = 64
let fShriek = setPieces([Piece(text: "f", font: IT, size: smallSz), Piece(text: "!", font: RM, size: smallSz * 0.72, dx: 2, dy: -14)], tracking: 3)
let fStar = setPieces([Piece(text: "f", font: IT, size: smallSz), Piece(text: "*", font: RM, size: smallSz * 0.80, dx: 2, dy: -12)], tracking: 2)
drawInked(ctx, fShriek, center: pt(492, rowT + 68), amp: 1.4, edge: 1.6)
drawInked(ctx, fStar, center: pt(494, rowB + 62), amp: 1.4, edge: 1.6)
func chTd() -> CGPath {
    let c = glyphPath("ch", font: RM, size: 46), t = glyphPath("Td", font: RM, size: 46)
    let out = CGMutablePath()
    let cb = c.boundingBoxOfPath
    out.addPath(c, transform: CGAffineTransform(translationX: -cb.minX, y: 0))
    let dotX = cb.width + 13
    out.addEllipse(in: CGRect(x: dotX - 4.5, y: 13, width: 9, height: 9))
    let tb = t.boundingBoxOfPath
    out.addPath(t, transform: CGAffineTransform(translationX: dotX + 11 - tb.minX, y: 0))
    return out
}
drawInked(ctx, chTd(), center: pt(colL + 94, (rowT + rowB) / 2 + 10), amp: 1.0, edge: 0.8)
drawInked(ctx, chTd(), center: pt(colR - 100, (rowT + rowB) / 2 + 4), amp: 1.0, edge: 0.8)

// ---------- Scratchy grass ----------
var grassRng = RNG(42)
func blade(_ base: CGPoint, h: CGFloat, lean: CGFloat, w: CGFloat) {
    let top = pt(base.x + lean, base.y + h)
    let c1 = pt(base.x + lean * 0.1, base.y + h * 0.4)
    let c2 = pt(base.x + lean * 0.6, base.y + h * 0.8)
    inkStroke(ctx, base, c1, c2, top, width: w, prof: { t in 1.0 - 0.92 * t }, jitter: 1.2)
}
// Blades rooted below the visible band, drawn back to front, so the strip
// is densest at the bottom and frays into a scratchy top edge.
for layer in 0..<3 {
    let baseY: CGFloat = 214 - CGFloat(layer) * 48
    var gx: CGFloat = 96 + grassRng.r(0, 10)
    while gx < 930 {
        let tall = grassRng.u() < 0.16 ? 1.55 : 1.0
        let h = grassRng.r(40, 92) * tall * (1 + 0.15 * CGFloat(layer))
        blade(pt(gx, baseY + grassRng.r(-14, 14)), h: h, lean: grassRng.r(-40, 40), w: grassRng.r(3.0, 5.5))
        gx += grassRng.r(7, 16)
    }
}

// ---------- The imp (original design) ----------
// A round, bean-shaped little devil standing in the grass to the lower left,
// leaning back and jabbing a long hay fork up into the bottom arrow.
let impC = pt(318, 276)      // body centre (local, before scaling)
let impAnchor = pt(318, 136)  // feet: the imp is scaled about this point
let impK: CGFloat = 1.15
func toLocal(_ g: CGPoint) -> CGPoint { add(impAnchor, mul(sub(g, impAnchor), 1 / impK)) }
ctx.saveGState()
ctx.translateBy(x: impAnchor.x, y: impAnchor.y); ctx.scaleBy(x: impK, y: impK); ctx.translateBy(x: -impAnchor.x, y: -impAnchor.y)
func impBody() -> [CGPath] {
    let p = CGMutablePath()
    // Pear/bean: head+body merged.
    p.addEllipse(in: CGRect(x: impC.x - 78, y: impC.y - 92, width: 156, height: 150))
    p.addEllipse(in: CGRect(x: impC.x - 70, y: impC.y + 6, width: 140, height: 116))
    // Horns.
    let hl = CGMutablePath()
    hl.move(to: pt(impC.x - 62, impC.y + 84))
    hl.addCurve(to: pt(impC.x - 70, impC.y + 162), control1: pt(impC.x - 92, impC.y + 104), control2: pt(impC.x - 94, impC.y + 140))
    hl.addCurve(to: pt(impC.x - 30, impC.y + 112), control1: pt(impC.x - 62, impC.y + 140), control2: pt(impC.x - 50, impC.y + 122))
    hl.closeSubpath()
    var mir = CGAffineTransform(translationX: 2 * impC.x, y: 0).scaledBy(x: -1, y: 1)
    return [p, hl, hl.copy(using: &mir)!]
}
// Tail with a spade tip, curling up behind (left).
inkStroke(ctx, pt(impC.x - 54, impC.y - 66), pt(impC.x - 150, impC.y - 90), pt(impC.x - 170, impC.y + 10),
          pt(impC.x - 128, impC.y + 40), width: 12, prof: { t in 1.0 - 0.45 * t }, jitter: 1.5)
do {
    let tip = pt(impC.x - 128, impC.y + 40)
    let sp = CGMutablePath()
    sp.move(to: pt(tip.x - 22, tip.y - 6))
    sp.addQuadCurve(to: pt(tip.x + 10, tip.y + 40), control: pt(tip.x - 14, tip.y + 26))
    sp.addQuadCurve(to: pt(tip.x + 22, tip.y - 12), control: pt(tip.x + 30, tip.y + 10))
    sp.addQuadCurve(to: pt(tip.x - 22, tip.y - 6), control: pt(tip.x, tip.y + 4))
    ctx.setFillColor(inkColor.cgColor); ctx.addPath(roughen(sp, amp: 1)); ctx.fillPath()
}
// Legs: skinny, knees bent, little pointed feet in the grass.
inkStroke(ctx, pt(impC.x - 34, impC.y - 80), pt(impC.x - 44, impC.y - 108), pt(impC.x - 30, impC.y - 120), pt(impC.x - 52, impC.y - 140),
          width: 14, prof: { t in 1.0 - 0.3 * t }, jitter: 1)
inkStroke(ctx, pt(impC.x + 32, impC.y - 80), pt(impC.x + 44, impC.y - 104), pt(impC.x + 38, impC.y - 122), pt(impC.x + 56, impC.y - 140),
          width: 14, prof: { t in 1.0 - 0.3 * t }, jitter: 1)
inkLine(ctx, pt(impC.x - 52, impC.y - 140), pt(impC.x - 86, impC.y - 144), width: 12, prof: { t in 1.0 - 0.7 * t })
inkLine(ctx, pt(impC.x + 56, impC.y - 140), pt(impC.x + 90, impC.y - 142), width: 12, prof: { t in 1.0 - 0.7 * t })
// Body silhouette.
ctx.setFillColor(inkColor.cgColor)
for part in impBody() { ctx.addPath(roughen(part, amp: 2.0)); ctx.fillPath() }

// Hay fork: shaft from behind the imp up to the bottom arrow.
let forkBase = pt(impC.x + 10, impC.y - 40)
let forkTip = toLocal(pt(498, rowB - 16))    // tines meet the arrow f_* from below
let fd = norm(sub(forkTip, forkBase))
let fn = CGPoint(x: -fd.y, y: fd.x)
let crossC = sub(forkTip, mul(fd, 52))
inkLine(ctx, forkBase, crossC, width: 13, bow: 3, prof: { _ in 1 }, jitter: 1)
// Crossbar and three tines.
inkLine(ctx, add(crossC, mul(fn, 30)), sub(crossC, mul(fn, 30)), width: 11, bow: -6, prof: { _ in 1 }, jitter: 0.6)
for k in [-1, 0, 1] as [CGFloat] {
    let s = add(crossC, mul(fn, 28 * k))
    let e = add(add(forkTip, mul(fn, 24 * k)), mul(fd, k == 0 ? 6 : 0))
    let m = add(s, mul(fd, 22))
    inkStroke(ctx, s, m, add(m, mul(sub(e, m), 0.5)), e, width: 10, prof: { t in 1.0 - 0.7 * t }, jitter: 0.5)
}
// Arms gripping the shaft.
let grip1 = add(forkBase, mul(fd, 46)), grip2 = add(forkBase, mul(fd, 104))
inkStroke(ctx, pt(impC.x - 40, impC.y + 6), pt(impC.x - 30, impC.y - 26), sub(grip1, mul(fn, 24)), grip1, width: 13, prof: { t in 1.0 - 0.2 * t }, jitter: 1)
inkStroke(ctx, pt(impC.x + 50, impC.y + 16), pt(impC.x + 80, impC.y + 10), add(grip2, mul(fn, -30)), grip2, width: 13, prof: { t in 1.0 - 0.2 * t }, jitter: 1)
ctx.setFillColor(inkColor.cgColor)
ctx.fillEllipse(in: CGRect(x: grip1.x - 11, y: grip1.y - 11, width: 22, height: 22))
ctx.fillEllipse(in: CGRect(x: grip2.x - 11, y: grip2.y - 11, width: 22, height: 22))

// Face: big eyes looking up-right at the diagram, toothy grin.
let paper = rgb(0.985, 0.955, 0.885)
let eyeY = impC.y + 50
for (ex, er) in [(impC.x - 26, CGFloat(25)), (impC.x + 30, CGFloat(28))] {
    ctx.setFillColor(paper.cgColor)
    ctx.addPath(roughen(CGPath(ellipseIn: CGRect(x: ex - er, y: eyeY - er * 1.1, width: 2 * er, height: 2.2 * er), transform: nil), amp: 0.8))
    ctx.fillPath()
    ctx.setFillColor(inkColor.cgColor)
    ctx.fillEllipse(in: CGRect(x: ex + er * 0.12, y: eyeY + er * 0.05, width: er * 0.95, height: er * 1.05))
    ctx.setFillColor(paper.cgColor)
    ctx.fillEllipse(in: CGRect(x: ex + er * 0.40, y: eyeY + er * 0.55, width: er * 0.30, height: er * 0.30))
}
do {
    let m = CGMutablePath()
    m.move(to: pt(impC.x - 34, impC.y + 4))
    m.addCurve(to: pt(impC.x + 44, impC.y + 6), control1: pt(impC.x - 20, impC.y - 26), control2: pt(impC.x + 30, impC.y - 26))
    m.addCurve(to: pt(impC.x - 34, impC.y + 4), control1: pt(impC.x + 24, impC.y - 6), control2: pt(impC.x - 14, impC.y - 6))
    m.closeSubpath()
    ctx.setFillColor(paper.cgColor); ctx.addPath(roughen(m, amp: 0.6)); ctx.fillPath()
}

ctx.restoreGState()   // end imp transform

// A few blades in front of the imp so it stands in the grass, not on it.
var frontRng = RNG(314)
for _ in 0..<14 {
    let x = frontRng.r(150, 470)
    blade(pt(x, frontRng.r(96, 150)), h: frontRng.r(50, 96), lean: frontRng.r(-30, 30), w: frontRng.r(3.0, 5.0))
}

// The exclamation: a hand-inked "!" then a tiny amber Halmos tombstone.
let bang = glyphPath("!", font: BI, size: 150)
drawInked(ctx, bang, center: pt(706, 404), amp: 1.6, edge: 2.4)
do {
    let r = CGRect(x: 742, y: 346, width: 30, height: 36)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: rgb(0.55, 0.30, 0.0, 0.35).cgColor)
    ctx.setFillColor(amber.cgColor)
    ctx.addPath(roughen(CGPath(rect: r, transform: nil), amp: 0.8))
    ctx.fillPath()
    ctx.restoreGState()
}

// ---------- Liquid Glass: sheen, edge lensing, rim ----------
// Bezel: a ring of clear glass over the sheet's edge, refracting a blurred,
// slightly magnified copy of the paper beneath it.
let sceneCG = ctx.makeImage()!
let ciCtx = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let sceneCI = CIImage(cgImage: sceneCG)
let blurCI = sceneCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 12]).cropped(to: sceneCI.extent)
let blurCG = ciCtx.createCGImage(blurCI, from: sceneCI.extent)!
let bezelW: CGFloat = 24
let innerRect = tileRect.insetBy(dx: bezelW, dy: bezelW)
let innerCG = CGPath(roundedRect: innerRect, cornerWidth: 185 - bezelW, cornerHeight: 185 - bezelW, transform: nil)
ctx.saveGState()
ctx.addPath(tileCG); ctx.addPath(innerCG)
ctx.clip(using: .evenOdd)
ctx.saveGState()
ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: 1.045, y: 1.045); ctx.translateBy(x: -512, y: -512)
ctx.draw(blurCG, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()
ctx.setFillColor(NSColor.white.withAlphaComponent(0.16).cgColor)
ctx.fill(tileRect)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.55), NSColor.white.withAlphaComponent(0.05), rgb(0.50, 0.36, 0.18, 0.16)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -62)
ctx.restoreGState()
// Inner lip of the bezel: a hairline highlight over a soft contact shadow.
ctx.saveGState()
ctx.addPath(innerCG)
ctx.setLineWidth(1.5)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.85).cgColor)
ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 6, color: rgb(0.40, 0.28, 0.12, 0.45).cgColor)
ctx.strokePath()
ctx.restoreGState()

// Broad soft top sheen.
NSGradient(colors: [NSColor.white.withAlphaComponent(0.30), NSColor.white.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 300, y: 980), radius: 0, toCenter: NSPoint(x: 300, y: 980), radius: 520, options: [])
// Edge lensing: soft bright band just inside the outline (shadow-only trick).
let off: CGFloat = 4000
ctx.saveGState()
ctx.translateBy(x: off, y: 0)
ctx.addPath(tileCG)
ctx.setLineWidth(30)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 30, color: NSColor.white.withAlphaComponent(0.85).cgColor)
ctx.strokePath()
ctx.restoreGState()
// Thin warm darker line inside the lensing band: the sheet's thickness.
ctx.saveGState()
ctx.translateBy(x: off, y: 0)
ctx.addPath(tileCG)
ctx.setLineWidth(6)
ctx.setStrokeColor(NSColor.black.cgColor)
ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 10, color: rgb(0.45, 0.30, 0.12, 0.35).cgColor)
ctx.strokePath()
ctx.restoreGState()
ctx.restoreGState()

// Rim: bright top, warm amber-brown bottom (separates from white backgrounds).
ctx.saveGState()
ctx.addPath(tileCG)
ctx.setLineWidth(7)
ctx.replacePathWithStrokedPath()
ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), rgb(0.80, 0.66, 0.44, 0.55), rgb(0.55, 0.40, 0.22, 0.75)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect.insetBy(dx: -10, dy: -10), angle: -90)
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
