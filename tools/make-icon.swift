// Draws the Lemma app icon: a sheet of paper with a yellow comment card
// carrying a typeset integral. Usage: swift make-icon.swift <fonts dir> <out.png>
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

// Squircle background: deep ink blue.
let inset: CGFloat = 100
let bg = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset), xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
NSColor(srgbRed: 0.36, green: 0.10, blue: 0.08, alpha: 1).setFill()
bg.fill()
ctx.restoreGState()
bg.addClip()
let grad = NSGradient(starting: NSColor(srgbRed: 0.62, green: 0.20, blue: 0.16, alpha: 1),
                      ending: NSColor(srgbRed: 0.33, green: 0.08, blue: 0.07, alpha: 1))!
grad.draw(in: bg, angle: -90)

// Paper sheet.
let paper = NSRect(x: 255, y: 190, width: 470, height: 620)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: NSColor.black.withAlphaComponent(0.4).cgColor)
NSColor(white: 0.985, alpha: 1).setFill()
NSBezierPath(roundedRect: paper, xRadius: 14, yRadius: 14).fill()
ctx.restoreGState()
// Text lines.
NSColor(white: 0.78, alpha: 1).setFill()
var y = paper.maxY - 90
for (i, w) in [330, 380, 360, 250, 370, 300, 340].enumerated() {
    NSBezierPath(roundedRect: NSRect(x: paper.minX + 50, y: y, width: CGFloat(w), height: 16), xRadius: 8, yRadius: 8).fill()
    y -= i == 3 ? 62 : 44
}

// Comment card.
let card = NSRect(x: 430, y: 250, width: 430, height: 290)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: NSColor.black.withAlphaComponent(0.35).cgColor)
NSColor(srgbRed: 0.985, green: 0.965, blue: 0.915, alpha: 1).setFill()
NSBezierPath(roundedRect: card, xRadius: 22, yRadius: 22).fill()
ctx.restoreGState()
ctx.saveGState()
NSBezierPath(roundedRect: card, xRadius: 22, yRadius: 22).addClip()
NSColor(srgbRed: 0.84, green: 0.62, blue: 0.12, alpha: 1).setFill()
NSRect(x: card.minX, y: card.minY, width: 22, height: card.height).fill()
ctx.restoreGState()

// The integral, in Latin Modern.
let ink = NSColor(srgbRed: 0.11, green: 0.10, blue: 0.09, alpha: 1)
func draw(_ s: String, font: String, size: CGFloat, at p: CGPoint) {
    let f = NSFont(name: font, size: size)!
    NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: ink]).draw(at: p)
}
draw("∫", font: "LMRoman10-Regular", size: 230, at: CGPoint(x: 520, y: 282))
draw("f", font: "LMRoman10-Italic", size: 140, at: CGPoint(x: 628, y: 330))
draw("dx", font: "LMRoman10-Italic", size: 120, at: CGPoint(x: 712, y: 340))

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
