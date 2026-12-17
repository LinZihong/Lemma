import AppKit
import PDFKit

/// Lemma's comments are ordinary PDF annotations, the kind Preview and Acrobat
/// make: a Highlight whose note is the comment's LaTeX source, or a sticky note
/// (a Text annotation). Every PDF reader shows them as native notes and can edit
/// them; Lemma additionally typesets the note in a card when it is opened. Notes
/// written in other apps are exactly the same kind of object.
///
/// The only Lemma-specific data in the file is optional: where an opened card was
/// dragged to (/LemmaCard), and the paper's macros (/LemmaMacros). Other readers
/// ignore both; losing them loses nothing important.
enum Comments {
    static let markupTypes: Set<String> = ["Highlight", "Underline", "StrikeOut", "Squiggly"]
    static let cardKey = PDFAnnotationKey(rawValue: "/LemmaCard")
    static let nameKey = PDFAnnotationKey(rawValue: "/NM")

    /// A comment: a sticky note or text box, or a marked passage with a note.
    static func isComment(_ a: PDFAnnotation) -> Bool {
        guard let t = a.type else { return false }
        if t == "Text" || t == "FreeText" { return true }
        return markupTypes.contains(t) && !(a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Comments that open into a typeset card (text boxes are already readable on the page).
    static func hasCard(_ a: PDFAnnotation) -> Bool { isComment(a) && a.type != "FreeText" }

    static func source(_ a: PDFAnnotation) -> String { a.contents ?? "" }

    static func color(_ a: PDFAnnotation) -> NoteColor { NoteColor.nearest(to: a.color) }

    static func isMine(_ a: PDFAnnotation) -> Bool {
        let who = a.userName ?? ""
        return who.isEmpty || who == Settings.authorName
    }

    /// Where the card was dragged to (its top-left, in page space), if anywhere.
    static func cardTopLeft(_ a: PDFAnnotation) -> CGPoint? {
        guard let v = (a.value(forAnnotationKey: cardKey) as? String)?.split(separator: " ").compactMap({ Double($0) }),
              v.count == 2 else { return nil }
        return CGPoint(x: v[0], y: v[1])
    }

    static func setCardTopLeft(_ p: CGPoint?, of a: PDFAnnotation) {
        if let p { a.setValue(String(format: "%.1f %.1f", p.x, p.y), forAnnotationKey: cardKey) }
        else { a.removeValue(forAnnotationKey: cardKey) }
    }

    /// The rectangles a markup annotation covers, in page space (one per line).
    static func lineRects(of a: PDFAnnotation) -> [CGRect] {
        let pts = (a.quadrilateralPoints ?? []).map { $0.pointValue }
        guard pts.count >= 4, markupTypes.contains(a.type ?? "") else { return [a.bounds] }
        var out: [CGRect] = []
        var i = 0
        while i + 3 < pts.count {
            let q = pts[i..<i + 4]
            let xs = q.map(\.x), ys = q.map(\.y)
            out.append(CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
                .offsetBy(dx: a.bounds.minX, dy: a.bounds.minY))
            i += 4
        }
        return out
    }

    /// The marked passage's text, for markup comments.
    static func passage(of a: PDFAnnotation, on page: PDFPage) -> String? {
        guard markupTypes.contains(a.type ?? "") else { return nil }
        let text = lineRects(of: a).compactMap { page.selection(for: $0.insetBy(dx: 0, dy: 1))?.string }
            .joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Every comment in reading order: page by page, top to bottom.
    static func all(in doc: PDFDocument?) -> [(PDFAnnotation, PDFPage)] {
        guard let doc else { return [] }
        var out: [(PDFAnnotation, PDFPage)] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            out += onPage(page).map { ($0, page) }
        }
        return out
    }

    /// The comments on one page, top to bottom.
    static func onPage(_ page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter(isComment)
            .sorted { abs($0.bounds.maxY - $1.bounds.maxY) > 2 ? $0.bounds.maxY > $1.bounds.maxY : $0.bounds.minX < $1.bounds.minX }
    }

    /// One Highlight for a whole selection, however many lines it spans (so other
    /// readers show one note, not one per line).
    static func makeHighlight(for sel: PDFSelection, on page: PDFPage, color: NoteColor) -> PDFAnnotation? {
        let lines = sel.selectionsByLine().filter { $0.pages.first === page }.map { $0.bounds(for: page) }
            .filter { $0.width > 0.5 && $0.height > 0.5 }
        guard let first = lines.first else { return nil }
        let union = lines.dropFirst().reduce(first) { $0.union($1) }
        let h = PDFAnnotation(bounds: union, forType: .highlight, withProperties: nil)
        var quads: [NSValue] = []
        for b in lines {
            let r = b.offsetBy(dx: -union.minX, dy: -union.minY)
            quads += [NSPoint(x: r.minX, y: r.maxY), NSPoint(x: r.maxX, y: r.maxY),
                      NSPoint(x: r.minX, y: r.minY), NSPoint(x: r.maxX, y: r.minY)].map { NSValue(point: $0) }
        }
        h.quadrilateralPoints = quads
        h.color = color.highlight
        stamp(h)
        return h
    }

    /// A sticky note is kept in memory as a point, its box's top-left (PDFKit then draws
    /// nothing for it: its own sticky icon is a jagged bitmap, black when the note has no
    /// colour). PDFKit always writes a note's box as 24 pt from that corner, so the file holds
    /// a standard sticky note, the same as before.
    static let stickySize: CGFloat = 0
    /// On screen a sticky shows PDFKit's own note icon (the one beside a highlight with a
    /// note, as in Preview): 16 pt, centred in the 24 pt box other readers draw.
    static let iconSize: CGFloat = 16
    static let iconInset: CGFloat = 4

    /// A sticky note's icon as drawn on screen (page space).
    static func stickyIcon(_ a: PDFAnnotation) -> CGRect {
        let b = a.bounds
        return CGRect(x: b.minX + iconInset, y: b.maxY - iconInset - iconSize, width: iconSize, height: iconSize)
    }

    /// PDFKit's note icon beside a marked passage with a note: 16 pt, 2 pt off the top-right corner.
    static func passageIcon(_ a: PDFAnnotation) -> CGRect {
        let b = a.bounds
        return CGRect(x: b.maxX + 2, y: b.maxY + 2, width: iconSize, height: iconSize)
    }

    /// Sticky notes are kept as their top-left corner (see `stickySize`).
    static func fitStickies(in doc: PDFDocument) {
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for a in page.annotations where a.type == "Text" && (a.bounds.width > 0.01 || a.bounds.height > 0.01) {
                let b = a.bounds
                a.bounds = CGRect(x: b.minX, y: b.maxY, width: stickySize, height: stickySize)
            }
        }
    }

    /// A sticky note whose icon's top-left is at a point.
    static func makeSticky(at p: CGPoint, color: NoteColor) -> PDFAnnotation {
        let t = PDFAnnotation(bounds: CGRect(x: p.x - iconInset, y: p.y + iconInset, width: stickySize, height: stickySize),
                              forType: .text, withProperties: nil)
        t.iconType = .comment
        t.color = color.accent
        stamp(t)
        return t
    }

    /// Author, a unique name and the date, as other readers expect.
    static func stamp(_ a: PDFAnnotation) {
        a.userName = Settings.authorName
        a.setValue(UUID().uuidString, forAnnotationKey: nameKey)
        a.modificationDate = Date()
    }

    static func setColor(_ c: NoteColor, of a: PDFAnnotation) {
        a.color = a.type == "Text" ? c.accent : (a.type == "FreeText" ? a.color : c.highlight)
    }
}
