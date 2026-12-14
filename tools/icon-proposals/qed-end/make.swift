// Lemma icon proposal "qed-end": the last line of a proof, ended by an oversized amber-glass
// Halmos tombstone (∎) sitting on the baseline, flush right. Its top-right corner is dog-eared,
// so the end-of-proof mark doubles as Lemma's folded comment card.
// Usage: swift make.swift <fontsDir> <out.png> [bars|words]
import AppKit
import CoreText

let a = CommandLine.arguments
guard a.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png> [bars|words]\n", stderr); exit(2) }
let fontsDir = URL(fileURLWithPath: a[1])
let variant = a.count > 3 ? a[3] : "bars"
if let urls = try? FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "otf" }) {
    CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
}
func lm(_ name: String, _ size: CGFloat) -> NSFont {
    guard let f = NSFont(name: name, size: size) else { fputs("missing font \(name)\n", stderr); exit(1) }
    return f
}

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// ---------------- Tile ----------------
let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
c(0.08, 0.11, 0.23).setFill(); tile.fill()
ctx.restoreGState()

ctx.saveGState()
tile.addClip()
NSGradient(colors: [c(0.24, 0.34, 0.60), c(0.12, 0.17, 0.36), c(0.06, 0.08, 0.19)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
// glass tile: soft light pooled under the top edge
NSGradient(colors: [NSColor.white.withAlphaComponent(0.12), NSColor.white.withAlphaComponent(0.0)])!
    .draw(fromCenter: NSPoint(x: 400, y: 960), radius: 0, toCenter: NSPoint(x: 400, y: 960), radius: 520, options: [])

// ---------------- Layout ----------------
let left: CGFloat = 206, right: CGFloat = 818
let q: CGFloat = 262                       // tombstone side
let lastBase: CGFloat = 240                // baseline of the last line
let qRect = NSRect(x: right - q, y: lastBase, width: q, height: q)
let barH: CGFloat = 42
let midBarY = qRect.maxY + 40             // full-width line above the ∎
let proofSize: CGFloat = 196
let proofBase = midBarY + barH + 62

let paperC = c(0.975, 0.955, 0.905)
let barC = c(0.47, 0.56, 0.78, 0.85)
func pill(_ r: NSRect) { NSBezierPath(roundedRect: r, xRadius: r.height/2, yRadius: r.height/2).fill() }

// "Proof." — italic Latin Modern, drawn on an explicit baseline
let pf = lm("LMRoman10-Italic", proofSize)
let proof = NSAttributedString(string: "Proof.", attributes: [.font: pf, .foregroundColor: paperC])
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: NSColor.black.withAlphaComponent(0.25).cgColor)
proof.draw(at: NSPoint(x: left - 8, y: proofBase + pf.descender))
ctx.restoreGState()

barC.setFill()
pill(NSRect(x: left, y: midBarY, width: right - left, height: barH))
if variant == "words" {
    let tf = lm("LMRoman10-Regular", 60)
    let s = NSAttributedString(string: "as required.", attributes: [.font: tf, .foregroundColor: c(0.78, 0.83, 0.95, 0.92)])
    s.draw(at: NSPoint(x: left - 2, y: lastBase + tf.descender))
} else {
    pill(NSRect(x: left, y: lastBase, width: 290, height: barH))
}

// ---------------- The tombstone (amber glass, dog-eared) ----------------
let fold: CGFloat = 44
let rr: CGFloat = 16
func qedPath(_ r: NSRect) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX + rr, y: r.minY))
    p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: rr)
    p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY - fold), tangent2End: CGPoint(x: r.maxX - fold, y: r.maxY), radius: 6)
    p.addArc(tangent1End: CGPoint(x: r.maxX - fold, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: 6)
    p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: rr)
    p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: rr)
    p.closeSubpath()
    return p
}
let body = qedPath(qRect)
// tight amber light spilling onto the tile just under the glass
ctx.saveGState()
ctx.translateBy(x: qRect.midX, y: qRect.minY + 6); ctx.scaleBy(x: 2.0, y: 0.5)
NSGradient(colors: [c(1.0, 0.74, 0.30, 0.30), c(1.0, 0.74, 0.30, 0.0)])!
    .draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: 72, options: [])
ctx.restoreGState()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: c(0.02, 0.03, 0.10, 0.5).cgColor)
ctx.addPath(body); ctx.setFillColor(c(0.88, 0.62, 0.18).cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState(); ctx.addPath(body); ctx.clip()
NSGradient(colors: [c(1.0, 0.86, 0.50), c(0.97, 0.72, 0.28), c(0.86, 0.57, 0.14)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: qRect, angle: -90)
// soft diagonal sheen from the upper-left (no hard edge)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.34), NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 0.38, 0.62], colorSpace: .sRGB)!.draw(in: qRect, angle: -45)
// inner light: glass gathers light along its lower edge (inner glow from below)
func innerShadow(_ off: CGSize, _ blur: CGFloat, _ col: NSColor) {
    ctx.saveGState()
    let ring = CGMutablePath(); ring.addRect(qRect.insetBy(dx: -80, dy: -80)); ring.addPath(body)
    ctx.setShadow(offset: off, blur: blur, color: col.cgColor)
    ctx.addPath(ring); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}
innerShadow(CGSize(width: 0, height: 8), 16, c(1.0, 0.90, 0.55, 0.70))    // light gathered along the bottom edge
innerShadow(CGSize(width: -6, height: 0), 14, c(0.62, 0.36, 0.05, 0.45))  // slightly deeper right edge
// crisp rim: specular on the top and left edges only, gone by the lower right
ctx.addPath(body); ctx.setLineWidth(7); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.25), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 0.45, 0.8], colorSpace: .sRGB)!.draw(in: qRect, angle: -45)
ctx.restoreGState()

// the folded flap: the cut-off corner, turned down onto the face
let flap = CGMutablePath()
flap.move(to: CGPoint(x: qRect.maxX - fold, y: qRect.maxY))
flap.addLine(to: CGPoint(x: qRect.maxX, y: qRect.maxY - fold))
flap.addArc(tangent1End: CGPoint(x: qRect.maxX - fold, y: qRect.maxY - fold), tangent2End: CGPoint(x: qRect.maxX - fold, y: qRect.maxY), radius: 8)
flap.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: -4, height: -6), blur: 10, color: c(0.45, 0.25, 0.02, 0.55).cgColor)
ctx.addPath(flap); ctx.setFillColor(c(1.0, 0.92, 0.70).cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState(); ctx.addPath(flap); ctx.clip()
NSGradient(starting: c(1.0, 0.96, 0.84), ending: c(0.98, 0.80, 0.45))!
    .draw(in: NSRect(x: qRect.maxX - fold, y: qRect.maxY - fold, width: fold, height: fold), angle: 135)
ctx.restoreGState()

ctx.restoreGState()   // tile clip

// ---------------- Tile glass rim ----------------
ctx.saveGState(); tile.addClip()
let hl = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
ctx.addPath(hl.cgPath); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0.06), NSColor.white.withAlphaComponent(0.18)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
