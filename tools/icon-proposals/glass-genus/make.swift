// Icon proposal "glass-genus": a genus-2 Riemann surface made of Liquid Glass, ray-marched
// (real refraction through the body, rim light, specular), carrying two glowing homology cycles:
// a meridian a around the far handle's tube and a longitude b around the near hole. They sit on
// different handles, so they are disjoint (a_1 . b_2 = 0). No letters anywhere.
// Usage: swift make.swift <fontsDir> <out.png>          (about 20 s; fontsDir is unused)
// Faster: swiftc -O make.swift -o make && ./make <fontsDir> <out.png>
// Optional tuning args after <out.png>: variant(clear|frost) phiA glow beams tileLattice handleA absorption
import AppKit
import CoreImage

let args = CommandLine.arguments
guard args.count >= 3 else { fputs("usage: swift make.swift <fontsDir> <out.png>\n", stderr); exit(2) }
let outURL = URL(fileURLWithPath: args[2])
let variant = args.count > 3 ? args[3] : "clear"
let phiArg = args.count > 4 ? Double(args[4])! : -115

let S = 1024
let SF = CGFloat(S)
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: S, pixelsHigh: S, bitsPerSample: 8, samplesPerPixel: 4,
                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: S * 4, bitsPerPixel: 32)!
}

let inset: CGFloat = 100
let tileRect = NSRect(x: inset, y: inset, width: SF - 2 * inset, height: SF - 2 * inset)
let tileR: CGFloat = 185
let tile = NSBezierPath(roundedRect: tileRect, xRadius: tileR, yRadius: tileR)

// ===================================================================== background scene
// Deep teal -> indigo, a soft top light, and a faint slanted period lattice (the Jacobian C^2/Λ
// in spirit) so the glass has structure to bend.
let glowA: CGFloat = args.count > 5 ? CGFloat(Double(args[5])!) : 1.0
let beamA = args.count > 6 ? Double(args[6])! : 0.25
let tileLatticeA: CGFloat = args.count > 7 ? CGFloat(Double(args[7])!) : 0.08
func drawBackground(latticeA: CGFloat, glow: CGFloat, beams: Double, clipToTile: Bool = true) -> CGImage {
    let bgRep = newRep()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bgRep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    if clipToTile { tile.addClip() }
    NSGradient(colors: [rgb(0.04, 0.36, 0.48), rgb(0.04, 0.19, 0.38), rgb(0.09, 0.09, 0.30)],
               atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: clipToTile ? tileRect : NSRect(x: 0, y: 0, width: SF, height: SF), angle: -62)
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.14), NSColor.white.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 360, y: 960), radius: 0, toCenter: NSPoint(x: 360, y: 960), radius: 600, options: [])
    // a cool light pooled behind the surface, so the glass has light to carry
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 500); ctx.rotate(by: 0.16); ctx.scaleBy(x: 1.0, y: 0.62)
    NSGradient(colors: [rgb(0.62, 0.90, 1.0, glow), rgb(0.45, 0.78, 1.0, glow * 0.55), rgb(0.40, 0.72, 1.0, 0.0)],
               atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
        .draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: 470, options: [])
    ctx.restoreGState()
    // soft diagonal light beams: through the glass they bend into curved streaks
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512); ctx.rotate(by: -0.62)
    for (off, w, al) in [(-150.0, 120.0, beams), (40.0, 60.0, beams * 0.8), (190.0, 150.0, beams * 0.55)] {
        let r = NSRect(x: off - w / 2, y: -900, width: w, height: 1800)
        NSGradient(colors: [rgb(0.75, 0.95, 1.0, 0), rgb(0.75, 0.95, 1.0, CGFloat(al)), rgb(0.75, 0.95, 1.0, 0)],
                   atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: r, angle: 0)
    }
    ctx.restoreGState()
    // slanted period lattice, fading out toward the tile edge
    ctx.setLineWidth(3)
    ctx.setLineCap(.round)
    let sp: CGFloat = 118, slant: CGFloat = 0.42
    func seg(_ p0: CGPoint, _ p1: CGPoint) {
        let n = 60
        for i in 0..<n {
            let t0 = CGFloat(i) / CGFloat(n), t1 = CGFloat(i + 1) / CGFloat(n)
            let a = CGPoint(x: p0.x + (p1.x - p0.x) * t0, y: p0.y + (p1.y - p0.y) * t0)
            let b = CGPoint(x: p0.x + (p1.x - p0.x) * t1, y: p0.y + (p1.y - p0.y) * t1)
            let m = CGPoint(x: (a.x + b.x) / 2 - 512, y: ((a.y + b.y) / 2 - 500) / 0.75)
            let f = max(0, 1 - sqrt(m.x * m.x + m.y * m.y) / 560)
            if f <= 0 { continue }
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(latticeA * f * (2 - f)).cgColor)
            ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
        }
    }
    var k: CGFloat = -10
    while k <= 10 {
        seg(CGPoint(x: 512 + k * sp - 900 * slant, y: -400), CGPoint(x: 512 + k * sp + 900 * slant, y: 1424))
        seg(CGPoint(x: -100, y: 512 + k * sp * 0.92), CGPoint(x: 1124, y: 512 + k * sp * 0.92))
        k += 1
    }
    ctx.restoreGState()
    NSGraphicsContext.current = nil
    return bgRep.cgImage!
}

let ciCtx = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
func blurred(_ img: CGImage, _ radius: Double) -> CGImage {
    let ci = CIImage(cgImage: img)
    let b = ci.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius]).cropped(to: ci.extent)
    return ciCtx.createCGImage(b, from: ci.extent)!
}

struct Buf {   // float RGB, row 0 = top
    var r = [Double](repeating: 0, count: S * S), g = [Double](repeating: 0, count: S * S), b = [Double](repeating: 0, count: S * S)
    init() {}
    init(_ img: CGImage) {
        let rep = NSBitmapImageRep(cgImage: img)
        let n = rep.bitsPerPixel / 8, bpr = rep.bytesPerRow
        let d = rep.bitmapData!
        for y in 0..<S { for x in 0..<S {
            let o = y * bpr + x * n
            r[y * S + x] = Double(d[o]) / 255; g[y * S + x] = Double(d[o + 1]) / 255; b[y * S + x] = Double(d[o + 2]) / 255
        } }
    }
    // bilinear, (x, y) in pixel coords with y measured from the top
    func sample(_ x: Double, _ y: Double) -> (Double, Double, Double) {
        let xx = min(max(x - 0.5, 0), Double(S - 2)), yy = min(max(y - 0.5, 0), Double(S - 2))
        let x0 = Int(xx), y0 = Int(yy), fx = xx - Double(x0), fy = yy - Double(y0)
        let i = y0 * S + x0
        func l(_ a: [Double]) -> Double {
            (a[i] * (1 - fx) + a[i + 1] * fx) * (1 - fy) + (a[i + S] * (1 - fx) + a[i + S + 1] * fx) * fy
        }
        return (l(r), l(g), l(b))
    }
}
let bgImg = drawBackground(latticeA: tileLatticeA, glow: glowA * 0.45, beams: beamA * 0.3)     // what the tile shows
let sceneImg = drawBackground(latticeA: 0.20, glow: glowA, beams: beamA, clipToTile: false)                     // what the glass bends
let bgSharp = Buf(sceneImg)
let bgSoft = Buf(blurred(sceneImg, 7))

// ===================================================================== geometry
struct V { var x, y, z: Double
    init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z } }
@inline(__always) func + (a: V, b: V) -> V { V(a.x + b.x, a.y + b.y, a.z + b.z) }
@inline(__always) func - (a: V, b: V) -> V { V(a.x - b.x, a.y - b.y, a.z - b.z) }
@inline(__always) func * (a: V, s: Double) -> V { V(a.x * s, a.y * s, a.z * s) }
@inline(__always) func dot(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
@inline(__always) func cross(_ a: V, _ b: V) -> V { V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
@inline(__always) func norm(_ a: V) -> V { a * (1 / sqrt(dot(a, a))) }
func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp01((x - a) / (b - a)); return t * t * (3 - 2 * t) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

// Two oval tori in the xy-plane, smoothly unioned.
let Rm = 1.0          // core radius (y)
let sx = 1.16         // ovalness of each handle (x stretch)
let rt = 0.43         // tube radius
let cx = 1.07         // handle centres at ±cx
let kBlend = 0.30
let psi = -14.0 * .pi / 180     // turn about the vertical axis
let cosP = cos(psi), sinP = sin(psi)

@inline(__always) func toObj(_ p: V) -> V { V(p.x * cosP + p.y * sinP, -p.x * sinP + p.y * cosP, p.z) }
@inline(__always) func torusD(_ p: V, _ c: Double) -> Double {
    let dx = (p.x - c) / sx
    let q = sqrt(dx * dx + p.y * p.y) - Rm
    return sqrt(q * q + p.z * p.z) - rt
}
@inline(__always) func sdf(_ pw: V) -> Double {
    let p = toObj(pw)
    let a = torusD(p, -cx), b = torusD(p, cx)
    let h = clamp01(0.5 + 0.5 * (b - a) / kBlend)
    return mix(b, a, h) - kBlend * h * (1 - h)
}
func grad(_ p: V) -> V {
    let e = 0.0008
    let k1 = V(1, -1, -1), k2 = V(-1, -1, 1), k3 = V(-1, 1, -1), k4 = V(1, 1, 1)
    let g = k1 * sdf(p + k1 * e) + k2 * sdf(p + k2 * e) + k3 * sdf(p + k3 * e) + k4 * sdf(p + k4 * e)
    return norm(g)
}

// Camera: perspective, looking down at the surface from the front.
let elev = 50.0 * .pi / 180
let roll = 9.0 * .pi / 180
let fwd = norm(V(0, cos(elev), -sin(elev)))
var right0 = V(1, 0, 0)
var up0 = cross(right0, fwd)
let camR = right0 * cos(roll) + up0 * sin(roll)
let camU = up0 * cos(roll) - right0 * sin(roll)
let dist = 10.0
let target = V(0, 0, -0.05)
let camPos = target - fwd * dist
let focal = 1340.0
let centre = (x: 504.0, y: 520.0)   // pixel centre of the surface (y from top)

func project(_ p: V) -> (Double, Double) {
    let v = p - camPos
    let z = dot(v, fwd)
    return (centre.x + dot(v, camR) / z * focal, centre.y - dot(v, camU) / z * focal)
}

// Cycles, in object coordinates.
// a: meridian around handle hsA's tube at handle-angle phiA (measured about that handle's centre).
// b: longitude running around handle hsB's hole along the top of the tube (tube-angle thetaB).
let hsA = args.count > 8 ? Double(args[8])! : -1.0  // handle carrying a (+1 = right/near)
let hsB = 1.0                                       // handle carrying b
let phiA = phiArg * .pi / 180
let thetaB = 96.0 * .pi / 180
let wA = 0.085, wB = 0.10       // half-widths (world units, approx.)
@inline(__always) func angDiff(_ a: Double, _ b: Double) -> Double {
    var d = a - b
    while d > .pi { d -= 2 * .pi }
    while d < -.pi { d += 2 * .pi }
    return abs(d)
}
func cycles(_ pw: V, _ aa: Double, _ ws: Double = 1) -> (Double, Double) {
    let wA = wA * ws, wB = wB * ws
    let p = toObj(pw)
    // a: a meridian, i.e. distance along the tube of handle hsA from the plane phi = phiA
    let dxA = (p.x - hsA * cx) / sx
    let rhoA = sqrt(dxA * dxA + p.y * p.y)
    let dA = angDiff(atan2(p.y, dxA), phiA) * rhoA * sx
    let mA = (1 - smooth(wA - aa, wA + aa, dA)) * smooth(0.2, 0.6, hsA * p.x)   // only on its own handle
    // b: a longitude around the hole of handle hsB, at tube-angle thetaB
    let dxB = (p.x - hsB * cx) / sx
    let rhoB = sqrt(dxB * dxB + p.y * p.y)
    let dB = angDiff(atan2(p.z, rhoB - Rm), thetaB) * rt
    let mB = (1 - smooth(wB - aa, wB + aa, dB)) * (abs(rhoB - Rm) < rt + 0.2 ? 1 : 0)
    return (mA, mB)
}

// Lighting
let V2C = fwd * -1                   // toward camera
let keyL = norm(camR * -0.55 + camU * 0.75 + V2C * 0.45)
let fillL = norm(camR * 0.7 + camU * -0.45 + V2C * 0.35)
func env(_ d: V) -> (Double, Double, Double) {
    let up = dot(d, camU)
    let t = smooth(-0.45, 0.9, up)
    var r = mix(0.05, 0.62, t), g = mix(0.22, 0.78, t), b = mix(0.42, 0.95, t)
    let k = dot(d, keyL)
    let soft = smooth(0.84, 0.95, k) * 1.1 + pow(max(k, 0), 120) * 1.5
    // a second, weaker softbox upper right
    let k2 = dot(d, norm(camR * 0.6 + camU * 0.7 + V2C * 0.4))
    let soft2 = smooth(0.90, 0.97, k2) * 0.45
    r += soft + soft2; g += soft + soft2; b += soft + soft2
    let f = pow(max(dot(d, fillL), 0), 10) * 0.6
    r += f * 0.30; g += f * 0.85; b += f * 1.0
    return (r, g, b)
}
func refract(_ i: V, _ n: V, _ eta: Double) -> V? {
    let c = -dot(n, i)
    let k = 1 - eta * eta * (1 - c * c)
    if k < 0 { return nil }
    return i * eta + n * (eta * c - sqrt(k))
}
func reflect(_ i: V, _ n: V) -> V { i - n * (2 * dot(i, n)) }

// Gold for the cycles: warm amber, kept clear of orange-red.
let gold = (r: 1.00, g: 0.68, b: 0.18)

// ===================================================================== ray-march
let SS = 3
let refrK = 420.0
let absK = args.count > 9 ? Double(args[9])! : 0.16
var outR = [Double](repeating: 0, count: S * S), outG = outR, outB = outR, outA = outR
var emR = outR, emG = outR, emB = outR
let bound = 3.4

for py in 0..<S {
    for px in 0..<S {
        var ar = 0.0, ag = 0.0, ab = 0.0, aA = 0.0, er = 0.0, eg = 0.0, eb = 0.0
        for sy in 0..<SS { for sxi in 0..<SS {
            let fx = Double(px) + (Double(sxi) + 0.5) / Double(SS)
            let fy = Double(py) + (Double(sy) + 0.5) / Double(SS)
            let X = (fx - centre.x) / focal, Y = -(fy - centre.y) / focal
            let rd = norm(fwd + camR * X + camU * Y)
            // bounding sphere
            let oc = camPos - target
            let bb = dot(oc, rd), cc = dot(oc, oc) - bound * bound
            let disc = bb * bb - cc
            if disc < 0 { continue }
            var t = -bb - sqrt(disc)
            let tMax = -bb + sqrt(disc)
            var hit = false
            var p = camPos
            for _ in 0..<160 {
                p = camPos + rd * t
                let d = sdf(p)
                if d < 0.0004 { hit = true; break }
                t += d * 0.9
                if t > tMax { break }
            }
            if !hit { continue }
            let n = grad(p)
            let ndv = max(dot(n, rd * -1), 0)
            // through the glass
            var tint = (1.0, 1.0, 1.0)
            var refrCol = (0.0, 0.0, 0.0)
            var backA = 0.0, backB = 0.0
            var pathL = 0.0
            if let rin = refract(rd, n, 1 / 1.42) {
                var q = p - n * 0.003
                var dirIn = norm(rin)
                for _ in 0..<80 {
                    let d = -sdf(q)
                    if d < 0.0006 { break }
                    q = q + dirIn * max(d * 0.9, 0.002)
                    pathL += max(d * 0.9, 0.002)
                    if pathL > 6 { break }
                }
                let n2 = grad(q)       // outward normal at exit
                (backA, backB) = cycles(q, 0.03)
                let out = refract(dirIn, n2 * -1, 1.42) ?? reflect(dirIn, n2 * -1)
                dirIn = norm(out)
                let (qx, qy) = project(q)
                let ox = dot(dirIn, camR) - dot(rd, camR), oy = dot(dirIn, camU) - dot(rd, camU)
                var offX = ox * refrK, offY = -oy * refrK
                let om = sqrt(offX * offX + offY * offY)
                if om > 170 { offX *= 170 / om; offY *= 170 / om }      // keep total internal reflection from pulling in far-off pixels
                let sxp = qx + offX, syp = qy + offY
                let s1 = bgSoft.sample(sxp, syp), s2 = bgSharp.sample(sxp, syp)
                refrCol = (mix(s1.0, s2.0, 0.7), mix(s1.1, s2.1, 0.7), mix(s1.2, s2.2, 0.7))
                let T = (exp(-pathL * absK), exp(-pathL * absK * 0.4), exp(-pathL * absK * 0.2))
                tint = T
            }
            // body = transmitted scene tinted by thickness + milky scatter that grows with thickness
            let milk = 1 - exp(-pathL * 0.9)
            var br: Double, bg: Double, bbb: Double
            if variant == "frost" {
                // frosted white glass: the blurred scene under a white veil, thicker = whiter
                let veil = 0.38 + 0.22 * milk
                br = mix(refrCol.0 * 1.15, 0.90, veil); bg = mix(refrCol.1 * 1.15, 0.95, veil); bbb = mix(refrCol.2 * 1.15, 1.0, veil)
                let shade = 0.84 + 0.16 * ndv
                br *= shade; bg *= shade; bbb *= shade
            } else {
                br = refrCol.0 * tint.0 * 1.18 + 0.06 + milk * 0.06
                bg = refrCol.1 * tint.1 * 1.18 + 0.07 + milk * 0.08
                bbb = refrCol.2 * tint.2 * 1.18 + 0.08 + milk * 0.10
            }
            // a shallow groove under each front cycle, so the gold sits in a darker channel
            let (ga, gb) = cycles(p, 0.06, 1.8)
            let groove = 1 - 0.30 * max(ga, gb)
            br *= groove; bg *= groove; bbb *= groove
            // back-face cycle seen through the glass: a ghost
            let back = max(backA, backB) * 0.30
            let kb = back                                   // warm light seen through the body, added not mixed
            br += kb; bg += kb * 0.6; bbb -= kb * 0.25
            // Fresnel reflection
            let F = 0.04 + 0.92 * pow(1 - ndv, 3.5)
            let e = env(reflect(rd, n))
            var cr = br * (1 - F) + e.0 * F
            var cg = bg * (1 - F) + e.1 * F
            var cb = bbb * (1 - F) + e.2 * F
            // direct key specular
            let h = norm(keyL + rd * -1)
            let spec = pow(max(dot(n, h), 0), 220) * 1.3 + pow(max(dot(n, h), 0), 24) * 0.10
            cr += spec; cg += spec; cb += spec
            // Liquid Glass rim: a thin bright line where the surface turns away, strongest facing the key
            let graze = smooth(0.42, 0.06, ndv)
            let facing = 0.5 + 0.5 * dot(n, norm(camR * -0.4 + camU * 0.9))
            let rim = graze * (0.25 + 0.75 * facing) * 0.85
            cr += rim * 0.92; cg += rim * 0.97; cb += rim
            // front cycles, emissive
            let (fa, fb) = cycles(p, 0.03)
            let fm = max(fa, fb)
            cr = mix(cr, gold.r * 1.05 + spec, fm); cg = mix(cg, gold.g * 1.05 + spec, fm); cb = mix(cb, gold.b * 1.05 + spec, fm)
            er += fm * gold.r
            eg += fm * gold.g
            eb += fm * gold.b
            ar += cr; ag += cg; ab += cb; aA += 1
        } }
        let inv = 1 / Double(SS * SS)
        let i = py * S + px
        outR[i] = ar * inv; outG[i] = ag * inv; outB[i] = ab * inv; outA[i] = aA * inv
        emR[i] = er * inv; emG[i] = eg * inv; emB[i] = eb * inv
    }
}

// ===================================================================== images from buffers
func makeImage(_ r: [Double], _ g: [Double], _ b: [Double], _ a: [Double]) -> CGImage {
    let rep = newRep()
    let d = rep.bitmapData!
    for i in 0..<(S * S) {
        let al = clamp01(a[i])
        d[i * 4 + 0] = UInt8(clamp01(r[i]) * 255 + 0.5)   // premultiplied: values already scaled by coverage
        d[i * 4 + 1] = UInt8(clamp01(g[i]) * 255 + 0.5)
        d[i * 4 + 2] = UInt8(clamp01(b[i]) * 255 + 0.5)
        d[i * 4 + 3] = UInt8(al * 255 + 0.5)
    }
    return rep.cgImage!
}
// clamp premultiplied colour to alpha
for i in 0..<(S * S) { outR[i] = min(outR[i], outA[i]); outG[i] = min(outG[i], outA[i]); outB[i] = min(outB[i], outA[i]) }
let glassImg = makeImage(outR, outG, outB, outA)
let zero = [Double](repeating: 0, count: S * S)
let maskImg = makeImage(zero, zero, zero, outA)
let causticImg = makeImage(outA.map { $0 * 0.45 }, outA.map { $0 * 0.85 }, outA, outA)
let emA = (0..<(S * S)).map { max(emR[$0], emG[$0], emB[$0]) }
let emImg = makeImage(emR, emG, emB, emA)

// ===================================================================== composite
let rep = newRep()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let full = CGRect(x: 0, y: 0, width: SF, height: SF)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.32).cgColor)
rgb(0.08, 0.28, 0.52).setFill(); tile.fill()
ctx.restoreGState()
ctx.saveGState()
tile.addClip()
ctx.draw(bgImg, in: full)
// cast shadow (holes stay open because the mask has holes)
ctx.saveGState()
ctx.translateBy(x: 0, y: -34)
ctx.setAlpha(0.38)
ctx.draw(blurred(maskImg, 26), in: full)
ctx.restoreGState()
// light the glass concentrates into its own shadow: a soft cyan caustic
ctx.saveGState()
ctx.setBlendMode(.plusLighter)
ctx.translateBy(x: 0, y: -40)
ctx.setAlpha(0.11)
ctx.draw(blurred(causticImg, 16), in: full)
ctx.restoreGState()
// warm light the glass focuses onto the tile
ctx.saveGState()
ctx.setBlendMode(.plusLighter)
ctx.setAlpha(0.35)
ctx.translateBy(x: 0, y: -30)
ctx.draw(blurred(emImg, 30), in: full)
ctx.restoreGState()
// the glass
ctx.draw(glassImg, in: full)
// bloom on the cycles
ctx.saveGState()
ctx.setBlendMode(.plusLighter)
ctx.setAlpha(0.30); ctx.draw(blurred(emImg, 14), in: full)
ctx.setAlpha(0.18); ctx.draw(blurred(emImg, 4), in: full)
ctx.restoreGState()
ctx.restoreGState()
// tile rim
ctx.saveGState(); tile.addClip()
let hl = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: tileR - 2, yRadius: tileR - 2)
ctx.addPath(hl.cgPath); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0.06), NSColor.white.withAlphaComponent(0.18)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: tileRect, angle: -90)
ctx.restoreGState()
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: outURL)
