// Lemma icon proposal "commutative": a luminous commutative square on an
// ultramarine glass tile; the terminal object D is an amber note card.
// Usage: swift make.swift <fontsDir> <out.png>
import AppKit
import CoreText

let a = CommandLine.arguments
guard a.count >= 3 else { print("usage: swift make.swift <fontsDir> <out.png>"); exit(1) }
let fontsDir = URL(fileURLWithPath: a[1])
if let urls = try? FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "otf" }) {
    CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
}

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// ---------- Tile ----------
let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(0.08, 0.10, 0.32).setFill()
tile.fill()
ctx.restoreGState()

ctx.saveGState()
tile.addClip()
NSGradient(colors: [rgb(0.22, 0.30, 0.84), rgb(0.12, 0.16, 0.56), rgb(0.05, 0.06, 0.26)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: tile, angle: -90)
let glow = NSGradient(colors: [rgb(0.40, 0.55, 1.0, 0.30), rgb(0.40, 0.55, 1.0, 0)])!
glow.draw(fromCenter: NSPoint(x: 505, y: 520), radius: 0, toCenter: NSPoint(x: 505, y: 520), radius: 420, options: [])
// Soft glassy top sheen (radial, no hard edge).
NSGradient(colors: [NSColor.white.withAlphaComponent(0.18), NSColor.white.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 512, y: 1060), radius: 0, toCenter: NSPoint(x: 512, y: 1060), radius: 620, options: [])
ctx.restoreGState()

// Thin light inner rim (gradient stroke).
ctx.saveGState()
ctx.addPath(NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183).cgPath)
ctx.setLineWidth(4)
ctx.replacePathWithStrokedPath()
ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0.05)])!.draw(in: tileRect, angle: -90)
ctx.restoreGState()

// ---------- Diagram ----------
let cx: CGFloat = 500, cy: CGFloat = 532   // nudged up-left for optical balance
let h: CGFloat = 212                         // half side of the square
let A = CGPoint(x: cx - h, y: cy + h), B = CGPoint(x: cx + h, y: cy + h)
let C = CGPoint(x: cx - h, y: cy - h), D = CGPoint(x: cx + h, y: cy - h)
let dotR: CGFloat = 52       // radius of A, B, C
let noteHalf: CGFloat = 80   // half side of D's note card
let shaft: CGFloat = 50
let barb: CGFloat = 74       // tikz-cd style curved barbs
let gap: CGFloat = 34
let lineColor = rgb(0.95, 0.97, 1.0)
let glowColor = rgb(0.55, 0.70, 1.0, 0.85)

func unit(_ p: CGPoint, _ q: CGPoint) -> (CGFloat, CGFloat) { let L = hypot(q.x - p.x, q.y - p.y); return ((q.x - p.x)/L, (q.y - p.y)/L) }

// A straight arrow with tikz-cd "to" head: two curved barbs swept back from the tip.
func arrow(from p: CGPoint, r0: CGFloat, to q: CGPoint, r1: CGFloat, dashed: Bool = false, width: CGFloat = shaft) {
    let (ux, uy) = unit(p, q); let nx = -uy, ny = ux
    let s = CGPoint(x: p.x + ux * (r0 + gap), y: p.y + uy * (r0 + gap))
    let tip = CGPoint(x: q.x - ux * (r1 + gap + width/2), y: q.y - uy * (r1 + gap + width/2))
    ctx.saveGState()
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.setLineWidth(width)
    ctx.setStrokeColor(lineColor.cgColor)
    if dashed { ctx.setLineDash(phase: 0, lengths: [width * 0.01, width * 2.1]) }
    ctx.move(to: s); ctx.addLine(to: tip); ctx.strokePath()
    ctx.setLineDash(phase: 0, lengths: [])
    for sgn in [CGFloat(1), -1] {
        let end = CGPoint(x: tip.x - ux * barb * 0.95 + sgn * nx * barb * 0.72,
                          y: tip.y - uy * barb * 0.95 + sgn * ny * barb * 0.72)
        let ctl = CGPoint(x: tip.x - ux * barb * 0.30 + sgn * nx * barb * 0.10,
                          y: tip.y - uy * barb * 0.30 + sgn * ny * barb * 0.10)
        ctx.move(to: tip); ctx.addQuadCurve(to: end, control: ctl); ctx.strokePath()
    }
    ctx.restoreGState()
}

// Everything luminous is drawn in a transparency layer with a soft glow.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 26, color: glowColor.cgColor)
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
ctx.setStrokeColor(lineColor.cgColor)
arrow(from: A, r0: dotR, to: B, r1: dotR)        // A -> B
arrow(from: A, r0: dotR, to: C, r1: dotR)        // A -> C
arrow(from: B, r0: dotR, to: D, r1: noteHalf)    // B -> D
arrow(from: C, r0: dotR, to: D, r1: noteHalf)    // C -> D
for p in [A, B, C] {
    ctx.setFillColor(lineColor.cgColor)
    ctx.fillEllipse(in: CGRect(x: p.x - dotR, y: p.y - dotR, width: 2*dotR, height: 2*dotR))
}
ctx.saveGState()
ctx.setBlendMode(.sourceAtop)
NSGradient(colors: [rgb(1, 1, 1), rgb(0.84, 0.89, 1.0)])!.draw(in: NSRect(x: 200, y: 200, width: 620, height: 640), angle: -90)
ctx.restoreGState()
ctx.endTransparencyLayer()
ctx.restoreGState()

// D: an amber note card with a folded corner, tilted a hair.
ctx.saveGState()
ctx.translateBy(x: D.x, y: D.y); ctx.rotate(by: 5 * .pi / 180); ctx.translateBy(x: -D.x, y: -D.y)
let nr = CGRect(x: D.x - noteHalf, y: D.y - noteHalf, width: 2*noteHalf, height: 2*noteHalf)
let fold: CGFloat = 52
let note = CGMutablePath()
let rad: CGFloat = 26
note.move(to: CGPoint(x: nr.minX + rad, y: nr.minY))
note.addLine(to: CGPoint(x: nr.maxX - fold, y: nr.minY))
note.addLine(to: CGPoint(x: nr.maxX, y: nr.minY + fold))
note.addArc(tangent1End: CGPoint(x: nr.maxX, y: nr.maxY), tangent2End: CGPoint(x: nr.minX, y: nr.maxY), radius: rad)
note.addArc(tangent1End: CGPoint(x: nr.minX, y: nr.maxY), tangent2End: CGPoint(x: nr.minX, y: nr.minY), radius: rad)
note.addArc(tangent1End: CGPoint(x: nr.minX, y: nr.minY), tangent2End: CGPoint(x: nr.maxX, y: nr.minY), radius: rad)
note.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: rgb(1.0, 0.78, 0.30, 0.55).cgColor)
ctx.addPath(note)
ctx.setFillColor(rgb(1.0, 0.82, 0.36).cgColor)
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(note); ctx.clip()
NSGradient(colors: [rgb(1.0, 0.90, 0.55), rgb(0.98, 0.74, 0.24)])!.draw(in: nr, angle: -90)
ctx.restoreGState()
// two short "typeset" lines on the card
ctx.setFillColor(rgb(0.72, 0.46, 0.08, 0.55).cgColor)
for (i, w) in [CGFloat(92), 64].enumerated() {
    let ly = nr.maxY - 52 - CGFloat(i) * 34
    ctx.addPath(CGPath(roundedRect: CGRect(x: nr.minX + 30, y: ly, width: w, height: 14), cornerWidth: 7, cornerHeight: 7, transform: nil))
    ctx.fillPath()
}
// folded flap
let flap = CGMutablePath()
flap.move(to: CGPoint(x: nr.maxX - fold, y: nr.minY))
flap.addLine(to: CGPoint(x: nr.maxX - fold + 6, y: nr.minY + fold - 6))
flap.addLine(to: CGPoint(x: nr.maxX, y: nr.minY + fold))
flap.closeSubpath()
ctx.addPath(flap)
ctx.setFillColor(rgb(0.86, 0.58, 0.14).cgColor)
ctx.fillPath()
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
