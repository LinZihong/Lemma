// Lemma icon proposal "glass-note": a frosted Liquid Glass comment bubble
// hovering over a page of a paper, carrying a typeset section sign.
// Usage: swift make.swift <fontsDir> <out.png>
import AppKit
import CoreText
import CoreImage

let a = CommandLine.arguments
let fontsDir = URL(fileURLWithPath: a[1])
let urls = try! FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "otf" }
CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)

let S: CGFloat = 1024
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                     bytesPerRow: 0, bitsPerPixel: 0)!
}
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)

// ---------- Layer 1: tile + page (the "scene" that the glass refracts) ----------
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
// Ocean -> indigo diagonal gradient.
let tileGrad = NSGradient(colors: [rgb(0.22, 0.62, 0.96), rgb(0.20, 0.40, 0.86), rgb(0.27, 0.24, 0.72)],
                          atLocations: [0, 0.5, 1], colorSpace: .sRGB)!
tileGrad.draw(in: tile, angle: -60)
// Soft top glow.
let glow = NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
glow.draw(fromCenter: NSPoint(x: 330, y: 900), radius: 0, toCenter: NSPoint(x: 330, y: 900), radius: 560, options: [])

// The page: tilted slightly, upper-left.
let pageW: CGFloat = 480, pageH: CGFloat = 620
ctx.saveGState()
ctx.translateBy(x: 420, y: 545)
ctx.rotate(by: 6 * .pi / 180)
let page = NSRect(x: -pageW/2, y: -pageH/2, width: pageW, height: pageH)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(0.05, 0.08, 0.30, 0.45).cgColor)
rgb(0.99, 0.99, 1.0).setFill()
NSBezierPath(roundedRect: page, xRadius: 18, yRadius: 18).fill()
ctx.restoreGState()
// Heading bar + text lines.
rgb(0.20, 0.25, 0.42).setFill()
NSBezierPath(roundedRect: NSRect(x: page.minX + 50, y: page.maxY - 100, width: 210, height: 26), xRadius: 13, yRadius: 13).fill()
rgb(0.74, 0.77, 0.86).setFill()
var y = page.maxY - 160
for (i, w) in [370, 340, 365, 220, 360, 330, 350, 250, 340].enumerated() {
    NSBezierPath(roundedRect: NSRect(x: page.minX + 50, y: y, width: CGFloat(w), height: 18), xRadius: 9, yRadius: 9).fill()
    y -= i == 3 ? 66 : 44
}
ctx.restoreGState()
ctx.restoreGState()

NSGraphicsContext.current = nil
let scene = rep.cgImage!

// ---------- Blur the scene for the glass ----------
let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let sceneCI = CIImage(cgImage: scene)
let blurred = sceneCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 24]).cropped(to: sceneCI.extent)
let blurCG = ci.createCGImage(blurred, from: sceneCI.extent)!

// ---------- Layer 2: glass bubble ----------
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext
tile.addClip()

// Bubble: rounded rect unioned with a tail at the lower-left (one clean outline).
let bub = NSRect(x: 360, y: 230, width: 500, height: 370)
let r: CGFloat = 100
func bubblePath() -> CGPath {
    let body = CGPath(roundedRect: bub, cornerWidth: r, cornerHeight: r, transform: nil)
    let tail = CGMutablePath()
    tail.move(to: CGPoint(x: bub.minX + 50, y: bub.minY + 120))
    tail.addCurve(to: CGPoint(x: bub.minX + 4, y: bub.minY - 76),
                  control1: CGPoint(x: bub.minX + 66, y: bub.minY + 10),
                  control2: CGPoint(x: bub.minX + 44, y: bub.minY - 40))
    tail.addCurve(to: CGPoint(x: bub.minX + 220, y: bub.minY + 30),
                  control1: CGPoint(x: bub.minX + 90, y: bub.minY - 46),
                  control2: CGPoint(x: bub.minX + 160, y: bub.minY - 6))
    tail.closeSubpath()
    return body.union(tail)
}
let bubbleCG = bubblePath()
let bubble = NSBezierPath(cgPath: bubbleCG)

// Drop shadow under the glass.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: rgb(0.04, 0.06, 0.28, 0.45).cgColor)
rgb(0.5, 0.6, 0.9, 1).setFill()
bubble.fill()
ctx.restoreGState()

// Refracted, blurred scene inside the bubble (slightly magnified about its centre).
ctx.saveGState()
bubble.addClip()
let c = CGPoint(x: bub.midX, y: bub.midY)
let mag: CGFloat = 1.12
ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: mag, y: mag); ctx.translateBy(x: -c.x, y: -c.y)
ctx.draw(blurCG, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()

ctx.saveGState()
bubble.addClip()
// Frost veil.
NSColor.white.withAlphaComponent(0.58).setFill()
bubble.fill()
// Top-down sheen.
let sheen = NSGradient(colors: [NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0.0)],
                       atLocations: [0, 1], colorSpace: .sRGB)!
sheen.draw(in: NSRect(x: bub.minX, y: bub.midY, width: bub.width, height: bub.height/2), angle: -90)
// Specular glint near the top-left shoulder.
let glint = NSGradient(colors: [NSColor.white.withAlphaComponent(0.55), NSColor.white.withAlphaComponent(0)])!
glint.draw(fromCenter: NSPoint(x: bub.minX + 120, y: bub.maxY - 40), radius: 0,
           toCenter: NSPoint(x: bub.minX + 120, y: bub.maxY - 40), radius: 170, options: [])
// Edge lensing: a soft bright band just inside the outline.
// Drawn as a shadow only (path shifted off-canvas) so no crisp inner contour appears.
let off: CGFloat = 4000
ctx.saveGState()
ctx.translateBy(x: off, y: 0)
ctx.addPath(bubbleCG)
ctx.setLineWidth(22)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 26, color: NSColor.white.withAlphaComponent(0.75).cgColor)
ctx.strokePath()
ctx.restoreGState()
ctx.restoreGState()

// Rim: bright on top, faint at the bottom.
ctx.saveGState()
ctx.addPath(bubbleCG)
ctx.setLineWidth(7)
ctx.replacePathWithStrokedPath()
ctx.clip()
let rimGrad = NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.25), NSColor.white.withAlphaComponent(0.6)],
                         atLocations: [0, 0.6, 1], colorSpace: .sRGB)!
rimGrad.draw(in: NSRect(x: bub.minX - 40, y: bub.minY - 60, width: bub.width + 80, height: bub.height + 100), angle: -90)
ctx.restoreGState()

// ---------- Typeset fragment: a section sign ----------
let ink = rgb(0.12, 0.16, 0.40)
func glyphPath(_ s: String, font: String, size: CGFloat) -> (CGPath, CGRect) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    let name = CTFontCopyPostScriptName(f) as String
    precondition(name == font, "font \(font) not found, got \(name)")
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f]))
    let runs = CTLineGetGlyphRuns(line) as! [CTRun]
    let path = CGMutablePath()
    for run in runs {
        let attrs = CTRunGetAttributes(run) as NSDictionary
        let rf = attrs[kCTFontAttributeName] as! CTFont
        precondition((CTFontCopyPostScriptName(rf) as String) == font, "glyph fallback for \(s)")
        let n = CTRunGetGlyphCount(run)
        var gl = [CGGlyph](repeating: 0, count: n); var pos = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(location: 0, length: n), &gl)
        CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
        for i in 0..<n {
            if let gp = CTFontCreatePathForGlyph(rf, gl[i], nil) {
                path.addPath(gp, transform: CGAffineTransform(translationX: pos[i].x, y: pos[i].y))
            }
        }
    }
    return (path, path.boundingBoxOfPath)
}
let (sp, sb) = glyphPath(CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "§6", font: "LMRoman10-Bold", size: 250)
let target = CGPoint(x: bub.midX, y: bub.midY + 4)
ctx.saveGState()
ctx.translateBy(x: target.x - sb.midX, y: target.y - sb.midY)
ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: NSColor.white.withAlphaComponent(0.5).cgColor)
ctx.addPath(sp); ctx.setFillColor(ink.cgColor); ctx.fillPath()
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
