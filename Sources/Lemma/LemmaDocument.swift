import AppKit
import PDFKit

@objc(LemmaDocument)
final class LemmaDocument: NSDocument {
    private(set) var pdf: PDFDocument?
    /// Why this PDF must not be changed, if so: saving through PDFKit would break a
    /// signature, or the file forbids comments.
    private(set) var readOnlyReason: String?
    /// Notes' popups: kept off the pages while open, written linked to every note (see `NotePopups`).
    let popups = NotePopups()

    override class var autosavesInPlace: Bool { true }
    override class var readableTypes: [String] { ["com.adobe.pdf"] }
    override class var writableTypes: [String] { ["com.adobe.pdf"] }
    override class func isNativeType(_ type: String) -> Bool { true }

    static let logWrites = ProcessInfo.processInfo.environment["LEMMA_SELFTEST"] != nil

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController(document: self))
    }

    override func read(from data: Data, ofType typeName: String) throws {
        guard var doc = PDFDocument(data: data) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError,
                          userInfo: [NSLocalizedDescriptionKey: "This file doesn’t look like a valid PDF."])
        }
        readOnlyReason = LemmaDocument.readOnlyReason(for: doc)
        // Comments from earlier Lemma versions become standard notes.
        let migrated = readOnlyReason == nil && Comments.migrateLegacy(in: doc)
        // Before sticky notes are resized for the screen: their popups are matched by their box.
        // Should taking popups off the pages change a note, the file is read again as it is.
        if !popups.detach(in: doc), let again = PDFDocument(data: data) {
            doc = again
            if readOnlyReason == nil { _ = Comments.migrateLegacy(in: doc) }
        }
        pdf = doc
        if migrated { DispatchQueue.main.async { self.updateChangeCount(.changeDone) } }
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

    /// The file is what PDFKit holds (comments are standard notes, nothing to bake), with every
    /// note linked to a popup as Preview writes it.
    override func data(ofType typeName: String) throws -> Data {
        // Include whatever is being typed right now.
        windowControllers.compactMap { $0 as? DocumentWindowController }.forEach { $0.flushEditing() }
        guard let pdf, let data = popups.fileData(for: pdf) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                          userInfo: [NSLocalizedDescriptionKey: "The PDF could not be written."])
        }
        if LemmaDocument.logWrites { Swift.print("file written: \(popups.lastWrite)") }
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

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        guard let pdf, let op = pdf.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError)
        }
        return op
    }
}
