import AppKit
import PDFKit

/// `Lemma --render-test <in.pdf> <out.pdf> <source>`: adds one comment to the
/// first page and saves, for headless checks of typesetting and persistence.
enum RenderTest {
    /// `Lemma --inspect file.pdf`: opens a file the way the app does and lists its comments.
    static func inspect(_ path: String) -> Never {
        Settings.registerDefaults()
        Fonts.registerBundled()
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else { print("cannot open"); exit(2) }
        let changed = LemmaDocument.adoptLemmaNotes(in: doc)
        print("edited elsewhere detected: \(changed)")
        for i in 0..<doc.pageCount {
            for a in doc.page(at: i)!.annotations {
                if let n = a as? MathNote {
                    print("p\(i + 1) note folded=\(n.isFolded) source=\(n.source.prefix(60)) previous=\(n.editedElsewhere?.prefix(40) ?? "-")")
                } else {
                    print("p\(i + 1) \(a.type ?? "?") foreign=\(NoteItem.isForeignComment(a)) contents=\((a.contents ?? "").prefix(50))")
                }
            }
        }
        exit(0)
    }

    static func run(_ args: [String]) -> Never {
        Settings.registerDefaults()
        Fonts.registerBundled()
        guard args.count >= 3, let doc = PDFDocument(url: URL(fileURLWithPath: args[0])) else {
            print("usage: --render-test in.pdf out.pdf source"); exit(2)
        }
        let page = doc.page(at: 0)!
        let t = Date()
        let note = MathNote(source: args[2], topLeft: CGPoint(x: 72, y: 700), color: .yellow,
                            fontSize: Settings.fontSize, maxWidth: Settings.maxWidth)
        print(String(format: "typeset in %.1f ms, size %@, errors %@", Date().timeIntervalSince(t) * 1000,
                     NSStringFromSize(note.bounds.size), note.noteLayout.errors))
        page.addAnnotation(note)
        note.bakes = true
        doc.write(to: URL(fileURLWithPath: args[1]))
        // Reload and confirm the comment round-trips.
        let back = PDFDocument(url: URL(fileURLWithPath: args[1]))!
        for a in back.page(at: 0)!.annotations {
            if let n = MathNote.restore(from: a) { print("restored:", n.source == args[2] ? "source matches" : "SOURCE MISMATCH: \(n.source)") }
        }
        exit(0)
    }
}
