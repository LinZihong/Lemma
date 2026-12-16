import CoreGraphics
import Foundation
import ObjectiveC
import QuartzCore
import PDFKit

/// A note's popup: the box other readers open to show the note's text.
///
/// Preview writes every note as a pair, the note (a Highlight or a sticky note) and a Popup,
/// each pointing at the other (/Popup and /Parent). Preview and PDFKit on macOS 26 show a note's
/// icon only for such a pair; on 27 they show one for any note with text. So:
///
/// - On screen, Lemma draws its own icon for every note. A popup left on the page makes PDFKit 26
///   draw its own icon too (a yellow square under Lemma's), so while a file is open its popups are
///   taken off their pages (`detach`). Never by `note.popup = nil`: on PDFKit 27 that empties the
///   note and drops it from the file.
/// - In the file, every note with text gets a linked popup, so Preview 26 shows it (`fileData`).
///   PDFKit 27 cannot write the note's half of a new link, so Lemma appends it to the file itself
///   as an incremental update, then reads the result back; if anything is off it writes what
///   PDFKit wrote, as before.
/// - Old Preview files often have popups that lost both links. One sitting exactly where Preview
///   puts a note's popup (4 pt off its top-right corner) is given back to that note.
final class NotePopups {
    static let markupTypes: Set<String> = ["Highlight", "Underline", "StrikeOut", "Squiggly"]
    /// LEMMA_KEEP_POPUPS=1 leaves popups on their pages (to compare on macOS 26).
    static let keepOnPages = ProcessInfo.processInfo.environment["LEMMA_KEEP_POPUPS"] != nil
    /// LEMMA_NO_POPUP_WRITE=1 writes exactly what PDFKit writes.
    static let noWrite = ProcessInfo.processInfo.environment["LEMMA_NO_POPUP_WRITE"] != nil
    /// What the last `fileData` did, for tests: "patched", "unchanged", "fallback: <why>".
    private(set) var lastWrite = ""

    static func markupOrText(_ t: String?) -> Bool { t == "Text" || markupTypes.contains(t ?? "") }

    /// A note with text that other readers show as a note: a sticky note or a marked passage.
    static func isNote(_ a: PDFAnnotation) -> Bool {
        guard let t = a.type, t == "Text" || markupTypes.contains(t) else { return false }
        return !(a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: PDFKit's own note icon

    /// LEMMA_NO_ICON_CLIP=1 lets PDFKit draw its note icon (to compare on macOS 26).
    static let noIconClip = ProcessInfo.processInfo.environment["LEMMA_NO_ICON_CLIP"] != nil
    private static var clippedClasses: Set<ObjectIdentifier> = []

    /// PDFKit draws a note's icon (a yellow square) beside a marked passage or sticky note that has
    /// a popup, outside the note's box, even with the popup off the page; Lemma draws its own icon
    /// there. So PDFKit's drawing of these notes is clipped to their box: the mark itself is inside
    /// it. Done once per class PDFKit uses for annotations (read from a file they are subclasses;
    /// made in Lemma, PDFAnnotation itself).
    static func clipPDFKitIcon(of a: PDFAnnotation) {
        guard !noIconClip, let cls = object_getClass(a), clippedClasses.insert(ObjectIdentifier(cls)).inserted else { return }
        typealias Draw = @convention(c) (AnyObject, Selector, Int, CGContext) -> Void
        // The public drawing method (on macOS 27 it alone draws the icon).
        let sel = NSSelectorFromString("drawWithBox:inContext:")
        guard let m = class_getInstanceMethod(cls, sel) else { return }
        let original = unsafeBitCast(method_getImplementation(m), to: Draw.self)
        let block: @convention(block) (AnyObject, Int, CGContext) -> Void = { obj, box, ctx in
            guard let a = obj as? PDFAnnotation, markupOrText(a.type) else { original(obj, sel, box, ctx); return }
            ctx.saveGState()
            ctx.clip(to: a.bounds.insetBy(dx: -1, dy: -1))
            original(obj, sel, box, ctx)
            ctx.restoreGState()
        }
        let imp = imp_implementationWithBlock(block)
        // On this class only: added if it inherits the method, so its superclass is untouched.
        if !class_addMethod(cls, sel, imp, method_getTypeEncoding(m)) { method_setImplementation(m, imp) }
    }

    private static var noteLayersHidden = false

    /// PDFKit on macOS 26 shows a note's icon as a layer of its own over the page (a
    /// `PDFPageLayerNoteEffect`, in the popup's box), not in the drawing clipped above. It does so
    /// for every note PDFKit knows has a popup, linked in the file, even with the popup off the
    /// page. Where Lemma draws its own icon that layer is hidden; for a note Lemma shows no icon
    /// for (an empty note of another app's) it stays.
    static func hidePDFKitNoteLayers() {
        guard !noIconClip, !noteLayersHidden else { return }
        noteLayersHidden = true
        guard let cls = NSClassFromString("PDFPageLayerNoteEffect") else { return }   // not on macOS 27
        typealias Update = @convention(c) (AnyObject, Selector) -> Void
        let sel = NSSelectorFromString("update")
        guard let m = class_getInstanceMethod(cls, sel) else { return }
        let original = unsafeBitCast(method_getImplementation(m), to: Update.self)
        let annotationSel = NSSelectorFromString("annotation")
        let block: @convention(block) (AnyObject) -> Void = { obj in
            original(obj, sel)
            guard let layer = obj as? CALayer, layer.responds(to: annotationSel),
                  let a = layer.perform(annotationSel)?.takeUnretainedValue() as? PDFAnnotation else { return }
            let hide = Comments.hasCard(a)
            if layer.isHidden != hide { layer.isHidden = hide }
        }
        let imp = imp_implementationWithBlock(block)
        if !class_addMethod(cls, sel, imp, method_getTypeEncoding(m)) { method_setImplementation(m, imp) }
    }

    private struct Kept {
        let note: PDFAnnotation
        let popup: PDFAnnotation
        /// Linked in the file (PDFKit knows it as `note.popup`); otherwise matched by place.
        let linked: Bool
    }
    private var kept: [Kept] = []

    // MARK: Open

    /// Takes the popups of notes off their pages, remembering whose they are. Call before
    /// anything moves notes (sticky notes are matched by their box as read). Returns false, with
    /// everything put back, if taking them off changed any note (then don't use this document:
    /// read the file again and leave its popups alone).
    @discardableResult
    func detach(in doc: PDFDocument) -> Bool {
        // Notes Lemma makes are PDFAnnotation itself.
        NotePopups.clipPDFKitIcon(of: PDFAnnotation(bounds: .zero, forType: .highlight, withProperties: nil))
        NotePopups.hidePDFKitNoteLayers()
        kept = []
        guard !NotePopups.keepOnPages else { return true }
        let before = NotePopups.state(of: doc)
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let annots = page.annotations
            for a in annots where NotePopups.markupOrText(a.type) { NotePopups.clipPDFKitIcon(of: a) }
            let popups = annots.filter { $0.type == "Popup" }
            guard !popups.isEmpty else { continue }
            var owner: [ObjectIdentifier: PDFAnnotation] = [:]
            for a in annots { if let p = a.popup { owner[ObjectIdentifier(p)] = a } }
            var free = annots.filter { NotePopups.isNote($0) && $0.popup == nil }
            for p in popups {
                if let n = owner[ObjectIdentifier(p)] {
                    if NotePopups.isNote(n) { kept.append(Kept(note: n, popup: p, linked: true)) }
                    continue
                }
                let r = p.bounds
                let at = free.indices.filter { j in
                    let b = free[j].bounds
                    return abs(b.maxX + 4 - r.minX) < 1.5 && abs(b.maxY + 4 - r.minY) < 1.5
                }
                // Only an unambiguous match: one note there, and it has no popup.
                guard at.count == 1 else { continue }
                // A popup with text of its own keeps it: it is not replaced unless the text is the note's.
                let own = (p.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard own.isEmpty || p.contents == free[at[0]].contents else { continue }
                kept.append(Kept(note: free[at[0]], popup: p, linked: false))
                free.remove(at: at[0])
            }
        }
        for k in kept { k.note.page?.removeAnnotation(k.popup) }
        if NotePopups.state(of: doc) != before {
            for k in kept { k.note.page?.addAnnotation(k.popup) }
            kept = []
            return false
        }
        return true
    }

    /// Every annotation but popups, page by page: kind, text, whether it has a popup.
    private static func state(of doc: PDFDocument) -> [[String]] {
        (0..<doc.pageCount).map { i in
            (doc.page(at: i)?.annotations ?? []).filter { $0.type != "Popup" }
                .map { "\($0.type ?? "")|\($0.popup != nil)|\($0.contents ?? "")" }
        }
    }

    /// What the file must hold: every annotation but popups, in order, notes with their text.
    private static func expectation(of doc: PDFDocument) -> [[NoteCheck]] {
        (0..<doc.pageCount).map { i in
            (doc.page(at: i)?.annotations ?? []).filter { $0.type != "Popup" }
                .map { NoteCheck(subtype: $0.type ?? "", contents: isNote($0) ? $0.contents : nil) }
        }
    }

    /// A sticky note's box in the file: Lemma keeps a sticky note in memory as a point (its box's
    /// top-left), and PDFKit 27 would write that point; other readers then show nothing.
    static let stickyBox: CGFloat = 24

    /// Runs `body` with every kept popup back on its note's page (and the orphans too, if asked)
    /// and sticky notes at their full size, then puts things back as they were.
    private func attached<T>(_ doc: PDFDocument, orphans: Bool, _ body: () -> T) -> T {
        var added: [(PDFAnnotation, PDFPage)] = []
        for k in kept where k.linked || orphans {
            guard let page = k.note.page else { continue }   // its note was deleted
            // PDFKit may have put it back itself (after an undo, say): never list it twice.
            guard !page.annotations.contains(where: { $0 === k.popup }) else { continue }
            page.addAnnotation(k.popup)
            added.append((k.popup, page))
        }
        var points: [(PDFAnnotation, CGRect)] = []
        for i in 0..<doc.pageCount {
            for a in doc.page(at: i)?.annotations ?? [] where a.type == "Text" && a.bounds.width < 0.01 && a.bounds.height < 0.01 {
                points.append((a, a.bounds))
                let b = a.bounds
                a.bounds = CGRect(x: b.minX, y: b.maxY - NotePopups.stickyBox, width: NotePopups.stickyBox, height: NotePopups.stickyBox)
            }
        }
        defer {
            for (a, b) in points { a.bounds = b }
            for (p, page) in added { page.removeAnnotation(p) }
        }
        return body()
    }

    // MARK: Save

    /// What PDFKit writes with every popup back on its page: the file as Lemma wrote it before.
    func pdfKitData(for doc: PDFDocument) -> Data? { attached(doc, orphans: true) { doc.dataRepresentation() } }

    /// The file to write for `doc`: PDFKit's, with a linked popup for every note with text.
    /// Nil if no file can be written that holds every note as it is in memory.
    func fileData(for doc: PDFDocument) -> Data? {
        // Taken before anything is put back on the pages, and checked again after.
        let expected = NotePopups.expectation(of: doc)
        let pages = doc.pageCount
        /// PDFKit's file, as before, if it holds every note.
        func plain(_ why: String) -> Data? {
            let data = pdfKitData(for: doc)
            guard NotePopups.expectation(of: doc) == expected else { lastWrite = "refused: notes changed while writing"; return nil }
            guard let data, NotePopups.check(data, pages: pages, expected: expected, links: false) == nil else {
                lastWrite = "refused: PDFKit's file lacks notes"; return nil
            }
            lastWrite = why
            return data
        }
        if NotePopups.noWrite { return plain("unchanged: disabled") }
        var plan: [Int: [Int: PopupPatch.Want]] = [:]
        guard let base: Data = attached(doc, orphans: false, {
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i) else { continue }
                var wants: [Int: PopupPatch.Want] = [:]
                // Every note: what PDFKit writes decides which need a popup (it keeps some links,
                // and gives a new sticky note a popup it then does not write).
                // Counted among the annotations that are not popups: PDFKit lists popups in memory
                // that it does not write.
                for (j, a) in page.annotations.filter({ $0.type != "Popup" }).enumerated() where NotePopups.isNote(a) {
                    let orphan = kept.first { !$0.linked && $0.note === a }?.popup
                    wants[j] = PopupPatch.Want(subtype: a.type ?? "", rect: orphan?.bounds,
                                               open: orphan.map { ($0.value(forAnnotationKey: .open) as? Bool) ?? false } ?? false)
                }
                if !wants.isEmpty { plan[i] = wants }
            }
            return doc.dataRepresentation()
        }) else { return plain("fallback: PDFKit wrote nothing") }
        guard NotePopups.expectation(of: doc) == expected else { lastWrite = "refused: notes changed while writing"; return nil }
        let patched: Data
        do { patched = try PopupPatch.apply(to: base, pages: pages, plan: plan) }
        catch { return plain("fallback: \(error)") }
        if let problem = NotePopups.check(patched, pages: pages, expected: expected, links: true) {
            return plain("fallback: \(problem)")
        }
        lastWrite = patched.count == base.count ? "unchanged" : "patched"
        return patched
    }

    // MARK: Checking the file

    struct NoteCheck: Equatable { let subtype: String; let contents: String? }

    /// Reads `data` back independently of PDFKit (Core Graphics' parser) and returns what is
    /// wrong with it, if anything: every annotation but popups is there, in order, notes with
    /// their text, and (if `links`) every note's popup is linked both ways and listed on its page.
    static func check(_ data: Data, pages: Int, expected: [[NoteCheck]], links: Bool) -> String? {
        guard let provider = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(provider) else { return "unreadable" }
        if doc.isEncrypted && !doc.isUnlocked && !doc.unlockWithPassword("") { return "locked" }
        guard doc.numberOfPages == pages, PDFDocument(data: data)?.pageCount == pages else { return "page count" }
        for i in 0..<pages {
            guard let page = doc.page(at: i + 1)?.dictionary else { return "page \(i + 1) unreadable" }
            var dicts: [CGPDFDictionaryRef] = []
            var arr: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(page, "Annots", &arr), let arr {
                for j in 0..<CGPDFArrayGetCount(arr) {
                    var d: CGPDFDictionaryRef?
                    if CGPDFArrayGetDictionary(arr, j, &d), let d { dicts.append(d) }
                }
            }
            let listed = Set(dicts)
            var found: [NoteCheck] = []
            for d in dicts {
                let t = name(d, "Subtype") ?? ""
                if t == "Popup" { continue }
                let isNote = (t == "Text" || markupTypes.contains(t)) && !(text(d, "Contents") ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                found.append(NoteCheck(subtype: t, contents: isNote ? text(d, "Contents") : nil))
                guard isNote, links else { continue }
                var p: CGPDFDictionaryRef?, parent: CGPDFDictionaryRef?
                guard CGPDFDictionaryGetDictionary(d, "Popup", &p), let p else { return "page \(i + 1): a note has no popup" }
                guard name(p, "Subtype") == "Popup", CGPDFDictionaryGetDictionary(p, "Parent", &parent),
                      parent == d else { return "page \(i + 1): a popup does not point back" }
                guard listed.contains(p) else { return "page \(i + 1): a popup is not on its page" }
            }
            guard found == expected[i] else { return "page \(i + 1): annotations differ" }
        }
        return nil
    }

    private static func name(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
        var n: UnsafePointer<CChar>?
        return CGPDFDictionaryGetName(d, k, &n) ? n.map { String(cString: $0) } : nil
    }

    private static func text(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
        var s: CGPDFStringRef?
        guard CGPDFDictionaryGetString(d, k, &s), let s else { return nil }
        return CGPDFStringCopyTextString(s) as String?
    }
}

/// Appends popups to a PDF that PDFKit wrote: a classic cross-reference table, annotations as
/// indirect objects. Anything else is refused (and the caller writes PDFKit's file as it is).
enum PopupPatch {
    struct Want {
        let subtype: String
        /// Where an old popup of this note was; nil puts it where Preview would.
        let rect: CGRect?
        let open: Bool
    }

    struct Refused: Error, CustomStringConvertible {
        let description: String
        init(_ d: String) { description = d }
    }

    /// `plan[page][i]`: the i-th annotation on that page is a note, to be linked to a popup. Also lists on its page any
    /// popup that a note points at but the page does not.
    static func apply(to data: Data, pages: Int, plan: [Int: [Int: Want]]) throws -> Data {
        let pdf = try RawPDF(data)
        let pageRefs = try pdf.pageRefs()
        guard pageRefs.count == pages else { throw Refused("page tree has \(pageRefs.count) pages") }
        var next = pdf.size
        var out: [(Int, Int, Data)] = []   // object, generation, body
        var emitted: Set<Int> = []
        func emit(_ ref: RawPDF.Ref, _ body: Data) throws {
            guard emitted.insert(ref.num).inserted else { throw Refused("object \(ref.num) changed twice") }
            out.append((ref.num, ref.gen, body))
        }

        for (i, pageRef) in pageRefs.enumerated() {
            let page = try pdf.object(pageRef)
            guard case .dict(let pd) = page.value else { throw Refused("page \(i + 1) is not a dictionary") }
            let wants = plan[i] ?? [:]
            guard let annotsEntry = pd["Annots"] else {
                if wants.isEmpty { continue } else { throw Refused("page \(i + 1) has no annotations") }
            }
            // The annotations array, in the page or an object of its own.
            var arrayRef: RawPDF.Ref?
            var array = annotsEntry
            if case .ref(let r) = annotsEntry.value { arrayRef = r; array = try pdf.object(r) }
            guard case .array(let items) = array.value else { throw Refused("page \(i + 1): annotations are not an array") }
            let listed = Set(items.compactMap { if case .ref(let r) = $0.value { return r } else { return nil } })

            var add: [RawPDF.Ref] = []
            var j = -1   // index among the annotations that are not popups
            for item in items {
                let obj: RawPDF.Item
                if case .ref(let r) = item.value {
                    // A reference to nothing (a deleted object) is no annotation, as PDFKit reads it.
                    guard let o = try? pdf.object(r) else { continue }
                    obj = o
                } else { obj = item }
                guard case .dict(let d) = obj.value else { continue }
                if d.name("Subtype") == "Popup" { continue }
                j += 1
                guard case .ref(let ref) = item.value else {
                    // An annotation written inside the array: never one Lemma adds a popup to.
                    if wants[j] != nil { throw Refused("page \(i + 1): annotation \(j) is inline") }
                    continue
                }
                if let want = wants[j] {
                    // Already linked both ways: only make sure its popup is on the page.
                    if case .ref(let p)? = d["Popup"]?.value, case .dict(let pd)? = try? pdf.object(p).value,
                       pd.name("Subtype") == "Popup", case .ref(let back)? = pd["Parent"]?.value, back == ref {
                        if !listed.contains(p) { add.append(p) }
                        continue
                    }
                    guard d.name("Subtype") == want.subtype else { throw Refused("page \(i + 1): annotation \(j) is not a \(want.subtype)") }
                    guard let r = d.rect("Rect") else { throw Refused("page \(i + 1): annotation \(j) has no box") }
                    let box = want.rect ?? CGRect(x: r.maxX + 4, y: r.maxY + 4, width: 72, height: 36)
                    let popup = RawPDF.Ref(num: next, gen: 0); next += 1
                    var body = "<< /Type /Annot /Subtype /Popup /Parent \(ref.num) \(ref.gen) R /Rect [\(fmt(box.minX)) \(fmt(box.minY)) \(fmt(box.maxX)) \(fmt(box.maxY))] /Open \(want.open) /F 28"
                    if let c = d["C"] { body += " /C " + String(decoding: pdf.bytes(c.range), as: UTF8.self) }
                    body += " >>"
                    try emit(popup, Data(body.utf8))
                    // The note as written, pointing at its new popup. A /Popup it already has points
                    // at a popup PDFKit does not see (old Preview files hold such stray copies).
                    var note = pdf.bytes(obj.range)
                    let link = Data("\(popup.num) 0 R".utf8)
                    if let old = d["Popup"] {
                        note.replaceSubrange(old.range.lowerBound - obj.range.lowerBound ..< old.range.upperBound - obj.range.lowerBound, with: link)
                    } else {
                        note.removeLast(2)
                        note += Data(" /Popup ".utf8) + link + Data(" >>".utf8)
                    }
                    try emit(ref, note)
                    add.append(popup)
                } else if NotePopups.markupOrText(d.name("Subtype")), case .ref(let p)? = d["Popup"]?.value, !listed.contains(p),
                          case .dict(let pd)? = try? pdf.object(p).value, pd.name("Subtype") == "Popup",
                          case .ref(let back)? = pd["Parent"]?.value, back == ref {
                    // A linked popup PDFKit wrote but did not list on the page.
                    add.append(p)
                }
            }
            if let maxWanted = wants.keys.max(), maxWanted > j { throw Refused("page \(i + 1): fewer annotations than expected") }
            guard !add.isEmpty else { continue }
            // The array as written, with the new popups at its end.
            var newArray = pdf.bytes(array.range)
            newArray.removeLast()
            newArray += Data(add.map { " \($0.num) \($0.gen) R" }.joined().utf8) + Data("]".utf8)
            if let arrayRef {
                try emit(arrayRef, newArray)
            } else {
                var body = pdf.bytes(page.range)
                let r = annotsEntry.range.lowerBound - page.range.lowerBound ..< annotsEntry.range.upperBound - page.range.lowerBound
                body.replaceSubrange(r, with: newArray)
                try emit(pageRef, body)
            }
        }
        guard !out.isEmpty else { return data }

        // The incremental update: the changed and new objects, their cross-reference section,
        // and a trailer pointing back at PDFKit's.
        var tail = Data()
        if data.last != 0x0A && data.last != 0x0D { tail.append(0x0A) }
        var offsets: [Int: (Int, Int)] = [:]
        for (num, gen, body) in out {
            offsets[num] = (data.count + tail.count, gen)
            tail.append(Data("\(num) \(gen) obj\n".utf8))
            tail.append(body)
            tail.append(Data("\nendobj\n".utf8))
        }
        let xrefAt = data.count + tail.count
        tail += Data("xref\n".utf8)
        let nums = offsets.keys.sorted()
        var k = 0
        while k < nums.count {
            var e = k
            while e + 1 < nums.count && nums[e + 1] == nums[e] + 1 { e += 1 }
            tail += Data("\(nums[k]) \(e - k + 1)\n".utf8)
            for n in nums[k]...nums[e] {
                let (off, gen) = offsets[n]!
                tail += Data(String(format: "%010d %05d n\r\n", off, gen).utf8)
            }
            k = e + 1
        }
        var trailer = "trailer\n<< /Size \(next) /Prev \(pdf.xrefOffset)"
        for key in ["Root", "Info", "ID", "Encrypt"] {
            if let v = pdf.trailer[key] { trailer += " /\(key) " + String(decoding: pdf.bytes(v.range), as: UTF8.self) }
        }
        trailer += " >>\nstartxref\n\(xrefAt)\n%%EOF\n"
        tail += Data(trailer.utf8)
        return data + tail
    }

    private static func fmt(_ v: CGFloat) -> String {
        let s = String(format: "%.2f", Double(v))
        var t = s
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t == "-0" ? "0" : t
    }
}

/// Just enough of a PDF reader for `PopupPatch`: a classic cross-reference table and the objects
/// it lists, each value with the bytes it came from.
struct RawPDF {
    struct Ref: Hashable { let num: Int; let gen: Int }

    indirect enum Value {
        case dict(Dict), array([Item]), ref(Ref), name(String), num(Double), other
    }
    struct Item { let value: Value; let range: Range<Int> }
    struct Dict {
        var entries: [String: Item] = [:]
        subscript(_ k: String) -> Item? { entries[k] }
        func name(_ k: String) -> String? { if case .name(let n)? = entries[k]?.value { return n }; return nil }
        func rect(_ k: String) -> CGRect? {
            guard case .array(let a)? = entries[k]?.value, a.count == 4 else { return nil }
            let v = a.compactMap { if case .num(let x) = $0.value { return x } else { return nil } }
            guard v.count == 4 else { return nil }
            return CGRect(x: min(v[0], v[2]), y: min(v[1], v[3]), width: abs(v[2] - v[0]), height: abs(v[3] - v[1]))
        }
    }

    let data: [UInt8]
    let xrefOffset: Int
    let trailer: Dict
    let size: Int
    private var offsets: [Int: Int] = [:]

    init(_ d: Data) throws {
        data = [UInt8](d)
        // startxref, near the end.
        let tailStart = max(0, data.count - 1024)
        guard let sx = RawPDF.lastIndex(of: Array("startxref".utf8), in: data, from: tailStart) else { throw PopupPatch.Refused("no startxref") }
        var p = sx + 9
        RawPDF.skipSpace(data, &p)
        var digits = 0
        while p < data.count, data[p] >= 0x30, data[p] <= 0x39 { digits = digits * 10 + Int(data[p] - 0x30); p += 1 }
        xrefOffset = digits
        p = digits
        guard p + 4 <= data.count, Array(data[p..<p + 4]) == Array("xref".utf8) else { throw PopupPatch.Refused("not a classic cross-reference table") }
        p += 4
        var offs: [Int: Int] = [:]
        while true {
            RawPDF.skipSpace(data, &p)
            if p + 7 <= data.count, Array(data[p..<p + 7]) == Array("trailer".utf8) { p += 7; break }
            guard let start = RawPDF.int(data, &p), let count = RawPDF.int(data, &p) else { throw PopupPatch.Refused("bad cross-reference table") }
            RawPDF.skipSpace(data, &p)
            for n in 0..<count {
                guard p + 18 <= data.count else { throw PopupPatch.Refused("short cross-reference table") }
                let line = String(decoding: data[p..<p + 18], as: UTF8.self)
                let parts = line.split(separator: " ")
                guard parts.count == 3, let off = Int(parts[0]) else { throw PopupPatch.Refused("bad cross-reference entry") }
                if parts[2] == "n" { offs[start + n] = off }
                p += 20
            }
        }
        offsets = offs
        var parser = Parser(data: data, pos: p)
        guard case .dict(let t) = try parser.value().value else { throw PopupPatch.Refused("bad trailer") }
        trailer = t
        if t["Prev"] != nil || t["XRefStm"] != nil { throw PopupPatch.Refused("already updated incrementally") }
        guard let sizeItem = t["Size"], let s = Int(String(decoding: data[sizeItem.range], as: UTF8.self)) else { throw PopupPatch.Refused("no /Size") }
        size = s
    }

    func bytes(_ r: Range<Int>) -> Data { Data(data[r]) }

    /// The object's value, its range covering exactly the value (no `obj`/`endobj`).
    func object(_ ref: Ref) throws -> Item {
        guard let off = offsets[ref.num] else { throw PopupPatch.Refused("object \(ref.num) not in the table") }
        var p = off
        guard RawPDF.int(data, &p) == ref.num, RawPDF.int(data, &p) == ref.gen else { throw PopupPatch.Refused("object \(ref.num) is not where the table says") }
        RawPDF.skipSpace(data, &p)
        guard p + 3 <= data.count, Array(data[p..<p + 3]) == Array("obj".utf8) else { throw PopupPatch.Refused("object \(ref.num) has no obj") }
        var parser = Parser(data: data, pos: p + 3)
        return try parser.value()
    }

    /// The pages in order, from the catalog's page tree.
    func pageRefs() throws -> [Ref] {
        guard case .ref(let root)? = trailer["Root"]?.value, case .dict(let cat) = try object(root).value,
              case .ref(let pages)? = cat["Pages"]?.value else { throw PopupPatch.Refused("no page tree") }
        var out: [Ref] = []
        var seen: Set<Ref> = []
        func walk(_ r: Ref, depth: Int) throws {
            guard depth < 64, seen.insert(r).inserted else { throw PopupPatch.Refused("page tree loops") }
            guard case .dict(let d) = try object(r).value else { throw PopupPatch.Refused("bad page tree node") }
            if d.name("Type") == "Page" { out.append(r); return }
            guard case .array(let kids)? = d["Kids"]?.value else {
                if d["Kids"] == nil, d["Contents"] != nil || d["MediaBox"] != nil { out.append(r); return }
                throw PopupPatch.Refused("page tree node without kids")
            }
            for k in kids { guard case .ref(let kr) = k.value else { throw PopupPatch.Refused("inline page") }; try walk(kr, depth: depth + 1) }
        }
        try walk(pages, depth: 0)
        return out
    }

    // MARK: Lexing

    static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00 }
    static func isDelim(_ c: UInt8) -> Bool { "()<>[]{}/%".utf8.contains(c) }

    static func skipSpace(_ d: [UInt8], _ p: inout Int) {
        while p < d.count {
            if isSpace(d[p]) { p += 1 }
            else if d[p] == 0x25 { while p < d.count, d[p] != 0x0A, d[p] != 0x0D { p += 1 } }   // comment
            else { break }
        }
    }

    static func int(_ d: [UInt8], _ p: inout Int) -> Int? {
        skipSpace(d, &p)
        let s = p
        while p < d.count, d[p] >= 0x30, d[p] <= 0x39 { p += 1 }
        return p > s ? Int(String(decoding: d[s..<p], as: UTF8.self)) : nil
    }

    static func lastIndex(of needle: [UInt8], in d: [UInt8], from: Int) -> Int? {
        guard d.count >= needle.count else { return nil }
        var i = d.count - needle.count
        while i >= from { if Array(d[i..<i + needle.count]) == needle { return i }; i -= 1 }
        return nil
    }

    struct Parser {
        let data: [UInt8]
        var pos: Int

        mutating func value() throws -> Item {
            RawPDF.skipSpace(data, &pos)
            guard pos < data.count else { throw PopupPatch.Refused("unexpected end") }
            let start = pos
            let c = data[pos]
            switch c {
            case 0x3C where pos + 1 < data.count && data[pos + 1] == 0x3C:   // <<
                pos += 2
                var d = Dict()
                while true {
                    RawPDF.skipSpace(data, &pos)
                    guard pos + 1 < data.count else { throw PopupPatch.Refused("unterminated dictionary") }
                    if data[pos] == 0x3E && data[pos + 1] == 0x3E { pos += 2; break }
                    guard data[pos] == 0x2F else { throw PopupPatch.Refused("dictionary key is not a name") }
                    let k = name()
                    d.entries[k] = try value()
                }
                return Item(value: .dict(d), range: start..<pos)
            case 0x3C:   // hex string
                while pos < data.count, data[pos] != 0x3E { pos += 1 }
                pos += 1
                return Item(value: .other, range: start..<pos)
            case 0x28:   // literal string
                var depth = 0
                while pos < data.count {
                    let ch = data[pos]
                    if ch == 0x5C { pos += 2; continue }
                    if ch == 0x28 { depth += 1 } else if ch == 0x29 { depth -= 1; if depth == 0 { pos += 1; break } }
                    pos += 1
                }
                return Item(value: .other, range: start..<pos)
            case 0x5B:   // [
                pos += 1
                var items: [Item] = []
                while true {
                    RawPDF.skipSpace(data, &pos)
                    guard pos < data.count else { throw PopupPatch.Refused("unterminated array") }
                    if data[pos] == 0x5D { pos += 1; break }
                    items.append(try value())
                }
                return Item(value: .array(items), range: start..<pos)
            case 0x2F:
                let n = name()
                return Item(value: .name(n), range: start..<pos)
            default:
                // A number, maybe the start of "n g R"; or true/false/null.
                let tok = token()
                if let n = Int(tok) {
                    var p = pos
                    if let g = RawPDF.int(data, &p) {
                        RawPDF.skipSpace(data, &p)
                        if p < data.count, data[p] == 0x52, p + 1 >= data.count || RawPDF.isSpace(data[p + 1]) || RawPDF.isDelim(data[p + 1]) {
                            pos = p + 1
                            return Item(value: .ref(Ref(num: n, gen: g)), range: start..<pos)
                        }
                    }
                }
                guard !tok.isEmpty else { throw PopupPatch.Refused("unexpected byte \(c)") }
                if tok == "stream" || tok == "endobj" { throw PopupPatch.Refused("unexpected \(tok)") }
                if let x = Double(tok) { return Item(value: .num(x), range: start..<pos) }
                return Item(value: .other, range: start..<pos)
            }
        }

        private mutating func name() -> String {
            pos += 1
            let s = pos
            while pos < data.count, !RawPDF.isSpace(data[pos]), !RawPDF.isDelim(data[pos]) { pos += 1 }
            return String(decoding: data[s..<pos], as: UTF8.self)
        }

        private mutating func token() -> String {
            let s = pos
            while pos < data.count, !RawPDF.isSpace(data[pos]), !RawPDF.isDelim(data[pos]) { pos += 1 }
            return String(decoding: data[s..<pos], as: UTF8.self)
        }
    }
}
