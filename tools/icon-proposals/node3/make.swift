// Icon proposal "node3" (node2 + reviewer fixes): the nodal cubic y^2 = x^3 + x^2 (x = t^2 - 1, y = t(t^2 - 1)),
// its axis laid exactly on the tile's diagonal so the whole picture is mirror-symmetric, with an amber ∎ on the node.
//   default : luminous curve on midnight-navy Liquid Glass; the ∎ is translucent amber glass (typographic
//             tombstone corners) through which the same blue-white curve is seen, thinner and dimmer.
//   paper   : the same curve inked (broad nib) on grr-paper's sheet; the ink lives in its own layer and is
//             soaked into the paper (warm bleed, dry-brush grain, multiply); the ∎ is a flat gouache dab
//             with soft irregular edges and pigment pooled at the bottom. No glass, no highlights.
// Faint level sets f = c of f = y^2 - x^3 - x^2 (two inside the loop, two outside) hint at the saddle at the
// node; they are masked away within ~14px of the stroke and of the ∎ so each reads as its own level set.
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
let full = CGRect(x: 0, y: 0, width: S, height: S)
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                     bytesPerRow: 0, bitsPerPixel: 0)!
}
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
func layer() -> CGContext {
    CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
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
// Smooth 1-D noise in [-1, 1]: a seeded sum of sines (from grr-paper).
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

let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
func blur(_ img: CGImage, _ r: CGFloat) -> CGImage {
    let x = CIImage(cgImage: img)
    return ci.createCGImage(x.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: r]).cropped(to: x.extent), from: x.extent)!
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
let tileCG = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)
let qRect = CGRect(x: node.x - q/2, y: node.y - q/2, width: q, height: q)
let qR = P("QR", 6)                           // typographic tombstone, not an app button
let body = CGPath(roundedRect: qRect, cornerWidth: qR, cornerHeight: qR, transform: nil)

// Level sets of f = y^2 - x^3 - x^2 as an anti-aliased distance field image.
func levelImage(levels: [CGFloat], alpha: CGFloat, rgb: (CGFloat, CGFloat, CGFloat), halfW: CGFloat, fadeK: CGFloat) -> CGImage {
    let W = Int(S)
    let deepest = levels.min() ?? 0
    var buf = [UInt8](repeating: 0, count: W * W * 4)
    for py in 0..<W {
        for px in 0..<W {
            let (u, v) = toMath(pt(CGFloat(px) + 0.5, CGFloat(py) + 0.5))
            let f = v*v - u*u*u - u*u
            let gx = -3*u*u - 2*u, gy = 2*v
            let g = max(sqrt(gx*gx + gy*gy), 1e-4) / k
            var best: CGFloat = 0
            for lv in levels {
                // the negative levels also have a component in the u > 0 wedge between the branches; only the
                // deepest one is kept there (the shallower one would be a stub cut off by the ∎ keep-out)
                if lv < 0 && u > 0 && lv > deepest { continue }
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
    let prov = CGDataProvider(data: Data(buf) as CFData)!
    let raw = CGImage(width: W, height: W, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W*4, space: sRGB,
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                      provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    // Keep-out: every level converges onto the branches far out (v ~ ±u^{3/2} + c/2u^{3/2}) and the
    // u>0 component of the negative levels ends at the ∎ corner, so erase the contours softly within
    // ~CLEAR px of the stroke edge and of the ∎.
    let clear = P("CLEAR", 14)
    let L = layer()
    L.draw(raw, in: full)
    L.setBlendMode(.destinationOut)
    L.translateBy(x: off, y: 0)
    L.setShadow(offset: CGSize(width: -off, height: 0), blur: clear * 0.7, color: NSColor.black.cgColor)
    L.addPath(curve); L.setLineWidth(lineW + 2 * clear); L.setLineJoin(.round); L.setLineCap(.round)
    L.setStrokeColor(NSColor.black.cgColor); L.strokePath()
    L.addPath(CGPath(roundedRect: qRect.insetBy(dx: -clear, dy: -clear), cornerWidth: clear, cornerHeight: clear, transform: nil))
    L.setFillColor(NSColor.black.cgColor); L.fillPath()
    return L.makeImage()!
}
// Two levels inside/near the loop (f < 0, min -4/27 at u = -2/3) and two outside (f > 0); f is even in y so
// every level set is mirror-symmetric automatically.  At the loop each is >= 20px clear of the stroke edge.
let levels: [CGFloat] = (env["LEVELS"] ?? "-0.12,-0.08,0.12,0.24").split(separator: ",").map { CGFloat(Double($0)!) }

func save(_ rep: NSBitmapImageRep) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
}

// =====================================================================================
// PAPER (sheet from grr-paper, so the two read as a set)
// =====================================================================================
if isPaper {
    let paperTop = c(0.985, 0.968, 0.925), paperMid = c(0.972, 0.948, 0.893), paperBot = c(0.945, 0.912, 0.840)
    let ink = c(0.075, 0.07, 0.085), inkAlpha: CGFloat = P("INKA", 0.88)
    let bleedCol = c(0.30, 0.22, 0.16)          // a touch warmer than grr's, so the bleed reads warm
    let fibreDark = c(0.48, 0.40, 0.30), foxing = c(0.66, 0.44, 0.22), edgeCol = c(0.60, 0.48, 0.32)

    let rep = newRep()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let pctx = NSGraphicsContext.current!.cgContext
    func norm(_ p: CGPoint) -> CGPoint { let l = max(hypot(p.x, p.y), 1e-6); return pt(p.x / l, p.y / l) }
    // Lifted bottom-right corner: the corner sits on the mirror diagonal, so it keeps the symmetry.
    let uC = norm(pt(1, -1))
    let curlTip: CGFloat = (739 - 512) * uC.x + (285 - 512) * uC.y + 185
    let curlStart: CGFloat = curlTip - 118

    pctx.saveGState()
    pctx.setShadow(offset: CGSize(width: 0, height: -9), blur: 22, color: NSColor.black.withAlphaComponent(0.30).cgColor)
    pctx.setFillColor(paperBot.cgColor); pctx.addPath(tileCG); pctx.fillPath()
    pctx.restoreGState()
    pctx.saveGState()
    pctx.setShadow(offset: CGSize(width: -5, height: -15), blur: 24, color: NSColor.black.withAlphaComponent(0.26).cgColor)
    pctx.setFillColor(paperBot.cgColor)
    pctx.fillEllipse(in: CGRect(x: 739 - 172, y: 285 - 172, width: 344, height: 344))
    pctx.restoreGState()

    pctx.saveGState()
    pctx.addPath(tileCG); pctx.clip()
    // light from the upper left, along the mirror diagonal's normal (symmetric)
    NSGradient(colors: [paperTop, paperMid, paperBot], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
        .draw(in: tile, angle: -45)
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
        return ci.createCGImage(img.cropped(to: full), from: full)!
    }
    // cloudy formation, then fine tooth
    pctx.setBlendMode(.multiply); pctx.setAlpha(0.10)
    pctx.draw(noiseImage(blur: 22, contrast: 28, seedShift: 311), in: full)
    pctx.setAlpha(0.07)
    pctx.draw(noiseImage(blur: 6, contrast: 7, seedShift: 97), in: full)
    pctx.setAlpha(0.05)
    pctx.draw(noiseImage(blur: 0.6, contrast: 1.6, seedShift: 13), in: full)
    pctx.setAlpha(1); pctx.setBlendMode(.normal)
    // fibres
    var grng = RNG(7)
    for i in 0..<520 {
        let x = grng.r(100, 924), y = grng.r(100, 924)
        let ang = grng.r(0, 2 * .pi), l = grng.r(6, 22), bend = grng.r(-5, 5)
        let light = i % 3 == 0
        pctx.setStrokeColor(light ? c(1, 1, 1, grng.r(0.25, 0.5)).cgColor : fibreDark.withAlphaComponent(grng.r(0.06, 0.15)).cgColor)
        pctx.setLineWidth(grng.r(0.5, 1.1))
        pctx.move(to: pt(x, y))
        pctx.addQuadCurve(to: pt(x + l * cos(ang), y + l * sin(ang)),
                          control: pt(x + l * 0.5 * cos(ang) - bend * sin(ang), y + l * 0.5 * sin(ang) + bend * cos(ang)))
        pctx.strokePath()
    }
    for _ in 0..<2600 {
        let x = grng.r(100, 924), y = grng.r(100, 924), r = grng.r(0.5, 1.5)
        pctx.setFillColor(fibreDark.withAlphaComponent(grng.r(0.05, 0.14)).cgColor)
        pctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
    }
    // a little foxing near the edges (no rules / margin: they would fight the level sets and the symmetry)
    var frng = RNG(2024)
    for (x, y, r) in [(868.0, 700.0, 9.0), (884.0, 676.0, 4.0), (176.0, 330.0, 8.0), (690.0, 880.0, 5.0), (300.0, 160.0, 5.0)] as [(CGFloat, CGFloat, CGFloat)] {
        NSGradient(colors: [foxing.withAlphaComponent(0.26), foxing.withAlphaComponent(0.10), foxing.withAlphaComponent(0)],
                   atLocations: [0, 0.45, 1], colorSpace: .sRGB)!
            .draw(fromCenter: pt(x, y), radius: 0, toCenter: pt(x, y), radius: r * 2.6, options: [])
        pctx.setFillColor(foxing.withAlphaComponent(0.24).cgColor)
        for _ in 0..<4 {
            let rr = r * frng.r(0.15, 0.35)
            pctx.fillEllipse(in: CGRect(x: x + frng.r(-r, r) * 0.6 - rr, y: y + frng.r(-r, r) * 0.6 - rr, width: 2 * rr, height: 2 * rr))
        }
    }

    // Graphite level sets.
    let la = P("LA", 0.34)
    if la > 0 {
        pctx.saveGState(); pctx.setBlendMode(.multiply)
        pctx.draw(levelImage(levels: levels, alpha: la, rgb: (0.36, 0.33, 0.30), halfW: P("LHW", 0.9), fadeK: 0.5), in: full)
        pctx.restoreGState()
    }

    // ---- Amber ∎: a flat gouache dab in its own layer; soft, slightly irregular edges; pigment pooled
    // along the bottom; then multiplied into the sheet. No outline.
    do {
        let G = layer()
        var gr = RNG(31)
        let sides = (0..<4).map { _ in Wobble(&gr, base: 1.1) }
        let outline = CGMutablePath()
        let n = 48
        let amp = P("QAMP", 2.0)
        var first = true
        for s in 0..<4 {
            for i in 0..<n {
                let f = CGFloat(i) / CGFloat(n)
                let base: CGPoint, nrm: CGPoint
                switch s {
                case 0: base = pt(qRect.minX + f*q, qRect.minY); nrm = pt(0, -1)
                case 1: base = pt(qRect.maxX, qRect.minY + f*q); nrm = pt(1, 0)
                case 2: base = pt(qRect.maxX - f*q, qRect.maxY); nrm = pt(0, 1)
                default: base = pt(qRect.minX, qRect.maxY - f*q); nrm = pt(-1, 0)
                }
                // corners pulled in a hair (a brush can't paint a mathematical corner)
                let cornerPull = 1.6 * max(0, 1 - min(f, 1 - f) * CGFloat(n) / 3)
                let o = amp * sides[s].at(f) + gr.r(-0.35, 0.35) - cornerPull
                let p = pt(base.x + nrm.x * o, base.y + nrm.y * o)
                if first { outline.move(to: p); first = false } else { outline.addLine(to: p) }
            }
        }
        outline.closeSubpath()
        G.addPath(outline)
        G.setFillColor(c(0.95, 0.64, 0.17, P("QA", 0.90)).cgColor); G.fillPath()
        G.saveGState(); G.addPath(outline); G.clip()
        G.setBlendMode(.sourceAtop)
        // pigment pooling: the wash settled toward the bottom while drying (lower ~40%, deepest at the edge)
        let pool = CGGradient(colorsSpace: sRGB, colors: [c(0.78, 0.38, 0.04, P("POOL", 0.55)).cgColor,
                                                          c(0.84, 0.46, 0.08, 0.24).cgColor,
                                                          c(0.90, 0.55, 0.12, 0.0).cgColor] as CFArray,
                              locations: [0, 0.18, 0.42])!
        G.drawLinearGradient(pool, start: pt(0, qRect.minY), end: pt(0, qRect.maxY), options: [.drawsBeforeStartLocation])
        // a slightly darker, uneven tide line right at the bottom edge where the pool dried
        var tl = RNG(5)
        let tw = Wobble(&tl, base: 2.3)
        for i in 0..<60 {
            let f = CGFloat(i) / 59
            let x = qRect.minX + f * q, y = qRect.minY + 2.5 + 2.0 * tw.at(f)
            G.setFillColor(c(0.70, 0.32, 0.03, tl.r(0.05, 0.12)).cgColor)
            G.fillEllipse(in: CGRect(x: x - 4, y: y - 2.5, width: 8, height: 5))
        }
        // granulation and uneven density: lighter blooms (lifted pigment), darker flecks
        G.setBlendMode(.destinationOut)
        for _ in 0..<10 {
            let cx = gr.r(qRect.minX + 15, qRect.maxX - 15), cy = gr.r(qRect.minY + 45, qRect.maxY - 12), r0 = gr.r(14, 34)
            let g = CGGradient(colorsSpace: sRGB, colors: [c(0, 0, 0, gr.r(0.06, 0.13)).cgColor, c(0, 0, 0, 0).cgColor] as CFArray, locations: [0, 1])!
            G.drawRadialGradient(g, startCenter: pt(cx, cy), startRadius: 0, endCenter: pt(cx, cy), endRadius: r0, options: [])
        }
        G.setBlendMode(.sourceAtop)
        for _ in 0..<700 {
            let x = gr.r(qRect.minX, qRect.maxX), y = gr.r(qRect.minY, qRect.maxY), r = gr.r(0.7, 1.9)
            let lower = 1 - (y - qRect.minY) / q          // more grains where the pigment pooled
            G.setFillColor(c(0.72, 0.36, 0.04, gr.r(0.05, 0.16) * (0.5 + lower)).cgColor)
            G.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }
        G.restoreGState()
        let gImg = blur(G.makeImage()!, P("QSOFT", 1.2))
        pctx.saveGState(); pctx.setBlendMode(.multiply); pctx.draw(gImg, in: full); pctx.restoreGState()
    }

    // ---- Ink: the exact parametrisation, offset by a broad-nib width (nib along the axis => width depends
    // on |sin(dir - axis)|, which is invariant under the diagonal mirror). Drawn into its own layer.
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
        let e = min(1, (T - abs(t)) / 0.25)
        w *= 0.75 + 0.25 * e
        left.append(pt(p.x + nrm.x * w/2, p.y + nrm.y * w/2))
        right.append(pt(p.x - nrm.x * w/2, p.y - nrm.y * w/2))
    }
    let inkPath = CGMutablePath()
    inkPath.addLines(between: left); inkPath.addLines(between: right.reversed()); inkPath.closeSubpath()
    let I = layer()
    I.addPath(inkPath); I.setFillColor(ink.withAlphaComponent(inkAlpha).cgColor); I.fillPath(using: .winding)
    // dry-brush grain: specks lifted out, plus faint streaks running with the stroke
    var dr = RNG(77)
    I.setBlendMode(.destinationOut)
    for _ in 0..<26000 {
        let x = dr.r(100, 924), y = dr.r(100, 924), r = dr.r(0.6, 1.8)
        I.setFillColor(NSColor.black.withAlphaComponent(dr.r(0.06, 0.24)).cgColor)
        I.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
    }
    I.setLineCap(.round)
    for _ in 0..<Int(P("STREAKS", 220)) {
        let t0 = dr.r(-T + 0.05, T - 0.3), len = dr.r(0.04, 0.16)
        let side = dr.r(-0.42, 0.42) * lineW
        I.setLineWidth(dr.r(0.6, 1.4))
        I.setStrokeColor(NSColor.black.withAlphaComponent(dr.r(0.06, 0.16)).cgColor)
        for j in 0...8 {
            let t = t0 + len * CGFloat(j) / 8
            let p = curvePt(t), tg = curveTan(t), l = max(hypot(tg.x, tg.y), 1e-6)
            let q2 = pt(p.x - tg.y / l * side, p.y + tg.x / l * side)
            if j == 0 { I.move(to: q2) } else { I.addLine(to: q2) }
        }
        I.strokePath()
    }
    I.setBlendMode(.normal)
    let inkImg = I.makeImage()!
    // soak in: a feathered, warm bleed under every stroke, then the ink itself, both multiplied
    let inkCI = CIImage(cgImage: inkImg)
    let bleedMask = inkCI.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: P("BLEED", 2.6)]).cropped(to: full)
    let bleedCI = CIImage(color: CIColor(cgColor: bleedCol.cgColor)).cropped(to: full)
        .applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: bleedMask])
    let bleedImg = ci.createCGImage(bleedCI, from: full)!
    pctx.setBlendMode(.multiply)
    pctx.setAlpha(P("BLEEDA", 0.55)); pctx.draw(bleedImg, in: full)
    pctx.setAlpha(1); pctx.draw(inkImg, in: full)
    pctx.setBlendMode(.normal)

    // a few paper fibres sit over the ink (it's in the sheet, not on it)
    for _ in 0..<160 {
        let x = grng.r(100, 924), y = grng.r(100, 924)
        let ang = grng.r(0, 2 * .pi), l = grng.r(5, 14)
        pctx.setStrokeColor(c(1, 0.99, 0.95, grng.r(0.10, 0.28)).cgColor)
        pctx.setLineWidth(grng.r(0.5, 0.9))
        pctx.move(to: pt(x, y)); pctx.addLine(to: pt(x + l * cos(ang), y + l * sin(ang))); pctx.strokePath()
    }

    // ---- Edges: age-toning band, uneven, then the lifted corner.
    pctx.saveGState()
    pctx.translateBy(x: off, y: 0)
    pctx.addPath(tileCG); pctx.setLineWidth(14); pctx.setStrokeColor(NSColor.black.cgColor)
    pctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 26, color: edgeCol.withAlphaComponent(0.42).cgColor)
    pctx.strokePath()
    pctx.restoreGState()
    pctx.saveGState()
    pctx.setBlendMode(.multiply); pctx.setAlpha(0.25)
    pctx.addPath(tileCG); pctx.setLineWidth(70); pctx.replacePathWithStrokedPath(); pctx.clip()
    pctx.draw(noiseImage(blur: 9, contrast: 12, seedShift: 503), in: full)
    pctx.restoreGState()
    do {
        let tip = pt(512 + uC.x * curlTip, 512 + uC.y * curlTip)
        let C = pt(tip.x + uC.x * 150, tip.y + uC.y * 150)
        let r0: CGFloat = 150, r1: CGFloat = 150 + (curlTip - curlStart)
        NSGradient(colors: [c(0.40, 0.28, 0.14, 0.24), c(1, 0.98, 0.93, 0.06), c(1, 0.98, 0.93, 0.20),
                            c(0.38, 0.27, 0.13, 0.20), c(0.35, 0.25, 0.12, 0.0)],
                   atLocations: [0, 0.22, 0.48, 0.74, 1], colorSpace: .sRGB)!
            .draw(fromCenter: C, radius: r0, toCenter: C, radius: r1, options: [])
    }
    pctx.restoreGState()   // end tile clip
    pctx.saveGState()
    pctx.addPath(tileCG); pctx.setLineWidth(2.4); pctx.setStrokeColor(edgeCol.withAlphaComponent(0.55).cgColor); pctx.strokePath()
    pctx.restoreGState()

    NSGraphicsContext.current = nil
    save(rep)
    exit(0)
}

// =====================================================================================
// GLASS (default)
// =====================================================================================
func drawCurve(_ ctx: CGContext, glow: Bool, body: Bool = true, width: CGFloat = lineW) {
    if glow {
        ctx.saveGState()
        ctx.translateBy(x: off, y: 0)
        ctx.addPath(curve); ctx.setLineWidth(width); ctx.setLineJoin(.round)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: P("GLOW", 46), color: c(0.45, 0.70, 1.0, 0.85).cgColor)
        ctx.strokePath()
        ctx.restoreGState()
    }
    if !body { return }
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
if let li = lvlImg { ctx.draw(li, in: full) }
ctx.restoreGState()
// What the lens sees: the tile, the level sets and the curve's glow, but NOT the stroke body (the
// crossing is redrawn thin inside the glass; a magnified full-width stroke is what read as a "+").
NSGraphicsContext.current = nil
let lensBase = rep.cgImage!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext
ctx.saveGState(); tile.addClip()
drawCurve(ctx, glow: true)
ctx.restoreGState()
NSGraphicsContext.current = nil

let lrep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: lrep)
do {
    let lc = NSGraphicsContext.current!.cgContext
    lc.draw(lensBase, in: full)
    lc.saveGState(); tile.addClip(); lc.setAlpha(P("LENSGLOW", 0.6)); drawCurve(lc, glow: true, body: false); lc.restoreGState()
}
NSGraphicsContext.current = nil
let sceneBlur = blur(lrep.cgImage!, P("SCENEBLUR", 5))

// The crossing seen through the glass: the same blue-white as the curve, thinner and dimmer.
let mag = P("MAG", 1.25)
let thruCol = c(0.85, 0.92, 1.0), thruEdge = c(0.56, 0.75, 1.0)
let thruW = lineW * P("THRUW", 0.24)          // x MAG = 0.30 of the outside stroke as seen
let crossL = layer()
crossL.addPath(curve); crossL.setLineWidth(thruW); crossL.setLineJoin(.round)
crossL.setStrokeColor(thruEdge.cgColor); crossL.strokePath()
// same anatomy as the outside stroke: blue body, blue-white core (a flat blue-white line composited at 0.7
// over amber averages out to a warm grey, so the body is kept a little bluer to survive the glass)
crossL.addPath(curve); crossL.setLineWidth(thruW * P("THRUCORE", 0.5)); crossL.setStrokeColor(thruCol.cgColor); crossL.strokePath()
let crossImg = blur(crossL.makeImage()!, P("THRUBLUR", 0.6))
let haloL = layer()
haloL.addPath(curve); haloL.setLineWidth(thruW * 2.2); haloL.setLineJoin(.round)
haloL.setStrokeColor(c(0.55, 0.75, 1.0).cgColor); haloL.strokePath()
let haloImg = blur(haloL.makeImage()!, P("HALOBLUR", 7))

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

// ---------------- The ∎: translucent amber glass on the node ----------------
ctx.saveGState()
tile.addClip()
let qc = node
let QA = P("QA", 0.72)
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
func magnified(_ img: CGImage, _ m: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: qc.x, y: qc.y); ctx.scaleBy(x: m, y: m); ctx.translateBy(x: -qc.x, y: -qc.y)
    ctx.draw(img, in: full)
    ctx.restoreGState()
}
// 1. what's behind (minus the stroke body), refracted and frosted
magnified(sceneBlur, mag)
// 2. amber tint
NSGradient(colors: [c(1.0, 0.76, 0.32, QA), c(0.98, 0.58, 0.14, QA), c(0.84, 0.42, 0.05, min(1, QA + 0.06))],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: qRect, angle: -90)
// light gathered inside the glass: a warm glow from the centre, so the corners stay amber, not brown
ctx.saveGState(); ctx.setBlendMode(.screen)
NSGradient(colors: [c(1.0, 0.78, 0.36, P("GATHER", 0.45)), c(1.0, 0.62, 0.18, P("GATHER", 0.45) * 0.45)])!
    .draw(fromCenter: qc, radius: 0, toCenter: qc, radius: q * 0.72, options: [.drawsAfterEndingLocation])
ctx.restoreGState()
ctx.saveGState(); ctx.setBlendMode(.multiply)
c(1.0, 0.80, 0.50, P("MUL", 0.30)).setFill(); ctx.fill(qRect)
ctx.restoreGState()
// 3. the crossing, seen through the glass: a weak additive halo, then the thin blue-white line itself
ctx.saveGState(); ctx.setBlendMode(.plusLighter); ctx.setAlpha(P("THRUHALO", 0.20))
magnified(haloImg, mag)
ctx.restoreGState()
ctx.saveGState(); ctx.setAlpha(P("THRU", 0.70))
magnified(crossImg, mag)
ctx.restoreGState()
// 4. sheen, inner edges, rim
NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0.04), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 0.38, 0.6], colorSpace: .sRGB)!.draw(in: qRect, angle: -45)
func innerShadow(_ o: CGSize, _ b: CGFloat, _ col: NSColor) {
    ctx.saveGState()
    let ring = CGMutablePath(); ring.addRect(qRect.insetBy(dx: -80, dy: -80)); ring.addPath(body)
    ctx.setShadow(offset: o, blur: b, color: col.cgColor)
    ctx.addPath(ring); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}
innerShadow(CGSize(width: 0, height: -7), 14, c(1.0, 0.92, 0.62, 0.70))     // lit top inner edge
innerShadow(CGSize(width: 0, height: 9), 16, c(0.55, 0.28, 0.02, 0.60))     // amber-dark lower inner edge
innerShadow(.zero, 10, c(1.0, 0.62, 0.15, 0.85))                             // saturated amber edge (survives at 16px)
ctx.addPath(body); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.85), NSColor.white.withAlphaComponent(0.22), c(1.0, 0.75, 0.35, 0.55)],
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
