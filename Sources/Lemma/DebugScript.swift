import AppKit
import PDFKit
import QuartzCore

/// LEMMA_SELFTEST=<dir>: drives the UI through a scripted session and writes
/// window snapshots there. Development aid only.
enum SelfTest {
    private static var activity: NSObjectProtocol?
    static func startIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["LEMMA_SELFTEST"] else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        // Keep timers honest while running in the background (no App Nap).
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "self-test")
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var steps: [(Double, () -> Void)] = []
        func wc() -> DocumentWindowController? {
            let wanted = ProcessInfo.processInfo.environment["LEMMA_SELFTEST_FILE"].map { URL(fileURLWithPath: $0).standardizedFileURL }
            return NSDocumentController.shared.documents.first { $0.fileURL?.standardizedFileURL == wanted }?.windowControllers.first as? DocumentWindowController
        }
        /// Real actions arrive as separate events, each closing its undo group; steps here run from
        /// timers, so close the group the previous step opened by hand.
        /// Steps run from timers, not events, so undo groups are explicit: every step is one group,
        /// and `undoLast` closes the current step's group before undoing the previous one.
        func um() -> UndoManager? { (wc()?.document as? NSDocument)?.undoManager }
        func undoLast() {
            guard let um = um() else { return }
            while um.groupingLevel > 0 { um.endUndoGrouping() }
            if um.undoActionName.isEmpty { um.undo() }   // the current step's empty group
            um.undo()                                    // the action we mean
            um.beginUndoGrouping()
        }
        let real = ProcessInfo.processInfo.environment["LEMMA_SELFTEST_REAL"] != nil
        func snap(_ name: String) {
            // On a real screen the shell captures the window itself when it sees this line.
            if real { print("snap", name); return }
            for (i, w) in NSApp.windows.enumerated() where w.isVisible {
                guard let view = w.contentView?.superview ?? w.contentView else { continue }
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                // PDFView draws through tiled layers that cacheDisplay misses; paint pages ourselves.
                if let wc = w.windowController as? DocumentWindowController, let doc = wc.reader.document {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                    let reader = wc.reader
                    let rInView = reader.convert(reader.bounds, to: view)
                    let flip = view.isFlipped
                    let ctx = NSGraphicsContext.current!.cgContext
                    let readerRect = flip ? CGRect(x: rInView.minX, y: view.bounds.height - rInView.maxY, width: rInView.width, height: rInView.height) : rInView
                    ctx.clip(to: readerRect)
                    ctx.setFillColor(NSColor(srgbRed: 0.918, green: 0.910, blue: 0.894, alpha: 1).cgColor)
                    ctx.fill(readerRect)
                    for i in 0..<doc.pageCount {
                        guard let page = doc.page(at: i) else { continue }
                        let pb = page.bounds(for: reader.displayBox)
                        let inReader = reader.convert(pb, from: page)
                        guard inReader.intersects(reader.bounds) else { continue }
                        var r = reader.convert(inReader, to: view)
                        if flip { r = CGRect(x: r.minX, y: view.bounds.height - r.maxY, width: r.width, height: r.height) }
                        ctx.saveGState()
                        ctx.translateBy(x: r.minX, y: r.minY)
                        ctx.scaleBy(x: r.width / pb.width, y: r.height / pb.height)
                        ctx.translateBy(x: -pb.minX, y: -pb.minY)
                        page.draw(with: reader.displayBox, to: ctx)
                        ctx.restoreGState()
                    }
                    ctx.resetClip()
                    // Floating views over the page (editing card, glass slip, peeks).
                    for sub in reader.overlayParent.subviews where !(sub is NSScrollView) && !sub.isHidden && sub.alphaValue > 0.01 {
                        guard let srep = sub.bitmapImageRepForCachingDisplay(in: sub.bounds) else { continue }
                        sub.cacheDisplay(in: sub.bounds, to: srep)
                        var r = sub.convert(sub.bounds, to: view)
                        if flip { r = CGRect(x: r.minX, y: view.bounds.height - r.maxY, width: r.width, height: r.height) }
                        if sub is NSGlassEffectView {
                            let path = CGPath(roundedRect: r, cornerWidth: 16, cornerHeight: 16, transform: nil)
                            ctx.addPath(path); ctx.setFillColor(NSColor(white: 0.97, alpha: 0.92).cgColor); ctx.fillPath()
                        }
                        srep.draw(in: r)
                    }
                    // The toolbar floats above the pages.
                    let barH = w.frame.height - w.contentLayoutRect.height
                    if let base = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: base)
                        let strip = CGRect(x: 0, y: view.bounds.height - barH, width: view.bounds.width, height: barH)
                        if let cg = base.cgImage, let crop = cg.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(cg.width), height: barH * CGFloat(cg.height) / view.bounds.height)) {
                            ctx.draw(crop, in: strip)
                        }
                    }
                    NSGraphicsContext.restoreGraphicsState()
                }
                let tag = w is NSPanel ? "panel" : (w.className.contains("Popover") ? "popover" : "win\(i)")
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: out.appendingPathComponent("\(name)-\(tag).png"))
            }
            print("snap", name)
        }
        steps.append((0.6, {
            NSApp.activate()
            print("documents at start:", NSDocumentController.shared.documents.map { $0.fileURL?.lastPathComponent ?? "?" })
            NSApp.windows.filter { $0 is NSPanel }.forEach { $0.close() }
            // Only ever touch the file we were given; close anything restored from a previous session.
            let wanted = ProcessInfo.processInfo.environment["LEMMA_SELFTEST_FILE"].map { URL(fileURLWithPath: $0).standardizedFileURL }
            for d in NSDocumentController.shared.documents where d.fileURL?.standardizedFileURL != wanted { d.close() }
            if NSDocumentController.shared.documents.isEmpty, let f = ProcessInfo.processInfo.environment["LEMMA_SELFTEST_FILE"] {
                NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: f), display: true) { d, _, e in
                    print("opened", d as Any, e as Any)
                }
            }
        }))
        steps.append((2.0, { snap("01-open") }))
        steps.append((0.5, {
            guard let wc = wc(), let doc = wc.reader.document else { return }
            let sel = doc.findString("admissible", withOptions: .caseInsensitive).first
            wc.reader.setCurrentSelection(sel, animate: false)
            wc.addComment(nil)
        }))
        steps.append((0.8, {
            wc()?.session?.debugType("""
            Admissible means: no prime $p$ has $\\{h_i \\bmod p\\}$ covering all of $\\Z/p\\Z$.
            \\[ \\#\\{h \\bmod p\\} < p \\quad\\text{for all } p. \\]
            """)
        }))
        steps.append((0.6, {
            print("session open at editing snap:", wc()?.session != nil, "first responder:", wc()?.window?.firstResponder.map { "\(type(of: $0))" } ?? "nil")
            if let s = wc()?.session {
                print("card frame", s.card.frame, "slip frame", s.slip.frame, "slip super", s.slip.superview as Any, "alpha", s.slip.alphaValue,
                      "reader bounds", wc()!.reader.bounds, "flipped", wc()!.reader.isFlipped)
            }
            snap("02-editing")
        }))
        steps.append((0.3, { wc()?.session?.close() }))
        steps.append((0.6, { snap("03-note") }))
        steps.append((0.3, { wc()?.showComments(nil) }))
        steps.append((0.8, { snap("04-sidebar") }))
        steps.append((0.3, {
            guard let wc = wc(), let doc = wc.reader.document, let page = doc.page(at: 0) else { return }
            // A second, free-standing note with heavier math.
            wc.reader(wc.reader, placeNoteAt: CGPoint(x: 330, y: 260), on: page)
        }))
        steps.append((0.6, {
            wc()?.session?.debugType("""
            \\begin{CD} A @>f>> B \\\\ @VgVV @VVhV \\\\ C @>k>> D \\end{CD}
            so $h\\circ f = k\\circ g$. Also \\textbf{bold}, \\emph{emph}, and an error $\\foo$.
            """)
        }))
        steps.append((0.6, { snap("05-second") }))
        steps.append((0.3, { wc()?.session?.close() }))
        // Folding, peeking and comment navigation.
        steps.append((0.4, {
            guard let wc = wc(), let doc = wc.document as? LemmaDocument, let first = doc.allNotes.first(where: { $0.ordinal == 1 }) else { return }
            wc.toggleFold(first)
            print("folded #1: \(first.isFolded), bounds \(first.bounds), ordinals \(doc.allNotes.map { $0.ordinal })")
            wc.reader(wc.reader, hover: first)
        }))
        steps.append((0.6, {
            print("overlay subviews:", wc()?.reader.overlayParent.subviews.map { "\(type(of: $0)) \($0.frame) a=\($0.alphaValue)" } ?? [])
            snap("05b-folded-peek")
        }))
        steps.append((0.2, {
            guard let wc = wc() else { return }
            wc.reader(wc.reader, hover: nil)
            wc.reader.select(nil)
            wc.nextComment(nil); let a = wc.reader.selectedNote?.ordinal
            wc.nextComment(nil); let b = wc.reader.selectedNote?.ordinal
            wc.previousComment(nil); let c = wc.reader.selectedNote?.ordinal
            print("next/next/prev ordinals:", a as Any, b as Any, c as Any)
            wc.foldAll(nil)
            print("after fold all:", (wc.document as? LemmaDocument)?.allNotes.map { $0.isFolded } ?? [])
            if let u = um() {
                u.endUndoGrouping()
                print("direct: name", u.undoActionName)
                u.undo()
                print("direct undo ->", (wc.document as? LemmaDocument)?.allNotes.map { $0.isFolded } ?? [], "redo name", u.redoActionName)
                u.redo()
                print("direct redo ->", (wc.document as? LemmaDocument)?.allNotes.map { $0.isFolded } ?? [])
                u.beginUndoGrouping()
            }
        }))
        steps.append((0.5, { snap("05c-all-folded") }))
        // Macros that belong to this paper.
        steps.append((0.2, {
            guard let wc = wc(), let doc = wc.document as? LemmaDocument else { return }
            wc.debugSetPaperMacros("\\newcommand{\\Hcal}{\\mathcal{H}}")
            let n = doc.allNotes.first { $0.ordinal == 1 }!
            let before = n.source
            n.source = "Paper macro: $\\Hcal = \\{h_1,\\dots,h_k\\}$"
            print("paper macro typesets without errors:", n.noteLayout.errors.isEmpty, n.noteLayout.errors)
            n.source = before
        }))
        // A sticky note written in another reader, with math in it.
        var foreign: PDFAnnotation?
        steps.append((0.3, {
            guard let wc = wc(), let page = wc.reader.document?.page(at: 0) else { return }
            let a = PDFAnnotation(bounds: CGRect(x: 520, y: 520, width: 20, height: 20), forType: .text, withProperties: nil)
            a.contents = "Is $k \\ge 105$ optimal? Maynard gets $k=50$ with $\\sum_{i} t_i \\le 1$."
            a.userName = "A. Colleague"
            page.addAnnotation(a)
            foreign = a
            NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
            print("foreign is listed:", NoteItem.isForeignComment(a))
        }))
        steps.append((0.6, { snap("05d-foreign") }))
        steps.append((0.3, {
            guard let wc = wc() else { return }
            let (shown, n) = wc.debugSearch("prime")
            print("search 'prime': results sidebar shown \(shown), \(n) matches")
        }))
        steps.append((0.8, { snap("05e-search") }))
        steps.append((0.2, {
            guard let wc = wc() else { return }
            let (shown, _) = wc.debugSearch("")
            print("search cleared: results sidebar shown \(shown), navigator collapsed \(wc.split.splitViewItems[0].isCollapsed)")
        }))
        steps.append((0.2, {
            guard let wc = wc(), let a = foreign, let page = a.page else { return }
            wc.notesPanel.onEdit?(.foreign(a, page))
            let notes = (wc.document as? LemmaDocument)?.allNotes ?? []
            print("after convert: \(notes.count) notes; sticky still on page: \(a.page != nil); last source: \(notes.last?.source ?? "")")
            undoLast()
            print("after undo convert: \((wc.document as? LemmaDocument)?.allNotes.count ?? -1) notes; sticky back: \(a.page != nil)")
        }))
        steps.append((0.2, {
            guard let wc = wc(), let doc = wc.document as? LemmaDocument else { return }
            if let copy = wc.debugReadingCopy(), let back = PDFDocument(data: copy) {
                try? copy.write(to: out.appendingPathComponent("reading-copy.pdf"))
                let stamps = (0..<back.pageCount).flatMap { back.page(at: $0)!.annotations.filter { $0.type == "Stamp" } }
                let bubbles = (0..<back.pageCount).flatMap { back.page(at: $0)!.annotations.filter { $0.type == "Highlight" && !($0.contents ?? "").isEmpty } }
                print("reading copy: \(stamps.count) comments, all expanded: \(stamps.allSatisfy { ($0.value(forAnnotationKey: MathNote.foldedKey) as? String) == "false" }), highlight bubbles: \(bubbles.count); live notes still folded: \(doc.allNotes.map { $0.isFolded })")
            }
            print("folded flags before saving folded.pdf:", doc.allNotes.map { "\($0.ordinal):\($0.isFolded)" })
            doc.save(to: out.appendingPathComponent("folded.pdf"), ofType: "com.adobe.pdf", for: .saveToOperation) { _ in
                if let back = PDFDocument(url: out.appendingPathComponent("folded.pdf")) {
                    LemmaDocument.adoptLemmaNotes(in: back)
                    let ns = (0..<back.pageCount).flatMap { back.page(at: $0)!.annotations.compactMap { $0 as? MathNote } }
                    print("folded.pdf reopened folded flags:", ns.map { $0.isFolded })
                }
            }
            _ = 0
        }))
        steps.append((0.5, {
            guard let d = wc()?.document as? NSDocument else { return }
            d.save(to: out.appendingPathComponent("saved.pdf"), ofType: "com.adobe.pdf", for: .saveToOperation) { err in
                print("saved", err as Any)
            }
        }))
        // Interaction checks with synthetic events.
        var dragged: MathNote?
        steps.append((0.5, {
            guard let wc = wc(), let w = wc.window, let doc = wc.reader.document else { return }
            let notes = (0..<doc.pageCount).flatMap { doc.page(at: $0)!.annotations.compactMap { $0 as? MathNote } }
            guard let n = notes.last, let page = n.page else { return }
            dragged = n
            let before = n.topLeft
            let c = wc.reader.convert(wc.reader.convert(CGPoint(x: n.bounds.midX, y: n.bounds.midY), from: page), to: nil)
            func ev(_ t: NSEvent.EventType, _ p: CGPoint, _ clicks: Int = 1) -> NSEvent {
                NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
            }
            for k in 1...5 { NSApp.postEvent(ev(.leftMouseDragged, CGPoint(x: c.x - CGFloat(k * 8), y: c.y + CGFloat(k * 6))), atStart: false) }
            NSApp.postEvent(ev(.leftMouseUp, CGPoint(x: c.x - 40, y: c.y + 30)), atStart: false)
            wc.reader.mouseDown(with: ev(.leftMouseDown, c))
            print("drag: moved from \(before) to \(n.topLeft); selected=\(wc.reader.selectedNote === n)")
        }))
        steps.append((0.4, {
            guard let wc = wc(), let n = dragged else { return }
            undoLast()
            print("undo move -> \(n.topLeft)")
            let del = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: wc.window!.windowNumber, context: nil, characters: "\u{7f}",
                                       charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51)!
            wc.window?.makeFirstResponder(wc.reader)
            wc.reader.select(n)
            wc.reader.keyDown(with: del)
            print("after delete, note on page: \(n.page != nil)")
            undoLast()
            print("after undo delete, note on page: \(n.page != nil); undo stack: \(wc.document?.undoManager?.undoActionName ?? "")")
        }))
        steps.append((0.4, {
            guard let wc = wc(), let w = wc.window, let n = dragged, let page = n.page else { return }
            let c = wc.reader.convert(wc.reader.convert(CGPoint(x: n.bounds.midX, y: n.bounds.midY), from: page), to: nil)
            let e = NSEvent.mouseEvent(with: .leftMouseDown, location: c, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
            wc.reader.mouseDown(with: e)
        }))
        steps.append((0.8, {
            print("double-click opened editor: \(wc()?.session != nil)")
            snap("07-reedit")
            wc()?.session?.close()
        }))
        steps.append((1.0, {
            snap("06-final")
            if let back = PDFDocument(url: out.appendingPathComponent("saved.pdf")) {
                LemmaDocument.adoptLemmaNotes(in: back)
                let notes = (0..<back.pageCount).flatMap { back.page(at: $0)!.annotations.compactMap { $0 as? MathNote } }
                print("reopened: \(notes.count) editable comments;", notes.map { $0.source.prefix(24) })
            }
            print("window undo manager is document's: \(wc()?.window?.undoManager === wc()?.document?.undoManager)")
            print("LM font available: \(NSFont(name: "LMRoman10-Regular", size: 10) != nil)")
            // Second generation: save in place, close, reopen through the controller, edit, save, reopen.
            guard let d = wc()?.document as? NSDocument, let url = d.fileURL else { return }
            d.save(to: url, ofType: "com.adobe.pdf", for: .saveOperation) { err in
                print("saved in place", err as Any)
                d.close()
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { nd, _, e in
                    guard let nd = nd as? LemmaDocument, let pdf = nd.pdf else { print("reopen failed", e as Any); return }
                    func count() -> (Int, Int, Int) {
                        var notes = 0, stamps = 0, hl = 0
                        for i in 0..<pdf.pageCount { for a in pdf.page(at: i)!.annotations {
                            if a is MathNote { notes += 1 } else if a.type == "Stamp" { stamps += 1 } else if a.type == "Highlight" { hl += 1 } } }
                        return (notes, stamps, hl)
                    }
                    print("gen2 (notes, raw stamps, highlights):", count(), "paper macros:", PaperMacros.get(pdf))
                    let first = nd.allNotes.first!
                    first.source = "Edited after reopen: $e^{i\\pi}+1=0$, naïve café — ``quoted''."
                    nd.updateChangeCount(.changeDone)
                    nd.save(to: url, ofType: "com.adobe.pdf", for: .saveOperation) { err in
                        nd.close()
                        let back = PDFDocument(url: url)!
                        LemmaDocument.adoptLemmaNotes(in: back)
                        let notes = (0..<back.pageCount).flatMap { back.page(at: $0)!.annotations.compactMap { $0 as? MathNote } }
                        let links = (0..<back.pageCount).flatMap { back.page(at: $0)!.annotations.filter { $0.type == "Highlight" } }
                            .map { $0.value(forAnnotationKey: MathNote.linkKey) as? String ?? "nil" }
                        print("gen3 notes:", notes.count, notes.map { $0.source })
                        print("gen3 highlight links:", links, "note links:", notes.map { $0.linkID ?? "nil" })
                        print("selftest done")
                        if ProcessInfo.processInfo.environment["LEMMA_SELFTEST_QUIT"] != nil { exit(0) }
                    }
                }
            }

        }))

        var t = 0.0
        for (i, (delay, f)) in steps.enumerated() {
            // On a real screen, leave time for the shell to capture the window between steps.
            t += real ? max(delay, 1.4) : delay
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                // Each step stands for one user action: close the undo group the previous one opened,
                // as the event loop does between real events.
                let u = um()
                if let u, u.groupsByEvent { u.groupsByEvent = false }
                u?.beginUndoGrouping()
                f()
                if let u, u.groupingLevel > 0 { u.endUndoGrouping() }
            }
        }
    }
}
