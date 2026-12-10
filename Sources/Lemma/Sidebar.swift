import AppKit
import PDFKit

enum SidebarMode: Int { case outline = 0, thumbnails = 1 }

// MARK: - Navigator (left sidebar): Contents and Pages

final class NavigatorViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate,
                                     NSTableViewDataSource, NSTableViewDelegate {
    weak var pdfView: ReaderView?
    /// Search results temporarily replace the navigator's content.
    private let resultsTable = NSTableView()
    private let resultsScroll = NSScrollView()
    private let resultsHeader = NSTextField(labelWithString: "")
    private var results: [PDFSelection] = []
    private var resultsQuery = ""
    /// Results grouped under a heading per page.
    private enum ResultRow { case page(String), match(Int) }
    private var resultRows: [ResultRow] = []
    private(set) var showingResults = false
    var onPickResult: ((Int) -> Void)?

    private let tabs = NSSegmentedControl(labels: ["Contents", "Pages"], trackingMode: .selectOne,
                                          target: nil, action: nil)
    private let container = NSView()
    private var thumbnails: PDFThumbnailView!
    private let outlineView = NSOutlineView()
    private let outlineScroll = NSScrollView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private(set) var mode: SidebarMode = .outline

    override func loadView() {
        let root = NSView()
        tabs.target = self
        tabs.action = #selector(tabChanged)
        tabs.segmentDistribution = .fillEqually
        tabs.controlSize = .regular
        tabs.translatesAutoresizingMaskIntoConstraints = false
        container.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(tabs)
        root.addSubview(container)

        thumbnails = PDFThumbnailView()
        thumbnails.thumbnailSize = NSSize(width: 120, height: 160)
        thumbnails.backgroundColor = .clear
        thumbnails.allowsDragging = false
        thumbnails.allowsMultipleSelection = false

        let col = NSTableColumn(identifier: .init("title"))
        outlineView.addTableColumn(col)
        outlineView.outlineTableColumn = col
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.action = #selector(outlineClicked)
        outlineView.rowSizeStyle = .default
        outlineScroll.documentView = outlineView
        outlineScroll.drawsBackground = false
        outlineScroll.hasVerticalScroller = true
        outlineScroll.automaticallyAdjustsContentInsets = false

        emptyLabel.alignment = .center
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        let rcol = NSTableColumn(identifier: .init("result"))
        resultsTable.addTableColumn(rcol)
        resultsTable.headerView = nil
        resultsTable.style = .sourceList
        resultsTable.dataSource = self
        resultsTable.delegate = self
        resultsTable.usesAutomaticRowHeights = true
        resultsTable.target = self
        resultsTable.action = #selector(resultClicked)
        resultsScroll.documentView = resultsTable
        resultsScroll.drawsBackground = false
        resultsScroll.hasVerticalScroller = true
        resultsHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        resultsHeader.textColor = .labelColor
        resultsHeader.lineBreakMode = .byTruncatingTail

        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 6),
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            tabs.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            container.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 8),
            container.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        show(.outline)
    }

    func attach(_ view: ReaderView) {
        pdfView = view
        thumbnails.pdfView = view
        outlineView.reloadData()
        expandTopLevel()
        show(hasOutline ? .outline : .thumbnails)
    }

    private var hasOutline: Bool { (pdfView?.document?.outlineRoot?.numberOfChildren ?? 0) > 0 }

    private func expandTopLevel() {
        guard let root = pdfView?.document?.outlineRoot else { return }
        for i in 0..<root.numberOfChildren {
            if let c = root.child(at: i), c.isOpen { outlineView.expandItem(c) }
        }
    }

    func show(_ m: SidebarMode) {
        mode = m
        tabs.selectedSegment = m.rawValue
        container.subviews.forEach { $0.removeFromSuperview() }
        let v: NSView = m == .outline ? outlineScroll : thumbnails
        v.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: container.topAnchor),
            v.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            v.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        if m == .outline && !hasOutline {
            emptyLabel.stringValue = "This PDF has no table of contents."
            container.addSubview(emptyLabel)
            NSLayoutConstraint.activate([
                emptyLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -40),
                emptyLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
                emptyLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            ])
        }
    }

    @objc private func tabChanged() {
        showingResults = false
        show(SidebarMode(rawValue: tabs.selectedSegment) ?? .outline)
    }

    // MARK: Search results

    func showResults(_ selections: [PDFSelection], query: String) {
        results = selections
        resultsQuery = query
        resultRows = []
        var lastPage: PDFPage?
        for (i, sel) in selections.enumerated() {
            if let p = sel.pages.first, p !== lastPage {
                lastPage = p
                let idx = (p.document?.index(for: p) ?? 0) + 1
                let label = p.label.flatMap { $0.isEmpty || $0 == "\(idx)" ? nil : $0 } ?? "\(idx)"
                resultRows.append(.page("Page \(label)"))
            }
            resultRows.append(.match(i))
        }
        resultsTable.reloadData()
        showingResults = true
        tabs.isHidden = true
        container.subviews.forEach { $0.removeFromSuperview() }
        resultsHeader.stringValue = selections.count == 1 ? "1 match for “\(query)”" : "\(selections.count) matches for “\(query)”"
        let stack = NSStackView(views: [resultsHeader, resultsScroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 0)
        stack.translatesAutoresizingMaskIntoConstraints = false
        resultsScroll.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            resultsScroll.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            resultsScroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        ])
        resultsTable.reloadData()
    }

    func selectResult(_ index: Int) {
        guard showingResults, let row = resultRows.firstIndex(where: { if case .match(index) = $0 { return true }; return false })
        else { return }
        resultsTable.selectRowIndexes([row], byExtendingSelection: false)
        resultsTable.scrollRowToVisible(row)
    }

    func endResults() {
        guard showingResults else { return }
        showingResults = false
        results = []
        resultRows = []
        resultsTable.reloadData()   // before the table leaves the view, or it asks for stale rows
        tabs.isHidden = false
        show(mode)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { resultRows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .page = resultRows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .match = resultRows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        guard case .match(let i) = resultRows[row] else {
            guard case .page(let title) = resultRows[row] else { return nil }
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }
        let sel = results[i]
        let snippet = NSTextField(wrappingLabelWithString: "")
        snippet.maximumNumberOfLines = 2
        snippet.attributedStringValue = NavigatorViewController.snippet(for: sel, query: resultsQuery)
        let stack = NSStackView(views: [snippet])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 2, bottom: 4, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: cell.topAnchor),
            stack.bottomAnchor.constraint(equalTo: cell.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            snippet.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -6),
        ])
        return cell
    }

    /// A little of the surrounding text, starting and ending on whole words, with the match in bold.
    static func snippet(for sel: PDFSelection, query: String) -> NSAttributedString {
        let match = (sel.string ?? query).replacingOccurrences(of: "\n", with: " ")
        guard let wide = sel.copy() as? PDFSelection else { return NSAttributedString(string: match) }
        wide.extend(atStart: 60)
        wide.extend(atEnd: 80)
        let all = (wide.string ?? match).replacingOccurrences(of: "\n", with: " ") as NSString
        // Where exactly this match sits: the lead-in has the same length as in a selection
        // extended only at its start (so two matches in one sentence bold different words).
        var r = NSRange(location: NSNotFound, length: 0)
        if let lead = sel.copy() as? PDFSelection {
            lead.extend(atStart: 60)
            let leadText = (lead.string ?? "").replacingOccurrences(of: "\n", with: " ") as NSString
            let at = leadText.length - (match as NSString).length
            if at >= 0, at + (match as NSString).length <= all.length,
               all.substring(with: NSRange(location: at, length: (match as NSString).length)).caseInsensitiveCompare(match) == .orderedSame {
                r = NSRange(location: at, length: (match as NSString).length)
            }
        }
        if r.location == NSNotFound { r = all.range(of: match, options: [.caseInsensitive, .diacriticInsensitive]) }
        if r.location == NSNotFound { r = all.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) }
        guard r.location != NSNotFound else { return NSAttributedString(string: all as String) }
        // About 24 characters of lead-in, cut back to a word boundary.
        var start = max(0, r.location - 24)
        if start > 0 {
            let space = all.range(of: " ", options: [], range: NSRange(location: start, length: r.location - start))
            start = space.location == NSNotFound ? r.location : space.location + 1
        }
        var end = min(all.length, NSMaxRange(r) + 70)
        if end < all.length {
            let space = all.range(of: " ", options: .backwards, range: NSRange(location: NSMaxRange(r), length: end - NSMaxRange(r)))
            if space.location != NSNotFound { end = space.location }
        }
        let body = all.substring(with: NSRange(location: start, length: end - start))
        let lead = start > 0 ? "…" : ""
        let text = lead + body + (end < all.length ? "…" : "")
        let out = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        let bold = NSRange(location: (lead as NSString).length + r.location - start, length: r.length)
        out.addAttributes([.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor], range: bold)
        return out
    }

    @objc private func resultClicked() {
        let row = resultsTable.clickedRow
        guard row >= 0, row < resultRows.count, case .match(let i) = resultRows[row] else { return }
        onPickResult?(i)
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        ((item as? PDFOutline) ?? pdfView?.document?.outlineRoot)?.numberOfChildren ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        ((item as? PDFOutline) ?? pdfView?.document?.outlineRoot)!.child(at: index)!
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        ((item as? PDFOutline)?.numberOfChildren ?? 0) > 0
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: (item as? PDFOutline)?.label ?? "")
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        cell.textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    @objc private func outlineClicked() {
        guard let item = outlineView.item(atRow: outlineView.clickedRow) as? PDFOutline else { return }
        if let dest = item.destination { pdfView?.go(to: dest) }
        else if let action = item.action as? PDFActionGoTo { pdfView?.go(to: action.destination) }
    }
}

// MARK: - Notes inspector (right)

/// A comment shown in the Notes list: one of ours, or one written in another reader.
enum NoteItem {
    case lemma(MathNote)
    case foreign(PDFAnnotation, PDFPage)

    var annotation: PDFAnnotation {
        switch self { case .lemma(let n): return n; case .foreign(let a, _): return a }
    }
    var page: PDFPage? {
        switch self { case .lemma(let n): return n.page; case .foreign(_, let p): return p }
    }
    var text: String {
        switch self {
        case .lemma(let n): return n.source
        case .foreign(let a, _): return a.contents ?? ""
        }
    }

    static let convertedKey = PDFAnnotationKey(rawValue: "/LemmaConverted")

    /// Annotations from other readers that carry a written comment.
    static func isForeignComment(_ a: PDFAnnotation) -> Bool {
        guard !(a is MathNote), a.value(forAnnotationKey: MathNote.linkKey) == nil,
              a.value(forAnnotationKey: convertedKey) == nil else { return false }
        let types: Set<String> = ["Text", "FreeText", "Highlight", "Underline", "StrikeOut", "Squiggly", "Square", "Circle", "Ink"]
        guard let t = a.type, types.contains(t) else { return false }
        return !(a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

final class NotesInspectorController: NSViewController, NSTableViewDataSource, NSTableViewDelegate,
                                      NSSearchFieldDelegate, NSMenuDelegate {
    weak var pdfView: ReaderView?
    var onSelect: ((NoteItem) -> Void)?
    var onEdit: ((NoteItem) -> Void)?
    var onToggleFold: ((MathNote) -> Void)?
    var onEditMacros: ((NSView) -> Void)?
    var onFoldAll: (() -> Void)?
    var onUnfoldAll: (() -> Void)?
    var onExport: (() -> Void)?
    private let macrosButton = NSButton()
    private let filter = NSSearchField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private var all: [NoteItem] = []
    private var items: [NoteItem] = []
    private var layoutCache: [ObjectIdentifier: (String, CGFloat, NoteLayout)] = [:]

    override func loadView() {
        let root = AppearanceView()
        root.onChange = { [weak self] in self?.appearanceChanged() }
        filter.placeholderString = "Filter notes"
        filter.delegate = self
        filter.controlSize = .regular
        filter.sendsSearchStringImmediately = true
        filter.target = self
        filter.action = #selector(filterChanged)

        let col = NSTableColumn(identifier: .init("note"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .inset
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.doubleAction = #selector(doubleClicked)
        let rowMenu = NSMenu()
        rowMenu.delegate = self
        table.menu = rowMenu
        table.usesAutomaticRowHeights = true
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.selectionHighlightStyle = .regular
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true

        emptyLabel.alignment = .center
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)

        // One quiet row: the filter, and a menu for the paper's macros and the bulk actions.
        macrosButton.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More")
        macrosButton.isBordered = false
        macrosButton.contentTintColor = .secondaryLabelColor
        macrosButton.target = self
        macrosButton.action = #selector(moreClicked)
        macrosButton.toolTip = "Macros for this paper, fold all, export"
        let header = NSStackView(views: [filter, macrosButton])
        header.alignment = .centerY
        header.spacing = 6
        for v in [header, scroll, emptyLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            root.widthAnchor.constraint(greaterThanOrEqualToConstant: 240),
        ])
        view = root
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(reloadSoon), name: .lemmaNotesChanged, object: nil)
        // (Not on every redraw while typing: the list updates when an edit is finished.)
        // Notes are typeset at the list's width; re-typeset when it changes.
        scroll.postsFrameChangedNotifications = true
        nc.addObserver(forName: NSView.frameDidChangeNotification, object: scroll, queue: .main) { [weak self] _ in
            guard let self else { return }
            let w = self.scroll.frame.width.rounded()
            if abs(w - self.lastWidth) > 4 { self.lastWidth = w; self.reloadSoon() }
        }
    }
    private var lastWidth: CGFloat = 0

    override func viewDidAppear() {
        super.viewDidAppear()
        view.postsFrameChangedNotifications = true
    }

    /// Typeset rows use the list's ink colour, so redraw them when light/dark changes.
    func appearanceChanged() { layoutCache = [:]; reload() }

    @objc private func moreClicked() {
        let menu = NSMenu()
        let macros = NSMenuItem(title: "Macros for This Paper…", action: #selector(macrosClicked), keyEquivalent: "")
        macros.target = self
        macros.image = NSImage(systemSymbolName: "function", accessibilityDescription: nil)
        menu.addItem(macros)
        menu.addItem(.separator())
        for (title, sel) in [("Fold All", #selector(foldAllClicked)), ("Unfold All", #selector(unfoldAllClicked)),
                             ("Export as Markdown…", #selector(exportClicked))] {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self
            it.isEnabled = !all.isEmpty
            menu.addItem(it)
        }
        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: macrosButton.bounds.height + 4), in: macrosButton)
    }
    @objc private func foldAllClicked() { onFoldAll?() }
    @objc private func unfoldAllClicked() { onUnfoldAll?() }
    @objc private func exportClicked() { onExport?() }

    func attach(_ view: ReaderView) {
        pdfView = view
        reload()
    }

    private var scheduled = false
    @objc private func reloadSoon() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.scheduled = false
            self?.reload()
        }
    }

    func reload() {
        guard let doc = pdfView?.document else { return }
        var list: [NoteItem] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            var here: [NoteItem] = []
            for a in page.annotations {
                if let n = a as? MathNote { here.append(.lemma(n)) }
                else if NoteItem.isForeignComment(a) { here.append(.foreign(a, page)) }
            }
            list += here.sorted { $0.annotation.bounds.maxY > $1.annotation.bounds.maxY }
        }
        all = list
        applyFilter()
    }

    @objc private func filterChanged() { applyFilter() }

    private func applyFilter() {
        let q = filter.stringValue.trimmingCharacters(in: .whitespaces)
        // Match what the row shows: the note, the passage it quotes, and who wrote it.
        items = q.isEmpty ? all : all.filter { item in
            var hay = item.text + " " + (item.annotation.userName ?? "")
            if case .lemma(let n) = item, let p = passage(of: n) { hay += " " + p }
            return hay.localizedCaseInsensitiveContains(q)
        }
        table.reloadData()
        let n = all.count
        filter.placeholderString = n == 0 ? "Filter notes" : (n == 1 ? "Filter 1 note" : "Filter \(n) notes")
        if let sel = pdfView?.selectedNote { select(sel, scroll: false) }
        if all.isEmpty {
            emptyLabel.stringValue = "No notes yet.\n\nSelect a passage and press ⌃⌘N to write one. Use $…$ for math."
        } else if items.isEmpty {
            emptyLabel.stringValue = "No notes match “\(q)”."
        }
        emptyLabel.isHidden = !items.isEmpty
    }

    func select(_ note: MathNote?, scroll: Bool = true) {
        guard let note, let row = items.firstIndex(where: { $0.annotation === note }) else {
            table.deselectAll(nil); return
        }
        table.selectRowIndexes([row], byExtendingSelection: false)
        if scroll { table.scrollRowToVisible(row) }
    }

    func selectAnnotation(_ a: PDFAnnotation) {
        guard let row = items.firstIndex(where: { $0.annotation === a }) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    func focusFilter() { view.window?.makeFirstResponder(filter) }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let width = max(160, tableView.bounds.width - 30)
        let cell = NSTableCellView()

        // Line 1: what the note is about (the passage, or who wrote it), then the page.
        let lead = NSTextField(labelWithString: "")
        lead.lineBreakMode = .byTruncatingTail
        lead.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let pageLabel = NSTextField(labelWithString: pageTitle(item))
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        pageLabel.textColor = .tertiaryLabelColor
        var accessory: NSView?
        let spine: NSColor?

        switch item {
        case .lemma(let note):
            var parts: [String] = []
            if let quote = passage(of: note) { parts.append("“\(quote)”") }
            if let who = note.userName, !who.isEmpty, who != Settings.authorName { parts.append(who) }
            if note.editedElsewhere != nil { parts.append("edited in another app") }
            lead.stringValue = parts.joined(separator: " · ")
            lead.font = .systemFont(ofSize: 11)
            lead.textColor = .secondaryLabelColor
            spine = note.noteColor.accent
            let fold = NSButton(image: NSImage(systemSymbolName: note.isFolded ? "rectangle.expand.vertical" : "rectangle.compress.vertical",
                                               accessibilityDescription: note.isFolded ? "Unfold" : "Fold")!,
                                target: self, action: #selector(foldClicked(_:)))
            fold.isBordered = false
            fold.symbolConfiguration = .init(pointSize: 11, weight: .regular)
            fold.contentTintColor = note.isFolded ? Palette.rubricUI : .tertiaryLabelColor
            fold.tag = row
            fold.toolTip = note.isFolded ? "Folded on the page. Click to unfold." : "Fold on the page"
            accessory = fold
        case .foreign(let a, _):
            let who = (a.userName?.isEmpty == false ? a.userName! : "Someone")
            let kind = a.type == "Text" ? "note" : a.type == "FreeText" ? "text box" : (a.type ?? "comment").lowercased()
            lead.stringValue = "\(who) · \(kind)"
            lead.font = .systemFont(ofSize: 11, weight: .medium)
            lead.textColor = .secondaryLabelColor
            spine = nil
            let convert = NSButton(title: "Convert", target: self, action: #selector(convertClicked(_:)))
            convert.isBordered = false
            convert.font = .systemFont(ofSize: 11, weight: .medium)
            convert.contentTintColor = Palette.rubricUI
            convert.tag = row
            convert.toolTip = "Convert to a Lemma comment: typeset on the page and editable"
            convert.setAccessibilityLabel("Convert to Lemma comment")
            accessory = convert
        }

        let top = NSStackView(views: [lead, NSView(), pageLabel] + (accessory.map { [$0] } ?? []))
        top.alignment = .firstBaseline
        top.spacing = 6
        let imageView = NSImageView(image: typeset(item, width: width, spine: spine))
        // The typeset note is an image; give assistive tech its text.
        imageView.setAccessibilityLabel(item.text)
        imageView.setAccessibilityRole(.staticText)
        cell.setAccessibilityLabel([lead.stringValue, pageTitle(item), item.text].filter { !$0.isEmpty }.joined(separator: ", "))
        imageView.imageAlignment = .alignTopLeft
        imageView.imageScaling = .scaleNone
        let stack = NSStackView(views: [top, imageView])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 6, bottom: 10, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        top.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: cell.topAnchor),
            stack.bottomAnchor.constraint(equalTo: cell.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -10),
        ])
        return cell
    }

    /// The highlighted passage a note talks about, if it has one.
    private func passage(of note: MathNote) -> String? {
        guard let link = note.linkID, let doc = pdfView?.document else { return nil }
        var pages = [note.page].compactMap { $0 }
        for i in 0..<doc.pageCount { if let p = doc.page(at: i), p !== note.page { pages.append(p) } }
        for p in pages {
            for h in p.annotations where !(h is MathNote) && (h.value(forAnnotationKey: MathNote.linkKey) as? String) == link {
                let text = p.selection(for: h.bounds)?.string?
                    .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if let text, !text.isEmpty { return text }
            }
        }
        return nil
    }

    /// Every note typeset afresh at the list's width and one size, in the
    /// list's own ink, with a thin spine in its colour (dashed for notes
    /// written in other readers). `$…$` in a Preview or Acrobat note is real math here.
    /// The selected row shows its whole note; others show their first lines.
    private var expanded: ObjectIdentifier?

    /// A light selection tint, so the typeset notes keep their ink.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { NotesRowView() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = table.selectedRow
        let new = row >= 0 && row < items.count ? ObjectIdentifier(items[row].annotation) : nil
        guard new != expanded else { return }
        let rows = IndexSet(items.indices.filter { [expanded, new].contains(ObjectIdentifier(items[$0].annotation)) })
        expanded = new
        table.reloadData(forRowIndexes: rows, columnIndexes: [0])
        NSAnimationContext.runAnimationGroup { _ in table.noteHeightOfRows(withIndexesChanged: rows) }
    }

    private func typeset(_ item: NoteItem, width: CGFloat, spine: NSColor?) -> NSImage {
        let text = item.text
        let key = ObjectIdentifier(item.annotation)
        let fs: CGFloat = 13
        let indent: CGFloat = 11
        let maxW = width - indent - 4
        let layout: NoteLayout
        let cacheText = text + "\u{0}" + PaperMacros.get(pdfView?.document)
        if let (cached, w, l) = layoutCache[key], cached == cacheText, w == maxW { layout = l } else {
            layout = NoteLayout(source: text, preamble: Settings.preamble(for: pdfView?.document), fontSize: fs, maxWidth: maxW)
            layoutCache[key] = (cacheText, maxW, layout)
        }
        // Long notes show their first few lines; the page has the rest.
        let maxHeight = expanded == key ? CGFloat.greatestFiniteMagnitude : fs * 1.35 * 7
        let fullHeight = max(layout.size.height, fs * 1.2) + 4
        let truncated = fullHeight > maxHeight
        let size = NSSize(width: max(layout.size.width, 20) + indent + 2, height: min(fullHeight, maxHeight))
        return NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let ink = NSColor.labelColor.cgColor
            ctx.saveGState()
            if let spine {
                ctx.setFillColor(spine.cgColor)
                ctx.fill(CGRect(x: 0, y: 1, width: 2.5, height: size.height - 2))
            } else {
                ctx.setStrokeColor(NSColor.tertiaryLabelColor.cgColor)
                ctx.setLineWidth(1.5)
                ctx.setLineDash(phase: 0, lengths: [3, 3])
                ctx.move(to: CGPoint(x: 1, y: 1)); ctx.addLine(to: CGPoint(x: 1, y: size.height - 1))
                ctx.strokePath()
            }
            ctx.restoreGState()
            ctx.saveGState()
            ctx.clip(to: CGRect(x: indent, y: 0, width: size.width, height: size.height))
            if truncated {
                // Fade the last line out rather than cutting it in half.
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                layout.draw(in: ctx, topLeft: CGPoint(x: indent, y: size.height - 2), ink: ink)
                let fade = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)] as CFArray,
                                      locations: [0, 1])!
                ctx.setBlendMode(.destinationIn)
                ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: fs * 2.2), end: CGPoint(x: 0, y: 0), options: [.drawsAfterEndLocation])
                ctx.endTransparencyLayer()
            } else {
                layout.draw(in: ctx, topLeft: CGPoint(x: indent, y: size.height - 2), ink: ink)
            }
            ctx.restoreGState()
            return true
        }
    }

    private func pageTitle(_ item: NoteItem) -> String {
        guard let page = item.page else { return "" }
        if let label = page.label, !label.isEmpty { return "p. \(label)" }
        return "p. \((page.document?.index(for: page) ?? 0) + 1)"
    }

    @objc private func clicked() {
        let row = table.clickedRow
        guard row >= 0, row < items.count else { return }
        onSelect?(items[row])
    }

    @objc private func doubleClicked() {
        let row = table.clickedRow
        guard row >= 0, row < items.count else { return }
        onEdit?(items[row])
    }

    @objc private func macrosClicked() { onEditMacros?(macrosButton) }
    func openMacros() { onEditMacros?(macrosButton) }

    /// Right-click a row: the actions that row allows, named for what they do.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = table.clickedRow
        guard row >= 0, row < items.count else { return }
        func add(_ title: String, _ sel: Selector) {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self
            it.tag = row
            menu.addItem(it)
        }
        switch items[row] {
        case .lemma(let n):
            add("Edit Comment", #selector(editRow(_:)))
            add(n.isFolded ? "Unfold on Page" : "Fold on Page", #selector(foldRow(_:)))
        case .foreign:
            add("Convert to Lemma Comment", #selector(editRow(_:)))
        }
    }

    @objc private func editRow(_ sender: NSMenuItem) {
        guard sender.tag < items.count else { return }
        onEdit?(items[sender.tag])
    }

    @objc private func foldRow(_ sender: NSMenuItem) {
        guard sender.tag < items.count, case .lemma(let n) = items[sender.tag] else { return }
        onToggleFold?(n)
    }

    @objc private func convertClicked(_ sender: NSButton) {
        guard sender.tag < items.count else { return }
        onEdit?(items[sender.tag])
    }

    @objc private func foldClicked(_ sender: NSButton) {
        guard sender.tag < items.count, case .lemma(let note) = items[sender.tag] else { return }
        onToggleFold?(note)
    }
}


/// Editor for the macros that belong to one paper.
final class PaperMacrosEditor: NSViewController {
    private let initial: String
    private let textView = NSTextView()
    var onDone: ((String) -> Void)?

    init(text: String) {
        initial = text
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let title = NSTextField(labelWithString: "Macros for this paper")
        title.font = Fonts.text(size: 16)
        let hint = NSTextField(wrappingLabelWithString:
            "Saved inside this PDF, so they travel with it. They add to your macros in Settings.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        textView.isRichText = false
        textView.font = SourceSlip.mono
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.allowsUndo = true
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.string = initial.isEmpty ? "% e.g. \\newcommand{\\Hcal}{\\mathcal{H}}\n" : initial
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let done = NSButton(title: "Done", target: self, action: #selector(done))
        done.bezelStyle = .glass
        done.tintProminence = .primary
        done.bezelColor = Palette.rubricUI
        done.keyEquivalent = "\r"
        done.keyEquivalentModifierMask = .command
        let footer = NSStackView(views: [NSView(), done])
        let stack = NSStackView(views: [title, hint, scroll, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        for v in [scroll, footer, hint] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            stack.widthAnchor.constraint(equalToConstant: 380),
            scroll.heightAnchor.constraint(equalToConstant: 150),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            hint.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
        ])
        view = stack
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(textView)
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        commit()
    }

    private var committed = false
    private func commit() {
        guard !committed else { return }
        committed = true
        // An untouched example line is not a macro.
        let text = textView.string.split(separator: "\n").allSatisfy({ $0.trimmingCharacters(in: .whitespaces).hasPrefix("%") || $0.trimmingCharacters(in: .whitespaces).isEmpty })
            ? "" : textView.string
        onDone?(text)
    }

    @objc private func done() { commit() }
}


/// A view that reports light/dark changes.
final class AppearanceView: NSView {
    var onChange: (() -> Void)?
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onChange?()
    }
}


/// Selected Notes rows get a soft accent wash instead of the saturated fill,
/// so dark typeset math stays legible and labels keep their normal colours.
final class NotesRowView: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 6, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
        NSColor.controlAccentColor.withAlphaComponent(isEmphasized ? 0.16 : 0.10).setFill()
        path.fill()
    }
}
