// Icon proposal "glass-gaussbonnet": Gauss–Bonnet made visual.
// A Liquid Glass sphere floats over a page of a paper (the Glass §6 scene). On its front face
// a luminous amber geodesic triangle, its three angles marked; the three great circles that
// carry its sides run on around the sphere (faint, and fainter still on the far side, seen
// through the glass), the picture behind Girard's proof that angle excess = area.
// Usage: swift make.swift <fontsDir> <out.png>   (fontsDir is accepted for parity with the other
// proposals but unused: the bundled Latin Modern has no Greek, so the icon carries no text.)
import AppKit
import CoreText
import CoreImage

let a = CommandLine.arguments
guard a.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png>\n", stderr); exit(2) }

let S: CGFloat = 1024
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                     bytesPerRow: 0, bitsPerPixel: 0)!
}
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: al) }
func cg(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> CGColor { rgb(r, g, b, al).cgColor }

let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)

// ---------------- Sphere geometry ----------------
struct V { var x, y, z: CGFloat }
func + (p: V, q: V) -> V { V(x: p.x+q.x, y: p.y+q.y, z: p.z+q.z) }
func - (p: V, q: V) -> V { V(x: p.x-q.x, y: p.y-q.y, z: p.z-q.z) }
func * (s: CGFloat, p: V) -> V { V(x: s*p.x, y: s*p.y, z: s*p.z) }
func dot(_ p: V, _ q: V) -> CGFloat { p.x*q.x + p.y*q.y + p.z*q.z }
func cross(_ p: V, _ q: V) -> V { V(x: p.y*q.z - p.z*q.y, y: p.z*q.x - p.x*q.z, z: p.x*q.y - p.y*q.x) }
func norm(_ p: V) -> V { (1 / sqrt(dot(p, p))) * p }

let C = CGPoint(x: 560, y: 450)     // sphere centre on the canvas
let R: CGFloat = 308                // sphere radius
func proj(_ p: V) -> CGPoint { CGPoint(x: C.x + R*p.x, y: C.y + R*p.y) }

// Triangle vertices: polar angle t from an axis, azimuth f; then the axis is tilted toward
// the viewer's upper-left so the triangle sits slightly off-centre, like a real object.
func onCap(_ t: CGFloat, _ f: CGFloat) -> V {
    let tr = t * .pi/180, fr = f * .pi/180
    return V(x: sin(tr)*cos(fr), y: sin(tr)*sin(fr), z: cos(tr))
}
let axis = norm(V(x: -0.10, y: 0.10, z: 1))
// rotation taking (0,0,1) to axis
func toAxis(_ p: V) -> V {
    let z = V(x: 0, y: 0, z: 1)
    let k = cross(z, axis); let s = sqrt(dot(k, k)); let c0 = dot(z, axis)
    if s < 1e-9 { return p }
    let kn = (1/s) * k
    // Rodrigues
    return c0 * p + s * cross(kn, p) + (1 - c0) * dot(kn, p) * kn
}
let A = toAxis(onCap(47, 94))     // top
let B = toAxis(onCap(49, 212))    // lower left
let Cv = toAxis(onCap(45, 333))   // lower right

func slerp(_ p: V, _ q: V, _ t: CGFloat) -> V {
    let om = acos(max(-1, min(1, dot(p, q))))
    return norm((sin((1-t)*om)/sin(om)) * p + (sin(t*om)/sin(om)) * q)
}
func arcPoints(_ p: V, _ q: V, _ n: Int = 96) -> [V] { (0...n).map { slerp(p, q, CGFloat($0)/CGFloat(n)) } }

// Full great circle through p, q (sampled), split into front (z>0) and back runs.
func greatCircle(_ p: V, _ q: V, _ n: Int = 720) -> (front: [[CGPoint]], back: [[CGPoint]]) {
    let nrm = norm(cross(p, q)); let u = p; let w = cross(nrm, u)
    var front: [[CGPoint]] = [], back: [[CGPoint]] = []
    var cur: [CGPoint] = []; var curFront: Bool? = nil
    for i in 0...n {
        let t = CGFloat(i)/CGFloat(n) * 2 * .pi
        let v = cos(t)*u + sin(t)*w
        let f = v.z >= 0
        if curFront != f {
            if let cf = curFront, cur.count > 1 { if cf { front.append(cur) } else { back.append(cur) } }
            cur = cur.last.map { [$0] } ?? []
            curFront = f
        }
        cur.append(proj(v))
    }
    if let cf = curFront, cur.count > 1 { if cf { front.append(cur) } else { back.append(cur) } }
    return (front, back)
}
func polyPath(_ pts: [CGPoint], close: Bool = false) -> CGPath {
    let p = CGMutablePath(); p.addLines(between: pts); if close { p.closeSubpath() }; return p
}

// Spherical triangle outline.
let triPts = (arcPoints(A, B) + arcPoints(B, Cv).dropFirst() + arcPoints(Cv, A).dropFirst()).map(proj)
let triPath = polyPath(triPts, close: true)

// Angle mark at vertex v between directions to p and q: a small circle of geodesic radius e.
func angleSector(_ v: V, _ p: V, _ q: V, _ e: CGFloat) -> (arc: [CGPoint], wedge: CGPath) {
    let tp = norm(p - dot(p, v) * v), tq = norm(q - dot(q, v) * v)
    let u = tp; let w = norm(tq - dot(tq, u) * u)
    let phi = acos(max(-1, min(1, dot(tp, tq))))
    var arc: [CGPoint] = []
    for i in 0...48 {
        let th = phi * CGFloat(i)/48
        let d = cos(th)*u + sin(th)*w
        arc.append(proj(cos(e)*v + sin(e)*d))
    }
    let wedge = CGMutablePath(); wedge.move(to: proj(v)); wedge.addLines(between: arc); wedge.closeSubpath()
    return (arc, wedge)
}

func paintScene(_ area: NSBezierPath) {
    NSGradient(colors: [rgb(0.22, 0.62, 0.96), rgb(0.20, 0.40, 0.86), rgb(0.27, 0.24, 0.72)],
               atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: area, angle: -60)
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 330, y: 900), radius: 0, toCenter: NSPoint(x: 330, y: 900), radius: 560, options: [])

    // The page, tilted, upper-left, mostly behind the sphere.
    let pageW: CGFloat = 400, pageH: CGFloat = 530
    ctx.saveGState()
    ctx.translateBy(x: 390, y: 612)
    ctx.rotate(by: 7 * .pi / 180)
    let page = NSRect(x: -pageW/2, y: -pageH/2, width: pageW, height: pageH)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(0.05, 0.08, 0.30, 0.45).cgColor)
    rgb(0.99, 0.99, 1.0).setFill()
    NSBezierPath(roundedRect: page, xRadius: 18, yRadius: 18).fill()
    ctx.restoreGState()
    rgb(0.20, 0.25, 0.42).setFill()
    NSBezierPath(roundedRect: NSRect(x: page.minX + 46, y: page.maxY - 96, width: 190, height: 26), xRadius: 13, yRadius: 13).fill()
    rgb(0.74, 0.77, 0.86).setFill()
    var ly = page.maxY - 152
    for (i, w) in [300, 270, 295, 180, 290, 260, 280, 200, 270].enumerated() {
        NSBezierPath(roundedRect: NSRect(x: page.minX + 46, y: ly, width: CGFloat(w), height: 18), xRadius: 9, yRadius: 9).fill()
        ly -= i == 3 ? 62 : 42
    }
    ctx.restoreGState()
}

// ---------------- Layer 1: tile + page (the scene the glass refracts) ----------------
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
paintScene(tile)
ctx.restoreGState()

NSGraphicsContext.current = nil

// The scene the glass refracts: same picture, full-bleed (no squircle margin to sample).
let refrRep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: refrRep)
ctx = NSGraphicsContext.current!.cgContext
paintScene(NSBezierPath(rect: NSRect(x: 0, y: 0, width: S, height: S)))
NSGraphicsContext.current = nil
let scene = refrRep.cgImage!

let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let sceneCI = CIImage(cgImage: scene)
let blurred = sceneCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 34]).cropped(to: sceneCI.extent)
let blurCG = ci.createCGImage(blurred, from: sceneCI.extent)!

// Window reflection (upper-left crescent), painted offscreen and blurred so its inner edge
// feathers into the glass instead of reading as a cut-out.
let crRep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: crRep)
let cc = NSGraphicsContext.current!.cgContext
let outer = CGPath(ellipseIn: CGRect(x: C.x - R*0.99, y: C.y - R*0.99, width: 1.98*R, height: 1.98*R), transform: nil)
let inner = CGPath(ellipseIn: CGRect(x: C.x - R*0.92 + 34, y: C.y - R*0.92 - 40, width: 1.84*R, height: 1.84*R), transform: nil)
let cres = CGMutablePath(); cres.addPath(outer); cres.addPath(inner)
cc.addPath(cres); cc.clip(using: .evenOdd)
let crG = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors:
    [cg(1, 1, 1, 0.70), cg(1, 1, 1, 0.0)] as CFArray, locations: [0, 1])!
cc.drawLinearGradient(crG, start: CGPoint(x: C.x - R*0.6, y: C.y + R*0.7), end: CGPoint(x: C.x + R*0.2, y: C.y - R*0.1), options: [.drawsBeforeStartLocation])
NSGraphicsContext.current = nil
let crCI = CIImage(cgImage: crRep.cgImage!)
let crBlur = ci.createCGImage(crCI.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 12]).cropped(to: crCI.extent), from: crCI.extent)!

// ---------------- Layer 2: the glass sphere ----------------
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
ctx = NSGraphicsContext.current!.cgContext
tile.addClip()

let ball = CGPath(ellipseIn: CGRect(x: C.x - R, y: C.y - R, width: 2*R, height: 2*R), transform: nil)

// Shadow cast down-right onto the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 18, height: -30), blur: 60, color: cg(0.03, 0.05, 0.26, 0.55))
ctx.addPath(ball); ctx.setFillColor(cg(0.3, 0.4, 0.8)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(ball); ctx.clip()
// Refraction: a ball lens shows the scene behind it inverted and magnified.
ctx.saveGState()
ctx.translateBy(x: C.x, y: C.y); ctx.scaleBy(x: -1.12, y: -1.12); ctx.translateBy(x: -C.x, y: -C.y)
ctx.draw(blurCG, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()
// Cool frost.
ctx.setFillColor(cg(0.86, 0.92, 1.0, 0.30)); ctx.addPath(ball); ctx.fillPath()

// The far side of the three great circles, seen through the glass.
for (p, q) in [(A, B), (B, Cv), (Cv, A)] {
    for run in greatCircle(p, q).back {
        ctx.addPath(polyPath(run))
    }
}
ctx.setStrokeColor(cg(1, 1, 1, 0.22)); ctx.setLineWidth(6); ctx.setLineCap(.round); ctx.strokePath()

// ---------------- The geodesic triangle, on the front face ----------------
// Depth-aware strokes: lines thin out toward the limb, as paint on a sphere would.
func strokeOnSphere(_ vs: [V], width w: CGFloat, color: CGColor) {
    ctx.setStrokeColor(color); ctx.setLineCap(.round)
    for i in 1..<vs.count {
        let z = max(0, (vs[i-1].z + vs[i].z) / 2)
        ctx.setLineWidth(w * (0.45 + 0.55 * sqrt(z)))
        ctx.move(to: proj(vs[i-1])); ctx.addLine(to: proj(vs[i])); ctx.strokePath()
    }
}
func circleFront(_ p: V, _ q: V, _ n: Int = 720) -> [[V]] {
    let nrm = norm(cross(p, q)); let w = cross(nrm, p)
    var runs: [[V]] = [], cur: [V] = []
    for i in 0...n {
        let t = CGFloat(i)/CGFloat(n) * 2 * .pi
        let v = cos(t)*p + sin(t)*w
        if v.z >= 0 { cur.append(v) } else if !cur.isEmpty { runs.append(cur); cur = [] }
    }
    if !cur.isEmpty { runs.append(cur) }
    return runs
}
// Front halves of the three great circles (the lunes of Girard's proof).
for (p, q) in [(A, B), (B, Cv), (Cv, A)] {
    for run in circleFront(p, q) { strokeOnSphere(run, width: 8, color: cg(1, 1, 1, 0.40)) }
}

// Luminous amber fill: the area, which equals the angle excess.
ctx.saveGState()
ctx.addPath(triPath); ctx.clip()
let ac = proj(norm(A + B + Cv))
let amber = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors:
    [cg(1.0, 0.86, 0.48, 0.94), cg(1.0, 0.70, 0.22, 0.88), cg(0.94, 0.52, 0.10, 0.88)] as CFArray,
    locations: [0, 0.55, 1])!
ctx.drawRadialGradient(amber, startCenter: CGPoint(x: ac.x - 50, y: ac.y + 60), startRadius: 0,
                       endCenter: ac, endRadius: R * 0.75, options: [.drawsAfterEndLocation])
// Angle sectors: lighter wedges bounded by a bright arc.
let e: CGFloat = 0.27
let sectors = [angleSector(A, B, Cv, e), angleSector(B, Cv, A, e), angleSector(Cv, A, B, e)]
for s in sectors { ctx.addPath(s.wedge) }
ctx.setFillColor(cg(1.0, 0.97, 0.86, 0.62)); ctx.fillPath()
for s in sectors { ctx.addPath(polyPath(s.arc)) }
ctx.setStrokeColor(cg(1, 1, 1, 1)); ctx.setLineWidth(9); ctx.strokePath()
ctx.restoreGState()

// Sides: bright, with an amber glow.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 24, color: cg(1.0, 0.78, 0.30, 1.0))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
for (p, q) in [(A, B), (B, Cv), (Cv, A)] { strokeOnSphere(arcPoints(p, q, 160), width: 24, color: cg(1.0, 0.97, 0.88, 1)) }
ctx.endTransparencyLayer()
ctx.restoreGState()
// Fresnel: the edge deepens into indigo (over the triangle too, so it sits in the glass).
let fres = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors:
    [cg(0.10, 0.10, 0.45, 0.0), cg(0.10, 0.10, 0.45, 0.0), cg(0.08, 0.08, 0.40, 0.50)] as CFArray,
    locations: [0, 0.66, 1])!
ctx.drawRadialGradient(fres, startCenter: C, startRadius: 0, endCenter: C, endRadius: R, options: [])
// Caustic: light gathered inside the lower-right edge (inner glow, shadow-only trick).
do {
    ctx.saveGState()
    let ring = CGMutablePath(); ring.addRect(CGRect(x: C.x - R - 200, y: C.y - R - 200, width: 2*R + 400, height: 2*R + 400)); ring.addPath(ball)
    ctx.setShadow(offset: CGSize(width: -24, height: 28), blur: 44, color: cg(0.70, 0.95, 1.0, 0.95))
    ctx.addPath(ring); ctx.setFillColor(cg(0, 0, 0, 1)); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}
// Vertices.
for v in [A, B, Cv] {
    let p = proj(v); let r: CGFloat = 17
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 16, color: cg(1, 0.9, 0.6, 1))
    ctx.setFillColor(cg(1, 1, 1, 1)); ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2*r, height: 2*r))
    ctx.restoreGState()
}

ctx.restoreGState()   // ball clip
ctx.saveGState()
ctx.addPath(ball); ctx.clip()

// ---------------- Specular and rim over everything ----------------
// Window reflection: the feathered crescent prepared above.
ctx.saveGState()
ctx.addPath(ball); ctx.clip()
ctx.draw(crBlur, in: CGRect(x: 0, y: 0, width: S, height: S))
ctx.restoreGState()
// Specular spot.
do {
    let sp = CGPoint(x: C.x - R*0.42, y: C.y + R*0.50)
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors:
        [cg(1, 1, 1, 0.95), cg(1, 1, 1, 0.0)] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.translateBy(x: sp.x, y: sp.y); ctx.rotate(by: 40 * .pi/180); ctx.scaleBy(x: 1.6, y: 1.0)
    ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 46, options: [])
    ctx.restoreGState()
}
// Rim: bright top-left, dimmer, then a second bright kick at lower-right.
ctx.saveGState()
ctx.addPath(ball); ctx.setLineWidth(8); ctx.replacePathWithStrokedPath(); ctx.clip()
let rimG = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors:
    [cg(1, 1, 1, 0.95), cg(1, 1, 1, 0.20), cg(0.80, 0.95, 1, 0.75)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(rimG, start: CGPoint(x: C.x - R, y: C.y + R), end: CGPoint(x: C.x + R, y: C.y - R), options: [])
ctx.restoreGState()
ctx.restoreGState()

// Tile glass rim.
ctx.saveGState()
let hl = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
ctx.addPath(hl.cgPath); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0.06), NSColor.white.withAlphaComponent(0.18)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
