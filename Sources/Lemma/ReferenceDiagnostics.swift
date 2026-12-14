import AppKit
import PDFKit

// MARK: - View ▸ Detected References

/// A window that shows at a glance what Lemma read in a document: for each kind of thing
/// (statements, equations, sections, bibliography, pages) how many it found and how many
/// references lead there, with a list of every reference below. Double-click a row to see it in
/// the document.
final class ReferenceListController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    enum Category: Int, CaseIterable {
        case statements, equations, sections, bibliography, pages, notFollowed
        var title: String {
            switch self {
            case .statements: return "Statements"
            case .equations: return "Equations"
            case .sections: return "Sections and chapters"
            case .bibliography: return "Bibliography"
            case .pages: return "Page numbers"
            case .notFollowed: return "Not followed"
            }
        }
    }

    struct Row {
        let page: Int
        let pageName: String
        let range: NSRange
        let text: String
        let result: String
        let category: Category
        let reason: String?   // for those not followed
        var jumps: Bool { category != .notFollowed }
    }

    private weak var reader: ReaderView?
    private var rows: [Row] = []
    private var shown: [Row] = []
    private var generation = 0
    private var overview = NSGridView()
    private let overviewHolder = NSView()
    private let status = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private let filter = NSPopUpButton()
    private let search = NSSearchField()

    init(reader: ReaderView) {
        self.reader = reader
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 620),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.minSize = NSSize(width: 560, height: 380)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        build()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        guard let content = window?.contentView else { return }
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor

        filter.addItems(withTitles: ["All references"] + Category.allCases.map(\.title))
        filter.target = self
        filter.action = #selector(refilter)
        search.placeholderString = "Search"
        search.delegate = self
        search.sendsSearchStringImmediately = true

        for (id, title, width) in [("page", "Page", 76.0), ("text", "Text", 240.0), ("result", "Goes to", 400.0)] {
            let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            c.title = title
            c.width = width
            c.minWidth = 50
            table.addTableColumn(c)
        }
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(reveal)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        let bar = NSStackView(views: [filter, NSView(), search])
        search.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderColor = .separatorColor
        box.fillColor = .quaternarySystemFill
        box.contentViewMargins = NSSize(width: 14, height: 12)
        box.contentView = overviewHolder
        box.titlePosition = .noTitle

        let stack = NSStackView(views: [box, status, bar, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(16, after: status)
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            box.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
        ])
    }

    /// The file being read: Lemma opens documents through NSDocument, so the PDF view's document
    /// has no URL of its own.
    private var fileURL: URL? {
        reader?.document?.documentURL ?? (reader?.window?.windowController?.document as? NSDocument)?.fileURL
    }

    /// Shows the window, reading the document again for the index the reader has now.
    func present() {
        guard reader != nil else { return }
        window?.title = "Detected References — " + (fileURL?.deletingPathExtension().lastPathComponent ?? "Document")
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        reload()
    }

    /// The reference index was built or rebuilt.
    func indexChanged() { if window?.isVisible == true { reload() } }

    private func reload() {
        guard let reader else { return }
        generation += 1
        let gen = generation
        rows = []
        refilter()
        window?.title = "Detected References — " + (fileURL?.deletingPathExtension().lastPathComponent ?? "Document")
        guard let index = reader.refIndex, let url = fileURL else {
            fillOverview(index: nil)
            status.stringValue = reader.document == nil ? "No document."
                : "Nothing read yet: a scan without text, or the book is still being read. This window fills in when it is done."
            return
        }
        fillOverview(index: index)
        status.stringValue = "Reading the pages…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let doc = PDFDocument(url: url) else { return }
            let found = Self.rows(of: doc, index: index)
            DispatchQueue.main.async {
                guard let self, self.generation == gen else { return }
                self.rows = found
                self.fillOverview(index: index)
                self.status.stringValue = "\(found.filter(\.jumps).count) references jump, \(found.filter { !$0.jumps }.count) are not followed. Where the document has links of its own, those are used instead and not listed here."
                self.refilter()
            }
        }
    }

    // MARK: The overview

    private func fillOverview(index: RefIndex?) {
        // A new grid each time: removing a grid's rows leaves their views behind.
        overview.removeFromSuperview()
        overview = NSGridView()
        overview.rowSpacing = 7
        overview.columnSpacing = 14
        overview.translatesAutoresizingMaskIntoConstraints = false
        overviewHolder.addSubview(overview)
        NSLayoutConstraint.activate([
            overview.leadingAnchor.constraint(equalTo: overviewHolder.leadingAnchor),
            overview.trailingAnchor.constraint(equalTo: overviewHolder.trailingAnchor),
            overview.topAnchor.constraint(equalTo: overviewHolder.topAnchor),
            overview.bottomAnchor.constraint(equalTo: overviewHolder.bottomAnchor),
        ])
        func header(_ s: String) -> NSTextField {
            let f = NSTextField(labelWithString: s)
            f.font = .systemFont(ofSize: 11, weight: .semibold)
            f.textColor = .secondaryLabelColor
            return f
        }
        overview.addRow(with: [NSView(), header("What"), header("In the book"), header("References"), header("Details")])
        let counted = !rows.isEmpty
        for c in Category.allCases {
            let refs = rows.filter { $0.category == c }.count
            let (found, details) = Self.found(c, index: index, rows: rows)
            // Green: found and used. Grey: none in this document. Orange: something looks off.
            let color: NSColor
            if index == nil { color = .tertiaryLabelColor }
            else if c == .notFollowed { color = refs == 0 ? .systemGreen : .systemGray }
            else if found == 0 && refs == 0 { color = .tertiaryLabelColor }
            else if counted && found > 0 && refs == 0 && c != .pages { color = .systemOrange }
            else { color = .systemGreen }
            let foundText = c == .notFollowed ? "—" : (c == .pages ? (found > 0 ? "yes" : "none") : (found > 0 ? "\(found)" : "none"))
            overview.addRow(with: [Self.dot(color), Self.cell(c.title, weight: .medium), Self.cell(foundText),
                                   Self.cell(counted ? "\(refs)" : "…"), Self.cell(details, secondary: true)])
        }
        overview.column(at: 0).width = 10
        overview.column(at: 1).width = 160
        overview.column(at: 2).width = 76
        overview.column(at: 3).width = 76
        overview.column(at: 2).xPlacement = .trailing
        overview.column(at: 3).xPlacement = .trailing
        overview.row(at: 0).bottomPadding = 2
    }

    private static func found(_ c: Category, index: RefIndex?, rows: [Row]) -> (Int, String) {
        guard let index else { return (0, "") }
        let statements = (index.targets.values.flatMap { $0 } + index.explicitTargets.values.flatMap { $0 } + Array(index.dashTargets.values))
        let isEquation: (RefTarget) -> Bool = { ["Display", "Equation"].contains($0.kind) }
        switch c {
        case .statements:
            let s = statements.filter { !isEquation($0) }
            let kinds = Dictionary(grouping: s, by: { $0.kind.prefix(1).uppercased() + $0.kind.dropFirst().lowercased() })
                .map { ($0.key, $0.value.count) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
            return (s.count, kinds.prefix(5).map { "\($0.0) \($0.1)" }.joined(separator: " · "))
        case .equations:
            return (statements.filter(isEquation).count, "")
        case .sections:
            let all = index.sectionTargets.values.flatMap { $0 }
            let chapters = all.filter { $0.target.kind == "Chapter" }.count
            return (all.count, all.isEmpty ? "" : "\(chapters) chapters, \(all.count - chapters) sections · from \(index.sectionsSource)")
        case .bibliography:
            return (index.citeTargets.count, "")
        case .pages:
            return (index.pagesSource == "none" ? 0 : 1, index.pagesSource == "none" ? "" : "from \(index.pagesSource)")
        case .notFollowed:
            let reasons = Dictionary(grouping: rows.compactMap(\.reason), by: { $0 }).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
            return (0, reasons.prefix(3).map { "\($0.0) \($0.1)" }.joined(separator: " · "))
        }
    }

    private static func dot(_ color: NSColor) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = 4.5
        v.layer?.backgroundColor = color.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([v.widthAnchor.constraint(equalToConstant: 9), v.heightAnchor.constraint(equalToConstant: 9)])
        return v
    }

    private static func cell(_ s: String, weight: NSFont.Weight = .regular, secondary: Bool = false) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: 12, weight: weight)
        f.textColor = secondary ? .secondaryLabelColor : .labelColor
        f.lineBreakMode = .byTruncatingTail
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return f
    }

    // MARK: Reading the document

    /// Every reference in the document, in reading order; those under a link of the document's
    /// own are left out (the link wins there).
    private static func rows(of doc: PDFDocument, index: RefIndex) -> [Row] {
        var out: [Row] = []
        for p in 0..<doc.pageCount {
            guard let page = doc.page(at: p) else { continue }
            let links = page.annotations.filter { $0.type == "Link" }.map(\.bounds)
            let here = name(ofPage: p, in: doc)
            for t in index.tokens(pageIndex: p, text: page.string ?? "") {
                let result: String, category: Category, why: String?
                switch t.resolution {
                case .target(let x) where x.isPage:
                    // The printed number, then where that is in the file when the two differ.
                    let file = x.pageIndex + 1
                    result = x.key.number == "\(file)" ? "Page \(file)" : "Printed page \(x.key.number) · page \(file) of the file"
                    category = .pages
                    why = nil
                case .target(let x):
                    result = "\(name(of: x)) · \(name(ofPage: x.pageIndex, in: doc))"
                    category = Self.category(of: x)
                    why = nil
                case .refused(let r):
                    why = reason(r)
                    result = "Not followed: \(why!)"
                    category = .notFollowed
                case .selfDefinition: continue
                }
                if !links.isEmpty, let sel = page.selection(for: t.range),
                   sel.selectionsByLine().contains(where: { l in links.contains { $0.intersects(l.bounds(for: page)) } }) { continue }
                let text = t.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                out.append(Row(page: p, pageName: here, range: t.range, text: text, result: result, category: category, reason: why))
            }
        }
        return out.sorted { ($0.page, $0.range.location) < ($1.page, $1.range.location) }
    }

    private static func category(of t: RefTarget) -> Category {
        switch t.kind {
        case "Page": return .pages
        case "Citation": return .bibliography
        case "Section", "Chapter": return .sections
        case "Display", "Equation": return .equations
        default: return .statements
        }
    }

    private static func name(ofPage i: Int, in doc: PDFDocument) -> String {
        let label = doc.page(at: i)?.label ?? "\(i + 1)"
        return label == "\(i + 1)" ? "p. \(label)" : "p. \(label) (\(i + 1))"
    }

    private static func name(of t: RefTarget) -> String {
        switch t.kind {
        case "Page": return "Page \(t.key.number)"
        case "Citation": return "[\(t.key.number)] in the bibliography"
        case "Paragraph", "Display", "Equation": return "(\(t.key.number))"
        default:
            let kind = t.kind.prefix(1).uppercased() + t.kind.dropFirst().lowercased()
            return "\(kind) \(t.key.number)"
        }
    }

    private static func reason(_ why: String) -> String {
        switch why {
        case "citation": return "cites another work"
        case "not found": return "nothing with this number"
        case "ambiguous": return "several with this number"
        case "kind mismatch": return "kind word does not match"
        case "unparsed": return "brackets not understood"
        case "no such section": return "no such section"
        case "no such page": return "no such page"
        case "no chapter here": return "outside the chapters"
        case "no such chapter": return "no such chapter"
        case "section or item": return "section or item"
        case "equation or statement": return "equation or statement"
        case "chapter in a work without chapters": return "no chapters here"
        default: return why
        }
    }

    // MARK: Filter, table, reveal

    @objc private func refilter() {
        let q = search.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        let pick = filter.indexOfSelectedItem - 1   // -1: all
        shown = rows.filter { r in
            (pick < 0 || r.category.rawValue == pick)
                && (q.isEmpty || r.text.lowercased().contains(q) || r.result.lowercased().contains(q) || r.pageName.lowercased().contains(q))
        }
        table.reloadData()
    }

    func controlTextDidChange(_ obj: Notification) { refilter() }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let id = tableColumn?.identifier else { return nil }
        let field = (tableView.makeView(withIdentifier: id, owner: self) as? NSTextField) ?? {
            let f = NSTextField(labelWithString: "")
            f.identifier = id
            f.lineBreakMode = .byTruncatingTail
            return f
        }()
        let r = shown[row]
        switch id.rawValue {
        case "page": field.stringValue = r.pageName; field.textColor = .secondaryLabelColor
        case "text": field.stringValue = r.text; field.textColor = .labelColor
        default: field.stringValue = r.result; field.textColor = r.jumps ? .labelColor : .secondaryLabelColor
        }
        field.toolTip = id.rawValue == "result" ? r.result : nil
        return field
    }

    @objc private func reveal() {
        let i = table.clickedRow
        guard i >= 0, i < shown.count, let reader, let page = reader.document?.page(at: shown[i].page),
              let sel = page.selection(for: shown[i].range) else { return }
        reader.go(to: sel)
        reader.setCurrentSelection(sel, animate: true)
        reader.window?.makeKeyAndOrderFront(nil)
    }
}
