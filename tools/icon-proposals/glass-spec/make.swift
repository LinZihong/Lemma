// Icon proposal "glass-spec": a Liquid Glass comment card carrying an original,
// hand-drawn-feel "treasure map" of an arithmetic surface over Spec Z (inspired by the classic
// algebraic-geometry sketches, not a reproduction of any published figure):
//   - a base line with closed points (read them as primes 2, 5, 17) and one hollow generic point,
//   - vertical fibres over those primes plus a dashed generic fibre,
//   - a double cover (like V(x^2+1)) ramified over 2 -- it touches that fibre tangentially --
//     and split over 5 and 17 (two points on each of those fibres),
//   - a section (like V(x-4)) sweeping down across every fibre; it meets the double cover
//     exactly on the third fibre (4^2+1 = 17), and nowhere over 2 or 5,
//   - closed points as amber dots at the curve/fibre intersections.
// Usage: swift make.swift <fontsDir> <out.png>
import AppKit
import CoreText
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png>\n", stderr); exit(2) }
// Fonts are not needed for this design (no typeset glyphs); the argument is kept for a uniform CLI.
let fontsDir = URL(fileURLWithPath: a[1])
if let urls = try? FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "otf" }) {
    CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
}

let S: CGFloat = 1024
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                     bytesPerRow: 0, bitsPerPixel: 0)!
}
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }
func radial(_ c: NSPoint, _ r: CGFloat, _ col: NSColor) {
    NSGradient(colors: [col, col.withAlphaComponent(0)])!.draw(fromCenter: c, radius: 0, toCenter: c, radius: r, options: [])
}

let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)

// ---------- Layer 1: the tile (the scene the glass refracts) ----------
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
radial(NSPoint(x: 330, y: 900), 560, NSColor.white.withAlphaComponent(0.22))
// Coloured light pools behind the card: the glass picks these up as tint.
radial(NSPoint(x: 250, y: 760), 330, rgb(0.45, 0.95, 1.0, 0.55))
radial(NSPoint(x: 800, y: 300), 360, rgb(0.85, 0.40, 0.95, 0.45))
ctx.restoreGState()

NSGraphicsContext.current = nil
let scene = rep.cgImage!

// ---------- Blur the scene for the glass ----------
let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let sceneCI = CIImage(cgImage: scene)
let blurred = sceneCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 30]).cropped(to: sceneCI.extent)
let blurCG = ci.createCGImage(blurred, from: sceneCI.extent)!

// ---------- Layer 2: the glass card ----------
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext
tile.addClip()

let card = NSRect(x: 168, y: 234, width: 688, height: 578)
let cr: CGFloat = 120
func cardPath() -> CGPath {
    let body = CGPath(roundedRect: card, cornerWidth: cr, cornerHeight: cr, transform: nil)
    let tail = CGMutablePath()
    tail.move(to: CGPoint(x: card.minX + 60, y: card.minY + 140))
    tail.addCurve(to: CGPoint(x: card.minX + 22, y: card.minY - 70),
                  control1: CGPoint(x: card.minX + 74, y: card.minY + 20),
                  control2: CGPoint(x: card.minX + 60, y: card.minY - 34))
    tail.addCurve(to: CGPoint(x: card.minX + 260, y: card.minY + 30),
                  control1: CGPoint(x: card.minX + 110, y: card.minY - 44),
                  control2: CGPoint(x: card.minX + 186, y: card.minY - 10))
    tail.closeSubpath()
    return body.union(tail)
}
let cardCG = cardPath()
let cardNS = NSBezierPath(cgPath: cardCG)

// Drop shadow under the glass.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 44, color: rgb(0.03, 0.05, 0.25, 0.50).cgColor)
rgb(0.3, 0.4, 0.8, 1).setFill()
cardNS.fill()
ctx.restoreGState()

// Refracted, blurred scene (slightly magnified about the card centre).
ctx.saveGState()
cardNS.addClip()
let cc = CGPoint(x: card.midX, y: card.midY)
let mag: CGFloat = 1.10
ctx.translateBy(x: cc.x, y: cc.y); ctx.scaleBy(x: mag, y: mag); ctx.translateBy(x: -cc.x, y: -cc.y)
ctx.draw(blurCG, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()

ctx.saveGState()
cardNS.addClip()
// Indigo smoked glass: dark enough for luminous strokes, thin enough to show the light behind.
NSGradient(colors: [rgb(0.10, 0.15, 0.45, 0.48), rgb(0.06, 0.07, 0.28, 0.82)],
           atLocations: [0, 1], colorSpace: .sRGB)!.draw(in: card.insetBy(dx: -10, dy: -90), angle: -90)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.14), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 1], colorSpace: .sRGB)!
    .draw(in: NSRect(x: card.minX, y: card.midY, width: card.width, height: card.height/2), angle: -90)
radial(NSPoint(x: card.minX + 150, y: card.maxY - 40), 240, NSColor.white.withAlphaComponent(0.16))
// Edge lensing: a soft bright band just inside the outline (shadow-only, no crisp contour).
let off: CGFloat = 4000
ctx.saveGState()
ctx.translateBy(x: off, y: 0)
ctx.addPath(cardCG)
ctx.setLineWidth(22)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 28, color: NSColor.white.withAlphaComponent(0.58).cgColor)
ctx.strokePath()
ctx.restoreGState()
ctx.restoreGState()

// Rim: bright on top, faint at the bottom.
ctx.saveGState()
ctx.addPath(cardCG)
ctx.setLineWidth(7)
ctx.replacePathWithStrokedPath()
ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.25), NSColor.white.withAlphaComponent(0.6)],
           atLocations: [0, 0.6, 1], colorSpace: .sRGB)!
    .draw(in: NSRect(x: card.minX - 40, y: card.minY - 90, width: card.width + 80, height: card.height + 130), angle: -90)
ctx.restoreGState()

// ---------- The arithmetic surface ----------
// Deterministic low-frequency wobble so the strokes feel hand drawn.
struct LCG { var s: UInt64; mutating func next() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((s >> 33) % 100000) / 100000 } }
var rng = LCG(s: 0x5EC2)
func wobble(_ pts: [CGPoint], amp: CGFloat) -> [CGPoint] {
    let p1 = rng.next() * 6.28, p2 = rng.next() * 6.28, f1 = 1.3 + rng.next(), f2 = 3.1 + rng.next() * 1.5
    let n = pts.count
    return pts.enumerated().map { (i, p) in
        let t = CGFloat(i) / CGFloat(max(n - 1, 1))
        let q0 = pts[max(i - 1, 0)], q1 = pts[min(i + 1, n - 1)]
        var nx = -(q1.y - q0.y), ny = q1.x - q0.x
        let l = max(hypot(nx, ny), 0.001); nx /= l; ny /= l
        let d = amp * (0.7 * sin(t * f1 * 6.28 + p1) + 0.3 * sin(t * f2 * 6.28 + p2))
        return CGPoint(x: p.x + nx * d, y: p.y + ny * d)
    }
}
func poly(_ pts: [CGPoint]) -> CGPath { let p = CGMutablePath(); p.addLines(between: pts); return p }
// Catmull-Rom through control points, densely sampled.
func spline(_ c: [CGPoint], steps: Int = 40) -> [CGPoint] {
    var out: [CGPoint] = []
    for i in 0..<(c.count - 1) {
        let p0 = c[max(i - 1, 0)], p1 = c[i], p2 = c[i + 1], p3 = c[min(i + 2, c.count - 1)]
        for s in 0..<steps {
            let t = CGFloat(s) / CGFloat(steps), t2 = t*t, t3 = t2*t
            func f(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                0.5 * (2*b + (-a + c)*t + (2*a - 5*b + 4*c - d)*t2 + (-a + 3*b - 3*c + d)*t3)
            }
            out.append(CGPoint(x: f(p0.x, p1.x, p2.x, p3.x), y: f(p0.y, p1.y, p2.y, p3.y)))
        }
    }
    out.append(c.last!)
    return out
}

let x0: CGFloat = 276, dx: CGFloat = 158
let fibreX: [CGFloat] = [x0, x0 + dx, x0 + 2*dx]        // primes
let genX: CGFloat = x0 + 3*dx                             // generic fibre
let baseY: CGFloat = 306
let fibBot: CGFloat = baseY + 44, fibTop: CGFloat = card.maxY - 58

// Double cover ramified over the first prime: x = x0 + k t^2, y = yc + h t.
let k: CGFloat = 535, yc: CGFloat = 510, h: CGFloat = 146
let dblPts = stride(from: -1.0, through: 1.0, by: 0.005).map { t -> CGPoint in
    let t = CGFloat(t); return CGPoint(x: x0 + k * t * t, y: yc + h * t)
}
let upper5 = yc + h * sqrt((fibreX[2] - x0) / k)
// Section: sweeps down across every fibre, crossing the double cover on the third fibre.
let secPts = spline([CGPoint(x: 226, y: 742), CGPoint(x: x0, y: 731), CGPoint(x: fibreX[1], y: 690),
                     CGPoint(x: fibreX[2], y: upper5), CGPoint(x: genX, y: 538), CGPoint(x: 810, y: 516)])

let fibreCol = rgb(0.70, 0.80, 1.0, 0.50), baseCol = rgb(0.85, 0.90, 1.0, 0.85)
let curveA = rgb(0.78, 0.94, 1.0), curveB = rgb(0.99, 0.99, 1.0), glowCol = rgb(0.45, 0.75, 1.0, 0.9)
let amber = rgb(1.0, 0.76, 0.30)

// Glow is rendered into its own layer and Gaussian-blurred (CG shadows on long strokes band).
let glowRep = newRep()
let glowCtx = NSGraphicsContext(bitmapImageRep: glowRep)!.cgContext
func stroke(_ path: CGPath, _ col: NSColor, _ w: CGFloat, glow: CGFloat = 0, dash: [CGFloat] = []) {
    for (g, width, color) in [(glowCtx, w + glow, glowCol.withAlphaComponent(glowCol.alphaComponent * min(glow / 26, 1))), (ctx, w, col)] {
        if g === glowCtx && glow == 0 { continue }
        g.saveGState()
        g.setLineCap(.round); g.setLineJoin(.round)
        if !dash.isEmpty { g.setLineDash(phase: 0, lengths: dash) }
        g.addPath(path); g.setLineWidth(width); g.setStrokeColor(color.cgColor); g.strokePath()
        g.restoreGState()
    }
}
// Same, but the stroke fades out horizontally: fade = [x where fully clear, x where fully opaque, ...]
func strokeFaded(_ path: CGPath, _ col: NSColor, _ w: CGFloat, glow: CGFloat, fade: [CGFloat]) {
    let gcol = glowCol.withAlphaComponent(glowCol.alphaComponent * min(glow / 26, 1))
    for (g, width, color) in [(glowCtx, w + glow, gcol), (ctx, w, col)] {
        g.saveGState()
        g.setLineCap(.round); g.setLineJoin(.round)
        g.addPath(path); g.setLineWidth(width); g.replacePathWithStrokedPath(); g.clip()
        let cs = [0, 1, 1, 0].map { color.withAlphaComponent(color.alphaComponent * $0).cgColor }
        let lo = fade[0], l1 = fade[1], r1 = fade[2], hi = fade[3]
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cs as CFArray,
                              locations: [0, (l1 - lo) / (hi - lo), (r1 - lo) / (hi - lo), 1])!
        g.drawLinearGradient(grad, start: CGPoint(x: lo, y: 0), end: CGPoint(x: hi, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }
}
func compositeGlow(radius: CGFloat) {
    let gi = CIImage(cgImage: glowRep.cgImage!)
    let b = gi.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius]).cropped(to: gi.extent)
    ctx.draw(ci.createCGImage(b, from: gi.extent)!, in: CGRect(x: 0, y: 0, width: S, height: S))
}
func amberDot(_ p: CGPoint, _ r: CGFloat) {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 24, color: rgb(1.0, 0.62, 0.15, 0.95).cgColor)
    ctx.setFillColor(amber.cgColor)
    ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2*r, height: 2*r))
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.setFillColor(rgb(1, 0.97, 0.85, 0.9).cgColor)
    ctx.fillEllipse(in: CGRect(x: p.x - r*0.55, y: p.y + r*0.05, width: r*0.6, height: r*0.5))
    ctx.restoreGState()
}
func iceDot(_ p: CGPoint, _ r: CGFloat, hollow: Bool = false) {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 14, color: glowCol.cgColor)
    let rc = CGRect(x: p.x - r, y: p.y - r, width: 2*r, height: 2*r)
    if hollow { ctx.setStrokeColor(baseCol.cgColor); ctx.setLineWidth(8); ctx.strokeEllipse(in: rc) }
    else { ctx.setFillColor(rgb(0.92, 0.96, 1.0).cgColor); ctx.fillEllipse(in: rc) }
    ctx.restoreGState()
}

ctx.saveGState()
ctx.addPath(cardCG); ctx.clip()
// Glow pass first (strokes record into glowCtx too); main strokes are drawn into a separate layer.
let lineRep = newRep()
let mainCtx = ctx
ctx = NSGraphicsContext(bitmapImageRep: lineRep)!.cgContext
// base line: Spec Z
let basePts = wobble(stride(from: card.minX + 50, through: card.maxX - 46, by: 8).map { CGPoint(x: $0, y: baseY) }, amp: 3)
strokeFaded(poly(basePts), baseCol, 15, glow: 10, fade: [card.minX + 62, card.minX + 130, card.maxX - 130, card.maxX - 58])
// fibres
for x in fibreX {
    let pts = wobble(stride(from: fibBot, through: fibTop, by: 8).map { CGPoint(x: x, y: $0) }, amp: 2.5)
    stroke(poly(pts), fibreCol, 12, glow: 6)
}
let genPts = stride(from: fibBot, through: fibTop, by: 8).map { CGPoint(x: genX, y: $0) }
stroke(poly(genPts), fibreCol.withAlphaComponent(0.40), 12, glow: 6, dash: [40, 36])
// curves
let dblW = wobble(dblPts, amp: 4), secW = wobble(secPts, amp: 3)
strokeFaded(poly(dblW), curveB, 26, glow: 26, fade: [0, 1, genX + 10, card.maxX - 34])
strokeFaded(poly(secW), curveA, 20, glow: 20, fade: [card.minX + 46, x0 - 10, genX + 10, card.maxX - 34])
ctx = mainCtx
compositeGlow(radius: 12)
ctx.draw(lineRep.cgImage!, in: CGRect(x: 0, y: 0, width: S, height: S))

func crossings(_ pts: [CGPoint], _ x: CGFloat) -> [CGPoint] {
    var out: [CGPoint] = []
    for i in 0..<(pts.count - 1) {
        let p = pts[i], q = pts[i + 1]
        if (p.x - x) * (q.x - x) <= 0 && p.x != q.x {
            let t = (x - p.x) / (q.x - p.x)
            out.append(CGPoint(x: x, y: p.y + t * (q.y - p.y)))
        }
    }
    return out
}
// closed points on the prime fibres (merged where the two curves meet)
var pts: [CGPoint] = []
func add(_ c: CGPoint) {
    if let i = pts.firstIndex(where: { hypot($0.x - c.x, $0.y - c.y) < 34 }) {
        pts[i] = CGPoint(x: (pts[i].x + c.x)/2, y: (pts[i].y + c.y)/2)
    } else { pts.append(c) }
}
for (i, x) in fibreX.enumerated() {
    crossings(secW, x).forEach(add)
    if i == 0 { let v = dblW.min(by: { $0.x < $1.x })!; add(CGPoint(x: x, y: v.y)) }   // the ramification point
    else { crossings(dblW, x).forEach(add) }
}
pts.forEach { amberDot($0, 23) }
// points of Spec Z
for x in fibreX { iceDot(CGPoint(x: x, y: baseY), 16) }
iceDot(CGPoint(x: genX, y: baseY), 16, hollow: true)
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
