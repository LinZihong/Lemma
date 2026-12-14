// Icon proposal "glass-qed": the Halmos end-of-proof mark (∎) as a thick slab of amber
// Liquid Glass, resting on the baseline of the last line of a typeset proof. The text under it
// is refracted through it: magnified (with a slight pincushion, so straight lines bow) in the
// face, squeezed and bent in the bevel, deepening to orange where the light crosses more glass.
// The page is a real computation: Serre duality + Riemann–Roch give h¹(C, T_C) = 3g − 3, the
// dimension of the moduli space of curves of genus g > 1; the glass magnifies "= 3g − 3."
// Usage: swift make.swift <fontsDir> <out.png>
import AppKit
import CoreText

let args = CommandLine.arguments
guard args.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png>\n", stderr); exit(2) }
let fontsDir = URL(fileURLWithPath: args[1])
let fontURLs = try! FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension.lowercased() == "otf" }
CTFontManagerRegisterFontURLs(fontURLs as CFArray, .process, true, nil)

let S = 1024
let SF = CGFloat(S)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx_main = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let ctx = ctx_main
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }

// ------------------------------------------------------------------ typesetting
func runPath(_ s: String, _ font: String, _ size: CGFloat) -> (CGPath, CGFloat) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    precondition((CTFontCopyPostScriptName(f) as String) == font, "font \(font) missing")
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let rf = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        precondition((CTFontCopyPostScriptName(rf) as String) == font, "glyph fallback in \"\(s)\"")
        let n = CTRunGetGlyphCount(run)
        var gl = [CGGlyph](repeating: 0, count: n), pos = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(location: 0, length: n), &gl)
        CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
        for i in 0..<n {
            if let gp = CTFontCreatePathForGlyph(rf, gl[i], nil) {
                path.addPath(gp, transform: CGAffineTransform(translationX: pos[i].x, y: pos[i].y))
            }
        }
    }
    return (path, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
}
// A run: text, style (r = roman, i = math italic), relative size, baseline shift (in em).
typealias Run = (String, Character, CGFloat, CGFloat)
func typeset(_ runs: [Run], size: CGFloat) -> (CGPath, CGFloat) {
    let out = CGMutablePath()
    var x: CGFloat = 0
    for (t, st, rel, sh) in runs {
        let (p, w) = runPath(t, st == "i" ? "LMRoman10-Italic" : st == "b" ? "LMRoman10-Bold" : "LMRoman10-Regular", size * rel)
        out.addPath(p, transform: CGAffineTransform(translationX: x, y: sh * size))
        x += w
    }
    return (out, x)
}
let sup: CGFloat = 0.36, sub: CGFloat = -0.17, small: CGFloat = 0.70
// Serre duality + Riemann–Roch: the tangent space to M_g at [C] has dimension 3g − 3.
let stmt0: [Run] = [("Proposition 3.4", "b", 1, 0), (" (", "r", 1, 0), ("g", "i", 1, 0), (" > 1).", "r", 1, 0)]
let stmt1: [Run] = [("h", "i", 1, 0), ("1", "r", small, sup), ("(", "r", 1, 0), ("C", "i", 1, 0), (", ", "r", 1, 0), ("T", "i", 1, 0),
                    ("C", "i", small, sub), (") = 3", "r", 1, 0), ("g", "i", 1, 0), (" − 3.", "r", 1, 0)]
let line1: [Run] = [("H", "i", 1, 0), ("1", "r", small, sup), ("(", "r", 1, 0), ("C", "i", 1, 0), (", ", "r", 1, 0),
                    ("T", "i", 1, 0), ("C", "i", small, sub), (") = ", "r", 1, 0), ("H", "i", 1, 0), ("0", "r", small, sup), ("(", "r", 1, 0), ("C", "i", 1, 0),
                    (", 2", "r", 1, 0), ("K", "i", 1, 0), ("C", "i", small, sub), (")", "r", 1, 0), ("*", "r", small, sup)]
let line2a: [Run] = [("h", "i", 1, 0), ("0", "r", small, sup), ("(2", "r", 1, 0), ("K", "i", 1, 0), ("C", "i", small, sub), (") ", "r", 1, 0)]
let line2b: [Run] = [("= 4", "r", 1, 0), ("g", "i", 1, 0), (" − 4 + 1 − ", "r", 1, 0), ("g", "i", 1, 0)]
let line3a: [Run] = [("= ", "r", 1, 0)]
let line3b: [Run] = [("3", "r", 1, 0), ("g", "i", 1, 0), (" − 3", "r", 1, 0)]
let line3c: [Run] = [(".", "r", 1, 0)]

// ------------------------------------------------------------------ geometry
let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

let pageW: CGFloat = 560, pageH: CGFloat = 572
let pageCenter = CGPoint(x: 458, y: 526)
let tilt: CGFloat = 4 * .pi / 180
let pageT = CGAffineTransform(translationX: pageCenter.x, y: pageCenter.y).rotated(by: tilt)
let pageInv = pageT.inverted()
let pageRect = CGRect(x: -pageW/2, y: -pageH/2, width: pageW, height: pageH)

let fontSize: CGFloat = 40
let leftM = pageRect.minX + 46
let lead: CGFloat = 68
let base3 = pageRect.minY + 104      // last line baseline
let base2 = base3 + lead, base1 = base2 + lead
let baseS1 = base1 + lead + 34, baseS0 = baseS1 + lead
let w2a = typeset(line2a, size: fontSize).1
let w3a = typeset(line3a, size: fontSize).1
let w3b = typeset(line3b, size: fontSize).1
let x3b = leftM + w2a + w3a                  // "3g − 3" begins here (the "=" aligns under the one above)

// The slab (page coordinates): sits on the last baseline, over the tail of the last line.
let q: CGFloat = 368
let slabR: CGFloat = 28
let slab = CGRect(x: x3b - 4, y: base3 - 8, width: q, height: q)
let slabPathPage = CGPath(roundedRect: slab, cornerWidth: slabR, cornerHeight: slabR, transform: nil)
var pt = pageT
let slabPath = slabPathPage.copy(using: &pt)!

// ------------------------------------------------------------------ scene
func drawScene(_ ctx: CGContext) {
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.32).cgColor)
ctx.addPath(tilePath); ctx.setFillColor(rgb(0.12, 0.20, 0.52).cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
NSGradient(colors: [rgb(0.20, 0.52, 0.92), rgb(0.16, 0.30, 0.74), rgb(0.17, 0.14, 0.48)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -62)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.20), NSColor.white.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 330, y: 930), radius: 0, toCenter: NSPoint(x: 330, y: 930), radius: 560, options: [])

// page
ctx.saveGState()
ctx.concatenate(pageT)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(0.03, 0.05, 0.25, 0.45).cgColor)
ctx.addPath(CGPath(roundedRect: pageRect, cornerWidth: 20, cornerHeight: 20, transform: nil))
ctx.setFillColor(rgb(0.995, 0.99, 0.975).cgColor); ctx.fillPath()
ctx.restoreGState()

// text
let ink = rgb(0.10, 0.12, 0.26).cgColor
func drawLine(_ runs: [Run], x: CGFloat, base: CGFloat) -> CGFloat {
    let (p, w) = typeset(runs, size: fontSize)
    ctx.saveGState(); ctx.translateBy(x: x, y: base); ctx.addPath(p); ctx.setFillColor(ink); ctx.fillPath(); ctx.restoreGState()
    return w
}
_ = drawLine(stmt0, x: leftM, base: baseS0)
_ = drawLine(stmt1, x: leftM, base: baseS1)
_ = drawLine(line1, x: leftM, base: base1)
_ = drawLine(line2a, x: leftM, base: base2)
_ = drawLine(line2b, x: leftM + w2a, base: base2)
_ = drawLine(line3a, x: leftM + w2a, base: base3)
_ = drawLine(line3b, x: x3b, base: base3)
_ = drawLine(line3c, x: x3b + w3b, base: base3)

ctx.restoreGState()   // page transform
ctx.restoreGState()   // tile clip
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx_main, flipped: false)
}
drawScene(ctx)
let S2 = S * 2
let hi = CGContext(data: nil, width: S2, height: S2, bitsPerComponent: 8, bytesPerRow: S2 * 4, space: cs,
                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
hi.scaleBy(x: 2, y: 2)
drawScene(hi)

// ------------------------------------------------------------------ refraction pass
let buf = ctx.data!.bindMemory(to: UInt8.self, capacity: S * S * 4)
let src = [UInt8](UnsafeBufferPointer(start: buf, count: S * S * 4))
let hiBuf = hi.data!.bindMemory(to: UInt8.self, capacity: S2 * S2 * 4)
let srcHi = [UInt8](UnsafeBufferPointer(start: hiBuf, count: S2 * S2 * 4))
// The slab's shadow and amber caustic: drawn after the snapshots so the glass never "sees" its own shadow.
func shadowOnly(_ path: CGPath, offset: CGSize, blur: CGFloat, color: NSColor) {
    let far: CGFloat = 4000
    ctx.saveGState()
    ctx.translateBy(x: far, y: 0)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor)
    ctx.setShadow(offset: CGSize(width: offset.width - far, height: offset.height), blur: blur, color: color.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
}
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
shadowOnly(slabPath, offset: CGSize(width: 6, height: -30), blur: 46, color: rgb(0.05, 0.04, 0.20, 0.42))
shadowOnly(slabPath, offset: CGSize(width: 2, height: -10), blur: 12, color: rgb(0.05, 0.04, 0.20, 0.30))
// caustic: light focused by the slab, a warm pool inside the shadow
var inner = CGAffineTransform(translationX: slab.midX, y: slab.midY).scaledBy(x: 0.55, y: 0.30).translatedBy(x: -slab.midX, y: -slab.midY)
let causticPage = slabPathPage.copy(using: &inner)!
var pt2 = pageT
let caustic = causticPage.copy(using: &pt2)!
ctx.addPath(CGPath(roundedRect: pageRect, cornerWidth: 20, cornerHeight: 20, transform: &pt2)); ctx.clip()
shadowOnly(caustic, offset: CGSize(width: 14, height: -q * 0.5 + 18), blur: 26, color: rgb(1.0, 0.66, 0.12, 0.38))
ctx.restoreGState()

@inline(__always) func fetch(_ x0_: CGFloat, _ y0_: CGFloat, _ ch: Int) -> CGFloat {
    // bilinear sample of channel ch at CG coords (origin bottom-left), from the 2x scene
    let x = x0_ * 2, y = y0_ * 2, N = CGFloat(S2)
    let fx = min(max(x - 0.5, 0), N - 1.001), fy = min(max(N - y - 0.5, 0), N - 1.001)
    let x0 = Int(fx), y0 = Int(fy), tx = fx - CGFloat(x0), ty = fy - CGFloat(y0)
    func p(_ xx: Int, _ yy: Int) -> CGFloat { CGFloat(srcHi[(yy * S2 + xx) * 4 + ch]) }
    return (p(x0, y0) * (1 - tx) + p(x0 + 1, y0) * tx) * (1 - ty) + (p(x0, y0 + 1) * (1 - tx) + p(x0 + 1, y0 + 1) * tx) * ty
}
func sdf(_ u: CGPoint) -> CGFloat {     // signed distance to the slab outline (page coords), <0 inside
    let hx = abs(u.x - slab.midX) - (q/2 - slabR), hy = abs(u.y - slab.midY) - (q/2 - slabR)
    return hypot(max(hx, 0), max(hy, 0)) + min(max(hx, hy), 0) - slabR
}
let mag: CGFloat = 1.9
let barrel: CGFloat = 0.13
let anchor = CGPoint(x: x3b + w3b / 2 - 10, y: base3 + 14)   // what the face is centred on
let rim: CGFloat = 40          // width of the bevel
let bend: CGFloat = 46         // how far the bevel reaches outward
// gradient map for the amber glass: luminance -> colour
func amber(_ l: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
    let stops: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(0, 0.17, 0.06, 0.01), (0.35, 0.52, 0.24, 0.03),
                                                          (0.70, 0.91, 0.56, 0.12), (1, 1.00, 0.80, 0.36)]
    for i in 1..<stops.count where l <= stops[i].0 {
        let a = stops[i-1], b = stops[i], t = (l - a.0) / (b.0 - a.0)
        return (a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t, a.3 + (b.3 - a.3) * t)
    }
    return (1, 0.88, 0.56)
}
let bb = slabPath.boundingBoxOfPath.insetBy(dx: -2, dy: -2)
for yi in Int(bb.minY)..<Int(bb.maxY) {
    for xi in Int(bb.minX)..<Int(bb.maxX) {
        let P = CGPoint(x: CGFloat(xi) + 0.5, y: CGFloat(yi) + 0.5)
        let u = P.applying(pageInv)
        let d = sdf(u)
        if d > 1 { continue }
        let cover = min(max(0.5 - d, 0), 1)
        let t = -d                                      // depth inside
        let e: CGFloat = 0.8
        let n = CGPoint(x: sdf(CGPoint(x: u.x + e, y: u.y)) - sdf(CGPoint(x: u.x - e, y: u.y)),
                        y: sdf(CGPoint(x: u.x, y: u.y + e)) - sdf(CGPoint(x: u.x, y: u.y - e)))
        let nl = max(hypot(n.x, n.y), 1e-4)
        let nn = CGPoint(x: n.x / nl, y: n.y / nl)
        let f = t < rim ? pow(1 - max(t, 0) / rim, 2.2) : 0
        var rgbOut: [CGFloat] = [0, 0, 0]
        for ch in 0..<3 {
            let disp = bend * f * (1 + 0.035 * CGFloat(ch - 1))      // slight dispersion
            // lens: stronger magnification toward the rim (pincushion), so straight lines bow
            let vx = (u.x - slab.midX) / (q / 2), vy = (u.y - slab.midY) / (q / 2)
            let lens = 1 - barrel * (vx * vx + vy * vy)
            let s = CGPoint(x: anchor.x + (u.x - slab.midX) / mag * lens + nn.x * disp,
                            y: anchor.y + (u.y - slab.midY) / mag * lens + nn.y * disp)
            rgbOut[ch] = fetch(s.applying(pageT).x, s.applying(pageT).y, ch) / 255
        }
        // Beer–Lambert amber: light crossing the bevel travels through more glass -> deeper colour
        let fw = t < rim * 1.6 ? pow(1 - max(t, 0) / (rim * 1.6), 1.5) : 0
        let pathLen = 1.0 + 1.6 * fw
        let alpha: [CGFloat] = [0.03, 0.32, 1.12]
        var o = (0..<3).map { rgbOut[$0] * exp(-alpha[$0] * pathLen) }
        // body: a touch deeper toward the bottom of the slab
        let vt = (slab.maxY - u.y) / q
        let body = 1.05 - 0.13 * vt
        // bevel lighting from the upper left
        let ndl = nn.x * -0.6 + nn.y * 0.8
        let spec = pow(f, 1.8) * pow(max(ndl, 0), 1.6) * 0.60
        let shade = pow(f, 1.4) * max(-ndl, 0) * 0.16
        for ch in 0..<3 { o[ch] = o[ch] * body * (1 - shade) + spec * (1 - o[ch] * body * 0.4) }
        let idx = ((S - 1 - yi) * S + xi) * 4
        for ch in 0..<3 {
            let old = CGFloat(src[idx + ch])
            buf[idx + ch] = UInt8(min(max(old * (1 - cover) + o[ch] * 255 * cover, 0), 255))
        }
        buf[idx + 3] = UInt8(min(CGFloat(src[idx + 3]) * (1 - cover) + 255 * cover, 255))
    }
}

// ------------------------------------------------------------------ glass finish
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
ctx.saveGState()
ctx.addPath(slabPath); ctx.clip()
// broad soft sheen from the upper-left corner
ctx.saveGState()
ctx.concatenate(pageT)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.26), NSColor.white.withAlphaComponent(0.07), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 0.35, 0.7], colorSpace: .sRGB)!.draw(in: slab, angle: -50)
// inner glow (light gathered at the lower edge) via even-odd ring shadow
func innerShadow(_ off: CGSize, _ blur: CGFloat, _ col: NSColor) {
    ctx.saveGState()
    let ring = CGMutablePath(); ring.addRect(slab.insetBy(dx: -120, dy: -120)); ring.addPath(slabPathPage)
    ctx.setShadow(offset: off, blur: blur, color: col.cgColor)
    ctx.addPath(ring); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}
innerShadow(CGSize(width: 0, height: 12), 22, rgb(1.0, 0.88, 0.52, 0.80))
innerShadow(CGSize(width: -10, height: 0), 20, rgb(0.62, 0.30, 0.02, 0.35))
// specular glint where the top-left corner catches the light
let gc = NSPoint(x: slab.minX + 62, y: slab.maxY - 40)
ctx.saveGState()
ctx.translateBy(x: gc.x, y: gc.y); ctx.rotate(by: -0.32); ctx.scaleBy(x: 1.9, y: 0.55)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.42), NSColor.white.withAlphaComponent(0.0)])!
    .draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: 70, options: [])
ctx.restoreGState()
ctx.restoreGState()
// shadow-only bright band just inside the outline (device space, so the offset is exact)
ctx.saveGState()
let far: CGFloat = 4000
ctx.translateBy(x: far, y: 0)
ctx.addPath(slabPath); ctx.setLineWidth(14); ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setShadow(offset: CGSize(width: -far, height: 0), blur: 14, color: rgb(1, 0.96, 0.84, 0.50).cgColor)
ctx.strokePath()
ctx.restoreGState()
ctx.restoreGState()

// rim: specular on the upper-left, warm on the lower-right
ctx.saveGState()
ctx.addPath(slabPath); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
ctx.concatenate(pageT)
NSGradient(colors: [NSColor.white.withAlphaComponent(1.0), NSColor.white.withAlphaComponent(0.30), rgb(1.0, 0.82, 0.45, 0.85)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: slab.insetBy(dx: -10, dy: -10), angle: -45)
ctx.restoreGState()
ctx.restoreGState()

// tile glass rim
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
ctx.addPath(CGPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0.06), NSColor.white.withAlphaComponent(0.18)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
ctx.restoreGState()

NSGraphicsContext.current = nil
let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
