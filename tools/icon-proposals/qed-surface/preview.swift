// preview.swift <out.png> <prefix>...  : contact sheet per prefix: 256 view, 64, 32 & 16 (1x and 4x nearest), light+dark
import AppKit
let a = CommandLine.arguments
let prefixes = Array(a.dropFirst(2))
let colW: CGFloat = 300, H: CGFloat = 640
let W = colW * CGFloat(prefixes.count)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
NSColor(white: 0.96, alpha: 1).setFill(); NSRect(x: 0, y: H/2, width: W, height: H/2).fill()
NSColor(white: 0.13, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H/2).fill()
for (i, p) in prefixes.enumerated() {
    let x0 = CGFloat(i) * colW
    let big = NSImage(contentsOfFile: p + "-1024.png")!
    big.draw(in: NSRect(x: x0 + 22, y: H - 266, width: 256, height: 256))
    NSString(string: (p as NSString).lastPathComponent).draw(at: NSPoint(x: x0 + 10, y: H - 20), withAttributes: [.font: NSFont.systemFont(ofSize: 11)])
    for (row, y) in [(0, H/2 + 20), (1, 20)] {
        _ = row
        let i64 = NSImage(contentsOfFile: p + "-64.png")!
        let i32 = NSImage(contentsOfFile: p + "-32.png")!
        let i16 = NSImage(contentsOfFile: p + "-16.png")!
        i64.draw(in: NSRect(x: x0 + 10, y: y + 30, width: 64, height: 64))
        i32.draw(in: NSRect(x: x0 + 84, y: y + 46, width: 32, height: 32))
        i16.draw(in: NSRect(x: x0 + 124, y: y + 54, width: 16, height: 16))
        ctx.interpolationQuality = .none
        i32.draw(in: NSRect(x: x0 + 150, y: y, width: 128, height: 128))
        ctx.interpolationQuality = .default
        if y < H/2 { ctx.interpolationQuality = .none; i16.draw(in: NSRect(x: x0 + 150, y: y + 140, width: 128, height: 128)); ctx.interpolationQuality = .default }
    }
}
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
