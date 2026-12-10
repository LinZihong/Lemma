import AppKit
import PDFKit

/// Lemma's visual language: comments look like slips of ivory paper pasted
/// into the margin, set in the paper's own typeface. Colour is only a quiet
/// category mark (the spine and the linked highlight); the one accent is a
/// rubric red, as in the headings of old mathematical books.
enum Palette {
    static let paper = CGColor(srgbRed: 0.985, green: 0.972, blue: 0.938, alpha: 1)      // ivory
    static let paperEdge = CGColor(srgbRed: 0.56, green: 0.50, blue: 0.40, alpha: 0.42)   // warm hairline
    static let ink = CGColor(srgbRed: 0.11, green: 0.10, blue: 0.09, alpha: 1)
    static let faint = CGColor(srgbRed: 0.52, green: 0.49, blue: 0.44, alpha: 1)
    static let rubric = NSColor(srgbRed: 0.66, green: 0.20, blue: 0.16, alpha: 1)
    /// The rubric, adapted for chrome in dark mode.
    static let rubricUI = NSColor(name: "LemmaRubric") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.93, green: 0.42, blue: 0.36, alpha: 1)
            : NSColor(srgbRed: 0.66, green: 0.20, blue: 0.16, alpha: 1)
    }
}

enum NoteColor: String, CaseIterable {
    // Raw values are stored in files; the names shown are the refined ones.
    case yellow, green, blue, pink, purple

    var title: String {
        switch self {
        case .yellow: return "Ochre"
        case .green: return "Sage"
        case .blue: return "Slate"
        case .pink: return "Rose"
        case .purple: return "Violet"
        }
    }

    /// The spine and swatch colour.
    var accent: NSColor {
        switch self {
        case .yellow: return NSColor(srgbRed: 0.84, green: 0.62, blue: 0.12, alpha: 1)
        case .green: return NSColor(srgbRed: 0.42, green: 0.62, blue: 0.36, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.29, green: 0.47, blue: 0.75, alpha: 1)
        case .pink: return NSColor(srgbRed: 0.80, green: 0.38, blue: 0.47, alpha: 1)
        case .purple: return NSColor(srgbRed: 0.53, green: 0.40, blue: 0.78, alpha: 1)
        }
    }

    /// Text highlight: a soft wash of the same hue.
    var highlight: NSColor {
        switch self {
        case .yellow: return NSColor(srgbRed: 1.0, green: 0.84, blue: 0.30, alpha: 0.42)
        case .green: return NSColor(srgbRed: 0.55, green: 0.82, blue: 0.45, alpha: 0.38)
        case .blue: return NSColor(srgbRed: 0.45, green: 0.66, blue: 1.0, alpha: 0.36)
        case .pink: return NSColor(srgbRed: 1.0, green: 0.52, blue: 0.62, alpha: 0.36)
        case .purple: return NSColor(srgbRed: 0.72, green: 0.56, blue: 1.0, alpha: 0.36)
        }
    }
}

/// A LaTeX comment living on a PDF page. It is a Stamp annotation whose
/// appearance we draw ourselves; PDFKit bakes that drawing into the file's
/// appearance stream on save, so other readers show exactly what Lemma shows
/// (the typeset card, or a small numbered mark when folded). The LaTeX source
/// is the annotation's /Contents, so every reader can show it in its comment
/// list or popup.
final class MathNote: PDFAnnotation {
    static let sourceKey = PDFAnnotationKey(rawValue: "/LemmaTeX")
    static let colorKey = PDFAnnotationKey(rawValue: "/LemmaColor")
    static let sizeKey = PDFAnnotationKey(rawValue: "/LemmaSize")
    static let widthKey = PDFAnnotationKey(rawValue: "/LemmaWidth")
    static let linkKey = PDFAnnotationKey(rawValue: "/LemmaLink")
    static let foldedKey = PDFAnnotationKey(rawValue: "/LemmaFolded")
    static let nameKey = PDFAnnotationKey(rawValue: "/NM")
    static let subjectKey = PDFAnnotationKey(rawValue: "/Subj")
    static let createdKey = PDFAnnotationKey(rawValue: "/CreationDate")
    static let openAtKey = PDFAnnotationKey(rawValue: "/LemmaOpenAt")
    static let previousKey = PDFAnnotationKey(rawValue: "/LemmaPreviousTeX")

    static let padX: CGFloat = 7
    static let padY: CGFloat = 6
    static let spine: CGFloat = 2

    var source: String {
        didSet { persist(); relayout() }
    }
    var noteColor: NoteColor {
        didSet { persist() }
    }
    var fontSize: CGFloat { didSet { persist(); relayout() } }
    var maxWidth: CGFloat { didSet { persist(); relayout() } }
    var linkID: String? { didSet { persist() } }
    var isFolded = false { didSet { if oldValue != isFolded { persist(); relayout() } } }
    /// Position in reading order, shown on the folded mark. Set by the document.
    var ordinal = 0 { didSet { if oldValue != ordinal, isFolded { resize() } } }

    /// Drawn only on screen; cleared before the document is written.
    var isSelectedInView = false
    /// While an overlay stands in for the card (editing, peeking), the page copy is not drawn.
    var isCoveredByOverlay = false
    /// Set when another reader changed /Contents behind Lemma's back.
    var editedElsewhere: String? { didSet { if oldValue != editedElsewhere { persist() } } }

    /// Read from PDFKit's rendering threads too, so guarded.
    var noteLayout: NoteLayout {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _layout }
        set { stateLock.lock(); _layout = newValue; stateLock.unlock() }
    }
    private var _layout: NoteLayout
    private let stateLock = NSLock()
    /// Where the card sat before it was folded into the margin.
    var openTopLeft: CGPoint? { didSet { persist() } }
    private let uid: String
    private let created: Date

    init(source: String, topLeft: CGPoint, color: NoteColor, fontSize: CGFloat, maxWidth: CGFloat,
         uid: String = UUID().uuidString, created: Date = Date()) {
        self.source = source
        self.noteColor = color
        self.fontSize = fontSize
        self.maxWidth = maxWidth
        self.uid = uid
        self.created = created
        self._layout = NoteLayout(source: source, preamble: Settings.preamble, fontSize: fontSize, maxWidth: maxWidth)
        let size = MathNote.cardSize(for: _layout, fontSize: fontSize)
        super.init(bounds: CGRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height),
                   forType: .stamp, withProperties: nil)
        shouldPrint = true
        stampName = "LemmaNote"
        userName = Settings.authorName
        persist()
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    /// Recreates a note from an annotation saved by Lemma, or nil.
    static func restore(from a: PDFAnnotation) -> MathNote? {
        guard let saved = a.value(forAnnotationKey: sourceKey) as? String else { return nil }
        var src = saved
        var elsewhere: String?
        // If another reader edited the comment text, that edit wins.
        if let contents = a.contents, normalize(contents) != normalize(saved), !normalize(contents).isEmpty {
            src = contents
            elsewhere = saved
        }
        let color = (a.value(forAnnotationKey: colorKey) as? String).flatMap(NoteColor.init(rawValue:)) ?? .yellow
        let size = number(a.value(forAnnotationKey: sizeKey)) ?? Settings.fontSize
        let width = number(a.value(forAnnotationKey: widthKey)) ?? Settings.maxWidth
        let uid = (a.value(forAnnotationKey: nameKey) as? String) ?? UUID().uuidString
        let created = (a.value(forAnnotationKey: createdKey) as? Date)
            ?? (a.value(forAnnotationKey: createdKey) as? String).flatMap(parsePDFDate) ?? a.modificationDate ?? Date()
        let note = MathNote(source: src, topLeft: CGPoint(x: a.bounds.minX, y: a.bounds.maxY), color: color,
                            fontSize: size, maxWidth: width, uid: uid, created: created)
        note.linkID = a.value(forAnnotationKey: linkKey) as? String
        let folded = a.value(forAnnotationKey: foldedKey)
        note.isFolded = (folded as? String) == "true" || (folded as? NSNumber)?.boolValue == true
        note.editedElsewhere = elsewhere ?? (a.value(forAnnotationKey: previousKey) as? String)
        if let open = (a.value(forAnnotationKey: openAtKey) as? String)?.split(separator: " ").compactMap({ Double($0) }),
           open.count == 2 { note.openTopLeft = CGPoint(x: open[0], y: open[1]) }
        if let author = a.userName, !author.isEmpty { note.userName = author }
        note.modificationDate = a.modificationDate
        return note
    }

    /// PDF date strings, e.g. D:20261210113700Z.
    static func pdfDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "'D:'yyyyMMddHHmmss'Z'"
        return f.string(from: d)
    }

    static func parsePDFDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "'D:'yyyyMMddHHmmss"
        return f.date(from: String(s.prefix(16)))
    }

    private static func normalize(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func number(_ v: Any?) -> CGFloat? {
        if let n = v as? NSNumber { return CGFloat(n.doubleValue) }
        if let s = v as? String, let d = Double(s) { return CGFloat(d) }
        return nil
    }

    private func persist() {
        contents = source
        setValue(source, forAnnotationKey: MathNote.sourceKey)
        setValue(noteColor.rawValue, forAnnotationKey: MathNote.colorKey)
        setValue(String(format: "%.2f", fontSize), forAnnotationKey: MathNote.sizeKey)
        setValue(String(format: "%.2f", maxWidth), forAnnotationKey: MathNote.widthKey)
        setValue(isFolded ? "true" : "false", forAnnotationKey: MathNote.foldedKey)
        setValue(uid, forAnnotationKey: MathNote.nameKey)
        setValue("LaTeX comment", forAnnotationKey: MathNote.subjectKey)
        setValue(MathNote.pdfDate(created), forAnnotationKey: MathNote.createdKey)
        if let linkID { setValue(linkID, forAnnotationKey: MathNote.linkKey) }
        if let p = openTopLeft { setValue(String(format: "%.2f %.2f", p.x, p.y), forAnnotationKey: MathNote.openAtKey) }
        else { removeValue(forAnnotationKey: MathNote.openAtKey) }
        if let e = editedElsewhere { setValue(e, forAnnotationKey: MathNote.previousKey) }
        else { removeValue(forAnnotationKey: MathNote.previousKey) }
        modificationDate = Date()
    }

    // MARK: Geometry

    static func cardSize(for layout: NoteLayout, fontSize: CGFloat) -> CGSize {
        let content = layout.isEmpty || layout.size == .zero
            ? CGSize(width: fontSize * 9, height: fontSize * 1.2)
            : layout.size
        return CGSize(width: ceil(content.width + 2 * padX + spine), height: ceil(content.height + 2 * padY))
    }

    /// The folded mark: a small slip carrying the note's number.
    static func markSize(ordinal: Int, fontSize: CGFloat) -> CGSize {
        let digits = CGFloat(String(max(ordinal, 1)).count)
        return CGSize(width: ceil(fontSize * (0.95 + 0.5 * digits) + spine), height: ceil(fontSize * 1.45))
    }

    var expandedSize: CGSize { MathNote.cardSize(for: noteLayout, fontSize: fontSize) }

    /// Re-typesets and resizes, keeping the top-left corner fixed.
    func relayout() {
        noteLayout = NoteLayout(source: source, preamble: Settings.preamble(for: page?.document), fontSize: fontSize, maxWidth: maxWidth)
        resize()
    }

    func resize() {
        let size = isFolded ? MathNote.markSize(ordinal: ordinal, fontSize: fontSize) : expandedSize
        let old = bounds
        let newBounds = CGRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        if newBounds != old { bounds = newBounds }
        page.map(Self.needsDisplay)
    }

    private static func needsDisplay(_ page: PDFPage) {
        if quiet { return }
        NotificationCenter.default.post(name: .lemmaNoteNeedsDisplay, object: page)
    }

    /// Any move or resize is shown at once by the on-screen overlay.
    override var bounds: CGRect {
        didSet { if bounds != oldValue, !MathNote.quiet, let p = page { MathNote.needsDisplay(p) } }
    }

    /// Main thread only: batch changes without a refresh per note.
    nonisolated(unsafe) private static var quiet = false
    static func withoutNotifications(_ body: () -> Void) {
        let was = quiet
        quiet = true
        body()
        quiet = was
    }

    var topLeft: CGPoint {
        get { CGPoint(x: bounds.minX, y: bounds.maxY) }
        set { bounds = CGRect(x: newValue.x, y: newValue.y - bounds.height, width: bounds.width, height: bounds.height) }
    }

    /// The rectangle the full card occupies (also when folded).
    var expandedBounds: CGRect {
        let s = expandedSize
        return CGRect(x: bounds.minX, y: bounds.maxY - s.height, width: s.width, height: s.height)
    }

    // MARK: Drawing

    /// Makes PDFKit regenerate the cached appearance stream on its next draw.
    func invalidateAppearance() {
        let b = bounds
        bounds = b.insetBy(dx: 0.001, dy: 0.001)
        bounds = b
    }

    /// On screen Lemma draws comments itself (NoteOverlays); PDFKit draws a note
    /// only while it is being written or printed, which bakes it into the file.
    /// Per note, so saving one document never affects another's display.
    var bakes: Bool {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _bakes }
        set { stateLock.lock(); _bakes = newValue; stateLock.unlock() }
    }
    private var _bakes = false

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard bakes else { return }
        // Take one consistent snapshot: this may run on a PDFKit rendering thread.
        let folded = isFolded, rect = bounds, color = noteColor
        let selected = false, fs = fontSize, n = ordinal   // never bake a selection ring
        if folded {
            MathNote.drawMark(ordinal: n, color: color, in: context, rect: rect, selected: selected, fontSize: fs)
        } else {
            MathNote.drawCard(layout: noteLayout, color: color, in: context, rect: rect, selected: selected, fontSize: fs)
        }
    }

    private static func slip(_ ctx: CGContext, _ rect: CGRect, color: NoteColor, radius: CGFloat) -> CGPath {
        let card = rect.insetBy(dx: 0.25, dy: 0.25)
        let path = CGPath(roundedRect: card, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(Palette.paper)
        ctx.fillPath()
        // The spine: a quiet category mark on the left edge.
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.setFillColor(color.accent.cgColor)
        ctx.fill(CGRect(x: card.minX, y: card.minY, width: spine, height: card.height))
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor(Palette.paperEdge)
        ctx.setLineWidth(0.5)
        ctx.strokePath()
        return path
    }

    private static func ring(_ ctx: CGContext, _ rect: CGRect, radius: CGFloat) {
        let r = rect.insetBy(dx: -1.75, dy: -1.75)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius + 1.75, cornerHeight: radius + 1.75, transform: nil))
        ctx.setStrokeColor(Palette.rubric.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }

    /// Shared by the page, the editing overlay and the Notes list.
    static func drawCard(layout: NoteLayout, color: NoteColor, in ctx: CGContext, rect: CGRect,
                         selected: Bool, fontSize: CGFloat, placeholder: String = "Comment") {
        ctx.saveGState()
        _ = slip(ctx, rect, color: color, radius: 2.5)
        let origin = CGPoint(x: rect.minX + padX + spine, y: rect.maxY - padY)
        if layout.isEmpty {
            let attr = NSAttributedString(string: placeholder, attributes: [
                .font: Fonts.text(size: fontSize, italic: true), ctColorKey: Palette.faint,
            ])
            GlyphPainter.draw(CTLineCreateWithAttributedString(attr), at: CGPoint(x: origin.x, y: origin.y - fontSize * 0.9),
                              in: ctx, fallback: Palette.faint)
        } else {
            layout.draw(in: ctx, topLeft: origin, ink: Palette.ink)
        }
        if selected { ring(ctx, rect, radius: 2.5) }
        ctx.restoreGState()
    }

    static func drawMark(ordinal: Int, color: NoteColor, in ctx: CGContext, rect: CGRect,
                         selected: Bool, fontSize: CGFloat) {
        ctx.saveGState()
        _ = slip(ctx, rect, color: color, radius: 2.5)
        let attr = NSAttributedString(string: String(max(ordinal, 1)), attributes: [
            .font: Fonts.text(size: fontSize * 0.95, italic: true), ctColorKey: Palette.rubric.cgColor,
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        let x = rect.minX + spine + (rect.width - spine - w) / 2
        let y = rect.midY - fontSize * 0.32
        GlyphPainter.draw(line, at: CGPoint(x: x, y: y), in: ctx, fallback: Palette.rubric.cgColor)
        if selected { ring(ctx, rect, radius: 2.5) }
        ctx.restoreGState()
    }

    /// A rendered image of the full card, for the Notes list.
    func thumbnail(maxWidth: CGFloat, scale: CGFloat) -> NSImage {
        let size = expandedSize
        let s = min(scale, maxWidth / max(size.width, 1))
        let layout = noteLayout, color = noteColor, fs = fontSize
        return NSImage(size: NSSize(width: size.width * s, height: size.height * s), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: s, y: s)
            MathNote.drawCard(layout: layout, color: color, in: ctx, rect: CGRect(origin: .zero, size: size),
                              selected: false, fontSize: fs)
            return true
        }
    }
}

extension Notification.Name {
    static let lemmaNoteNeedsDisplay = Notification.Name("LemmaNoteNeedsDisplay")
    /// PDFKit's own page tiles must be redrawn (after baking).
    static let lemmaPageNeedsRedraw = Notification.Name("LemmaPageNeedsRedraw")
    static let lemmaNotesChanged = Notification.Name("LemmaNotesChanged")
    static let lemmaSettingsChanged = Notification.Name("LemmaSettingsChanged")
}
