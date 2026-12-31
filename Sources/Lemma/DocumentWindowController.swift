import AppKit
import PDFKit

private extension NSToolbarItem.Identifier {
    static let history = Self("history")
    static let zoom = Self("zoom")
    static let pen = Self("pen")
    static let search = Self("search")
    static let searchButton = Self("searchButton")
}

/// The colour of the toolbar's Highlight and Note buttons, ⌃⌘H and ⌃⌘N (one for both): picked
/// from either button's menu, it lasts until Lemma quits; otherwise it is the default from Settings.
enum PenColor {
    private static var picked: NoteColor?
    static var current: NoteColor { picked ?? Settings.noteColor }
    static func pick(_ c: NoteColor) {
        picked = c
        NotificationCenter.default.post(name: .lemmaPenColorChanged, object: nil)
    }
}

extension Notification.Name {
    static let lemmaPenColorChanged = Notification.Name("LemmaPenColorChanged")
}

final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate,
                                      ReaderViewDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
    let reader = ReaderView()
    let navigator = NavigatorViewController()
    /// Back and Forward: where you jumped from, and where you read before a long scroll.
    let trail = Trail()
    let split = LemmaSplitViewController()
    private var searchItem: NSSearchToolbarItem?
    private weak var historyItem: NSToolbarItemGroup?
    /// Highlight | Note | colour: one group in the toolbar, its icons in the pen colour.
    private weak var penControl: NSSegmentedControl?
    private var searchResults: [PDFSelection] = []
    private var searchIndex = 0
    private var lastQuery = ""

    private var lemmaDocument: LemmaDocument? { document as? LemmaDocument }
    private var sidebarItem: NSSplitViewItem { split.splitViewItems[0] }
    private var notesList: NotesListController { navigator.notes }

    init(document: LemmaDocument) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let height = min(screen.height * 0.92, 1040)
        let width = min(screen.width * 0.8, height * 0.82 + 120)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarSeparatorStyle = .automatic
        window.toolbarStyle = .unified
        // In a window of its own unless tabs are asked for (macOS's own setting then still applies).
        window.tabbingMode = Settings.openInTabs ? .preferred : .automatic
        window.minSize = NSSize(width: 520, height: 420)
        super.init(window: window)
        shouldCascadeWindows = true
        window.delegate = self
        buildContent()
        buildToolbar()
        window.setContentSize(NSSize(width: width, height: height))
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var document: AnyObject? {
        didSet { if document != nil { documentReloaded() } }
    }

    // MARK: Setup

    static let desk = NSColor.underPageBackgroundColor

    private func buildContent() {
        reader.autoScales = true
        reader.displayMode = .singlePageContinuous
        reader.displaysPageBreaks = true
        reader.pageShadowsEnabled = true
        reader.backgroundColor = DocumentWindowController.desk
        reader.noteDelegate = self
        reader.pageBreakMargins = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)

        let content = NSViewController()
        let holder = NSView()
        reader.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(reader)
        let overlay = OverlayHost()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(overlay)
        reader.overlayHost = overlay
        NSLayoutConstraint.activate([
            reader.topAnchor.constraint(equalTo: holder.topAnchor),
            reader.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            reader.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            reader.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: reader.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: reader.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: reader.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: reader.trailingAnchor),
        ])
        content.view = holder

        // Cards: open state and placement are decided here.
        reader.cards.isOpen = { [weak self] a in self?.isOpen(a) ?? false }
        reader.cards.placement = { [weak self] a, page in
            self?.cardPlacement(a, on: page) ?? (CGPoint(x: a.bounds.maxX, y: a.bounds.maxY), Settings.maxWidth)
        }
        reader.cards.onSync = { [weak self] in self?.positionEditor() }
        reader.cards.onPlacementsChanged = { [weak self] in self?.placed = [:] }

        notesList.onSelect = { [weak self] a, page in self?.reveal(a, on: page, takingFocus: false) }
        notesList.onEdit = { [weak self] a in self?.beginEditing(a, isNew: false) }
        notesList.onDelete = { [weak self] a in self?.deleteComment(a) }
        notesList.onEditMacros = { [weak self] anchor in self?.showPaperMacros(from: anchor) }
        notesList.onOpenAll = { [weak self] in self?.openAll(nil) }
        notesList.onCloseAll = { [weak self] in self?.closeAll(nil) }
        notesList.onExport = { [weak self] in self?.exportNotes(nil) }
        navigator.onPickResult = { [weak self] i in self?.goToResult(i) }

        let side = NSSplitViewItem(sidebarWithViewController: navigator)
        side.minimumThickness = 200
        side.maximumThickness = 360
        side.canCollapse = true
        side.isCollapsed = true
        split.addSplitViewItem(side)
        split.addSplitViewItem(NSSplitViewItem(viewController: content))
        split.splitView.autosaveName = "LemmaSplit3"
        window?.contentViewController = split
        if ProcessInfo.processInfo.environment["LEMMA_PLAIN_TOGGLE"] == nil {
            split.preserve = { [weak self] change in self?.keepingPlace(change) ?? change() }
        }

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: reader)
        nc.addObserver(self, selector: #selector(settingsChanged), name: .lemmaSettingsChanged, object: nil)
        nc.addObserver(self, selector: #selector(penColorChanged), name: .lemmaPenColorChanged, object: nil)
        nc.addObserver(forName: .PDFViewScaleChanged, object: reader, queue: .main) { [weak self] _ in
            guard let self, let a = self.reader.selectedComment, let page = a.page else { return }
            // Zooming keeps a selected note in view.
            DispatchQueue.main.async { self.scrollToShow(self.commentFootprint(a, on: page), on: page) }
        }
    }

    func documentReloaded() {
        guard let pdf = lemmaDocument?.pdf else { return }
        cancelEditing()
        reader.select(nil)
        openSet = []; closedSet = []
        searchResults = []; lastQuery = ""
        reader.highlightedSelections = nil
        Comments.fitStickies(in: pdf)
        reader.document = pdf
        trail.attach(reader)
        trail.onChange = { [weak self] in self?.updateHistoryButtons() }
        trail.reset()
        buildReferenceIndex()
        reader.cards.attach()
        reader.cards.reset()
        navigator.attach(reader)
        pageChanged()
        placeWindow()
        restorePosition()
    }

    private func buildToolbar() {
        // Each window its own identifier: toolbars sharing one mirror every item change
        // (the search field would appear and vanish in all windows at once).
        let toolbar = NSToolbar(identifier: "LemmaToolbar4-" + UUID().uuidString)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        window?.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .history, .flexibleSpace, .zoom, .pen, .searchButton]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.search, .space]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
        case .history:
            // Back and Forward, as in Safari and Finder: through the places you jumped from
            // (links, the outline, search, notes), not page by page.
            let group = NSToolbarItemGroup(itemIdentifier: id,
                                           images: [symbol("chevron.backward"), symbol("chevron.forward")],
                                           selectionMode: .momentary, labels: ["Back", "Forward"],
                                           target: self, action: #selector(historyGroup(_:)))
            group.label = "Back/Forward"
            group.isNavigational = true
            group.autovalidates = false
            for sub in group.subitems { sub.autovalidates = false }
            historyItem = group
            DispatchQueue.main.async { [weak self] in self?.updateHistoryButtons() }
            return group
        case .zoom:
            let group = NSToolbarItemGroup(itemIdentifier: id,
                                           images: [symbol("minus.magnifyingglass"), symbol("plus.magnifyingglass")],
                                           selectionMode: .momentary, labels: ["Zoom Out", "Zoom In"],
                                           target: self, action: #selector(zoomGroup(_:)))
            group.label = "Zoom"
            return group
        case .pen:
            return penGroup(id)
        case .searchButton:
            // Search starts as a button and becomes a field when you search.
            return button(id, "Search", "magnifyingglass", #selector(focusSearch(_:)), tip: "Search (⌘F)")
        case .search:
            let item = NSSearchToolbarItem(itemIdentifier: id)
            item.searchField.delegate = self
            item.searchField.target = self
            item.searchField.action = #selector(searchAction(_:))
            item.searchField.sendsWholeSearchString = false
            item.searchField.sendsSearchStringImmediately = false
            item.searchField.placeholderString = "Search"
            item.preferredWidthForSearchField = 200
            item.resignsFirstResponderWithCancel = true
            searchItem = item
            return item
        default:
            return nil
        }
    }

    private func symbol(_ name: String) -> NSImage { NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage() }

    private func button(_ id: NSToolbarItem.Identifier, _ label: String, _ sym: String, _ action: Selector,
                        tip: String) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = label
        item.paletteLabel = label
        item.image = symbol(sym)
        item.target = self
        item.action = action
        item.toolTip = tip
        return item
    }

    /// Highlight and Note side by side with the colour they use (one for both, until Lemma quits):
    /// the last segment, a bar of the colour and an arrow, picks it.
    private func penGroup(_ id: NSToolbarItem.Identifier) -> NSToolbarItem {
        let seg = NSSegmentedControl(images: penImages(), trackingMode: .momentary, target: self, action: #selector(penSegment(_:)))
        seg.setToolTip("Highlight the selected text (⌃⌘H)", forSegment: 0)
        seg.setToolTip("Add a note to the selection, or anywhere (⌃⌘N)", forSegment: 1)
        seg.setToolTip("Colour of highlights and notes", forSegment: 2)
        penControl = seg
        let item = NSToolbarItem(itemIdentifier: id)
        item.view = seg
        item.label = "Highlight and Note"
        item.paletteLabel = "Highlight and Note"
        // When the toolbar is too narrow, the same three things as a menu.
        let form = NSMenuItem(title: "Highlight and Note", action: nil, keyEquivalent: "")
        form.submenu = NSMenu()
        form.submenu?.delegate = self
        item.menuFormRepresentation = form
        return item
    }

    @objc private func penSegment(_ seg: NSSegmentedControl) {
        switch seg.selectedSegment {
        case 0: highlightSelection(nil)
        case 1: addComment(nil)
        case 2:
            // The colour menu opens under the colour segment.
            let x = (0..<2).reduce(CGFloat(0)) { $0 + seg.width(forSegment: $1) }
            let left = x > 0 ? x : seg.bounds.width * 0.62
            penColorMenu().popUp(positioning: nil, at: NSPoint(x: left, y: seg.isFlipped ? seg.bounds.maxY + 6 : -6), in: seg)
        default: break
        }
    }

    private func penColorMenu() -> NSMenu {
        let menu = NSMenu()
        for c in NoteColor.allCases {
            let it = ClosureMenuItem(title: c.title) { PenColor.pick(c) }
            it.image = Swatch.image(c, diameter: 10)
            it.state = c == PenColor.current ? .on : .off
            menu.addItem(it)
        }
        return menu
    }

    /// Pen (its ink line in the colour), a filled note bubble in the colour, and the picker: a bar
    /// of the colour with an arrow. Drawn when shown, so black and white follow the appearance.
    private func penImages() -> [NSImage] {
        let c = PenColor.current.accent
        func drawn(_ desc: String, width: CGFloat = 24, _ body: @escaping (NSRect) -> Void) -> NSImage {
            let img = NSImage(size: NSSize(width: width, height: 20), flipped: false) { r in body(r); return true }
            img.accessibilityDescription = desc
            return img
        }
        func sym(_ name: String, _ cfg: NSImage.SymbolConfiguration, in r: NSRect, point: CGFloat = 15) {
            guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: point, weight: .regular).applying(cfg)) else { return }
            let s = img.size
            img.draw(in: NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height))
        }
        let pen = drawn("Highlight") { r in
            let ink = NSColor.labelColor.usingColorSpace(.sRGB) ?? .black
            sym("highlighter", NSImage.SymbolConfiguration(paletteColors: [ink, c]), in: r, point: 17)
        }
        let note = drawn("Note") { r in sym("text.bubble.fill", NSImage.SymbolConfiguration(paletteColors: [c]), in: r) }
        let picker = drawn("Colour", width: 26) { r in
            c.setFill()
            NSBezierPath(roundedRect: NSRect(x: r.minX + 1, y: r.midY - 2, width: 12, height: 4), xRadius: 2, yRadius: 2).fill()
            let arrow = NSColor.secondaryLabelColor.usingColorSpace(.sRGB) ?? .gray
            sym("chevron.down", NSImage.SymbolConfiguration(paletteColors: [arrow]).applying(.init(pointSize: 9, weight: .semibold)),
                in: NSRect(x: r.maxX - 10, y: r.minY, width: 10, height: r.height), point: 9)
        }
        return [pen, note, picker]
    }

    // MARK: Window

    func windowWillClose(_ notification: Notification) {
        savePosition()
        commitEditing()
    }

    func windowDidResignKey(_ notification: Notification) { savePosition() }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String { displayName }

    @objc private func pageChanged() {
        guard let doc = reader.document, let page = reader.currentPage else { return }
        let idx = doc.index(for: page) + 1
        var subtitle = "Page \(idx) of \(doc.pageCount)"
        if let label = page.label, !label.isEmpty, label != "\(idx)" { subtitle = "Page \(label) (\(idx) of \(doc.pageCount))" }
        if let why = lemmaDocument?.readOnlyReason { subtitle += " · Read only: \(why.lowercased().replacingOccurrences(of: "this pdf", with: "PDF"))" }
        window?.subtitle = subtitle
    }

    private var isReadOnly: Bool { lemmaDocument?.readOnlyReason != nil }

    private func refuseIfReadOnly() -> Bool {
        guard let why = lemmaDocument?.readOnlyReason, let window else { return false }
        let alert = NSAlert()
        alert.messageText = "\(why), so Lemma won’t change it."
        alert.informativeText = "Saving would break its signature or go against its permissions. You can still read, search and copy."
        alert.beginSheetModal(for: window)
        return true
    }

    @objc private func settingsChanged() {
        reader.cards.reset()
        notesList.reload()
        penColorChanged() // the default colour may have changed
    }

    @objc private func penColorChanged() {
        guard let seg = penControl else { return }
        for (i, img) in penImages().enumerated() { seg.setImage(img, forSegment: i) }
    }

    private func notesChanged() {
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
        reader.cards.placementsChanged()
        reader.cards.sync()
    }

    // MARK: Reading position

    private var positionKey: String? { lemmaDocument?.fileURL.map { "pos:" + $0.standardizedFileURL.path } }

    /// What was saved for this book: page, zoom and window.
    private var savedPosition: [String: Any]? {
        positionKey.flatMap { (UserDefaults.standard.dictionary(forKey: "positions") ?? [:])[$0] as? [String: Any] }
    }

    private func savePosition() {
        guard let key = positionKey, let doc = reader.document, let page = reader.currentPage else { return }
        var info: [String: Any] = ["page": doc.index(for: page), "auto": reader.autoScales, "scale": reader.scaleFactor]
        if let dest = reader.currentDestination { info["y"] = dest.point.y }
        // The window as it was last used; in full screen, the window it had before.
        if let window, !window.styleMask.contains(.fullScreen) { info["frame"] = NSStringFromRect(window.frame) }
        else if let old = savedPosition?["frame"] { info["frame"] = old }
        var all = UserDefaults.standard.dictionary(forKey: "positions") ?? [:]
        all[key] = info
        if all.count > 300 { all.removeValue(forKey: all.keys.first!) }
        UserDefaults.standard.set(all, forKey: "positions")
    }

    private var windowPlaced = false

    /// A book opens in the window it had last time (size and place), as in Preview, if that is
    /// still on a screen. A new window is set a step below and to the right of the frontmost
    /// one rather than over it, as is one whose saved place would cover another exactly.
    private func placeWindow() {
        guard !windowPlaced, let window else { return }
        windowPlaced = true
        if let saved = (savedPosition?["frame"] as? String).map(NSRectFromString),
           saved.width >= window.minSize.width, saved.height >= window.minSize.height,
           NSScreen.screens.contains(where: { let i = $0.visibleFrame.intersection(saved); return i.width > 200 && i.height > 200 }) {
            window.setFrame(saved, display: false)
        }
        guard !Settings.openInTabs else { return }
        let others = NSApp.orderedWindows.filter { $0 !== window && $0.isVisible && !$0.isMiniaturized && $0.windowController is DocumentWindowController }
        guard let front = others.first else { return }
        let top = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        let covers = others.contains { abs($0.frame.minX - top.x) < 4 && abs($0.frame.maxY - top.y) < 4 }
        guard savedPosition?["frame"] == nil || covers else { return }
        // Two calls: the first returns the point one step on from the front window's corner.
        let next = window.cascadeTopLeft(from: NSPoint(x: front.frame.minX, y: front.frame.maxY))
        window.cascadeTopLeft(from: next)
    }

    private func restorePosition() {
        guard let info = savedPosition,
              let doc = reader.document, let idx = info["page"] as? Int, idx < doc.pageCount,
              let page = doc.page(at: idx) else { return }
        DispatchQueue.main.async { [self] in
            if let auto = info["auto"] as? Bool, !auto, let scale = info["scale"] as? CGFloat {
                reader.autoScales = false
                reader.scaleFactor = scale
            }
            let y = (info["y"] as? CGFloat) ?? page.bounds(for: .cropBox).maxY
            reader.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: y)))
        }
    }

    // MARK: Open and closed notes

    /// Notes are folded by default, like Preview's: a bubble you click to read.
    /// Settings can make them open by default. Either way this is view state only.
    private var openSet = Set<ObjectIdentifier>()
    private var closedSet = Set<ObjectIdentifier>()

    private var allOpenForPlacement = false

    func isOpen(_ a: PDFAnnotation) -> Bool {
        if a === editor?.annotation || allOpenForPlacement { return true }
        let id = ObjectIdentifier(a)
        return Settings.commentsOpen ? !closedSet.contains(id) : openSet.contains(id)
    }

    func setOpen(_ a: PDFAnnotation, _ open: Bool) {
        let id = ObjectIdentifier(a)
        if open { openSet.insert(id); closedSet.remove(id) } else { openSet.remove(id); closedSet.insert(id) }
        reader.cards.placementsChanged()
        reader.cards.sync()
    }

    func reader(_ view: ReaderView, isOpen comment: PDFAnnotation) -> Bool { isOpen(comment) }

    func reader(_ view: ReaderView, toggle comment: PDFAnnotation) {
        let open = !isOpen(comment)
        if ReaderView.traceClicks { Swift.print(String(format: "%.3f toggle -> %@", CACurrentMediaTime(), open ? "open" : "closed")) }
        if open { reader.cards.justOpened.insert(ObjectIdentifier(comment)) }
        setOpen(comment, open)
        if open, let page = comment.page { scrollToShow(reader.cards.cardRect(for: comment, page: page), on: page) }
    }

    @objc func openAll(_ sender: Any?) {
        for (a, _) in Comments.all(in: reader.document) where Comments.hasCard(a) {
            openSet.insert(ObjectIdentifier(a)); closedSet.remove(ObjectIdentifier(a))
        }
        reader.cards.placementsChanged()
        reader.cards.sync()
    }

    @objc func closeAll(_ sender: Any?) {
        for (a, _) in Comments.all(in: reader.document) { openSet.remove(ObjectIdentifier(a)); closedSet.insert(ObjectIdentifier(a)) }
        reader.cards.placementsChanged()
        reader.cards.sync()
    }

    // MARK: Where cards go

    /// A card opens right beside its note's icon, reaching toward it, as if it came out of it:
    /// to the icon's right when there is room, otherwise just above it (over lines already read),
    /// and only failing that below the passage. It never covers the passage or the icon, and
    /// open cards never stack on top of each other. A card you dragged stays where you put it.
    private var placed: [ObjectIdentifier: (topLeft: CGPoint, width: CGFloat)] = [:]

    func cardPlacement(_ a: PDFAnnotation, on page: PDFPage) -> (topLeft: CGPoint, width: CGFloat) {
        if let p = placed[ObjectIdentifier(a)] { return p }
        let p = computePlacement(a, on: page)
        placed[ObjectIdentifier(a)] = p
        return p
    }

    private func computePlacement(_ a: PDFAnnotation, on page: PDFPage) -> (topLeft: CGPoint, width: CGFloat) {
        let box = page.bounds(for: reader.displayBox)
        let width = Settings.maxWidth
        let edge: CGFloat = 6
        // A card you dragged keeps its place, and as much width as fits to the page's edge.
        if let p = Comments.cardTopLeft(a) { return (p, max(100, min(width, box.maxX - p.x - 4))) }
        func size(_ w: CGFloat) -> CGSize {
            CardStyle.size(for: reader.cards.layout(for: a, page: page, width: w),
                           author: CommentCards.author(of: a), fontSize: Settings.fontSize)
        }
        // The icon: Lemma's for a sticky note, PDFKit's (as in Preview) for a passage.
        let icon = a.type == "Text" ? Comments.stickyIcon(a) : (reader.cards.iconRect(for: a) ?? a.bounds)
        let gap: CGFloat = 7          // room for the card's point
        let comfortable = min(width, 210)
        let roomRight = box.maxX - edge - (icon.maxX + gap)
        let roomLeft = icon.minX - gap - (box.minX + edge)
        let passage = a.type != "Text"
        let full = min(width, box.width - 2 * edge)
        // Where a card above or below the icon starts: most of it to the icon's left, but a card too
        // narrow for that is centred on the icon, or it would sit beside it, out of its point's reach.
        func start(_ w: CGFloat) -> CGFloat {
            max(box.minX + edge, min(icon.midX + min(24, w / 2) - w, box.maxX - edge - w))
        }
        // Where it may go, best first.
        func above() -> (CGPoint, CGFloat)? {
            // Just above the icon, its point reaching down to it, extending left from it.
            let sz = size(full)
            guard icon.maxY + gap + sz.height <= box.maxY - edge else { return nil }
            return (CGPoint(x: start(sz.width), y: icon.maxY + gap + sz.height), full)
        }
        func right() -> (CGPoint, CGFloat)? {
            // Beside the icon, to its right, tops level.
            roomRight >= comfortable ? (CGPoint(x: icon.maxX + gap, y: icon.maxY + 6), min(width, roomRight)) : nil
        }
        func left() -> (CGPoint, CGFloat)? {
            guard !passage, roomLeft >= comfortable else { return nil }
            let w = min(width, roomLeft)
            return (CGPoint(x: icon.minX - gap - size(w).width, y: icon.maxY + 6), w)
        }
        func below() -> (CGPoint, CGFloat) {
            // Below the whole passage (no room above, at the top of the page).
            let sz = size(full)
            return (CGPoint(x: start(sz.width), y: (passage ? min(a.bounds.minY, icon.minY) : icon.minY) - gap), full)
        }
        // A note on a passage covers what you have just read, never the rest of the sentence.
        let candidates = (passage ? [above(), right()] : [right(), left(), above()]).compactMap { $0 } + [below()]

        let others = Comments.onPage(page).filter { $0 !== a && Comments.hasCard($0) }
        let earlier = Comments.onPage(page).prefix { $0 !== a }.filter { Comments.hasCard($0) && isOpen($0) }
        let openCards = earlier.map { reader.cards.cardRect(for: $0, page: page) }
        let otherIcons = others.map { $0.type == "Text" ? Comments.stickyIcon($0) : (reader.cards.iconRect(for: $0) ?? $0.bounds) }
        let own = (passage ? Comments.lineRects(of: a) : []) + [icon]
        func rect(_ c: (CGPoint, CGFloat)) -> CGRect {
            let sz = size(c.1)
            return CGRect(x: c.0.x, y: c.0.y - sz.height, width: sz.width, height: sz.height)
        }
        // Never on another open card, then never on its own note, then not on other notes' icons.
        func cost(_ c: (CGPoint, CGFloat)) -> Int {
            let r = rect(c).insetBy(dx: 0.5, dy: 0.5)
            return (openCards.contains { $0.intersects(r) } ? 4 : 0)
                + (own.contains { $0.intersects(r) } ? 2 : 0)
                + (otherIcons.contains { $0.intersects(r) } ? 1 : 0)
        }
        let best = candidates.enumerated().min { (cost($0.element), $0.offset) < (cost($1.element), $1.offset) }!.element
        var p = best.0
        let w = best.1
        // Its real size, at this width (typesetting is cached): a short note's card is narrower than `w`.
        let real = size(w), h = real.height
        // Still on an open card: step away from its own note, past them, until it overlaps none.
        let goesUp = p.y - h >= icon.maxY - 0.5
        var moved = true, guardCount = 0
        while moved && guardCount < openCards.count + 1 {
            moved = false; guardCount += 1
            for r in openCards where r.intersects(CGRect(x: p.x, y: p.y - h, width: real.width, height: h)) {
                p.y = goesUp ? r.maxY + 6 + h : r.minY - 6; moved = true
            }
        }
        // Keep it on the page.
        p.y = min(box.maxY - 2, max(p.y, box.minY + h + 2))
        p.x = max(box.minX + 2, min(p.x, box.maxX - real.width - 2))
        return (p, w)
    }

    /// The passage (or icon) and its open card, for scrolling.
    private func commentFootprint(_ a: PDFAnnotation, on page: PDFPage) -> CGRect {
        var r = a.bounds
        if isOpen(a) { r = r.union(reader.cards.cardRect(for: a, page: page)) }
        return r
    }

    // MARK: Writing notes

    private var editor: CommentEditor?
    var debugEditor: CommentEditor? { editor }
    func setColorForDebug(_ c: NoteColor, of a: PDFAnnotation) { setColor(c, of: a) }
    private var editingIsNew = false
    private var editingOriginal = ""
    /// The editor's first keystroke marked the document edited (so quitting or a crash
    /// mid-edit doesn't lose the note); balanced again when the round ends.
    private var editMarkedDirty = false
    /// A save during the round wrote the draft into the note.
    private var flushedDuringEdit = false

    @objc func addComment(_ sender: Any?) {
        if refuseIfReadOnly() { return }
        commitEditing()
        if let sel = reader.currentSelection, let text = sel.string,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let page = sel.pages.first,
           let h = Comments.makeHighlight(for: sel, on: page, color: PenColor.current) {
            reader.clearSelection()
            page.addAnnotation(h)
            beginEditing(h, isNew: true)
        } else {
            reader.isPlacingNote.toggle()
            window?.makeFirstResponder(reader)
        }
    }

    func reader(_ view: ReaderView, placeCommentAt point: CGPoint, on page: PDFPage) {
        let t = Comments.makeSticky(at: point, color: PenColor.current)
        page.addAnnotation(t)
        beginEditing(t, isNew: true)
    }

    func reader(_ view: ReaderView, edit comment: PDFAnnotation) { beginEditing(comment, isNew: false) }

    /// The note turns into its LaTeX source in place; it is typeset again when you finish.
    func beginEditing(_ a: PDFAnnotation, isNew: Bool) {
        if refuseIfReadOnly() { return }
        commitEditing()
        guard let page = a.page else { return }
        editingIsNew = isNew
        editingOriginal = Comments.source(a)
        editMarkedDirty = false
        flushedDuringEdit = false
        let ed = CommentEditor(annotation: a, source: editingOriginal, color: Comments.color(a))
        ed.onCommit = { [weak self, weak ed] text in if let ed { self?.finishEditing(text, from: ed) } }
        ed.onRevert = { [weak self, weak ed] in if let ed { self?.finishEditing(nil, from: ed) } }
        ed.onFirstEdit = { [weak self] in
            guard let self, !self.editMarkedDirty else { return }
            self.editMarkedDirty = true
            self.lemmaDocument?.updateChangeCount(.changeDone)
        }
        ed.onColor = { [weak self, weak a] c in
            guard let self, let a else { return }
            self.setColor(c, of: a, undoable: !isNew) // the pen colour stays as it is
        }
        ed.onResize = { [weak self] in self?.positionEditor() }
        editor = ed
        reader.select(a)
        reader.cards.editing = a
        reader.cards.placementsChanged()
        // Above the page, not in it: the page's view is magnified, and text fields belong at screen scale.
        reader.overlayParent.addSubview(ed)
        reader.cards.sync()
        positionEditor()
        Fade.in(ed, duration: 0.15, rise: 0)
        // Keep your reading place when the editor already fits on screen.
        let edRect = reader.convert(ed.frame, from: reader.overlayParent)
        if !reader.clearRect.insetBy(dx: 0, dy: 4).contains(edRect) {
            scrollToShow(reader.convert(edRect, to: page).insetBy(dx: 0, dy: -8), on: page)
        }
        DispatchQueue.main.async { ed.focus() }
    }

    private func positionEditor() {
        guard let ed = editor, let page = ed.annotation.page else { return }
        let host = reader.overlayParent
        let r = reader.cards.cardRect(for: ed.annotation, page: page)
        let w = max(CommentEditor.minWidth, r.width * reader.scaleFactor)
        let h = ed.preferredHeight
        // A card above its note grows upward as you type, so the editor never covers the note.
        let icon = ed.annotation.type == "Text" ? Comments.stickyIcon(ed.annotation) : (reader.cards.iconRect(for: ed.annotation) ?? ed.annotation.bounds)
        let growsUp = r.minY >= icon.maxY
        var f: CGRect
        if growsUp {
            let bl = host.convert(reader.convert(CGPoint(x: r.minX, y: r.minY), from: page), from: reader)
            f = CGRect(x: bl.x, y: host.isFlipped ? bl.y - h : bl.y, width: w, height: h)
        } else {
            let tl = host.convert(reader.convert(CGPoint(x: r.minX, y: r.maxY), from: page), from: reader)
            f = CGRect(x: tl.x, y: host.isFlipped ? tl.y : tl.y - h, width: w, height: h)
        }
        // Keep it on screen horizontally.
        let visible = host.convert(reader.bounds, from: reader)
        f.origin.x = max(visible.minX + 8, min(f.minX, visible.maxX - w - 8))
        if ed.frame != f { ed.frame = f }
    }

    /// Puts what is being typed into the note (before saving), without closing the editor.
    func flushEditing() {
        guard let ed = editor else { return }
        let text = ed.textView.string
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ed.annotation.contents = text
            flushedDuringEdit = true
        }
    }

    /// What is being typed is not in the note yet. (The document need not be marked edited: only the
    /// first keystroke does that, and a save since then has cleared it.)
    var hasUnsavedDraft: Bool {
        guard let ed = editor else { return false }
        let text = ed.textView.string
        return text != (ed.annotation.contents ?? "") && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Finishes the note being written (before closing the document).
    func commitEditing() { editor?.commit() }

    private func cancelEditing() {
        guard let ed = editor else { return }
        editor = nil
        reader.cards.editing = nil
        ed.removeFromSuperview()
        if editMarkedDirty { lemmaDocument?.updateChangeCount(.changeUndone) }
        editMarkedDirty = false
    }

    /// `text` nil discards this round of edits. Only the current editor can finish.
    private func finishEditing(_ text: String?, from ed: CommentEditor) {
        guard ed === editor else { return }
        editor = nil
        reader.cards.editing = nil
        reader.cards.placementsChanged()
        Fade.out(ed, duration: 0.12)
        let a = ed.annotation
        // Start from what the note held before this round: a save may have written the draft in.
        if flushedDuringEdit { a.contents = editingOriginal.isEmpty ? nil : editingOriginal }
        // The keystroke mark is replaced by the undoable change below (or by nothing).
        if editMarkedDirty { lemmaDocument?.updateChangeCount(.changeUndone); editMarkedDirty = false }
        // If the draft reached the file but the round ends with no change, the file must be rewritten.
        let rewriteFile = flushedDuringEdit
        flushedDuringEdit = false
        guard let page = a.page else { reader.cards.sync(); return }
        let new = text ?? editingOriginal
        let empty = new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let unchanged = new == editingOriginal || (empty && editingOriginal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if editingIsNew {
            if empty {
                // Nothing written: quietly take it away again.
                page.removeAnnotation(a)
                reader.select(nil)
                if rewriteFile { lemmaDocument?.updateChangeCount(.changeDone) }
            } else {
                a.contents = new
                a.modificationDate = Date()
                refreshNative(a)
                registerUndo(action: "Add Note") { $0.remove([(a, page)], action: "Add Note") }
            }
        } else if !unchanged {
            if empty && a.type == "Text" {
                a.contents = editingOriginal
                remove([(a, page)], action: "Delete Note")
            } else {
                setSource(empty ? "" : new, of: a, previous: editingOriginal)
            }
        } else if rewriteFile {
            refreshNative(a)
            lemmaDocument?.updateChangeCount(.changeDone)
        }
        // A finished note shows its card, however the writing began (a new note, a note added to a
        // highlight, a folded note edited); a discarded round leaves it as it was.
        if text != nil, !empty, Comments.hasCard(a) { setOpen(a, true) }
        notesChanged()
        if window?.firstResponder === ed.textView || window?.firstResponder == nil { window?.makeFirstResponder(reader) }
    }

    private func setSource(_ text: String, of a: PDFAnnotation, previous: String) {
        a.contents = text.isEmpty ? nil : text
        a.modificationDate = Date()
        refreshNative(a)
        registerUndo(action: "Edit Note") { $0.setSource(previous, of: a, previous: text) }
        notesChanged()
    }

    /// PDFKit's view of a highlight (its popup, its note icon) follows the note's text only when
    /// it (re)loads the annotation, so re-add it after its text appears or goes away.
    private func refreshNative(_ a: PDFAnnotation) {
        guard let page = a.page, a.type != "Text" else { return }
        let wasSelected = reader.selectedComment === a
        page.removeAnnotation(a)
        page.addAnnotation(a)
        if wasSelected { reader.select(a) }
        // Where PDFKit then adds an icon of its own, Lemma's (already there) stays the only one.
        DispatchQueue.main.async { [weak self] in self?.reader.cards.hideNativeIcons() }
    }

    private func setColor(_ color: NoteColor, of a: PDFAnnotation, undoable: Bool = true) {
        let old = a.color
        Comments.setColor(color, of: a)
        let new = a.color
        a.page.map { reader.annotationsChanged(on: $0) }
        if undoable { registerUndo(action: "Change Color") { $0.setRawColor(old, of: a, redo: new) } }
        notesChanged()
    }

    /// Undo and redo of a colour change, each registering the other.
    private func setRawColor(_ color: NSColor, of a: PDFAnnotation, redo other: NSColor) {
        a.color = color
        a.page.map { reader.annotationsChanged(on: $0) }
        registerUndo(action: "Change Color") { $0.setRawColor(other, of: a, redo: color) }
        notesChanged()
    }

    @objc func highlightSelection(_ sender: Any?) { highlightSelection(color: PenColor.current) }

    func highlightSelection(color: NoteColor) {
        if refuseIfReadOnly() { return }
        guard let sel = reader.currentSelection, !(sel.string ?? "").isEmpty, let page = sel.pages.first,
              let h = Comments.makeHighlight(for: sel, on: page, color: color) else { NSSound.beep(); return }
        reader.clearSelection()
        insert([(h, page)], action: "Highlight")
    }

    func deleteComment(_ a: PDFAnnotation) {
        guard let page = a.page else { return }
        remove([(a, page)], action: a.type == "Text" ? "Delete Note" : "Delete Note and Highlight")
    }

    /// Takes the note off a highlight, keeping the highlight.
    private func removeNote(from a: PDFAnnotation) {
        setSource("", of: a, previous: Comments.source(a))
        setOpen(a, false)
    }

    // MARK: Undoable changes

    private func registerUndo(action: String, _ handler: @escaping (DocumentWindowController) -> Void) {
        guard let um = lemmaDocument?.undoManager else { return }
        um.registerUndo(withTarget: self, handler: handler)
        um.setActionName(action)
    }

    private func insert(_ items: [(PDFAnnotation, PDFPage)], action: String) {
        for (a, p) in items { p.addAnnotation(a) }
        registerUndo(action: action) { $0.remove(items, action: action) }
        notesChanged()
        // PDFKit adds its own icon for a note it (re)loads; Lemma's stays the only one.
        DispatchQueue.main.async { [weak self] in self?.reader.cards.hideNativeIcons() }
    }

    private func remove(_ items: [(PDFAnnotation, PDFPage)], action: String) {
        // A new note still being written was never added as far as undo knows: discard it quietly.
        if let ed = editor, editingIsNew, items.contains(where: { $0.0 === ed.annotation }) {
            finishEditing(nil, from: ed)
            let rest = items.filter { $0.0 !== ed.annotation }
            if !rest.isEmpty { remove(rest, action: action) }
            return
        }
        for (a, p) in items {
            if a === reader.selectedComment { reader.select(nil) }
            if a === editor?.annotation { cancelEditing() }
            p.removeAnnotation(a)
        }
        registerUndo(action: action) { $0.insert(items, action: action) }
        notesChanged()
    }

    private func moveCard(_ a: PDFAnnotation, to p: CGPoint?, from old: CGPoint?) {
        Comments.setCardTopLeft(p, of: a)
        reader.cards.placementsChanged()
        reader.cards.sync()
        registerUndo(action: "Move Note") { $0.moveCard(a, to: old, from: p) }
    }

    // MARK: ReaderViewDelegate

    func reader(_ view: ReaderView, delete comment: PDFAnnotation) { deleteComment(comment) }

    func reader(_ view: ReaderView, movedCardOf comment: PDFAnnotation, from oldTopLeft: CGPoint?) {
        let now = Comments.cardTopLeft(comment)
        registerUndo(action: "Move Note") { $0.moveCard(comment, to: oldTopLeft, from: now) }
    }

    func reader(_ view: ReaderView, selectionChanged comment: PDFAnnotation?) {
        notesList.select(comment)
    }

    func readerWillHandleClick(_ view: ReaderView) { commitEditing() }

    /// Clicking the paper folds the notes opened by clicking (as a popup closes), but not the one
    /// just written, so its typeset card can be read. Notes open by default (Settings) stay open.
    func readerClickedPaper(_ view: ReaderView, keeping: PDFAnnotation?) {
        guard !Settings.commentsOpen else { return }
        let open = Comments.all(in: reader.document).map(\.0).filter { isOpen($0) && $0 !== keeping }
        guard !open.isEmpty else { return }
        for a in open { openSet.remove(ObjectIdentifier(a)); closedSet.insert(ObjectIdentifier(a)) }
        reader.cards.placementsChanged()
        reader.cards.sync()
    }

    /// Back is about references: it appears once you have followed a link in the paper.
    func readerWillFollowLink(_ view: ReaderView) { trail.departing() }

    /// Lemma's colours as one row of dots in the menu itself (as Finder shows tags), under a small
    /// heading: one click picks, with no submenu. `marked` is shown as the current colour.
    private func colorRow(_ title: String, marked: NoteColor?, pick: @escaping (NoteColor) -> Void) -> [NSMenuItem] {
        let row = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        row.view = SwatchRowView(colors: NoteColor.allCases, marked: marked, pick: pick)
        return [NSMenuItem.sectionHeader(title: title), row]
    }

    /// The colour of a note or highlight, changed in one click (undoable).
    private func colorRow(for a: PDFAnnotation) -> [NSMenuItem] {
        colorRow("Color", marked: Comments.color(a)) { [weak self] c in self?.setColor(c, of: a) }
    }

    func readerContextMenu(_ view: ReaderView, for comment: PDFAnnotation?, at point: CGPoint, on page: PDFPage?) -> [NSMenuItem] {
        if isReadOnly { return [] }
        if let a = comment {
            var items: [NSMenuItem] = []
            items.append(ClosureMenuItem(title: isOpen(a) ? "Close Note" : "Open Note") { [weak self] in self?.reader(view, toggle: a) })
            items.append(ClosureMenuItem(title: "Edit Note") { [weak self] in self?.beginEditing(a, isNew: false) })
            items.append(ClosureMenuItem(title: "Copy LaTeX Source") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Comments.source(a), forType: .string)
            })
            if Comments.cardTopLeft(a) != nil {
                items.append(ClosureMenuItem(title: "Put Note Back Beside Its Passage") { [weak self] in
                    self?.moveCard(a, to: nil, from: Comments.cardTopLeft(a))
                })
            }
            items.append(.separator())
            items += colorRow(for: a)
            items.append(.separator())
            if a.type != "Text" {
                items.append(ClosureMenuItem(title: "Remove Note, Keep Highlight") { [weak self] in self?.removeNote(from: a) })
            }
            items.append(ClosureMenuItem(title: a.type == "Text" ? "Delete Note" : "Delete Note and Highlight") { [weak self] in
                self?.deleteComment(a)
            })
            return items
        }
        var items: [NSMenuItem] = []
        var bare = page.flatMap { p in p.annotations.last(where: { Comments.markupTypes.contains($0.type ?? "")
            && Comments.lineRects(of: $0).contains { $0.contains(point) } }) }
        let selection = reader.currentSelection.flatMap { ($0.string ?? "").isEmpty ? nil : $0 }
        // One thing is clicked, so one set of items (and one colour row): the selection when the
        // click is on it, else a bare highlight under the click, else a selection elsewhere.
        if bare != nil, let selection, let page {
            let onSelection = selection.selectionsByLine().contains { $0.pages.contains(page) && $0.bounds(for: page).insetBy(dx: -2, dy: -2).contains(point) }
            if onSelection { bare = nil }
        }
        if bare == nil, selection != nil {
            // Highlight in the colour clicked, this once (the pen colour stays as it is); first, as
            // the thing most often wanted for a selection.
            items += colorRow("Highlight", marked: nil) { [weak self] c in self?.highlightSelection(color: c) }
            items.append(.separator())
            items.append(ClosureMenuItem(title: "Add Note to Selection") { [weak self] in self?.addComment(nil) })
        } else if let page, bare == nil {
            items.append(ClosureMenuItem(title: "Add Note Here") { [weak self] in
                self?.reader(view, placeCommentAt: point, on: page)
            })
        }
        // A bare highlight: add a note to it, or remove it.
        if let page, let hl = bare {
            items.append(ClosureMenuItem(title: "Add Note to Highlight") { [weak self] in self?.beginEditing(hl, isNew: false) })
            items += colorRow(for: hl)
            items.append(ClosureMenuItem(title: "Remove Highlight") { [weak self] in self?.remove([(hl, page)], action: "Remove Highlight") })
        }
        return items
    }

    // MARK: References without links

    private var refGeneration = 0

    /// Reads the book's text in the background to learn where its numbered items are stated,
    /// so ⌘-click on "(II, 5.3)" can go there. Where the document has a link of its own, the link wins.
    private func buildReferenceIndex() {
        reader.refIndex = nil
        refGeneration += 1
        let generation = refGeneration
        guard let url = lemmaDocument?.fileURL else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let index = PDFDocument(url: url).flatMap(RefIndex.build)
            DispatchQueue.main.async {
                guard let self, self.refGeneration == generation else { return }
                self.reader.refIndex = index
            }
        }
    }

    // MARK: Navigating notes

    @objc func nextComment(_ sender: Any?) { stepComment(1) }
    @objc func previousComment(_ sender: Any?) { stepComment(-1) }

    private func stepComment(_ step: Int) {
        let items = Comments.all(in: reader.document)
        guard !items.isEmpty, let doc = reader.document else { NSSound.beep(); return }
        let target: (PDFAnnotation, PDFPage)
        if let cur = reader.selectedComment, let i = items.firstIndex(where: { $0.0 === cur }) {
            target = items[(i + step + items.count) % items.count]
        } else {
            let here = reader.currentPage.map { doc.index(for: $0) } ?? 0
            func idx(_ it: (PDFAnnotation, PDFPage)) -> Int { doc.index(for: it.1) }
            target = step > 0 ? (items.first { idx($0) >= here } ?? items[0]) : (items.last { idx($0) <= here } ?? items[items.count - 1])
        }
        reveal(target.0, on: target.1)
    }

    /// Shows a note: scrolls only as far as needed, selects it and opens its card. Chosen in the Notes
    /// list, the list keeps the focus, so the arrow keys go on from there.
    private func reveal(_ a: PDFAnnotation, on page: PDFPage, takingFocus: Bool = true) {
        if Comments.hasCard(a) && !isOpen(a) { setOpen(a, true) }
        reader.select(a)
        scrollToShow(commentFootprint(a, on: page), on: page)
        if takingFocus { window?.makeFirstResponder(reader) }
    }

    /// Scrolls the least distance that shows `rect` (page space) clear of the toolbar.
    private func scrollToShow(_ rect: CGRect, on page: PDFPage) {
        guard let doc = reader.documentView else { return }
        let viewRect = reader.convert(rect, from: page)
        if reader.clearRect.insetBy(dx: 0, dy: 8).contains(viewRect) { return }
        var r = viewRect.insetBy(dx: -16, dy: -16)
        let topInset = reader.bounds.height - reader.clearRect.height
        if reader.isFlipped { r.origin.y -= topInset }
        r.size.height += topInset
        doc.scrollToVisible(doc.convert(r, from: reader))
    }

    // MARK: Keeping your place

    /// Opening or closing the sidebar: the page zooms to its new fit while the panel
    /// slides, in the same animation, and you stay at the same spot.
    private var lastSidebarWidth: CGFloat = 250

    func keepingPlace(_ change: () -> Void) { keepingPlace(change, restore: true) }

    /// `restore` false: the caller moves the view itself (search goes to its match).
    func keepingPlace(_ change: () -> Void, restore: Bool) {
        let dest = restore ? reader.currentDestination : nil
        let auto = reader.autoScales
        let opening = sidebarItem.isCollapsed
        // The sidebar keeps its width while collapsed, so this is right for opening too.
        if navigator.view.frame.width > 1 { lastSidebarWidth = navigator.view.frame.width }
        guard auto, !Glide.reduceMotion, let scroll = reader.documentView?.enclosingScrollView, scroll.allowsMagnification else {
            change()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                if let dest { self?.reader.go(to: dest) }
                self?.pageChanged()
            }
            return
        }
        // The fit scale is proportional to the reader's width (measured: no fixed margin term).
        let oldAvail = max(reader.bounds.width, 1)
        let newAvail = max(oldAvail + (opening ? -lastSidebarWidth : lastSidebarWidth), 1)
        let target = scroll.magnification * newAvail / oldAvail
        reader.autoScales = false
        // The split view animates the panel itself; the zoom runs alongside in its own group
        // (nesting the two makes AppKit drop or undo the panel's animation).
        change()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1)
            scroll.animator().magnification = target
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.reader.autoScales = true
            if let dest { self.reader.go(to: dest) }
            self.pageChanged()
        })
    }

    private func setCollapsed(_ item: NSSplitViewItem, _ collapsed: Bool, restore: Bool = true) {
        guard item.isCollapsed != collapsed else { return }
        keepingPlace({ item.animator().isCollapsed = collapsed }, restore: restore)
    }

    // MARK: Paper macros

    @objc func editPaperMacros(_ sender: Any?) {
        showNavigator(.notes, toggle: false)
        DispatchQueue.main.async { [weak self] in self?.notesList.openMacros() }
    }

    private func showPaperMacros(from anchor: NSView) {
        guard let doc = reader.document else { return }
        let editor = PaperMacrosEditor(text: PaperMacros.get(doc))
        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = editor
        editor.onDone = { [weak self, weak pop] text in
            pop?.close()
            guard let self else { return }
            let old = PaperMacros.get(doc)
            if text.trimmingCharacters(in: .whitespacesAndNewlines) != old { self.setPaperMacros(text, old: old) }
        }
        pop.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    /// Used by the self-test.
    func debugSetPaperMacros(_ text: String) { setPaperMacros(text, old: PaperMacros.get(reader.document)) }

    private func setPaperMacros(_ text: String, old: String) {
        guard let doc = reader.document else { return }
        PaperMacros.set(text, on: doc)
        reader.cards.reset()
        notesList.reload()
        registerUndo(action: "Change Paper Macros") { $0.setPaperMacros(old, old: text) }
    }

    // MARK: Menu actions

    @objc func editSelectedComment(_ sender: Any?) { if let a = reader.selectedComment { beginEditing(a, isNew: false) } }
    @objc func deleteSelectedComment(_ sender: Any?) { if let a = reader.selectedComment { deleteComment(a) } }
    @objc func showDetectedReferences(_ sender: Any?) { reader.showReferenceList() }
    @objc func toggleSelectedComment(_ sender: Any?) { if let a = reader.selectedComment { self.reader(self.reader, toggle: a) } }


    @objc func showThumbnails(_ sender: Any?) { showNavigator(.thumbnails) }
    @objc func showOutline(_ sender: Any?) { showNavigator(.outline) }
    @objc func showComments(_ sender: Any?) { showNavigator(.notes) }
    @objc func filterNotes(_ sender: Any?) {
        showNavigator(.notes, toggle: false)
        notesList.focusFilter()
    }

    private func showNavigator(_ mode: SidebarMode, toggle: Bool = true) {
        if sidebarItem.isCollapsed { setCollapsed(sidebarItem, false) }
        else if toggle && navigator.mode == mode && !navigator.showingResults { setCollapsed(sidebarItem, true); return }
        navigator.show(mode)
    }

    @objc func zoomGroup(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { reader.zoomOut(nil) } else { reader.zoomIn(nil) }
    }

    @objc func zoomIn(_ sender: Any?) { reader.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { reader.zoomOut(sender) }
    @objc func actualSize(_ sender: Any?) { reader.autoScales = false; reader.scaleFactor = 1 }
    @objc func zoomToFit(_ sender: Any?) { reader.autoScales = true }

    @objc func setDisplayMode(_ sender: NSMenuItem) {
        reader.displayMode = PDFDisplayMode(rawValue: sender.tag) ?? .singlePageContinuous
        reader.autoScales = true
    }

    // Turning a page is reading on: it leaves nothing in Back.
    @objc func previousPage(_ sender: Any?) { trail.quietly { reader.goToPreviousPage(sender) } }
    @objc func nextPage(_ sender: Any?) { trail.quietly { reader.goToNextPage(sender) } }
    @objc func firstPage(_ sender: Any?) { reader.goToFirstPage(sender) }
    @objc func lastPage(_ sender: Any?) { reader.goToLastPage(sender) }
    @objc func goBack(_ sender: Any?) { trail.goBack() }
    @objc func goForward(_ sender: Any?) { trail.goForward() }
    @objc func markPlace(_ sender: Any?) { trail.markHere() }
    @objc func goToTrailPlace(_ sender: NSMenuItem) { trail.goBack(to: sender.tag) }

    @objc func historyGroup(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { goBack(sender) } else { goForward(sender) }
    }

    private func updateHistoryButtons() {
        guard let group = historyItem, group.subitems.count == 2 else { return }
        let back = trail.canGoBack, fwd = trail.canGoForward
        // Say where Back and Forward go, so a remembered place is never a surprise.
        group.subitems[0].toolTip = trail.back.last.map { "Back to \($0.label) (⌘[)" } ?? "Back (⌘[)"
        group.subitems[1].toolTip = trail.forward.last.map { "Forward to \($0.label) (⌘])" } ?? "Forward (⌘])"
        if group.subitems[0].isEnabled != back { group.subitems[0].isEnabled = back }
        if group.subitems[1].isEnabled != fwd { group.subitems[1].isEnabled = fwd }
        // The segmented control behind the group follows its items.
        if let seg = group.view as? NSSegmentedControl, seg.segmentCount == 2 {
            seg.setEnabled(back, forSegment: 0)
            seg.setEnabled(fwd, forSegment: 1)
        }
    }

    @objc func goToPagePrompt(_ sender: Any?) {
        guard let window, let doc = reader.document else { return }
        let alert = NSAlert()
        alert.messageText = "Go to Page"
        alert.informativeText = "Enter a page number (1–\(doc.pageCount)) or a printed page label."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] resp in
            guard resp == .alertFirstButtonReturn, let self else { return }
            let text = field.stringValue.trimmingCharacters(in: .whitespaces)
            var target: PDFPage?
            for i in 0..<doc.pageCount where doc.page(at: i)?.label == text { target = doc.page(at: i); break }
            if target == nil, let n = Int(text), n >= 1, n <= doc.pageCount { target = doc.page(at: n - 1) }
            if let target { self.reader.go(to: target) } else { NSSound.beep() }
        }
    }

    // MARK: Sharing

    /// A copy to send: every note shown as its typeset card on the page (other readers
    /// can't typeset LaTeX), with the passages still highlighted. Your file is untouched.
    func readingCopyData() -> Data? {
        flushEditing()
        guard let live = reader.document, let data = lemmaDocument?.popups.pdfKitData(for: live) ?? live.dataRepresentation(),
              let copy = PDFDocument(data: data) else { return nil }
        // Every card is shown in the copy, so place them as if all were open (they then don't overlap).
        allOpenForPlacement = true
        placed = [:]
        defer { allOpenForPlacement = false; reader.cards.sync() }
        var work: [(PDFPage, BakedCard, PDFAnnotation?)] = []
        for (a, livePage) in Comments.all(in: live) where Comments.hasCard(a) {
            guard let page = copy.page(at: live.index(for: livePage)) else { continue }
            let p = cardPlacement(a, on: livePage)
            let layout = NoteLayout(source: Comments.source(a), preamble: Settings.preamble(for: live),
                                    fontSize: Settings.fontSize, maxWidth: max(40, p.width - 2 * CardStyle.padX))
            let card = BakedCard(layout: layout, color: Comments.color(a), author: CommentCards.author(of: a),
                                 fontSize: Settings.fontSize, topLeft: p.topLeft, source: Comments.source(a))
            // The copy's own note: the same /NM, or failing that the same kind in the same place.
            let nm = a.value(forAnnotationKey: Comments.nameKey) as? String
            let twin = page.annotations.first { t in
                if let nm, let tnm = t.value(forAnnotationKey: Comments.nameKey) as? String { return tnm == nm }
                guard t.type == a.type, t.contents == a.contents, abs(t.bounds.minX - a.bounds.minX) < 0.5 else { return false }
                // A sticky note is shown smaller than it is written: match its top-left corner.
                if a.type == "Text" { return abs(t.bounds.maxY - a.bounds.maxY) < 0.5 }
                return abs(t.bounds.minY - a.bounds.minY) < 0.5 && abs(t.bounds.width - a.bounds.width) < 0.5
            }
            work.append((page, card, twin))
        }
        for (page, card, twin) in work {
            page.addAnnotation(card)
            // Drop the note's text (the card shows it), so readers draw no second bubble.
            if let twin { if twin.type == "Text" { page.removeAnnotation(twin) } else { twin.contents = nil } }
        }
        return copy.dataRepresentation()
    }

    @objc func exportReadingCopy(_ sender: Any?) {
        guard let window, let doc = lemmaDocument else { return }
        let title = ((doc.displayName ?? "Paper") as NSString).deletingPathExtension
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title + " (reading copy).pdf"
        panel.allowedContentTypes = [.pdf]
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            do {
                guard let data = self.readingCopyData() else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: url, options: .atomic)
            } catch {
                self.presentError(error)
            }
        }
    }

    /// Every note, in reading order, as Markdown with LaTeX math.
    @objc func exportNotes(_ sender: Any?) {
        commitEditing()
        guard let window, let doc = reader.document else { return }
        let items = Comments.all(in: doc)
        guard !items.isEmpty else { NSSound.beep(); return }
        let title = lemmaDocument?.displayName ?? "Notes"
        var md = "# Notes on \(title)\n\n"
        for (a, page) in items {
            let idx = doc.index(for: page) + 1
            let label = page.label.flatMap { $0.isEmpty ? nil : $0 } ?? "\(idx)"
            var heading = "## Page \(label)"
            if !Comments.isMine(a), let who = a.userName { heading += " — \(who)" }
            let quote = Comments.passage(of: a, on: page).map { "> \($0)\n\n" } ?? ""
            md += "\(heading)\n\n\(quote)\(Comments.source(a))\n\n"
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ((title as NSString).deletingPathExtension) + " — notes.md"
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard resp == .OK, let url = panel.url else { return }
            do { try md.write(to: url, atomically: true, encoding: .utf8) } catch { self?.presentError(error) }
        }
    }

    // MARK: Search

    /// The search field appears when you search, and goes back to a button afterwards.
    @objc func focusSearch(_ sender: Any?) {
        guard let toolbar = window?.toolbar else { return }
        if let i = toolbar.items.firstIndex(where: { $0.itemIdentifier == .searchButton }) {
            toolbar.removeItem(at: i)
            toolbar.insertItem(withItemIdentifier: .search, at: i)
        }
        DispatchQueue.main.async { [weak self] in self?.searchItem?.beginSearchInteraction() }
    }

    private func collapseSearch() {
        // Clearing the text while typing is not the end of a search.
        if let field = searchItem?.searchField, field.currentEditor() != nil { return }
        guard let toolbar = window?.toolbar, (searchItem?.searchField.stringValue ?? "").isEmpty,
              let i = toolbar.items.firstIndex(where: { $0.itemIdentifier == .search }) else { return }
        toolbar.removeItem(at: i)
        toolbar.insertItem(withItemIdentifier: .searchButton, at: i)
        searchItem = nil
    }

    func searchFieldDidEndSearching(_ sender: NSSearchField) {
        DispatchQueue.main.async { [weak self] in self?.collapseSearch() }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if (obj.object as? NSSearchField) === searchItem?.searchField {
            DispatchQueue.main.async { [weak self] in self?.collapseSearch() }
        }
    }

    /// Esc with the page focused ends a search too.
    @objc override func cancelOperation(_ sender: Any?) {
        guard searchItem != nil || !lastQuery.isEmpty else { return }
        searchItem?.searchField.stringValue = ""
        runSearch("", step: 1)
        collapseSearch()
    }

    @objc func searchAction(_ sender: NSSearchField) { runSearch(sender.stringValue, step: 1) }
    @objc func findNext(_ sender: Any?) { runSearch(lastQuery, step: 1) }
    @objc func findPrevious(_ sender: Any?) { runSearch(lastQuery, step: -1) }

    @objc func useSelectionForFind(_ sender: Any?) {
        guard let s = reader.currentSelection?.string, !s.isEmpty else { return }
        focusSearch(nil)
        DispatchQueue.main.async { [weak self] in
            self?.searchItem?.searchField.stringValue = s
            self?.lastQuery = ""
            self?.runSearch(s, step: 1)
        }
    }

    private func runSearch(_ query: String, step: Int) {
        guard let doc = reader.document else { return }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            // Keep the match you were on in view as the results close and the page widens.
            let hit = searchResults.indices.contains(searchIndex) ? searchResults[searchIndex] : nil
            searchResults = []; lastQuery = ""
            reader.highlightedSelections = nil
            reader.clearSelection()
            endSearchSidebar()
            if let hit, let page = hit.pages.first {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.scrollToShow(hit.bounds(for: page), on: page)
                    self?.pageChanged()
                }
            } else {
                pageChanged()
            }
            return
        }
        if q != lastQuery {
            searchResults = doc.findString(q, withOptions: [.caseInsensitive, .diacriticInsensitive])
            lastQuery = q
            let current = reader.currentPage.map { doc.index(for: $0) } ?? 0
            searchIndex = searchResults.firstIndex { ($0.pages.first.map { doc.index(for: $0) } ?? 0) >= current } ?? 0
            if !searchResults.isEmpty { showSearchSidebar(q) } else { endSearchSidebar() }
        } else if !searchResults.isEmpty {
            searchIndex = (searchIndex + step + searchResults.count) % searchResults.count
            // The results list was put away (another sidebar tab): bring it back.
            if !navigator.showingResults { showSearchSidebar(q) }
        }
        guard !searchResults.isEmpty else {
            reader.highlightedSelections = nil
            let inNotes = Comments.all(in: doc).filter { Comments.source($0.0).localizedCaseInsensitiveContains(q) }.count
            window?.subtitle = inNotes > 0 ? "Not in the paper · \(inNotes) of your notes mention “\(q)”" : "No matches for “\(q)”"
            NSSound.beep()
            return
        }
        // A cool, transient tint, so hits never look like your own (warm) highlights.
        for r in searchResults { r.color = NSColor.systemTeal.withAlphaComponent(0.28) }
        reader.highlightedSelections = searchResults
        let current = searchResults[searchIndex]
        reader.setCurrentSelection(current, animate: true)
        reader.go(to: current)
        navigator.selectResult(searchIndex)
        window?.subtitle = "Match \(searchIndex + 1) of \(searchResults.count)"
    }

    /// Results take over the sidebar while searching, as in Preview; it closes again
    /// afterwards if it was closed before.
    private var sidebarWasCollapsed: Bool?

    private func showSearchSidebar(_ q: String) {
        if sidebarWasCollapsed == nil { sidebarWasCollapsed = sidebarItem.isCollapsed }
        setCollapsed(sidebarItem, false, restore: false)
        navigator.showResults(searchResults, query: q)
    }

    private func endSearchSidebar() {
        navigator.endResults()
        if sidebarWasCollapsed == true { setCollapsed(sidebarItem, true) }
        sidebarWasCollapsed = nil
    }

    /// Used by the self-test.
    func debugSearch(_ q: String) -> (Bool, Int) {
        if searchItem == nil { focusSearch(nil) }
        searchItem?.searchField.stringValue = q
        runSearch(q, step: 1)
        return (navigator.showingResults, searchResults.count)
    }

    private func goToResult(_ i: Int) {
        guard i < searchResults.count else { return }
        searchIndex = i
        let current = searchResults[i]
        reader.setCurrentSelection(current, animate: true)
        reader.go(to: current)
        window?.subtitle = "Match \(i + 1) of \(searchResults.count)"
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            (control as? NSSearchField)?.stringValue = ""
            runSearch("", step: 1)
            window?.makeFirstResponder(reader)
            DispatchQueue.main.async { [weak self] in self?.collapseSearch() }
            return true
        }
        if sel == #selector(NSResponder.insertNewline(_:)) {
            let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            runSearch((control as? NSSearchField)?.stringValue ?? "", step: shift ? -1 : 1)
            return true
        }
        return false
    }

    // MARK: Validation

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let hasNotes = !Comments.all(in: reader.document).isEmpty
        switch item.action {
        case #selector(editSelectedComment(_:)), #selector(deleteSelectedComment(_:)), #selector(toggleSelectedComment(_:)):
            return reader.selectedComment != nil
        case #selector(openAll(_:)), #selector(closeAll(_:)), #selector(nextComment(_:)), #selector(previousComment(_:)),
             #selector(exportNotes(_:)):
            return hasNotes
        case #selector(highlightSelection(_:)), #selector(useSelectionForFind(_:)):
            return !(reader.currentSelection?.string ?? "").isEmpty
        case #selector(findNext(_:)), #selector(findPrevious(_:)):
            return !lastQuery.isEmpty
        case #selector(goBack(_:)):
            return trail.canGoBack
        case #selector(goForward(_:)):
            return trail.canGoForward
        case #selector(setDisplayMode(_:)):
            item.state = reader.displayMode.rawValue == item.tag ? .on : .off
            return true
        case #selector(showThumbnails(_:)), #selector(showOutline(_:)), #selector(showComments(_:)):
            let mode: SidebarMode = item.action == #selector(showThumbnails(_:)) ? .thumbnails
                : item.action == #selector(showOutline(_:)) ? .outline : .notes
            item.state = (!sidebarItem.isCollapsed && navigator.mode == mode) ? .on : .off
            return true
        default:
            return true
        }
    }
}

/// The toolbar's Highlight-and-Note group as a menu, when the toolbar is too narrow to show it.
extension DocumentWindowController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(ClosureMenuItem(title: "Highlight") { [weak self] in self?.highlightSelection(nil) })
        menu.addItem(ClosureMenuItem(title: "Add Note") { [weak self] in self?.addComment(nil) })
        menu.addItem(.separator())
        for c in NoteColor.allCases {
            let it = ClosureMenuItem(title: c.title) { PenColor.pick(c) }
            it.image = Swatch.image(c, diameter: 10)
            it.state = c == PenColor.current ? .on : .off
            menu.addItem(it)
        }
    }
}

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}

/// The window's split view; its sidebar toggle keeps the reader's place.
final class LemmaSplitViewController: NSSplitViewController {
    var preserve: ((() -> Void) -> Void)?

    override func toggleSidebar(_ sender: Any?) {
        if let preserve { preserve { super.toggleSidebar(sender) } } else { super.toggleSidebar(sender) }
    }

    /// The strip that takes hold of the divider: AppKit's is 5 pt, easily missed. Most of what is
    /// added lies over the page's margin, not over the sidebar's rows and scroller.
    override func splitView(_ splitView: NSSplitView, effectiveRect proposed: NSRect, forDrawnRect drawn: NSRect,
                            ofDividerAt index: Int) -> NSRect {
        var r = super.splitView(splitView, effectiveRect: proposed, forDrawnRect: drawn, ofDividerAt: index)
        guard r.width > 0 else { return r }
        r.origin.x -= 1
        r.size.width += 5
        return r
    }
}

// Hooks for the self-test.
extension DocumentWindowController {
    var debugEditing: PDFAnnotation? { debugEditor?.annotation }
    func debugType(_ text: String) {
        guard let tv = debugEditor?.textView else { return }
        tv.string = text
        tv.didChangeText()
    }
    func debugSetColor(_ c: NoteColor, of a: PDFAnnotation) { setColorForDebug(c, of: a) }
    func debugRevert() { debugEditor?.revert() }
}
