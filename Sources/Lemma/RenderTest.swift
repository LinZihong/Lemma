import AppKit
import PDFKit

/// Headless checks of typesetting and of how comments are stored.
enum RenderTest {
    /// `Lemma --inspect file.pdf`: opens a file the way the app does and lists its comments.
    static func inspect(_ path: String) -> Never {
        Settings.registerDefaults()
        Fonts.registerBundled()
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else { print("cannot open"); exit(2) }
        let migrated = Comments.migrateLegacy(in: doc)
        print("migrated legacy notes: \(migrated)")
        for i in 0..<doc.pageCount {
            for a in doc.page(at: i)!.annotations {
                let card = Comments.cardTopLeft(a).map { " card=\(Int($0.x)),\(Int($0.y))" } ?? ""
                print("p\(i + 1) \(a.type ?? "?") comment=\(Comments.isComment(a)) quads=\(Comments.lineRects(of: a).count)"
                      + " color=\(Comments.color(a).rawValue)\(card) popup=\(a.popup != nil) contents=\((a.contents ?? "").prefix(60).replacingOccurrences(of: "\n", with: "⏎"))")
            }
        }
        if let i = CommandLine.arguments.firstIndex(of: path), i + 1 < CommandLine.arguments.count {
            doc.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            print("wrote", CommandLine.arguments[i + 1])
        }
        exit(0)
    }

    /// `Lemma --font-sheet out.png`: one note typeset in each prose font, for comparing them.
    static func fontSheet(_ out: String) -> Never {
        Settings.registerDefaults()
        Fonts.registerBundled()
        let source = """
        Admissible means: no prime $p$ has $\\{h_i \\bmod p\\}$ covering all of $\\mathbb{Z}/p\\mathbb{Z}$. \
        Then for every $x \\ge 2$ the sieve gives $S(x) \\gg x/(\\log x)^k$, and \\emph{a fortiori} infinitely many $n$ work.
        \\[ \\sum_{n \\le N} \\Big(\\sum_{i=1}^k \\mathbf 1_{\\mathbb P}(n+h_i) - \\rho\\Big) w_n > 0. \\]
        """
        let scale: CGFloat = 2.6, cardW: CGFloat = 250, gap: CGFloat = 14
        let fonts = Settings.ProseFont.allCases
        var cells: [(String, NoteLayout)] = []
        for f in fonts {
            UserDefaults.standard.set(f.rawValue, forKey: "proseFont")
            cells.append((f.title, NoteLayout(source: source, preamble: Settings.preamble, fontSize: Settings.fontSize,
                                               maxWidth: cardW - 2 * CardStyle.padX)))
        }
        let cols = 2
        let cellH = cells.map { CardStyle.size(for: $0.1, author: nil, fontSize: Settings.fontSize).height }.max()! + 22
        let rows = (cells.count + cols - 1) / cols
        let W = (CGFloat(cols) * (cardW + gap) + gap), H = CGFloat(rows) * (cellH + gap) + gap
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(NSColor.white.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        for (i, (title, layout)) in cells.enumerated() {
            let c = CGFloat(i % cols), r = CGFloat(i / cols)
            let x = gap + c * (cardW + gap), top = H - gap - r * (cellH + gap)
            (title as NSString).draw(at: CGPoint(x: x, y: top - 12), withAttributes: [.font: NSFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: NSColor.gray])
            let size = CardStyle.size(for: layout, author: nil, fontSize: Settings.fontSize)
            CardStyle.draw(layout: layout, color: .yellow, author: nil, in: ctx,
                           rect: CGRect(x: x, y: top - 18 - size.height, width: size.width, height: size.height), fontSize: Settings.fontSize)
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        UserDefaults.standard.removeObject(forKey: "proseFont")
        exit(0)
    }

    /// `Lemma --render-test <in.pdf> <out.pdf> <source>`: highlights the first line of
    /// page 1 with a note, saves, reloads and checks the note survives as plain /Contents.
    static func run(_ args: [String]) -> Never {
        Settings.registerDefaults()
        Fonts.registerBundled()
        guard args.count >= 3, let doc = PDFDocument(url: URL(fileURLWithPath: args[0])) else {
            print("usage: --render-test in.pdf out.pdf source"); exit(2)
        }
        let page = doc.page(at: 0)!
        let t = Date()
        let layout = NoteLayout(source: args[2], preamble: Settings.preamble(for: doc), fontSize: Settings.fontSize,
                                maxWidth: Settings.maxWidth)
        print(String(format: "typeset in %.1f ms, size %@, errors %@", Date().timeIntervalSince(t) * 1000,
                     NSStringFromSize(layout.size), layout.errors))
        let box = page.bounds(for: .cropBox)
        let sel = page.selection(for: CGRect(x: box.minX, y: box.maxY - 200, width: box.width, height: 120))
        let a: PDFAnnotation
        if let sel, let h = Comments.makeHighlight(for: sel, on: page, color: .yellow) { a = h } else {
            a = Comments.makeSticky(at: CGPoint(x: 72, y: 700), color: .yellow)
        }
        a.contents = args[2]
        page.addAnnotation(a)
        doc.write(to: URL(fileURLWithPath: args[1]))
        let back = PDFDocument(url: URL(fileURLWithPath: args[1]))!
        let found = Comments.all(in: back).map { Comments.source($0.0) }
        print("reloaded:", found.contains(args[2]) ? "source matches" : "SOURCE MISMATCH: \(found)")
        exit(0)
    }
}
