// Icon proposal "glass-dessin": a frosted Liquid Glass comment bubble over a page of a paper;
// etched into the glass is a dessin d'enfant -- a small bipartite plane tree (black and white
// vertices) drawn on a Riemann sphere, its edges following great circles.
// Usage: swift make.swift <fontsDir> <out.png> [layout 0-3, default 2] [round|rect, default round]
// Default: the bubble itself is the glass Riemann sphere (round body + tail).
import AppKit
import CoreText
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png>\n", stderr); exit(2) }
if let urls = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: a[1]), includingPropertiesForKeys: nil).filter({ $0.pathExtension == "otf" }) {
    CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
}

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

// ---------- Layer 1: tile + page ----------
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
NSGradient(colors: [rgb(0.22, 0.62, 0.96), rgb(0.20, 0.40, 0.86), rgb(0.27, 0.24, 0.72)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: tile, angle: -60)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 330, y: 900), radius: 0, toCenter: NSPoint(x: 330, y: 900), radius: 560, options: [])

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

let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let sceneCI = CIImage(cgImage: scene)
let blurred = sceneCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 24]).cropped(to: sceneCI.extent)
let blurCG = ci.createCGImage(blurred, from: sceneCI.extent)!

// ---------- Layer 2: glass bubble ----------
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext
tile.addClip()

let round = a.count > 4 ? a[4] != "rect" : true
let bub = round ? NSRect(x: 612 - 254, y: 468 - 254, width: 508, height: 508) : NSRect(x: 350, y: 220, width: 520, height: 400)
let Rb = bub.width / 2
func bubblePath() -> CGPath {
    if round {
        let C = CGPoint(x: bub.midX, y: bub.midY)
        func on(_ deg: CGFloat) -> CGPoint { CGPoint(x: C.x + Rb * cos(deg * .pi / 180), y: C.y + Rb * sin(deg * .pi / 180)) }
        let body = CGPath(ellipseIn: bub, transform: nil)
        let tail = CGMutablePath()
        // tail at the lower left, pointing back at the page it annotates
        let p0 = on(208), p1 = on(250), tip = CGPoint(x: 318, y: 156)
        tail.move(to: C)
        tail.addLine(to: p0)
        tail.addCurve(to: tip, control1: CGPoint(x: p0.x + 2, y: p0.y - 80), control2: CGPoint(x: tip.x + 34, y: tip.y + 50))
        tail.addCurve(to: p1, control1: CGPoint(x: tip.x + 80, y: tip.y + 4), control2: CGPoint(x: p1.x - 50, y: p1.y - 36))
        tail.closeSubpath()
        return body.union(tail)
    }
    let r: CGFloat = 150
    let body = CGPath(roundedRect: bub, cornerWidth: r, cornerHeight: r, transform: nil)
    let tail = CGMutablePath()
    tail.move(to: CGPoint(x: bub.minX + 60, y: bub.minY + 130))
    tail.addCurve(to: CGPoint(x: bub.minX + 4, y: bub.minY - 76),
                  control1: CGPoint(x: bub.minX + 70, y: bub.minY + 10),
                  control2: CGPoint(x: bub.minX + 44, y: bub.minY - 40))
    tail.addCurve(to: CGPoint(x: bub.minX + 240, y: bub.minY + 30),
                  control1: CGPoint(x: bub.minX + 90, y: bub.minY - 46),
                  control2: CGPoint(x: bub.minX + 170, y: bub.minY - 6))
    tail.closeSubpath()
    return body.union(tail)
}
let bubbleCG = bubblePath()
let bubble = NSBezierPath(cgPath: bubbleCG)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: rgb(0.04, 0.06, 0.28, 0.45).cgColor)
rgb(0.5, 0.6, 0.9, 1).setFill()
bubble.fill()
ctx.restoreGState()

ctx.saveGState()
bubble.addClip()
let c = CGPoint(x: bub.midX, y: bub.midY)
let mag: CGFloat = round ? 1.18 : 1.12
ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: mag, y: mag); ctx.translateBy(x: -c.x, y: -c.y)
ctx.draw(blurCG, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()

ctx.saveGState()
bubble.addClip()
NSColor.white.withAlphaComponent(round ? 0.52 : 0.62).setFill()
bubble.fill()
if round {
    // volume: clear in the middle, a cool cobalt body tint toward the limb (lower right heavier)
    NSGradient(colors: [rgb(0.30, 0.42, 0.90, 0.0), rgb(0.30, 0.42, 0.90, 0.0), rgb(0.26, 0.34, 0.84, 0.42)],
               atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
        .draw(fromCenter: NSPoint(x: c.x - 50, y: c.y + 60), radius: 0, toCenter: NSPoint(x: c.x - 10, y: c.y + 10), radius: Rb + 10, options: [.drawsAfterEndingLocation])
}
NSGradient(colors: [NSColor.white.withAlphaComponent(round ? 0.22 : 0.45), NSColor.white.withAlphaComponent(0.0)],
           atLocations: [0, 1], colorSpace: .sRGB)!
    .draw(in: NSRect(x: bub.minX, y: bub.midY, width: bub.width, height: bub.height/2), angle: -90)
let off: CGFloat = 4000
ctx.saveGState()
ctx.translateBy(x: off, y: 0)
ctx.addPath(bubbleCG)
ctx.setLineWidth(22)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 26, color: NSColor.white.withAlphaComponent(0.75).cgColor)
ctx.strokePath()
ctx.restoreGState()
if round {
    // caustic: light focused through the sphere pools as a bright crescent inside the lower-right limb
    ctx.saveGState()
    ctx.translateBy(x: off, y: 0)
    let cr = CGMutablePath()
    cr.addArc(center: c, radius: Rb - 34, startAngle: -78 * .pi / 180, endAngle: 8 * .pi / 180, clockwise: false)
    ctx.addPath(cr); ctx.setLineWidth(26); ctx.setLineCap(.round)
    ctx.setShadow(offset: CGSize(width: -off, height: 0), blur: 22, color: NSColor.white.withAlphaComponent(0.9).cgColor)
    ctx.strokePath()
    ctx.restoreGState()
    // specular: a soft tilted ellipse on the upper-left shoulder
    ctx.saveGState()
    ctx.translateBy(x: c.x - 120, y: c.y + 150); ctx.rotate(by: 38 * .pi / 180)
    let hl = CGRect(x: -95, y: -42, width: 190, height: 84)
    ctx.addEllipse(in: hl); ctx.clip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.85), NSColor.white.withAlphaComponent(0.0)])!
        .draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: 95, options: [])
    ctx.restoreGState()
    ctx.saveGState()
    let arc = CGMutablePath()
    arc.addArc(center: c, radius: Rb - 22, startAngle: 112 * .pi / 180, endAngle: 168 * .pi / 180, clockwise: false)
    ctx.addPath(arc); ctx.setLineWidth(14); ctx.setLineCap(.round)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.8).cgColor)
    ctx.setShadow(offset: .zero, blur: 10, color: NSColor.white.cgColor)
    ctx.strokePath()
    ctx.restoreGState()
} else {
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.55), NSColor.white.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: bub.minX + 130, y: bub.maxY - 40), radius: 0,
              toCenter: NSPoint(x: bub.minX + 130, y: bub.maxY - 40), radius: 170, options: [])
}
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bubbleCG)
ctx.setLineWidth(7)
ctx.replacePathWithStrokedPath()
ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.25), NSColor.white.withAlphaComponent(0.6)],
           atLocations: [0, 0.6, 1], colorSpace: .sRGB)!
    .draw(in: NSRect(x: bub.minX - 40, y: bub.minY - 60, width: bub.width + 80, height: bub.height + 100), angle: -90)
ctx.restoreGState()

// ---------- The dessin d'enfant on a Riemann sphere ----------
struct V3 { var x, y, z: CGFloat }
func norm(_ v: V3) -> V3 { let l = sqrt(v.x*v.x + v.y*v.y + v.z*v.z); return V3(x: v.x/l, y: v.y/l, z: v.z/l) }
let tilt: CGFloat = 16 * .pi / 180          // north pole tipped toward the viewer
func sph(_ lonDeg: CGFloat, _ latDeg: CGFloat) -> V3 {
    let lo = lonDeg * .pi / 180, la = latDeg * .pi / 180
    let p = V3(x: sin(lo) * cos(la), y: sin(la), z: cos(lo) * cos(la))
    // rotate about x by tilt
    return V3(x: p.x, y: p.y * cos(tilt) - p.z * sin(tilt), z: p.y * sin(tilt) + p.z * cos(tilt))
}
let sc = round ? CGPoint(x: bub.midX, y: bub.midY) : CGPoint(x: bub.midX + 6, y: bub.midY + 2)   // sphere centre
let R: CGFloat = round ? Rb - 14 : 196
func proj(_ v: V3) -> CGPoint { CGPoint(x: sc.x + v.x * R, y: sc.y + v.y * R) }
func slerp(_ p: V3, _ q: V3, _ t: CGFloat) -> V3 {
    let d = max(-1, min(1, p.x*q.x + p.y*q.y + p.z*q.z)); let w = acos(d)
    if w < 1e-5 { return p }
    let s0 = sin((1 - t) * w) / sin(w), s1 = sin(t * w) / sin(w)
    return V3(x: p.x*s0 + q.x*s1, y: p.y*s0 + q.y*s1, z: p.z*s0 + q.z*s1)
}

// Bipartite plane tree: edges are (black, white) pairs, so no edge can join two like vertices.
let variant = a.count > 3 ? Int(a[3]) ?? 2 : 2
let layouts: [([V3], [V3], [(Int, Int)])] = [
    // 0: star with a curling branch
    ([sph(-22, -14), sph(30, 40)], [sph(-66, 22), sph(-48, -48), sph(36, -6), sph(-14, 52)], [(0, 0), (0, 1), (0, 2), (1, 2), (1, 3)]),
    // 1: degree-3 black, degree-2 white hub, long tail
    ([sph(-30, 10), sph(44, -30)], [sph(-62, 46), sph(-60, -34), sph(14, 2), sph(66, 22)], [(0, 0), (0, 1), (0, 2), (1, 2), (1, 3)]),
    // 2: white hub of degree 3
    ([sph(-58, 30), sph(-34, -42), sph(50, 6)], [sph(-6, -2), sph(60, 52), sph(70, -40)], [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2)]),
    // 3: a path with a degree-2 white
    ([sph(-40, 8), sph(50, 30)], [sph(20, -10), sph(-62, 46), sph(64, -30)], [(0, 0), (0, 1), (1, 0), (1, 2)]),
]
let (black0, white0, edges) = layouts[variant]
let ink = rgb(0.10, 0.13, 0.36)
let edgeW: CGFloat = 30
let vR: CGFloat = 44
let ringW: CGFloat = 15
// Keep every vertex disc clear of the glass rim: slide it toward the sphere's centre (same
// screen direction) until centre distance + foreshortened radius <= Rb - 18.
func keepInside(_ v: V3) -> V3 {
    let limit = (round ? Rb : 999) - 18
    var rho = hypot(v.x, v.y)
    let dir = (v.x / rho, v.y / rho)
    func extent(_ r: CGFloat) -> CGFloat { r * R + vR * (0.72 + 0.28 * sqrt(max(0, 1 - r*r))) }
    while extent(rho) > limit { rho -= 0.002 }
    return V3(x: dir.0 * rho, y: dir.1 * rho, z: sqrt(1 - rho*rho))
}
let black = black0.map(keepInside), white = white0.map(keepInside)
for v in black + white { print("vertex extent", Int(hypot(v.x, v.y) * R + vR * (0.72 + 0.28 * v.z)), "rim", Int(Rb)) }


// faint sphere: limb + equator (context, very light) -- only for the rect card
if !round {
ctx.saveGState()
ctx.setStrokeColor(rgb(0.25, 0.32, 0.62, 0.16).cgColor)
ctx.setLineWidth(5)
let eq = CGMutablePath()
for i in 0...120 {
    let p = proj(sph(CGFloat(i) * 3 - 180, 0))
    if sph(CGFloat(i) * 3 - 180, 0).z < 0 { continue }
    if eq.isEmpty { eq.move(to: p) } else { eq.addLine(to: p) }
}
ctx.addPath(eq); ctx.strokePath()
ctx.addEllipse(in: CGRect(x: sc.x - R, y: sc.y - R, width: 2*R, height: 2*R)); ctx.strokePath()
ctx.restoreGState()
}

let edgePath = CGMutablePath()
for (b, w) in edges {
    let p = black[b], q = white[w]
    edgePath.move(to: proj(p))
    for i in 1...48 { edgePath.addLine(to: proj(norm(slerp(p, q, CGFloat(i) / 48)))) }
}
// etched: a thin bright lip below each stroke, then ink
ctx.saveGState()
ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 3, color: NSColor.white.withAlphaComponent(0.9).cgColor)
ctx.addPath(edgePath); ctx.setLineWidth(edgeW); ctx.setStrokeColor(ink.cgColor); ctx.strokePath()
ctx.restoreGState()

// vertex as a small disc lying on the sphere (foreshortened toward the limb)
func discPath(_ v: V3, _ rad: CGFloat) -> CGPath {
    let p = proj(v)
    let ang = atan2(v.y, v.x)
    var t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: ang).scaledBy(x: 0.72 + 0.28 * v.z, y: 1)
    return CGPath(ellipseIn: CGRect(x: -rad, y: -rad, width: 2*rad, height: 2*rad), transform: &t)
}
for v in black {
    let d = discPath(v, vR)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 4, color: NSColor.white.withAlphaComponent(0.9).cgColor)
    ctx.addPath(d); ctx.setFillColor(ink.cgColor); ctx.fillPath()
    ctx.restoreGState()
}
for v in white {
    let d = discPath(v, vR)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 10, color: NSColor.white.withAlphaComponent(0.9).cgColor)
    ctx.addPath(d); ctx.setFillColor(NSColor.white.cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(discPath(v, vR - ringW/2)); ctx.setLineWidth(ringW); ctx.setStrokeColor(ink.cgColor); ctx.strokePath()
    ctx.restoreGState()
}

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
