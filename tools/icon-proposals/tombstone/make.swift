// Lemma icon proposal "tombstone": the end of a proof on a midnight-navy glass tile.
// An oversized gilded Halmos square (QED) ends the last paragraph; the text wraps around it.
// Usage: swift make.swift <fontsDir> <out.png>
import AppKit
import CoreText

let a = CommandLine.arguments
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
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }

// ---- Tile ----
let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
c(0.06, 0.09, 0.19).setFill(); tile.fill()
ctx.restoreGState()

ctx.saveGState()
tile.addClip()
NSGradient(starting: c(0.16, 0.23, 0.42), ending: c(0.04, 0.06, 0.15))!.draw(in: tile, angle: -90)
// soft radial glow behind the hero
let glow = NSGradient(colors: [c(0.30, 0.40, 0.65, 0.35), c(0.30, 0.40, 0.65, 0.0)])!
glow.draw(fromCenter: NSPoint(x: 676, y: 380), radius: 0, toCenter: NSPoint(x: 676, y: 380), radius: 380, options: [])

// ---- "Proof. ......... ∎" ----
let paperC = c(0.975, 0.955, 0.905)
let bar = c(0.40, 0.48, 0.68, 0.80)   // frosted-glass text: tonal, so Proof. and the ∎ lead
let left: CGFloat = 214, right: CGFloat = 810
let barH: CGFloat = 40, pitch: CGFloat = 126, base: CGFloat = 268
func pill(_ r: NSRect) { NSBezierPath(roundedRect: r, xRadius: r.height/2, yRadius: r.height/2).fill() }

// The tombstone spans the last three lines; the paragraph wraps around it.
let q = NSRect(x: right - 276, y: base, width: 276, height: 2*pitch + barH + 6)
let gap: CGFloat = 52

// first line: italic "Proof." in Latin Modern, then text
let font = NSFont(name: "LMRoman10-Italic", size: 124) ?? NSFont.systemFont(ofSize: 124)
let proof = NSAttributedString(string: "Proof.", attributes: [.font: font, .foregroundColor: paperC])
let line4 = base + 3*pitch
proof.draw(at: NSPoint(x: left - 6, y: line4 - font.descender * -1 + 0 - 4))
let pw = proof.size().width
bar.setFill()
pill(NSRect(x: left + pw + 34, y: line4, width: right - (left + pw + 34), height: barH))
pill(NSRect(x: left, y: base + 2*pitch, width: q.minX - gap - left, height: barH))
pill(NSRect(x: left, y: base + 1*pitch, width: q.minX - gap - left, height: barH))
pill(NSRect(x: left, y: base, width: 150, height: barH))

let qr: CGFloat = 16
let slab = NSBezierPath(roundedRect: q, xRadius: qr, yRadius: qr)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 32, color: NSColor.black.withAlphaComponent(0.55).cgColor)
c(0.88, 0.64, 0.20).setFill(); slab.fill()
ctx.restoreGState()
ctx.saveGState(); slab.addClip()
NSGradient(starting: c(0.99, 0.80, 0.40), ending: c(0.80, 0.53, 0.13))!.draw(in: q, angle: -90)
// glass: soft specular bloom at the upper-left, light edge on top, deeper edge below
let spec = NSGradient(colors: [NSColor.white.withAlphaComponent(0.38), NSColor.white.withAlphaComponent(0.0)])!
spec.draw(fromCenter: NSPoint(x: q.minX + 40, y: q.maxY - 30), radius: 0,
          toCenter: NSPoint(x: q.minX + 40, y: q.maxY - 30), radius: q.width * 0.95, options: [])
NSGradient(colors: [c(0.45, 0.25, 0.02, 0.0), c(0.45, 0.25, 0.02, 0.28)])!
    .draw(in: NSRect(x: q.minX, y: q.minY, width: q.width, height: 40), angle: -90)
let rim = NSBezierPath(roundedRect: q.insetBy(dx: 2, dy: 2), xRadius: qr-2, yRadius: qr-2)
// rim light that fades from the top edge down the sides
ctx.saveGState()
ctx.addPath(rim.cgPath); ctx.setLineWidth(4); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.55), NSColor.white.withAlphaComponent(0.0)])!
    .draw(in: NSRect(x: q.minX, y: q.midY - 40, width: q.width, height: q.height/2 + 40), angle: -90)
ctx.restoreGState()
ctx.restoreGState()

ctx.restoreGState()

// tile rim highlight
ctx.saveGState(); tile.addClip()
let hl = NSBezierPath(roundedRect: tileRect.insetBy(dx: 1.5, dy: 1.5), xRadius: 184, yRadius: 184)
hl.lineWidth = 3; NSColor.white.withAlphaComponent(0.16).setStroke(); hl.stroke()
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
