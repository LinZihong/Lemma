// imgdiff <new.png> <base.png> [base2.png] [-o diff.png]: compares a snapshot with the same
// snapshot from a base build, pixel by pixel.
// With a second base run, a pixel counts as changed only if the new snapshot differs from both
// base runs there: what already differs between two runs of the same build (a caret's blink, a
// window that happened to be key) is noise, not a change.
// A pixel differs when a channel moves by more than 2 (of 255), unless the same drawing is there
// a fraction of a pixel away (see `distance`): two runs of one build may place a card that much apart.
// Prints "same", "thin lines only: …" (exit status 0; see below), or how many pixels changed, where (bounding box from the top left) and by how
// much at most. With -o, writes the changed pixels in red over a faded copy of the new snapshot.
// Exit status: 0 same (or thin lines only), 1 changed, 2 unreadable or of different sizes.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Bitmap { let w: Int, h: Int; var px: [UInt8] }

func load(_ path: String) -> Bitmap? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    var bm = Bitmap(w: img.width, h: img.height, px: [UInt8](repeating: 0, count: img.width * img.height * 4))
    let ok = bm.px.withUnsafeMutableBytes { buf -> Bool in
        guard let ctx = context(buf.baseAddress, bm.w, bm.h) else { return false }
        // A bitmap context keeps the image's top row first in memory.
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: bm.w, height: bm.h))
        return true
    }
    return ok ? bm : nil
}

func context(_ data: UnsafeMutableRawPointer?, _ w: Int, _ h: Int) -> CGContext? {
    CGContext(data: data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

func delta(_ a: Bitmap, _ b: Bitmap, _ p: Int, _ q: Int) -> Int {
    var d = 0
    for c in 0..<4 { d = max(d, abs(Int(a.px[p * 4 + c]) - Int(b.px[q * 4 + c]))) }
    return d
}

/// How far pixel (x, y) of `a` is from `b`: exact where it is, or a looser match against a
/// neighbour within `reach` pixels, so that the same drawing a fraction of a pixel away
/// (anti-aliased differently) is not a change, while anything moved further, recoloured,
/// added or missing still is.
func distance(_ a: Bitmap, _ b: Bitmap, _ x: Int, _ y: Int) -> Int {
    let p = y * a.w + x
    let here = delta(a, b, p, p)
    if here <= tolerance { return here }
    var best = Int.max
    for dy in -reach...reach {
        for dx in -reach...reach {
            let nx = x + dx, ny = y + dy
            guard nx >= 0, ny >= 0, nx < a.w, ny < a.h else { continue }
            best = min(best, delta(a, b, p, ny * a.w + nx))
        }
    }
    return best <= nearTolerance ? 0 : here
}

let tolerance = 2        // a channel moving by this much (of 255) is the same colour
let reach = 1            // pixels: how far the same drawing may have moved
let nearTolerance = 64   // how close a neighbour must be to count as the same drawing moved

var paths: [String] = [], out: String?
var it = CommandLine.arguments.dropFirst().makeIterator()
while let a = it.next() { if a == "-o" { out = it.next() } else { paths.append(a) } }
guard paths.count >= 2 else { print("usage: imgdiff new.png base.png [base2.png] [-o diff.png]"); exit(2) }
let images = paths.map(load)
guard let new = images[0], let base = images[1] else { print("unreadable"); exit(2) }
let base2 = paths.count > 2 ? images[2] : nil
for b in [base, base2].compactMap({ $0 }) where b.w != new.w || b.h != new.h {
    print("size \(b.w)x\(b.h) -> \(new.w)x\(new.h)"); exit(2)
}

var changed = [Bool](repeating: false, count: new.w * new.h)
var count = 0, maxDelta = 0
var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
for y in 0..<new.h {
    for x in 0..<new.w {
        let p = y * new.w + x
        var d = distance(new, base, x, y)
        if let base2, d > tolerance { d = min(d, distance(new, base2, x, y)) }
        guard d > tolerance else { continue }
        changed[p] = true; count += 1; maxDelta = max(maxDelta, d)
        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
    }
}
if count == 0 { print("same"); exit(0) }
// Lines one or two pixels thick are left out of the verdict: a card's backing one pixel taller in
// one run than the next draws exactly that. Changed pixels up to 2 px apart are joined into
// regions; a region counts only if it is more than 2 px tall and wide, as anything you could see
// is (an icon, a card, a line of text moved).
var region = [Int](repeating: -1, count: new.w * new.h)
var solid = 0, regions = 0
for start in 0..<(new.w * new.h) where changed[start] && region[start] < 0 {
    var stack = [start], members = 0
    var x0 = Int.max, y0 = Int.max, x1 = -1, y1 = -1
    region[start] = regions
    while let p = stack.popLast() {
        members += 1
        let x = p % new.w, y = p / new.w
        x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        for dy in -2...2 {
            for dx in -2...2 {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, ny >= 0, nx < new.w, ny < new.h else { continue }
                let q = ny * new.w + nx
                if changed[q] && region[q] < 0 { region[q] = regions; stack.append(q) }
            }
        }
    }
    if x1 - x0 + 1 > 2 && y1 - y0 + 1 > 2 { solid += members }
    regions += 1
}
let share = Double(count) / Double(new.w * new.h) * 100
let summary = String(format: "%d px (%.3f%%) in %d,%d %dx%d, max delta %d", count, share, minX, minY, maxX - minX + 1, maxY - minY + 1, maxDelta)
print(solid == 0 ? "thin lines only: " + summary : summary)

if let out {
    var px = new.px
    for p in 0..<(new.w * new.h) {
        let i = p * 4
        if changed[p] { px[i] = 255; px[i + 1] = 0; px[i + 2] = 0; px[i + 3] = 255 }
        else { for c in 0..<3 { px[i + c] = UInt8(255 - (255 - Int(px[i + c])) / 4) } }
    }
    px.withUnsafeMutableBytes { buf in
        guard let ctx = context(buf.baseAddress, new.w, new.h), let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}
exit(solid == 0 ? 0 : 1)
