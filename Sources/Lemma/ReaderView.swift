import AppKit
import PDFKit
import QuartzCore

protocol ReaderViewDelegate: AnyObject {
    func reader(_ view: ReaderView, placeCommentAt point: CGPoint, on page: PDFPage)
    func reader(_ view: ReaderView, toggle comment: PDFAnnotation)
    func reader(_ view: ReaderView, isOpen comment: PDFAnnotation) -> Bool
    func reader(_ view: ReaderView, edit comment: PDFAnnotation)
    func reader(_ view: ReaderView, delete comment: PDFAnnotation)
    func reader(_ view: ReaderView, movedCardOf comment: PDFAnnotation, from oldTopLeft: CGPoint?)
    func reader(_ view: ReaderView, selectionChanged comment: PDFAnnotation?)
    /// A click landed on the page; finish any comment being written.
    func readerWillHandleClick(_ view: ReaderView)
    func readerWillFollowLink(_ view: ReaderView)
    /// A plain click on the paper (no note, card, link or text selection): open notes fold,
    /// except `keeping`, the note just finished by this click.
    func readerClickedPaper(_ view: ReaderView, keeping: PDFAnnotation?)
    func readerContextMenu(_ view: ReaderView, for comment: PDFAnnotation?, at point: CGPoint, on page: PDFPage?) -> [NSMenuItem]
}

/// PDFView plus Lemma's comments. A comment is a standard note (a highlight with a
/// note, or a sticky note); clicking its bubble, its icon or the passage opens a
/// typeset card, which can be dragged, and double-clicked to edit.
final class ReaderView: PDFView {
    weak var noteDelegate: ReaderViewDelegate?

    private(set) weak var selectedComment: PDFAnnotation?

    func select(_ comment: PDFAnnotation?) {
        guard comment !== selectedComment else { return }
        selectedComment = comment
        cards.selected = comment
        cards.sync()
        noteDelegate?.reader(self, selectionChanged: comment)
    }

    var isPlacingNote = false {
        didSet {
            if isPlacingNote { placementHint.show(in: overlayParent) } else { placementHint.hide() }
            window?.invalidateCursorRects(for: self)
            if isPlacingNote { NSCursor.crosshair.set() } else { NSCursor.arrow.set() }
        }
    }

    var notesHidden = false { didSet { cards.sync() } }

    /// Floating chrome (the placement hint) lives in a transparent sibling above the reader.
    weak var overlayHost: NSView?
    var overlayParent: NSView { overlayHost ?? self }
    /// Where page-attached views live: PDFKit's scrolling document view.
    var pageLayer: NSView { documentView ?? overlayParent }
    private(set) lazy var cards = CommentCards(reader: self)

    private let placementHint = GlassHint(text: "Click where the note should go · Esc to cancel")
    private let linkPreview = LinkPreviewController()

    /// The part of the reader not under the glass toolbar (pages scroll beneath it).
    var clearRect: CGRect {
        guard let window else { return bounds }
        let inWindow = convert(bounds, to: nil)
        let top = max(0, inWindow.maxY - window.contentLayoutRect.maxY)
        var r = bounds
        if isFlipped { r.origin.y += top }
        r.size.height -= top
        return r
    }

    // MARK: Staying at the same spot

    /// The line being read: the page point just under the toolbar, in the middle.
    private var heldPlace: (page: PDFPage, point: CGPoint)?
    private var isKeepingPlace = false
    /// Changes under way: a second one can begin before the first is over.
    private var placeHolds = 0
    private var inputDuringHold: Any?
    /// Where the button went down on the page during a hold (window coordinates), until it comes up.
    private var pressedAt: CGPoint?

    private var topOfReading: CGPoint {
        let r = clearRect
        return CGPoint(x: r.midX, y: isFlipped ? r.minY + 1 : r.maxY - 1)
    }

    /// The page at the top of what shows, and how high on it that is: where `go(to:)` puts a destination.
    var readingPlace: (page: PDFPage, y: CGFloat)? {
        guard let page = page(for: topOfReading, nearest: true) else { return nil }
        let r = clearRect
        return (page, convert(CGPoint(x: r.midX, y: isFlipped ? r.minY : r.maxY), to: page).y)
    }

    /// Keeps the line being read where it is while the view changes width and zoom, in every frame, until
    /// `letGoOfPlace`. (`currentDestination` and `go(to:)` do not serve: they disagree by the height of
    /// the toolbar, so each round moved the page, and going back at the end was a jump.)
    func holdPlace() {
        placeHolds += 1
        watchInput()
        guard heldPlace == nil, let page = page(for: topOfReading, nearest: true) else { return }
        heldPlace = (page, convert(topOfReading, to: page))
    }

    func letGoOfPlace() {
        guard placeHolds > 0 else { return }
        keepPlace()
        placeHolds -= 1
        guard placeHolds == 0 else { return }
        heldPlace = nil
        pressedAt = nil
        inputDuringHold.map(NSEvent.removeMonitor)
        inputDuringHold = nil
        centreAtFit()
    }

    /// The reader's own move wins over the place held. A scroll or a click on the page or in the sidebar
    /// lets go of it: a link or a contents entry goes to its place only when the button is let go, by
    /// then the place must be free. (A click in the toolbar does not: it may be the sidebar's button
    /// again.) After a key, such as Page Down, the place gone to is held. Seen before anything handles
    /// it, because PDFKit's scroll view takes the wheel without passing it on to this view.
    private func watchInput() {
        guard inputDuringHold == nil else { return }
        inputDuringHold = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown, .leftMouseDown, .leftMouseUp]) { [weak self] event in
            if event.type == .leftMouseUp { self?.pressedAt = nil }
            guard let self, let window = self.window, event.window === window else { return event }
            if event.type == .leftMouseDown {
                if window.contentLayoutRect.contains(event.locationInWindow) {
                    self.heldPlace = nil
                    if self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.pressedAt = event.locationInWindow }
                }
                return event
            }
            if event.type == .scrollWheel {
                if self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.heldPlace = nil }
                return event
            }
            guard self.heldPlace != nil else { return event }
            self.heldPlace = nil
            DispatchQueue.main.async {
                guard self.placeHolds > 0, self.heldPlace == nil, let page = self.page(for: self.topOfReading, nearest: true) else { return }
                self.heldPlace = (page, self.convert(self.topOfReading, to: page))
            }
            return event
        }
    }

    // MARK: Fitting while the sidebar moves

    /// Set while the view is at fit and the sidebar moves: how far right of the view's middle the pages'
    /// middle is (left of it, where a scroller stays). In each step the zoom is the fit for the width the
    /// panel leaves. An animation of its own, beside the panel's, is never quite in step with it, and the
    /// margins swell and shrink by what they differ.
    private var fitOffset: CGFloat?
    /// Changes under way, as in `placeHolds`.
    private var fits = 0

    private var middleOfPages: CGFloat? {
        (documentView?.enclosingScrollView?.contentView).map { convert(CGPoint(x: $0.documentRect.midX, y: $0.bounds.midY), from: $0).x }
    }

    /// Call at fit, or while this is already going on; until `stopFollowingWidth`, which goes back to fit.
    /// Returns false when the view is not at fit.
    func followWidth() -> Bool {
        if fitOffset == nil {
            guard autoScales, bounds.width > 1, let scroll = documentView?.enclosingScrollView, scroll.allowsMagnification,
                  let middle = middleOfPages else { return false }
            fitOffset = middle - bounds.midX
            // PDFKit's own fitting moves the page after the line is put in its place.
            autoScales = false
            cards.isZoomMoving = true
        }
        fits += 1
        return true
    }

    func stopFollowingWidth() {
        guard fits > 0 else { return }
        fits -= 1
        guard fits == 0 else { return }
        atTheSamePlace {
            autoScales = true
            layoutSubtreeIfNeeded()
        }
        fitOffset = nil
        cards.isZoomMoving = false
    }

    override func setFrameSize(_ newSize: NSSize) {
        guard fitOffset != nil, newSize.width > 1, let scroll = documentView?.enclosingScrollView else {
            return super.setFrameSize(newSize)
        }
        // One pass over the cards for all of it.
        cards.syncOnce {
            atTheSamePlace {
                super.setFrameSize(newSize)
                // Not simply in proportion to the width: a single page is fitted to the height as well.
                let fit = scaleFactorForSizeToFit
                if fit > 0 { scroll.magnification = fit }
            }
        }
    }

    /// One step of the zoom. The line held stays; once the reader has let go of it by moving, what is
    /// under the toolbar now stays, wherever they went. While the button is down it is what is under
    /// the pointer, so that a link is still there when the button comes up.
    private func atTheSamePlace(_ step: () -> Void) {
        func anchor() -> CGPoint { heldPlace == nil ? pressedAt.map { convert($0, from: nil) } ?? topOfReading : topOfReading }
        let at = anchor()
        let place = heldPlace ?? page(for: at, nearest: true).map { ($0, convert(at, to: $0)) }
        step()
        if let place { put(place, at: anchor()) }
    }

    private func keepPlace() {
        if let heldPlace { put(heldPlace, at: topOfReading) }
    }

    /// Scrolls so that a place on a page is at a point of this view.
    private func put(_ place: (page: PDFPage, point: CGPoint), at wantedHere: CGPoint) {
        guard !isKeepingPlace, let doc = documentView, let clip = doc.enclosingScrollView?.contentView else { return }
        let now = doc.convert(convert(place.point, from: place.page), from: self), wanted = doc.convert(wantedHere, from: self)
        var b = clip.bounds
        // At fit the pages stay in the middle, as `centreAtFit` leaves them.
        if let fitOffset { b.origin.x += clip.documentRect.midX - clip.convert(CGPoint(x: bounds.midX + fitOffset, y: bounds.midY), from: self).x }
        else { b.origin.x += now.x - wanted.x }
        b.origin.y += now.y - wanted.y
        b = clip.constrainBoundsRect(b)
        guard abs(b.minX - clip.bounds.minX) > 0.25 || abs(b.minY - clip.bounds.minY) > 0.25 else { return }
        isKeepingPlace = true
        clip.scroll(to: b.origin)
        clip.enclosingScrollView?.reflectScrolledClipView(clip)
        isKeepingPlace = false
    }

    // MARK: Centred at fit

    private var centring: [NSObjectProtocol] = []

    /// Zoom to Fit leaves out the room of a scroller that stays (a mouse is connected), so the pages
    /// are that much wider than what shows. Going to a place, as after closing the sidebar, scrolled
    /// the left margin away. At fit the pages stay in the middle. Call when the document is set.
    func keepCentredAtFit() {
        centring.forEach(NotificationCenter.default.removeObserver)
        centring = []
        guard let clip = documentView?.enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        // Within the scroll itself, so no frame shows the page to one side.
        centring = [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: clip, queue: nil) { [weak self] _ in
                guard let self else { return }
                if self.heldPlace != nil { self.keepPlace() } else { self.centreAtFit() }
            }
        }
        centreAtFit()
    }

    private func centreAtFit() {
        guard autoScales, !isKeepingPlace, let scroll = documentView?.enclosingScrollView, scroll.scrollerStyle == .legacy,
              let scroller = scroll.verticalScroller, !scroller.isHidden else { return }
        let clip = scroll.contentView, pages = clip.documentRect
        let hidden = pages.width - clip.bounds.width
        guard hidden > 0, hidden <= (scroller.frame.width + 2) / max(scroll.magnification, 0.01) else { return }
        let x = pages.midX - clip.bounds.width / 2
        guard abs(x - clip.bounds.minX) > 0.25 else { return }
        clip.scroll(to: NSPoint(x: x, y: clip.bounds.minY))
        scroll.reflectScrolledClipView(clip)
    }

    override func annotationsChanged(on page: PDFPage) {
        super.annotationsChanged(on: page)
        cards.sync()
    }

    // MARK: Hit testing (page space)

    private func locate(_ windowPoint: NSPoint) -> (PDFPage, CGPoint)? {
        let p = convert(windowPoint, from: nil)
        guard let page = page(for: p, nearest: false) else { return nil }
        return (page, convert(p, to: page))
    }

    /// PDFKit's note icon beside a commented passage (as in Preview), or a sticky note's icon.
    func commentIcon(at pp: CGPoint, on page: PDFPage) -> PDFAnnotation? {
        guard !notesHidden else { return nil }
        for a in page.annotations.reversed() where Comments.hasCard(a) {
            if a.type == "Text" {
                if Comments.stickyIcon(a).insetBy(dx: -2, dy: -2).contains(pp) { return a }
            } else if let icon = cards.iconRect(for: a) {
                if icon.insetBy(dx: -4, dy: -4).contains(pp) { return a }
            }
        }
        return nil
    }

    /// A commented passage under the point.
    func commentedPassage(at pp: CGPoint, on page: PDFPage) -> PDFAnnotation? {
        guard !notesHidden else { return nil }
        return page.annotations.reversed().first { a in
            Comments.hasCard(a) && a.type != "Text" && Comments.lineRects(of: a).contains { $0.contains(pp) }
        }
    }

    // MARK: Mouse

    // MARK: PDFKit's note icon

    /// PDFKit shows a highlight's note icon as a small view of its own; a click on it would open
    /// PDFKit's yellow popup. Lemma keeps the icon (it is what Preview shows) but takes the click,
    /// so the icon opens and closes Lemma's card instead.
    private static func isNoteIcon(_ v: NSView) -> Bool {
        var view: NSView? = v
        for _ in 0..<3 {
            guard let x = view else { return false }
            if NSStringFromClass(type(of: x)).contains("CursorManagingImageView") { return true }
            view = x.superview
        }
        return false
    }

    // MARK: References without links

    /// Where numbered items are stated, for books without links (built in the background).
    var refIndex: RefIndex? { didSet { refCache = [:]; hideRefUnderline(); referenceList?.indexChanged() } }
    /// View ▸ Detected References, made when first shown.
    private(set) var referenceList: ReferenceListController?
    func showReferenceList() {
        if referenceList == nil { referenceList = ReferenceListController(reader: self) }
        referenceList?.present()
    }
    /// The document's own links on a page that lead somewhere inside it.
    private func ownLinks(on page: PDFPage) -> [CGRect] {
        guard let doc = document else { return [] }
        return page.annotations.filter { RefIndex.internalPage(of: $0, in: doc) != nil }.map(\.bounds)
    }
    private var refCache: [Int: [(RefToken, [CGRect])]] = [:]
    private var refUnderline: RefUnderlineView?
    private var refHoverKey: String?

    /// The references on a page that lead somewhere, with their rectangles (worked out once).
    private func refTargets(on page: PDFPage) -> [(RefToken, [CGRect])] {
        guard let refIndex, let doc = document else { return [] }
        let i = doc.index(for: page)
        if let c = refCache[i] { return c }
        // Where the document links a reference itself, its link is followed instead.
        let links = ownLinks(on: page)
        let found = refIndex.tokens(pageIndex: i, text: page.string ?? "").filter { $0.target != nil }.map { t in
            (t, page.selection(for: t.range)?.selectionsByLine().map { $0.bounds(for: page) } ?? [])
        }.filter { tok in !tok.1.contains { r in links.contains { $0.intersects(r) } } }
        refCache[i] = found
        return found
    }

    func refTarget(at pp: CGPoint, on page: PDFPage) -> (RefToken, [CGRect])? {
        refTargets(on: page).first { $0.1.contains { $0.insetBy(dx: -1, dy: -2).contains(pp) } }
    }

    /// The token under a point, among `tokens` (for tests: the same geometry as a click).
    static func refToken(at pp: CGPoint, in tokens: [RefToken], page: PDFPage) -> RefToken? {
        tokens.first { t in
            t.target != nil && (page.selection(for: t.range)?.selectionsByLine() ?? []).contains {
                $0.bounds(for: page).insetBy(dx: -1, dy: -2).contains(pp)
            }
        }
    }

    /// With ⌘ held over a reference: a link's cursor and underline, and a preview of where it
    /// leads. Returns whether the pointer is over one.
    @discardableResult
    private func updateRefHover(_ windowPoint: NSPoint, command: Bool) -> Bool {
        guard command, !isPlacingNote, let (page, pp) = locate(windowPoint),
              cards.card(at: pp, on: page) == nil, let (tok, rects) = refTarget(at: pp, on: page),
              let t = tok.target, let doc = document, let target = doc.page(at: t.pageIndex) else {
            hideRefUnderline()
            return false
        }
        NSCursor.pointingHand.set()
        let key = "\(tok.pageIndex):\(tok.range.location)"
        if refHoverKey != key {
            refHoverKey = key
            showRefUnderline(rects, on: page)
        }
        let anchor = rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) }
        let idx = t.pageIndex + 1
        let pageName = target.label.map { $0 != "\(idx)" ? "p. \($0)" : "p. \(idx)" } ?? "p. \(idx)"
        let what = ["Paragraph", "Equation", "Display"].contains(t.kind) ? "" : t.kind + " "
        let place = t.isPage ? "p. \(t.key.number)"
            : t.kind == "Citation" ? "[\(t.key.number)]  ·  \(pageName)" : "\(what)\(t.key.number)  ·  \(pageName)"
        linkPreview.hover(key: key, anchor: anchor, on: page, destination: destination(of: t, on: target),
                          caption: "\(place)  ·  ⌘-click to go, ⌘[ to come back", in: self)
        return true
    }

    private func destination(of t: RefTarget, on page: PDFPage) -> PDFDestination {
        let box = page.bounds(for: .cropBox)
        if t.isPage { return PDFDestination(page: page, at: CGPoint(x: box.minX, y: box.maxY)) }
        let line = page.selection(for: t.labelRange).map { $0.selectionsByLine().first?.bounds(for: page) ?? $0.bounds(for: page) }
        return PDFDestination(page: page, at: CGPoint(x: box.minX, y: min((line?.maxY ?? box.maxY) + 30, box.maxY)))
    }

    /// Goes to where a numbered item is stated, and lights its line up for a moment.
    func jump(to t: RefTarget) {
        guard let doc = document, let page = doc.page(at: t.pageIndex) else { return }
        linkPreview.close()
        go(to: destination(of: t, on: page))
        guard !t.isPage, let sel = page.selection(for: t.labelRange) else { return }
        let line = sel.selectionsByLine().first?.bounds(for: page) ?? sel.bounds(for: page)
        let flash = page.selectionForLine(at: CGPoint(x: line.midX, y: line.midY)) ?? sel
        flash.color = NSColor.systemYellow.withAlphaComponent(0.55)
        highlightedSelections = (highlightedSelections ?? []) + [flash]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            let rest = (self.highlightedSelections ?? []).filter { $0 !== flash }
            self.highlightedSelections = rest.isEmpty ? nil : rest
        }
    }

    private func showRefUnderline(_ rects: [CGRect], on page: PDFPage) {
        let host = pageLayer
        let inHost = rects.map { host.convert(convert($0, from: page), from: self) }
        guard let first = inHost.first else { return }
        let frame = inHost.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -1, dy: -2)
        let v = refUnderline ?? RefUnderlineView()
        if v.superview !== host { host.addSubview(v) }
        v.frame = frame
        v.lines = inHost.map { r in
            let local = v.convert(r, from: host)
            return CGRect(x: local.minX, y: v.isFlipped ? local.maxY : local.minY, width: local.width, height: 0)
        }
        refUnderline = v
    }

    func hideRefUnderline() {
        refHoverKey = nil
        refUnderline?.removeFromSuperview()
        refUnderline = nil
    }

    // MARK: Back and Forward

    /// PDFView answers ⌘[ and ⌘] with its own history; Lemma's trail answers instead.
    private var trailOwner: DocumentWindowController? { window?.windowController as? DocumentWindowController }
    override func goBack(_ sender: Any?) { trailOwner?.goBack(sender) }
    override func goForward(_ sender: Any?) { trailOwner?.goForward(sender) }
    override var canGoBack: Bool { trailOwner?.trail.canGoBack ?? false }
    override var canGoForward: Bool { trailOwner?.trail.canGoForward ?? false }
    // (PDFView validates its Back and Forward menu items through canGoBack and canGoForward.)

    override func hitTest(_ point: NSPoint) -> NSView? {
        let v = super.hitTest(point)
        if let v, v !== self, ReaderView.isNoteIcon(v) { return self }
        return v
    }

    /// PDFKit's note icon under a window point, found afresh for each click (never remembered:
    /// anything can hit-test, and PDFKit replaces the icon view whenever the note is re-added).
    private func noteIconView(at windowPoint: NSPoint) -> NSView? {
        guard let sv = superview else { return nil }
        guard let v = super.hitTest(sv.convert(windowPoint, from: nil)), v !== self, ReaderView.isNoteIcon(v) else { return nil }
        return v
    }

    /// The note whose icon this is: the commented annotation whose icon is nearest to it.
    private func comment(forIcon icon: NSView, where wanted: (PDFAnnotation) -> Bool = Comments.hasCard) -> PDFAnnotation? {
        let r = convert(icon.convert(icon.bounds, to: nil), from: nil)
        guard let page = page(for: CGPoint(x: r.midX, y: r.midY), nearest: true) else { return nil }
        let pr = convert(r, to: page)
        let c = CGPoint(x: pr.midX, y: pr.midY)
        func distance(_ a: PDFAnnotation) -> CGFloat {
            let b = cards.iconRect(for: a) ?? a.bounds
            let dx = max(b.minX - c.x, 0, c.x - b.maxX), dy = max(b.minY - c.y, 0, c.y - b.maxY)
            return hypot(dx, dy)
        }
        let best = page.annotations.filter(wanted).min { distance($0) < distance($1) }
        guard let best, distance(best) < 30 else { return nil }
        return best
    }

    /// Set when Lemma handled a mouse down itself, so the matching up never reaches PDFKit.
    private var ownsClick = false

    override func mouseUp(with event: NSEvent) {
        if ownsClick { ownsClick = false; return }
        super.mouseUp(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if ownsClick { return }
        super.mouseDragged(with: event)
    }

    /// A click on a note's icon: every click opens or closes the card, however fast they come
    /// (double-clicking the card itself edits it). Clicking the icon of the note being written
    /// finishes it and leaves it open.
    private func clickIcon(of a: PDFAnnotation) {
        ownsClick = true
        let wasEditing = cards.editing === a
        noteDelegate?.readerWillHandleClick(self)
        // Finishing the edit may have taken an empty note away.
        guard a.page != nil else { select(nil); return }
        select(a)
        if wasEditing {
            if noteDelegate?.reader(self, isOpen: a) == false { noteDelegate?.reader(self, toggle: a) }
        } else {
            noteDelegate?.reader(self, toggle: a)
        }
    }

    static let traceClicks = ProcessInfo.processInfo.environment["LEMMA_TRACE_CLICKS"] != nil

    override func mouseDown(with event: NSEvent) {
        if ReaderView.traceClicks {
            let iv = noteIconView(at: event.locationInWindow)
            Swift.print(String(format: "%.3f ", CACurrentMediaTime()) + "mouseDown count \(event.clickCount) icon view \(iv != nil) note \(iv.flatMap { comment(forIcon: $0) }?.type ?? "-")")
        }
        ownsClick = false
        linkPreview.close()
        // Resolve the target before anything (finishing an edit re-adds the note and its icon view).
        let hit = locate(event.locationInWindow)
        // An open card on top wins over an icon hidden under it.
        let onCard = hit.map { cards.card(at: $0.1, on: $0.0) != nil } ?? false
        if !isPlacingNote, !notesHidden, !onCard {
            if let icon = noteIconView(at: event.locationInWindow) {
                if let a = comment(forIcon: icon) {
                    window?.makeFirstResponder(self)
                    clickIcon(of: a); return
                }
                // PDFKit also shows its icon on a highlight with an empty note of its own (its popup,
                // from another app): the click writes the note in Lemma, never PDFKit's yellow popup.
                if let m = comment(forIcon: icon, where: { Comments.markupTypes.contains($0.type ?? "") }) {
                    window?.makeFirstResponder(self)
                    ownsClick = true
                    noteDelegate?.reader(self, edit: m); return
                }
            }
            if let (page, pp) = hit, let a = commentIcon(at: pp, on: page) {
                window?.makeFirstResponder(self)
                clickIcon(of: a); return
            }
        }
        let finishing = cards.editing
        noteDelegate?.readerWillHandleClick(self)
        window?.makeFirstResponder(self)

        if isPlacingNote {
            isPlacingNote = false
            if let (page, pp) = hit { noteDelegate?.reader(self, placeCommentAt: pp, on: page) }
            return
        }
        guard let (page, pp) = hit, !notesHidden else {
            select(nil); super.mouseDown(with: event)
            if !notesHidden { clickedPaper(keeping: finishing) }
            return
        }

        // An open card: select, drag to move, double-click to edit.
        if let a = cards.card(at: pp, on: page) {
            ownsClick = true
            select(a)
            if event.clickCount >= 2 { noteDelegate?.reader(self, edit: a); return }
            trackCardDrag(of: a, on: page, from: pp)
            return
        }
        // ⌘-click on a reference in a book without links ("(II, 5.3)", "Theorem 3.1"): go there.
        if event.modifierFlags.contains(.command), event.clickCount == 1, let (tok, _) = refTarget(at: pp, on: page),
           let t = tok.target {
            select(nil)
            hideRefUnderline()
            noteDelegate?.readerWillFollowLink(self)
            jump(to: t)
            return
        }
        // A link (even inside a commented passage) is followed, not taken as a click on the note.
        if let link = page.annotation(at: pp), link.type == "Link" {
            select(nil)
            if ReaderView.internalDestination(of: link) != nil { noteDelegate?.readerWillFollowLink(self) }
            super.mouseDown(with: event)
            return
        }
        // The paper, a commented passage included: only a note's icon opens it.
        select(nil)
        super.mouseDown(with: event)
        clickedPaper(keeping: finishing)
    }

    /// After PDFKit has had the click (it returns once the button is up): a plain click, one that
    /// selected nothing, folds the open notes.
    private func clickedPaper(keeping: PDFAnnotation?) {
        let selected = (currentSelection?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if ReaderView.traceClicks { Swift.print("clicked paper; selection \"\(selected.prefix(20))\"") }
        guard selected.isEmpty else { return }
        noteDelegate?.readerClickedPaper(self, keeping: keeping?.page != nil ? keeping : nil)
    }

    private func trackCardDrag(of a: PDFAnnotation, on page: PDFPage, from start: CGPoint) {
        let original = Comments.cardTopLeft(a)
        let origin = cards.placement(a, page).topLeft
        var size = cards.cardRect(for: a, page: page).size
        let box = page.bounds(for: displayBox)
        var moved = false
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { break }
            let p = convert(convert(e.locationInWindow, from: nil), to: page)
            let dx = p.x - start.x, dy = p.y - start.y
            if !moved && hypot(dx, dy) < 3 { continue }
            if !moved { NSCursor.closedHand.push(); moved = true }
            // Anywhere on the page, but not off it.
            let x = max(box.minX + 2, min(origin.x + dx, box.maxX - size.width - 2))
            let y = min(box.maxY - 2, max(origin.y + dy, box.minY + size.height + 2))
            Comments.setCardTopLeft(CGPoint(x: x, y: y), of: a)
            cards.placementsChanged()
            cards.sync()
            // A moved card may take a different width (and so height); clamp with its new size.
            size = cards.cardRect(for: a, page: page).size
            autoscroll(with: e)
        }
        if moved {
            NSCursor.pop()
            noteDelegate?.reader(self, movedCardOf: a, from: original)
        }
    }

    /// PDFKit shows a pointing hand over images. A scanned page is one image, with its OCR text
    /// only where the words are, so the hand would show almost everywhere on it, between words
    /// and in the margins, though nothing there can be clicked. Images get the cursor of what
    /// else is under the pointer: an I-beam on text, a hand on a link, otherwise an arrow.
    override func setCursorFor(_ area: PDFAreaOfInterest) {
        guard !pointerIsElsewhere else { return }
        super.setCursorFor(area.subtracting(.imageArea))
    }

    /// Something else is under the pointer though it is within the reader's bounds: the sidebar's
    /// divider (the strip that can be dragged reaches over the page), the toolbar, the note editor.
    private var pointerIsElsewhere: Bool {
        guard let window, let frame = window.contentView?.superview else { return false }
        return pointerIsElsewhere(at: window.mouseLocationOutsideOfEventStream, in: frame)
    }

    private func pointerIsElsewhere(at p: NSPoint, in frame: NSView) -> Bool {
        guard let hit = frame.hitTest(p) else { return false }
        return !hit.isDescendant(of: self)
    }

    override func mouseMoved(with event: NSEvent) {
        // The cursor there is not PDFKit's to set: the divider's would flash and be gone.
        if let frame = window?.contentView?.superview, pointerIsElsewhere(at: event.locationInWindow, in: frame) {
            linkPreview.leave()
            hideRefUnderline()
            return
        }
        super.mouseMoved(with: event)
        if isPlacingNote { NSCursor.crosshair.set(); return }
        guard let (page, pp) = locate(event.locationInWindow) else { linkPreview.leave(); hideRefUnderline(); return }
        if updateRefHover(event.locationInWindow, command: event.modifierFlags.contains(.command)) { return }
        if commentIcon(at: pp, on: page) != nil { NSCursor.pointingHand.set() }
        if cards.card(at: pp, on: page) == nil, let link = page.annotation(at: pp), link.type == "Link",
           let dest = ReaderView.internalDestination(of: link) {
            linkPreview.hover(link: link, on: page, destination: dest, in: self)
        } else {
            linkPreview.leave()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        linkPreview.leave()
        hideRefUnderline()
    }

    /// Pressing or letting go of ⌘ over a reference shows or hides it as a link.
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard let window else { return }
        let p = window.mouseLocationOutsideOfEventStream
        guard bounds.contains(convert(p, from: nil)) else { return }
        if !updateRefHover(p, command: event.modifierFlags.contains(.command)) { linkPreview.leave() }
    }

    override func scrollWheel(with event: NSEvent) {
        hideRefUnderline()
        linkPreview.close()
        super.scrollWheel(with: event)
    }

    static func internalDestination(of link: PDFAnnotation) -> PDFDestination? {
        if let d = link.destination, d.page != nil { return d }
        if let a = link.action as? PDFActionGoTo, a.destination.page != nil { return a.destination }
        return nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        linkPreview.close()
        noteDelegate?.readerWillHandleClick(self)
        let hit = locate(event.locationInWindow)
        var comment: PDFAnnotation?
        if let (page, pp) = hit {
            comment = cards.card(at: pp, on: page) ?? commentIcon(at: pp, on: page) ?? commentedPassage(at: pp, on: page)
        }
        if let comment { select(comment) }
        let base = comment == nil ? (super.menu(for: event) ?? NSMenu()) : NSMenu()
        // On a highlight PDFKit offers its own note and colours: its note is a yellow popup Lemma
        // neither shows nor typesets. Lemma's own items take their place.
        if PDFContextMenu.stripAnnotationItems(from: base) { PDFContextMenu.tidySeparators(base) }
        let items = noteDelegate?.readerContextMenu(self, for: comment, at: hit?.1 ?? .zero, on: hit?.0) ?? []
        if !items.isEmpty {
            if !base.items.isEmpty { base.insertItem(.separator(), at: 0) }
            for item in items.reversed() { base.insertItem(item, at: 0) }
        }
        return base
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Esc closes the selected note's card, then lets go of the note
            if isPlacingNote { isPlacingNote = false; return }
            if let a = selectedComment {
                if cards.isOpen(a) { noteDelegate?.reader(self, toggle: a) } else { select(nil) }
                return
            }
        case 51, 117: // Delete, Forward Delete
            if let a = selectedComment { select(nil); noteDelegate?.reader(self, delete: a); return }
        case 36, 76: // Return, Enter
            if let a = selectedComment { noteDelegate?.reader(self, edit: a); return }
        case 49: // Space opens or closes the selected note
            if let a = selectedComment { noteDelegate?.reader(self, toggle: a); return }
        default: break
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if isPlacingNote { isPlacingNote = false; return }
        if selectedComment != nil { select(nil); return }
        // Nothing of ours to cancel: let the window controller end a search.
        nextResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: sender)
    }
}

// MARK: - Overlay host

/// Transparent, click-through layer over the reader; only its interactive
/// children (the source slip) receive events.
final class OverlayHost: NSView {
    private let edgeMask = CAGradientLayer()

    /// Height of the glass toolbar over the top of the reader (set by the reader).
    var topInset: CGFloat = 0
    private var maskedFor: (CGFloat, CGSize) = (-1, .zero)

    /// Comments pass under the glass toolbar softly, as the page does.
    func updateEdgeMask() {
        wantsLayer = true
        guard let layer, maskedFor != (topInset, bounds.size) else { return }
        maskedFor = (topInset, bounds.size)
        let inset = topInset
        guard inset > 0, bounds.height > 0 else { layer.mask = nil; return }
        edgeMask.frame = bounds
        // y-up: fully visible below the toolbar, fading out across its lower part.
        let fadeStart = (bounds.height - inset) / bounds.height
        let fadeEnd = min(1, (bounds.height - inset * 0.35) / bounds.height)
        edgeMask.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.black.withAlphaComponent(0).cgColor]
        edgeMask.locations = [0, NSNumber(value: Double(fadeStart)), NSNumber(value: Double(fadeEnd))]
        edgeMask.startPoint = CGPoint(x: 0.5, y: 0)
        edgeMask.endPoint = CGPoint(x: 0.5, y: 1)
        layer.mask = edgeMask
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if ProcessInfo.processInfo.environment["LEMMA_DEBUG_OVERLAY"] != nil {
            wantsLayer = true
            layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.15).cgColor
        }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

// MARK: - Glass hint

/// A small floating glass capsule with a line of guidance.
final class GlassHint: NSGlassEffectView {
    init(text: String) {
        super.init(frame: .zero)
        cornerRadius = 16   // a capsule: the hint is about 32 pt tall
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        let holder = NSView()
        label.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 15),
            label.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -15),
            label.topAnchor.constraint(equalTo: holder.topAnchor, constant: 7),
            label.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -7),
        ])
        contentView = holder
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(in view: NSView) {
        if superview !== view {
            removeFromSuperview()
            translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(self)
            NSLayoutConstraint.activate([
                centerXAnchor.constraint(equalTo: view.centerXAnchor),
                topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            ])
        }
        isHidden = false
        Fade.in(self, duration: 0.18, rise: 4)
    }

    func hide() {
        Fade.out(self, duration: 0.15, remove: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            if self?.alphaValue == 0 { self?.isHidden = true }
        }
    }
}

// MARK: - Link preview

/// Hovering a reference (“Theorem 2.1”, “(3.4)”, “[12]”) shows the place it
/// points to, so you don't lose your spot to look something up.
final class LinkPreviewController: NSObject, NSPopoverDelegate {
    private var popover: NSPopover?
    private var currentKey: AnyHashable?
    private var pending: DispatchWorkItem?

    func hover(link: PDFAnnotation, on page: PDFPage, destination: PDFDestination, in view: PDFView) {
        hover(key: ObjectIdentifier(link), anchor: link.bounds, on: page, destination: destination, in: view)
    }

    /// A preview of `destination`, shown beside `anchor` (page space) after a short rest.
    func hover(key: AnyHashable, anchor: CGRect, on page: PDFPage, destination: PDFDestination,
               caption: String? = nil, in view: PDFView) {
        if currentKey == key { return }
        close()
        currentKey = key
        let work = DispatchWorkItem { [weak self, weak view] in
            guard let self, let view, self.currentKey == key else { return }
            self.show(anchor: anchor, on: page, destination: destination, caption: caption, in: view)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func leave() {
        guard currentKey != nil else { return }
        close()
    }

    func close() {
        pending?.cancel(); pending = nil
        currentKey = nil
        popover?.close()
        popover = nil
    }

    private func show(anchor: CGRect, on page: PDFPage, destination: PDFDestination, caption text: String?, in view: PDFView) {
        guard let target = destination.page, let image = LinkPreviewController.render(destination, on: target) else { return }
        let vc = NSViewController()
        let iv = NSImageView(image: image)
        iv.imageScaling = .scaleNone
        iv.wantsLayer = true
        iv.layer?.cornerRadius = 6
        iv.layer?.masksToBounds = true
        let caption = NSTextField(labelWithString: text ?? LinkPreviewController.caption(for: target))
        caption.font = .systemFont(ofSize: 10.5, weight: .medium)
        caption.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [iv, caption])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 8, right: 10)
        vc.view = stack
        let pop = NSPopover()
        pop.behavior = .applicationDefined
        pop.animates = true
        pop.contentViewController = vc
        pop.delegate = self
        popover = pop
        let rect = view.convert(anchor, from: page)
        pop.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    private static func caption(for page: PDFPage) -> String {
        let idx = (page.document?.index(for: page) ?? 0) + 1
        if let l = page.label, !l.isEmpty, l != "\(idx)" { return "Page \(l)  ·  click to go, ⌘[ to come back" }
        return "Page \(idx)  ·  click to go, ⌘[ to come back"
    }

    /// Renders a band of the target page starting just above the destination.
    /// `fromText`: never start above the page's first line, so a place at the top of a page
    /// shows its text, not the empty margin.
    static func render(_ dest: PDFDestination, on page: PDFPage, fromText: Bool = false) -> NSImage? {
        let box = page.bounds(for: .cropBox)
        let text = (page.string?.isEmpty == false) ? contentBounds(page) : nil
        let textBox = text ?? box
        var top = dest.point.y.isFinite && dest.point.y < 10_000 ? min(dest.point.y + 14, box.maxY) : box.maxY
        if fromText, let text { top = min(top, text.maxY + 8) }
        let height: CGFloat = 150
        let region = CGRect(x: textBox.minX - 6, y: max(box.minY, top - height), width: textBox.width + 12, height: height)
        let width: CGFloat = 460
        let scale = width / region.width
        let size = NSSize(width: width, height: region.height * scale)
        return NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -region.minX, y: -region.minY)
            page.draw(with: .cropBox, to: ctx)
            return true
        }
    }

    /// The horizontal extent of the page's text, so previews skip the margins.
    private static func contentBounds(_ page: PDFPage) -> CGRect? {
        guard let sel = page.selection(for: page.bounds(for: .cropBox)) else { return nil }
        let b = sel.bounds(for: page)
        return b.width > 50 ? b : nil
    }
}

/// The underline under a reference while ⌘ is held over it.
final class RefUnderlineView: NSView {
    var lines: [CGRect] = [] { didSet { needsDisplay = true } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlAccentColor.setFill()
        for l in lines { NSRect(x: l.minX, y: l.minY - (isFlipped ? 1 : 0), width: l.width, height: 1).fill() }
    }
}

/// PDFKit's context menu, minus what it offers for an annotation under the pointer.
enum PDFContextMenu {
    /// Removes PDFKit's items that act on an annotation (its "Add Note", "Remove Highlight" and
    /// style picker). Returns whether any went.
    @discardableResult
    static func stripAnnotationItems(from menu: NSMenu) -> Bool {
        let tied = menu.items.filter { isAnnotationItem($0) }
        guard !tied.isEmpty else { return false }
        for it in menu.items where tied.contains(it) || isStylePicker(it) { menu.removeItem(it) }
        return true
    }

    static func isAnnotationItem(_ it: NSMenuItem) -> Bool {
        if it.representedObject is PDFAnnotation { return true }
        let sel = it.action.map(NSStringFromSelector) ?? ""
        return sel == "_addNote:" || sel == "_removeMarkup:"
    }

    static func isStylePicker(_ it: NSMenuItem) -> Bool {
        guard let v = it.view else { return false }
        return NSStringFromClass(type(of: v)).contains("MarkupStylePicker")
    }

    /// No separator at either end, and none twice in a row.
    static func tidySeparators(_ menu: NSMenu) {
        var last = true
        for it in menu.items {
            if it.isSeparatorItem { if last { menu.removeItem(it) } else { last = true } } else { last = false }
        }
        while let it = menu.items.last, it.isSeparatorItem { menu.removeItem(it) }
    }
}
