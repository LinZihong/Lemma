import Foundation
import PDFKit

/// `Lemma --ref-test <pdf>`: builds the reference index and checks it against known cases
/// (from Hartshorne, Algebraic Geometry), then prints a summary and exits.
enum RefTest {
    // (id, page (1-based), needle, occurrence, atom, expected page (1-based) / 0 = itself / nil = no jump)
    static let hartshorne: [(Int, Int, String, Int, Int, Int?)] = [
        (1, 48, "(5.2)", 0, 0, 48), (2, 133, "(Ex. 5.14)", 0, 0, 141), (3, 133, "Lemma 5.14", 0, 0, 0),
        (4, 260, "(II, 8.18)", 0, 0, 194), (5, 260, "(II, 8.18)", 1, 0, 194), (6, 61, "(III, Ex. 5.3)", 0, 0, 245),
        (7, 410, "(1, 5.6.1)", 0, 0, 49), (8, 268, "(11, 7.1l)", 0, 0, 177), (9, 330, "(II. 7.8.5)", 0, 0, 174),
        (10, 389, "{III, Ex. 8.4)", 0, 0, 268), (11, 247, "(Ex. 3.1, Ex. 3.2, Ex. 4.1, Ex. 4.2)", 0, 0, 231),
        (12, 247, "(Ex. 3.1, Ex. 3.2, Ex. 4.1, Ex. 4.2)", 0, 2, 237), (13, 313, "(III, Ex. 3.1, Ex. 3.2, Ex. 4.2)", 0, 2, 237),
        (14, 129, "(5.2a and 5.5)", 0, 0, 125), (15, 129, "(5.2a and 5.5)", 0, 1, 128), (16, 99, "(Ex. 3.1-3.4)", 0, 1, 106),
        (17, 378, "(App. A, 4.1.2)", 0, 0, 448), (18, 345, "(App. B, Ex. 6.6)", 0, 0, 463), (19, 473, "(1.1) to (1.4)", 0, 0, 465),
        (20, 473, "(1.1) to (1.4)", 0, 1, 466), (21, 286, "(10.3A)", 0, 0, 285), (22, 239, "Serre's theorem (3.7)", 0, 0, 230),
        (23, 227, "(2. 7)", 0, 0, 223), (24, 239, "(E~. 4.4)", 0, 0, 238), (25, 230, "(II,\nEx. 5.6)", 0, 0, 139),
        (26, 279, "(II,\n8.22A)", 0, 0, 200), (27, 21, "(1.1.3)", 0, 0, 18), (28, 326, "(1)-(4) of (3.7)", 0, 0, 325),
        (29, 182, "(proof of 6.15)", 0, 0, 160), (30, 33, "(cf. Ex. 2.6)", 0, 0, 26), (31, 255, "(see II, 8.20.1)", 0, 0, 197),
        (32, 144, "(I, Ex. 5.4)", 0, 0, 51), (33, 27, "(Ex 1.10)", 0, 0, 23), (34, 22, "(1.11A)", 0, 0, 22),
        (35, 203, "[Hint: Apply (8.23)", 0, 0, 201), (36, 91, "(4.0.1)", 0, 0, 111), (37, 411, "(4.0.1)", 0, 0, 411),
        (38, 201, "(8.21Aa)", 0, 0, 199), (39, 226, "(2.1 0)", 0, 0, 224), (40, 113, "PROOF OF THEOREM 4.3", 0, 0, 112),
        (41, 224, "(II, Ex. 1.11)", 0, 0, 82), (42, 354, "(4.15B)", 0, 0, 343),
        // No jump.
        (50, 221, "Grothendieck (1, II, 2.2.1]", 0, 0, nil), (51, 210, "Hartshorne [5, V, 3.3, p. 205]", 0, 0, nil),
        (52, 251, "Godement [1, II, 7.3.3]", 0, 0, nil), (53, 267, "Godement [1, II,\n4.17.1 ]", 0, 0, nil),
        (54, 55, "Atiyah-Macdonald [1, Prop. 9.2, p. 94]", 0, 0, nil), (55, 214, "[3, (7.3)]", 0, 0, nil),
        (56, 33, "(3.3)", 0, 0, nil), (57, 22, "(1.8A)", 0, 0, nil), (58, 21, "(1.8Ab)", 0, 0, nil),
        (59, 486, "(10.3A)", 0, 0, nil), (60, 485, "(1.8A)", 0, 0, nil), (61, 232, "(II, §8)", 0, 0, 187),
        (62, 165, "(1)(1)", 0, 0, nil), (63, 36, "{(0,0)}", 0, 0, nil), (64, 368, "type (3,4)", 0, 0, nil),
        (66, 131, "Proposition 5.9.", 0, 0, 0), (67, 21, "Theorem l.SA.", 0, 0, nil), (68, 15, "(3.5)", 0, 0, nil),
    ]

    /// Arbarello-Cornalba-Griffiths-Harris: "(1.1) Lemma.", "Lemma (1.1)", one counter with displays, "of Chapter IV".
    static let acgh: [(Int, Int, String, Int, Int, Int?)] = [
        (101, 82, "Lemma (1.1)", 0, 0, 79), (102, 257, "Lemma (1.3)", 0, 0, 82), (103, 279, "Exercise A-3", 0, 0, 381),
        (104, 245, "(4.5)", 0, 0, 206), (105, 191, "(2.5)", 0, 0, 189), (106, 136, "Theorem (5.3)", 0, 0, 112),
        (107, 79, "(1.1) Lemma", 0, 0, 0), (108, 207, "(5.1) Theorem", 0, 0, 0), (109, 206, "( 4.4) Proposition", 0, 0, 0),
        (110, 244, "Corollary\n(4.5)", 0, 0, 206), (111, 284, "Exercise C-1", 0, 0, 213),
    ]

    static func run(_ path: String) -> Never {
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else { print("cannot open"); exit(1) }
        let t0 = Date()
        guard let index = RefIndex.build(doc) else { print("not indexed (no text layer, or linked)"); exit(0) }
        print(String(format: "index built in %.2f s", Date().timeIntervalSince(t0)))
        print("chapters:", index.chapters.map { "\($0.id)@\($0.firstPage + 1)" }.joined(separator: " "),
              "chapterRelative:", index.chapterRelative, "bare:", index.bareNS)
        var counts: [String: Int] = [:]
        for (k, v) in index.targets { counts["\(k.scope ?? "-") \(k.ns)", default: 0] += v.count }
        print("targets:", counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))

        // Every token in the book.
        var reasons: [String: Int] = [:]
        let t1 = Date()
        for p in 0..<doc.pageCount {
            for t in index.tokens(pageIndex: p, text: doc.page(at: p)?.string ?? "") {
                switch t.resolution {
                case .target: reasons["target", default: 0] += 1
                case .selfDefinition: reasons["self", default: 0] += 1
                case .refused(let r): reasons[r, default: 0] += 1
                }
            }
        }
        print(String(format: "tokens in %.2f s:", Date().timeIntervalSince(t1)), reasons.sorted { $0.value > $1.value })

        // Where the document links a reference itself, its link is the answer: compare.
        var agree = 0, disagree: [String] = []
        for p in 0..<doc.pageCount {
            guard let pg = doc.page(at: p), let text = pg.string else { continue }
            let links = pg.annotations.compactMap { a -> (CGRect, Int, CGFloat)? in
                guard let to = RefIndex.internalPage(of: a, in: doc) else { return nil }
                let d = a.destination ?? (a.action as? PDFActionGoTo)?.destination
                return (a.bounds, to, d?.point.y ?? 10_000)
            }
            guard !links.isEmpty else { continue }
            for t in index.tokens(pageIndex: p, text: text) {
                guard let target = t.target, let sel = pg.selection(for: t.range) else { continue }
                let rects = sel.selectionsByLine().map { $0.bounds(for: pg) }
                // The link most of the token lies on (a contents title touches the row above's link too).
                func overlap(_ l: (CGRect, Int, CGFloat)) -> CGFloat {
                    rects.reduce(0) { a, r in let i = r.intersection(l.0); return a + (i.isNull ? 0 : i.width * i.height) }
                }
                guard let link = links.filter({ overlap($0) > 0 }).max(by: { overlap($0) < overlap($1) }) else { continue }
                // An anchor at the foot of the page before is the same place (TeX puts it there when
                // the statement starts a page).
                let footBefore = link.1 == target.pageIndex - 1 && link.2 < 160
                if link.1 == target.pageIndex || footBefore { agree += 1 } else {
                    disagree.append("p\(p + 1)\t\(t.text.replacingOccurrences(of: "\n", with: " "))\tlemma p\(target.pageIndex + 1)\tlink p\(link.1 + 1)")
                }
            }
        }
        print("against the document's own links: agree \(agree), disagree \(disagree.count)")
        disagree.prefix(30).forEach { print("  DISAGREE", $0) }

        // LEMMA_REF_DUMP=<file>: every reference that would jump, with context, for review.
        if let out = ProcessInfo.processInfo.environment["LEMMA_REF_DUMP"] {
            var rows = ["page\ttoken\tcontext\ttarget_page\ttarget_kind\ttarget_line"]
            func clean(_ s: String) -> String { s.components(separatedBy: CharacterSet(charactersIn: "\n\r\u{2028}\u{2029}")).joined(separator: " ⏎ ").replacingOccurrences(of: "\t", with: " ") }
            for p in 0..<doc.pageCount {
                guard let text = doc.page(at: p)?.string else { continue }
                let s = text as NSString
                for t in index.tokens(pageIndex: p, text: text) {
                    guard let target = t.target, let tp = doc.page(at: target.pageIndex), let tt = tp.string as NSString? else { continue }
                    let ctx = s.substring(with: NSRange(location: max(0, t.range.location - 60),
                                                        length: min(s.length, t.range.location + t.range.length + 40) - max(0, t.range.location - 60)))
                    let line = tt.substring(with: NSRange(location: target.labelRange.location,
                                                          length: min(90, tt.length - target.labelRange.location)))
                    rows.append("\(p + 1)\t\(clean(t.text))\t\(clean(ctx))\t\(target.pageIndex + 1)\t\(target.kind)\t\(clean(line))")
                }
            }
            try? rows.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        }
        // LEMMA_REF_REFUSED=<file>: every token that does not jump, with the reason.
        if let out = ProcessInfo.processInfo.environment["LEMMA_REF_REFUSED"] {
            var rows = ["page\ttoken\treason\tcontext"]
            func clean(_ s: String) -> String { s.components(separatedBy: CharacterSet(charactersIn: "\n\r\u{2028}\u{2029}")).joined(separator: " ⏎ ").replacingOccurrences(of: "\t", with: " ") }
            for p in 0..<doc.pageCount {
                guard let text = doc.page(at: p)?.string else { continue }
                let s = text as NSString
                for t in index.tokens(pageIndex: p, text: text) {
                    guard case .refused(let why) = t.resolution else { continue }
                    let ctx = s.substring(with: NSRange(location: max(0, t.range.location - 50),
                                                        length: min(s.length, t.range.location + t.range.length + 30) - max(0, t.range.location - 50)))
                    rows.append("\(p + 1)\t\(clean(t.text))\t\(why)\t\(clean(ctx))")
                }
            }
            try? rows.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        }
        let lower = path.lowercased()
        let cases = lower.contains("hartshorne") ? hartshorne : lower.contains("geometry of algebraic curves") ? acgh : []
        guard !cases.isEmpty else { exit(0) }
        var fails = 0
        for (id, page, needle, occ, atom, expected) in cases {
            guard let pg = doc.page(at: page - 1), let text = pg.string else { continue }
            let s = text as NSString
            var at = NSRange(location: NSNotFound, length: 0), from = 0
            for _ in 0...occ {
                at = s.range(of: needle, range: NSRange(location: from, length: s.length - from))
                if at.location == NSNotFound { break }
                from = at.location + 1
            }
            guard at.location != NSNotFound else { print("SKIP \(id): needle not found"); fails += 1; continue }
            let toks = index.tokens(pageIndex: page - 1, text: text)
                .filter { NSIntersectionRange($0.range, at).length > 0 }
                .sorted { $0.range.location < $1.range.location }
            // A target wins over a refusal for the same spot (a kind word inside brackets, say).
            var got: Int?? = .some(nil)
            if !toks.isEmpty {
                let t = toks[min(atom, toks.count - 1)]
                let same = toks.filter { $0.range.location == t.range.location || NSIntersectionRange($0.range, t.range).length > 0 }
                if let target = same.compactMap(\.target).first { got = .some(target.pageIndex + 1) }
                else if same.contains(where: { if case .selfDefinition = $0.resolution { return true }; return false }) { got = .some(0) }
                // Geometry: the token's rectangle leads back to it.
                if let target = t.target, let sel = pg.selection(for: t.range) {
                    let r = sel.selectionsByLine().first?.bounds(for: pg) ?? sel.bounds(for: pg)
                    let back = ReaderView.refToken(at: CGPoint(x: r.midX, y: r.midY), in: toks, page: pg)
                    if back?.target?.pageIndex != target.pageIndex { print("  geometry mismatch for \(id)") }
                }
            }
            let ok = got! == expected
            if !ok { fails += 1 }
            print(ok ? "OK  " : "FAIL", id, "p\(page)", needle.replacingOccurrences(of: "\n", with: "⏎"), "->",
                  got!.map { $0 == 0 ? "itself" : "p\($0)" } ?? "none",
                  "expected", expected.map { $0 == 0 ? "itself" : "p\($0)" } ?? "none")
        }
        print("fails:", fails)
        exit(fails == 0 ? 0 : 2)
    }

    /// LEMMA_REFUI_TEST=<Hartshorne pdf>: opens it in a window and ⌘-clicks a reference, as a
    /// person would (an event through mouseDown), then checks the jump, the flash and Back.
    static func startUITestIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["LEMMA_REFUI_TEST"] else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: path), display: true) { doc, _, error in
            guard let wc = doc?.windowControllers.first as? DocumentWindowController else { print("could not open", error as Any); exit(1) }
            func waitForIndex(_ tries: Int) {
                if wc.reader.refIndex != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { run(wc) }; return }
                guard tries > 0 else { print("no index"); exit(1) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { waitForIndex(tries - 1) }
            }
            waitForIndex(60)
        }
    }

    private static func run(_ wc: DocumentWindowController) {
        let r = wc.reader
        guard let doc = r.document, let page = doc.page(at: 259), let text = page.string else { exit(1) }
        r.go(to: page)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            let at = (text as NSString).range(of: "(II, 8.18)")
            guard let sel = page.selection(for: NSRange(location: at.location + 1, length: 2)) else { print("no needle"); exit(1) }
            let b = sel.bounds(for: page)
            let pp = CGPoint(x: b.midX, y: b.midY)
            r.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: min(b.maxY + 150, page.bounds(for: .cropBox).maxY))))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                let w = wc.window!
                let c = r.convert(r.convert(pp, from: page), to: nil)
                print("token under the pointer:", r.refTarget(at: pp, on: page)?.0.text ?? "none")
                let backBefore = wc.trail.back.count
                let down = NSEvent.mouseEvent(with: .leftMouseDown, location: c, modifierFlags: [.command],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                let up = NSEvent.mouseEvent(with: .leftMouseUp, location: c, modifierFlags: [.command],
                                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                NSApp.postEvent(up, atStart: false)
                r.mouseDown(with: down)
                let flashed = (r.highlightedSelections ?? []).count
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    let shown = r.visiblePages.map { doc.index(for: $0) + 1 }
                    print("after ⌘-click: pages shown \(shown), expected 194 among them: \(shown.contains(194)); flash \(flashed > 0); back \(backBefore) -> \(wc.trail.back.count) top \(wc.trail.back.last?.label ?? "-"); contents \(wc.navigator.highlightedEntry ?? "-")")
                    wc.goBack(nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        let shown = r.visiblePages.map { doc.index(for: $0) + 1 }
                        print("after Back: pages shown \(shown), back at 260: \(shown.contains(260)); contents \(wc.navigator.highlightedEntry ?? "-")")
                        // A plain click on the same reference does nothing special.
                        let plain = NSEvent.mouseEvent(with: .leftMouseDown, location: c, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                        let plainUp = NSEvent.mouseEvent(with: .leftMouseUp, location: c, modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                        NSApp.postEvent(plainUp, atStart: false)
                        r.mouseDown(with: plain)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            let shown = r.visiblePages.map { doc.index(for: $0) + 1 }
                            print("plain click stays: \(shown.contains(260))")
                            exit(0)
                        }
                    }
                }
            }
        }
    }
}
