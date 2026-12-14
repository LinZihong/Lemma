// Preview sheet: 1024 downscaled + 64/32/16 magnified with nearest-neighbour on light and dark.
// Usage: swift preview.swift <dir> <out.png>
import AppKit
let d = CommandLine.arguments[1]
func img(_ n: String) -> NSImage { NSImage(contentsOfFile: d + "/" + n)! }
let W = 1400, H = 900
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let g = NSGraphicsContext.current!
NSColor(white: 0.96, alpha: 1).setFill(); NSRect(x: 0, y: 450, width: W, height: 450).fill()
NSColor(white: 0.13, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: 450).fill()
for (row, y) in [(0, 470), (1, 20)] {
    _ = row
    g.imageInterpolation = .high
    img("icon-1024.png").draw(in: NSRect(x: 20, y: y, width: 410, height: 410))
    g.imageInterpolation = .none
    img("icon-64.png").draw(in: NSRect(x: 450, y: y + 25, width: 384, height: 384))   // 6x
    img("icon-32.png").draw(in: NSRect(x: 850, y: y + 89, width: 256, height: 256))   // 8x
    img("icon-16.png").draw(in: NSRect(x: 1120, y: y + 153, width: 128, height: 128)) // 8x
    // actual size
    img("icon-32.png").draw(in: NSRect(x: 1290, y: y + 200, width: 32, height: 32))
    img("icon-16.png").draw(in: NSRect(x: 1340, y: y + 208, width: 16, height: 16))
}
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
