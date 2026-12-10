import AppKit
import PDFKit
import QuartzCore

protocol ReaderViewDelegate: AnyObject {
    func reader(_ view: ReaderView, placeNoteAt point: CGPoint, on page: PDFPage)
    func reader(_ view: ReaderView, edit note: MathNote)
    func reader(_ view: ReaderView, delete note: MathNote)
    func reader(_ view: ReaderView, toggleFold note: MathNote)
    func reader(_ view: ReaderView, moved note: MathNote, from oldTopLeft: CGPoint)
    func reader(_ view: ReaderView, selectionChanged note: MathNote?)
    func reader(_ view: ReaderView, hover note: MathNote?)
    /// Hovering (or clicking) a note written in another app: show its text typeset.
    func reader(_ view: ReaderView, hoverForeign annotation: PDFAnnotation?, on page: PDFPage?, pinned: Bool)
    /// A click landed on the page; finish any comment being written.
    func readerWillHandleClick(_ view: ReaderView)
    func readerDidScroll(_ view: ReaderView)
    /// About to follow an internal link (so Back becomes meaningful).
    func readerWillFollowLink(_ view: ReaderView)
    func readerContextMenu(_ view: ReaderView, for note: MathNote?, at point: CGPoint, on page: PDFPage?) -> [NSMenuItem]
}

/// PDFView plus direct manipulation of comments: click to select, drag to
/// move, double-click to edit, Delete to remove, Space to fold, and a
/// placement mode. Hovering an internal link previews where it goes.
final class ReaderView: PDFView {
    weak var noteDelegate: ReaderViewDelegate?

    private(set) var selectedNote: MathNote? {
        didSet {
            guard oldValue !== selectedNote else { return }
            oldValue?.isSelectedInView = false
            selectedNote?.isSelectedInView = true
            refresh(oldValue)
            refresh(selectedNote)
            noteDelegate?.reader(self, selectionChanged: selectedNote)
        }
    }

    var isPlacingNote = false {
        didSet {
            if isPlacingNote { placementHint.show(in: overlayParent) } else { placementHint.hide() }
            window?.invalidateCursorRects(for: self)
            if isPlacingNote { NSCursor.crosshair.set() } else { NSCursor.arrow.set() }
        }
    }

    var notesHidden = false

    /// Floating views (the editing card and slip, peeks, hints) live in a
    /// transparent sibling above the reader: PDFKit draws its page layers over
    /// anything placed inside the PDFView itself. Same frame as the reader.
    weak var overlayHost: NSView?
    var overlayParent: NSView { overlayHost ?? self }
    /// Where page-attached comment views live: PDFKit's scrolling document view.
    var pageLayer: NSView { documentView ?? overlayParent }
    /// Crisp, immediate on-screen drawing of every comment.
    private(set) lazy var notesLayer = NoteOverlays(reader: self)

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

    func updateOverlayEdge() {
        guard let host = overlayHost as? OverlayHost else { return }
        host.topInset = bounds.height - clearRect.height
        host.updateEdgeMask()
    }

    override func annotationsChanged(on page: PDFPage) {
        super.annotationsChanged(on: page)
        notesLayer.sync()
    }

    private let placementHint = GlassHint(text: "Click where the comment should go · Esc to cancel")
    private let linkPreview = LinkPreviewController()
    private var hoveredNote: MathNote?
    private weak var hoveredForeign: PDFAnnotation?

    /// A comment from another app (sticky note, commented highlight…) under the pointer.
    func foreignComment(at windowPoint: NSPoint) -> (PDFAnnotation, PDFPage)? {
        let p = convert(windowPoint, from: nil)
        guard !notesHidden, let page = page(for: p, nearest: false) else { return nil }
        let pp = convert(p, to: page)
        guard let a = page.annotations.reversed().first(where: {
            NoteItem.isForeignComment($0) && $0.bounds.insetBy(dx: -2, dy: -2).contains(pp)
        }) else { return nil }
        return (a, page)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(noteNeedsDisplay(_:)),
                                               name: .lemmaNoteNeedsDisplay, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pageNeedsRedraw(_:)),
                                               name: .lemmaPageNeedsRedraw, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// A comment changed: only Lemma's overlay draws comments, so PDFKit needn't redraw the page.
    @objc private func noteNeedsDisplay(_ n: Notification) {
        guard let page = n.object as? PDFPage, page.document === document else { return }
        notesLayer.sync()
    }

    @objc private func pageNeedsRedraw(_ n: Notification) {
        guard let page = n.object as? PDFPage, page.document === document else { return }
        super.annotationsChanged(on: page)
    }

    func refresh(_ note: MathNote?) {
        guard note != nil else { return }
        notesLayer.sync()
    }

    func select(_ note: MathNote?) { selectedNote = note }

    // MARK: Hit testing

    func note(at windowPoint: NSPoint) -> (MathNote?, PDFPage?, CGPoint) {
        let p = convert(windowPoint, from: nil)
        guard let page = page(for: p, nearest: false) else { return (nil, nil, .zero) }
        let pp = convert(p, to: page)
        if notesHidden { return (nil, page, pp) }
        let hit = page.annotations.reversed().first {
            guard let n = $0 as? MathNote, !n.isCoveredByOverlay else { return false }
            // Folded ribbons are slim; give them a generous target.
            return (n.isFolded ? n.bounds.insetBy(dx: -7, dy: -5) : n.bounds.insetBy(dx: -2, dy: -2)).contains(pp)
        } as? MathNote
        return (hit, page, pp)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        linkPreview.close()
        noteDelegate?.readerWillHandleClick(self)
        window?.makeFirstResponder(self)
        let (hit, page, pp) = note(at: event.locationInWindow)

        if isPlacingNote {
            isPlacingNote = false
            if let page { noteDelegate?.reader(self, placeNoteAt: pp, on: page) }
            return
        }

        guard let note = hit, let page else {
            selectedNote = nil
            if let (a, fp) = foreignComment(at: event.locationInWindow), a.type == "Text" {
                noteDelegate?.reader(self, hoverForeign: a, on: fp, pinned: true)
                return
            }
            if let page, let link = page.annotation(at: pp), link.type == "Link", ReaderView.internalDestination(of: link) != nil {
                noteDelegate?.readerWillFollowLink(self)
            }
            super.mouseDown(with: event)
            return
        }

        clearSelection()
        selectedNote = note
        if event.clickCount >= 2 {
            noteDelegate?.reader(self, edit: note)
            return
        }
        let moved = trackDrag(of: note, on: page, from: pp, event: event)
        // A plain click on a folded mark opens it.
        if !moved && note.isFolded { noteDelegate?.reader(self, toggleFold: note) }
    }

    @discardableResult
    private func trackDrag(of note: MathNote, on page: PDFPage, from start: CGPoint, event: NSEvent) -> Bool {
        let original = note.topLeft
        var moved = false
        let pageBox = page.bounds(for: displayBox)
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { break }
            let p = convert(convert(e.locationInWindow, from: nil), to: page)
            var dx = p.x - start.x, dy = p.y - start.y
            if !moved && hypot(dx, dy) < 2 { continue }
            if !moved && hypot(dx, dy) < 3 { continue }
            if !moved { NSCursor.closedHand.push(); moved = true; noteDelegate?.reader(self, hover: nil) }
            // Keep the whole card on the page: anything outside it is invisible in every reader.
            let w = note.bounds.width, h = note.bounds.height
            let x = max(pageBox.minX + 2, min(original.x + dx, pageBox.maxX - w - 2))
            let y = min(pageBox.maxY - 2, max(original.y + dy, pageBox.minY + h + 2))
            dx = x - original.x; dy = y - original.y
            note.topLeft = CGPoint(x: original.x + dx, y: original.y + dy)
            annotationsChanged(on: page)
            autoscroll(with: e)
        }
        if moved {
            NSCursor.pop()
            noteDelegate?.reader(self, moved: note, from: original)
        }
        return moved
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if isPlacingNote { NSCursor.crosshair.set(); return }
        let (hit, page, pp) = note(at: event.locationInWindow)
        if hit?.isFolded == true { NSCursor.pointingHand.set() }
        if hit !== hoveredNote {
            hoveredNote = hit
            noteDelegate?.reader(self, hover: hit?.isFolded == true ? hit : nil)
        }
        let foreign = hit == nil ? foreignComment(at: event.locationInWindow) : nil
        if foreign?.0 !== hoveredForeign {
            hoveredForeign = foreign?.0
            noteDelegate?.reader(self, hoverForeign: foreign?.0, on: foreign?.1, pinned: false)
        }
        // Internal links: preview the target in place.
        if hit == nil, let page, let link = page.annotation(at: pp), link.type == "Link",
           let dest = ReaderView.internalDestination(of: link) {
            linkPreview.hover(link: link, on: page, destination: dest, in: self)
        } else {
            linkPreview.leave()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        linkPreview.leave()
        if hoveredNote != nil { hoveredNote = nil; noteDelegate?.reader(self, hover: nil) }
        if hoveredForeign != nil { hoveredForeign = nil; noteDelegate?.reader(self, hoverForeign: nil, on: nil, pinned: false) }
    }

    override func scrollWheel(with event: NSEvent) {
        linkPreview.close()
        if hoveredNote != nil { hoveredNote = nil; noteDelegate?.reader(self, hover: nil) }
        hoveredForeign = nil
        noteDelegate?.readerDidScroll(self)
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
        let (hit, page, pp) = note(at: event.locationInWindow)
        if let hit { selectedNote = hit }
        let base = hit == nil ? (super.menu(for: event) ?? NSMenu()) : NSMenu()
        let items = noteDelegate?.readerContextMenu(self, for: hit, at: pp, on: page) ?? []
        if !items.isEmpty {
            if !base.items.isEmpty { base.insertItem(.separator(), at: 0) }
            for item in items.reversed() { base.insertItem(item, at: 0) }
        }
        return base
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Esc
            if isPlacingNote { isPlacingNote = false; return }
            if selectedNote != nil { selectedNote = nil; return }
        case 51, 117: // Delete, Forward Delete
            if let n = selectedNote { selectedNote = nil; noteDelegate?.reader(self, delete: n); return }
        case 36, 76: // Return, Enter
            if let n = selectedNote { noteDelegate?.reader(self, edit: n); return }
        case 49: // Space folds or unfolds the selected comment
            if let n = selectedNote { noteDelegate?.reader(self, toggleFold: n); return }
        default: break
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if isPlacingNote { isPlacingNote = false } else { selectedNote = nil }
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
    private weak var currentLink: PDFAnnotation?
    private var pending: DispatchWorkItem?

    func hover(link: PDFAnnotation, on page: PDFPage, destination: PDFDestination, in view: PDFView) {
        if currentLink === link { return }
        close()
        currentLink = link
        let work = DispatchWorkItem { [weak self, weak view] in
            guard let self, let view, self.currentLink === link else { return }
            self.show(link: link, on: page, destination: destination, in: view)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func leave() {
        guard currentLink != nil else { return }
        close()
    }

    func close() {
        pending?.cancel(); pending = nil
        currentLink = nil
        popover?.close()
        popover = nil
    }

    private func show(link: PDFAnnotation, on page: PDFPage, destination: PDFDestination, in view: PDFView) {
        guard let target = destination.page, let image = LinkPreviewController.render(destination, on: target) else { return }
        let vc = NSViewController()
        let iv = NSImageView(image: image)
        iv.imageScaling = .scaleNone
        iv.wantsLayer = true
        iv.layer?.cornerRadius = 6
        iv.layer?.masksToBounds = true
        let caption = NSTextField(labelWithString: LinkPreviewController.caption(for: target))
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
        let rect = view.convert(link.bounds, from: page)
        pop.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    private static func caption(for page: PDFPage) -> String {
        let idx = (page.document?.index(for: page) ?? 0) + 1
        if let l = page.label, !l.isEmpty, l != "\(idx)" { return "Page \(l)  ·  click to go, ⌘[ to come back" }
        return "Page \(idx)  ·  click to go, ⌘[ to come back"
    }

    /// Renders a band of the target page starting just above the destination.
    static func render(_ dest: PDFDestination, on page: PDFPage) -> NSImage? {
        let box = page.bounds(for: .cropBox)
        let textBox = (page.string?.isEmpty == false) ? contentBounds(page) ?? box : box
        let top = dest.point.y.isFinite && dest.point.y < 10_000 ? min(dest.point.y + 14, box.maxY) : box.maxY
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
            // Comments are drawn by Lemma, not PDFKit; add them to the preview too.
            for case let n as MathNote in page.annotations where n.bounds.intersects(region) {
                if n.isFolded {
                    MathNote.drawMark(color: n.noteColor, in: ctx, rect: n.bounds, selected: false, fontSize: n.fontSize)
                } else {
                    MathNote.drawCard(layout: n.noteLayout, color: n.noteColor, in: ctx, rect: n.bounds, selected: false, fontSize: n.fontSize)
                }
            }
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
