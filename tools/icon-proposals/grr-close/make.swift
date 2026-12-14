// Lemma icon proposal "grr-close": a paper-only homage to the top band of
// Grothendieck's 1971 note ("Hexenkueche 1971"): the GRR square cooking over a
// scratchy fire, a lanky devil on the left thrusting a long fork into the
// diagram, a small devil on the right with one foot in the flame heap holding a
// trident upright, and "ist kommutatif!" (Grothendieck's spelling) beneath.
// Everything is drawn from scratch as seeded,
// variable-width vector pen strokes (hand-built stroke alphabet, no fonts are
// drawn); the scan was used only as a visual reference.
// Usage: swift make.swift <fontsDir> <out.png> [small]   (fontsDir accepted, unused)
//   small: simplified master for 32/16 px (square skeleton, fire band, devil + fork; no labels)
import AppKit
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { print("usage: swift make.swift <fontsDir> <out.png> [small]"); exit(1) }

let S: CGFloat = 1024
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: al) }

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

struct Wobble {
    var f: [CGFloat] = [], p: [CGFloat] = [], w: [CGFloat] = []
    init(_ g: inout RNG) {
        for k in 0..<3 {
            f.append(CGFloat(k + 1) * g.r(0.8, 1.6))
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

// ---------- Geometry ----------
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func add(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x + q.x, y: p.y + q.y) }
func sub(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x - q.x, y: p.y - q.y) }
func mul(_ p: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
func len(_ p: CGPoint) -> CGFloat { hypot(p.x, p.y) }
func norm(_ p: CGPoint) -> CGPoint { let l = max(len(p), 1e-6); return CGPoint(x: p.x / l, y: p.y / l) }
func P(_ v: CGFloat...) -> [CGPoint] { stride(from: 0, to: v.count - 1, by: 2).map { pt(v[$0], v[$0 + 1]) } }

// Catmull-Rom through the control points; repeat a point to get a sharp corner.
func sampleCR(_ p: [CGPoint]) -> [CGPoint] {
    guard p.count >= 2 else { return p }
    var out: [CGPoint] = [p[0]]
    for i in 0..<(p.count - 1) {
        let p1 = p[i], p2 = p[i + 1]
        let p0 = i > 0 ? p[i - 1] : sub(mul(p1, 2), p2)
        let p3 = i + 2 < p.count ? p[i + 2] : sub(mul(p2, 2), p1)
        let n = max(1, Int(len(sub(p2, p1)) / 2.0))
        for k in 1...n {
            let t = CGFloat(k) / CGFloat(n), t2 = t * t, t3 = t2 * t
            func c(_ a: CGFloat, _ b: CGFloat, _ cc: CGFloat, _ d: CGFloat) -> CGFloat {
                0.5 * (2 * b + (-a + cc) * t + (2 * a - 5 * b + 4 * cc - d) * t2 + (-a + 3 * b - 3 * cc + d) * t3)
            }
            out.append(pt(c(p0.x, p1.x, p2.x, p3.x), c(p0.y, p1.y, p2.y, p3.y)))
        }
    }
    return out
}

// ---------- Ink layer (screen coordinates, y down) ----------
let inkRGB = (CGFloat(0.075), CGFloat(0.065), CGFloat(0.06))
let inkCS = CGColorSpace(name: CGColorSpace.sRGB)!
let ictx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: inkCS,
                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ictx.translateBy(x: 0, y: S); ictx.scaleBy(x: 1, y: -1)
ictx.setFillColor(rgb(inkRGB.0, inkRGB.1, inkRGB.2))
ictx.setStrokeColor(rgb(inkRGB.0, inkRGB.1, inkRGB.2))
ictx.setLineJoin(.round); ictx.setLineCap(.round)
let ctx = ictx

typealias Prof = (CGFloat) -> CGFloat
var grain: CGFloat = 1   // scales pen tremor / width breathing (lower for the small master)
let even: Prof = { t in 0.82 + 0.18 * sin(.pi * t) }
let taper: Prof = { t in 1.0 - 0.9 * t }
let taperIn: Prof = { t in 0.15 + 0.85 * t }
let swell: Prof = { t in 0.25 + 0.75 * sin(.pi * min(1, t * 1.15)) }

// A variable-width, slightly wobbly pen stroke through `pts`.
func ink(_ pts: [CGPoint], _ w: CGFloat, _ prof: Prof = even, jit: CGFloat = 0.9, caps: Bool = true) {
    let q = sampleCR(pts)
    guard q.count >= 2 else { return }
    var s: [CGFloat] = [0]
    for i in 1..<q.count { s.append(s[i - 1] + len(sub(q[i], q[i - 1]))) }
    let L = max(s.last!, 1)
    let wc = Wobble(&rng), ww = Wobble(&rng), wh = Wobble(&rng)
    var lp: [CGPoint] = [], rp: [CGPoint] = [], ws: [CGFloat] = [], cs: [CGPoint] = []
    for i in q.indices {
        let d = norm(sub(q[min(i + 1, q.count - 1)], q[max(i - 1, 0)]))
        let n = pt(-d.y, d.x)
        // slow wander + a fine pen tremor; width breathes with pressure and nib grain
        let c = add(q[i], mul(n, grain * (jit * wc.at(s[i] / 240) + min(0.5, w * 0.05) * wh.at(s[i] / 9))))
        let wi = max(0.35, w * prof(s[i] / L) * (1 + grain * (0.13 * ww.at(s[i] / 80) + 0.07 * wh.at(s[i] / 15 + 0.3)))) / 2
        lp.append(add(c, mul(n, wi))); rp.append(sub(c, mul(n, wi))); ws.append(wi); cs.append(c)
    }
    let path = CGMutablePath()
    for i in 0..<(q.count - 1) {
        var quad = [lp[i], lp[i + 1], rp[i + 1], rp[i]]
        var area: CGFloat = 0
        for k in 0..<4 { let u = quad[k], v = quad[(k + 1) % 4]; area += u.x * v.y - v.x * u.y }
        if area < 0 { quad.reverse() }
        path.addLines(between: quad); path.closeSubpath()
    }
    if caps {
        for i in [0, q.count - 1] {
            path.addEllipse(in: CGRect(x: cs[i].x - ws[i], y: cs[i].y - ws[i], width: 2 * ws[i], height: 2 * ws[i]))
        }
    }
    ctx.addPath(path); ctx.fillPath()
}
func dot(_ c: CGPoint, _ r: CGFloat) {
    let rx = r * rng.r(0.9, 1.15), ry = r * rng.r(0.85, 1.05)
    ctx.fillEllipse(in: CGRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
}
// Closed blob through points (smooth), filled.
func blob(_ pts: [CGPoint], jit: CGFloat = 0.8) {
    let closed = pts + [pts[0], pts[1], pts[2]]
    let q = Array(sampleCR(closed).dropFirst(0))
    let wc = Wobble(&rng)
    let path = CGMutablePath()
    var first = true
    var acc: CGFloat = 0
    for (i, p) in q.enumerated() {
        if i > 0 { acc += len(sub(p, q[i - 1])) }
        let j = pt(p.x + jit * wc.at(acc / 60), p.y + jit * wc.at(acc / 60 + 0.37))
        if first { path.move(to: j); first = false } else { path.addLine(to: j) }
    }
    path.closeSubpath()
    ctx.addPath(path); ctx.fillPath()
}

// ---------- Hand-built stroke alphabet (unit cap height, y up, baseline 0) ----------
struct Glyph { var adv: CGFloat; var strokes: [[CGPoint]]; var dots: [CGPoint] = [] }
func ellipsePts(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, start: CGFloat = 0.25, n: Int = 12, over: CGFloat = 1.08) -> [CGPoint] {
    (0...n).map { k in
        let t = (start + over * CGFloat(k) / CGFloat(n)) * 2 * .pi
        return pt(cx + rx * cos(t), cy + ry * sin(t))
    }
}
let glyphs: [Character: Glyph] = [
    "K": Glyph(adv: 0.74, strokes: [P(0.06, 1.0, 0.04, 0.5, 0.03, 0.0), P(0.64, 1.02, 0.34, 0.66, 0.07, 0.42),
                                     P(0.2, 0.54, 0.44, 0.26, 0.68, 0.0)]),
    "k": Glyph(adv: 0.58, strokes: [P(0.05, 1.0, 0.04, 0.5, 0.03, 0.0), P(0.48, 0.66, 0.24, 0.44, 0.06, 0.32),
                                     P(0.16, 0.38, 0.32, 0.18, 0.52, 0.0)]),
    "·": Glyph(adv: 0.2, strokes: [], dots: [pt(0.07, 0.94)]),
    "(": Glyph(adv: 0.34, strokes: [P(0.3, 1.12, 0.1, 0.78, 0.05, 0.36, 0.26, -0.14)]),
    ")": Glyph(adv: 0.36, strokes: [P(0.04, 1.12, 0.24, 0.78, 0.29, 0.36, 0.07, -0.14)]),
    "X": Glyph(adv: 0.72, strokes: [P(0.0, 1.0, 0.31, 0.5, 0.64, -0.01), P(0.62, 1.02, 0.31, 0.5, 0.02, -0.02)]),
    "Y": Glyph(adv: 0.72, strokes: [P(0.0, 1.0, 0.18, 0.74, 0.34, 0.5), P(0.66, 1.02, 0.44, 0.64, 0.3, 0.3, 0.24, -0.02)]),
    "G": Glyph(adv: 0.78, strokes: [P(0.66, 0.86, 0.46, 1.0, 0.18, 0.92, 0.03, 0.6, 0.06, 0.2, 0.3, 0.0, 0.55, 0.06, 0.66, 0.3, 0.64, 0.48),
                                     P(0.36, 0.47, 0.5, 0.49, 0.68, 0.48)]),
    "r": Glyph(adv: 0.46, strokes: [P(0.03, 0.6, 0.03, 0.3, 0.03, 0.0), P(0.03, 0.32, 0.12, 0.52, 0.26, 0.6, 0.42, 0.56)]),
    "Q": Glyph(adv: 0.86, strokes: [P(0.4, 1.0, 0.1, 0.88, 0.02, 0.5, 0.12, 0.1, 0.4, 0.0, 0.66, 0.15, 0.74, 0.52, 0.62, 0.9, 0.38, 1.0),
                                     P(0.42, 0.26, 0.6, 0.08, 0.84, -0.14)]),
    "⊗": Glyph(adv: 0.8, strokes: [ellipsePts(0.37, 0.44, 0.35, 0.35), P(0.13, 0.68, 0.61, 0.2), P(0.61, 0.68, 0.13, 0.2)]),
    "f": Glyph(adv: 0.5, strokes: [P(0.58, 0.95, 0.44, 1.04, 0.3, 0.92, 0.24, 0.5, 0.2, 0.0, 0.12, -0.3, -0.04, -0.34),
                                     P(0.02, 0.58, 0.24, 0.6, 0.46, 0.6)]),
    "!": Glyph(adv: 0.32, strokes: [P(0.12, 1.02, 0.1, 0.62, 0.07, 0.3)], dots: [pt(0.07, 0.04)]),
    "*": Glyph(adv: 0.48, strokes: [P(0.24, 0.26, 0.24, 0.74), P(0.04, 0.38, 0.44, 0.62), P(0.04, 0.62, 0.44, 0.38)]),
    "T": Glyph(adv: 0.66, strokes: [P(-0.02, 0.98, 0.3, 1.0, 0.66, 1.03), P(0.32, 1.0, 0.3, 0.5, 0.31, 0.0)]),
    "c": Glyph(adv: 0.5, strokes: [P(0.44, 0.5, 0.28, 0.6, 0.08, 0.5, 0.02, 0.25, 0.14, 0.03, 0.3, 0.0, 0.44, 0.08)]),
    "h": Glyph(adv: 0.56, strokes: [P(0.04, 1.05, 0.03, 0.5, 0.02, 0.0), P(0.03, 0.36, 0.14, 0.56, 0.3, 0.6, 0.42, 0.48, 0.42, 0.0)]),
    "x": Glyph(adv: 0.5, strokes: [P(0.0, 0.6, 0.2, 0.3, 0.42, 0.0), P(0.42, 0.6, 0.2, 0.3, 0.0, 0.0)]),
    "y": Glyph(adv: 0.52, strokes: [P(0.0, 0.6, 0.1, 0.3, 0.22, 0.05), P(0.46, 0.6, 0.3, 0.2, 0.18, -0.2, 0.04, -0.36)]),
    "i": Glyph(adv: 0.26, strokes: [P(0.07, 0.6, 0.06, 0.3, 0.05, 0.0)], dots: [pt(0.08, 0.88)]),
    "s": Glyph(adv: 0.48, strokes: [P(0.4, 0.52, 0.24, 0.6, 0.06, 0.5, 0.1, 0.36, 0.3, 0.28, 0.42, 0.14, 0.26, 0.0, 0.02, 0.06)]),
    "t": Glyph(adv: 0.42, strokes: [P(0.16, 0.92, 0.15, 0.2, 0.2, 0.02, 0.36, 0.04), P(0.0, 0.58, 0.18, 0.59, 0.36, 0.6)]),
    "o": Glyph(adv: 0.52, strokes: [ellipsePts(0.24, 0.3, 0.22, 0.3, start: 0.3)]),
    "m": Glyph(adv: 0.72, strokes: [P(0.02, 0.6, 0.02, 0.3, 0.02, 0.0), P(0.02, 0.4, 0.1, 0.56, 0.2, 0.6, 0.28, 0.5, 0.29, 0.0),
                                     P(0.29, 0.42, 0.38, 0.57, 0.48, 0.6, 0.56, 0.48, 0.57, 0.0)]),
    "u": Glyph(adv: 0.56, strokes: [P(0.02, 0.6, 0.02, 0.2, 0.1, 0.02, 0.26, 0.0, 0.38, 0.12, 0.42, 0.35),
                                     P(0.43, 0.6, 0.42, 0.18, 0.47, 0.0)]),
    "ü": Glyph(adv: 0.56, strokes: [P(0.02, 0.6, 0.02, 0.2, 0.1, 0.02, 0.26, 0.0, 0.38, 0.12, 0.42, 0.35),
                                     P(0.43, 0.6, 0.42, 0.18, 0.47, 0.0)], dots: [pt(0.1, 0.84), pt(0.36, 0.84)]),
    "a": Glyph(adv: 0.56, strokes: [P(0.4, 0.46, 0.26, 0.6, 0.08, 0.5, 0.02, 0.22, 0.14, 0.02, 0.3, 0.04, 0.4, 0.22),
                                     P(0.42, 0.6, 0.4, 0.12, 0.48, 0.0)]),
    "v": Glyph(adv: 0.56, strokes: [P(0.0, 0.6, 0.12, 0.3, 0.22, 0.0, 0.22, 0.0, 0.34, 0.32, 0.46, 0.6, 0.52, 0.62)]),
    "e": Glyph(adv: 0.5, strokes: [P(0.04, 0.3, 0.42, 0.36, 0.38, 0.54, 0.22, 0.6, 0.06, 0.48, 0.02, 0.22, 0.14, 0.02, 0.3, 0.0, 0.44, 0.1)]),
    "n": Glyph(adv: 0.56, strokes: [P(0.02, 0.6, 0.02, 0.3, 0.02, 0.0), P(0.02, 0.4, 0.12, 0.56, 0.28, 0.6, 0.4, 0.48, 0.41, 0.0)]),
    "H": Glyph(adv: 0.74, strokes: [P(0.04, 1.0, 0.03, 0.5, 0.03, 0.0), P(0.62, 1.02, 0.6, 0.5, 0.58, 0.0), P(0.03, 0.52, 0.3, 0.5, 0.6, 0.5)]),
    "1": Glyph(adv: 0.46, strokes: [P(0.02, 0.76, 0.3, 1.0, 0.3, 1.0, 0.29, 0.5, 0.28, 0.0)]),
    "9": Glyph(adv: 0.64, strokes: [P(0.5, 0.74, 0.4, 0.96, 0.2, 1.0, 0.04, 0.82, 0.08, 0.56, 0.28, 0.48, 0.5, 0.62, 0.52, 0.74),
                                     P(0.52, 0.74, 0.48, 0.3, 0.38, 0.0)]),
    "7": Glyph(adv: 0.6, strokes: [P(0.0, 1.0, 0.26, 1.0, 0.54, 1.0, 0.54, 1.0, 0.36, 0.5, 0.18, 0.0)]),
    " ": Glyph(adv: 0.3, strokes: []),
]
func measure(_ s: String, _ size: CGFloat, track: CGFloat = 0.06) -> CGFloat {
    var w: CGFloat = 0
    for ch in s { w += (glyphs[ch]?.adv ?? 0.5) + track }
    return (w - track) * size
}
// Write `s` with its baseline starting at (x, base) in the current ink transform.
@discardableResult
func write(_ s: String, x: CGFloat, base: CGFloat, size: CGFloat, w: CGFloat, slant: CGFloat = 0.18,
           track: CGFloat = 0.06, wander: CGFloat = 0.035, jit: CGFloat = 0.018) -> CGFloat {
    var cx = x
    let wb = Wobble(&rng)
    for ch in s {
        guard let g = glyphs[ch] else { continue }
        let dy = wander * size * wb.at((cx - x) / (size * 6))
        let sc = rng.r(0.95, 1.05)
        let rot = rng.r(-0.05, 0.05)
        func map(_ p: CGPoint) -> CGPoint {
            let px = p.x + rng.r(-jit, jit), py = p.y + rng.r(-jit, jit)
            let rx = px * cos(rot) - (py - 0.5) * sin(rot), ry = px * sin(rot) + (py - 0.5) * cos(rot) + 0.5
            return pt(cx + (rx + slant * ry) * size * sc, base + dy - ry * size * sc)
        }
        let gw = ch == "⊗" ? w * 0.62 : w
        // quick pen: thin entry, swell, thin exit
        for st in g.strokes { ink(st.map(map), gw, { t in 0.5 + 0.5 * sin(.pi * t) }, jit: w * 0.09) }
        for d in g.dots { dot(map(d), w * 0.72) }
        cx += (g.adv + track) * size
    }
    return cx
}
// A math label built from pieces (text, size factor, baseline offset factor), centred at c.
func label(_ pieces: [(String, CGFloat, CGFloat)], center c: CGPoint, size: CGFloat, w: CGFloat, gap: CGFloat = 0.06) {
    var total: CGFloat = 0
    for (i, p) in pieces.enumerated() { total += measure(p.0, size * p.1) + (i > 0 ? gap * size : 0) }
    var x = c.x - total / 2
    for p in pieces {
        write(p.0, x: x, base: c.y + p.2 * size, size: size * p.1, w: w * (0.55 + 0.45 * p.1))
        x += measure(p.0, size * p.1) + gap * size
    }
}
// Hand arrow: shaft with pen pressure + two barbs.
func arrow(_ from: CGPoint, _ to: CGPoint, w: CGFloat, head: CGFloat, bow: CGFloat = 0, spread: CGFloat = 0.5) {
    let d = sub(to, from), n = norm(pt(-d.y, d.x))
    let m1 = add(add(from, mul(d, 0.33)), mul(n, bow)), m2 = add(add(from, mul(d, 0.66)), mul(n, bow))
    ink([from, m1, m2, to], w, { t in 0.9 + 0.1 * sin(.pi * t) - 0.12 * t })
    let dir = norm(sub(to, m2))
    for sgn in [CGFloat(1), -1] {
        let ang = spread * sgn
        let back = pt(-dir.x * cos(ang) + dir.y * sin(ang), -dir.y * cos(ang) - dir.x * sin(ang))
        let end = add(to, mul(back, head))
        let nn = pt(-back.y, back.x)
        let mid = add(add(to, mul(back, head * 0.5)), mul(nn, -head * 0.08 * sgn))
        ink([to, mid, end], w * 0.92, { t in 1.0 - 0.55 * t })
    }
}

// =====================================================================
// Layout (screen coords, y down). Tile = [100, 924]^2, corner radius 185.
// =====================================================================
let small = a.count >= 4 && a[3] == "small"
let row1: CGFloat = 370, row2: CGFloat = 616         // baselines
let colL: CGFloat = 422, colR: CGFloat = 662
let cap1: CGFloat = 60, cap2: CGFloat = 31
let w1: CGFloat = 8.4, w2: CGFloat = 5.6
let forkY: CGFloat = 490                              // fork shaft / T(f)ch_X line
let ridge: CGFloat = row2 + 8                         // top of the fire band's teeth
let komBase: CGFloat = 790, komSize: CGFloat = 64, komX: CGFloat = 170
var endX: CGFloat = 0

// ---------- Flames ----------
var frng = RNG(77)
// A filled tongue of flame: wide root, gently S-bent body, sharp pointed tip.
func tongue(_ x: CGFloat, _ baseY: CGFloat, h: CGFloat, w: CGFloat, lean: CGFloat, bend: CGFloat = 0, hook: CGFloat = 0) {
    let n = 40
    var c: [CGPoint] = []
    for k in 0...n {
        let t = CGFloat(k) / CGFloat(n)
        c.append(pt(x + lean * pow(t, 1.6) + bend * sin(.pi * 1.4 * t) + hook * pow(t, 6), baseY - h * t))
    }
    let wb = Wobble(&frng)
    var L: [CGPoint] = [], R: [CGPoint] = []
    for k in 0...n {
        let t = CGFloat(k) / CGFloat(n)
        let d = norm(sub(c[min(k + 1, n)], c[max(k - 1, 0)]))
        let nn = pt(-d.y, d.x)
        let half = w / 2 * pow(1 - t, 1.05) * (1 + 0.22 * sin(.pi * min(1, t * 1.6))) * (1 + 0.12 * wb.at(t * 1.7))
        L.append(add(c[k], mul(nn, half))); R.append(sub(c[k], mul(nn, half)))
    }
    let path = CGMutablePath()
    path.move(to: pt(x - w * 0.62, baseY + 6))
    for p in L { path.addLine(to: p) }
    for p in R.reversed() { path.addLine(to: p) }
    path.addLine(to: pt(x + w * 0.62, baseY + 6))
    path.closeSubpath()
    ctx.addPath(path); ctx.fillPath()
}
// Ragged band: irregular sawtooth whose peaks sit on `topAt` (valleys a little lower),
// and a torn lower edge `botAt` with drips and notches.
func band(_ x0: CGFloat, _ x1: CGFloat, top topAt: (CGFloat) -> CGFloat, bot botAt: (CGFloat) -> CGFloat,
          valley: ClosedRange<CGFloat>, step: ClosedRange<CGFloat>) {
    let path = CGMutablePath()
    path.move(to: pt(x0, botAt(x0)))
    var x = x0
    while x < x1 {
        path.addLine(to: pt(x, topAt(x) + frng.r(valley.lowerBound, valley.upperBound)))   // valley
        let st = frng.r(step.lowerBound, step.upperBound), lean = frng.r(0.2, 0.8)
        x += st * lean
        let low = frng.u() < 0.3 ? frng.r(5, 10) : 0                                        // some peaks stay low
        path.addLine(to: pt(x, topAt(x) + low + frng.r(-3, 3)))                             // sharp peak
        x += st * (1 - lean)
    }
    path.addLine(to: pt(x1, botAt(x1)))
    var bx = x1
    while bx > x0 {
        let y = botAt(bx), u = frng.u()
        if u < 0.16 {          // a torn point hanging down
            path.addLine(to: pt(bx, y + frng.r(7, 14))); bx -= frng.r(4, 8)
        } else if u < 0.30 {   // a notch
            path.addLine(to: pt(bx, y - frng.r(6, 12))); bx -= frng.r(4, 8)
        } else {
            path.addLine(to: pt(bx, y + frng.r(-3, 4))); bx -= frng.r(6, 14)
        }
    }
    path.closeSubpath()
    ctx.addPath(path); ctx.fillPath()
}
// Hard-edged filled polygon (hooves), slightly jittered.
func poly(_ pts: [CGPoint], jit: CGFloat = 0.6) {
    let path = CGMutablePath()
    path.addLines(between: pts.map { pt($0.x + rng.r(-jit, jit), $0.y + rng.r(-jit, jit)) })
    path.closeSubpath()
    ctx.addPath(path); ctx.fillPath()
}
// Cloven hoof with its toe pointing in direction `dir` (+1 right, -1 left), sole at y.
func hoof(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat = 1, dir: CGFloat = 1) {
    let q: [(CGFloat, CGFloat)] = [(-9, -15), (8, -15), (12, -6), (16, 0), (4, 1), (2, -5), (-1, 1), (-13, 1), (-12, -8)]
    poly(q.map { pt(x + dir * $0.0 * s, y + $0.1 * s) })
}
// Paper-coloured eye punched out of the ink.
func eye(_ c: CGPoint, _ r: CGFloat) {
    ctx.saveGState(); ctx.setBlendMode(.clear)
    ctx.fillEllipse(in: CGRect(x: c.x - r * 1.2, y: c.y - r, width: 2.4 * r, height: 2 * r))
    ctx.restoreGState()
}

// ---------- Devils ----------
// Lanky devil facing right, fork shaft at y=0, tip of the middle tine at x=0 (local units).
func leftDevil(tip: CGPoint, k: CGFloat, wk: CGFloat = 1, forkK: CGFloat = 1, reach: CGFloat = 0, face: Bool = true) {
    ctx.saveGState()
    ctx.translateBy(x: tip.x, y: tip.y); ctx.scaleBy(x: k, y: k); ctx.translateBy(x: -reach, y: 0)
    let W = { (v: CGFloat) in v * wk }
    // tail: curls back and up behind, barbed tip
    ink(P(-140, 2, -156, -6, -168, -22, -164, -40, -150, -44, -144, -34), W(6.5), { t in 1.0 - 0.45 * t })
    poly([pt(-148, -28), pt(-139, -43), pt(-133, -27), pt(-141, -31)])
    // back leg: thigh down-left, goat hock back, shin to the hoof
    ink(P(-136, 4, -150, 30, -164, 58, -160, 84, -166, 104), W(18), { t in 1.0 - 0.42 * t })
    hoof(-166, 114, 1.1 * wk, dir: -1)
    // front leg: knee forward, hock back, hoof
    ink(P(-122, 8, -102, 32, -86, 58, -96, 84, -92, 104), W(17), { t in 1.0 - 0.42 * t })
    hoof(-92, 114, 1.1 * wk)
    // torso: hips up to hunched shoulders, leaning hard into the thrust
    ink(P(-134, 10, -132, -14, -118, -34, -98, -46, -76, -52), W(30), { t in 0.9 + 0.1 * sin(.pi * t) })
    // head: side face, long snout to the right, two horns sweeping outward
    blob(P(-82, -64, -76, -80, -60, -86, -46, -80, -36, -72, -16, -70, -4, -68, -6, -61, -28, -55, -46, -50, -64, -48, -80, -54))
    ink(P(-74, -78, -84, -96, -98, -108), W(9.5), taper)           // back horn
    ink(P(-54, -82, -48, -100, -36, -112), W(9), taper)            // front horn
    ink(P(-46, -54, -44, -44, -48, -36), W(5), taper)              // goatee
    if face { eye(pt(-52, -70), 3.2) }
    // arms: both forward to the shaft
    ink(P(-82, -50, -72, -30, -62, -12, -54, -2), W(12), { t in 1.0 - 0.25 * t })
    ink(P(-96, -46, -104, -26, -100, -8, -94, 0), W(12), { t in 1.0 - 0.25 * t })
    dot(pt(-52, -1), 8.5 * wk); dot(pt(-93, 0), 8.5 * wk)
    // the fork: long shaft, a curved crosspiece and three tines
    let F = { (v: CGFloat) in v * wk * forkK }
    let sp: CGFloat = forkK > 1 ? 1.35 : 1    // spread the tines when they are drawn fat
    ink(P(-166, 3, -100, 1.5, -26 + reach, 0), F(9), { _ in 1 }, jit: 0.4)
    ctx.translateBy(x: reach, y: 0)
    ink(P(-14, -15 * sp, -24, -12 * sp, -28, 0, -24, 12 * sp, -14, 15 * sp), F(7))
    for yy in [CGFloat(-14) * sp, 0, 14 * sp] {
        ink(P(yy == 0 ? -26 : -16, yy, -8, yy * 1.02, 0, yy * 1.05), F(6.5), { t in 1.0 - 0.45 * t })
    }
    ctx.restoreGState()
}
// Small devil seen in profile facing left, sitting just right of the flame heap, trident upright.
// Local units: staff at x=0, seat (hips) at y=0.
func rightDevil(at o: CGPoint, k: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: o.x, y: o.y); ctx.scaleBy(x: k, y: k)
    // trident: staff from below the seat to above the head, three prongs
    ink(P(0, 96, 0.5, -40, 0, -182), 6.6, { _ in 1 }, jit: 0.4)
    ink(P(-15, -200, -14, -188, -7, -182, 0, -181, 7, -182, 14, -188, 15, -200), 4.8)
    ink(P(-15, -198, -16, -212, -15, -226), 4.6, taper)
    ink(P(0, -182, 0, -206, 0, -232), 4.6, taper)
    ink(P(15, -198, 16, -212, 15, -226), 4.6, taper)
    // tail: from the rump round the staff, barbed
    ink(P(-30, 6, -14, 14, 4, 10, 9, 0, 2, -8, -6, -4), 5, { t in 1.0 - 0.4 * t })
    poly([pt(-4, -2), pt(-14, -10), pt(-12, 2)])
    // torso
    ink(P(-38, 2, -40, -24, -40, -50, -38, -70), 25, { t in 1.0 - 0.15 * t })
    ctx.saveGState(); ctx.translateBy(x: -36, y: -86); ctx.scaleBy(x: 1.14, y: 1.14); ctx.translateBy(x: 36, y: 86)
    // head: round skull, long flat snout pointing left, two horns angled up and out, chin tuft
    blob(P(-56, -92, -48, -104, -32, -106, -20, -98, -18, -84, -26, -74, -38, -72, -52, -76, -72, -78, -88, -82, -88, -88, -72, -90))
    ink(P(-48, -100, -60, -116, -74, -124), 7.5, taper)
    ink(P(-28, -102, -20, -118, -10, -126), 7.5, taper)
    ink(P(-52, -76, -54, -66, -58, -58), 4.6, taper)
    eye(pt(-44, -90), 2.8)
    ctx.restoreGState()
    // arm to the staff, hand gripping
    ink(P(-34, -56, -22, -52, -8, -54), 10)
    dot(pt(-1, -54), 7.5)
    // legs: front one reaching left and down, foot plunged into the flames; back one down to a hoof
    ink(P(-40, -6, -60, -6, -80, -2, -92, 22, -100, 50), 17, { t in 1.0 - 0.22 * t })   // into the fire
    ink(P(-30, 0, -46, 8, -56, 18, -44, 40, -32, 58), 16, { t in 1.0 - 0.22 * t })       // folded under
    hoof(-30, 68, 1.0, dir: -1)
    ctx.restoreGState()
}

let sc: CGFloat = small ? 1 : 0.955     // main scene drawn slightly inset from the tile edge
func scr(_ v: CGFloat) -> CGFloat { 512 + sc * (v - 512) }
if !small {
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: sc, y: sc); ctx.translateBy(x: -512, y: -512)
    // ---------- The fire: a jagged band right under the bottom row, tall at both ends ----------
    let bx0: CGFloat = 228, bx1: CGFloat = 846
    band(bx0, bx1, top: { x in ridge + 16 * (1 - min(1, (x - bx0) / 50)) },
         bot: { x in
            let rampL = min(1, (x - bx0) / 70), rampR = min(1, (bx1 - x) / 24)
            return ridge + 42 - 12 * (1 - rampL * rampR)
         }, valley: 9...19, step: 9...20)
    // Left end: broad pointed tongues, growing toward the fork but staying under it.
    let leftT: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [   // x, h, w, lean, bend, hook
        (242, 70, 34, -14, -8, -4), (258, 100, 40, -12, -12, -8), (276, 122, 42, -6, 14, -10), (293, 118, 38, -4, -14, 8),
        (304, 82, 26, -12, -10, 0),
    ]
    for (x, h, w, l, b, hk) in leftT { tongue(x, ridge + 24, h: h, w: w, lean: l, bend: b, hook: hk) }
    // Right end: a tall flame heap just past GrK(Y)⊗Q, licking up and leaning away from the devil.
    let rightT: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [   // x, h, w, lean, bend, hook
        (780, 120, 40, -26, 14, -8), (784, 196, 50, -24, -20, -14), (796, 236, 50, -12, 20, -16), (806, 168, 42, -6, -18, 12),
        (812, 100, 40, -8, 10, 0), (796, 110, 50, -6, 0, 0),
    ]
    for (x, h, w, l, b, hk) in rightT { tongue(x + 14, ridge + 30, h: h, w: w, lean: l, bend: b, hook: hk) }
    // the heap's solid foot
    poly(P(792, ridge + 34, 794, ridge + 6, 802, ridge - 26, 810, ridge - 40, 826, ridge - 30, 838, ridge - 6, 846, ridge + 14, 843, ridge + 28, 828, ridge + 36, 812, ridge + 38))

    // ---------- The square ----------
    label([("K·(X)", 1, 0)], center: pt(colL, row1), size: cap1, w: w1)
    label([("K·(Y)", 1, 0)], center: pt(colR, row1), size: cap1, w: w1)
    label([("Gr", 1, 0), ("K·(X)", 1, 0), ("⊗Q", 1, 0)], center: pt(colL - 2, row2), size: cap2, w: w2, gap: 0.14)
    label([("Gr", 1, 0), ("K·(Y)", 1, 0), ("⊗Q", 1, 0)], center: pt(colR + 2, row2), size: cap2, w: w2, gap: 0.14)
    arrow(pt(colL + 88, row1 - 28), pt(colR - 92, row1 - 30), w: 13, head: 28, bow: 3)               // f_!
    arrow(pt(colL + 98, row2 - 13), pt(colR - 98, row2 - 13), w: 10, head: 20, bow: -2)              // f_*
    arrow(pt(colL - 3, row1 + 24), pt(colL + 1, row2 - cap2 - 16), w: 20, head: 30, bow: 3, spread: 0.6)   // T(f)ch_X
    arrow(pt(colR + 2, row1 + 24), pt(colR - 2, row2 - cap2 - 16), w: 15, head: 26, bow: -3, spread: 0.6)  // ch_Y
    label([("f", 1, 0), ("!", 0.62, 0.12)], center: pt((colL + colR) / 2 - 2, row1 - 56), size: 38, w: 4.8, gap: 0.02)
    label([("f", 1, 0), ("*", 0.62, 0.05)], center: pt((colL + colR) / 2 - 2, row2 - 36), size: 28, w: 4.2, gap: 0.0)
    label([("T(f)", 1, 0), ("ch", 1, 0), ("X", 0.56, 0.24)], center: pt(colL - 66, forkY + 10), size: 26, w: 4.0, gap: 0.04)
    label([("ch", 1, 0), ("Y", 0.56, 0.24)], center: pt(colR + 46, forkY + 10), size: 30, w: 4.2, gap: 0.03)

    // ---------- Devils ----------
    let tfLeft = colL - 66 - (measure("T(f)", 26) + measure("ch", 26) + measure("X", 26 * 0.56) + 2 * 0.04 * 26) / 2
    let tineX = tfLeft - 22
    leftDevil(tip: pt(tineX, forkY), k: 0.96)
    rightDevil(at: pt(902, 546), k: 1.0)
    print("T(f) label left=\(Int(tfLeft)) tine tip=\(Int(tineX)) ridge=\(Int(ridge)) row2=\(Int(row2))")

    // ---------- "ist kommutatif!" and the title scrawl ----------
    endX = write("ist kommutatif!", x: komX, base: komBase, size: komSize, w: 6.4, slant: 0.16, track: 0.03)
    ctx.saveGState()
    ctx.translateBy(x: 160, y: 332); ctx.rotate(by: -0.9)
    write("Hexenküche", x: 0, base: 0, size: 26, w: 3.4, slant: 0.05, track: 0.02)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.translateBy(x: 166, y: 374); ctx.rotate(by: -0.3)
    write("1971", x: 0, base: 0, size: 36, w: 7.5, slant: 0.08, track: 0.06)
    ctx.restoreGState()
    ctx.restoreGState()
} else {
    // ---------- Small master (for 32/16 px): square skeleton, fire band, devil + fork ----------
    grain = 0.25
    let L: CGFloat = 512, R: CGFloat = 826, T: CGFloat = 262, B: CGFloat = 548
    let sw: CGFloat = 60
    for c in [pt(L, T), pt(R, T), pt(L, B), pt(R, B)] { dot(c, 40) }
    arrow(pt(L + 58, T), pt(R - 64, T), w: sw, head: 70, bow: 0, spread: 0.72)
    arrow(pt(L + 58, B), pt(R - 64, B), w: sw * 0.85, head: 64, bow: 0, spread: 0.72)
    arrow(pt(L, T + 58), pt(L, B - 66), w: sw, head: 70, bow: 0, spread: 0.72)
    arrow(pt(R, T + 58), pt(R, B - 66), w: sw * 0.85, head: 64, bow: 0, spread: 0.72)
    // fire: thick band with a few big pointed tongues, tallest under the fork and at the right end
    let fx0: CGFloat = 190, fx1: CGFloat = 860
    band(fx0, fx1, top: { _ in 690 }, bot: { x in 790 - 34 * (1 - min(1, (x - fx0) / 90) * min(1, (fx1 - x) / 90)) },
         valley: 6...16, step: 40...60)
    let teeth: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [(254, 120, 96, -30, -10), (340, 170, 116, -14, 14), (440, 100, 110, 8, -8),
                                                                  (560, 96, 110, -8, 8), (680, 110, 110, 8, -8), (800, 120, 120, -16, 14)]
    for (x, h, w, l, b) in teeth { tongue(x, 724, h: h, w: w, lean: l, bend: b) }
    // devil with fork, aimed at the left arrow
    leftDevil(tip: pt(L - 52, 404), k: 1.42, wk: 2.1, forkK: 1.3, reach: 28, face: false)
}
let inkImage = ictx.makeImage()!
// Check: no ink of the title scrawl within 30px of the rounded tile edge (upper-left quadrant).
if !small, let data = ictx.data {
    let bpr = ictx.bytesPerRow
    let px = data.bindMemory(to: UInt8.self, capacity: bpr * Int(S))
    let inner = CGPath(roundedRect: CGRect(x: 130, y: 130, width: 764, height: 764), cornerWidth: 155, cornerHeight: 155, transform: nil)
    var bad = 0, minD: CGFloat = 999
    for y in 100..<420 { for x in 100..<420 {
        // bitmap rows are stored top-down; our drawing is y-down, so row y == screen y
        if px[y * bpr + x * 4 + 3] > 40 {
            if !inner.contains(pt(CGFloat(x), CGFloat(y))) { bad += 1 }
            let dx = max(0, 285 - CGFloat(x)), dy = max(0, 285 - CGFloat(y))
            minD = min(minD, 185 - hypot(dx, dy), CGFloat(x) - 100, CGFloat(y) - 100)
        }
    } }
    print("upper-left ink pixels outside 30px inset: \(bad); min distance to tile edge: \(Int(minD))")
}

// =====================================================================
// Paper tile and compositing
// =====================================================================
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let m = NSGraphicsContext.current!.cgContext
let inset: CGFloat = 100
let tileRect = CGRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
let tile = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Soft drop shadow only.
m.saveGState()
m.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: rgb(0, 0, 0, 0.30))
m.setFillColor(rgb(0.93, 0.90, 0.82)); m.addPath(tile); m.fillPath()
m.restoreGState()

m.saveGState()
m.addPath(tile); m.clip()
// Old off-white paper.
let paperG = CGGradient(colorsSpace: inkCS, colors: [rgb(0.965, 0.945, 0.895), rgb(0.945, 0.92, 0.86), rgb(0.915, 0.88, 0.80)] as CFArray,
                        locations: [0, 0.5, 1])!
m.drawLinearGradient(paperG, start: pt(0, 924), end: pt(0, 100), options: [])
var grng = RNG(7)
// grain
for _ in 0..<12000 {
    let x = grng.r(100, 924), y = grng.r(100, 924), r = grng.r(0.5, 1.6)
    let dark = grng.u() < 0.55
    m.setFillColor(dark ? rgb(0.42, 0.33, 0.22, grng.r(0.025, 0.07)) : rgb(1, 1, 1, grng.r(0.10, 0.28)))
    m.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
}
// fibres
for _ in 0..<420 {
    let x = grng.r(100, 924), y = grng.r(100, 924)
    let ang = grng.r(0, .pi), l = grng.r(8, 34), bend = grng.r(-5, 5)
    m.setStrokeColor(grng.u() < 0.7 ? rgb(0.50, 0.40, 0.28, grng.r(0.05, 0.11)) : rgb(1, 1, 1, grng.r(0.18, 0.35)))
    m.setLineWidth(grng.r(0.5, 1.1))
    m.move(to: pt(x, y))
    m.addQuadCurve(to: pt(x + l * cos(ang), y + l * sin(ang)),
                   control: pt(x + l * 0.5 * cos(ang) - bend * sin(ang), y + l * 0.5 * sin(ang) + bend * cos(ang)))
    m.strokePath()
}
// foxing: a few soft rust spots
for _ in 0..<16 {
    let c = pt(grng.r(120, 904), grng.r(120, 904)), r = grng.r(4, 30)
    let al = grng.r(0.05, 0.13)
    let g = CGGradient(colorsSpace: inkCS, colors: [rgb(0.62, 0.42, 0.20, al), rgb(0.62, 0.42, 0.20, al * 0.5), rgb(0.62, 0.42, 0.20, 0)] as CFArray,
                       locations: [0, 0.45, 1])!
    m.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: pt(c.x + r * 0.2, c.y - r * 0.1), endRadius: r, options: [])
    if grng.u() < 0.6 { m.setFillColor(rgb(0.50, 0.32, 0.15, al * 1.4)); m.fillEllipse(in: CGRect(x: c.x - 1.2, y: c.y - 1.2, width: 2.4, height: 2.4)) }
}
// gentle vignette / age toning at the edges
let vig = CGGradient(colorsSpace: inkCS, colors: [rgb(0.55, 0.40, 0.22, 0), rgb(0.55, 0.40, 0.22, 0.0), rgb(0.52, 0.37, 0.20, 0.20)] as CFArray,
                     locations: [0, 0.6, 1])!
m.drawRadialGradient(vig, startCenter: pt(512, 520), startRadius: 0, endCenter: pt(512, 520), endRadius: 600, options: [])

// Ink: a soft bleed halo, then the sharp ink multiplied into the paper.
let full = CGRect(x: 0, y: 0, width: S, height: S)
m.saveGState()
m.setAlpha(0.55)
m.setShadow(offset: .zero, blur: 3.0, color: rgb(inkRGB.0, inkRGB.1, inkRGB.2, 0.9))
m.draw(inkImage, in: full)
m.restoreGState()
m.setBlendMode(.multiply)
m.setAlpha(0.96)
m.draw(inkImage, in: full)
m.setBlendMode(.normal); m.setAlpha(1)
// Tiny amber Halmos tombstone after the "!" (paper coords are y-up).
if !small {
    let sz: CGFloat = 22 * sc, bx = scr(endX + 4), by = S - scr(komBase)
    m.setBlendMode(.multiply)
    m.setFillColor(rgb(0.90, 0.58, 0.14, 0.95))
    let r = CGMutablePath()
    r.move(to: pt(bx, by)); r.addLine(to: pt(bx + sz + 1, by + 0.5)); r.addLine(to: pt(bx + sz, by + sz + 1)); r.addLine(to: pt(bx - 0.5, by + sz))
    r.closeSubpath()
    m.addPath(r); m.fillPath()
    m.setBlendMode(.normal)
}
// a whisper of paper grain over the ink so it sits in the sheet
for _ in 0..<2500 {
    let x = grng.r(100, 924), y = grng.r(100, 924), r = grng.r(0.6, 1.4)
    m.setFillColor(rgb(0.9, 0.86, 0.78, grng.r(0.04, 0.10)))
    m.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
}
m.restoreGState()

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
print("wrote \(a[2]); kommutatif ends at x=\(Int(endX))")
