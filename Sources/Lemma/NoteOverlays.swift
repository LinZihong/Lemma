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
    private var foreignViews: [ObjectIdentifier: ForeignTextView] = [:]
    private var stickyViews: [ObjectIdentifier: StickyMarkView] = [:]
    private var linkView: PassageLinkView?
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
        foreignViews.values.forEach { $0.removeFromSuperview() }
        foreignViews = [:]
        stickyViews.values.forEach { $0.removeFromSuperview() }
        stickyViews = [:]
        sync()
    }

    /// Creates, places and removes note views for the pages on screen.
    func sync(animated: Bool = false) {
        guard let reader, let doc = reader.document else { return }
        reader.updateOverlayEdge()
        // Page-attached views live in PDFKit's own scrolling document view: they scroll with
        // the page natively and pass under the glass toolbar exactly as the paper does.
        let host = reader.pageLayer
        var seen = Set<ObjectIdentifier>()
        let visible = host.convert(reader.bounds, from: reader).insetBy(dx: -40, dy: -40)
        var previous: NoteView?
        if !reader.notesHidden {
            for page in reader.visiblePages {
                guard doc.index(for: page) != NSNotFound else { continue }
                // The exact page-to-view mapping (zoom, scroll and any /Rotate), from three points.
                func toHost(_ p: CGPoint) -> CGPoint { host.convert(reader.convert(p, from: page), from: reader) }
                let o = toHost(.zero), ex = toHost(CGPoint(x: 1, y: 0)), ey = toHost(CGPoint(x: 0, y: 1))
                let map = CGAffineTransform(a: ex.x - o.x, b: ex.y - o.y, c: ey.x - o.x, d: ey.y - o.y, tx: o.x, ty: o.y)
                // Text boxes from other apps that contain LaTeX are typeset in place.
                for a in page.annotations where a.type == "FreeText" && !(a is MathNote) && ForeignTextView.hasMath(a.contents) {
                    let rect = a.bounds.applying(map).integral
                    guard rect.intersects(visible) else { continue }
                    let id = ObjectIdentifier(a)
                    seen.insert(id)
                    let v = foreignViews[id] ?? {
                        let v = ForeignTextView(annotation: a)
                        host.addSubview(v)
                        foreignViews[id] = v
                        return v
                    }()
                    v.update(frame: rect, map: map, preamble: Settings.preamble(for: doc))
                }
                // Sticky notes from other apps: a small slip with a dashed spine, in Lemma's style.
                for a in page.annotations where a.type == "Text" && NoteItem.isForeignComment(a) {
                    let rect = a.bounds.applying(map).integral
                    guard rect.intersects(visible) else { continue }
                    let id = ObjectIdentifier(a)
                    seen.insert(id)
                    let v = stickyViews[id] ?? {
                        let v = StickyMarkView(annotation: a)
                        host.addSubview(v)
                        stickyViews[id] = v
                        return v
                    }()
                    if v.frame != rect { v.frame = rect; v.needsDisplay = true }
                }
                for case let note as MathNote in page.annotations {
                    // Screen-space room around the card for the selection ring.
                    let rect = note.bounds.applying(map).insetBy(dx: -NoteView.ringRoom, dy: -NoteView.ringRoom).integral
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
                        else { host.addSubview(view) }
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
        syncLink(map: nil)
        for (id, v) in stickyViews where !seen.contains(id) {
            v.removeFromSuperview()
            stickyViews[id] = nil
        }
        for (id, v) in foreignViews where !seen.contains(id) {
            v.removeFromSuperview()
            foreignViews[id] = nil
        }
    }

    /// While a comment is selected, outline the passage it is about, and draw a fine
    /// connector when the card has been moved away from it.
    private func syncLink(map _: CGAffineTransform?) {
        guard let reader, let note = reader.selectedNote, let link = note.linkID, let page = note.page,
              !note.isCoveredByOverlay, !reader.notesHidden else {
            linkView?.removeFromSuperview(); linkView = nil; return
        }
        let marks = page.annotations.filter { !($0 is MathNote) && ($0.value(forAnnotationKey: MathNote.linkKey) as? String) == link }
        guard !marks.isEmpty else { linkView?.removeFromSuperview(); linkView = nil; return }
        let host = reader.pageLayer
        let v = linkView ?? {
            let v = PassageLinkView()
            host.addSubview(v)
            linkView = v
            return v
        }()
        func toHost(_ r: CGRect) -> CGRect { host.convert(reader.convert(r, from: page), from: reader) }
        let passage = marks.map { toHost($0.bounds) }
        let card = toHost(note.bounds)
        let frame = passage.reduce(card) { $0.union($1) }.insetBy(dx: -6, dy: -6).integral
        v.frame = frame
        let local = Coordinates.hostToLocal(frame: frame, hostFlipped: host.isFlipped)
        v.passage = passage.map { $0.applying(local) }
        v.card = card.applying(local)
        v.needsDisplay = true
    }

    /// The live view for a note, if it is on screen.
    func view(for note: MathNote) -> NoteView? { views[ObjectIdentifier(note)] }
}

/// One comment, drawn crisply at the current zoom (and page rotation).
final class NoteView: NSView {
    let note: MathNote
    private var map: CGAffineTransform = .identity
    private var drawn: (folded: Bool, selected: Bool, color: NoteColor, layout: ObjectIdentifier)?
    /// Room around the card, in screen points, for the selection ring.
    static let ringRoom: CGFloat = 5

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
                     layout: ObjectIdentifier(note.noteLayout))
        let foldChanged = drawn.map { $0.folded != state.folded } ?? false
        let contentChanged = drawn.map {
            $0.folded != state.folded || $0.selected != state.selected || $0.color != state.color
                || $0.layout != state.layout
        } ?? true
        isHidden = note.isCoveredByOverlay
        if let layer {
            let lift: Float = note.isSelectedInView && !note.isFolded ? 0.14 : 0
            if layer.shadowOpacity != lift {
                layer.shadowColor = NSColor.black.cgColor
                layer.shadowOffset = CGSize(width: 0, height: -1)
                layer.shadowRadius = 5
                layer.shadowOpacity = lift
            }
        }
        let old = frame
        if target != old { frame = target }
        // Redraw when the scale or rotation changes, not when the page merely scrolls.
        if map.a != self.map.a || map.b != self.map.b || map.c != self.map.c || map.d != self.map.d { needsDisplay = true }
        self.map = map
        if contentChanged {
            drawn = state
            if foldChanged, let layer, !Glide.reduceMotion {
                // Folding and unfolding morph: the shape springs between card and ribbon
                // while the contents cross-fade.
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.2
                layer.add(fade, forKey: "contents")
                Glide.spring(from: old, to: target, layer: layer)
            }
            needsDisplay = true
        } else if animated {
            Glide.from(old, to: target, layer: layer)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        // Page coordinates → this view: the page mapping, then host → local.
        let toLocal = Coordinates.hostToLocal(frame: frame, hostFlipped: superview?.isFlipped ?? false)
        ctx.concatenate(map.concatenating(toLocal))
        let rect = note.bounds
        if note.isFolded {
            MathNote.drawMark(color: note.noteColor, in: ctx, rect: rect, selected: false, fontSize: note.fontSize)
        } else {
            MathNote.drawCard(layout: note.noteLayout, color: note.noteColor, in: ctx, rect: rect,
                              selected: false, fontSize: note.fontSize)
        }
        ctx.restoreGState()
        // Selection: a thin ring in the system accent colour, on screen only (never baked).
        if note.isSelectedInView {
            let r = rect.applying(map.concatenating(toLocal)).insetBy(dx: -2.5, dy: -2.5)
            let radius: CGFloat = note.isFolded ? 4 : 5
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
        }
    }
}


/// A text box written in another app (Preview, Acrobat…) whose text contains
/// LaTeX, shown typeset over PDFKit's plain rendering. The file is untouched.
final class ForeignTextView: NSView {
    let annotation: PDFAnnotation
    private var map: CGAffineTransform = .identity
    private var layout: NoteLayout?
    private var laidOut: (String, String, CGFloat)?

    static func hasMath(_ s: String?) -> Bool {
        guard let s else { return false }
        return s.contains("$") || s.contains("\\(") || s.contains("\\[") || s.contains("\\begin{")
    }

    init(annotation: PDFAnnotation) {
        self.annotation = annotation
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var fontSize: CGFloat { max(6, annotation.font?.pointSize ?? 12) }

    func update(frame target: CGRect, map: CGAffineTransform, preamble: String) {
        let text = annotation.contents ?? ""
        let width = annotation.bounds.width - 6
        if laidOut.map({ $0 != (text, preamble, width) }) ?? true {
            layout = NoteLayout(source: text, preamble: preamble, fontSize: fontSize, maxWidth: max(20, width))
            laidOut = (text, preamble, width)
            needsDisplay = true
        }
        if target != frame { frame = target }
        if map.a != self.map.a || map.b != self.map.b || map.c != self.map.c || map.d != self.map.d { needsDisplay = true }
        self.map = map
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let layout else { return }
        ctx.saveGState()
        ctx.concatenate(map.concatenating(Coordinates.hostToLocal(frame: frame, hostFlipped: superview?.isFlipped ?? false)))
        let b = annotation.bounds
        ctx.clip(to: b)
        // Cover PDFKit's plain-text rendering with the box's own background.
        let bg = (annotation.color.alphaComponent > 0.05 ? annotation.color : NSColor.white).cgColor
        ctx.setFillColor(bg)
        ctx.fill(b)
        let ink = (annotation.fontColor ?? .black).cgColor
        layout.draw(in: ctx, topLeft: CGPoint(x: b.minX + 3, y: b.maxY - 2), ink: ink)
        ctx.restoreGState()
    }
}


/// The accent outline around a selected comment's passage, and a connector to its card.
final class PassageLinkView: NSView {
    var passage: [CGRect] = []
    var card: CGRect = .zero
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let first = passage.first else { return }
        let accent = NSColor.controlAccentColor
        ctx.setStrokeColor(accent.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(1.25)
        for r in passage {
            ctx.addPath(CGPath(roundedRect: r.insetBy(dx: -1.5, dy: -1), cornerWidth: 3, cornerHeight: 3, transform: nil))
        }
        ctx.strokePath()
        // A connector only when the card is clearly away from the passage.
        let union = passage.dropFirst().reduce(first) { $0.union($1) }
        let a = CGPoint(x: min(max(card.midX, union.minX), union.maxX), y: min(max(card.midY, union.minY), union.maxY))
        let b = CGPoint(x: min(max(a.x, card.minX), card.maxX), y: min(max(a.y, card.minY), card.maxY))
        if hypot(a.x - b.x, a.y - b.y) > 28 {
            ctx.setStrokeColor(accent.withAlphaComponent(0.45).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [3, 3])
            ctx.move(to: a); ctx.addLine(to: b)
            ctx.strokePath()
        }
    }
}


/// Drawn over another app's sticky-note icon: a little ivory slip with a dashed
/// spine, matching how Lemma shows other people's notes. The file is untouched.
final class StickyMarkView: NSView {
    let annotation: PDFAnnotation
    init(annotation: PDFAnnotation) {
        self.annotation = annotation
        super.init(frame: .zero)
        wantsLayer = true
        toolTip = (annotation.userName.map { "\($0): " } ?? "") + (annotation.contents ?? "")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // Cover the original icon with the page.
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(bounds)
        let side = min(bounds.width, bounds.height)
        let slip = CGRect(x: bounds.midX - side * 0.38, y: bounds.midY - side * 0.34, width: side * 0.76, height: side * 0.68)
        let path = CGPath(roundedRect: slip, cornerWidth: side * 0.08, cornerHeight: side * 0.08, transform: nil)
        ctx.addPath(path); ctx.setFillColor(Palette.paper); ctx.fillPath()
        ctx.addPath(path); ctx.setStrokeColor(Palette.paperEdge); ctx.setLineWidth(0.75); ctx.strokePath()
        let accent = NoteColor.nearest(to: annotation.color).accent.cgColor
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(max(1.5, side * 0.09))
        ctx.setLineDash(phase: 0, lengths: [side * 0.1, side * 0.08])
        ctx.move(to: CGPoint(x: slip.minX + side * 0.06, y: slip.minY + side * 0.06))
        ctx.addLine(to: CGPoint(x: slip.minX + side * 0.06, y: slip.maxY - side * 0.06))
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setStrokeColor(Palette.faint.copy(alpha: 0.6)!)
        ctx.setLineWidth(max(0.75, side * 0.05))
        for (i, f) in [CGFloat(0.62), 0.45].enumerated() {
            let y = slip.maxY - side * (0.24 + CGFloat(i) * 0.18)
            ctx.move(to: CGPoint(x: slip.minX + side * 0.2, y: y))
            ctx.addLine(to: CGPoint(x: slip.minX + side * 0.2 + slip.width * f, y: y))
        }
        ctx.strokePath()
    }
}


enum Coordinates {
    /// From a superview's coordinates to an unflipped view's own, given the view's frame.
    static func hostToLocal(frame: CGRect, hostFlipped: Bool) -> CGAffineTransform {
        hostFlipped
            ? CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -frame.minX, ty: frame.maxY)
            : CGAffineTransform(translationX: -frame.minX, y: -frame.minY)
    }
}
