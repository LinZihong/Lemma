// Lemma icon proposal "grr-paper": the hand-inked Grothendieck-Riemann-Roch
// square on a real sheet of old notebook paper. No glass at all: the tile is
// the paper itself (fibres, cloudy tone, foxing, faint rules and a margin line,
// a gently lifted bottom-right corner). All ink is drawn into its own layer and
// then soaked into the sheet (slight bleed, multiply, darker where strokes
// cross). Labels are pen skeletons written with a broad-nib model, not
// distorted type. One small original imp pokes the f_* arrow from below and
// exclaims "!" with a tiny amber tombstone.
// Usage: swift make.swift <fontsDir> <out.png> [sepia]
import AppKit
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { print("usage: swift make.swift <fontsDir> <out.png> [sepia]"); exit(1) }
let variant = a.count > 3 ? a[3] : "default"
let sepia = variant == "sepia"

let S: CGFloat = 1024
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// ---------- Palette ----------
struct Palette {
    var paperTop, paperMid, paperBot: NSColor
    var ink: NSColor
    var bleed: NSColor
    var fibreDark: NSColor
    var foxing: NSColor
    var rule: NSColor
    var margin: NSColor
    var edge: NSColor
    var accent: NSColor
}
let P: Palette = sepia
    ? Palette(paperTop: rgb(0.965, 0.925, 0.800), paperMid: rgb(0.950, 0.900, 0.760), paperBot: rgb(0.915, 0.850, 0.690),
              ink: rgb(0.25, 0.135, 0.060), bleed: rgb(0.48, 0.30, 0.13),
              fibreDark: rgb(0.50, 0.36, 0.18), foxing: rgb(0.62, 0.38, 0.14),
              rule: rgb(0.50, 0.42, 0.34), margin: rgb(0.72, 0.36, 0.26),
              edge: rgb(0.55, 0.38, 0.17), accent: rgb(0.90, 0.55, 0.10))
    : Palette(paperTop: rgb(0.985, 0.968, 0.925), paperMid: rgb(0.972, 0.948, 0.893), paperBot: rgb(0.945, 0.912, 0.840),
              ink: rgb(0.075, 0.07, 0.085), bleed: rgb(0.25, 0.22, 0.24),
              fibreDark: rgb(0.48, 0.40, 0.30), foxing: rgb(0.66, 0.44, 0.22),
              rule: rgb(0.42, 0.56, 0.72), margin: rgb(0.80, 0.34, 0.33),
              edge: rgb(0.60, 0.48, 0.32), accent: rgb(0.93, 0.60, 0.12))
let inkAlpha: CGFloat = 0.87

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

// ---------- Geometry ----------
func add(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x + q.x, y: p.y + q.y) }
func sub(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x - q.x, y: p.y - q.y) }
func mul(_ p: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
func len(_ p: CGPoint) -> CGFloat { hypot(p.x, p.y) }
func norm(_ p: CGPoint) -> CGPoint { let l = max(len(p), 1e-6); return CGPoint(x: p.x / l, y: p.y / l) }
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func cubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    let a0 = u * u * u, a1 = 3 * u * u * t, a2 = 3 * u * t * t, a3 = t * t * t
    return CGPoint(x: a0 * p0.x + a1 * p1.x + a2 * p2.x + a3 * p3.x, y: a0 * p0.y + a1 * p1.y + a2 * p2.y + a3 * p3.y)
}
func smooth(_ e0: CGFloat, _ e1: CGFloat, _ x: CGFloat) -> CGFloat { let t = min(max((x - e0) / (e1 - e0), 0), 1); return t * t * (3 - 2 * t) }

// ---------- Contexts ----------
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let pctx = NSGraphicsContext.current!.cgContext          // the sheet
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
func layer() -> CGContext {
    CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}
let ctx = layer()                                          // the ink
let inkCG = P.ink.withAlphaComponent(inkAlpha).cgColor

// ---------- The pen ----------
// One closed outline per stroke (body + round caps), filled once, so a stroke
// never darkens itself, while separate strokes that cross build up darker.
// `nib`: broad-nib model (thin hairlines along the nib angle, full width across).
let nibAngle: CGFloat = .pi * 0.16
func pen(_ c: CGContext, _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, width: CGFloat,
         prof: (CGFloat) -> CGFloat = { t in 0.55 + 0.45 * sin(.pi * t) },
         nib: Bool = false, jitter: CGFloat = 1.5, color: CGColor? = nil) {
    let n = 60
    let wc = Wobble(&rng, base: 1.3), ww = Wobble(&rng, base: 2.2)
    var cs: [CGPoint] = [], ns: [CGPoint] = [], ds: [CGPoint] = [], ws: [CGFloat] = []
    for i in 0...n {
        let t = CGFloat(i) / CGFloat(n)
        let t0 = max(t - 0.01, 0), t1 = min(t + 0.01, 1)
        let d = norm(sub(cubic(p0, p1, p2, p3, t1), cubic(p0, p1, p2, p3, t0)))
        let nr = CGPoint(x: -d.y, y: d.x)
        cs.append(add(cubic(p0, p1, p2, p3, t), mul(nr, jitter * wc.at(t))))
        ns.append(nr); ds.append(d)
        var w = width * prof(t) * (1 + 0.14 * ww.at(t))
        if nib { w *= 0.30 + 0.70 * abs(sin(atan2(d.y, d.x) - nibAngle)) }
        ws.append(max(w, 0.8) / 2)
    }
    let path = CGMutablePath()
    path.move(to: add(cs[0], mul(ns[0], ws[0])))
    for i in 1...n { path.addLine(to: add(cs[i], mul(ns[i], ws[i]))) }
    for k in 1..<10 {                                     // end cap
        let f = CGFloat(k) / 10 * .pi
        path.addLine(to: add(cs[n], add(mul(ns[n], ws[n] * cos(f)), mul(ds[n], ws[n] * sin(f)))))
    }
    for i in stride(from: n, through: 0, by: -1) { path.addLine(to: sub(cs[i], mul(ns[i], ws[i]))) }
    for k in 1..<10 {                                     // start cap
        let f = CGFloat(k) / 10 * .pi
        path.addLine(to: sub(cs[0], add(mul(ns[0], ws[0] * cos(f)), mul(ds[0], ws[0] * sin(f)))))
    }
    path.closeSubpath()
    c.setFillColor(color ?? inkCG)
    c.addPath(path)
    c.fillPath()
}
func penLine(_ c: CGContext, _ a: CGPoint, _ b: CGPoint, width: CGFloat, bow: CGFloat = 0,
             prof: @escaping (CGFloat) -> CGFloat = { t in 0.62 + 0.38 * sin(.pi * t) }, jitter: CGFloat = 1.5, color: CGColor? = nil) {
    let d = sub(b, a)
    let nr = norm(CGPoint(x: -d.y, y: d.x))
    pen(c, a, add(add(a, mul(d, 1.0 / 3)), mul(nr, bow)), add(add(a, mul(d, 2.0 / 3)), mul(nr, bow)), b,
        width: width, prof: prof, jitter: jitter, color: color)
}
func penArrow(_ c: CGContext, _ a: CGPoint, _ b: CGPoint, width: CGFloat, bow: CGFloat, head: CGFloat) {
    penLine(c, a, b, width: width, bow: bow, prof: { t in 0.78 + 0.22 * sin(.pi * t) - 0.16 * t }, jitter: 1.2)
    let dd = sub(b, a), nb = norm(CGPoint(x: -dd.y, y: dd.x))
    let dir = norm(sub(b, add(add(a, mul(dd, 2.0 / 3)), mul(nb, bow))))
    for s in [CGFloat(1), -1] {
        let ang: CGFloat = 0.52 * s
        let back = CGPoint(x: -dir.x * cos(ang) + dir.y * sin(ang), y: -dir.y * cos(ang) - dir.x * sin(ang))
        let end = add(b, mul(back, head))
        let nr = CGPoint(x: -back.y, y: back.x)
        pen(c, b, add(add(b, mul(back, head * 0.35)), mul(nr, -4 * s)), add(add(b, mul(back, head * 0.7)), mul(nr, -6 * s)), end,
            width: width * 0.82, prof: { t in 1.0 - 0.72 * t }, jitter: 0.8)
    }
}
// An ink blot: a lumpy pool, optionally with satellite droplets.
func blot(_ c: CGContext, _ o: CGPoint, r: CGFloat, seed: UInt64, drops: Int = 0, stretch: CGFloat = 1) {
    var g = RNG(seed)
    let wv = Wobble(&g, base: 1)
    let p = CGMutablePath()
    for i in 0...48 {
        let f = CGFloat(i) / 48 * 2 * .pi
        let rr = r * (1 + 0.20 * wv.at(CGFloat(i) / 48) + 0.06 * g.r(-1, 1))
        let q = pt(o.x + rr * stretch * cos(f), o.y + rr * 0.9 * sin(f))
        if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
    }
    p.closeSubpath()
    c.setFillColor(inkCG); c.addPath(p); c.fillPath()
    for _ in 0..<drops {
        let f = g.r(0, 2 * .pi), d = r * g.r(1.35, 2.1), rr = r * g.r(0.10, 0.22)
        c.fillEllipse(in: CGRect(x: o.x + d * cos(f) - rr, y: o.y + d * sin(f) - rr, width: 2 * rr, height: 2 * rr))
    }
}

// ---------- Hand lettering: pen skeletons, broad nib ----------
// Units: cap height 72, baseline 0. Each segment is a cubic (8 numbers) and a width factor.
struct Seg { var p: [CGPoint]; var w: CGFloat }
struct Glyph { var segs: [Seg]; var dots: [(CGPoint, CGFloat)] = []; var adv: CGFloat; var slant: Bool = true }
func Sg(_ v: [CGFloat], _ w: CGFloat = 1) -> Seg { Seg(p: [pt(v[0], v[1]), pt(v[2], v[3]), pt(v[4], v[5]), pt(v[6], v[7])], w: w) }
func Ln(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ w: CGFloat = 1) -> Seg {
    Sg([x0, y0, x0 + (x1 - x0) / 3, y0 + (y1 - y0) / 3, x0 + 2 * (x1 - x0) / 3, y0 + 2 * (y1 - y0) / 3, x1, y1], w)
}
let serifW: CGFloat = 0.42
func glyph(_ ch: Character) -> Glyph {
    switch ch {
    case "K": return Glyph(segs: [Sg([2, 66, 8, 72, 14, 74, 14, 66], 0.55), Sg([14, 70, 12, 46, 8, 22, 4, 0]),
                                  Sg([60, 72, 46, 60, 28, 45, 10, 31], 0.85),
                                  Sg([24, 42, 31, 26, 36, 8, 52, 2], 1.05)], adv: 60)
    case "H": return Glyph(segs: [Sg([3, 66, 9, 72, 15, 74, 15, 66], 0.55), Sg([15, 70, 13, 46, 9, 22, 5, 0]),
                                  Sg([64, 72, 62, 46, 58, 22, 54, 0]),
                                  Sg([10, 36, 26, 39, 44, 37, 61, 40], 0.8)], adv: 66)
    case "X": return Glyph(segs: [Sg([2, 66, 12, 76, 20, 60, 30, 36], 1.05), Sg([30, 36, 37, 18, 43, 5, 51, 0], 1.05),
                                  Sg([58, 72, 44, 50, 22, 22, 0, 0], 0.85)], adv: 60)
    case "Y": return Glyph(segs: [Sg([4, 64, 10, 76, 18, 54, 30, 36]), Sg([64, 72, 52, 58, 40, 46, 30, 36], 0.85),
                                  Sg([30, 36, 28, 24, 26, 12, 21, 0])], adv: 62)
    case "(": return Glyph(segs: [Sg([28, 84, 6, 64, 2, 6, 20, -14], 0.8)], adv: 22, slant: false)
    case ")": return Glyph(segs: [Sg([2, 84, 24, 62, 22, 4, 0, -14], 0.8)], adv: 22, slant: false)
    case "f": return Glyph(segs: [Sg([62, 68, 54, 84, 36, 78, 31, 52], 0.95), Sg([31, 52, 28, 20, 24, -6, 8, -18]),
                                  Sg([8, -18, 0, -22, -6, -14, -3, -8], 0.7),
                                  Sg([14, 44, 26, 46, 38, 45, 50, 47], 0.65)], adv: 52)
    case "!": return Glyph(segs: [Sg([10, 76, 9, 56, 7, 38, 5, 22], 1.35)], dots: [(pt(3, 4), 7)], adv: 16)
    case "*": return Glyph(segs: [Ln(17, -2, 16, 36, 0.42), Ln(0, 8, 33, 27, 0.42), Ln(0, 27, 33, 8, 0.42)], adv: 36, slant: false)
    case "c": return Glyph(segs: [Sg([36, 32, 28, 44, 4, 42, 2, 20], 0.85), Sg([2, 20, 0, -2, 24, -4, 36, 8], 0.85)], adv: 40)
    case "h": return Glyph(segs: [Sg([12, 76, 9, 50, 6, 24, 3, 0]), Sg([5, 24, 14, 42, 32, 48, 34, 30], 0.85),
                                  Sg([34, 30, 35, 18, 31, 8, 33, 0], 0.95)], adv: 42)
    case "T": return Glyph(segs: [Sg([-2, 70, 14, 74, 32, 71, 52, 74], 0.75), Sg([26, 72, 24, 48, 22, 24, 20, 0])], adv: 50)
    case "d": return Glyph(segs: [Sg([30, 30, 18, 46, -2, 36, 0, 14], 0.85), Sg([0, 14, 2, -4, 24, -2, 32, 12], 0.85),
                                  Sg([42, 78, 38, 50, 35, 24, 34, 4]), Sg([34, 4, 35, -2, 41, -2, 46, 4], 0.6)], adv: 48)
    case ".": return Glyph(segs: [], dots: [(pt(6, 24), 6)], adv: 14, slant: false)
    default: return Glyph(segs: [], adv: 30)
    }
}
// A written word: list of (char, size multiplier, baseline shift in units).
struct Word { var segs: [([CGPoint], CGFloat)] = []; var dots: [(CGPoint, CGFloat)] = [] }
func write(_ items: [(Character, CGFloat, CGFloat)], unit: CGFloat, slant: CGFloat = 0.20, gap: CGFloat = 6, seed: UInt64) -> Word {
    var g = RNG(seed)
    let wander = Wobble(&g, base: 0.6)
    var w = Word()
    var x: CGFloat = 0
    let tilt = g.r(-0.015, 0.015)
    for (i, it) in items.enumerated() {
        let gl = glyph(it.0)
        let k = unit * it.1 * g.r(0.96, 1.05)
        let dy = it.2 * unit + 4.0 * wander.at(CGFloat(i) * 0.37) + x * tilt
        let rot = g.r(-0.035, 0.035)
        let sh = gl.slant ? slant + g.r(-0.03, 0.03) : 0.06
        func T(_ q: CGPoint) -> CGPoint {
            let sx = (q.x + sh * q.y) * k, sy = q.y * k
            let cx = 30 * k
            let rx = cx + (sx - cx) * cos(rot) - (sy - 36 * k) * sin(rot)
            let ry = 36 * k + (sx - cx) * sin(rot) + (sy - 36 * k) * cos(rot)
            return pt(x + rx, dy + ry)
        }
        for s in gl.segs { w.segs.append((s.p.map(T), s.w)) }
        for d in gl.dots { w.dots.append((T(d.0), d.1 * k)) }
        x += (gl.adv + gap) * k
    }
    return w
}
func bounds(_ w: Word) -> CGRect {
    var r = CGRect.null
    for s in w.segs { for q in s.0 { r = r.union(CGRect(x: q.x, y: q.y, width: 0, height: 0)) } }
    for d in w.dots { r = r.union(CGRect(x: d.0.x - d.1, y: d.0.y - d.1, width: 2 * d.1, height: 2 * d.1)) }
    return r
}
// Draw a word centred at `c`, cap-height box centred (descenders ignored for placement).
@discardableResult
func draw(_ w: Word, center c: CGPoint, penW: CGFloat, capH: CGFloat) -> CGRect {
    let b = bounds(w)
    let off = pt(c.x - b.midX, c.y - capH / 2)
    for s in w.segs {
        let q = s.0.map { add($0, off) }
        pen(ctx, q[0], q[1], q[2], q[3], width: penW * s.1,
            prof: { t in (0.62 + 0.38 * smooth(0, 0.22, t)) * (1 - 0.40 * smooth(0.72, 1, t)) }, nib: true, jitter: 0.9)
    }
    for d in w.dots {
        let o = add(d.0, off)
        ctx.setFillColor(inkCG)
        ctx.fillEllipse(in: CGRect(x: o.x - d.1, y: o.y - d.1 * 0.92, width: 2 * d.1, height: 1.84 * d.1))
    }
    return b.offsetBy(dx: off.x, dy: off.y)
}

// =====================================================================
// PAPER
// =====================================================================
let inset: CGFloat = 100
let tileRect = CGRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
let tileCG = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)
let tileNS = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
// Curl geometry: u points to the bottom-right corner; proj(p) = distance along u from the centre.
let uC = norm(pt(1, -1))
func proj(_ p: CGPoint) -> CGFloat { (p.x - 512) * uC.x + (p.y - 512) * uC.y }
let curlTip: CGFloat = (739 - 512) * uC.x + (285 - 512) * uC.y + 185   // farthest tile point
let curlStart: CGFloat = curlTip - 118

// Soft sheet shadow, plus a little more under the lifted corner.
pctx.saveGState()
pctx.setShadow(offset: CGSize(width: 0, height: -9), blur: 22, color: NSColor.black.withAlphaComponent(0.30).cgColor)
pctx.setFillColor(P.paperBot.cgColor)
pctx.addPath(tileCG); pctx.fillPath()
pctx.restoreGState()
do {
    pctx.saveGState()
    // Cast from a disc inside the corner arc; the tile fill covers the disc itself,
    // so only a feathered extra shadow shows beyond the lifted corner.
    pctx.setShadow(offset: CGSize(width: -5, height: -15), blur: 24, color: NSColor.black.withAlphaComponent(0.26).cgColor)
    pctx.setFillColor(P.paperBot.cgColor)
    pctx.fillEllipse(in: CGRect(x: 739 - 172, y: 285 - 172, width: 344, height: 344))
    pctx.restoreGState()
}

pctx.saveGState()
pctx.addPath(tileCG); pctx.clip()
NSGradient(colors: [P.paperTop, P.paperMid, P.paperBot], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
    .draw(in: tileNS, angle: -80)

// Noise textures through Core Image.
let ciCtx = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let full = CGRect(x: 0, y: 0, width: S, height: S)
func noiseImage(blur: CGFloat, contrast: CGFloat, seedShift: CGFloat) -> CGImage {
    let n = CIFilter(name: "CIRandomGenerator")!.outputImage!
        .transformed(by: CGAffineTransform(translationX: seedShift, y: seedShift * 0.7))
    let grey = n.applyingFilter("CIColorMatrix", parameters: [
        "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0),
        "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
    var img = grey
    if blur > 0 { img = img.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blur]) }
    img = img.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: contrast, kCIInputSaturationKey: 0])
    return ciCtx.createCGImage(img.cropped(to: full), from: full)!
}
// Cloudy formation of the sheet (uneven pulp), then fine tooth.
pctx.setBlendMode(.multiply); pctx.setAlpha(0.10)
pctx.draw(noiseImage(blur: 22, contrast: 28, seedShift: 311), in: full)
pctx.setAlpha(0.07)
pctx.draw(noiseImage(blur: 6, contrast: 7, seedShift: 97), in: full)
pctx.setAlpha(0.05)
pctx.draw(noiseImage(blur: 0.6, contrast: 1.6, seedShift: 13), in: full)
pctx.setAlpha(1); pctx.setBlendMode(.normal)

// Fibres: short curled hairs, dark and light.
var grng = RNG(7)
for i in 0..<520 {
    let x = grng.r(100, 924), y = grng.r(100, 924)
    let ang = grng.r(0, 2 * .pi), l = grng.r(6, 22), bend = grng.r(-5, 5)
    let light = i % 3 == 0
    pctx.setStrokeColor(light ? rgb(1, 1, 1, grng.r(0.25, 0.5)).cgColor : P.fibreDark.withAlphaComponent(grng.r(0.06, 0.15)).cgColor)
    pctx.setLineWidth(grng.r(0.5, 1.1))
    pctx.move(to: pt(x, y))
    pctx.addQuadCurve(to: pt(x + l * cos(ang), y + l * sin(ang)),
                      control: pt(x + l * 0.5 * cos(ang) - bend * sin(ang), y + l * 0.5 * sin(ang) + bend * cos(ang)))
    pctx.strokePath()
}
for _ in 0..<2600 {
    let x = grng.r(100, 924), y = grng.r(100, 924), r = grng.r(0.5, 1.5)
    pctx.setFillColor(P.fibreDark.withAlphaComponent(grng.r(0.05, 0.14)).cgColor)
    pctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
}

// Ruled lines and a margin line, very faint. The label rows sit on rules.
let ruleGap: CGFloat = 65.5
let rowT: CGFloat = 768, rowB: CGFloat = 506      // baselines of the two label rows
var rw = RNG(55)
var ry = rowB - 4 * ruleGap
while ry < 960 {
    if ry > 90 {
        let wv = Wobble(&rw, base: 0.8)
        pctx.setStrokeColor(P.rule.withAlphaComponent(sepia ? 0.13 : 0.17).cgColor)
        pctx.setLineWidth(1.6)
        pctx.move(to: pt(100, ry))
        var x: CGFloat = 100
        while x < 924 { x += 16; pctx.addLine(to: pt(x, ry + 0.8 * wv.at(x / 300))) }
        pctx.strokePath()
    }
    ry += ruleGap
}
pctx.setStrokeColor(P.margin.withAlphaComponent(sepia ? 0.18 : 0.20).cgColor)
pctx.setLineWidth(2.0)
pctx.move(to: pt(150, 100)); pctx.addLine(to: pt(150, 924)); pctx.strokePath()
pctx.setLineWidth(1.2)
pctx.move(to: pt(157, 100)); pctx.addLine(to: pt(157, 924)); pctx.strokePath()

// Foxing: rusty spots, mostly toward the edges, each a soft halo with a darker core.
var frng = RNG(2024)
let foxSpots: [(CGFloat, CGFloat, CGFloat)] = [(868, 640, 11), (884, 610, 5), (192, 900 - 40, 8), (640, 905 - 30, 6),
                                                (130 + 20, 300, 9), (905 - 20, 430, 7), (520, 650, 4), (800, 180, 6),
                                                (240, 640, 3.5), (690, 840 + 40, 4)]
for (x, y, r) in foxSpots {
    let g = NSGradient(colors: [P.foxing.withAlphaComponent(0.30), P.foxing.withAlphaComponent(0.12), P.foxing.withAlphaComponent(0)],
                       atLocations: [0, 0.45, 1], colorSpace: .sRGB)!
    g.draw(fromCenter: NSPoint(x: x, y: y), radius: 0, toCenter: NSPoint(x: x, y: y), radius: r * 2.6, options: [])
    pctx.setFillColor(P.foxing.withAlphaComponent(0.28).cgColor)
    for _ in 0..<4 {
        let rr = r * frng.r(0.15, 0.35)
        pctx.fillEllipse(in: CGRect(x: x + frng.r(-r, r) * 0.6 - rr, y: y + frng.r(-r, r) * 0.6 - rr, width: 2 * rr, height: 2 * rr))
    }
}

// =====================================================================
// INK (separate layer)
// =====================================================================
// ---------- The GRR square ----------
let unit: CGFloat = 1.10
let capH: CGFloat = 72 * unit
let colL: CGFloat = 288, colR: CGFloat = 732
func lab(_ A: Character, _ B: Character, seed: UInt64) -> Word {
    write([(A, 1, 0), ("(", 1, 0), (B, 1, 0), (")", 1, 0)], unit: unit, slant: 0.20, gap: 11, seed: seed)
}
let penBig: CGFloat = 21
let bKX = draw(lab("K", "X", seed: 11), center: pt(colL, rowT + capH / 2), penW: penBig, capH: capH)
let bKY = draw(lab("K", "Y", seed: 12), center: pt(colR, rowT + capH / 2), penW: penBig, capH: capH)
let bHX = draw(lab("H", "X", seed: 13), center: pt(colL, rowB + capH / 2), penW: penBig, capH: capH)
let bHY = draw(lab("H", "Y", seed: 14), center: pt(colR, rowB + capH / 2), penW: penBig, capH: capH)

let aw: CGFloat = 19
let midT = rowT + capH * 0.48, midB = rowB + capH * 0.48
// Top f_!: slight upward bow.
penArrow(ctx, pt(bKX.maxX + 18, midT - 3), pt(bKY.minX - 16, midT + 2), width: aw, bow: 6, head: 50)
// Bottom f_*: a small upward dent where the fork pokes it.
let fsA = pt(bHX.maxX + 18, midB - 2), fsB = pt(bHY.minX - 16, midB - 4)
penArrow(ctx, fsA, fsB, width: aw, bow: 7, head: 50)
// Verticals ch.Td.
penArrow(ctx, pt(colL - 6, rowT - 38), pt(colL + 2, rowB + capH + 28), width: aw, bow: 5, head: 46)
penArrow(ctx, pt(colR + 4, rowT - 38), pt(colR - 3, rowB + capH + 28), width: aw, bow: -5, head: 46)

// Arrow labels.
let su: CGFloat = 0.74
let fShriek = write([("f", 1, 0), ("!", 0.70, -15)], unit: su, slant: 0.18, gap: 3, seed: 21)
let fStar = write([("f", 1, 0), ("*", 0.85, -10)], unit: su, slant: 0.18, gap: 3, seed: 22)
// baseline sits so the f's descender clears the shaft
draw(fShriek, center: pt((bKX.maxX + bKY.minX) / 2 - 2, midT + aw / 2 + 18 * su + 8 + 36 * su), penW: 11, capH: 72 * su)
draw(fStar, center: pt((bHX.maxX + bHY.minX) / 2 - 2, midB + aw / 2 + 18 * su + 8 + 36 * su), penW: 11, capH: 72 * su)
let cu: CGFloat = 0.50
let chTd1 = write([("c", 1, 0), ("h", 1, 0), (".", 1, 0), ("T", 1, 0), ("d", 1, 0)], unit: cu, slant: 0.12, gap: 4, seed: 31)
let chTd2 = write([("c", 1, 0), ("h", 1, 0), (".", 1, 0), ("T", 1, 0), ("d", 1, 0)], unit: cu, slant: 0.12, gap: 4, seed: 32)
let midV = (rowT + rowB + capH) / 2
draw(chTd1, center: pt(colL + 82, midV), penW: 8.5, capH: 72 * cu)
draw(chTd2, center: pt(colR - 84, midV - 4), penW: 8.5, capH: 72 * cu)

// ---------- Scratchy grass ----------
var grassRng = RNG(42)
func blade(_ base: CGPoint, h: CGFloat, lean: CGFloat, w: CGFloat) {
    let top = pt(base.x + lean, base.y + h)
    pen(ctx, base, pt(base.x + lean * 0.1, base.y + h * 0.4), pt(base.x + lean * 0.6, base.y + h * 0.8), top,
        width: w, prof: { t in 1.0 - 0.92 * t }, jitter: 1.0)
}
for layerI in 0..<3 {
    let baseY: CGFloat = 200 - CGFloat(layerI) * 46
    var gx: CGFloat = 96 + grassRng.r(0, 10)
    while gx < 930 {
        let tall = grassRng.u() < 0.16 ? 1.5 : 1.0
        let h = grassRng.r(36, 84) * tall * (1 + 0.15 * CGFloat(layerI))
        blade(pt(gx, baseY + grassRng.r(-14, 14)), h: h, lean: grassRng.r(-38, 38), w: grassRng.r(2.8, 5.0))
        gx += grassRng.r(8, 17)
    }
}

// ---------- The imp (original design) ----------
// Bean-bodied little devil, horns, spade tail, standing in the grass and
// jabbing a hay fork up at the f_* arrow. Drawn as one opaque group so the
// silhouette stays solid; its eyes and grin are cut out to bare paper.
let impC = pt(372, 254)
let impAnchor = pt(372, 114)
let impK: CGFloat = 1.21
func toLocal(_ g: CGPoint) -> CGPoint { add(impAnchor, mul(sub(g, impAnchor), 1 / impK)) }
ctx.saveGState()
ctx.setAlpha(0.95)
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
ctx.translateBy(x: impAnchor.x, y: impAnchor.y); ctx.scaleBy(x: impK, y: impK); ctx.translateBy(x: -impAnchor.x, y: -impAnchor.y)
let solid = P.ink.cgColor
func roughen(_ p: CGPath, amp: CGFloat) -> CGPath {
    let wx = Wobble(&rng, base: 0.013), wy = Wobble(&rng, base: 0.011)
    let out = CGMutablePath()
    var cur: [CGPoint] = []
    p.applyWithBlock { ep in
        let e = ep.pointee
        switch e.type {
        case .moveToPoint: cur = [e.points[0]]
        case .addLineToPoint: cur.append(e.points[0])
        case .addQuadCurveToPoint:
            let c = e.points[0], q = e.points[1], l = cur.last!
            for i in 1...16 { let t = CGFloat(i) / 16, u = 1 - t
                cur.append(pt(u * u * l.x + 2 * u * t * c.x + t * t * q.x, u * u * l.y + 2 * u * t * c.y + t * t * q.y)) }
        case .addCurveToPoint:
            let l = cur.last!
            for i in 1...16 { cur.append(cubic(l, e.points[0], e.points[1], e.points[2], CGFloat(i) / 16)) }
        case .closeSubpath:
            if cur.count > 2 {
                out.addLines(between: cur.map { q in pt(q.x + amp * wx.at(q.x + 0.7 * q.y), q.y + amp * wy.at(q.y - 0.5 * q.x)) })
                out.closeSubpath()
            }
            cur = []
        @unknown default: break
        }
    }
    return out
}
// Tail with spade tip.
pen(ctx, pt(impC.x - 54, impC.y - 66), pt(impC.x - 150, impC.y - 90), pt(impC.x - 170, impC.y + 10),
    pt(impC.x - 128, impC.y + 40), width: 12, prof: { t in 1.0 - 0.45 * t }, jitter: 1.5, color: solid)
do {
    let tip = pt(impC.x - 128, impC.y + 40)
    let sp = CGMutablePath()
    sp.move(to: pt(tip.x - 22, tip.y - 6))
    sp.addQuadCurve(to: pt(tip.x + 10, tip.y + 40), control: pt(tip.x - 14, tip.y + 26))
    sp.addQuadCurve(to: pt(tip.x + 22, tip.y - 12), control: pt(tip.x + 30, tip.y + 10))
    sp.addQuadCurve(to: pt(tip.x - 22, tip.y - 6), control: pt(tip.x, tip.y + 4))
    sp.closeSubpath()
    ctx.setFillColor(solid); ctx.addPath(roughen(sp, amp: 1)); ctx.fillPath()
}
// Legs and pointed feet.
pen(ctx, pt(impC.x - 34, impC.y - 80), pt(impC.x - 44, impC.y - 108), pt(impC.x - 30, impC.y - 120), pt(impC.x - 52, impC.y - 140),
    width: 14, prof: { t in 1.0 - 0.3 * t }, jitter: 1, color: solid)
pen(ctx, pt(impC.x + 32, impC.y - 80), pt(impC.x + 44, impC.y - 104), pt(impC.x + 38, impC.y - 122), pt(impC.x + 56, impC.y - 140),
    width: 14, prof: { t in 1.0 - 0.3 * t }, jitter: 1, color: solid)
penLine(ctx, pt(impC.x - 52, impC.y - 140), pt(impC.x - 86, impC.y - 144), width: 12, prof: { t in 1.0 - 0.7 * t }, color: solid)
penLine(ctx, pt(impC.x + 56, impC.y - 140), pt(impC.x + 90, impC.y - 142), width: 12, prof: { t in 1.0 - 0.7 * t }, color: solid)
// Body + horns.
do {
    let p = CGMutablePath()
    p.addEllipse(in: CGRect(x: impC.x - 78, y: impC.y - 92, width: 156, height: 150))
    p.addEllipse(in: CGRect(x: impC.x - 70, y: impC.y + 6, width: 140, height: 116))
    let hl = CGMutablePath()
    hl.move(to: pt(impC.x - 62, impC.y + 84))
    hl.addCurve(to: pt(impC.x - 70, impC.y + 162), control1: pt(impC.x - 92, impC.y + 104), control2: pt(impC.x - 94, impC.y + 140))
    hl.addCurve(to: pt(impC.x - 30, impC.y + 112), control1: pt(impC.x - 62, impC.y + 140), control2: pt(impC.x - 50, impC.y + 122))
    hl.closeSubpath()
    var mir = CGAffineTransform(translationX: 2 * impC.x, y: 0).scaledBy(x: -1, y: 1)
    ctx.setFillColor(solid)
    for part in [p, hl, hl.copy(using: &mir)!] as [CGPath] { ctx.addPath(roughen(part, amp: 2.0)); ctx.fillPath() }
}
// Hay fork: the middle tine just touches the underside of the f_* shaft.
let pokeX: CGFloat = (fsA.x + fsB.x) / 2 + 8
let pokeY: CGFloat = midB + 4 - aw / 2 - 3        // shaft underside (arrow bows up ~5 px mid-way)
let forkBase = pt(impC.x + 66, impC.y - 52)
let forkTip = toLocal(pt(pokeX, pokeY))
let fd = norm(sub(forkTip, forkBase))
let fn = CGPoint(x: -fd.y, y: fd.x)
let crossC = sub(forkTip, mul(fd, 46))
penLine(ctx, forkBase, crossC, width: 12, bow: 3, prof: { _ in 1 }, jitter: 1, color: solid)
penLine(ctx, add(crossC, mul(fn, 21)), sub(crossC, mul(fn, 21)), width: 10, bow: -5, prof: { _ in 1 }, jitter: 0.6, color: solid)
for k in [-1, 0, 1] as [CGFloat] {
    let s = add(crossC, mul(fn, 19 * k))
    // outer tines stop short (below the shaft), the middle one reaches it
    let e = add(add(forkTip, mul(fn, 17 * k)), mul(fd, k == 0 ? 0 : -14))
    let m = add(s, mul(fd, 18))
    pen(ctx, s, m, add(m, mul(sub(e, m), 0.5)), e, width: 9, prof: { t in 1.0 - 0.72 * t }, jitter: 0.4, color: solid)
}
// Arms gripping the shaft.
let grip1 = add(forkBase, mul(fd, 34)), grip2 = add(forkBase, mul(fd, 100))
pen(ctx, pt(impC.x + 40, impC.y - 20), pt(impC.x + 60, impC.y - 34), sub(grip1, mul(fn, 18)), grip1, width: 13, prof: { t in 1.0 - 0.2 * t }, jitter: 1, color: solid)
pen(ctx, pt(impC.x + 62, impC.y + 26), pt(impC.x + 96, impC.y + 22), add(grip2, mul(fn, -26)), grip2, width: 13, prof: { t in 1.0 - 0.2 * t }, jitter: 1, color: solid)
ctx.setFillColor(solid)
ctx.fillEllipse(in: CGRect(x: grip1.x - 11, y: grip1.y - 11, width: 22, height: 22))
ctx.fillEllipse(in: CGRect(x: grip2.x - 11, y: grip2.y - 11, width: 22, height: 22))
// Face: eyes and grin cut out to bare paper, pupils looking up-right at the arrow.
let eyeY = impC.y + 50
for (ex, er) in [(impC.x - 26, CGFloat(25)), (impC.x + 30, CGFloat(28))] {
    ctx.setBlendMode(.clear)
    ctx.addPath(roughen(CGPath(ellipseIn: CGRect(x: ex - er, y: eyeY - er * 1.1, width: 2 * er, height: 2.2 * er), transform: nil), amp: 0.8))
    ctx.fillPath()
    ctx.setBlendMode(.normal)
    ctx.setFillColor(solid)
    ctx.fillEllipse(in: CGRect(x: ex + er * 0.12, y: eyeY + er * 0.05, width: er * 0.95, height: er * 1.05))
    ctx.setBlendMode(.clear)
    ctx.fillEllipse(in: CGRect(x: ex + er * 0.40, y: eyeY + er * 0.55, width: er * 0.30, height: er * 0.30))
    ctx.setBlendMode(.normal)
}
do {
    let m = CGMutablePath()
    m.move(to: pt(impC.x - 34, impC.y + 4))
    m.addCurve(to: pt(impC.x + 44, impC.y + 6), control1: pt(impC.x - 20, impC.y - 26), control2: pt(impC.x + 30, impC.y - 26))
    m.addCurve(to: pt(impC.x - 34, impC.y + 4), control1: pt(impC.x + 24, impC.y - 6), control2: pt(impC.x - 14, impC.y - 6))
    m.closeSubpath()
    ctx.setBlendMode(.clear); ctx.addPath(roughen(m, amp: 0.6)); ctx.fillPath(); ctx.setBlendMode(.normal)
}
ctx.endTransparencyLayer()
ctx.restoreGState()
let impHeadTop = add(impAnchor, mul(sub(pt(impC.x, impC.y + 122), impAnchor), impK))


// Blades in front of the imp so it stands in the grass.
var frontRng = RNG(314)
for _ in 0..<14 {
    let x = frontRng.r(170, 500)
    blade(pt(x, frontRng.r(96, 140)), h: frontRng.r(46, 90), lean: frontRng.r(-30, 30), w: frontRng.r(2.8, 4.6))
}

// The imp's exclamation, right by its head: a written "!" (the tombstone follows on the paper).
let bangW = write([("!", 1, 0)], unit: 1.28, slant: 0.22, seed: 41)
let bangC = pt(impHeadTop.x + 196, impHeadTop.y - 70)
let bangB = draw(bangW, center: bangC, penW: 24, capH: 72 * 1.28)
// Blot: the pen rested at the tail of f_! before drawing the arrow.
blot(ctx, pt(bKX.maxX + 22, midT - 3), r: 13, seed: 5, stretch: 1.25)

// Dry-pen grain: lift a little ink out in specks so it isn't flat.
var drng = RNG(77)
ctx.setBlendMode(.destinationOut)
for _ in 0..<26000 {
    let x = drng.r(100, 924), y = drng.r(100, 924), r = drng.r(0.6, 1.8)
    ctx.setFillColor(NSColor.black.withAlphaComponent(drng.r(0.08, 0.30)).cgColor)
    ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
}
ctx.setBlendMode(.normal)

// ---------- Soak the ink into the sheet ----------
let inkImg = ctx.makeImage()!
let inkCI = CIImage(cgImage: inkImg)
// Bleed: a feathered, slightly warmer halo under every stroke.
let bleedMask = inkCI.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 2.6]).cropped(to: full)
let bleedCol = CIImage(color: CIColor(cgColor: P.bleed.cgColor)).cropped(to: full)
let bleedCI = bleedCol.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: bleedMask])
let bleedImg = ciCtx.createCGImage(bleedCI, from: full)!
pctx.setBlendMode(.multiply)
pctx.setAlpha(0.55)
pctx.draw(bleedImg, in: full)
pctx.setAlpha(1)
pctx.draw(inkImg, in: full)
pctx.setBlendMode(.normal)

// The tombstone: a flat little dab of amber gouache, multiplied into the paper.
do {
    let r = CGRect(x: bangB.maxX + 10, y: bangB.minY + 2, width: 26, height: 32)
    pctx.setBlendMode(.multiply)
    pctx.setFillColor(P.accent.cgColor)
    var tr = CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: -0.05).translatedBy(x: -r.midX, y: -r.midY)
    pctx.addPath(roughen(CGPath(rect: r, transform: &tr), amp: 0.9)); pctx.fillPath()
    var trng = RNG(88)
    pctx.setFillColor(P.accent.withAlphaComponent(0.45).cgColor)
    for _ in 0..<14 {   // pigment pooling
        let q = pt(trng.r(r.minX + 2, r.maxX - 3), trng.r(r.minY + 2, r.maxY - 3)), rr = trng.r(1, 2.6)
        pctx.fillEllipse(in: CGRect(x: q.x, y: q.y, width: rr, height: rr))
    }
    pctx.setBlendMode(.normal)
}

// A few paper fibres sit over the ink (it's in the sheet, not on glass).
for _ in 0..<160 {
    let x = grng.r(100, 924), y = grng.r(100, 924)
    let ang = grng.r(0, 2 * .pi), l = grng.r(5, 14)
    pctx.setStrokeColor(rgb(1, 0.99, 0.95, grng.r(0.10, 0.28)).cgColor)
    pctx.setLineWidth(grng.r(0.5, 0.9))
    pctx.move(to: pt(x, y)); pctx.addLine(to: pt(x + l * cos(ang), y + l * sin(ang))); pctx.strokePath()
}

// ---------- Edges ----------
// Age-toning: a warm band just inside the edge, uneven (shadow-only trick).
let off: CGFloat = 4000
pctx.saveGState()
pctx.translateBy(x: off, y: 0)
pctx.addPath(tileCG)
pctx.setLineWidth(14)
pctx.setStrokeColor(NSColor.black.cgColor)
pctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 26, color: P.edge.withAlphaComponent(sepia ? 0.55 : 0.42).cgColor)
pctx.strokePath()
pctx.restoreGState()
pctx.saveGState()
pctx.setBlendMode(.multiply); pctx.setAlpha(0.25)
pctx.addPath(tileCG); pctx.setLineWidth(70); pctx.replacePathWithStrokedPath(); pctx.clip()
pctx.draw(noiseImage(blur: 9, contrast: 12, seedShift: 503), in: full)
pctx.restoreGState()

// Lifted bottom-right corner: crease shade, then the bright lifted curve, then a darker tip.
do {
    // Iso-lines are arcs around a point beyond the corner, so the bend reads curved.
    let tip = add(pt(512, 512), mul(uC, curlTip))
    let C = add(tip, mul(uC, 150))
    let r0: CGFloat = 150, r1: CGFloat = 150 + (curlTip - curlStart)
    let g = NSGradient(colors: [rgb(0.40, 0.28, 0.14, 0.24), rgb(1, 0.98, 0.93, 0.06), rgb(1, 0.98, 0.93, 0.20),
                                rgb(0.38, 0.27, 0.13, 0.20), rgb(0.35, 0.25, 0.12, 0.0)],
                       atLocations: [0, 0.22, 0.48, 0.74, 1], colorSpace: .sRGB)!
    pctx.saveGState()
    pctx.addPath(tileCG); pctx.clip()
    g.draw(fromCenter: C, radius: r0, toCenter: C, radius: r1, options: [])
    pctx.restoreGState()
}
pctx.restoreGState()   // end tile clip

// A thin warm paper edge so the sheet holds against white backgrounds.
pctx.saveGState()
pctx.addPath(tileCG)
pctx.setLineWidth(2.4)
pctx.setStrokeColor(P.edge.withAlphaComponent(0.55).cgColor)
pctx.strokePath()
pctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
