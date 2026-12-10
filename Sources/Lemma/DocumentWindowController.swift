import AppKit
import PDFKit

private extension NSToolbarItem.Identifier {
    static let history = Self("history")
    static let zoom = Self("zoom")
    static let highlight = Self("highlight")
    static let comment = Self("comment")
    static let fold = Self("fold")
    static let search = Self("search")
}

final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate,
                                      ReaderViewDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
    let reader = ReaderView()
    let navigator = NavigatorViewController()
    let notesPanel = NotesInspectorController()
    let split = NSSplitViewController()
    private var searchItem: NSSearchToolbarItem?
    private var searchResults: [PDFSelection] = []
    private var searchIndex = 0
    private var lastQuery = ""
    private(set) var session: NoteEditSession?
    private var peek: CardOverlayView?
    private var pendingPeek: DispatchWorkItem?
    private var notesHidden = false

    private var lemmaDocument: LemmaDocument? { document as? LemmaDocument }
    private var navigatorItem: NSSplitViewItem { split.splitViewItems[0] }
    var inspectorItem: NSSplitViewItem { split.splitViewItems[2] }

    init(document: LemmaDocument) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let height = min(screen.height * 0.92, 1040)
        let width = min(screen.width * 0.86, height * 0.82 + 320)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarSeparatorStyle = .automatic
        window.toolbarStyle = .unified
        window.tabbingMode = .preferred
        window.minSize = NSSize(width: 560, height: 420)
        super.init(window: window)
        shouldCascadeWindows = true
        window.delegate = self
        buildContent()
        buildToolbar()
        // Setting the content view controller shrinks the window to fit; restore a reading size.
        window.setContentSize(NSSize(width: width, height: height))
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var document: AnyObject? {
        didSet { if document != nil { documentReloaded() } }
    }

    // MARK: Setup

    static let desk = NSColor(name: "LemmaDesk") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.125, green: 0.122, blue: 0.118, alpha: 1)
            : NSColor(srgbRed: 0.918, green: 0.910, blue: 0.894, alpha: 1)
    }

    private func buildContent() {
        reader.autoScales = true
        reader.displayMode = .singlePageContinuous
        reader.displaysPageBreaks = true
        reader.pageShadowsEnabled = true
        reader.backgroundColor = DocumentWindowController.desk
        reader.noteDelegate = self
        reader.pageBreakMargins = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)

        // Pages run edge to edge and scroll under the glass toolbar.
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

        notesPanel.onSelect = { [weak self] item in self?.reveal(item) }
        navigator.onPickResult = { [weak self] i in self?.goToResult(i) }
        notesPanel.onEdit = { [weak self] item in
            guard let self else { return }
            switch item {
            case .lemma(let n): self.openEditor(for: n, isNew: false)
            case .foreign(let a, let p): self.convertToLemma(a, on: p)
            }
        }
        notesPanel.onToggleFold = { [weak self] n in self?.toggleFold(n) }
        notesPanel.onEditMacros = { [weak self] anchor in self?.showPaperMacros(from: anchor) }

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: navigator)
        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 320
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = true
        let contentItem = NSSplitViewItem(viewController: content)
        let inspector = NSSplitViewItem(inspectorWithViewController: notesPanel)
        inspector.minimumThickness = 260
        inspector.maximumThickness = 420
        inspector.canCollapse = true
        inspector.isCollapsed = true
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(contentItem)
        split.addSplitViewItem(inspector)
        split.splitView.autosaveName = "LemmaSplit2"
        window?.contentViewController = split

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: reader)
        nc.addObserver(self, selector: #selector(settingsChanged), name: .lemmaSettingsChanged, object: nil)
        nc.addObserver(self, selector: #selector(notesChanged), name: .lemmaNotesChanged, object: nil)
        nc.addObserver(forName: .PDFViewScaleChanged, object: reader, queue: .main) { [weak self] _ in self?.hidePeek() }
    }

    func documentReloaded() {
        guard let pdf = lemmaDocument?.pdf else { return }
        // Nothing from the previous copy of the document may survive a revert.
        session?.cancel(); session = nil
        hidePeek()
        reader.select(nil)
        searchResults = []; lastQuery = ""
        reader.highlightedSelections = nil
        reader.document = pdf
        reader.notesLayer.attach()
        reader.notesLayer.reset()
        navigator.attach(reader)
        notesPanel.attach(reader)
        pageChanged()
        // Papers you have annotated open with their notes at hand.
        if !(lemmaDocument?.allNotes.isEmpty ?? true) { inspectorItem.isCollapsed = false }
        restorePosition()
    }

    private func buildToolbar() {
        let toolbar = NSToolbar(identifier: "LemmaToolbar2")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        window?.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .history, .flexibleSpace,
         .zoom, .highlight, .comment, .search, .inspectorTrackingSeparator, .fold, .flexibleSpace, .toggleInspector]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
        case .history:
            let group = NSToolbarItemGroup(itemIdentifier: id,
                                           images: [symbol("chevron.backward"), symbol("chevron.forward")],
                                           selectionMode: .momentary, labels: ["Back", "Forward"],
                                           target: self, action: #selector(historyGroup(_:)))
            group.label = "Back/Forward"
            group.subitems[0].toolTip = "Back to where you were (⌘[)"
            group.subitems[1].toolTip = "Forward (⌘])"
            return group
        case .zoom:
            let group = NSToolbarItemGroup(itemIdentifier: id,
                                           images: [symbol("minus.magnifyingglass"), symbol("plus.magnifyingglass")],
                                           selectionMode: .momentary, labels: ["Zoom Out", "Zoom In"],
                                           target: self, action: #selector(zoomGroup(_:)))
            group.label = "Zoom"
            return group
        case .highlight:
            return button(id, "Highlight", "highlighter", #selector(highlightSelection(_:)),
                          tip: "Highlight the selected text (⌃⌘H)")
        case .comment:
            let item = button(id, "Comment", "plus.bubble", #selector(addComment(_:)),
                              tip: "Write a LaTeX comment on the selection, or anywhere (⌃⌘N)")
            item.style = .prominent
            item.backgroundTintColor = Palette.rubricUI
            return item
        case .fold:
            return button(id, "Fold All", "rectangle.compress.vertical", #selector(toggleFoldAll(_:)),
                          tip: "Fold or unfold all comments")
        case .search:
            let item = NSSearchToolbarItem(itemIdentifier: id)
            item.searchField.delegate = self
            item.searchField.target = self
            item.searchField.action = #selector(searchAction(_:))
            item.searchField.sendsWholeSearchString = false
            item.searchField.sendsSearchStringImmediately = false   // a short pause after typing
            item.searchField.placeholderString = "Search"
            item.preferredWidthForSearchField = 180
            searchItem = item
            return item
        default:
            return nil
        }
    }

    private func symbol(_ name: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
    }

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

    // MARK: Window

    func windowWillClose(_ notification: Notification) {
        savePosition()
        session?.close()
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
        MathNote.withoutNotifications { allNotes.forEach { $0.relayout() } }
        reader.notesLayer.setNeedsSync()
        notesPanel.reload()
    }

    @objc private func notesChanged() {
        lemmaDocument?.renumber()
        // Adding or removing annotations doesn't go through annotationsChanged; resync the overlays.
        reader.notesLayer.setNeedsSync()
    }

    // MARK: Reading position

    private var positionKey: String? { lemmaDocument?.fileURL.map { "pos:" + $0.standardizedFileURL.path } }

    private func savePosition() {
        guard let key = positionKey, let doc = reader.document, let page = reader.currentPage else { return }
        var info: [String: Any] = ["page": doc.index(for: page), "auto": reader.autoScales, "scale": reader.scaleFactor,
                                   "inspector": !inspectorItem.isCollapsed]
        if let dest = reader.currentDestination { info["y"] = dest.point.y }
        var all = UserDefaults.standard.dictionary(forKey: "positions") ?? [:]
        all[key] = info
        if all.count > 300 { all.removeValue(forKey: all.keys.first!) }
        UserDefaults.standard.set(all, forKey: "positions")
    }

    private func restorePosition() {
        guard let key = positionKey,
              let info = (UserDefaults.standard.dictionary(forKey: "positions") ?? [:])[key] as? [String: Any],
              let doc = reader.document, let idx = info["page"] as? Int, idx < doc.pageCount,
              let page = doc.page(at: idx) else { return }
        if let open = info["inspector"] as? Bool { inspectorItem.isCollapsed = !open }
        DispatchQueue.main.async { [self] in
            if let auto = info["auto"] as? Bool, !auto, let scale = info["scale"] as? CGFloat {
                reader.autoScales = false
                reader.scaleFactor = scale
            }
            let y = (info["y"] as? CGFloat) ?? page.bounds(for: .cropBox).maxY
            reader.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: y)))
        }
    }

    // MARK: Comments

    @objc func addComment(_ sender: Any?) {
        if refuseIfReadOnly() { return }
        session?.close()
        if let sel = reader.currentSelection, let text = sel.string,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let page = sel.pages.last {
            let link = UUID().uuidString
            let color = Settings.noteColor
            let highlights = makeHighlights(for: sel, color: color, link: link)
            let lines = sel.selectionsByLine().filter { $0.pages.first === page }
            let first = (lines.first ?? sel).bounds(for: page)
            let last = (lines.last ?? sel).bounds(for: page)
            reader.clearSelection()
            let p = placement(beside: first.union(last), on: page)
            createNote(on: page, topLeft: p.topLeft, link: link, highlights: highlights, width: p.width, margin: p.inMargin)
        } else {
            reader.isPlacingNote.toggle()
            window?.makeFirstResponder(reader)
        }
    }

    struct Placement { var topLeft: CGPoint; var width: CGFloat?; var inMargin: Bool }

    /// Where a comment on `anchor` goes: in the wider margin, level with the
    /// passage, as marginalia, when the margin has room; otherwise just below
    /// the passage. Never exactly on top of another comment.
    private func placement(beside anchor: CGRect, on page: PDFPage) -> Placement {
        let box = page.bounds(for: reader.displayBox)
        let col = textColumn(near: anchor.maxY, height: anchor.height, on: page) ?? anchor
        let gap: CGFloat = 6, edge: CGFloat = 4, minimum: CGFloat = 96
        var p = Placement(topLeft: CGPoint(x: anchor.minX, y: anchor.minY - 4), width: nil, inMargin: false)
        if Settings.prefersMargin {
            let right = box.maxX - col.maxX - gap - edge, left = col.minX - box.minX - gap - edge
            if right >= minimum {
                p = Placement(topLeft: CGPoint(x: col.maxX + gap, y: anchor.maxY + 1), width: right, inMargin: true)
            } else if left >= minimum {
                p = Placement(topLeft: CGPoint(x: box.minX + edge, y: anchor.maxY + 1), width: left, inMargin: true)
            }
        }
        p.width = p.width.map { $0 - 2 * MathNote.padX - MathNote.spine - 2 }
        // Step down past comments already there.
        let w = p.width.map { $0 + 2 * MathNote.padX + MathNote.spine } ?? 120
        for _ in 0..<20 {
            let probe = CGRect(x: p.topLeft.x, y: p.topLeft.y - 24, width: w, height: 24)
            guard let hit = page.annotations.compactMap({ $0 as? MathNote }).first(where: { $0.bounds.intersects(probe) }) else { break }
            p.topLeft.y = hit.bounds.minY - 4
        }
        return p
    }

    func reader(_ view: ReaderView, placeNoteAt point: CGPoint, on page: PDFPage) {
        createNote(on: page, topLeft: point, link: nil, highlights: [])
    }

    private func createNote(on page: PDFPage, topLeft: CGPoint, link: String?, highlights: [(PDFAnnotation, PDFPage)],
                            width: CGFloat? = nil, margin: Bool = false) {
        // Marginalia are set a little smaller, as in a printed book.
        let size = margin ? (Settings.fontSize * 0.9 * 2).rounded() / 2 : Settings.fontSize
        let note = MathNote(source: "", topLeft: topLeft, color: Settings.noteColor,
                            fontSize: size, maxWidth: width.map { min($0, Settings.maxWidth) } ?? Settings.maxWidth)
        note.linkID = link
        clamp(note, to: page, reserveWidth: min(note.maxWidth, 160))
        for (h, p) in highlights { p.addAnnotation(h) }
        page.addAnnotation(note)
        lemmaDocument?.renumber()
        reader.select(note)
        openEditor(for: note, isNew: true, highlights: highlights)
    }

    private func clamp(_ note: MathNote, to page: PDFPage, reserveWidth: CGFloat = 0) {
        let box = page.bounds(for: reader.displayBox).insetBy(dx: 6, dy: 6)
        var tl = note.topLeft
        tl.x = max(box.minX, min(tl.x, box.maxX - max(note.bounds.width, reserveWidth)))
        tl.y = min(box.maxY, max(tl.y, box.minY + note.bounds.height))
        if tl != note.topLeft { note.topLeft = tl }
    }

    private func makeHighlights(for sel: PDFSelection, color: NoteColor, link: String?) -> [(PDFAnnotation, PDFPage)] {
        var out: [(PDFAnnotation, PDFPage)] = []
        for line in sel.selectionsByLine() {
            guard let page = line.pages.first else { continue }
            let b = line.bounds(for: page)
            guard b.width > 0.5, b.height > 0.5 else { continue }
            let h = PDFAnnotation(bounds: b, forType: .highlight, withProperties: nil)
            h.color = color.highlight
            h.quadrilateralPoints = [
                NSValue(point: NSPoint(x: 0, y: b.height)), NSValue(point: NSPoint(x: b.width, y: b.height)),
                NSValue(point: NSPoint(x: 0, y: 0)), NSValue(point: NSPoint(x: b.width, y: 0)),
            ]
            h.userName = Settings.authorName
            if let link { h.setValue(link, forAnnotationKey: MathNote.linkKey) }
            out.append((h, page))
        }
        return out
    }

    @objc func highlightSelection(_ sender: Any?) {
        if refuseIfReadOnly() { return }
        guard let sel = reader.currentSelection, !(sel.string ?? "").isEmpty else { NSSound.beep(); return }
        let items = makeHighlights(for: sel, color: Settings.noteColor, link: nil)
        reader.clearSelection()
        insert(items, action: "Highlight")
    }

    private func linkedHighlights(of note: MathNote) -> [(PDFAnnotation, PDFPage)] {
        guard let link = note.linkID, let doc = reader.document else { return [] }
        var out: [(PDFAnnotation, PDFPage)] = []
        for i in 0..<doc.pageCount {
            guard let p = doc.page(at: i) else { continue }
            for a in p.annotations where !(a is MathNote) && (a.value(forAnnotationKey: MathNote.linkKey) as? String) == link {
                out.append((a, p))
            }
        }
        return out
    }

    /// The linked highlight carries the comment text too, so readers that list
    /// highlights (Preview, Acrobat, Skim) show what was said about the passage.
    private func syncHighlightText(of note: MathNote) {
        for (h, _) in linkedHighlights(of: note) { h.contents = note.source }
    }

    /// Turns a comment written in another reader into a typeset Lemma comment.
    /// A sticky note or text box is replaced; anything else (a colleague's
    /// highlight, drawing…) stays as it was and is only marked as converted.
    private func convertToLemma(_ a: PDFAnnotation, on page: PDFPage) {
        if refuseIfReadOnly() { return }
        session?.close()
        let text = a.contents ?? ""
        let replaces = a.type == "Text" || a.type == "FreeText"
        let p = replaces ? Placement(topLeft: CGPoint(x: a.bounds.minX, y: a.bounds.maxY), width: nil, inMargin: false)
                         : placement(beside: a.bounds, on: page)
        let note = MathNote(source: text, topLeft: p.topLeft, color: Settings.noteColor, fontSize: Settings.fontSize,
                            maxWidth: p.width.map { min($0, Settings.maxWidth) } ?? Settings.maxWidth)
        if let who = a.userName, !who.isEmpty { note.userName = who }
        clamp(note, to: page)
        setConverted(note, from: a, on: page, replaces: replaces, forward: true)
        reveal(.lemma(note))
    }

    private func setConverted(_ note: MathNote, from a: PDFAnnotation, on page: PDFPage, replaces: Bool, forward: Bool) {
        if forward {
            if replaces { page.removeAnnotation(a) } else { a.setValue("true", forAnnotationKey: NoteItem.convertedKey) }
            page.addAnnotation(note)
        } else {
            if session?.note === note { session?.cancel(); session = nil }
            if reader.selectedNote === note { reader.select(nil) }
            page.removeAnnotation(note)
            if replaces { page.addAnnotation(a) } else { a.removeValue(forAnnotationKey: NoteItem.convertedKey) }
        }
        registerUndo(action: "Convert Comment") { $0.setConverted(note, from: a, on: page, replaces: replaces, forward: !forward) }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    // MARK: Editing

    private func openEditor(for note: MathNote, isNew: Bool, highlights: [(PDFAnnotation, PDFPage)] = []) {
        if refuseIfReadOnly() { return }
        session?.close()
        hidePeek()
        guard let page = note.page else { return }
        let wasFolded = note.isFolded
        if wasFolded { applyFold(note, false) }
        clamp(note, to: page)
        // Bring the card into view without jumping if it is already visible.
        let visible = reader.convert(reader.safeAreaRect, to: page)
        if !visible.insetBy(dx: 0, dy: 60).contains(CGPoint(x: note.bounds.minX, y: note.bounds.maxY)) {
            reader.go(to: note.expandedBounds.insetBy(dx: -40, dy: -160), on: page)
        }
        let s = NoteEditSession(note: note, isNew: isNew, highlights: highlights, reader: reader)
        s.onResize = { [weak self] note in
            guard let self, let page = note.page else { return }
            // Grow leftwards rather than off the page edge.
            let box = page.bounds(for: self.reader.displayBox).insetBy(dx: 6, dy: 6)
            if note.bounds.maxX > box.maxX {
                note.topLeft = CGPoint(x: max(box.minX, box.maxX - note.bounds.width), y: note.topLeft.y)
            }
            if note.bounds.minY < box.minY {
                note.topLeft = CGPoint(x: note.topLeft.x, y: min(box.maxY, box.minY + note.bounds.height))
            }
        }
        s.onFirstEdit = { [weak self] in self?.lemmaDocument?.updateChangeCount(.changeDone) }
        s.onColor = { [weak self, weak note] color in
            guard let self, let note else { return }
            self.setColor(color, of: note, undoable: !isNew)
            if isNew { Settings.noteColor = color }
        }
        s.onClose = { [weak self] s in
            guard let self else { return }
            if self.session === s { self.session = nil }
            self.finishEditing(s, wasFolded: wasFolded)
        }
        session = s
        s.begin()
    }

    private func finishEditing(_ s: NoteEditSession, wasFolded: Bool) {
        let note = s.note
        // Typing marked the document changed so autosave could catch a draft; hand that over to
        // the undoable edit registered below, so Undo returns the window to its saved state.
        if s.edited { lemmaDocument?.updateChangeCount(.changeUndone) }
        guard let page = note.page else { return }
        let empty = note.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if s.isNew {
            if empty {
                // Nothing written: quietly take the card (and its highlight) away.
                page.removeAnnotation(note)
                for (h, p) in s.highlights { p.removeAnnotation(h) }
                reader.select(nil)
            } else {
                syncHighlightText(of: note)
                let items = [(note as PDFAnnotation, page)] + s.highlights
                registerUndo(action: "Add Comment") { $0.remove(items, action: "Add Comment") }
            }
        } else if note.source != s.originalSource {
            if empty {
                let items = [(note as PDFAnnotation, page)] + linkedHighlights(of: note)
                note.source = s.originalSource
                remove(items, action: "Delete Comment")
            } else {
                syncHighlightText(of: note)
                let newSource = note.source
                registerUndo(action: "Edit Comment") { $0.setSource(s.originalSource, redo: newSource, of: note) }
            }
        }
        if wasFolded && !empty && note.page != nil { applyFold(note, true) }
        if note.source != s.originalSource { note.editedElsewhere = nil }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
        if window?.firstResponder === s.slip.textView || window?.firstResponder == nil {
            window?.makeFirstResponder(reader)
        }
    }

    private func setSource(_ source: String, redo: String, of note: MathNote) {
        note.source = source
        syncHighlightText(of: note)
        registerUndo(action: "Edit Comment") { $0.setSource(redo, redo: source, of: note) }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    private func setColor(_ color: NoteColor, of note: MathNote, undoable: Bool = true) {
        let old = note.noteColor
        guard old != color else { return }
        note.noteColor = color
        for (h, _) in linkedHighlights(of: note) { h.color = color.highlight }
        reader.refresh(note)
        if let p = note.page { reader.annotationsChanged(on: p) }
        if undoable { registerUndo(action: "Change Color") { $0.setColor(old, of: note) } }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    /// Puts what is being typed into the document (before saving), without closing the editor.
    func flushEditing() { session?.flush() }
    /// Finishes any comment being written (before closing the document).
    func commitEditing() { session?.close() }

    // MARK: Folding

    func toggleFold(_ note: MathNote) {
        setFolded([note], !note.isFolded, action: note.isFolded ? "Unfold Comment" : "Fold Comment")
    }

    private func setFolded(_ notes: [MathNote], _ folded: Bool, action: String) {
        let changed = notes.filter { $0.isFolded != folded }
        guard !changed.isEmpty else { return }
        hidePeek()
        if let s = session, changed.contains(where: { $0 === s.note }) { s.close() }
        for n in changed { applyFold(n, folded) }
        registerUndo(action: action) { $0.setFolded(changed, !folded, action: action) }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    /// Folding tucks the mark into the margin when the card sat over the text,
    /// so that the folded comment never hides a word (here or in other readers).
    /// Unfolding puts the card back where it was.
    private func applyFold(_ n: MathNote, _ folded: Bool) {
        guard let page = n.page else { n.isFolded = folded; return }
        if folded {
            let open = n.topLeft
            n.isFolded = true
            if let x = marginX(forMark: n, on: page) {
                n.openTopLeft = open
                n.topLeft = CGPoint(x: x, y: open.y)
            } else {
                n.openTopLeft = nil
            }
        } else {
            n.isFolded = false
            if let o = n.openTopLeft { n.topLeft = o; n.openTopLeft = nil }
            clamp(n, to: page)
        }
    }

    /// The horizontal extent of the text near a given height on the page.
    private func textColumn(near y: CGFloat, height: CGFloat = 0, on page: PDFPage) -> CGRect? {
        let box = page.bounds(for: reader.displayBox)
        let band = CGRect(x: box.minX, y: y - height - 60, width: box.width, height: height + 120)
        guard let b = page.selection(for: band)?.bounds(for: page), b.width > 40 else { return nil }
        return b
    }

    private func marginX(forMark n: MathNote, on page: PDFPage) -> CGFloat? {
        guard let col = textColumn(near: n.bounds.maxY, on: page) else { return nil }
        let r = n.bounds
        guard r.minX < col.maxX && r.maxX > col.minX else { return nil } // already clear of the text
        let box = page.bounds(for: reader.displayBox)
        if box.maxX - col.maxX >= r.width + 8 { return col.maxX + 5 }
        if col.minX - box.minX >= r.width + 8 { return col.minX - 5 - r.width }
        return nil
    }

    private var allNotes: [MathNote] { lemmaDocument?.allNotes ?? [] }

    @objc func toggleFoldAll(_ sender: Any?) {
        let notes = allNotes
        let anyOpen = notes.contains { !$0.isFolded }
        setFolded(notes, anyOpen, action: anyOpen ? "Fold All Comments" : "Unfold All Comments")
    }
    @objc func foldAll(_ sender: Any?) { setFolded(allNotes, true, action: "Fold All Comments") }
    @objc func unfoldAll(_ sender: Any?) { setFolded(allNotes, false, action: "Unfold All Comments") }
    @objc func foldSelected(_ sender: Any?) {
        if let n = reader.selectedNote { setFolded([n], true, action: "Fold Comment") }
    }
    @objc func unfoldSelected(_ sender: Any?) {
        if let n = reader.selectedNote { setFolded([n], false, action: "Unfold Comment") }
    }
    @objc func toggleFoldSelected(_ sender: Any?) { if let n = reader.selectedNote { toggleFold(n) } }

    // MARK: Peek

    private func showPeek(_ note: MathNote) {
        guard peek == nil, session?.note !== note, let page = note.page else { return }
        let card = CardOverlayView(layout: note.noteLayout, color: note.noteColor, fontSize: note.fontSize, floating: true)
        card.zoom = reader.scaleFactor
        let r = note.expandedBounds
        var f = reader.convert(CGRect(x: r.minX, y: r.maxY - card.cardSize.height,
                                      width: card.cardSize.width, height: card.cardSize.height), from: page).integral
        let safe = reader.safeAreaRect.insetBy(dx: 6, dy: 6)
        f.origin.x = max(safe.minX, min(f.minX, safe.maxX - f.width))
        f.origin.y = max(safe.minY, min(f.minY, safe.maxY - f.height))
        card.frame = f
        reader.overlayParent.addSubview(card)
        Fade.in(card, duration: 0.15, rise: 3)
        peek = card
    }

    private func hidePeek() {
        pendingPeek?.cancel(); pendingPeek = nil
        guard let card = peek else { return }
        peek = nil
        Fade.out(card, duration: 0.12)
    }

    func reader(_ view: ReaderView, hover note: MathNote?) {
        guard let note else { hidePeek(); return }
        pendingPeek?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.showPeek(note) }
        pendingPeek = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    // MARK: Navigating comments

    @objc func nextComment(_ sender: Any?) { stepComment(1) }
    @objc func previousComment(_ sender: Any?) { stepComment(-1) }

    private func stepComment(_ step: Int) {
        let notes = allNotes.sorted { $0.ordinal < $1.ordinal }
        guard !notes.isEmpty, let doc = reader.document else { NSSound.beep(); return }
        let target: MathNote
        if let cur = reader.selectedNote, let i = notes.firstIndex(where: { $0 === cur }) {
            target = notes[(i + step + notes.count) % notes.count]
        } else {
            // Start from the current reading position.
            let here = reader.currentPage.map { doc.index(for: $0) } ?? 0
            func idx(_ n: MathNote) -> Int { n.page.map { doc.index(for: $0) } ?? 0 }
            target = step > 0 ? (notes.first { idx($0) >= here } ?? notes[0])
                              : (notes.last { idx($0) <= here } ?? notes[notes.count - 1])
        }
        reveal(.lemma(target))
    }

    private func reveal(_ item: NoteItem) {
        guard let page = item.page else { return }
        let a = item.annotation
        let rect = (a as? MathNote)?.expandedBounds ?? a.bounds
        let visible = reader.convert(reader.safeAreaRect, to: page)
        if !visible.insetBy(dx: 0, dy: 40).contains(rect) || reader.currentPage !== page {
            reader.go(to: rect.insetBy(dx: -40, dy: -140), on: page)
        }
        if case .lemma(let n) = item { reader.select(n) } else { reader.select(nil) }
        window?.makeFirstResponder(reader)
    }

    // MARK: Undoable insert / remove

    private func registerUndo(action: String, _ handler: @escaping (DocumentWindowController) -> Void) {
        guard let um = lemmaDocument?.undoManager else { return }
        um.registerUndo(withTarget: self, handler: handler)
        um.setActionName(action)
    }

    private func insert(_ items: [(PDFAnnotation, PDFPage)], action: String) {
        for (a, p) in items { p.addAnnotation(a) }
        registerUndo(action: action) { $0.remove(items, action: action) }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    private func remove(_ items: [(PDFAnnotation, PDFPage)], action: String) {
        for (a, p) in items {
            if a === reader.selectedNote { reader.select(nil) }
            if let s = session, a === s.note { s.close() }
            p.removeAnnotation(a)
        }
        registerUndo(action: action) { $0.insert(items, action: action) }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    private func move(_ note: MathNote, to topLeft: CGPoint, from old: CGPoint) {
        note.topLeft = topLeft
        if let p = note.page { reader.annotationsChanged(on: p) }
        registerUndo(action: "Move Comment") { $0.move(note, to: old, from: topLeft) }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    // MARK: ReaderViewDelegate

    func reader(_ view: ReaderView, edit note: MathNote) { openEditor(for: note, isNew: false) }

    func reader(_ view: ReaderView, delete note: MathNote) {
        guard let page = note.page else { return }
        remove([(note, page)] + linkedHighlights(of: note), action: "Delete Comment")
    }

    func reader(_ view: ReaderView, toggleFold note: MathNote) { toggleFold(note) }

    func reader(_ view: ReaderView, moved note: MathNote, from oldTopLeft: CGPoint) {
        if note.isFolded { note.openTopLeft = nil }
        registerUndo(action: "Move Comment") { [topLeft = note.topLeft] in $0.move(note, to: oldTopLeft, from: topLeft) }
        NotificationCenter.default.post(name: .lemmaNotesChanged, object: nil)
    }

    func reader(_ view: ReaderView, selectionChanged note: MathNote?) {
        notesPanel.select(note)
    }

    func readerWillHandleClick(_ view: ReaderView) {
        session?.close()
        hidePeek()
    }

    func readerContextMenu(_ view: ReaderView, for note: MathNote?, at point: CGPoint, on page: PDFPage?) -> [NSMenuItem] {
        if isReadOnly { return [] }
        if let note {
            var items: [NSMenuItem] = []
            items.append(menuItem("Edit Comment") { [weak self] in self?.openEditor(for: note, isNew: false) })
            items.append(menuItem(note.isFolded ? "Unfold" : "Fold") { [weak self] in self?.toggleFold(note) })
            let colorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
            let colors = NSMenu()
            for c in NoteColor.allCases {
                let it = menuItem(c.title) { [weak self] in self?.setColor(c, of: note) }
                it.image = Swatch.image(c, diameter: 10)
                it.state = c == note.noteColor ? .on : .off
                colors.addItem(it)
            }
            colorItem.submenu = colors
            items.append(colorItem)
            items.append(menuItem("Copy LaTeX Source") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(note.source, forType: .string)
            })
            if let earlier = note.editedElsewhere {
                items.append(menuItem("Restore Lemma’s Version") { [weak self] in
                    guard let self else { return }
                    let now = note.source
                    note.editedElsewhere = nil
                    self.setSource(earlier, redo: now, of: note)
                })
            }
            items.append(.separator())
            items.append(menuItem("Delete Comment") { [weak self] in
                guard let self else { return }
                self.reader(self.reader, delete: note)
            })
            return items
        }
        var items: [NSMenuItem] = []
        if let sel = reader.currentSelection, !(sel.string ?? "").isEmpty {
            items.append(menuItem("Comment on Selection") { [weak self] in self?.addComment(nil) })
            items.append(menuItem("Highlight") { [weak self] in self?.highlightSelection(nil) })
        } else if let page {
            items.append(menuItem("Add Comment Here") { [weak self] in
                self?.createNote(on: page, topLeft: point, link: nil, highlights: [])
            })
        }
        if let page, let foreign = page.annotations.last(where: { NoteItem.isForeignComment($0) && $0.bounds.contains(point) }) {
            items.append(menuItem("Convert to LaTeX Comment") { [weak self] in self?.convertToLemma(foreign, on: page) })
        }
        if let page, let hl = page.annotations.last(where: { $0.type == "Highlight" && $0.bounds.contains(point) }) {
            items.append(menuItem("Remove Highlight") { [weak self] in
                var all: [(PDFAnnotation, PDFPage)] = [(hl, page)]
                if let link = hl.value(forAnnotationKey: MathNote.linkKey) as? String {
                    all = page.annotations.filter { !($0 is MathNote) &&
                        ($0.value(forAnnotationKey: MathNote.linkKey) as? String) == link }.map { ($0, page) }
                }
                self?.remove(all, action: "Remove Highlight")
            })
        }
        return items
    }

    private func menuItem(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
        ClosureMenuItem(title: title, handler: handler)
    }

    // MARK: Paper macros

    @objc func editPaperMacros(_ sender: Any?) {
        if inspectorItem.isCollapsed { inspectorItem.isCollapsed = false }
        DispatchQueue.main.async { [weak self] in self?.notesPanel.openMacros() }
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
        MathNote.withoutNotifications { allNotes.forEach { $0.relayout() } }
        reader.notesLayer.sync()
        notesPanel.reload()
        registerUndo(action: "Change Paper Macros") { $0.setPaperMacros(old, old: text) }
    }

    // MARK: Menu actions

    @objc func editSelectedComment(_ sender: Any?) { if let n = reader.selectedNote { openEditor(for: n, isNew: false) } }
    @objc func deleteSelectedComment(_ sender: Any?) { if let n = reader.selectedNote { reader(reader, delete: n) } }

    @objc func toggleCommentsVisible(_ sender: Any?) {
        session?.close()
        notesHidden.toggle()
        reader.notesHidden = notesHidden
        if notesHidden { reader.select(nil) }
        // Only Lemma's own drawing hides them: the file keeps them visible for other readers.
        reader.notesLayer.sync()
    }

    @objc func showThumbnails(_ sender: Any?) { showNavigator(.thumbnails) }
    @objc func showOutline(_ sender: Any?) { showNavigator(.outline) }
    @objc func showComments(_ sender: Any?) {
        inspectorItem.animator().isCollapsed = !inspectorItem.isCollapsed
    }
    @objc func filterNotes(_ sender: Any?) {
        if inspectorItem.isCollapsed { inspectorItem.animator().isCollapsed = false }
        notesPanel.focusFilter()
    }

    private func showNavigator(_ mode: SidebarMode) {
        if navigatorItem.isCollapsed { navigatorItem.animator().isCollapsed = false }
        else if navigator.mode == mode { navigatorItem.animator().isCollapsed = true; return }
        navigator.show(mode)
    }

    @objc func historyGroup(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { reader.goBack(nil) } else { reader.goForward(nil) }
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

    @objc func previousPage(_ sender: Any?) { reader.goToPreviousPage(sender) }
    @objc func nextPage(_ sender: Any?) { reader.goToNextPage(sender) }
    @objc func firstPage(_ sender: Any?) { reader.goToFirstPage(sender) }
    @objc func lastPage(_ sender: Any?) { reader.goToLastPage(sender) }
    @objc func goBack(_ sender: Any?) { reader.goBack(sender) }
    @objc func goForward(_ sender: Any?) { reader.goForward(sender) }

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

    /// Writes every comment, in reading order, as Markdown with LaTeX math.
    @objc func exportNotes(_ sender: Any?) {
        guard let window, let doc = reader.document else { return }
        let notes = allNotes.sorted { $0.ordinal < $1.ordinal }
        guard !notes.isEmpty else { NSSound.beep(); return }
        let title = lemmaDocument?.displayName ?? "Notes"
        var md = "# Notes on \(title)\n\n"
        for n in notes {
            let idx = n.page.map { doc.index(for: $0) + 1 } ?? 0
            let label = n.page?.label.flatMap { $0.isEmpty ? nil : $0 } ?? "\(idx)"
            var quote = ""
            if let (h, p) = linkedHighlights(of: n).first,
               let s = p.selection(for: h.bounds)?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                quote = "> " + s.replacingOccurrences(of: "\n", with: " ") + "\n\n"
            }
            md += "## \(n.ordinal). Page \(label)\n\n\(quote)\(n.source)\n\n"
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ((title as NSString).deletingPathExtension) + " — notes.md"
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        panel.beginSheetModal(for: window) { resp in
            guard resp == .OK, let url = panel.url else { return }
            try? md.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    // MARK: Find

    @objc func focusSearch(_ sender: Any?) {
        guard let item = searchItem else { return }
        item.beginSearchInteraction()
    }

    @objc func searchAction(_ sender: NSSearchField) { runSearch(sender.stringValue, step: 1) }
    @objc func findNext(_ sender: Any?) { runSearch(lastQuery, step: 1) }
    @objc func findPrevious(_ sender: Any?) { runSearch(lastQuery, step: -1) }

    @objc func useSelectionForFind(_ sender: Any?) {
        guard let s = reader.currentSelection?.string, !s.isEmpty else { return }
        searchItem?.searchField.stringValue = s
        lastQuery = ""
        runSearch(s, step: 1)
    }

    private func runSearch(_ query: String, step: Int) {
        guard let doc = reader.document else { return }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            searchResults = []; lastQuery = ""
            reader.highlightedSelections = nil
            pageChanged()
            endSearchSidebar()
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
        }
        guard !searchResults.isEmpty else {
            reader.highlightedSelections = nil
            let inNotes = allNotes.filter { $0.source.localizedCaseInsensitiveContains(q) }.count
            window?.subtitle = inNotes > 0 ? "Not in the paper · \(inNotes) of your notes mention “\(q)”" : "No matches for “\(q)”"
            NSSound.beep()
            return
        }
        for r in searchResults { r.color = NSColor.systemYellow.withAlphaComponent(0.45) }
        reader.highlightedSelections = searchResults
        let current = searchResults[searchIndex]
        reader.setCurrentSelection(current, animate: true)
        reader.go(to: current)
        navigator.selectResult(searchIndex)
        window?.subtitle = "Match \(searchIndex + 1) of \(searchResults.count)"
    }

    /// Results take over the left sidebar while searching, as in Preview; it closes again afterwards
    /// if it was closed before.
    private var sidebarWasCollapsed: Bool?

    private func showSearchSidebar(_ q: String) {
        if sidebarWasCollapsed == nil { sidebarWasCollapsed = navigatorItem.isCollapsed }
        if navigatorItem.isCollapsed { navigatorItem.animator().isCollapsed = false }
        navigator.showResults(searchResults, query: q)
    }

    private func endSearchSidebar() {
        navigator.endResults()
        if sidebarWasCollapsed == true { navigatorItem.animator().isCollapsed = true }
        sidebarWasCollapsed = nil
    }

    /// Used by the self-test.
    func debugSearch(_ q: String) -> (Bool, Int) {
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
        switch item.action {
        case #selector(editSelectedComment(_:)), #selector(deleteSelectedComment(_:)),
             #selector(toggleFoldSelected(_:)), #selector(foldSelected(_:)), #selector(unfoldSelected(_:)):
            return reader.selectedNote != nil
        case #selector(foldAll(_:)), #selector(unfoldAll(_:)), #selector(nextComment(_:)),
             #selector(previousComment(_:)), #selector(exportNotes(_:)):
            return !allNotes.isEmpty
        case #selector(highlightSelection(_:)), #selector(useSelectionForFind(_:)):
            return !(reader.currentSelection?.string ?? "").isEmpty
        case #selector(findNext(_:)), #selector(findPrevious(_:)):
            return !lastQuery.isEmpty
        case #selector(setDisplayMode(_:)):
            item.state = reader.displayMode.rawValue == item.tag ? .on : .off
            return true
        case #selector(toggleCommentsVisible(_:)):
            item.title = notesHidden ? "Show Comments on Page" : "Hide Comments on Page"
            return true
        case #selector(showThumbnails(_:)), #selector(showOutline(_:)):
            let mode: SidebarMode = item.action == #selector(showThumbnails(_:)) ? .thumbnails : .outline
            item.state = (!navigatorItem.isCollapsed && navigator.mode == mode) ? .on : .off
            return true
        case #selector(showComments(_:)):
            item.state = inspectorItem.isCollapsed ? .off : .on
            return true
        default:
            return true
        }
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        if item.itemIdentifier == .fold {
            let anyOpen = allNotes.contains { !$0.isFolded }
            item.label = anyOpen ? "Fold All" : "Unfold All"
            item.image = symbol(anyOpen ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
            return !allNotes.isEmpty
        }
        return true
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
