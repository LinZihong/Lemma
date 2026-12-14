// Lemma icon proposal "l-tombstone": a bold Latin Modern "L" set like an amsthm
// header ("L.") whose full stop is a Halmos tombstone ∎ with one tiny folded
// corner -- at once the header's period, end-of-proof, and Lemma's folded
// comment card. The ∎ is amber Liquid Glass; the tile has a soft glass finish.
// Usage: swift make.swift <fontsDir> <out.png> [forest|olive|midnight]
import AppKit
import CoreText

let a = CommandLine.arguments
guard a.count >= 3 else { fatalError("usage: swift make.swift <fontsDir> <out.png> [forest|olive|midnight]") }
let fontsDir = URL(fileURLWithPath: a[1])
let urls = try! FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension.lowercased() == "otf" }
CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: al) }
func hex(_ h: UInt32, _ al: CGFloat = 1) -> CGColor {
    rgb(CGFloat((h >> 16) & 0xff) / 255, CGFloat((h >> 8) & 0xff) / 255, CGFloat(h & 0xff) / 255, al)
}

struct Palette {
    var tileTop: CGColor, tileBottom: CGColor, tileShadow: CGColor
    var glassLight: CGColor, glassDeep: CGColor, glassEdge: CGColor, glassFlap: CGColor
    var creamTop: CGColor, creamBottom: CGColor
}
let variant = a.count > 3 ? a[3] : "forest"
let cream = (rgb(1.00, 0.975, 0.915), rgb(0.935, 0.885, 0.775))
let palettes: [String: Palette] = [
    "forest": Palette(tileTop: hex(0x2E6350), tileBottom: hex(0x0D2A20), tileShadow: hex(0x04140E),
                      glassLight: hex(0xFFC64F), glassDeep: hex(0xE88E12), glassEdge: hex(0xFFE7A8),
                      glassFlap: hex(0xFFDF8E), creamTop: cream.0, creamBottom: cream.1),
    "olive": Palette(tileTop: hex(0x5C6145), tileBottom: hex(0x262A1C), tileShadow: hex(0x12140C),
                     glassLight: hex(0xFFD45C), glassDeep: hex(0xF0A21C), glassEdge: hex(0xFFF0C4),
                     glassFlap: hex(0xFFE39A), creamTop: cream.0, creamBottom: cream.1),
    "midnight": Palette(tileTop: hex(0x243466), tileBottom: hex(0x0A1030), tileShadow: hex(0x03061A),
                        glassLight: hex(0xFFD66E), glassDeep: hex(0xD99A1E), glassEdge: hex(0xFFEDB8),
                        glassFlap: hex(0xFFE7A6), creamTop: cream.0, creamBottom: cream.1),
]
guard let P = palettes[variant] else { fatalError("unknown variant \(variant); use forest|olive|midnight") }

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

func lin(_ colors: [CGColor], _ locs: [CGFloat], from p0: CGPoint, to p1: CGPoint) {
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
    ctx.drawLinearGradient(g, start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func rad(_ colors: [CGColor], _ locs: [CGFloat], center c: CGPoint, radius r: CGFloat) {
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [.drawsBeforeStartLocation])
}
/// Clip to `path` minus `path` shifted by (dx, dy): a thin crescent along one edge.
func clipEdge(_ path: CGPath, dx: CGFloat, dy: CGFloat) {
    var t = CGAffineTransform(translationX: dx, y: dy)
    ctx.addPath(path); ctx.clip()
    let m = CGMutablePath(); m.addRect(CGRect(x: -S, y: -S, width: 3*S, height: 3*S)); m.addPath(path.copy(using: &t)!)
    ctx.addPath(m); ctx.clip(using: .evenOdd)
}
/// Shadow of `path` drawn only outside it (so translucent fills stay clean).
func outerShadow(_ path: CGPath, offset: CGSize, blur: CGFloat, color: CGColor) {
    ctx.saveGState()
    let m = CGMutablePath(); m.addRect(CGRect(x: -S, y: -S, width: 3*S, height: 3*S)); m.addPath(path)
    ctx.addPath(m); ctx.clip(using: .evenOdd)
    ctx.setShadow(offset: offset, blur: blur, color: color)
    ctx.addPath(path); ctx.setFillColor(rgb(0, 0, 0, 1)); ctx.fillPath()
    ctx.restoreGState()
}

/// Soft light (or dark) glow spilling inward from the edge of `path`.
func innerGlow(_ path: CGPath, offset: CGSize, blur: CGFloat, color: CGColor) {
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let m = CGMutablePath(); m.addRect(CGRect(x: -S, y: -S, width: 3*S, height: 3*S)); m.addPath(path)
    ctx.setShadow(offset: offset, blur: blur, color: color)
    ctx.addPath(m); ctx.setFillColor(rgb(0, 0, 0, 1)); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}

// MARK: Tile
let inset: CGFloat = 100
let tileRect = CGRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: rgb(0, 0, 0, 0.32))
ctx.addPath(tile); ctx.setFillColor(P.tileBottom); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(tile); ctx.clip()
lin([P.tileTop, P.tileBottom], [0, 1], from: CGPoint(x: S/2, y: tileRect.maxY), to: CGPoint(x: S/2, y: tileRect.minY))
// broad soft top specular (an off-centre glow, not a glossy dome)
ctx.saveGState()
ctx.translateBy(x: S*0.44, y: tileRect.maxY + 40); ctx.scaleBy(x: 1.35, y: 0.75)
rad([rgb(1, 1, 1, 0.20), rgb(1, 1, 1, 0.06), rgb(1, 1, 1, 0)], [0, 0.55, 1], center: .zero, radius: 520)
ctx.restoreGState()
// deepen the bottom slightly so the glass has body
lin([rgb(0, 0, 0, 0), rgb(0, 0, 0, 0.16)], [0, 1], from: CGPoint(x: S/2, y: S*0.42), to: CGPoint(x: S/2, y: tileRect.minY))
ctx.restoreGState()
// rim light: bright at top, fading down the sides, faint bounce at the bottom
ctx.saveGState()
let rimPath = CGPath(roundedRect: tileRect.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 183.5, cornerHeight: 183.5, transform: nil)
ctx.addPath(rimPath); ctx.setLineWidth(3); ctx.replacePathWithStrokedPath(); ctx.clip()
lin([rgb(1, 1, 1, 0.42), rgb(1, 1, 1, 0.10), rgb(1, 1, 1, 0.03), rgb(1, 1, 1, 0.12)], [0, 0.25, 0.7, 1],
    from: CGPoint(x: S/2, y: tileRect.maxY), to: CGPoint(x: S/2, y: tileRect.minY))
ctx.restoreGState()
// glass body: light spills in from the upper edge, a little shade gathers at the lower edge
ctx.saveGState(); ctx.addPath(tile); ctx.clip()
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
innerGlow(tile, offset: CGSize(width: 0, height: -8), blur: 30, color: rgb(1, 1, 1, 0.40))
// keep the glow to the top half only
ctx.setBlendMode(.destinationIn)
lin([rgb(0, 0, 0, 1), rgb(0, 0, 0, 0.35), rgb(0, 0, 0, 0)], [0, 0.5, 1], from: CGPoint(x: S/2, y: tileRect.maxY), to: CGPoint(x: S/2, y: S*0.40))
ctx.endTransparencyLayer()
ctx.restoreGState()
innerGlow(tile, offset: CGSize(width: 0, height: 8), blur: 30, color: rgb(0, 0, 0, 0.28))

// MARK: Glyphs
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

let fontSize: CGFloat = 660
let L0 = glyphPath("L", font: "LMRoman10-Bold", size: fontSize)
let dot = glyphPath(".", font: "LMRoman10-Bold", size: fontSize).boundingBoxOfPath   // the font's round period (~103px at 660pt)
let lb0 = L0.boundingBoxOfPath
let side = (dot.width * 1.05).rounded()      // tombstone: a touch larger than the period
let gap: CGFloat = 62                         // tighter than the font's own "L." ink gap (~112 at 660pt): reads as one word
let groupW = lb0.width + gap + side
// optical centring: equal side margins (L serif vs ∎ edge), lifted slightly above centre
let ox = S/2 + 2 - groupW/2 - lb0.minX
let oy = S/2 + 18 - lb0.midY
var tL = CGAffineTransform(translationX: ox, y: oy)
let Lp = L0.copy(using: &tL)!
let lb = Lp.boundingBoxOfPath

// L: soft shadow + contact shadow
outerShadow(Lp, offset: CGSize(width: 0, height: -14), blur: 30, color: rgb(0, 0, 0, 0.34))
outerShadow(Lp, offset: CGSize(width: 0, height: -3), blur: 5, color: rgb(0, 0, 0, 0.22))
ctx.saveGState()
ctx.addPath(Lp); ctx.clip()
lin([P.creamTop, P.creamBottom], [0, 1], from: CGPoint(x: 0, y: lb.maxY), to: CGPoint(x: 0, y: lb.minY))
// faint diagonal sheen
lin([rgb(1, 1, 1, 0), rgb(1, 1, 1, 0.10), rgb(1, 1, 1, 0)], [0, 0.5, 1],
    from: CGPoint(x: lb.minX, y: lb.maxY), to: CGPoint(x: lb.maxX, y: lb.minY))
ctx.restoreGState()
// bevel: top-edge highlight, bottom-edge shade
ctx.saveGState(); clipEdge(Lp, dx: 0, dy: -4)
ctx.setFillColor(rgb(1, 1, 1, 0.85)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S)); ctx.restoreGState()
ctx.saveGState(); clipEdge(Lp, dx: 0, dy: 4)
ctx.setFillColor(rgb(0.45, 0.33, 0.15, 0.22)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S)); ctx.restoreGState()

// MARK: Tombstone ∎ (amber glass, one folded corner)
let nr = CGRect(x: lb.maxX + gap, y: lb.minY, width: side, height: side)
let fold: CGFloat = (side * 0.17).rounded()
let r: CGFloat = side * 0.07
let body = CGMutablePath()
body.move(to: CGPoint(x: nr.minX + r, y: nr.minY))
body.addLine(to: CGPoint(x: nr.maxX - r, y: nr.minY))
body.addQuadCurve(to: CGPoint(x: nr.maxX, y: nr.minY + r), control: CGPoint(x: nr.maxX, y: nr.minY))
body.addLine(to: CGPoint(x: nr.maxX, y: nr.maxY - fold))
body.addLine(to: CGPoint(x: nr.maxX - fold, y: nr.maxY))
body.addLine(to: CGPoint(x: nr.minX + r, y: nr.maxY))
body.addQuadCurve(to: CGPoint(x: nr.minX, y: nr.maxY - r), control: CGPoint(x: nr.minX, y: nr.maxY))
body.addLine(to: CGPoint(x: nr.minX, y: nr.minY + r))
body.addQuadCurve(to: CGPoint(x: nr.minX + r, y: nr.minY), control: CGPoint(x: nr.minX, y: nr.minY))
body.closeSubpath()

outerShadow(body, offset: CGSize(width: 0, height: -12), blur: 24, color: rgb(0, 0, 0, 0.24))
outerShadow(body, offset: CGSize(width: 0, height: -2), blur: 4, color: rgb(0, 0, 0, 0.18))
// light passing through the glass: a warm amber caustic cast on the tile beneath it
ctx.saveGState()
ctx.translateBy(x: nr.midX, y: nr.minY - side*0.10); ctx.scaleBy(x: 1, y: 0.42)
rad([P.glassDeep.copy(alpha: 0.42)!, P.glassDeep.copy(alpha: 0.12)!, P.glassDeep.copy(alpha: 0)!], [0, 0.5, 1], center: .zero, radius: side*0.95)
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(body); ctx.clip()
// translucent amber body: slightly see-through at the top, denser at the bottom
lin([P.glassLight.copy(alpha: 0.74)!, P.glassLight.copy(alpha: 0.86)!, P.glassDeep.copy(alpha: 0.97)!], [0, 0.45, 1],
    from: CGPoint(x: 0, y: nr.maxY), to: CGPoint(x: 0, y: nr.minY))
// refraction: light pooling inside the bottom edge
lin([P.glassEdge.copy(alpha: 0)!, P.glassEdge.copy(alpha: 0.50)!], [0, 1],
    from: CGPoint(x: 0, y: nr.minY + side*0.45), to: CGPoint(x: 0, y: nr.minY))
// soft caustic glow, upper-left
rad([rgb(1, 1, 1, 0.16), rgb(1, 1, 1, 0)], [0, 1], center: CGPoint(x: nr.minX + side*0.30, y: nr.maxY - side*0.30), radius: side*0.55)
ctx.restoreGState()
// lens: edges brighter than the centre, as thick glass bends light to its rim
innerGlow(body, offset: .zero, blur: 9, color: P.glassEdge.copy(alpha: 0.85)!)
innerGlow(body, offset: CGSize(width: 0, height: 4), blur: 6, color: rgb(1, 1, 0.95, 0.55))
// crisp inner highlight along the top edge
ctx.saveGState(); clipEdge(body, dx: 0.8, dy: -3.0)
ctx.setFillColor(rgb(1, 1, 1, 0.95)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S)); ctx.restoreGState()
// thin rim all round
ctx.saveGState(); ctx.addPath(body); ctx.clip()
ctx.addPath(body); ctx.setLineWidth(3); ctx.setStrokeColor(P.glassEdge.copy(alpha: 0.55)!); ctx.strokePath()
ctx.restoreGState()
// folded flap lying on the face
let flap = CGMutablePath()
let fr = fold * 0.22
flap.move(to: CGPoint(x: nr.maxX - fold, y: nr.maxY))
flap.addLine(to: CGPoint(x: nr.maxX - fold, y: nr.maxY - fold + fr))
flap.addQuadCurve(to: CGPoint(x: nr.maxX - fold + fr, y: nr.maxY - fold), control: CGPoint(x: nr.maxX - fold, y: nr.maxY - fold))
flap.addLine(to: CGPoint(x: nr.maxX, y: nr.maxY - fold))
flap.closeSubpath()
ctx.saveGState()
ctx.addPath(body); ctx.clip()
ctx.setShadow(offset: CGSize(width: -1.5, height: -2), blur: 4, color: rgb(0.35, 0.20, 0.0, 0.20))
ctx.addPath(flap); ctx.setFillColor(P.glassFlap.copy(alpha: 0.92)!); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState(); ctx.addPath(flap); ctx.clip()
lin([rgb(1, 1, 1, 0.55), rgb(1, 1, 1, 0)], [0, 1],
    from: CGPoint(x: nr.maxX - fold, y: nr.maxY - fold), to: CGPoint(x: nr.maxX - fold/2, y: nr.maxY - fold/2))
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
