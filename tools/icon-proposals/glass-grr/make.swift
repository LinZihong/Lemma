// Icon proposal "glass-grr": an original, hand-inked homage to the
// Grothendieck-Riemann-Roch square, drawn on a frosted Liquid Glass card
// over an ocean -> indigo tile. A small imp (own design) pokes the square
// with a hay fork; scratchy ink grass runs along the bottom of the card.
// Usage: swift make.swift <fontsDir> <out.png>
import AppKit
import CoreText
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { print("usage: swift make.swift <fontsDir> <out.png>"); exit(1) }
let fontsDir = URL(fileURLWithPath: a[1])
let urls = try! FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "otf" }
CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)

let S: CGFloat = 1024
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                     bytesPerRow: 0, bitsPerPixel: 0)!
}
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// ---------- Deterministic randomness (SplitMix64, fixed seed) ----------
struct RNG {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func u() -> CGFloat { CGFloat(next() >> 11) / CGFloat(UInt64(1) << 53) }
    mutating func r(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat { lo + (hi - lo) * u() }
}
var rng = RNG(s: 0x1971_4E58_6B75_6368)   // "1971" + bytes; fixed forever

let TAU = 2 * CGFloat.pi
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func + (l: CGPoint, r: CGPoint) -> CGPoint { P(l.x + r.x, l.y + r.y) }
func - (l: CGPoint, r: CGPoint) -> CGPoint { P(l.x - r.x, l.y - r.y) }
func * (l: CGPoint, k: CGFloat) -> CGPoint { P(l.x * k, l.y * k) }
func len(_ p: CGPoint) -> CGFloat { hypot(p.x, p.y) }
func unit(_ p: CGPoint) -> CGPoint { let l = max(len(p), 1e-6); return P(p.x / l, p.y / l) }
func rot(_ p: CGPoint, _ ang: CGFloat) -> CGPoint { P(p.x * cos(ang) - p.y * sin(ang), p.x * sin(ang) + p.y * cos(ang)) }

typealias Curve = (CGFloat) -> CGPoint
func line(_ p0: CGPoint, _ p1: CGPoint) -> Curve { { t in p0 + (p1 - p0) * t } }
func quad(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint) -> Curve {
    { t in let u = 1 - t; return p0 * (u * u) + c * (2 * u * t) + p1 * (t * t) }
}
func cubic(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint) -> Curve {
    { t in let u = 1 - t
        return p0 * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + p1 * (t * t * t) }
}

// ---------- Tile geometry ----------
let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)

// ---------- Layer 1: tile + soft light shapes (what the glass refracts) ----------
let rep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
var ctx = NSGraphicsContext.current!.cgContext

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.30).cgColor)
rgb(0.16, 0.30, 0.70).setFill()
tile.fill()
ctx.restoreGState()

ctx.saveGState()
tile.addClip()
NSGradient(colors: [rgb(0.22, 0.62, 0.96), rgb(0.20, 0.40, 0.86), rgb(0.27, 0.24, 0.72)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: tile, angle: -60)
func orb(_ c: CGPoint, _ r: CGFloat, _ col: NSColor) {
    NSGradient(colors: [col, col.withAlphaComponent(0)])!
        .draw(fromCenter: c, radius: 0, toCenter: c, radius: r, options: [])
}
orb(P(330, 900), 560, NSColor.white.withAlphaComponent(0.22))
orb(P(800, 760), 300, rgb(0.45, 0.90, 1.0, 0.55))     // cyan light behind the upper right
orb(P(220, 260), 320, rgb(0.62, 0.42, 1.0, 0.55))     // violet light behind the lower left
orb(P(820, 230), 200, rgb(1.0, 0.78, 0.45, 0.30))     // faint warm light, picks up the amber
ctx.restoreGState()
NSGraphicsContext.current = nil
let scene = rep.cgImage!

let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let sceneCI = CIImage(cgImage: scene)
let blurred = sceneCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 30]).cropped(to: sceneCI.extent)
let blurCG = ci.createCGImage(blurred, from: sceneCI.extent)!

// ---------- Layer 2: the glass card ----------
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext
tile.addClip()

let card = CGRect(x: 136, y: 160, width: 752, height: 704)
let cardR: CGFloat = 150
let cardCG = CGPath(roundedRect: card, cornerWidth: cardR, cornerHeight: cardR, transform: nil)
let cardNS = NSBezierPath(cgPath: cardCG)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 42, color: rgb(0.04, 0.06, 0.28, 0.50).cgColor)
rgb(0.5, 0.6, 0.9, 1).setFill()
cardNS.fill()
ctx.restoreGState()

ctx.saveGState()
cardNS.addClip()
let cc = CGPoint(x: card.midX, y: card.midY)
let mag: CGFloat = 1.10
ctx.translateBy(x: cc.x, y: cc.y); ctx.scaleBy(x: mag, y: mag); ctx.translateBy(x: -cc.x, y: -cc.y)
ctx.draw(blurCG, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()

ctx.saveGState()
cardNS.addClip()
NSColor.white.withAlphaComponent(0.66).setFill()
cardNS.fill()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.40), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 1], colorSpace: .sRGB)!
    .draw(in: NSRect(x: card.minX, y: card.midY, width: card.width, height: card.height / 2), angle: -90)
orb(P(card.minX + 140, card.maxY - 50), 220, NSColor.white.withAlphaComponent(0.55))
// Edge lensing (shadow-only stroke, no crisp inner contour).
let off: CGFloat = 4000
ctx.saveGState()
ctx.translateBy(x: off, y: 0)
ctx.addPath(cardCG)
ctx.setLineWidth(24)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 28, color: NSColor.white.withAlphaComponent(0.80).cgColor)
ctx.strokePath()
ctx.restoreGState()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(cardCG)
ctx.setLineWidth(7)
ctx.replacePathWithStrokedPath()
ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.25), NSColor.white.withAlphaComponent(0.6)],
           atLocations: [0, 0.6, 1], colorSpace: .sRGB)!
    .draw(in: NSRect(x: card.minX - 40, y: card.minY - 60, width: card.width + 80, height: card.height + 100), angle: -90)
ctx.restoreGState()

// ---------- Ink primitives ----------
let inkCol = rgb(0.07, 0.09, 0.23).cgColor
let amber = rgb(0.99, 0.70, 0.18).cgColor

/// A pen stroke along `f`: wobbly centre line, pressure-varying width, heavier start, tapered lift.
func strokePath(_ f: Curve, w: CGFloat, wob: CGFloat = 1.2, startW: CGFloat = 1.18, endW: CGFloat = 0.45, n: Int = 72) -> (CGPath, [CGPath]) {
    let ph1 = rng.r(0, TAU), ph2 = rng.r(0, TAU), fr1 = rng.r(0.6, 1.4), fr2 = rng.r(2.2, 3.6)
    let wph = rng.r(0, TAU), wfr = rng.r(1.5, 3.0)
    var L: [CGPoint] = [], R: [CGPoint] = []
    var w0: CGFloat = 0, w1: CGFloat = 0, c0 = CGPoint.zero, c1 = CGPoint.zero
    for i in 0...n {
        let t = CGFloat(i) / CGFloat(n)
        let p = f(t)
        let tg = unit(f(min(1, t + 0.01)) - f(max(0, t - 0.01)))
        let nr = P(-tg.y, tg.x)
        let o = wob * (0.65 * sin(TAU * fr1 * t + ph1) + 0.35 * sin(TAU * fr2 * t + ph2))
        let q = p + nr * o
        var ww = w * (0.90 + 0.10 * sin(TAU * wfr * t + wph))
        ww *= startW + (1 - startW) * min(1, t / 0.18)
        if t > 0.65 { ww *= 1 - (1 - endW) * pow((t - 0.65) / 0.35, 1.4) }
        L.append(q + nr * (ww / 2)); R.append(q - nr * (ww / 2))
        if i == 0 { w0 = ww; c0 = q }
        if i == n { w1 = ww; c1 = q }
    }
    let m = CGMutablePath()
    m.addLines(between: L + R.reversed())
    m.closeSubpath()
    return (m, [CGPath(ellipseIn: CGRect(x: c0.x - w0 / 2, y: c0.y - w0 / 2, width: w0, height: w0), transform: nil),
                CGPath(ellipseIn: CGRect(x: c1.x - w1 / 2, y: c1.y - w1 / 2, width: w1, height: w1), transform: nil)])
}
func ink(_ f: Curve, w: CGFloat, wob: CGFloat = 1.2, startW: CGFloat = 1.18, endW: CGFloat = 0.45, color: CGColor = inkCol) {
    let (body, caps) = strokePath(f, w: w, wob: wob, startW: startW, endW: endW)
    ctx.setFillColor(color)
    ctx.addPath(body); ctx.fillPath()
    for c in caps { ctx.addPath(c); ctx.fillPath() }
}
func blot(_ c: CGPoint, _ r: CGFloat, color: CGColor = inkCol) {
    // An irregular ink drop: a wobbly closed curve.
    let ph = rng.r(0, TAU), ph2 = rng.r(0, TAU)
    let m = CGMutablePath()
    for i in 0...48 {
        let t = CGFloat(i) / 48 * TAU
        let rr = r * (1 + 0.16 * sin(3 * t + ph) + 0.09 * sin(5 * t + ph2))
        let p = P(c.x + rr * cos(t), c.y + rr * sin(t))
        if i == 0 { m.move(to: p) } else { m.addLine(to: p) }
    }
    m.closeSubpath()
    ctx.addPath(m); ctx.setFillColor(color); ctx.fillPath()
}
/// Smoothly displace every point of a path (hand-made wobble for typeset glyphs / shapes).
func warp(_ p: CGPath, amp: CGFloat, k: CGFloat) -> CGPath {
    let a1 = rng.r(0, TAU), a2 = rng.r(0, TAU), a3 = rng.r(0, TAU), a4 = rng.r(0, TAU)
    func d(_ q: CGPoint) -> CGPoint {
        P(q.x + amp * (sin(q.y * k + a1) + 0.5 * sin(q.x * k * 1.7 + a2)),
          q.y + amp * (sin(q.x * k + a3) + 0.5 * sin(q.y * k * 1.9 + a4)))
    }
    let m = CGMutablePath()
    p.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: m.move(to: d(e.points[0]))
        case .addLineToPoint: m.addLine(to: d(e.points[0]))
        case .addQuadCurveToPoint: m.addQuadCurve(to: d(e.points[1]), control: d(e.points[0]))
        case .addCurveToPoint: m.addCurve(to: d(e.points[2]), control1: d(e.points[0]), control2: d(e.points[1]))
        case .closeSubpath: m.closeSubpath()
        @unknown default: break
        }
    }
    return m
}
func glyphPath(_ s: String, font: String, size: CGFloat) -> CGPath {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    precondition((CTFontCopyPostScriptName(f) as String) == font, "font \(font) not found")
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let rf = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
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
/// Typeset text, inked: warped, slightly rotated, ink-spread by a thin stroke. Centred at c.
func inkText(_ s: String, font: String, size: CGFloat, at c: CGPoint, angle: CGFloat = 0, spread: CGFloat = 2.6) {
    let g = glyphPath(s, font: font, size: size)
    let b = g.boundingBoxOfPath
    var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle).translatedBy(x: -b.midX, y: -b.midY)
    let placed = g.copy(using: &t)!
    let w = warp(placed, amp: size * 0.012, k: 0.09)
    ctx.addPath(w); ctx.setFillColor(inkCol); ctx.fillPath()
    ctx.addPath(w); ctx.setStrokeColor(inkCol); ctx.setLineWidth(spread); ctx.setLineJoin(.round); ctx.strokePath()
}

// ---------- Hand-lettered capitals (italic, pen strokes) ----------
// Letters live in a unit box: baseline y=0, cap height 1; shear gives a math-italic slant.
let slant: CGFloat = 0.20
func letter(_ ch: Character, at o: CGPoint, h: CGFloat, w lw: CGFloat) {
    func U(_ x: CGFloat, _ y: CGFloat) -> CGPoint { P(o.x + (x + slant * y) * h, o.y + y * h) }
    let sw: CGFloat = 1.06, ew: CGFloat = 0.62, wb: CGFloat = 0.9
    switch ch {
    case "K":
        ink(line(U(0.06, 1.02), U(0.0, 0.0)), w: lw, wob: wb, startW: sw, endW: ew)
        ink(quad(U(0.66, 1.03), U(0.34, 0.70), U(0.07, 0.42)), w: lw * 0.92, wob: wb, startW: sw, endW: ew)
        ink(quad(U(0.24, 0.58), U(0.40, 0.30), U(0.60, -0.01)), w: lw, wob: wb, startW: sw, endW: ew)
    case "H":
        ink(line(U(0.06, 1.03), U(0.0, 0.0)), w: lw, wob: wb, startW: sw, endW: ew)
        ink(line(U(0.62, 1.02), U(0.56, -0.01)), w: lw, wob: wb, startW: sw, endW: ew)
        ink(line(U(0.03, 0.50), U(0.60, 0.53)), w: lw * 0.88, wob: wb, startW: sw, endW: ew)
    case "X":
        ink(quad(U(0.0, 1.02), U(0.30, 0.52), U(0.60, -0.01)), w: lw, wob: wb, startW: sw, endW: ew)
        ink(quad(U(0.62, 1.03), U(0.30, 0.50), U(-0.03, 0.0)), w: lw * 0.92, wob: wb, startW: sw, endW: ew)
    case "Y":
        ink(quad(U(0.0, 1.03), U(0.14, 0.72), U(0.30, 0.48)), w: lw, wob: wb, startW: sw, endW: 0.9)
        ink(quad(U(0.64, 1.02), U(0.44, 0.74), U(0.28, 0.47)), w: lw * 0.92, wob: wb, startW: sw, endW: 0.9)
        ink(line(U(0.29, 0.50), U(0.26, -0.01)), w: lw, wob: wb, startW: 1.0, endW: ew)
    case "(":
        ink(quad(U(0.26, 1.12), U(-0.08, 0.46), U(0.14, -0.18)), w: lw * 0.72, wob: 0.6, startW: 1.0, endW: 0.5)
    case ")":
        ink(quad(U(0.0, 1.12), U(0.34, 0.46), U(-0.08, -0.18)), w: lw * 0.72, wob: 0.6, startW: 1.0, endW: 0.5)
    default: break
    }
}
let adv: [Character: CGFloat] = ["K": 0.78, "H": 0.78, "X": 0.74, "Y": 0.74, "(": 0.36, ")": 0.34]
func nodeWidth(_ s: String, h: CGFloat) -> CGFloat { s.reduce(CGFloat(0)) { $0 + (adv[$1] ?? 0.5) } * h - 0.06 * h }
/// Draw a node like "K(X)" centred at c.
func node(_ s: String, at c: CGPoint, h: CGFloat, w: CGFloat) {
    var x = c.x - nodeWidth(s, h: h) / 2 - slant * h * 0.5
    for ch in s {
        let yj = rng.r(-0.025, 0.025) * h
        letter(ch, at: P(x, c.y - h / 2 + yj), h: h, w: w)
        x += (adv[ch] ?? 0.5) * h
    }
}
func arrow(_ p0: CGPoint, _ p1: CGPoint, w: CGFloat, head: CGFloat, bow: CGFloat) {
    let d = unit(p1 - p0), n = P(-d.y, d.x)
    let mid = (p0 + p1) * 0.5 + n * bow
    ink(quad(p0, mid, p1), w: w, wob: 1.4, startW: 1.15, endW: 0.80)
    let dt = unit(p1 - mid)
    for s in [CGFloat(1), -1] {
        let wing = p1 + rot(dt * (-head), s * (0.52 + rng.r(-0.05, 0.05)))
        ink(quad(wing, (wing + p1) * 0.5 + rot(dt, s * .pi / 2) * (head * 0.10), p1 + dt * 1.5),
            w: w * 0.9, wob: 0.5, startW: 1.05, endW: 0.6)
    }
}
func grass(from x0: CGFloat, to x1: CGFloat, base: CGFloat, hMin: CGFloat, hMax: CGFloat, count: Int, w: CGFloat) {
    for i in 0..<count {
        let x = x0 + (x1 - x0) * (CGFloat(i) + rng.r(0, 1)) / CGFloat(count)
        let b = P(x, base + rng.r(-12, 4))
        let h = rng.r(hMin, hMax)
        let lean = rng.r(-0.55, 0.45) * h
        let tip = P(x + lean, b.y + h)
        let c = P(x + lean * 0.12 + rng.r(-8, 8), b.y + h * 0.55)
        ink(quad(b, c, tip), w: w * rng.r(0.7, 1.15), wob: 0.8, startW: 1.0, endW: 0.16)
    }
}

// ---------- Layout ----------
ctx.saveGState()
cardNS.addClip()

let ground: CGFloat = 262                      // where the grass meets the soil line
let capH: CGFloat = 70
let penW: CGFloat = 12.5
let xL: CGFloat = 478, xR: CGFloat = 762
let yT: CGFloat = 726, yB: CGFloat = 442
let halfN = nodeWidth("K(X)", h: capH) / 2

// Grass behind everything.
// Grass rises from below the card's bottom edge: a dense back layer and a taller, sparser front layer.
grass(from: card.minX - 10, to: card.maxX + 10, base: card.minY - 30, hMin: 100, hMax: 140, count: 74, w: 4.4)
grass(from: card.minX - 10, to: card.maxX + 10, base: card.minY - 40, hMin: 140, hMax: 180, count: 18, w: 5.0)

// ---------- The square ----------
node("K(X)", at: P(xL, yT), h: capH, w: penW)
node("K(Y)", at: P(xR, yT), h: capH, w: penW)
node("H(X)", at: P(xL, yB), h: capH, w: penW)
node("H(Y)", at: P(xR, yB), h: capH, w: penW)

let aw: CGFloat = 22, ah: CGFloat = 48
arrow(P(xL + halfN + 22, yT + 2), P(xR - halfN - 22, yT - 1), w: aw - 2, head: ah - 10, bow: 4)     // f_!
arrow(P(xL + halfN + 22, yB - 2), P(xR - halfN - 24, yB + 1), w: aw - 2, head: ah - 10, bow: -3)    // f_*
arrow(P(xL - 2, yT - 56), P(xL - 8, yB + 58), w: aw, head: ah, bow: -5)                    // ch.Td
arrow(P(xR + 6, yT - 56), P(xR + 2, yB + 58), w: aw, head: ah, bow: 5)                     // ch.Td

// Arrow labels.
let mx = (xL + xR) / 2
inkText("f", font: "LMRoman10-Italic", size: 58, at: P(mx - 12, yT + 72))
inkText("!", font: "LMRoman10-Regular", size: 34, at: P(mx + 12, yT + 58))
inkText("f", font: "LMRoman10-Italic", size: 58, at: P(mx - 10, yB - 72))
do { // f_*: a hand-drawn asterisk subscript
    let c = P(mx + 16, yB - 92)
    for k in 0..<3 {
        let ang = CGFloat(k) * .pi / 3 + .pi / 2 + rng.r(-0.08, 0.08)
        let d = P(cos(ang), sin(ang)) * 10
        ink(line(c - d, c + d), w: 4.4, wob: 0.3, startW: 1.0, endW: 0.8)
    }
}
inkText("ch·Td", font: "LMRoman10-Regular", size: 40, at: P(xL + 66, (yT + yB) / 2), angle: 0.03)
inkText("ch·Td", font: "LMRoman10-Regular", size: 40, at: P(xR - 70, (yT + yB) / 2), angle: -0.02)

// ---------- Amber end-of-proof mark after the square ----------
do {
    let r = CGRect(x: xR + 62, y: yB - 92, width: 36, height: 42)
    var t = CGAffineTransform(translationX: r.midX, y: r.minY).rotated(by: -0.05).translatedBy(x: -r.midX, y: -r.minY)
    let p = CGPath(roundedRect: r, cornerWidth: 1.5, cornerHeight: 1.5, transform: &t)
    let w = warp(p, amp: 0.7, k: 0.15)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 22, color: rgb(1.0, 0.72, 0.20, 0.55).cgColor)
    ctx.addPath(w); ctx.setFillColor(amber); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(w); ctx.clip()
    NSGradient(colors: [rgb(1.0, 0.84, 0.42), rgb(0.97, 0.62, 0.10)])!.draw(in: r.insetBy(dx: -10, dy: -10), angle: -90)
    ctx.restoreGState()
    ctx.addPath(w); ctx.setStrokeColor(rgb(0.72, 0.40, 0.04).cgColor); ctx.setLineWidth(2.5); ctx.setLineJoin(.round); ctx.strokePath()
}

// ---------- The imp ----------
// Local frame: origin between the feet, y up, 1 unit = 1 px.
let impO = P(262, ground - 4)
let impK: CGFloat = 1.24                  // overall imp scale
func I(_ x: CGFloat, _ y: CGFloat) -> CGPoint { impO + P(x, y) * impK }
func IR(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(origin: I(x, y), size: CGSize(width: w * impK, height: h * impK)) }
let target = P(xL - 24, yB + 188)          // where the fork meets the left ch.Td arrow
let forkTail = I(-24, 44)
let forkDir = unit(target - forkTail)
let forkN = P(-forkDir.y, forkDir.x)
let tineLen: CGFloat = 66
let tineBase = target - forkDir * tineLen

// Tail (behind body), ending in a spade.
ink(cubic(I(-36, 46), I(-70, 14), I(-98, 38), I(-86, 82)), w: 10, wob: 1, startW: 1.2, endW: 0.75)
do {
    let tip = I(-76, 110), base = I(-85, 82)
    let d = unit(tip - base), n = P(-d.y, d.x)
    let m = CGMutablePath()
    m.move(to: base - d * 4)
    m.addQuadCurve(to: tip + d * 8, control: base + n * 26 + d * 2)
    m.addQuadCurve(to: base - d * 4, control: base - n * 26 + d * 2)
    m.closeSubpath()
    ctx.addPath(warp(m, amp: 0.8, k: 0.2)); ctx.setFillColor(inkCol); ctx.fillPath()
}
// Legs + feet.
ink(quad(I(-16, 40), I(-18, 18), I(-24, 2)), w: 12, wob: 0.6, startW: 1, endW: 0.9)
ink(quad(I(18, 40), I(18, 18), I(24, 2)), w: 12, wob: 0.6, startW: 1, endW: 0.9)
ink(line(I(-24, 2), I(-46, 0)), w: 10, wob: 0.4, startW: 1, endW: 0.6)
ink(line(I(24, 2), I(46, 3)), w: 10, wob: 0.4, startW: 1, endW: 0.6)
// Fork handle (behind the body, in front of the tail).
ink(line(forkTail, tineBase - forkDir * 16), w: 18, wob: 1.0, startW: 1.0, endW: 0.95)
// Body + head as one chubby bean.
do {
    let body = CGPath(ellipseIn: IR(-48, 20, 96, 96), transform: nil)
    let head = CGPath(ellipseIn: IR(-54, 84, 116, 102), transform: nil)
    // Little pointed ears.
    let earL = CGMutablePath()
    earL.move(to: I(-46, 150)); earL.addQuadCurve(to: I(-76, 152), control: I(-62, 162)); earL.addQuadCurve(to: I(-48, 126), control: I(-66, 132)); earL.closeSubpath()
    let earR = CGMutablePath()
    earR.move(to: I(56, 150)); earR.addQuadCurve(to: I(86, 156), control: I(72, 166)); earR.addQuadCurve(to: I(58, 126), control: I(76, 134)); earR.closeSubpath()
    let u = warp(body.union(head).union(earL).union(earR), amp: 1.2, k: 0.07)
    ctx.addPath(u); ctx.setFillColor(inkCol); ctx.fillPath()
}
// Horns: tapered strokes curling outward then up.
ink(quad(I(-26, 176), I(-60, 196), I(-46, 236)), w: 27, wob: 0.4, startW: 1.0, endW: 0.12)
ink(quad(I(26, 178), I(60, 200), I(50, 240)), w: 27, wob: 0.4, startW: 1.0, endW: 0.12)
// Face carved in frost-white: eyes on the square, a lopsided grin with one fang.
let paper = rgb(0.95, 0.96, 1.0).cgColor
do {
    let eyes = [(I(6, 140), CGSize(width: 29, height: 36)), (I(38, 142), CGSize(width: 25, height: 32))]
    for (c, s) in eyes {
        ctx.addPath(warp(CGPath(ellipseIn: CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height), transform: nil), amp: 0.5, k: 0.3))
        ctx.setFillColor(paper); ctx.fillPath()
        let pc = c + forkDir * 6
        ctx.addEllipse(in: CGRect(x: pc.x - 7.5, y: pc.y - 7.5, width: 15, height: 15)); ctx.setFillColor(inkCol); ctx.fillPath()
    }
    // Mischievous brows (carved).
    ink(line(I(-8, 164), I(16, 158)), w: 5.6, wob: 0.2, startW: 1.0, endW: 0.5, color: paper)
    ink(line(I(52, 164), I(30, 160)), w: 5.6, wob: 0.2, startW: 1.0, endW: 0.5, color: paper)
    // Grin.
    let g = CGMutablePath()
    g.move(to: I(-4, 114))
    g.addQuadCurve(to: I(50, 120), control: I(26, 88))
    g.addQuadCurve(to: I(-4, 114), control: I(22, 106))
    g.closeSubpath()
    ctx.addPath(g); ctx.setFillColor(paper); ctx.fillPath()
}
// Arms gripping the handle.
let hand1 = forkTail + forkDir * 82, hand2 = forkTail + forkDir * 134
ink(quad(I(-30, 80), I(-20, 56), hand1), w: 11, wob: 0.5, startW: 1, endW: 0.9)
ink(quad(I(36, 84), I(50, 86), hand2), w: 11, wob: 0.5, startW: 1, endW: 0.9)
blot(hand1, 9); blot(hand2, 9)
// Tines: a U-shaped yoke + three prongs.
do {
    let half: CGFloat = 29
    let yoke0 = tineBase - forkN * half + forkDir * 4, yoke1 = tineBase + forkN * half + forkDir * 4
    ink(quad(yoke0, tineBase - forkDir * 26, yoke1), w: 14, wob: 0.4, startW: 1, endW: 0.9)
    for k in [-1, 0, 1] as [CGFloat] {
        let s = k == 0 ? tineBase - forkDir * 10 : tineBase + forkN * (half * k) + forkDir * 2
        let e = tineBase + forkN * (half * k * 0.78) + forkDir * tineLen
        ink(quad(s, s + forkDir * (tineLen * 0.55) + forkN * (k * 3), e), w: 11.5, wob: 0.3, startW: 1.0, endW: 0.32)
    }
}
// Poke marks.
do {
    let tip = target + forkDir * 8
    for deg in [104, 138] as [CGFloat] {
        let d = P(cos(deg * .pi / 180), sin(deg * .pi / 180))
        ink(quad(tip + d * 24, tip + d * 32 + P(-d.y, d.x) * 2, tip + d * 42), w: 4.8, wob: 0.2, startW: 1.15, endW: 0.35)
    }
}
// A few blades in front of the feet.
grass(from: 160, to: 350, base: ground - 60, hMin: 50, hMax: 84, count: 16, w: 5.2)
blot(target + P(-30, 44), 3.4)

ctx.restoreGState()
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
