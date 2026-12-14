// Lemma icon proposal "marginalia": a cream page on a slate tile whose top-right
// corner folds over; the folded flap is the comment card. A blue-black margin mark
// annotates a passage. Usage: swift make.swift <fontsDir> <out.png>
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

// ---- Tile -------------------------------------------------------------------
let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(0.20, 0.27, 0.34).setFill()
tile.fill()
ctx.restoreGState()
ctx.saveGState()
tile.addClip()
NSGradient(starting: rgb(0.42, 0.52, 0.60), ending: rgb(0.18, 0.25, 0.32))!.draw(in: tile, angle: -90)
// Glass: soft specular bloom at the top.
let bloom = NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0.0)])!
bloom.draw(fromCenter: NSPoint(x: S/2, y: S - inset + 40), radius: 0, toCenter: NSPoint(x: S/2, y: S - inset + 40), radius: 560, options: [])
ctx.restoreGState()
// Thin light rim.
ctx.saveGState()
tile.addClip()
let rim = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
rim.lineWidth = 4
NSColor.white.withAlphaComponent(0.18).setStroke()
rim.stroke()
ctx.restoreGState()

// ---- Page with folded corner ---------------------------------------------------
let page = NSRect(x: 272, y: 196, width: 480, height: 624)
let d: CGFloat = 268     // fold size
let r: CGFloat = 16
let paperColor = rgb(0.985, 0.968, 0.925)
// Page outline: rounded rect minus the top-right triangle.
let pagePath = NSBezierPath()
pagePath.move(to: NSPoint(x: page.minX + r, y: page.minY))
pagePath.line(to: NSPoint(x: page.maxX - r, y: page.minY))
pagePath.appendArc(from: NSPoint(x: page.maxX, y: page.minY), to: NSPoint(x: page.maxX, y: page.minY + r), radius: r)
pagePath.line(to: NSPoint(x: page.maxX, y: page.maxY - d))
pagePath.line(to: NSPoint(x: page.maxX - d, y: page.maxY))
pagePath.line(to: NSPoint(x: page.minX + r, y: page.maxY))
pagePath.appendArc(from: NSPoint(x: page.minX, y: page.maxY), to: NSPoint(x: page.minX, y: page.maxY - r), radius: r)
pagePath.line(to: NSPoint(x: page.minX, y: page.minY + r))
pagePath.appendArc(from: NSPoint(x: page.minX, y: page.minY), to: NSPoint(x: page.minX + r, y: page.minY), radius: r)
pagePath.close()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(0.03, 0.07, 0.12, 0.45).cgColor)
paperColor.setFill()
pagePath.fill()
ctx.restoreGState()

// Text lines (typeset body), avoiding the flap region.
let ink = rgb(0.10, 0.13, 0.18)
let textX = page.minX + 78
func bar(_ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 22, _ c: NSColor = rgb(0.76, 0.77, 0.77)) {
    c.setFill()
    NSBezierPath(roundedRect: NSRect(x: textX, y: y, width: w, height: h), xRadius: h/2, yRadius: h/2).fill()
}
// Lines run under the flap, as on a real folded page (clipped to the notched page).
ctx.saveGState()
pagePath.addClip()
bar(718, 120, 30, ink.withAlphaComponent(0.88))   // bold run-in heading "Lemma 3.2."
bar(658, 322, 28)
bar(596, 322, 28)
// displayed formula: short, centred, set off by space (below the flap)
let dispW: CGFloat = 170
rgb(0.47, 0.52, 0.59).setFill()
NSBezierPath(roundedRect: NSRect(x: textX + 161 - dispW/2, y: 492, width: dispW, height: 30), xRadius: 15, yRadius: 15).fill()
bar(396, 322, 28)
bar(334, 290, 28)
bar(272, 196, 28)
ctx.restoreGState()

// ---- Flap shadow (on the page) then flap ------------------------------------
let A = NSPoint(x: page.maxX - d, y: page.maxY)      // top end of fold
let B = NSPoint(x: page.maxX, y: page.maxY - d)      // right end of fold
let C = NSPoint(x: page.maxX - d, y: page.maxY - d)  // reflected corner
let flap = NSBezierPath()
flap.move(to: A); flap.line(to: B)
// slightly rounded tip at C
flap.line(to: NSPoint(x: C.x + 18, y: C.y))
flap.curve(to: NSPoint(x: C.x, y: C.y + 18), controlPoint1: NSPoint(x: C.x + 4, y: C.y), controlPoint2: NSPoint(x: C.x, y: C.y + 4))
flap.close()

ctx.saveGState()
pagePath.addClip()
ctx.setShadow(offset: CGSize(width: -8, height: -14), blur: 26, color: rgb(0.05, 0.08, 0.12, 0.40).cgColor)
rgb(0.95, 0.85, 0.55).setFill()
flap.fill()
ctx.restoreGState()

ctx.saveGState()
flap.addClip()
// note-card amber, lighter near the crease
NSGradient(starting: rgb(0.99, 0.90, 0.60), ending: rgb(0.95, 0.80, 0.42))!
    .draw(from: NSPoint(x: (A.x + B.x)/2, y: (A.y + B.y)/2), to: C, options: [])
// "Lemma." typeset on the card, baseline parallel to the crease
let f = NSFont(name: "LMRoman10-Bold", size: 46)!
let str = NSAttributedString(string: "Lemma.", attributes: [.font: f, .foregroundColor: ink])
let tw = str.size().width
let n = CGPoint(x: 1/sqrt(2), y: 1/sqrt(2))          // unit normal from tip toward crease
let t: CGFloat = 100                                  // baseline distance from tip
ctx.translateBy(x: C.x + n.x * t, y: C.y + n.y * t)
ctx.rotate(by: -.pi / 4)
str.draw(at: NSPoint(x: -tw/2, y: 0))
ctx.restoreGState()
// crease highlight
let crease = NSBezierPath(); crease.move(to: A); crease.line(to: B)
crease.lineWidth = 3; NSColor.white.withAlphaComponent(0.7).setStroke(); crease.stroke()

// ---- Margin annotation: a hand-drawn square bracket beside the displayed formula ----
let pen = rgb(0.13, 0.27, 0.52)
let mx = page.minX + 34
let mark = NSBezierPath()
mark.move(to: NSPoint(x: mx + 22, y: 549))
mark.curve(to: NSPoint(x: mx + 2, y: 544), controlPoint1: NSPoint(x: mx + 14, y: 548), controlPoint2: NSPoint(x: mx + 6, y: 547))
mark.curve(to: NSPoint(x: mx - 2, y: 471), controlPoint1: NSPoint(x: mx + 2, y: 520), controlPoint2: NSPoint(x: mx - 3, y: 495))
mark.curve(to: NSPoint(x: mx + 24, y: 465), controlPoint1: NSPoint(x: mx + 6, y: 467), controlPoint2: NSPoint(x: mx + 15, y: 465))
mark.lineWidth = 15; mark.lineCapStyle = .round; mark.lineJoinStyle = .round
pen.setStroke(); mark.stroke()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
