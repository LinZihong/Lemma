import AppKit
import CoreGraphics

/// Draws CoreText lines as filled glyph outlines instead of text.
///
/// Comments are baked into the PDF's appearance streams. Drawing text there
/// makes CoreGraphics embed a CFF font subset, and it writes that stream
/// without a /Length, which strict readers (Poppler, pdf.js) complain about.
/// Outlines keep saved comments font-free, so every reader shows exactly
/// what Lemma draws.
enum GlyphPainter {
    // PDFKit draws annotations on its tile-rendering threads as well as the main thread.
    private static var cache: [String: CGPath] = [:]
    private static let lock = NSLock()
    private static let skipKey = NSAttributedString.Key(kCTRunDelegateAttributeName as String)

    /// `origin` is the line's baseline origin. With `flipped`, the local
    /// coordinate system is y-down (as inside MathJax SVG).
    static func draw(_ line: CTLine, at origin: CGPoint, in ctx: CGContext, fallback: CGColor, flipped: Bool = false) {
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attrs = CTRunGetAttributes(run) as NSDictionary
            if attrs[skipKey.rawValue] != nil { continue }
            let font = attrs[kCTFontAttributeName as String] as! CTFont
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var pos = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &pos)
            let color = attrs[kCTForegroundColorAttributeName as String].map { $0 as! CGColor } ?? fallback
            let fontKey = "\(CTFontCopyPostScriptName(font))@\(CTFontGetSize(font))"
            ctx.saveGState()
            ctx.setFillColor(color)
            for i in 0..<count {
                let key = "\(fontKey)#\(glyphs[i])"
                lock.lock()
                var cached = cache[key]
                lock.unlock()
                if cached == nil {
                    guard let p = CTFontCreatePathForGlyph(font, glyphs[i], nil) else { continue }
                    lock.lock(); cache[key] = p; lock.unlock()
                    cached = p
                }
                let path = cached!
                var t = flipped
                    ? CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: origin.x + pos[i].x, ty: origin.y - pos[i].y)
                    : CGAffineTransform(translationX: origin.x + pos[i].x, y: origin.y + pos[i].y)
                if let placed = path.copy(using: &t) { ctx.addPath(placed) }
            }
            ctx.fillPath()
            ctx.restoreGState()
        }
    }
}
