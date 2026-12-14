// Lemma icon proposal "grr-close-tight": a tight, paper-only crop of the
// scene at the top of Grothendieck's 1971 "Hexenkueche" note. The GRR square
// is drawn large, cooking over a band of scratchy black flames, while a lanky
// devil lunges in from the left edge and thrusts a pitchfork at the diagram.
// Everything is hand-authored vector ink (CoreGraphics), nothing is traced or
// sampled from the scan. Letters are built from pen strokes.
// Usage: swift make.swift <fontsDir> <out.png> [small]
//   (fontsDir is unused: no font skeleton needed)
//   "small" renders a simplified master for 32/16 px: square skeleton, fire band, devil + fork, no labels.
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: swift make.swift <fontsDir> <out.png> [small]"); exit(1) }
let outPath = args[2]
let small = args.count >= 4 && args[3] == "small"

let S: CGFloat = 1024

// ====================== Layout constants (y grows downward; pre-shift scene coords) ======================
let tileInset: CGFloat = 100, tileRadius: CGFloat = 185
let sceneShift: CGFloat = 60                           // whole ink scene moved down to fill the tile
let colL: CGFloat = 454, colR: CGFloat = 744          // diagram column centres
let topBase: CGFloat = 300, topCap: CGFloat = 76       // K(X) -> K(Y)
let botBase: CGFloat = 598, botCap: CGFloat = 56       // Gr K(X) -> Gr K(Y)
let grScale: CGFloat = 0.78                            // "Gr" is written a little smaller, lighter pen
let nodeW: CGFloat = 18, botW: CGFloat = 15            // pen widths of node labels
let labCap: CGFloat = 48, labW: CGFloat = 11           // f_! / f_* labels
let vCap: CGFloat = 40, vW: CGFloat = 9                // T(f)ch_X / ch_Y labels
let devilO = CGPoint(x: 34, y: 478)                    // where local (40,215) of the devil lands (= fork shaft)
let devilKX: CGFloat = 0.64, devilKY: CGFloat = 0.84   // devil scale (lanky: taller than wide)
let tineX: CGFloat = 528, tipX: CGFloat = 640          // fork crossbar / tine tips (devil-local x)
let fireTop: CGFloat = 612                             // top of the grass ridge, just under the bottom row
let ridgeY: CGFloat = fireTop + 12                     // top edge of the solid band
let fireBot: CGFloat = ridgeY + 64                     // ragged lower edge of the band
let fireL: CGFloat = 266, fireR: CGFloat = 950
let nodeTrack: CGFloat = 0.12
// A/B-tested: the diagonal "1971" of the note muddies the devil at 32px, so it is off by default (YEAR=1 to show).
let showYear = ProcessInfo.processInfo.environment["YEAR"] != nil
let yearX: CGFloat = 158, yearY: CGFloat = 352, yearCap: CGFloat = 62   // "1971"
let bangX: CGFloat = 806, bangBase: CGFloat = 806      // "!" + amber tombstone, under the fire at right

// ====================== Deterministic randomness ======================
struct RNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x2545F4914F6CDD1D &+ 0x9E3779B97F4A7C15 }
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
// Smooth 1-D noise in [-1,1].
struct Wobble {
    var f: [CGFloat] = [], p: [CGFloat] = []
    init(_ g: inout RNG) { for k in 0..<3 { f.append(CGFloat(k + 1) * g.r(0.7, 1.5)); p.append(g.r(0, 2 * .pi)) } }
    func at(_ t: CGFloat) -> CGFloat { (sin(f[0] * t * 2 * .pi + p[0]) + 0.5 * sin(f[1] * t * 2 * .pi + p[1]) + 0.33 * sin(f[2] * t * 2 * .pi + p[2])) / 1.83 }
}

// ====================== Geometry ======================
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func add(_ a: CGPoint, _ b: CGPoint) -> CGPoint { pt(a.x + b.x, a.y + b.y) }
func sub(_ a: CGPoint, _ b: CGPoint) -> CGPoint { pt(a.x - b.x, a.y - b.y) }
func mul(_ a: CGPoint, _ k: CGFloat) -> CGPoint { pt(a.x * k, a.y * k) }
func len(_ a: CGPoint) -> CGFloat { hypot(a.x, a.y) }
func norm(_ a: CGPoint) -> CGPoint { let l = max(len(a), 1e-6); return pt(a.x / l, a.y / l) }
func perp(_ a: CGPoint) -> CGPoint { pt(-a.y, a.x) }

// Catmull-Rom spline through the given points (open), densely sampled.
func spline(_ q: [CGPoint], per: Int = 18) -> [CGPoint] {
    guard q.count > 1 else { return q }
    if q.count == 2 {
        return (0...per).map { i in let t = CGFloat(i) / CGFloat(per); return add(q[0], mul(sub(q[1], q[0]), t)) }
    }
    var out: [CGPoint] = []
    let ext = [add(q[0], sub(q[0], q[1]))] + q + [add(q[q.count - 1], sub(q[q.count - 1], q[q.count - 2]))]
    for i in 1..<(ext.count - 2) {
        let p0 = ext[i - 1], p1 = ext[i], p2 = ext[i + 1], p3 = ext[i + 2]
        for j in 0..<per {
            let t = CGFloat(j) / CGFloat(per), t2 = t * t, t3 = t2 * t
            let x = 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
            let y = 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
            out.append(pt(x, y))
        }
    }
    out.append(q[q.count - 1])
    return out
}
func closedSpline(_ q: [CGPoint], per: Int = 14) -> [CGPoint] {
    let n = q.count
    var out: [CGPoint] = []
    for i in 0..<n {
        let p0 = q[(i - 1 + n) % n], p1 = q[i], p2 = q[(i + 1) % n], p3 = q[(i + 2) % n]
        for j in 0..<per {
            let t = CGFloat(j) / CGFloat(per), t2 = t * t, t3 = t2 * t
            let x = 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
            let y = 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
            out.append(pt(x, y))
        }
    }
    return out
}

// ====================== Canvas ======================
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: S)
ctx.scaleBy(x: 1, y: -1)            // y-down from here on
ctx.setLineCap(.round); ctx.setLineJoin(.round)
func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
let ink = col(0.075, 0.065, 0.06)
let amber = col(0.88, 0.56, 0.12)

// ====================== Pen primitives ======================
// A variable-width wobbly pen stroke through `q` (Catmull-Rom). `prof(t)` = pressure.
func pen(_ q: [CGPoint], _ w: CGFloat, seed: UInt64, jit: CGFloat = 1.6,
         prof: (CGFloat) -> CGFloat = { t in 0.78 + 0.32 * sin(.pi * min(1, t * 1.15)) - 0.18 * t },
         caps: Bool = true, color: CGColor = ink) {
    var g = RNG(seed)
    let wc = Wobble(&g), ww = Wobble(&g)
    let pts = spline(q)
    var L: [CGFloat] = [0]
    for i in 1..<pts.count { L.append(L[i - 1] + len(sub(pts[i], pts[i - 1]))) }
    let total = max(L.last!, 1)
    var lft: [CGPoint] = [], rgt: [CGPoint] = []
    var widths: [CGFloat] = []
    for i in 0..<pts.count {
        let t = L[i] / total
        let a = pts[max(0, i - 1)], b = pts[min(pts.count - 1, i + 1)]
        let n = perp(norm(sub(b, a)))
        let c = add(pts[i], mul(n, jit * wc.at(L[i] / 180)))
        let hw = 0.5 * w * prof(t) * (1 + 0.14 * ww.at(L[i] / 90))
        widths.append(hw)
        lft.append(add(c, mul(n, hw))); rgt.append(sub(c, mul(n, hw)))
    }
    ctx.setFillColor(color)
    ctx.beginPath()
    ctx.move(to: lft[0])
    for p in lft.dropFirst() { ctx.addLine(to: p) }
    for p in rgt.reversed() { ctx.addLine(to: p) }
    ctx.closePath()
    ctx.fillPath()
    if caps {
        for (p, hw) in [(add(lft[0], rgt[0]), widths[0]), (add(lft.last!, rgt.last!), widths.last!)] {
            let c = mul(p, 0.5)
            ctx.fillEllipse(in: CGRect(x: c.x - hw, y: c.y - hw, width: 2 * hw, height: 2 * hw))
        }
    }
}
// A filled blob through points (closed Catmull-Rom) with edge jitter.
func blob(_ q: [CGPoint], seed: UInt64, jit: CGFloat = 1.5, color: CGColor = ink) {
    var g = RNG(seed)
    let wv = Wobble(&g)
    let pts = closedSpline(q)
    ctx.setFillColor(color)
    ctx.beginPath()
    for (i, p) in pts.enumerated() {
        let t = CGFloat(i) / CGFloat(pts.count)
        let a = pts[(i - 1 + pts.count) % pts.count], b = pts[(i + 1) % pts.count]
        let n = perp(norm(sub(b, a)))
        let pp = add(p, mul(n, jit * wv.at(t * 6)))
        if i == 0 { ctx.move(to: pp) } else { ctx.addLine(to: pp) }
    }
    ctx.closePath()
    ctx.fillPath()
}
// A flame tongue: filled, tapering to a point along a centreline.
func tongue(_ q: [CGPoint], base: CGFloat, seed: UInt64, color: CGColor = ink) {
    pen(q, base, seed: seed, jit: 1.2, prof: { t in max(0.04, pow(1 - t, 0.85)) + 0.02 }, caps: false, color: color)
}

// ====================== Hand lettering ======================
// Glyphs in a unit box: x right, y UP, baseline 0, cap height 1. Each glyph = strokes.
struct Glyph { var strokes: [[CGPoint]]; var adv: CGFloat; var dots: [CGPoint] = []; var wk: CGFloat = 1 }
let G: [Character: Glyph] = [
    "K": Glyph(strokes: [[pt(0.10, 1.02), pt(0.07, 0.5), pt(0.04, -0.01)],
                         [pt(0.64, 1.03), pt(0.40, 0.74), pt(0.09, 0.44)],
                         [pt(0.26, 0.58), pt(0.46, 0.30), pt(0.70, 0.0)]], adv: 0.78),
    "X": Glyph(strokes: [[pt(0.02, 1.02), pt(0.32, 0.52), pt(0.64, -0.01)],
                         [pt(0.62, 1.03), pt(0.33, 0.50), pt(0.02, -0.02)]], adv: 0.72),
    "Y": Glyph(strokes: [[pt(0.0, 1.02), pt(0.18, 0.74), pt(0.33, 0.50)],
                         [pt(0.68, 1.04), pt(0.47, 0.75), pt(0.33, 0.50), pt(0.29, 0.22), pt(0.27, -0.02)]], adv: 0.72),
    "(": Glyph(strokes: [[pt(0.30, 1.12), pt(0.12, 0.80), pt(0.09, 0.26), pt(0.25, -0.12)]], adv: 0.36, wk: 0.72),
    ")": Glyph(strokes: [[pt(0.06, 1.12), pt(0.23, 0.80), pt(0.25, 0.26), pt(0.09, -0.12)]], adv: 0.36, wk: 0.72),
    "G": Glyph(strokes: [[pt(0.66, 0.84), pt(0.46, 1.01), pt(0.18, 0.93), pt(0.04, 0.55), pt(0.10, 0.13),
                          pt(0.34, -0.01), pt(0.58, 0.10), pt(0.64, 0.40), pt(0.62, 0.02)],
                         [pt(0.40, 0.42), pt(0.74, 0.44)]], adv: 0.84),
    "r": Glyph(strokes: [[pt(0.04, 0.64), pt(0.05, 0.30), pt(0.04, -0.01)],
                         [pt(0.05, 0.36), pt(0.16, 0.58), pt(0.32, 0.66), pt(0.46, 0.60)]], adv: 0.56),
    "f": Glyph(strokes: [[pt(0.60, 0.98), pt(0.46, 1.07), pt(0.33, 0.96), pt(0.28, 0.50), pt(0.22, 0.02), pt(0.14, -0.16), pt(0.03, -0.19)],
                         [pt(0.06, 0.60), pt(0.52, 0.64)]], adv: 0.62),
    "c": Glyph(strokes: [[pt(0.48, 0.56), pt(0.32, 0.67), pt(0.12, 0.58), pt(0.04, 0.30), pt(0.13, 0.04), pt(0.32, -0.01), pt(0.50, 0.10)]], adv: 0.58),
    "h": Glyph(strokes: [[pt(0.07, 1.04), pt(0.05, 0.5), pt(0.03, -0.01)],
                         [pt(0.05, 0.34), pt(0.18, 0.58), pt(0.36, 0.66), pt(0.48, 0.52), pt(0.49, 0.24), pt(0.53, -0.01)]], adv: 0.66),
    "!": Glyph(strokes: [[pt(0.14, 1.04), pt(0.11, 0.62), pt(0.08, 0.30)]], adv: 0.34, dots: [pt(0.07, 0.04)]),
    "*": Glyph(strokes: [[pt(0.02, 0.86), pt(0.40, 0.48)], [pt(0.40, 0.86), pt(0.02, 0.48)], [pt(0.21, 0.94), pt(0.21, 0.40)]], adv: 0.48),
    "T": Glyph(strokes: [[pt(0.0, 0.99), pt(0.30, 1.02), pt(0.62, 1.0)],
                         [pt(0.32, 1.0), pt(0.30, 0.5), pt(0.27, -0.01)]], adv: 0.62),
    " ": Glyph(strokes: [], adv: 0.22),
    "1": Glyph(strokes: [[pt(0.08, 0.76), pt(0.30, 1.02), pt(0.28, 0.5), pt(0.25, -0.01)]], adv: 0.46),
    "9": Glyph(strokes: [[pt(0.52, 0.80), pt(0.40, 0.99), pt(0.18, 0.98), pt(0.06, 0.78), pt(0.14, 0.56), pt(0.36, 0.52), pt(0.52, 0.70)],
                         [pt(0.52, 0.80), pt(0.48, 0.34), pt(0.30, -0.01)]], adv: 0.62),
    "7": Glyph(strokes: [[pt(0.04, 0.98), pt(0.30, 1.0), pt(0.58, 1.01), pt(0.38, 0.5), pt(0.24, -0.01)]], adv: 0.60),
]
// Measures and draws a word. `x` is the left edge, baseline y. Returns width.
func wordWidth(_ s: String, cap: CGFloat, track: CGFloat = 0.04) -> CGFloat {
    var w: CGFloat = 0
    for ch in s { w += (G[ch]!.adv + track) * cap }
    return w - track * cap
}
func write(_ s: String, x: CGFloat, base: CGFloat, cap: CGFloat, w: CGFloat, seed: UInt64,
           track: CGFloat = 0.04, slant: CGFloat = 0.06, wander: CGFloat = 0.035) {
    var g = RNG(seed)
    var cx = x
    var k = 0
    for ch in s {
        let gl = G[ch]!
        let dy = g.r(-wander, wander) * cap          // baseline wander
        let rot = g.r(-0.05, 0.05)
        let sc = cap * g.r(0.96, 1.04)
        func tr(_ p: CGPoint) -> CGPoint {
            let px = p.x - gl.adv / 2, py = p.y - 0.5
            let rx = px * cos(rot) - py * sin(rot), ry = px * sin(rot) + py * cos(rot)
            let ux = rx + gl.adv / 2 + slant * (ry + 0.5), uy = ry + 0.5
            return pt(cx + ux * sc, base + dy - uy * sc)
        }
        for (j, st) in gl.strokes.enumerated() {
            let q = st.map { tr($0) }
            pen(q, w * gl.wk * g.r(0.92, 1.08), seed: seed &* 131 &+ UInt64(k * 17 + j), jit: w * 0.08)
        }
        for d in gl.dots {
            let c = tr(d), r = w * 0.72
            blob([pt(c.x - r, c.y), pt(c.x, c.y - r * 0.9), pt(c.x + r, c.y), pt(c.x, c.y + r)], seed: seed &+ 99, jit: 0.6)
        }
        cx += (gl.adv + track) * cap
        k += 1
    }
}
func writeCentered(_ s: String, cx: CGFloat, base: CGFloat, cap: CGFloat, w: CGFloat, seed: UInt64, track: CGFloat = 0.04) -> (CGFloat, CGFloat) {
    let wd = wordWidth(s, cap: cap, track: track)
    write(s, x: cx - wd / 2, base: base, cap: cap, w: w, seed: seed, track: track)
    return (cx - wd / 2, cx + wd / 2)
}

// Hand arrows.
func arrowH(_ a: CGPoint, _ b: CGPoint, w: CGFloat, head: CGFloat, seed: UInt64) {
    let mid = add(mul(add(a, b), 0.5), pt(0, -3))
    pen([a, mid, b], w, seed: seed, jit: 0.8, prof: { t in 0.75 + 0.3 * t })
    pen([add(b, pt(-head, -head * 0.62)), add(b, pt(-head * 0.35, -head * 0.2)), b], w * 0.95, seed: seed + 1, jit: 0.4)
    pen([add(b, pt(-head, head * 0.58)), add(b, pt(-head * 0.35, head * 0.18)), b], w * 0.95, seed: seed + 2, jit: 0.4)
}
func arrowV(_ a: CGPoint, _ b: CGPoint, w: CGFloat, head: CGFloat, seed: UInt64, filled: Bool) {
    pen([a, add(mul(add(a, b), 0.5), pt(2, 0)), add(b, pt(0, filled ? -head * 0.5 : 0))], w, seed: seed, jit: 0.8)
    if filled {
        blob([pt(b.x - head * 0.62, b.y - head), pt(b.x, b.y - head * 0.62), pt(b.x + head * 0.62, b.y - head), pt(b.x + 2, b.y + 2)], seed: seed + 3, jit: 0.8)
    } else {
        pen([add(b, pt(-head * 0.6, -head)), b], w * 0.95, seed: seed + 1, jit: 0.4)
        pen([add(b, pt(head * 0.6, -head)), b], w * 0.95, seed: seed + 2, jit: 0.4)
    }
}

// ====================== Tile + paper ======================
let tileRect = CGRect(x: tileInset, y: tileInset, width: S - 2 * tileInset, height: S - 2 * tileInset)
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)

// Soft drop shadow only (offset in base space: negative y = downward on screen).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: col(0, 0, 0, 0.30))
ctx.addPath(tilePath); ctx.setFillColor(col(0.93, 0.90, 0.82)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
// Old off-white paper, very slightly warmer toward the bottom.
let paperGrad = CGGradient(colorsSpace: cs, colors: [col(0.957, 0.937, 0.880), col(0.945, 0.918, 0.850), col(0.925, 0.893, 0.815)] as CFArray, locations: [0, 0.6, 1])!
ctx.drawLinearGradient(paperGrad, start: pt(0, 100), end: pt(0, 924), options: [])
// Fibres: short curved hairlines, some darker, some lighter.
var pr = RNG(4242)
for _ in 0..<1400 {
    let x = pr.r(90, 934), y = pr.r(90, 934)
    let ang = pr.r(0, .pi), l = pr.r(6, 30), bend = pr.r(-5, 5)
    let dark = pr.u() < 0.55
    ctx.setStrokeColor(dark ? col(0.52, 0.42, 0.28, pr.r(0.04, 0.10)) : col(1, 1, 0.97, pr.r(0.18, 0.40)))
    ctx.setLineWidth(pr.r(0.5, 1.3))
    ctx.move(to: pt(x, y))
    ctx.addQuadCurve(to: pt(x + l * cos(ang), y + l * sin(ang)), control: pt(x + l * 0.5 * cos(ang) + bend, y + l * 0.5 * sin(ang) - bend))
    ctx.strokePath()
}
// Grain specks.
for _ in 0..<14000 {
    let x = pr.r(90, 934), y = pr.r(90, 934), r = pr.r(0.5, 1.6)
    ctx.setFillColor(pr.u() < 0.6 ? col(0.40, 0.32, 0.22, pr.r(0.03, 0.08)) : col(1, 1, 1, pr.r(0.10, 0.28)))
    ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
}
// Foxing: a few faint rust spots. The blotchy ones in the open paper at the top
// (centres (408,158) r25 and (643,192) r21, plus two faint ones) are dimmed; the RNG draw
// order is kept so the rest of the paper is unchanged.
for _ in 0..<16 {
    let c = pt(pr.r(120, 904), pr.r(120, 904)), r = pr.r(3, 26)
    var a = pr.r(0.08, 0.20)
    if c.y < 300 { a *= 0.25 }
    let g = CGGradient(colorsSpace: cs, colors: [col(0.62, 0.42, 0.22, a), col(0.62, 0.42, 0.22, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
}
// Gentle vignette (aged edges).
let vig = CGGradient(colorsSpace: cs, colors: [col(0.55, 0.42, 0.24, 0), col(0.55, 0.42, 0.24, 0), col(0.50, 0.37, 0.20, 0.26)] as CFArray, locations: [0, 0.66, 1])!
ctx.drawRadialGradient(vig, startCenter: pt(512, 500), startRadius: 0, endCenter: pt(512, 500), endRadius: 640, options: [])

// ====================== INK ======================
// All ink goes into one transparency layer with a faint same-colour shadow, so
// the ink "sits in" the paper with a slight bleed; multiply keeps the paper grain.
ctx.setBlendMode(.multiply)
ctx.setShadow(offset: .zero, blur: 3.0, color: col(0.10, 0.08, 0.06, 0.55))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
ctx.saveGState()
ctx.translateBy(x: 0, y: sceneShift)     // the whole scene sits 60px lower than it is authored

// Straight-segment filled polygon (no spline smoothing: crisp, ragged edges).
func poly(_ q: [CGPoint], color: CGColor = ink) {
    ctx.setFillColor(color)
    ctx.beginPath(); ctx.move(to: q[0]); for p in q.dropFirst() { ctx.addLine(to: p) }; ctx.closePath(); ctx.fillPath()
}
// A flame tongue: S-curved centreline, wide root, concave taper to a sharp point;
// `curl` hooks the last bit of the tip sideways.
func flame(root: CGPoint, h: CGFloat, lean: CGFloat, w: CGFloat, curl: CGFloat, s: CGFloat, seed: UInt64, taper: CGFloat = 1.3) {
    let r = root
    let q = [r, pt(r.x + lean * 0.10 + s, r.y - h * 0.30), pt(r.x + lean * 0.50 - s, r.y - h * 0.62),
             pt(r.x + lean * 0.88 + s * 0.3, r.y - h * 0.88), pt(r.x + lean + curl * 0.55, r.y - h * 1.0), pt(r.x + lean + curl, r.y - h * 0.95)]
    pen(q, w, seed: seed, jit: 0.7, prof: { t in max(0.015, pow(1 - t, taper)) }, caps: false)
}

// ---------- Fire (Hexenkueche) ----------
// A low band of ink whose top is a ridge of grassy licks cradling the bottom row,
// a few taller tongues in the gaps, and a wall of wide-rooted flames at the right edge.
func drawFire(gx: (CGFloat, CGFloat), gy: (CGFloat, CGFloat), gaps: [CGFloat]) {
    var g = RNG(1971)
    let bandTop = small ? ridgeY - 6 : ridgeY, bandBot = small ? fireBot + 18 : fireBot
    let mid = (bandTop + bandBot) / 2
    // Band: top edge a fine zigzag; bottom edge ragged and grassy -- irregular short blades and notches,
    // straight segments only (smooth lobes read as dripping tar).
    var outline: [CGPoint] = []
    var x = fireL
    while x <= fireR {
        let taper = sqrt(max(0, min(1, (x - fireL) / 70)))
        let y0 = bandTop + g.r(-7, 3)
        outline.append(pt(x, mid + (y0 - mid) * taper))
        x += g.r(6, 12)
    }
    x = fireR
    while x >= fireL {
        let taper = sqrt(max(0, min(1, (x - fireL) / 70)))
        let base = bandBot + 4 * sin(x / 53 + 0.7) + 2.5 * sin(x / 19)
        let roll = g.u()
        if roll < 0.16 && taper > 0.7 {            // a short ragged point downward (kept short: long ones read as icicles)
            let bw = g.r(2.5, 4.5), bl = g.r(3, 7), lean = g.r(-3, 3)
            outline.append(pt(x + bw, base + g.r(-1, 1)))
            outline.append(pt(x + lean, base + bl))
            outline.append(pt(x - bw, base + g.r(-1, 1)))
            x -= bw + g.r(3, 8)
        } else if roll < 0.50 && taper > 0.7 {     // a narrow V of paper cutting up into the band (gaps between flame roots)
            let nw = g.r(2.5, 5), nd = g.r(6, 15), lean = g.r(-4, 4)
            outline.append(pt(x + nw, base + g.r(-1, 2)))
            outline.append(pt(x + lean, base - nd))
            outline.append(pt(x - nw, base + g.r(-1, 2)))
            x -= nw + g.r(3, 8)
        } else {
            outline.append(pt(x, mid + (base + g.r(-2.5, 2.5) - mid) * taper))
            x -= g.r(4, 11)
        }
    }
    poly(outline)
    let root = bandTop + 12
    var k: UInt64 = 0
    if small {
        // A few bold, pointed licks along the ridge (in the gaps) + two tall right-edge flames.
        for (i, f) in [(312, 118, -14, 38, -4), (348, 84, 6, 30, 3), (598, 92, -6, 34, -4), (640, 70, 6, 28, 3)].enumerated() {
            flame(root: pt(CGFloat(f.0), root), h: CGFloat(f.1), lean: CGFloat(f.2), w: CGFloat(f.3), curl: CGFloat(f.4),
                  s: i % 2 == 0 ? 6 : -6, seed: 900 + UInt64(i), taper: 1.35)
        }
        for (i, f) in [(870, 250, -10, 62, -6), (912, 340, 2, 70, 6)].enumerated() {
            flame(root: pt(CGFloat(f.0), root + 10), h: CGFloat(f.1), lean: CGFloat(f.2), w: CGFloat(f.3), curl: CGFloat(f.4),
                  s: i % 2 == 0 ? 8 : -8, seed: 950 + UInt64(i), taper: 1.45)
        }
        return
    }
    // Ridge licks: dense; under the letters their tips stop just below the baseline, taller in the gaps.
    func under(_ x: CGFloat) -> Bool { (x > gx.0 - 6 && x < gx.1 + 6) || (x > gy.0 - 6 && x < gy.1 + 6) }
    let toBase = root - botBase                                // root -> letter baseline
    x = fireL + 56
    while x < 862 {
        let h: CGFloat
        if under(x) { h = toBase - g.r(1, 9) }
        else if x > gx.1 && x < gy.0 { h = g.r(50, 56) }      // under the f_* arrow
        else { h = g.r(54, 86) }                               // right of the right node
        let tall = h > 40
        let curl = (g.u() < 0.5 ? -1 : 1) * g.r(tall ? 6 : 3, tall ? 12 : 6)
        flame(root: pt(x, root), h: h, lean: g.r(-7, 7), w: tall ? g.r(17, 23) : g.r(13, 18), curl: curl,
              s: g.r(-3, 3) * h / 30, seed: 400 + k, taper: 1.2)
        x += tall ? g.r(13, 18) : g.r(8, 13); k += 1
    }
    // Thin, nearly upright tongues rising between the letters of the bottom row, as in the note.
    for (i, gxp) in gaps.enumerated() {
        let h = g.r(50, 58)
        flame(root: pt(gxp, root), h: h, lean: g.r(-3, 3), w: g.r(9, 11), curl: (i % 2 == 0 ? -1 : 1) * g.r(3, 5),
              s: g.r(-2, 2), seed: 640 + UInt64(i), taper: 1.1)
    }
    // Left flank: taller S-curved tongues under the fork, leaning back toward the devil.
    for (i, f) in [(290, 74, -12, 30, -8), (308, 108, -16, 32, 9), (326, 92, -8, 30, -9), (342, 62, -2, 24, 7)].enumerated() {
        flame(root: pt(CGFloat(f.0), root), h: CGFloat(f.1), lean: CGFloat(f.2), w: CGFloat(f.3), curl: CGFloat(f.4),
              s: i % 2 == 0 ? 6 : -6, seed: 300 + UInt64(i), taper: 1.25)
    }
    // Right edge: two tall flames with wide roots, an S-sway and pointed tips (plus a side lick each).
    for (i, f) in [(880, 214, -10, 42, -6), (912, 300, 2, 52, 6)].enumerated() {
        let r = pt(CGFloat(f.0), root + 6)
        flame(root: r, h: CGFloat(f.1), lean: CGFloat(f.2), w: CGFloat(f.3), curl: CGFloat(f.4),
              s: i % 2 == 0 ? 9 : -9, seed: 500 + UInt64(i), taper: 1.45)
        let side: CGFloat = 1     // side licks lean away from the K(Y) bracket
        flame(root: pt(r.x + side * 4, r.y - CGFloat(f.1) * 0.16), h: CGFloat(f.1) * 0.40, lean: side * 16, w: CGFloat(f.3) * 0.42,
              curl: side * 5, s: -side * 3, seed: 520 + UInt64(i), taper: 1.3)
    }
}

// ---------- The left devil: lanky, lunging, pure black silhouette ----------
func D(_ x: CGFloat, _ y: CGFloat) -> CGPoint { add(devilO, pt((x - 40) * devilKX, (y - 215) * devilKY)) }
func drawDevil(_ wk: CGFloat) {
    let k = (devilKX + devilKY) / 2
    // tail: from the hips, trailing back and curling up, spade tip
    pen([D(242, 240), D(198, 254), D(164, 234), D(158, 194), D(178, 164)], 15 * wk, seed: 701, jit: 0.8,
        prof: { t in 1.15 - 0.5 * t })
    blob([D(160, 170), D(186, 132), D(204, 168)], seed: 704, jit: 0.4)
    // fork shaft: dead horizontal, from off the left edge, through the fists, to the tines
    pen([D(-80, 216), D(300, 214), D(tineX + 6, 213)], 18 * wk, seed: 702, jit: 0.5, prof: { _ in 1 })
    // tines: a Psi laid on its side -- the outer prongs bow out from the shaft, then run parallel
    pen([D(tineX - 10, 213), D(tipX, 212)], 12 * wk, seed: 710, jit: 0.3, prof: { t in 1 - 0.35 * t })
    for (j, sgn) in [CGFloat(-1), 1].enumerated() {
        pen([D(tineX - 4, 213), D(tineX + 16, 213 + sgn * 30), D(tineX + 46, 213 + sgn * 40), D(tipX, 213 + sgn * 41)], 12 * wk,
            seed: 711 + UInt64(j), jit: 0.3, prof: { t in 1 - 0.35 * t })
    }
    // torso: lunging diagonal, hips low-left to shoulders high-right
    pen([D(244, 248), D(298, 192), D(368, 142), D(436, 118)], (34 * k + 22) * wk, seed: 720, jit: 1.0,
        prof: { t in 1.0 + 0.12 * sin(.pi * t) - 0.1 * t })
    // hind leg, stretched back, + hoof
    pen([D(242, 250), D(198, 312), D(178, 366), D(164, 398)], 22 * wk, seed: 721, jit: 0.8, prof: { t in 1.15 - 0.3 * t })
    blob([D(136, 400), D(166, 384), D(206, 398), D(204, 420), D(140, 422)], seed: 722, jit: 0.8)
    // front leg, knee bent forward, + hoof
    pen([D(262, 252), D(326, 296), D(338, 352), D(342, 394)], 22 * wk, seed: 723, jit: 0.8, prof: { t in 1.12 - 0.3 * t })
    blob([D(318, 396), D(346, 382), D(382, 396), D(378, 418), D(320, 420)], seed: 724, jit: 0.8)
    // arms, elbows out, both fists on the shaft
    pen([D(418, 128), D(388, 176), D(432, 214)], 12 * wk, seed: 725, jit: 0.6, prof: { t in 1.1 - 0.2 * t })
    pen([D(446, 132), D(480, 166), D(492, 212)], 12 * wk, seed: 726, jit: 0.6, prof: { t in 1.1 - 0.2 * t })
    for (j, hx) in [CGFloat(432), 492].enumerated() {
        let c = D(hx, 214)
        blob([pt(c.x - 8, c.y - 2), pt(c.x, c.y - 9), pt(c.x + 8, c.y - 1), pt(c.x, c.y + 8)], seed: 727 + UInt64(j), jit: 0.4)
    }
    // head: goatish profile, long pointed snout to the right, beard, two swept horns
    blob([D(438, 114), D(470, 84), D(522, 78), D(566, 94), D(624, 118), D(570, 134), D(522, 150), D(468, 142)], seed: 730, jit: 1.0)
    pen([D(486, 90), D(472, 56), D(452, 32), D(430, 26)], 17 * wk, seed: 731, jit: 0.5, prof: { t in 1.1 - 0.8 * t })
    pen([D(528, 84), D(546, 54), D(572, 40)], 17 * wk, seed: 732, jit: 0.5, prof: { t in 1.1 - 0.8 * t })
    pen([D(516, 146), D(526, 172), D(520, 186)], 8 * wk, seed: 733, jit: 0.4, prof: { t in 1 - 0.8 * t })
}

// Vertical arrows. Left: bold shaft, solid triangular head. Right: thin shaft, open V head.
func arrowVBold(_ a: CGPoint, _ b: CGPoint, w: CGFloat, head: CGFloat, seed: UInt64) {
    pen([a, add(mul(add(a, b), 0.5), pt(2, 0)), add(b, pt(0, -head * 0.6))], w, seed: seed, jit: 0.8, prof: { t in 1.05 - 0.1 * t })
    var g = RNG(seed)
    let hw = head * 0.62
    poly([pt(b.x - hw + g.r(-2, 2), b.y - head), pt(b.x - hw * 0.45, b.y - head * 0.9), pt(b.x + hw * 0.45, b.y - head * 0.92),
          pt(b.x + hw + g.r(-2, 2), b.y - head + g.r(-2, 2)), pt(b.x + 3, b.y - 2), pt(b.x, b.y + 2), pt(b.x - 3, b.y - 2)])
}
func arrowVThin(_ a: CGPoint, _ b: CGPoint, w: CGFloat, head: CGFloat, hw: CGFloat, seed: UInt64) {
    pen([a, add(mul(add(a, b), 0.5), pt(2, 0)), b], w, seed: seed, jit: 0.6, prof: { _ in 1 })
    pen([add(b, pt(-head * 0.55, -head)), add(b, pt(-head * 0.22, -head * 0.42)), b], hw, seed: seed + 1, jit: 0.3, prof: { _ in 1 })
    pen([add(b, pt(head * 0.55, -head)), add(b, pt(head * 0.22, -head * 0.42)), b], hw, seed: seed + 2, jit: 0.3, prof: { _ in 1 })
}
// "f" with a subscript mark ("!" or "*"): pushforward notation f_!, f_*.
func fSub(_ mark: String, cx: CGFloat, base: CGFloat, cap: CGFloat, w: CGFloat, seed: UInt64) {
    let sc = cap * (mark == "*" ? 0.86 : 0.68)
    let wf = wordWidth("f", cap: cap), wm = wordWidth(mark, cap: sc)
    let x0 = cx - (wf + wm) / 2
    write("f", x: x0, base: base, cap: cap, w: w, seed: seed)
    // "!" sits with its baseline 0.35 cap below f's; "*" (ink at 0.40..0.94 of its box) is centred on f's baseline.
    let sb = mark == "*" ? base + 0.02 * cap + 0.67 * sc : base + 0.35 * cap
    write(mark, x: x0 + wf - 0.02 * cap, base: sb, cap: sc, w: w * (mark == "*" ? 0.72 : 0.9), seed: seed + 5)
}
// A word followed by a subscript letter (T(f)ch_X, ch_Y).
func withSub(_ s: String, _ sub: String, x: CGFloat, base: CGFloat, cap: CGFloat, w: CGFloat, seed: UInt64) {
    write(s, x: x, base: base, cap: cap, w: w, seed: seed, track: 0.08)
    let ws = wordWidth(s, cap: cap, track: 0.08)
    write(sub, x: x + ws + 0.06 * cap, base: base + 0.30 * cap, cap: cap * 0.62, w: w * 0.85, seed: seed + 9)
}

// ---------- Layout of the bottom row (needed by the fire to know where the letters are) ----------
let grCap = botCap * grScale, grGap = botCap * 0.14
func grExtent(_ cx: CGFloat, _ letter: String) -> (CGFloat, CGFloat) {
    let w = wordWidth("Gr", cap: grCap, track: 0.06) + grGap + wordWidth("K(" + letter + ")", cap: botCap, track: nodeTrack)
    return (cx - w / 2, cx + w / 2)
}
let gx = grExtent(colL, "X"), gy = grExtent(colR, "Y")
// x positions between glyphs of the bottom row where a thin tongue can rise: Gr|K and K|( in each node.
func letterGaps(_ e: (CGFloat, CGFloat)) -> [CGFloat] {
    let afterGr = e.0 + wordWidth("Gr", cap: grCap, track: 0.06) + grGap / 2
    let afterK = e.0 + wordWidth("Gr", cap: grCap, track: 0.06) + grGap + (G["K"]!.adv + nodeTrack / 2) * botCap
    return [afterGr, afterK]
}
drawFire(gx: gx, gy: gy, gaps: small ? [] : letterGaps(gx) + letterGaps(gy))

if small {
    // Square skeleton only: four bold K's at the corners, four heavy arrows.
    let sCap: CGFloat = 112, sW: CGFloat = 40
    let kw = wordWidth("K", cap: sCap)
    for (i, c) in [pt(colL, topBase + 4), pt(colR, topBase + 4), pt(colL, botBase - 6), pt(colR, botBase - 6)].enumerated() {
        write("K", x: c.x - kw / 2, base: c.y, cap: sCap, w: sW, seed: 80 + UInt64(i))
    }
    let tY = topBase - sCap * 0.46, bY = botBase - 6 - sCap * 0.46
    arrowH(pt(colL + kw / 2 + 18, tY), pt(colR - kw / 2 - 14, tY), w: 30, head: 44, seed: 31)
    arrowH(pt(colL + kw / 2 + 18, bY), pt(colR - kw / 2 - 14, bY), w: 30, head: 44, seed: 33)
    arrowVBold(pt(colL - 6, topBase + 28), pt(colL - 8, botBase - 6 - sCap - 14), w: 40, head: 60, seed: 41)
    arrowVBold(pt(colR - 6, topBase + 28), pt(colR - 8, botBase - 6 - sCap - 14), w: 32, head: 54, seed: 42)
    drawDevil(1.3)
} else {
    // ---------- The square ----------
    let (_, kxR) = writeCentered("K(X)", cx: colL, base: topBase, cap: topCap, w: nodeW, seed: 11, track: nodeTrack)
    let (kyL, _) = writeCentered("K(Y)", cx: colR, base: topBase, cap: topCap, w: nodeW, seed: 12, track: nodeTrack)
    // Bottom row "Gr K(X)": a smaller, lighter "Gr" leading a K(X), sitting right on the fire ridge as in the note.
    for (e, letter, seed) in [(gx, "X", UInt64(21)), (gy, "Y", UInt64(22))] {
        write("Gr", x: e.0, base: botBase, cap: grCap, w: botW * 0.72, seed: seed, track: 0.06)
        write("K(" + letter + ")", x: e.0 + wordWidth("Gr", cap: grCap, track: 0.06) + grGap, base: botBase, cap: botCap, w: botW,
              seed: seed + 7, track: nodeTrack)
    }
    // Horizontal arrows + pushforward labels f_!, f_*.
    let tY = topBase - topCap * 0.44
    arrowH(pt(kxR + 10, tY), pt(kyL - 8, tY), w: 11, head: 19, seed: 31)
    fSub("!", cx: (kxR + kyL) / 2 - 2, base: tY - 46, cap: labCap, w: labW, seed: 32)
    let bY = botBase - botCap * 0.44
    arrowH(pt(gx.1 + 8, bY), pt(gy.0 - 8, bY), w: 10, head: 17, seed: 33)
    fSub("*", cx: (gx.1 + gy.0) / 2 - 2, base: bY - 34, cap: labCap * 0.92, w: labW * 0.95, seed: 34)
    // Vertical arrows: left Todd-twisted one bold with a solid head, right ch_Y thin with an open head (as in the scan).
    let vTop = topBase + 28, vBot = botBase - botCap - 16
    arrowVBold(pt(colL - 4, vTop), pt(colL - 6, vBot), w: 24, head: 40, seed: 41)
    arrowVThin(pt(colR - 2, vTop), pt(colR - 4, vBot), w: 8, head: 30, hw: 7, seed: 42)
    let vMid = (vTop + vBot) / 2 + vCap * 0.40
    withSub("T(f)ch", "X", x: colL + 22, base: vMid, cap: vCap, w: vW, seed: 43)
    withSub("ch", "Y", x: colR + 18, base: vMid, cap: vCap, w: vW, seed: 44)
    drawDevil(1.0)
}

// ---------- (optional) "1971", rising diagonally at top-left, as in the note ----------
if showYear && !small {
    ctx.saveGState()
    ctx.translateBy(x: yearX, y: yearY)
    ctx.rotate(by: -0.62)
    write("1971", x: 0, base: 0, cap: yearCap, w: 16, seed: 61, track: 0.06)
    ctx.restoreGState()
}

// ---------- "!" just under the fire at right ----------
if !small { write("!", x: bangX, base: bangBase, cap: 84, w: 16, seed: 51) }
ctx.restoreGState()
ctx.endTransparencyLayer()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
// tiny amber Halmos tombstone after the "!"
if !small {
    let r = CGRect(x: bangX + 30, y: bangBase + sceneShift - 22, width: 16, height: 21)
    ctx.setFillColor(amber)
    ctx.beginPath()
    ctx.move(to: pt(r.minX + 0.5, r.minY)); ctx.addLine(to: pt(r.maxX, r.minY + 0.8))
    ctx.addLine(to: pt(r.maxX - 0.4, r.maxY)); ctx.addLine(to: pt(r.minX, r.maxY - 0.5)); ctx.closePath()
    ctx.fillPath()
}
ctx.restoreGState()

// ====================== Save ======================
let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
