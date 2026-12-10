import AppKit
import PDFKit
import QuartzCore

/// Comments on screen are drawn by Lemma, not PDFKit: PDFKit repaints
/// annotations late (the card vanishes for a moment after each change) and
/// from a low-resolution cache (it looks blurry when zoomed). Each comment on
/// a visible page gets a vector view in the reader's overlay layer, kept in
/// step with scrolling and zoom. PDFKit still draws the same card when the
/// document is written, which is what other readers see.
final class NoteOverlays {
    private weak var reader: ReaderView?
    private var views: [ObjectIdentifier: NoteView] = [:]
    private var observers: [NSObjectProtocol] = []
    private var scheduled = false

    init(reader: ReaderView) {
        self.reader = reader
    }

    /// Watches scrolling and zooming once the reader has its scroll view.
    func attach() {
        guard observers.isEmpty, let reader else { return }
        let nc = NotificationCenter.default
        let sync: (Notification) -> Void = { [weak self] _ in self?.sync() }
        if let clip = reader.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            observers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main, using: sync))
        }
        reader.postsFrameChangedNotifications = true
        observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: reader, queue: .main, using: sync))
        for name in [Notification.Name.PDFViewScaleChanged, .PDFViewDisplayModeChanged, .PDFViewDocumentChanged,
                     .PDFViewDisplayBoxChanged, .PDFViewPageChanged] {
            observers.append(nc.addObserver(forName: name, object: reader, queue: .main, using: sync))
        }
    }

    /// Coalesced update for bursts of changes.
    func setNeedsSync() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.scheduled = false
            self?.sync()
        }
    }

    func reset() {
        views.values.forEach { $0.removeFromSuperview() }
        views = [:]
        sync()
    }

    /// Creates, places and removes note views for the pages on screen.
    func sync(animated: Bool = false) {
        guard let reader, let doc = reader.document else { return }
        let host = reader.overlayParent
        var seen = Set<ObjectIdentifier>()
        let visible = reader.bounds.insetBy(dx: -40, dy: -40)
        var previous: NoteView?
        if !reader.notesHidden {
            for page in reader.visiblePages {
                guard doc.index(for: page) != NSNotFound else { continue }
                // The exact page-to-view mapping (zoom, scroll and any /Rotate), from three points.
                let o = reader.convert(CGPoint.zero, from: page)
                let ex = reader.convert(CGPoint(x: 1, y: 0), from: page)
                let ey = reader.convert(CGPoint(x: 0, y: 1), from: page)
                let map = CGAffineTransform(a: ex.x - o.x, b: ex.y - o.y, c: ey.x - o.x, d: ey.y - o.y, tx: o.x, ty: o.y)
                for case let note as MathNote in page.annotations {
                    let room = NoteView.ringRoom
                    let rect = note.bounds.insetBy(dx: -room, dy: -room).applying(map).integral
                    guard rect.intersects(visible) else { continue }
                    let id = ObjectIdentifier(note)
                    seen.insert(id)
                    let view: NoteView
                    if let v = views[id] { view = v } else {
                        view = NoteView(note: note)
                        views[id] = view
                    }
                    // Stack in annotation order (later on top, as clicks resolve), below any
                    // editing card, slip or peek.
                    if view.superview !== host {
                        if let previous { host.addSubview(view, positioned: .above, relativeTo: previous) }
                        else { host.addSubview(view, positioned: .below, relativeTo: host.subviews.first) }
                    } else if let previous, let i = host.subviews.firstIndex(of: view),
                              let j = host.subviews.firstIndex(of: previous), i < j {
                        host.addSubview(view, positioned: .above, relativeTo: previous)
                    }
                    view.update(frame: rect, map: map, animated: animated)
                    previous = view
                }
            }
        }
        for (id, v) in views where !seen.contains(id) {
            v.removeFromSuperview()
            views[id] = nil
        }
    }

    /// The live view for a note, if it is on screen.
    func view(for note: MathNote) -> NoteView? { views[ObjectIdentifier(note)] }
}

/// One comment, drawn crisply at the current zoom (and page rotation).
final class NoteView: NSView {
    let note: MathNote
    private var map: CGAffineTransform = .identity
    private var drawn: (folded: Bool, selected: Bool, color: NoteColor, layout: ObjectIdentifier, ordinal: Int)?
    /// Room around the card, in page points, for the selection ring.
    static let ringRoom: CGFloat = 3

    init(note: MathNote) {
        self.note = note
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .topLeft
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }

    func update(frame target: CGRect, map: CGAffineTransform, animated: Bool) {
        let state = (folded: note.isFolded, selected: note.isSelectedInView, color: note.noteColor,
                     layout: ObjectIdentifier(note.noteLayout), ordinal: note.ordinal)
        let foldChanged = drawn.map { $0.folded != state.folded } ?? false
        let contentChanged = drawn.map {
            $0.folded != state.folded || $0.selected != state.selected || $0.color != state.color
                || $0.layout != state.layout || $0.ordinal != state.ordinal
        } ?? true
        isHidden = note.isCoveredByOverlay
        let old = frame
        if target != old { frame = target }
        // Redraw when the scale or rotation changes, not when the page merely scrolls.
        if map.a != self.map.a || map.b != self.map.b || map.c != self.map.c || map.d != self.map.d { needsDisplay = true }
        self.map = map
        if contentChanged {
            drawn = state
            if foldChanged, let layer {
                // Folding and unfolding morph rather than jump.
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0.35
                fade.toValue = 1
                fade.duration = 0.2
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(fade, forKey: "foldFade")
                Glide.from(old, to: target, layer: layer, duration: 0.2)
            }
            needsDisplay = true
        } else if animated {
            Glide.from(old, to: target, layer: layer)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        // Page coordinates → this view: the page mapping, shifted to the view's origin.
        ctx.concatenate(map.concatenating(CGAffineTransform(translationX: -frame.minX, y: -frame.minY)))
        let rect = note.bounds
        if note.isFolded {
            MathNote.drawMark(ordinal: note.ordinal, color: note.noteColor, in: ctx, rect: rect,
                              selected: note.isSelectedInView, fontSize: note.fontSize)
        } else {
            MathNote.drawCard(layout: note.noteLayout, color: note.noteColor, in: ctx, rect: rect,
                              selected: note.isSelectedInView, fontSize: note.fontSize)
        }
        ctx.restoreGState()
    }
}
