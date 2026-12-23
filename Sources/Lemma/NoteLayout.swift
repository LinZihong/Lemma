import AppKit
import CoreText

enum Fonts {
    static func registerBundled() {
        var urls: [URL] = Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: "Fonts") ?? []
        #if DEBUG
        if urls.isEmpty {
            let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/Fonts")
            urls = ((try? FileManager.default.contentsOfDirectory(at: dev, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "otf" }
        }
        #endif
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }

    /// Comment prose: Charter by default (Settings → Notes → Text); math is always TeX.
    static func text(size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        let choice = Settings.proseFont
        switch choice {
        case .system, .newYork:
            var f = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            if choice == .newYork, let d = f.fontDescriptor.withDesign(.serif) { f = NSFont(descriptor: d, size: size) ?? f }
            if italic { f = NSFont(descriptor: f.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? f }
            return f
        case .paper:
            return paper(size: size, bold: bold, italic: italic)
        default:
            var traits: NSFontTraitMask = []
            if bold { traits.insert(.boldFontMask) }
            if italic { traits.insert(.italicFontMask) }
            if let family = choice.family,
               let f = NSFontManager.shared.font(withFamily: family, traits: traits, weight: bold ? 9 : 5, size: size) {
                return f
            }
            return paper(size: size, bold: bold, italic: italic)
        }
    }

    /// TeX's math has a small x-height (0.43 em); beside a text face with a larger one it looks
    /// a size too small. Matching x-heights alone (as MathJax does in browsers) makes math capitals
    /// and digits too tall, so split the difference between the x-height and cap-height ratios.
    private static var mathScales: [Settings.ProseFont: CGFloat] = [:]
    static var mathScale: CGFloat {
        let choice = Settings.proseFont
        if let s = mathScales[choice] { return s }
        let f = text(size: 100)
        let s = min(1.12, max(1, ((f.xHeight / 43.06) * (f.capHeight / 68.33)).squareRoot()))
        mathScales[choice] = s
        return s
    }

    /// Latin Modern, the typeface of most papers.
    static func paper(size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        let name: String
        switch (bold, italic) {
        case (true, true): name = "LMRoman10-BoldItalic"
        case (true, false): name = "LMRoman10-Bold"
        case (false, true): name = "LMRoman10-Italic"
        default: name = "LMRoman10-Regular"
        }
        if let f = NSFont(name: name, size: size) { return f }
        let base = NSFont(name: "Times New Roman", size: size) ?? .systemFont(ofSize: size)
        var traits: NSFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.bold) }
        if italic { traits.insert(.italic) }
        return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(traits), size: size) ?? base
    }

    static func font(for style: TextStyle, size: CGFloat) -> NSFont {
        switch style {
        case .regular: return text(size: size)
        case .italic: return text(size: size, italic: true)
        case .bold: return text(size: size, bold: true)
        case .boldItalic: return text(size: size, bold: true, italic: true)
        case .mono: return NSFont.monospacedSystemFont(ofSize: size * 0.92, weight: .regular)
        }
    }
}

/// Metrics of an inline formula handed to CoreText through a run delegate.
private final class MathBox {
    let width: CGFloat, ascent: CGFloat, descent: CGFloat
    init(width: CGFloat, ascent: CGFloat, descent: CGFloat) {
        self.width = width; self.ascent = ascent; self.descent = descent
    }
}

private let mathIndexKey = NSAttributedString.Key("LemmaMathIndex")
let ctColorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

/// A typeset comment: text set in Latin Modern with CoreText, math drawn as
/// MathJax vector paths, sized to its content (up to a maximum width).
final class NoteLayout {
    struct Placed {
        let line: CTLine
        let x: CGFloat          // from the left edge of the content
        let baseline: CGFloat   // from the top edge of the content, downward
    }
    struct DisplayMath {
        let graphic: MathGraphic
        var x: CGFloat
        let baseline: CGFloat
        let width: CGFloat
        var shrink: CGFloat = 1
    }
    struct Label {
        let line: CTLine
        let x: CGFloat
        let baseline: CGFloat
    }

    let fontSize: CGFloat
    private(set) var size: CGSize = .zero
    /// Empty space at the top of `size`: how far the ascent the font declares rises above what the
    /// first line really reaches (0.38 em in Latin Modern, 0.07 in Palatino). A card leaves it out,
    /// so that its margins look even in every font.
    private(set) var topSlack: CGFloat = 0
    private(set) var errors: [String] = []
    private var lines: [Placed] = []
    private var displays: [DisplayMath] = []
    private var labels: [Label] = []
    private var graphics: [MathGraphic] = []
    let isEmpty: Bool

    /// Math units to points, fixed when laid out (it depends on the prose font).
    private let scale: CGFloat

    init(source: String, preamble: String, fontSize: CGFloat, maxWidth: CGFloat) {
        self.fontSize = fontSize
        scale = fontSize / 1000 * Fonts.mathScale
        let parsed = NoteParser.parse(source)
        isEmpty = source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let definitions = preamble + "\n" + parsed.definitions
        layout(parsed.blocks, definitions: definitions, maxWidth: maxWidth)
    }

    // MARK: Layout

    private func layout(_ blocks: [Block], definitions: String, maxWidth: CGFloat) {
        let fs = fontSize
        let indentStep = 1.4 * fs
        var y: CGFloat = 0
        var contentWidth: CGFloat = 0
        var previousDescent: CGFloat = 0
        var first = true
        let engine = MathEngine.shared
        var pendingCenter: [Int] = []

        for block in blocks {
            switch block {
            case .display(let tex):
                switch engine.render(tex, display: true, definitions: definitions) {
                case .ok(let g):
                    // In a narrow margin, a long display is set a little smaller rather than spilling out.
                    let natural = g.width * scale
                    let shrink = natural > maxWidth ? max(0.8, maxWidth / natural) : 1
                    let w = natural * shrink
                    let asc = g.ascent * scale * shrink, desc = g.descent * scale * shrink
                    y += first ? asc : previousDescent + 0.45 * fs + asc
                    displays.append(DisplayMath(graphic: g, x: 0, baseline: y, width: w, shrink: shrink))
                    pendingCenter.append(displays.count - 1)
                    contentWidth = max(contentWidth, w)
                    previousDescent = desc + 0.2 * fs
                case .failure(let message):
                    errors.append(message)
                    let attr = errorText(tex.trimmingCharacters(in: .whitespacesAndNewlines))
                    placeParagraph(attr, indent: 0, label: nil, maxWidth: maxWidth, y: &y,
                                   previousDescent: &previousDescent, first: first, contentWidth: &contentWidth)
                }
            case .paragraph(let inlines, let indent, let label):
                let attr = attributed(inlines, definitions: definitions)
                let left = CGFloat(indent) * indentStep
                if !first { y += 0.35 * fs }
                placeParagraph(attr, indent: left, label: label, maxWidth: maxWidth, y: &y,
                               previousDescent: &previousDescent, first: first, contentWidth: &contentWidth)
            }
            first = false
        }

        // Centre display math in the final width.
        for idx in pendingCenter {
            displays[idx].x = max(0, (contentWidth - displays[idx].width) / 2)
        }
        // The space below display math is for what follows it: none at the end.
        if let last = displays.last, last.baseline == y { previousDescent -= 0.2 * fs }
        size = CGSize(width: ceil(contentWidth), height: ceil(y + previousDescent))
        if blocks.isEmpty { size = .zero }
    }

    private func placeParagraph(_ attr: NSAttributedString, indent: CGFloat, label: String?, maxWidth: CGFloat,
                                y: inout CGFloat, previousDescent: inout CGFloat, first: Bool,
                                contentWidth: inout CGFloat) {
        let fs = fontSize
        let available = max(fs * 4, maxWidth - indent)
        let typesetter = CTTypesetterCreateWithAttributedString(attr)
        let length = attr.length
        var start = 0
        var isFirstLine = true
        if length == 0, let label {
            // An empty item still shows its label.
            let font = Fonts.text(size: fs)
            if first { topSlack = max(0, font.ascender - 0.75 * fs) }
            y += first ? font.ascender : previousDescent + 1.25 * fs - (previousDescent > 0 ? previousDescent : 0)
            labels.append(Label(line: labelLine(label), x: max(0, indent - 0.5 * fs - labelWidth(label)), baseline: y))
            previousDescent = -font.descender
            return
        }
        while start < length {
            var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(available))
            if count <= 0 { count = 1 }
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            let total = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            let width = total - CGFloat(CTLineGetTrailingWhitespaceWidth(line))
            if first && isFirstLine && y == 0 {
                y = ascent
                topSlack = max(0, ascent - inkAscent(of: line))
            } else {
                // TeX-like baselineskip; only a line with tall math moves further down.
                y += max(1.25 * fs, previousDescent + inkAscent(of: line) + 0.05 * fs)
            }
            if isFirstLine, let label {
                labels.append(Label(line: labelLine(label), x: max(0, indent - 0.45 * fs - labelWidth(label)), baseline: y))
            }
            lines.append(Placed(line: line, x: indent, baseline: y))
            contentWidth = max(contentWidth, indent + width)
            previousDescent = descent
            start += count
            isFirstLine = false
        }
    }

    /// How far the line really reaches above its baseline: its tallest formula, or a capital or
    /// ascender (0.75 em). Not the ascent a font declares: Latin Modern's is 1.13 em, and going by
    /// it spaced every line of plain text as if it held tall math.
    private func inkAscent(of line: CTLine) -> CGFloat {
        var result = 0.75 * fontSize
        for run in CTLineGetGlyphRuns(line) as! [CTRun]
        where (CTRunGetAttributes(run) as NSDictionary)[mathIndexKey] != nil {
            var ascent: CGFloat = 0
            _ = CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), &ascent, nil, nil)
            result = max(result, ascent)
        }
        return result
    }

    private func labelLine(_ label: String) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: [
            .font: Fonts.text(size: fontSize)]))
    }

    private func labelWidth(_ label: String) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(labelLine(label), nil, nil, nil))
    }

    private func errorText(_ s: String) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.85, weight: .regular),
            ctColorKey: Palette.rubric.cgColor,
        ])
    }

    private func attributed(_ inlines: [Inline], definitions: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for item in inlines {
            switch item {
            case .text(let t, let style):
                out.append(NSAttributedString(string: t, attributes: [
                    .font: Fonts.font(for: style, size: fontSize),
                    .ligature: 1,
                ]))
            case .math(let tex):
                switch MathEngine.shared.render(tex, display: false, definitions: definitions) {
                case .ok(let g):
                    graphics.append(g)
                    let box = MathBox(width: g.width * scale, ascent: g.ascent * scale, descent: g.descent * scale)
                    var callbacks = CTRunDelegateCallbacks(
                        version: kCTRunDelegateVersion1,
                        dealloc: { ref in Unmanaged<MathBox>.fromOpaque(ref).release() },
                        getAscent: { ref in Unmanaged<MathBox>.fromOpaque(ref).takeUnretainedValue().ascent },
                        getDescent: { ref in Unmanaged<MathBox>.fromOpaque(ref).takeUnretainedValue().descent },
                        getWidth: { ref in Unmanaged<MathBox>.fromOpaque(ref).takeUnretainedValue().width })
                    let delegate = CTRunDelegateCreate(&callbacks, Unmanaged.passRetained(box).toOpaque())!
                    out.append(NSAttributedString(string: "\u{FFFC}", attributes: [
                        NSAttributedString.Key(kCTRunDelegateAttributeName as String): delegate,
                        .font: Fonts.text(size: fontSize),
                        mathIndexKey: graphics.count - 1,
                    ]))
                case .failure(let message):
                    errors.append(message)
                    out.append(errorText(tex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "\u{00A0}")))
                }
            }
        }
        return out
    }

    // MARK: Drawing

    /// Draws with the content's top-left corner at `topLeft` in a y-up context.
    func draw(in ctx: CGContext, topLeft: CGPoint, ink: CGColor) {
        ctx.saveGState()
        for l in labels {
            GlyphPainter.draw(l.line, at: CGPoint(x: topLeft.x + l.x, y: topLeft.y - l.baseline), in: ctx, fallback: ink)
        }
        for p in lines {
            let origin = CGPoint(x: topLeft.x + p.x, y: topLeft.y - p.baseline)
            GlyphPainter.draw(p.line, at: origin, in: ctx, fallback: ink)
            let runs = CTLineGetGlyphRuns(p.line) as! [CTRun]
            for run in runs {
                let attrs = CTRunGetAttributes(run) as NSDictionary
                guard let idx = attrs[mathIndexKey] as? Int, idx < graphics.count else { continue }
                let range = CTRunGetStringRange(run)
                let offset = CTLineGetOffsetForStringIndex(p.line, range.location, nil)
                SVGRenderer.draw(graphics[idx], in: ctx, origin: CGPoint(x: origin.x + offset, y: origin.y),
                                 scale: scale, ink: ink)
            }
        }
        for d in displays {
            SVGRenderer.draw(d.graphic, in: ctx, origin: CGPoint(x: topLeft.x + d.x, y: topLeft.y - d.baseline),
                             scale: scale * d.shrink, ink: ink)
        }
        ctx.restoreGState()
    }
}
