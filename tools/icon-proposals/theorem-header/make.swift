// Lemma icon proposal "theorem-header": a bold Latin Modern "L" set like an
// amsthm header on a deep forest-green tile; its full stop is a small folded
// amber comment note (Lemma's folded LaTeX comments).
// Usage: swift make.swift <fontsDir> <out.png> [note|plain|card]
//   note  (default) "L" + folded-note period
//   plain           "L." with a real typographic period
//   card            "L." header + body rules on a cream card (rejected)
import AppKit
import CoreText

let a = CommandLine.arguments
let fontsDir = URL(fileURLWithPath: a[1])
let urls = try! FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "otf" }
CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// Tile.
let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(0.07, 0.20, 0.16).setFill()
tile.fill()
ctx.restoreGState()
ctx.saveGState()
tile.addClip()
NSGradient(starting: rgb(0.16, 0.36, 0.29), ending: rgb(0.06, 0.19, 0.15))!.draw(in: tileRect, angle: -90)
// soft top glow
NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: inset, y: S/2, width: S - 2*inset, height: S/2 - inset), angle: -90)
ctx.restoreGState()
// inner rim highlight
ctx.saveGState()
tile.addClip()
let rim = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
rim.lineWidth = 4
NSColor.white.withAlphaComponent(0.14).setStroke()
rim.stroke()
ctx.restoreGState()

// Glyph outlines.
let cream = rgb(0.97, 0.94, 0.86)
func glyphPath(_ s: String, font: String, size: CGFloat) -> CGPath {
    let f = NSFont(name: font, size: size)!   // crash rather than silently fall back
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let n = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: n); var pos = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
        for i in 0..<n {
            if let g = CTFontCreatePathForGlyph(f, glyphs[i], nil) {
                path.addPath(g, transform: CGAffineTransform(translationX: pos[i].x, y: pos[i].y))
            }
        }
    }
    return path
}

let variant = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "note"
let green = rgb(0.09, 0.25, 0.20)
if variant == "card" {
    // Cream paper card, slightly smaller than the tile, like a typeset comment card.
    let card = CGRect(x: 232, y: 196, width: 560, height: 640)
    let cp = CGPath(roundedRect: card, cornerWidth: 34, cornerHeight: 34, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: NSColor.black.withAlphaComponent(0.40).cgColor)
    ctx.addPath(cp); ctx.setFillColor(cream.cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(cp); ctx.clip()
    NSGradient(starting: rgb(1.0, 0.985, 0.94), ending: rgb(0.95, 0.92, 0.84))!.draw(in: card, angle: -90)
    ctx.restoreGState()
    let L = glyphPath("L.", font: "LMRoman10-Bold", size: 360)
    let bb = L.boundingBoxOfPath
    var t = CGAffineTransform(translationX: card.minX + 70 - bb.minX, y: card.maxY - 80 - bb.maxY)
    let Lp = L.copy(using: &t)!
    ctx.addPath(Lp); ctx.setFillColor(green.cgColor); ctx.fillPath()
    // italic body lines below
    ctx.setFillColor(rgb(0.09, 0.25, 0.20, 0.30).cgColor)
    var y = Lp.boundingBoxOfPath.minY - 80
    for w in [420.0, 380, 410, 250] {
        let r = CGRect(x: card.minX + 70 + 10, y: y, width: CGFloat(w), height: 22)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 11, cornerHeight: 11, transform: nil)); ctx.fillPath()
        y -= 58
    }
} else if variant == "plain" {
    let L = glyphPath("L.", font: "LMRoman10-Bold", size: 600)
    let bb = L.boundingBoxOfPath
    var t = CGAffineTransform(translationX: S/2 + 6 - bb.midX, y: S/2 + 4 - bb.midY)
    let Lp = L.copy(using: &t)!
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(Lp); ctx.setFillColor(cream.cgColor); ctx.fillPath()
    ctx.restoreGState()
} else {
    // "note": the header's full stop is a folded comment note.
    let L0 = glyphPath("L", font: "LMRoman10-Bold", size: 600)
    let lb0 = L0.boundingBoxOfPath
    let ns: CGFloat = 112, gap: CGFloat = 40
    let groupW = lb0.width + gap + ns
    let ox = S/2 + 12 - groupW/2 - lb0.minX
    let oy = S/2 + 22 - lb0.midY
    var t = CGAffineTransform(translationX: ox, y: oy)
    let Lp = L0.copy(using: &t)!
    let lb = Lp.boundingBoxOfPath
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(Lp); ctx.setFillColor(cream.cgColor); ctx.fillPath()
    ctx.restoreGState()
    // note square sitting on the baseline
    let nr = CGRect(x: lb.maxX + gap, y: lb.minY, width: ns, height: ns)
    let f: CGFloat = ns * 0.34, r: CGFloat = ns * 0.12
    let body = CGMutablePath()
    body.move(to: CGPoint(x: nr.minX + r, y: nr.minY))
    body.addLine(to: CGPoint(x: nr.maxX - r, y: nr.minY))
    body.addQuadCurve(to: CGPoint(x: nr.maxX, y: nr.minY + r), control: CGPoint(x: nr.maxX, y: nr.minY))
    body.addLine(to: CGPoint(x: nr.maxX, y: nr.maxY - f))
    body.addLine(to: CGPoint(x: nr.maxX - f, y: nr.maxY))
    body.addLine(to: CGPoint(x: nr.minX + r, y: nr.maxY))
    body.addQuadCurve(to: CGPoint(x: nr.minX, y: nr.maxY - r), control: CGPoint(x: nr.minX, y: nr.maxY))
    body.addLine(to: CGPoint(x: nr.minX, y: nr.minY + r))
    body.addQuadCurve(to: CGPoint(x: nr.minX + r, y: nr.minY), control: CGPoint(x: nr.minX, y: nr.minY))
    body.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(body); ctx.setFillColor(rgb(0.88, 0.68, 0.30).cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(body); ctx.clip()
    NSGradient(starting: rgb(0.96, 0.80, 0.45), ending: rgb(0.88, 0.68, 0.30))!.draw(in: nr, angle: -90)
    ctx.restoreGState()
    // folded flap
    let flap = CGMutablePath()
    flap.move(to: CGPoint(x: nr.maxX - f, y: nr.maxY))
    flap.addLine(to: CGPoint(x: nr.maxX - f, y: nr.maxY - f + r*0.6))
    flap.addQuadCurve(to: CGPoint(x: nr.maxX - f + r*0.6, y: nr.maxY - f), control: CGPoint(x: nr.maxX - f, y: nr.maxY - f))
    flap.addLine(to: CGPoint(x: nr.maxX, y: nr.maxY - f))
    flap.closeSubpath()
    ctx.addPath(flap); ctx.setFillColor(rgb(0.70, 0.52, 0.20).cgColor); ctx.fillPath()
}

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
