// Icon proposal "node2": the nodal cubic y^2 = x^3 + x^2 (x = t^2 - 1, y = t(t^2 - 1)), its axis laid
// exactly on the tile's diagonal so the whole picture is mirror-symmetric, with an amber ∎ on the node.
//   default : luminous curve on midnight-navy Liquid Glass; the ∎ is translucent amber glass that
//             magnifies the crossing of the two orthogonal branches beneath it.
//   paper   : the same curve inked (broad nib) on cream paper, graphite level sets, flat amber ∎ wash.
// Faint level sets f = c of f = y^2 - x^3 - x^2 hint at the saddle at the node.
// Usage: swift make.swift <fontsDir> <out.png> [paper]
// (No glyphs are drawn; fontsDir is accepted for a uniform interface.)
import AppKit
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png> [paper]\n", stderr); exit(2) }
let variant = a.count >= 4 ? a[3] : "glass"
let isPaper = variant == "paper"
let env = ProcessInfo.processInfo.environment
func P(_ k: String, _ d: CGFloat) -> CGFloat { env[k].flatMap { Double($0) }.map { CGFloat($0) } ?? d }

let S: CGFloat = 1024
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                     bytesPerRow: 0, bitsPerPixel: 0)!
}
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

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

// ---------------- Geometry ----------------
// Axis at exactly -45deg: +x (math) points to the lower right, the loop to the upper left, and the node
// tangents (y = ±x) come out exactly horizontal and vertical.  With node on the diagonal x + y = 1024
// the reflection y -> -y of the curve is the reflection of the tile in that diagonal.
let th: CGFloat = -45 * .pi / 180
let d = P("D", 106)                           // node offset from centre along the diagonal
let node = pt(512 + d, 512 - d)
let k = P("K", 455)                           // pixels per unit
let q = P("Q", isPaper ? 158 : 172)          // ∎ side
let lineW = P("LW", isPaper ? 38 : 40)
let blurR = P("BLUR", 9)

func toPx(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
    pt(node.x + k * (u * cos(th) - v * sin(th)), node.y + k * (u * sin(th) + v * cos(th)))
}
func toMath(_ p: CGPoint) -> (CGFloat, CGFloat) {
    let dx = (p.x - node.x) / k, dy = (p.y - node.y) / k
    return (dx * cos(th) + dy * sin(th), -dx * sin(th) + dy * cos(th))
}
func curvePt(_ t: CGFloat) -> CGPoint { toPx(t*t - 1, t*(t*t - 1)) }
func curveTan(_ t: CGFloat) -> CGPoint {     // d/dt in pixels (unnormalised)
    let du = 2*t, dv = 3*t*t - 1
    return pt(k * (du * cos(th) - dv * sin(th)), k * (du * sin(th) + dv * cos(th)))
}

let off: CGFloat = 4000
let loopTip = toPx(-1, 0)
let T: CGFloat = P("T", 2.3), N = 2400
let curve = CGMutablePath()
for i in 0...N {
    let t = -T + 2*T*CGFloat(i)/CGFloat(N)
    let p = curvePt(t)
    if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
}

let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
let qRect = CGRect(x: node.x - q/2, y: node.y - q/2, width: q, height: q)
let body = CGPath(roundedRect: qRect, cornerWidth: P("QR", isPaper ? 6 : 18), cornerHeight: P("QR", isPaper ? 6 : 18), transform: nil)

// Level sets of f = y^2 - x^3 - x^2 as an anti-aliased distance field image.
func levelImage(levels: [CGFloat], alpha: CGFloat, rgb: (CGFloat, CGFloat, CGFloat), halfW: CGFloat, fadeK: CGFloat) -> CGImage {
    let W = Int(S)
    var buf = [UInt8](repeating: 0, count: W * W * 4)
    for py in 0..<W {
        for px in 0..<W {
            let (u, v) = toMath(pt(CGFloat(px) + 0.5, CGFloat(py) + 0.5))
            let f = v*v - u*u*u - u*u
            let gx = -3*u*u - 2*u, gy = 2*v
            let g = max(sqrt(gx*gx + gy*gy), 1e-4) / k
            var best: CGFloat = 0
            for lv in levels {
                let dd = abs(f - lv) / g
                best = max(best, max(0, 1 - max(0, dd - halfW) / 1.1))
            }
            if best <= 0 { continue }
            let r = sqrt((u + 0.45)*(u + 0.45) + v*v)
            let fade = max(0, min(1, 1.3 - fadeK * r))
            let al = best * fade * alpha
            let i = ((W - 1 - py) * W + px) * 4
            buf[i] = UInt8(255 * rgb.0 * al); buf[i+1] = UInt8(255 * rgb.1 * al); buf[i+2] = UInt8(255 * rgb.2 * al); buf[i+3] = UInt8(255 * al)
        }
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let prov = CGDataProvider(data: Data(buf) as CFData)!
    return CGImage(width: W, height: W, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W*4, space: cs,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}
// Two levels each side of the critical value 0, mirror-symmetric automatically (f is even in y).
let levels: [CGFloat] = (env["LEVELS"] ?? "-0.10,-0.03,0.06,0.20").split(separator: ",").map { CGFloat(Double($0)!) }

func save(_ rep: NSBitmapImageRep) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
}

// =====================================================================================
// PAPER
// =====================================================================================
if isPaper {
    let rep = newRep()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // Drop shadow under the sheet.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.30).cgColor)
    c(0.80, 0.70, 0.52).setFill(); tile.fill()
    ctx.restoreGState()

    ctx.saveGState(); tile.addClip()
    NSGradient(colors: [c(0.985, 0.958, 0.890), c(0.968, 0.930, 0.842), c(0.930, 0.872, 0.755)],
               atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tile, angle: -90)
    var g = RNG(7)
    for _ in 0..<9000 {
        let x = g.r(100, 924), y = g.r(100, 924), r = g.r(0.6, 1.8)
        let col = g.u() < 0.6 ? c(0.45, 0.34, 0.20, g.r(0.03, 0.09)) : c(1, 1, 1, g.r(0.10, 0.30))
        ctx.setFillColor(col.cgColor); ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
    }
    for _ in 0..<260 {
        let x = g.r(100, 924), y = g.r(100, 924), ang = g.r(0, .pi), l = g.r(8, 26)
        ctx.setStrokeColor(c(0.55, 0.42, 0.25, g.r(0.05, 0.10)).cgColor); ctx.setLineWidth(g.r(0.6, 1.2))
        ctx.move(to: pt(x, y))
        ctx.addQuadCurve(to: pt(x + l*cos(ang), y + l*sin(ang)), control: pt(x + l*0.5*cos(ang) + 3, y + l*0.5*sin(ang) - 3))
        ctx.strokePath()
    }
    NSGradient(colors: [c(0.60, 0.42, 0.20, 0), c(0.60, 0.42, 0.20, 0), c(0.55, 0.38, 0.18, 0.22)],
               atLocations: [0, 0.62, 1], colorSpace: .sRGB)!
        .draw(fromCenter: pt(512, 560), radius: 0, toCenter: pt(512, 560), radius: 620, options: [])

    // Graphite level sets.
    let la = P("LA", 0.30)
    if la > 0 {
        ctx.saveGState(); ctx.setBlendMode(.multiply)
        ctx.draw(levelImage(levels: levels, alpha: la, rgb: (0.36, 0.33, 0.30), halfW: P("LHW", 0.9), fadeK: 0.5),
                 in: CGRect(x: 0, y: 0, width: S, height: S))
        ctx.restoreGState()
    }

    // Amber ∎: a flat gouache wash with slightly uneven density and a darker settled edge.
    var rr = RNG(31)
    func roughRect(_ r: CGRect, amp: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let n = 10
        var pts: [CGPoint] = []
        for s in 0..<4 {
            for i in 0..<n {
                let f = CGFloat(i) / CGFloat(n)
                let base: CGPoint
                switch s {
                case 0: base = pt(r.minX + f*r.width, r.minY)
                case 1: base = pt(r.maxX, r.minY + f*r.height)
                case 2: base = pt(r.maxX - f*r.width, r.maxY)
                default: base = pt(r.minX, r.maxY - f*r.height)
                }
                pts.append(pt(base.x + rr.r(-amp, amp), base.y + rr.r(-amp, amp)))
            }
        }
        p.addLines(between: pts); p.closeSubpath(); return p
    }
    ctx.saveGState()
    ctx.setBlendMode(.multiply)
    let wash = roughRect(qRect, amp: 0.7)
    ctx.addPath(wash); ctx.setFillColor(c(0.95, 0.63, 0.16, P("QA", 0.92)).cgColor); ctx.fillPath()
    ctx.addPath(wash); ctx.clip()
    // pigment pooling toward the lower edge, lighter blooms inside
    NSGradient(colors: [c(1, 1, 1, 0), c(0.86, 0.46, 0.06, 0.35)], atLocations: [0.55, 1], colorSpace: .sRGB)!
        .draw(in: qRect, angle: -90)
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(wash); ctx.clip(); ctx.setBlendMode(.screen)
    for _ in 0..<14 {
        let cx = rr.r(qRect.minX, qRect.maxX), cy = rr.r(qRect.minY, qRect.maxY), r0 = rr.r(14, 40)
        NSGradient(colors: [c(1, 0.92, 0.70, rr.r(0.06, 0.14)), c(1, 0.92, 0.70, 0)])!
            .draw(fromCenter: pt(cx, cy), radius: 0, toCenter: pt(cx, cy), radius: r0, options: [])
    }
    ctx.restoreGState()
    ctx.saveGState(); ctx.setBlendMode(.multiply)
    ctx.addPath(wash); ctx.setLineWidth(3.2); ctx.setStrokeColor(c(0.80, 0.44, 0.06, 0.55).cgColor); ctx.strokePath()
    ctx.restoreGState()

    // Ink: the exact parametrisation, offset by a broad-nib width (nib along the axis => width depends
    // on |sin(dir - axis)|, which is invariant under the diagonal mirror).
    let ink = c(0.10, 0.085, 0.075)
    var left: [CGPoint] = [], right: [CGPoint] = []
    let M = 1600
    let nibMin = P("NIB", 0.55)
    for i in 0...M {
        let t = -T + 2*T*CGFloat(i)/CGFloat(M)
        let p = curvePt(t), tg = curveTan(t)
        let l = max(hypot(tg.x, tg.y), 1e-6)
        let dir = pt(tg.x / l, tg.y / l)
        let nrm = pt(-dir.y, dir.x)
        let ang = atan2(dir.y, dir.x) - th
        var w = lineW * (nibMin + (1 - nibMin) * abs(sin(ang)))
        // taper the far ends of the branches (they run off the sheet anyway)
        let e = min(1, (T - abs(t)) / 0.25)
        w *= 0.75 + 0.25 * e
        left.append(pt(p.x + nrm.x * w/2, p.y + nrm.y * w/2))
        right.append(pt(p.x - nrm.x * w/2, p.y - nrm.y * w/2))
    }
    let inkPath = CGMutablePath()
    inkPath.addLines(between: left); inkPath.addLines(between: right.reversed()); inkPath.closeSubpath()
    ctx.saveGState()
    // a faint bleed halo into the paper, then the ink body
    ctx.setShadow(offset: .zero, blur: 2.5, color: c(0.10, 0.085, 0.075, 0.55).cgColor)
    ctx.addPath(inkPath); ctx.setFillColor(ink.cgColor); ctx.fillPath(using: .winding)
    ctx.restoreGState()
    // ink sheen/grain: a few lighter specks so it is not a vector-flat fill
    ctx.saveGState(); ctx.addPath(inkPath); ctx.clip(using: .winding)
    var ig = RNG(99)
    for _ in 0..<2200 {
        let x = ig.r(100, 924), y = ig.r(100, 924), r = ig.r(0.8, 2.2)
        ctx.setFillColor(c(0.32, 0.27, 0.22, ig.r(0.10, 0.30)).cgColor)
        ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
    }
    ctx.restoreGState()
    ctx.restoreGState()

    NSGraphicsContext.current = nil
    save(rep)
    exit(0)
}

// =====================================================================================
// GLASS (default)
// =====================================================================================
func drawCurve(_ ctx: CGContext, glow: Bool, width: CGFloat = lineW) {
    if glow {
        ctx.saveGState()
        ctx.translateBy(x: off, y: 0)
        ctx.addPath(curve); ctx.setLineWidth(width); ctx.setLineJoin(.round)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: P("GLOW", 46), color: c(0.45, 0.70, 1.0, 0.85).cgColor)
        ctx.strokePath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(curve); ctx.setLineWidth(width); ctx.setLineJoin(.round); ctx.replacePathWithStrokedPath(); ctx.clip()
    NSGradient(colors: [c(0.80, 0.90, 1.0), c(0.58, 0.78, 1.0), c(0.42, 0.66, 1.0)], atLocations: [0, 0.5, 1], colorSpace: .sRGB)!
        .draw(fromCenter: loopTip, radius: 0, toCenter: loopTip, radius: k * 2.2, options: [.drawsAfterEndingLocation])
    ctx.restoreGState()
    let coreW = width * P("CORE", 0.42)
    ctx.saveGState()
    ctx.addPath(curve); ctx.setLineWidth(width); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.translateBy(x: off, y: 0)
    ctx.addPath(curve); ctx.setLineWidth(coreW); ctx.setLineJoin(.round); ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: coreW * 0.6, color: c(1, 1, 1, 0.95).cgColor)
    ctx.strokePath()
    ctx.restoreGState()
}

let rep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
var ctx = NSGraphicsContext.current!.cgContext

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
c(0.06, 0.08, 0.19).setFill(); tile.fill()
ctx.restoreGState()

ctx.saveGState()
tile.addClip()
NSGradient(colors: [c(0.17, 0.24, 0.48), c(0.09, 0.12, 0.30), c(0.04, 0.05, 0.15)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
NSGradient(colors: [NSColor.white.withAlphaComponent(P("TOPGLOW", 0.10)), NSColor.white.withAlphaComponent(0.0)])!
    .draw(fromCenter: pt(330, 900), radius: 0, toCenter: pt(330, 900), radius: 560, options: [])
let la = P("LA", 0.26)
let lvlImg: CGImage? = la > 0 ? levelImage(levels: levels, alpha: la, rgb: (0.62, 0.74, 1.0), halfW: P("LHW", 2.6), fadeK: 0.55) : nil
if let li = lvlImg { ctx.draw(li, in: CGRect(x: 0, y: 0, width: S, height: S)) }
drawCurve(ctx, glow: true)
ctx.restoreGState()
NSGraphicsContext.current = nil

let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
func blur(_ img: CGImage, _ r: CGFloat) -> CGImage {
    let x = CIImage(cgImage: img)
    return ci.createCGImage(x.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: r]).cropped(to: x.extent), from: x.extent)!
}
let scene = rep.cgImage!
let sceneBlur = blur(scene, P("SCENEBLUR", 5))
let crep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: crep)
drawCurve(NSGraphicsContext.current!.cgContext, glow: false, width: lineW * P("THRUW", 0.46))
NSGraphicsContext.current = nil
let curveSharp = blur(crep.cgImage!, P("THRUBLUR", 0.6))

NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext

// ---------------- Tile depth: inner bevel light/shade (drawn before the ∎) ----------------
ctx.saveGState(); tile.addClip()
func tileInnerShadow(_ o: CGSize, _ b: CGFloat, _ col: NSColor) {
    ctx.saveGState()
    let ring = CGMutablePath(); ring.addRect(tileRect.insetBy(dx: -120, dy: -120)); ring.addPath(tile.cgPath)
    ctx.setShadow(offset: o, blur: b, color: col.cgColor)
    ctx.addPath(ring); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}
tileInnerShadow(CGSize(width: 0, height: -P("BEVY", 10)), P("BEVB", 22), c(0.75, 0.85, 1.0, P("BEVA", 0.50)))  // top lit edge
tileInnerShadow(CGSize(width: 0, height: 14), 30, c(0.0, 0.0, 0.05, P("SHADEA", 0.55)))                           // bottom thickness
ctx.restoreGState()

// ---------------- The ∎: translucent amber glass lens on the node ----------------
ctx.saveGState()
tile.addClip()
let qc = node
ctx.saveGState(); ctx.setBlendMode(.screen)
NSGradient(colors: [c(1.0, 0.68, 0.24, P("HALO", 0.42)), c(1.0, 0.68, 0.24, 0.0)])!
    .draw(fromCenter: qc, radius: q*0.40, toCenter: qc, radius: q*1.05, options: [])
ctx.restoreGState()
// soft contact shadow (the glass floats a little above the tile)
ctx.saveGState()
let ring0 = CGMutablePath(); ring0.addRect(qRect.insetBy(dx: -200, dy: -200)); ring0.addPath(body)
ctx.addPath(ring0); ctx.clip(using: .evenOdd)
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: c(0.01, 0.02, 0.08, P("QSHADOW", 0.55)).cgColor)
ctx.addPath(body); ctx.setFillColor(c(0.2, 0.12, 0.02).cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState(); ctx.addPath(body); ctx.clip()
let mag = P("MAG", 1.25)
func magnified(_ img: CGImage, _ m: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: qc.x, y: qc.y); ctx.scaleBy(x: m, y: m); ctx.translateBy(x: -qc.x, y: -qc.y)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: S, height: S))
    ctx.restoreGState()
}
// 1. what's behind, refracted (magnified, slightly frosted)
magnified(sceneBlur, mag)
// 2. amber tint
ctx.saveGState(); ctx.setBlendMode(.normal)
NSGradient(colors: [c(1.0, 0.76, 0.32, P("QA", 0.60)), c(0.98, 0.58, 0.14, P("QA", 0.60)), c(0.84, 0.42, 0.05, P("QA", 0.60) + 0.06)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: qRect, angle: -90)
ctx.restoreGState()
// light gathered inside the glass: a warm glow from the centre, so the corners stay amber, not brown
ctx.saveGState(); ctx.setBlendMode(.screen)
NSGradient(colors: [c(1.0, 0.78, 0.36, P("GATHER", 0.55)), c(1.0, 0.62, 0.18, P("GATHER", 0.55) * 0.45)])!
    .draw(fromCenter: qc, radius: 0, toCenter: qc, radius: q * 0.72, options: [.drawsAfterEndingLocation])
ctx.restoreGState()
// the saddle level sets continue through the glass, refracted: they jump at the rim
if la > 0, P("LVLTHRU", 0) > 0 {
    let li = levelImage(levels: levels, alpha: 1, rgb: (1.0, 0.93, 0.78), halfW: P("LHW", 2.6) * 0.8, fadeK: 0)
    ctx.saveGState(); ctx.setBlendMode(.screen); ctx.setAlpha(P("LVLTHRU", 0))
    magnified(li, mag)
    ctx.restoreGState()
}
// 3. the crossing, magnified and bright: the hero
ctx.saveGState(); ctx.setBlendMode(.plusLighter); ctx.setAlpha(P("THRU", 0.95))
magnified(curveSharp, mag)
ctx.restoreGState()
ctx.saveGState(); ctx.setBlendMode(.multiply)
c(1.0, 0.80, 0.50, P("MUL", 0.35)).setFill(); ctx.fill(qRect)
ctx.restoreGState()
// 4. sheen, glint, inner edges, rim
NSGradient(colors: [NSColor.white.withAlphaComponent(0.26), NSColor.white.withAlphaComponent(0.05), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 0.38, 0.6], colorSpace: .sRGB)!.draw(in: qRect, angle: -45)
func innerShadow(_ o: CGSize, _ b: CGFloat, _ col: NSColor) {
    ctx.saveGState()
    let ring = CGMutablePath(); ring.addRect(qRect.insetBy(dx: -80, dy: -80)); ring.addPath(body)
    ctx.setShadow(offset: o, blur: b, color: col.cgColor)
    ctx.addPath(ring); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}
innerShadow(CGSize(width: 0, height: -7), 14, c(1.0, 0.92, 0.62, 0.75))     // lit top inner edge
innerShadow(CGSize(width: 0, height: 9), 16, c(0.55, 0.28, 0.02, 0.60))     // amber-dark lower inner edge
innerShadow(.zero, 10, c(1.0, 0.62, 0.15, 0.85))                             // saturated amber edge (survives at 16px)
ctx.addPath(body); ctx.setLineWidth(6); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.25), c(1.0, 0.75, 0.35, 0.55)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: qRect, angle: -45)
ctx.restoreGState()
ctx.restoreGState()

// ---------------- Tile glass rim ----------------
ctx.saveGState(); tile.addClip()
let hl = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
ctx.addPath(hl.cgPath); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.50), NSColor.white.withAlphaComponent(0.06), NSColor.white.withAlphaComponent(0.20)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
ctx.restoreGState()

NSGraphicsContext.current = nil
save(rep)
