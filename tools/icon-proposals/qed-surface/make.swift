// Icon proposal "qed-surface": the nodal cubic y^2 = x^3 + x^2 drawn as a luminous line on
// midnight navy, with an amber-glass end-of-proof square (∎) set exactly on its node.
// Faint neighbouring level sets f = c hint at the saddle surface z = y^2 - x^3 - x^2.
// Usage: swift make.swift <fontsDir> <out.png>
// (No glyphs are drawn; fontsDir is accepted for a uniform interface.)
import AppKit
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png>\n", stderr); exit(2) }
let env = ProcessInfo.processInfo.environment
func P(_ k: String, _ d: CGFloat) -> CGFloat { env[k].flatMap { Double($0) }.map { CGFloat($0) } ?? d }

let S: CGFloat = 1024
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                     bytesPerRow: 0, bitsPerPixel: 0)!
}
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// ---------------- Parameters ----------------
let rotDeg = P("ROT", -35)          // rotation of the curve's axis (loop points along -axis)
let node = CGPoint(x: P("NX", 640), y: P("NY", 405))
let k = P("K", 440)                  // pixels per unit
let q = P("Q", 220)                  // ∎ side
let qOff = CGPoint(x: P("QDX", 0), y: P("QDY", 0))
let lineW = P("LW", 42)
let blurR = P("BLUR", 9)

let th = rotDeg * .pi / 180
let asp = P("ASP", 1.0)            // vertical squash: y^2 = asp^2 x^2 (x+1), still a nodal cubic
func toPx(_ u: CGFloat, _ v0: CGFloat) -> CGPoint {
    let v = v0 * asp
    return CGPoint(x: node.x + k * (u * cos(th) - v * sin(th)), y: node.y + k * (u * sin(th) + v * cos(th)))
}
func toMath(_ p: CGPoint) -> (CGFloat, CGFloat) {
    let dx = (p.x - node.x) / k, dy = (p.y - node.y) / k
    return (dx * cos(th) + dy * sin(th), (-dx * sin(th) + dy * cos(th)) / asp)
}

let off: CGFloat = 4000
let loopTip = toPx(-1, 0)
// The nodal cubic, parametrised x = t^2 - 1, y = t(t^2 - 1); node at t = ±1.
let curve = CGMutablePath()
let T: CGFloat = 2.4, N = 2400
for i in 0...N {
    let t = -T + 2*T*CGFloat(i)/CGFloat(N)
    let p = toPx(t*t - 1, t*(t*t - 1))
    if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
}
func drawCurve(_ ctx: CGContext, glow: Bool) {
// glow (shadow only)
    if glow {
    ctx.saveGState()
    ctx.translateBy(x: off, y: 0)
    ctx.addPath(curve); ctx.setLineWidth(lineW); ctx.setLineJoin(.round)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: P("GLOW", 46), color: c(0.45, 0.70, 1.0, 0.85).cgColor)
    ctx.strokePath()
    ctx.restoreGState()
    }
    // body stroke: cool blue tube, brighter toward the loop
    ctx.saveGState()
    ctx.addPath(curve); ctx.setLineWidth(lineW); ctx.setLineJoin(.round); ctx.replacePathWithStrokedPath(); ctx.clip()
        NSGradient(colors: [c(0.80, 0.90, 1.0), c(0.58, 0.78, 1.0), c(0.42, 0.66, 1.0)], atLocations: [0, 0.5, 1], colorSpace: .sRGB)!
        .draw(fromCenter: loopTip, radius: 0, toCenter: loopTip, radius: k * 2.2, options: [.drawsAfterEndingLocation])
    ctx.restoreGState()
    // hot core: a narrower white filament, softened by drawing it as a shadow only
    let coreW = lineW * P("CORE", 0.42)
    ctx.saveGState()
    ctx.addPath(curve); ctx.setLineWidth(lineW); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.translateBy(x: off, y: 0)
    ctx.addPath(curve); ctx.setLineWidth(coreW); ctx.setLineJoin(.round); ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: coreW * 0.6, color: c(1, 1, 1, 0.95).cgColor)
    ctx.strokePath()
    ctx.restoreGState()
    }

let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)

// ---------------- Scene: tile, level sets, curve ----------------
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
NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0.0)])!
    .draw(fromCenter: NSPoint(x: 380, y: 960), radius: 0, toCenter: NSPoint(x: 380, y: 960), radius: 540, options: [])

// Faint level sets of f = y^2 - x^3 - x^2 (rendered as a distance field).
let levels: [CGFloat] = (env["LEVELS"] ?? "-0.10,-0.035,0.07,0.22").split(separator: ",").map { CGFloat(Double($0)!) }
let levelAlpha = P("LA", 0.26)
if !levels.isEmpty && levelAlpha > 0 {
    let W = Int(S)
    var buf = [UInt8](repeating: 0, count: W * W * 4)
    for py in 0..<W {
        for px in 0..<W {
            let (u, v) = toMath(CGPoint(x: CGFloat(px) + 0.5, y: CGFloat(py) + 0.5))
            let f = v*v - u*u*u - u*u
            let gx = -3*u*u - 2*u, gy = 2*v / asp
            let g = max(sqrt(gx*gx + gy*gy), 1e-4) / k   // per pixel
            var best: CGFloat = 0
            for lv in levels {
                let d = abs(f - lv) / g                    // ~ pixel distance
                let w: CGFloat = 3.2
                let s = max(0, 1 - max(0, d - w) / 1.2)
                best = max(best, s)
            }
            if best <= 0 { continue }
            let r = sqrt(u*u + v*v)
            let fade = max(0, min(1, 1.25 - 0.55 * r))
            let al = best * fade * levelAlpha
            let i = ((W - 1 - py) * W + px) * 4      // bitmap rows go top-down
            buf[i] = UInt8(255 * 0.62 * al); buf[i+1] = UInt8(255 * 0.74 * al); buf[i+2] = UInt8(255 * 1.0 * al); buf[i+3] = UInt8(255 * al)
        }
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let prov = CGDataProvider(data: Data(buf) as CFData)!
    let img = CGImage(width: W, height: W, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W*4, space: cs,
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                      provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: S, height: S))
}

drawCurve(ctx, glow: true)
ctx.restoreGState()

NSGraphicsContext.current = nil
let scene = rep.cgImage!
let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let sceneCI = CIImage(cgImage: scene)
let blurred = sceneCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurR]).cropped(to: sceneCI.extent)
let blurCG = ci.createCGImage(blurred, from: sceneCI.extent)!
let crep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: crep)
drawCurve(NSGraphicsContext.current!.cgContext, glow: false)
NSGraphicsContext.current = nil
let curveCI = CIImage(cgImage: crep.cgImage!)
let curveBlur = ci.createCGImage(curveCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurR]).cropped(to: curveCI.extent), from: curveCI.extent)!

// ---------------- The ∎: amber glass on the node ----------------
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext
ctx.saveGState()
tile.addClip()
let qc = CGPoint(x: node.x + qOff.x, y: node.y + qOff.y)
let qRect = CGRect(x: qc.x - q/2, y: qc.y - q/2, width: q, height: q)
let rr = P("QR", 20)
let body = CGPath(roundedRect: qRect, cornerWidth: rr, cornerHeight: rr, transform: nil)

// amber light pooled on the tile around the glass
ctx.saveGState(); ctx.setBlendMode(.screen)
NSGradient(colors: [c(1.0, 0.70, 0.28, P("HALO", 0.30)), c(1.0, 0.70, 0.28, 0.0)])!
    .draw(fromCenter: qc, radius: q*0.45, toCenter: qc, radius: q*0.98, options: [])
ctx.restoreGState()
// drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 26, color: c(0.01, 0.02, 0.08, 0.6).cgColor)
ctx.addPath(body); ctx.setFillColor(c(0.88, 0.60, 0.16).cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState(); ctx.addPath(body); ctx.clip()
let mag = P("MAG", 1.16)
// amber body
NSGradient(colors: [c(1.0, 0.84, 0.46), c(0.98, 0.70, 0.26), c(0.86, 0.54, 0.12)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: qRect, angle: -90)
// the crossing seen through the glass, refracted (magnified about the centre): warm light, screened
ctx.saveGState()
ctx.setBlendMode(.screen); ctx.setAlpha(P("THRU", 0.22))
ctx.translateBy(x: qc.x, y: qc.y); ctx.scaleBy(x: mag, y: mag); ctx.translateBy(x: -qc.x, y: -qc.y)
ctx.draw(curveBlur, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()
ctx.saveGState(); ctx.setBlendMode(.multiply)
c(1.0, 0.82, 0.50, P("MUL", 0.3)).setFill(); ctx.fill(qRect)
ctx.restoreGState()
// diagonal sheen from the upper-left
NSGradient(colors: [NSColor.white.withAlphaComponent(0.34), NSColor.white.withAlphaComponent(0.08), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 0.4, 0.65], colorSpace: .sRGB)!.draw(in: qRect, angle: -45)
// specular glint near the top-left shoulder
NSGradient(colors: [NSColor.white.withAlphaComponent(0.55), NSColor.white.withAlphaComponent(0)])!
    .draw(fromCenter: CGPoint(x: qRect.minX + q*0.22, y: qRect.maxY - q*0.16), radius: 0,
          toCenter: CGPoint(x: qRect.minX + q*0.22, y: qRect.maxY - q*0.16), radius: q*0.42, options: [])
func innerShadow(_ o: CGSize, _ blur: CGFloat, _ col: NSColor) {
    ctx.saveGState()
    let ring = CGMutablePath(); ring.addRect(qRect.insetBy(dx: -80, dy: -80)); ring.addPath(body)
    ctx.setShadow(offset: o, blur: blur, color: col.cgColor)
    ctx.addPath(ring); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}
innerShadow(CGSize(width: 0, height: 8), 16, c(1.0, 0.90, 0.55, 0.70))
innerShadow(CGSize(width: -6, height: 0), 14, c(0.62, 0.36, 0.05, 0.45))
ctx.addPath(body); ctx.setLineWidth(7); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.25), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 0.45, 0.8], colorSpace: .sRGB)!.draw(in: qRect, angle: -45)
ctx.restoreGState()
ctx.restoreGState()

// ---------------- Tile glass rim ----------------
ctx.saveGState(); tile.addClip()
let hl = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
ctx.addPath(hl.cgPath); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0.06), NSColor.white.withAlphaComponent(0.18)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
