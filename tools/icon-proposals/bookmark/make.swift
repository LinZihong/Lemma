// Lemma icon proposal "bookmark": a cream page block on a deep-olive tile,
// with a saffron ribbon bookmark carrying a typeset section sign.
// Usage: swift make.swift <fontsDir> <out.png> [graphite]   (third arg renders the charcoal variant)
import AppKit
import CoreText

let a = CommandLine.arguments
let urls = try! FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: a[1]), includingPropertiesForKeys: nil).filter { $0.pathExtension == "otf" }
CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func C(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: al) }
func linGrad(_ cols: [CGColor], _ locs: [CGFloat], from p0: CGPoint, to p1: CGPoint) {
    let g = CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: locs)!
    ctx.drawLinearGradient(g, start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func rr(_ r: CGRect, _ rad: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil) }

// ---------- Tile ----------
let inset: CGFloat = 100
let tileR = CGRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = rr(tileR, 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: C(0, 0, 0, 0.35))
ctx.addPath(tile); ctx.setFillColor(C(0.16, 0.17, 0.16)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(tile); ctx.clip()
// deep olive (or graphite), lighter at top
let olive = !(CommandLine.arguments.count > 3 && CommandLine.arguments[3] == "graphite")  // deep olive by default
let tileCols = olive ? [C(0.36, 0.38, 0.27), C(0.22, 0.24, 0.16), C(0.15, 0.165, 0.11)]
                     : [C(0.30, 0.31, 0.29), C(0.17, 0.18, 0.17), C(0.12, 0.125, 0.12)]
linGrad(tileCols, [0, 0.6, 1],
        from: CGPoint(x: 0, y: tileR.maxY), to: CGPoint(x: 0, y: tileR.minY))
// glass sheen in upper half
linGrad([C(1, 1, 1, 0.10), C(1, 1, 1, 0)], [0, 1], from: CGPoint(x: 0, y: tileR.maxY), to: CGPoint(x: 0, y: tileR.midY + 40))
ctx.restoreGState()

// ---------- Book (page block) ----------
let book = CGRect(x: 278, y: 300, width: 456, height: 560)
let bookRad: CGFloat = 20
let thick: CGFloat = 30   // visible fore-edge thickness, down and to the right
let edge = book.offsetBy(dx: thick * 0.38, dy: -thick)
// soft cast shadow of the whole block
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 40, color: C(0, 0, 0, 0.5))
ctx.addPath(rr(edge, bookRad)); ctx.setFillColor(C(0.78, 0.74, 0.64)); ctx.fillPath()
ctx.restoreGState()
// page edges: fill the swept region, then fine lines
ctx.saveGState()
let sweep = CGMutablePath()
for k in 0...12 { let f = CGFloat(k) / 12; sweep.addPath(rr(book.offsetBy(dx: thick * 0.38 * f, dy: -thick * f), bookRad)) }
ctx.addPath(sweep); ctx.clip()
linGrad([C(0.93, 0.90, 0.82), C(0.80, 0.76, 0.66)], [0, 1], from: CGPoint(x: 0, y: book.minY), to: CGPoint(x: 0, y: edge.minY))
ctx.setStrokeColor(C(0.62, 0.57, 0.47, 0.55)); ctx.setLineWidth(2)
for k in 1...4 { let f = CGFloat(k) / 5
    ctx.addPath(rr(book.offsetBy(dx: thick * 0.38 * f, dy: -thick * f), bookRad)); ctx.strokePath() }
ctx.restoreGState()
// front page
ctx.saveGState()
ctx.addPath(rr(book, bookRad)); ctx.clip()
linGrad([C(0.995, 0.988, 0.962), C(0.960, 0.940, 0.892)], [0, 1], from: CGPoint(x: 0, y: book.maxY), to: CGPoint(x: 0, y: book.minY))
// spine-side curl: soft shade along the left edge
linGrad([C(0.55, 0.48, 0.36, 0.22), C(0.55, 0.48, 0.36, 0)], [0, 1], from: CGPoint(x: book.minX, y: 0), to: CGPoint(x: book.minX + 46, y: 0))
ctx.restoreGState()

// ---------- Ribbon ----------
let rw: CGFloat = 164
let rx: CGFloat = 498
let rTop = book.maxY
let rBot: CGFloat = 170
let notch: CGFloat = 60
let ribbon = CGMutablePath()
ribbon.move(to: CGPoint(x: rx, y: rTop))
ribbon.addLine(to: CGPoint(x: rx + rw, y: rTop))
ribbon.addLine(to: CGPoint(x: rx + rw, y: rBot))
ribbon.addLine(to: CGPoint(x: rx + rw / 2, y: rBot + notch))
ribbon.addLine(to: CGPoint(x: rx, y: rBot))
ribbon.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: C(0.25, 0.18, 0.05, 0.40))
ctx.addPath(ribbon); ctx.setFillColor(C(0.86, 0.62, 0.16)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(ribbon); ctx.clip()
// silk sheen across the ribbon
linGrad([C(0.80, 0.56, 0.12), C(0.97, 0.76, 0.27), C(0.91, 0.67, 0.19), C(0.79, 0.54, 0.11)], [0, 0.33, 0.68, 1],
        from: CGPoint(x: rx, y: 0), to: CGPoint(x: rx + rw, y: 0))
// it emerges from between the pages at the top: shade the first stretch
linGrad([C(0.35, 0.20, 0.02, 0.30), C(0.35, 0.20, 0.02, 0)], [0, 1], from: CGPoint(x: 0, y: rTop), to: CGPoint(x: 0, y: rTop - 48))
ctx.restoreGState()
// thin page lip over the ribbon's root
ctx.saveGState()
ctx.addPath(rr(CGRect(x: rx - 10, y: rTop - 6, width: rw + 20, height: 6), 3)); ctx.setFillColor(C(0.99, 0.98, 0.95)); ctx.fillPath()
ctx.restoreGState()

// ---------- Section sign ----------
func glyphPath(_ s: String, font: String, size: CGFloat) -> CGPath {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    var u = Array(s.utf16); var g = [CGGlyph](repeating: 0, count: u.count)
    CTFontGetGlyphsForCharacters(f, &u, &g, u.count)
    return CTFontCreatePathForGlyph(f, g[0], nil)!
}
let sec = glyphPath("§", font: "LMRoman10-Bold", size: 300)
let bb = sec.boundingBoxOfPath
let targetH: CGFloat = 226
let sc = targetH / bb.height
let center = CGPoint(x: rx + rw / 2, y: 452)
var t = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: sc, y: sc).translatedBy(x: -bb.midX, y: -bb.midY)
let secP = sec.copy(using: &t)!
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 2, color: C(1, 0.9, 0.6, 0.35))
ctx.addPath(secP); ctx.setFillColor(C(0.13, 0.12, 0.10)); ctx.fillPath()
ctx.restoreGState()

// ---------- Tile rim ----------
ctx.saveGState()
ctx.addPath(tile); ctx.clip()
ctx.addPath(rr(tileR.insetBy(dx: 1.5, dy: 1.5), 184)); ctx.setLineWidth(3); ctx.setStrokeColor(C(1, 1, 1, 0.14)); ctx.strokePath()
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
