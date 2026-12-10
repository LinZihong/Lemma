import AppKit
import PDFKit

@objc(LemmaDocument)
final class LemmaDocument: NSDocument {
    private(set) var pdf: PDFDocument?
    /// Why this PDF must not be changed, if so: saving through PDFKit would break a
    /// signature, or the file forbids comments.
    private(set) var readOnlyReason: String?

    override class var autosavesInPlace: Bool { true }
    override class var readableTypes: [String] { ["com.adobe.pdf"] }
    override class var writableTypes: [String] { ["com.adobe.pdf"] }
    override class func isNativeType(_ type: String) -> Bool { true }

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController(document: self))
    }

    override func read(from data: Data, ofType typeName: String) throws {
        guard let doc = PDFDocument(data: data) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError,
                          userInfo: [NSLocalizedDescriptionKey: "This file doesn’t look like a valid PDF."])
        }
        readOnlyReason = LemmaDocument.readOnlyReason(for: doc)
        let editedElsewhere = readOnlyReason == nil ? LemmaDocument.adoptLemmaNotes(in: doc) : false
        pdf = doc
        if readOnlyReason == nil { clearLinkedHighlightText() }
        // Typeset again with this paper's own macros, now that the notes know their document.
        if !PaperMacros.get(doc).isEmpty { MathNote.withoutNotifications { allNotes.forEach { $0.relayout() } } }
        renumber()
        if editedElsewhere {
            // Rebake the appearance of comments whose text was changed in another reader.
            DispatchQueue.main.async { self.updateChangeCount(.changeDone) }
        }
    }

    static func readOnlyReason(for doc: PDFDocument) -> String? {
        // Encrypted PDFs that allow comments are fine: PDFKit keeps the encryption when saving.
        if doc.isLocked { return "This PDF is locked" }
        if !doc.allowsCommenting { return "This PDF doesn’t allow comments" }
        for i in 0..<doc.pageCount {
            if doc.page(at: i)?.annotations.contains(where: { $0.widgetFieldType == .signature }) == true {
                return "This PDF is signed"
            }
        }
        return nil
    }

    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        if readOnlyReason != nil { return }
        super.updateChangeCount(change)
    }

    /// Numbers comments in reading order (page, then top to bottom, left to right).
    func renumber() {
        var n = 0
        guard let pdf else { return }
        for i in 0..<pdf.pageCount {
            let notes = (pdf.page(at: i)?.annotations.compactMap { $0 as? MathNote } ?? [])
                .sorted { abs($0.topLeft.y - $1.topLeft.y) > 4 ? $0.topLeft.y > $1.topLeft.y : $0.topLeft.x < $1.topLeft.x }
            for note in notes { n += 1; note.ordinal = n }
        }
    }

    /// Replaces saved Lemma comments with live, editable ones.
    @discardableResult
    static func adoptLemmaNotes(in doc: PDFDocument) -> Bool {
        var elsewhere = false
        var savedTeX: [ObjectIdentifier: String] = [:]
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for a in page.annotations where !(a is MathNote) {
                if let note = MathNote.restore(from: a) {
                    savedTeX[ObjectIdentifier(note)] = a.value(forAnnotationKey: MathNote.sourceKey) as? String
                    page.removeAnnotation(a)
                    page.addAnnotation(note)
                    if note.editedElsewhere != nil { elsewhere = true }
                }
            }
        }
        // A comment's text may also have been edited on its linked highlight (Preview shows it there).
        var highlights: [String: PDFAnnotation] = [:]
        for i in 0..<doc.pageCount {
            for a in doc.page(at: i)?.annotations ?? [] where !(a is MathNote) {
                if let link = a.value(forAnnotationKey: MathNote.linkKey) as? String, highlights[link] == nil { highlights[link] = a }
            }
        }
        func norm(_ s: String) -> String { s.replacingOccurrences(of: "\r", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
        for i in 0..<doc.pageCount {
            for case let note as MathNote in doc.page(at: i)?.annotations ?? [] {
                // Lemma keeps the highlight's text equal to the comment's at every save, so a
                // difference from what Lemma saved means someone edited it elsewhere.
                guard note.editedElsewhere == nil, let link = note.linkID, let h = highlights[link],
                      let text = h.contents, !norm(text).isEmpty, norm(text) != norm(note.source),
                      let saved = savedTeX[ObjectIdentifier(note)], norm(text) != norm(saved) else { continue }
                note.editedElsewhere = note.source
                note.source = text
                elsewhere = true
            }
        }
        return elsewhere
    }

    override func data(ofType typeName: String) throws -> Data {
        // Include whatever is being typed right now.
        windowControllers.compactMap { $0 as? DocumentWindowController }.forEach { $0.flushEditing() }
        return try bakedData(highlightText: true)
    }

    /// The PDF with every comment drawn into it. With `highlightText`, a folded comment's
    /// text also rides on its highlight, so readers like Preview can show it from the bubble;
    /// expanded comments need no bubble, since the card itself is on the page.
    func bakedData(highlightText: Bool) throws -> Data {
        guard let pdf else { throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError) }
        if highlightText { syncLinkedHighlights() }
        // PDFKit caches each annotation's appearance stream; on screen ours stays empty (Lemma
        // draws comments itself). Mark this document's notes for baking first, then invalidate,
        // so a concurrent render can only ever cache the real card; restore afterwards.
        let notes = allNotes
        MathNote.withoutNotifications {
            notes.forEach { $0.bakes = true }
            notes.forEach { $0.invalidateAppearance() }
        }
        defer {
            clearLinkedHighlightText()
            MathNote.withoutNotifications {
                notes.forEach { $0.bakes = false }
                notes.forEach { $0.invalidateAppearance() }
            }
            // One refresh per page so on-screen tiles drop the baked copies.
            Set(notes.compactMap { $0.page }).forEach { NotificationCenter.default.post(name: .lemmaPageNeedsRedraw, object: $0) }
        }
        guard let data = pdf.dataRepresentation() else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                          userInfo: [NSLocalizedDescriptionKey: "The PDF could not be written."])
        }
        return data
    }

    override func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?,
                           contextInfo: UnsafeMutableRawPointer?) {
        windowControllers.compactMap { $0 as? DocumentWindowController }.forEach { $0.commitEditing() }
        super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
    }

    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        try super.revert(toContentsOf: url, ofType: typeName)
        windowControllers.compactMap { $0 as? DocumentWindowController }.forEach { $0.documentReloaded() }
    }

    /// A comment's highlight carries the same text, so readers that list
    /// highlights show what was said about the passage.
    func syncLinkedHighlights() {
        guard let pdf else { return }
        var text: [String: String] = [:]
        for n in allNotes where n.isFolded { if let l = n.linkID { text[l] = n.source } }
        for i in 0..<pdf.pageCount {
            for a in pdf.page(at: i)?.annotations ?? [] where !(a is MathNote) {
                if let l = a.value(forAnnotationKey: MathNote.linkKey) as? String, let t = text[l], a.contents != t { a.contents = t }
            }
        }
    }

    /// On screen the comment already speaks for its highlight; PDFKit would draw a second
    /// note badge for a highlight with text, so the text lives only in the saved file.
    func clearLinkedHighlightText() {
        guard let pdf else { return }
        for i in 0..<pdf.pageCount {
            for a in pdf.page(at: i)?.annotations ?? [] where !(a is MathNote)
                && a.value(forAnnotationKey: MathNote.linkKey) != nil && !(a.contents ?? "").isEmpty {
                a.contents = nil
            }
        }
    }

    var allNotes: [MathNote] {
        guard let pdf else { return [] }
        var out: [MathNote] = []
        for i in 0..<pdf.pageCount {
            out += pdf.page(at: i)?.annotations.compactMap { $0 as? MathNote } ?? []
        }
        return out
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        // Print what other readers would see: the document with its comments baked in.
        guard let data = try? data(ofType: "com.adobe.pdf"), let baked = PDFDocument(data: data),
              let op = baked.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError)
        }
        return op
    }
}
