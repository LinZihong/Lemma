import AppKit
import PDFKit

enum SidebarMode: Int { case outline = 0, thumbnails = 1, notes = 2 }

// MARK: - The one sidebar: Contents, Pages and Notes

/// The left sidebar. A small row of icon tabs at the top switches between the
/// table of contents, page thumbnails and the list of notes; search results take
/// it over while a search is active.
final class NavigatorViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate,
                                     NSTableViewDataSource, NSTableViewDelegate {
    weak var pdfView: ReaderView?
    let notes = NotesListController()
    let pages = PagesListController()

    private let tabs = IconTabs(items: [("list.bullet.indent", "Contents"), ("square.grid.2x2", "Pages"),
                                        ("text.bubble", "Notes")])
    private let container = NSView()
    private let outlineView = NSOutlineView()
    private let outlineScroll = SidebarScrollView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private(set) var mode: SidebarMode = .outline

    // Search results temporarily replace the content.
    private let resultsTable = NSTableView()
    private let resultsScroll = SidebarScrollView()
    private let resultsHeader = NSTextField(labelWithString: "")
    private var results: [PDFSelection] = []
    private var resultsQuery = ""
    private enum ResultRow { case page(String), match(Int) }
    private var resultRows: [ResultRow] = []
    private(set) var showingResults = false
    var onPickResult: ((Int) -> Void)?

    override func loadView() {
        let root = NSView()
        tabs.onSelect = { [weak self] i in self?.show(SidebarMode(rawValue: i) ?? .outline) }
        tabs.translatesAutoresizingMaskIntoConstraints = false
        container.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(tabs)
        root.addSubview(container)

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
        resultsHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        resultsHeader.lineBreakMode = .byTruncatingTail

        addChild(notes)
        addChild(pages)
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 4),
            tabs.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            container.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 6),
            container.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        show(.outline)
    }

    func attach(_ view: ReaderView) {
        pdfView = view
        notes.attach(view)
        pages.attach(view)
        outlineView.reloadData()
        expandTopLevel()
        if mode == .outline && !hasOutline { show(.thumbnails) } else { show(mode) }
        // The contents follow the reading: the section on screen is the one highlighted,
        // after scrolling, a link, a reference, Back or Forward alike.
        let nc = NotificationCenter.default
        followers.forEach(nc.removeObserver)
        followers = [nc.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in self?.scheduleFollow() }]
        if let clip = view.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            followers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in self?.scheduleFollow() })
        }
        scheduleFollow()
    }

    private var followers: [NSObjectProtocol] = []
    private var followPending = false

    private func scheduleFollow() {
        guard !followPending else { return }
        followPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.followPending = false
            self?.followReading()
        }
    }

    /// The highlighted contents entry (for tests).
    var highlightedEntry: String? { (outlineView.item(atRow: outlineView.selectedRow) as? PDFOutline)?.label }

    /// Highlights the last contents entry whose heading is above the upper third of the view.
    func followReading() {
        guard mode == .outline, !showingResults, let v = pdfView, let doc = v.document, let root = doc.outlineRoot else { return }
        let r = v.clearRect
        let probe = CGPoint(x: r.midX, y: v.isFlipped ? r.minY + r.height * 0.3 : r.maxY - r.height * 0.3)
        guard let page = v.page(for: probe, nearest: true) else { return }
        let here = doc.index(for: page)
        let y = v.convert(probe, to: page).y
        var best: PDFOutline?
        func walk(_ o: PDFOutline) {
            for i in 0..<o.numberOfChildren {
                guard let c = o.child(at: i) else { continue }
                if let d = c.destination ?? (c.action as? PDFActionGoTo)?.destination, let p = d.page {
                    let at = doc.index(for: p)
                    let top = d.point.y >= kPDFDestinationUnspecifiedValue - 1 ? CGFloat.greatestFiniteMagnitude : d.point.y
                    if at < here || (at == here && top >= y) { best = c }
                }
                walk(c)
            }
        }
        walk(root)
        // The deepest entry that is showing (its section may be folded away).
        var item = best
        while let i = item, outlineView.row(forItem: i) < 0 { item = i.parent }
        let row = item.map { outlineView.row(forItem: $0) } ?? -1
        guard row >= 0 else { outlineView.deselectAll(nil); return }
        if outlineView.selectedRow != row {
            outlineView.selectRowIndexes([row], byExtendingSelection: false)
            outlineView.scrollRowToVisible(row)
        }
    }

    private var hasOutline: Bool { (pdfView?.document?.outlineRoot?.numberOfChildren ?? 0) > 0 }

    private func expandTopLevel() {
        guard let root = pdfView?.document?.outlineRoot else { return }
        for i in 0..<root.numberOfChildren {
            if let c = root.child(at: i), c.isOpen { outlineView.expandItem(c) }
        }
    }

    func show(_ m: SidebarMode) {
        if showingResults { endResults(restore: false) }
        mode = m
        tabs.selected = m.rawValue
        container.subviews.forEach { $0.removeFromSuperview() }
        let v: NSView
        switch m {
        case .outline: v = outlineScroll
        case .thumbnails: v = pages.view
        case .notes: v = notes.view
        }
        fill(v)
        if m == .outline && !hasOutline {
            emptyLabel.stringValue = "This PDF has no table of contents."
            container.addSubview(emptyLabel)
            NSLayoutConstraint.activate([
                emptyLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -40),
                emptyLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
                emptyLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            ])
        }
        if m == .thumbnails { pages.revealCurrent() }
        if m == .outline { followReading() }
    }

    private func fill(_ v: NSView) {
        v.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: container.topAnchor),
            v.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            v.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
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
        tabs.selected = -1
        container.subviews.forEach { $0.removeFromSuperview() }
        resultsHeader.stringValue = selections.count == 1 ? "1 match for “\(query)”" : "\(selections.count) matches for “\(query)”"
        let stack = NSStackView(views: [resultsHeader, resultsScroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 2, left: 14, bottom: 0, right: 0)
        resultsScroll.translatesAutoresizingMaskIntoConstraints = false
        fill(stack)
        NSLayoutConstraint.activate([
            resultsScroll.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            resultsScroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        ])
    }

    func selectResult(_ index: Int) {
        guard showingResults, let row = resultRows.firstIndex(where: { if case .match(index) = $0 { return true }; return false })
        else { return }
        resultsTable.selectRowIndexes([row], byExtendingSelection: false)
        resultsTable.scrollRowToVisible(row)
    }

    func endResults(restore: Bool = true) {
        guard showingResults else { return }
        showingResults = false
        results = []
        resultRows = []
        resultsTable.reloadData()   // before the table leaves the view, or it asks for stale rows
        if restore { show(mode) }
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
        switch resultRows[row] {
        case .page(let title):
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        case .match(let i):
            let snippet = NSTextField(wrappingLabelWithString: "")
            snippet.maximumNumberOfLines = 2
            snippet.attributedStringValue = NavigatorViewController.snippet(for: results[i], query: resultsQuery)
            snippet.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(snippet)
            NSLayoutConstraint.activate([
                snippet.topAnchor.constraint(equalTo: cell.topAnchor, constant: 4),
                snippet.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -4),
                snippet.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                snippet.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            ])
        }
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

    // MARK: Contents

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

/// A list of the sidebar: its scroller is the system's kind (one that stays, when a mouse is
/// connected or System Settings says so), and gone when there is nothing to scroll.
final class SidebarScrollView: NSScrollView {
    /// Keeps the room of a scroller that stays free while it is hidden, so that the content does not
    /// change width when the list grows past the view (a note unfolding).
    var keepsScrollerRoom = false { didSet { tile() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = true
        autohidesScrollers = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func tile() {
        super.tile()
        guard keepsScrollerRoom, scrollerStyle == .legacy, let scroller = verticalScroller else { return }
        let width = bounds.width - NSScroller.scrollerWidth(for: scroller.controlSize, scrollerStyle: .legacy)
        if contentView.frame.width > width, width > 0 { contentView.setFrameSize(NSSize(width: width, height: contentView.frame.height)) }
    }
}

/// A compact row of icon tabs, the way macOS navigators switch views: the
/// selected icon is tinted with the accent and sits on a soft capsule.
final class IconTabs: NSView {
    private var buttons: [NSButton] = []
    var onSelect: ((Int) -> Void)?
    var selected = 0 { didSet { update() } }

    init(items: [(String, String)]) {
        super.init(frame: .zero)
        let stack = NSStackView()
        stack.spacing = 4
        for (i, (symbol, title)) in items.enumerated() {
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title)!, target: self,
                             action: #selector(clicked(_:)))
            b.isBordered = false
            b.tag = i
            b.toolTip = title
            b.symbolConfiguration = .init(pointSize: 14, weight: .regular)
            b.wantsLayer = true
            b.layer?.cornerRadius = 8
            b.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([b.widthAnchor.constraint(equalToConstant: 38), b.heightAnchor.constraint(equalToConstant: 28)])
            buttons.append(b)
            stack.addArrangedSubview(b)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        update()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func clicked(_ sender: NSButton) {
        selected = sender.tag
        onSelect?(sender.tag)
    }

    private func update() {
        for b in buttons {
            let on = b.tag == selected
            b.contentTintColor = on ? .controlAccentColor : .secondaryLabelColor
            b.layer?.backgroundColor = on ? NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor : NSColor.clear.cgColor
            b.setAccessibilityValue(on ? "selected" : nil)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        update()
    }
}

// MARK: - Pages

/// Page thumbnails as a plain list: the current page is ringed in the accent
/// colour (also when the list isn't focused), and follows the reader.
final class PagesListController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    weak var pdfView: ReaderView?
    private let table = NSTableView()
    private let scroll = SidebarScrollView()
    private var cache: [Int: NSImage] = [:]
    private var thumbWidth: CGFloat = 132

    override func loadView() {
        let col = NSTableColumn(identifier: .init("page"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = NSSize(width: 0, height: 6)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        scroll.documentView = table
        scroll.drawsBackground = false
        view = scroll
    }

    func attach(_ view: ReaderView) {
        pdfView = view
        cache = [:]
        table.reloadData()
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: view)
        NotificationCenter.default.addObserver(self, selector: #selector(annotationsChanged), name: .lemmaNotesChanged, object: nil)
        revealCurrent()
    }

    private var current: Int {
        guard let v = pdfView, let doc = v.document, let p = v.currentPage else { return 0 }
        return doc.index(for: p)
    }

    @objc private func pageChanged() {
        table.reloadData()
        revealCurrent()
    }

    @objc private func annotationsChanged() {
        cache = [:]
        table.reloadData()
    }

    func revealCurrent() {
        guard current < table.numberOfRows else { return }
        table.scrollRowToVisible(current)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { pdfView?.document?.pageCount ?? 0 }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard let page = pdfView?.document?.page(at: row) else { return 100 }
        let b = page.bounds(for: .cropBox)
        return thumbWidth * b.height / max(b.width, 1) + 26
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let page = pdfView?.document?.page(at: row) else { return nil }
        let image = cache[row] ?? {
            let b = page.bounds(for: .cropBox)
            let img = page.thumbnail(of: NSSize(width: thumbWidth * 2, height: thumbWidth * 2 * b.height / max(b.width, 1)), for: .cropBox)
            cache[row] = img
            return img
        }()
        let cell = PageCell(image: image, label: page.label ?? "\(row + 1)", current: row == current, width: thumbWidth)
        return cell
    }

    @objc private func clicked() {
        let row = table.clickedRow
        guard row >= 0, let page = pdfView?.document?.page(at: row) else { return }
        pdfView?.go(to: page)
    }
}

private final class PageCell: NSView {
    init(image: NSImage, label: String, current: Bool, width: CGFloat) {
        super.init(frame: .zero)
        let iv = NSImageView(image: image)
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.wantsLayer = true
        iv.layer?.borderWidth = current ? 3 : 0.5
        iv.layer?.borderColor = (current ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
        iv.layer?.cornerRadius = 3
        iv.layer?.masksToBounds = true
        let text = NSTextField(labelWithString: label)
        text.font = .systemFont(ofSize: 11, weight: current ? .semibold : .regular)
        text.textColor = current ? .controlAccentColor : .secondaryLabelColor
        for v in [iv, text] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            iv.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            iv.centerXAnchor.constraint(equalTo: centerXAnchor),
            iv.widthAnchor.constraint(equalToConstant: width),
            iv.heightAnchor.constraint(equalTo: iv.widthAnchor, multiplier: image.size.height / max(image.size.width, 1)),
            text.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 4),
            text.centerXAnchor.constraint(equalTo: centerXAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Notes

/// Every note in the paper, typeset, in reading order: yours and other people's alike.
final class NotesListController: NSViewController, NSTableViewDataSource, NSTableViewDelegate,
                                 NSSearchFieldDelegate, NSMenuDelegate {
    weak var pdfView: ReaderView?
    var onSelect: ((PDFAnnotation, PDFPage) -> Void)?
    var onEdit: ((PDFAnnotation) -> Void)?
    var onDelete: ((PDFAnnotation) -> Void)?
    var onEditMacros: ((NSView) -> Void)?
    var onOpenAll: (() -> Void)?
    var onCloseAll: (() -> Void)?
    var onExport: (() -> Void)?

    private let filter = NSSearchField()
    private let moreButton = NSButton()
    private let table = NotesTable()
    private let scroll = SidebarScrollView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private var all: [(PDFAnnotation, PDFPage)] = []
    private var items: [(PDFAnnotation, PDFPage)] = []
    private var layoutCache: [ObjectIdentifier: (String, NoteLayout)] = [:]
    private var expanded: ObjectIdentifier?
    private var lastWidth: CGFloat = 0

    override func loadView() {
        let root = AppearanceView()
        root.onChange = { [weak self] in self?.layoutCache = [:]; self?.reload() }
        filter.placeholderString = "Filter notes"
        filter.delegate = self
        filter.sendsSearchStringImmediately = true
        filter.target = self
        filter.action = #selector(filterChanged)
        moreButton.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More")
        moreButton.isBordered = false
        moreButton.contentTintColor = .secondaryLabelColor
        moreButton.target = self
        moreButton.action = #selector(moreClicked)
        moreButton.toolTip = "Macros for this paper, open or close all notes, export"

        let col = NSTableColumn(identifier: .init("note"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .inset
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.onArrow = { [weak self] row in
            guard let self, row < self.items.count else { return }
            self.onSelect?(self.items[row].0, self.items[row].1)
        }
        table.onNoteKey = { [weak self] event in self?.pdfView?.keyDown(with: event) }
        table.onDoubleClick = { [weak self] row in
            guard let self, row < self.items.count else { return }
            self.onEdit?(self.items[row].0)
        }
        table.usesAutomaticRowHeights = true
        table.backgroundColor = .clear
        let rowMenu = NSMenu()
        rowMenu.delegate = self
        table.menu = rowMenu
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.keepsScrollerRoom = true

        emptyLabel.alignment = .center
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)

        let header = NSStackView(views: [filter, moreButton])
        header.alignment = .centerY
        header.spacing = 6
        for v in [header, scroll, emptyLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 2),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
        ])
        view = root
        NotificationCenter.default.addObserver(self, selector: #selector(reloadSoon), name: .lemmaNotesChanged, object: nil)
        // The width left for the notes: the list's own, and what the scroller takes of it.
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
            guard let self else { return }
            let w = self.scroll.contentView.frame.width.rounded()
            if abs(w - self.lastWidth) > 4 { self.lastWidth = w; self.reloadSoon() }
        }
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        if unfoldLink != nil { finishUnfolding() }
    }

    func attach(_ view: ReaderView) {
        pdfView = view
        layoutCache = [:]
        reload()
    }

    private var scheduled = false
    @objc private func reloadSoon() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.scheduled = false
            self?.reload()
        }
    }

    func reload() {
        all = Comments.all(in: pdfView?.document)
        applyFilter()
    }

    @objc private func filterChanged() { applyFilter() }

    private func applyFilter() {
        let q = filter.stringValue.trimmingCharacters(in: .whitespaces)
        items = q.isEmpty ? all : all.filter { a, p in
            let hay = Comments.source(a) + " " + (a.userName ?? "") + " " + (Comments.passage(of: a, on: p) ?? "")
            return hay.localizedCaseInsensitiveContains(q)
        }
        table.reloadData()
        let n = all.count
        filter.placeholderString = n == 0 ? "Filter notes" : (n == 1 ? "Filter 1 note" : "Filter \(n) notes")
        if let sel = pdfView?.selectedComment { select(sel, scroll: false) }
        if all.isEmpty {
            emptyLabel.stringValue = "No notes yet.\n\nSelect a passage and press ⌃⌘N. Use $…$ for math."
        } else if items.isEmpty {
            emptyLabel.stringValue = "No notes match “\(q)”."
        }
        emptyLabel.isHidden = !items.isEmpty
    }

    func select(_ a: PDFAnnotation?, scroll: Bool = true) {
        guard let a, let row = items.firstIndex(where: { $0.0 === a }) else { table.deselectAll(nil); return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        guard scroll else { return }
        table.scrollRowToVisible(row)
        table.hold(row, whole: true)
    }

    func focusFilter() { view.window?.makeFirstResponder(filter) }

    @objc private func moreClicked() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let macros = NSMenuItem(title: "Macros for This Paper…", action: #selector(macrosClicked), keyEquivalent: "")
        macros.target = self
        macros.image = NSImage(systemSymbolName: "function", accessibilityDescription: nil)
        menu.addItem(macros)
        menu.addItem(.separator())
        for (title, sel) in [("Open All Notes", #selector(openAllClicked)), ("Close All Notes", #selector(closeAllClicked)),
                             ("Export as Markdown…", #selector(exportClicked))] {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self
            it.isEnabled = !all.isEmpty
            menu.addItem(it)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: moreButton.bounds.height + 4), in: moreButton)
    }
    @objc private func macrosClicked() { onEditMacros?(moreButton) }
    func openMacros() { onEditMacros?(moreButton) }
    @objc private func openAllClicked() { onOpenAll?() }
    @objc private func closeAllClicked() { onCloseAll?() }
    @objc private func exportClicked() { onExport?() }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { NotesRowView() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = table.selectedRow
        let new = row >= 0 && row < items.count ? ObjectIdentifier(items[row].0) : nil
        guard new != expanded else { return }
        let changed = [expanded, new].compactMap { $0 }
        expanded = new
        // A long note folding above would carry the clicked row away.
        if new != nil, table.isTakingClick { table.hold(row, whole: false) }
        unfold(changed)
    }

    // MARK: Showing a selected note in full

    /// How far each note on the move has unfolded, 0 to 1; the others are at rest.
    private var unfolded: [ObjectIdentifier: CGFloat] = [:]
    private var unfoldStart: [ObjectIdentifier: CGFloat] = [:]
    private var unfoldBegan: CFTimeInterval = 0
    private var unfoldLink: CADisplayLink?
    private static let unfoldDuration: CFTimeInterval = 0.12

    private func openness(_ id: ObjectIdentifier) -> CGFloat { unfolded[id] ?? (expanded == id ? 1 : 0) }

    /// Unfolds the selected note and folds the one before, drawing each step itself: the rows' heights,
    /// the highlight and the place of the clicked row (`NotesTable.hold`) then change in the same frame.
    ///
    /// The cells stay and only their height changes. Not reloadData(forRowIndexes:): on macOS 26 it
    /// replaces the cell but leaves the row's constraints on the old one, so the row keeps its height,
    /// and the next change of width (dragging the sidebar's divider) can crash on the freed cell. Not
    /// reloadData() either: after it, AppKit does not report the next deselection.
    private func unfold(_ changed: [ObjectIdentifier]) {
        for id in changed where unfolded[id] == nil { unfolded[id] = expanded == id ? 0 : 1 }
        unfoldStart = unfolded
        unfoldBegan = CACurrentMediaTime()
        guard table.window?.isVisible == true, !Glide.reduceMotion else { finishUnfolding(); return }
        table.isUnfolding = true
        guard unfoldLink == nil else { return }
        let link = table.displayLink(target: self, selector: #selector(unfoldStep))
        link.add(to: .main, forMode: .common)
        unfoldLink = link
    }

    @objc private func unfoldStep() {
        let t = min(1, (CACurrentMediaTime() - unfoldBegan) / NotesListController.unfoldDuration)
        guard t < 1 else { finishUnfolding(); return }
        let eased = 1 - pow(1 - t, 3)
        for (id, from) in unfoldStart { unfolded[id] = from + ((expanded == id ? 1 : 0) - from) * eased }
        showUnfolded(Array(unfoldStart.keys))
    }

    private func finishUnfolding() {
        unfoldLink?.invalidate()
        unfoldLink = nil
        let ids = Array(unfolded.keys)
        unfolded = [:]
        unfoldStart = [:]
        showUnfolded(ids)
        table.isUnfolding = false
    }

    private func showUnfolded(_ ids: [ObjectIdentifier]) {
        let rows = IndexSet(items.indices.filter { ids.contains(ObjectIdentifier(items[$0].0)) })
        // A row with no cell yet gets its height when it appears.
        for row in rows {
            (table.view(atColumn: 0, row: row, makeIfNecessary: false) as? NoteCell)?.body.openness = openness(ObjectIdentifier(items[row].0))
        }
        // Each step is final: AppKit would glide the rows to it with an animation of its own.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            table.noteHeightOfRows(withIndexesChanged: rows)
            if unfoldLink != nil { table.window?.layoutIfNeeded() }
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let (a, page) = items[row]
        let cell = NoteCell()
        let lead = NSTextField(labelWithString: "")
        lead.lineBreakMode = .byTruncatingTail
        lead.font = .systemFont(ofSize: 11)
        lead.textColor = .secondaryLabelColor
        lead.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var parts: [String] = []
        if let quote = Comments.passage(of: a, on: page) { parts.append("“\(quote)”") }
        if !Comments.isMine(a), let who = a.userName { parts.append(who) }
        lead.stringValue = parts.joined(separator: " · ")
        let pageLabel = NSTextField(labelWithString: pageTitle(page))
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        pageLabel.textColor = .tertiaryLabelColor
        let dot = NSImageView(image: Swatch.image(Comments.color(a), diameter: 7))
        let top = NSStackView(views: [dot, lead, NSView(), pageLabel])
        top.alignment = .centerY
        top.spacing = 6
        let body = cell.body
        body.layout = typeset(a, page: page, width: noteWidth)
        body.openness = openness(ObjectIdentifier(a))
        // A formula wider than the list is cut off at its edge. Else it would widen the whole row, and
        // the title would run past the sidebar with it.
        body.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        body.setAccessibilityElement(true)
        body.setAccessibilityLabel(Comments.source(a))
        body.setAccessibilityRole(.staticText)
        cell.setAccessibilityLabel([lead.stringValue, pageTitle(page), Comments.source(a)].filter { !$0.isEmpty }.joined(separator: ", "))
        let stack = NSStackView(views: [top, body])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.edgeInsets = NSEdgeInsets(top: 9, left: 6, bottom: 9, right: 4)
        // Nothing in the row may stretch, or the row stays tall when its note folds back.
        body.setContentHuggingPriority(.required, for: .vertical)
        top.setHuggingPriority(.required, for: .vertical)
        stack.setHuggingPriority(.required, for: .vertical)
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

    /// The width a note is typeset at: its cell's, less the margins in `viewFor` (6 and 4 pt).
    private var noteWidth: CGFloat {
        let cell = table.numberOfRows > 0 ? table.frameOfCell(atColumn: 0, row: 0).width : table.bounds.width - 32
        return max(140, cell - 10)
    }

    /// The note typeset at the list's width.
    private func typeset(_ a: PDFAnnotation, page: PDFPage, width: CGFloat) -> NoteLayout {
        let maxW = width - 2   // `NoteBody` is 2 pt wider than the text
        let text = Comments.source(a)
        let key = "\(text)\u{0}\(Settings.preamble(for: page.document))\u{0}\(maxW)\u{0}\(Settings.proseFont.rawValue)"
        if let (k, l) = layoutCache[ObjectIdentifier(a)], k == key { return l }
        let layout = NoteLayout(source: text, preamble: Settings.preamble(for: page.document), fontSize: NoteBody.fontSize, maxWidth: maxW)
        layoutCache[ObjectIdentifier(a)] = (key, layout)
        return layout
    }

    private func pageTitle(_ page: PDFPage) -> String {
        if let label = page.label, !label.isEmpty { return "p. \(label)" }
        return "p. \((page.document?.index(for: page) ?? 0) + 1)"
    }

    @objc private func clicked() {
        let row = table.clickedRow
        guard row >= 0, row < items.count else { return }
        onSelect?(items[row].0, items[row].1)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = table.clickedRow
        guard row >= 0, row < items.count else { return }
        let a = items[row].0
        let edit = ClosureMenuItem(title: "Edit Note") { [weak self] in self?.onEdit?(a) }
        let delete = ClosureMenuItem(title: "Delete Note") { [weak self] in self?.onDelete?(a) }
        menu.addItem(edit)
        menu.addItem(.separator())
        menu.addItem(delete)
    }
}

/// The Notes list's table. It keeps the focus after a click, so the arrow keys go from note to note;
/// the keys that act on a note (Return, Delete, Space, Esc) do what they do on the page.
private final class NotesTable: NSTableView {
    /// The arrow keys selected this row.
    var onArrow: ((Int) -> Void)?
    var onNoteKey: ((NSEvent) -> Void)?
    /// A double click is on the row its first click was on: that click can fold a long note above,
    /// and another row is then under the pointer for the second.
    var onDoubleClick: ((Int) -> Void)?
    private(set) var isTakingClick = false
    /// Rows are changing height over several frames; the row held is let go when they are done.
    var isUnfolding = false { didSet { if oldValue, !isUnfolding { letGo() } } }
    private var firstRow = -1

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount > 1 else {
            firstRow = row(at: convert(event.locationInWindow, from: nil))
            isTakingClick = true
            super.mouseDown(with: event)
            isTakingClick = false
            return
        }
        if event.clickCount == 2, firstRow >= 0 { onDoubleClick?(firstRow) }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76, 49, 51, 117, 53: onNoteKey?(event)
        case 125, 126 where event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]):
            let before = selectedRow
            super.keyDown(with: event)
            guard selectedRow >= 0, selectedRow != before else { return }
            hold(selectedRow, whole: true)
            onArrow?(selectedRow)
        default: super.keyDown(with: event)
        }
    }

    // MARK: Keeping a row in place

    /// The row kept in place while the rows take their new heights, and how far below the top of the
    /// list. Corrected in the same layout as the heights, so no frame shows the row elsewhere.
    private var held: (row: Int, top: CGFloat, whole: Bool)?

    /// Keeps a row where it is now on screen, as far as the list can scroll; `whole` moves it only as
    /// much as it takes to show all of it.
    func hold(_ row: Int, whole: Bool) {
        guard let clip = enclosingScrollView?.contentView else { return }
        held = (row, rect(ofRow: row).minY - clip.bounds.minY, whole)
        if !isUnfolding { letGo() }
    }

    /// Lets go of the row held once the heights are final.
    private func letGo() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isUnfolding, self.held != nil else { return }
            self.window?.layoutIfNeeded()
            self.keepHeld()
            self.held = nil
        }
    }

    override func tile() {
        super.tile()
        keepHeld()
    }

    override func layout() {
        super.layout()
        keepHeld()
    }

    private func keepHeld() {
        guard let (row, top, whole) = held, row < numberOfRows, let scroll = enclosingScrollView else { return }
        let clip = scroll.contentView, r = rect(ofRow: row)
        let place = whole ? max(0, min(top, clip.bounds.height - r.height)) : top
        let y = min(max(0, r.minY - place), max(0, frame.height - clip.bounds.height))
        guard abs(y - clip.bounds.minY) > 0.5 else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
    }
}

/// A row of the Notes list.
private final class NoteCell: NSTableCellView {
    let body = NoteBody()
}

/// A typeset note in the list's ink: its first lines, fading out at the bottom when there are more,
/// or all of it, or anything between.
private final class NoteBody: NSView {
    static let fontSize: CGFloat = 12.5
    private static let foldedHeight = fontSize * 1.35 * 6
    private static let fadeHeight = fontSize * 2.2

    var layout: NoteLayout? { didSet { changed() } }
    /// 0 shows the first lines, 1 the whole note.
    var openness: CGFloat = 0 { didSet { if openness != oldValue { changed() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true
        // Drawn again at each height: scaled, the text would stretch while the row grows.
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }

    private func changed() {
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private var fullHeight: CGFloat { max(layout?.size.height ?? 0, NoteBody.fontSize * 1.2) + 4 }

    override var intrinsicContentSize: NSSize {
        let folded = min(fullHeight, NoteBody.foldedHeight)
        return NSSize(width: max(layout?.size.width ?? 0, 20) + 2, height: folded + (fullHeight - folded) * openness)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let layout else { return }
        let at = CGPoint(x: 0, y: bounds.height - 2), ink = NSColor.labelColor.cgColor
        let hidden = fullHeight - bounds.height
        guard hidden > 0.5 else { layout.draw(in: ctx, topLeft: at, ink: ink); return }
        ctx.saveGState()
        ctx.clip(to: bounds)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        layout.draw(in: ctx, topLeft: at, ink: ink)
        let fade = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)] as CFArray,
                              locations: [0, 1])!
        ctx.setBlendMode(.destinationIn)
        ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: min(NoteBody.fadeHeight, hidden)), end: .zero, options: [.drawsAfterEndLocation])
        ctx.endTransparencyLayer()
        ctx.restoreGState()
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
        textView.font = CommentEditor.mono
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
/// so dark typeset math stays legible and labels keep their normal colours. One shade, with or
/// without the focus: a click gives the list the focus for a moment only, and two shades would flash.
final class NotesRowView: NSTableRowView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        // The highlight is drawn again at each height as the row unfolds, not stretched.
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }

    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 6, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
        NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
        path.fill()
    }
}
