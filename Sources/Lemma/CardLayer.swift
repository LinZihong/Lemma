import AppKit
import PDFKit
import QuartzCore

/// The typeset cards of opened comments. They are drawn by Lemma on screen only,
/// inside PDFKit's scrolling document view (so they scroll with the page and pass
/// under the glass toolbar like the paper); the file holds just the standard note.
final class CommentCards {
    private weak var reader: ReaderView?
    private var cards: [ObjectIdentifier: CardView] = [:]
    private var boxes: [ObjectIdentifier: ForeignTextView] = [:]
    private var stickyIcons: [ObjectIdentifier: StickyIconView] = [:]
    private var linkView: PassageLinkView?
    private var observers: [NSObjectProtocol] = []
    private var layouts: [ObjectIdentifier: (key: String, layout: NoteLayout)] = [:]

    /// Whether a comment's card is open (view state, owned by the window controller).
    var isOpen: (PDFAnnotation) -> Bool = { _ in false }
    /// Where a card sits on its page (top-left) and how wide its column is, in page points.
    var placement: (PDFAnnotation, PDFPage) -> (topLeft: CGPoint, width: CGFloat) = { a, _ in
        (CGPoint(x: a.bounds.maxX + 8, y: a.bounds.maxY), Settings.maxWidth)
    }
    /// Notes the reader just opened: their cards grow out of the icon (once; not when they
    /// merely scroll back into view or open with the document).
    var justOpened = Set<ObjectIdentifier>()
    /// The selected comment (ring and passage outline).
    weak var selected: PDFAnnotation?
    /// The comment being edited (its card gives way to the editor).
    weak var editing: PDFAnnotation?
    /// Called after every sync, so the editor can follow its card.
    var onSync: (() -> Void)?
    /// Where cards go is cached (it is in page space, so scrolling and zooming don't change it);
    /// this drops the cache after anything that can move a card.
    var onPlacementsChanged: (() -> Void)?
    func placementsChanged() { onPlacementsChanged?() }

    init(reader: ReaderView) { self.reader = reader }

    func attach() {
        guard observers.isEmpty, let reader else { return }
        let nc = NotificationCenter.default
        let sync: (Notification) -> Void = { [weak self] _ in self?.sync() }
        reader.postsFrameChangedNotifications = true
        observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: reader, queue: .main, using: sync))
        if let clip = reader.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            observers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main, using: sync))
        }
        for name in [Notification.Name.PDFViewScaleChanged, .PDFViewDisplayModeChanged, .PDFViewDocumentChanged,
                     .PDFViewDisplayBoxChanged, .PDFViewPageChanged] {
            observers.append(nc.addObserver(forName: name, object: reader, queue: .main, using: sync))
        }
    }

    func reset() {
        cards.values.forEach { $0.removeFromSuperview() }
        boxes.values.forEach { $0.removeFromSuperview() }
        stickyIcons.values.forEach { $0.removeFromSuperview() }
        linkView?.removeFromSuperview(); linkView = nil
        cards = [:]; boxes = [:]; stickyIcons = [:]; layouts = [:]
        placementsChanged()
        sync()
    }

    // MARK: Layout

    func layout(for a: PDFAnnotation, page: PDFPage) -> NoteLayout {
        layout(for: a, page: page, width: placement(a, page).width)
    }

    /// The typeset note for a given card width (does not consult placement).
    func layout(for a: PDFAnnotation, page: PDFPage, width: CGFloat) -> NoteLayout {
        let preamble = Settings.preamble(for: page.document)
        let key = "\(Comments.source(a))\u{0}\(preamble)\u{0}\(width)\u{0}\(Settings.fontSize)\u{0}\(Settings.proseFont.rawValue)"
        if let c = layouts[ObjectIdentifier(a)], c.key == key { return c.layout }
        let l = NoteLayout(source: Comments.source(a), preamble: preamble, fontSize: Settings.fontSize,
                           maxWidth: max(40, width - 2 * CardStyle.padX))
        layouts[ObjectIdentifier(a)] = (key, l)
        return l
    }

    static func author(of a: PDFAnnotation) -> String? { Comments.isMine(a) ? nil : a.userName }

    /// The open card's rectangle in page space.
    func cardRect(for a: PDFAnnotation, page: PDFPage) -> CGRect {
        let p = placement(a, page)
        let size = CardStyle.size(for: layout(for: a, page: page), author: CommentCards.author(of: a), fontSize: Settings.fontSize)
        return CGRect(x: p.topLeft.x, y: p.topLeft.y - size.height, width: size.width, height: size.height)
    }

    /// Where PDFKit draws its note icon for a commented passage (page space): just above the
    /// top-right corner of the highlight, as in Preview. It scales with the page (about 13 pt).
    func iconRect(for a: PDFAnnotation) -> CGRect? {
        guard a.type != "Text", Comments.markupTypes.contains(a.type ?? "") else { return nil }
        let b = a.bounds
        return CGRect(x: b.maxX + 1, y: b.maxY + 1, width: 15, height: 15)
    }

    /// The topmost open card under a page point.
    func card(at point: CGPoint, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.reversed().first { a in
            Comments.hasCard(a) && isOpen(a) && a !== editing && cardRect(for: a, page: page).contains(point)
        }
    }

    /// The point an open card reaches toward its note with, when it sits right beside the icon
    /// (or, failing that, its passage).
    func tail(for a: PDFAnnotation, card: CGRect) -> CardTail? {
        var anchors: [CGRect] = []
        if a.type == "Text" { anchors = [a.bounds] } else {
            if let i = iconRect(for: a) { anchors.append(i) }
            anchors += Comments.lineRects(of: a)
        }
        return CardTail.toward(anchors, from: card)
    }

    // MARK: Sync

    func sync() {
        guard let reader, let doc = reader.document else { return }
        let host = reader.pageLayer
        var seen = Set<ObjectIdentifier>()
        var seenIcons = Set<ObjectIdentifier>()
        let visible = host.convert(reader.bounds, from: reader).insetBy(dx: -60, dy: -60)
        if !reader.notesHidden {
            for page in reader.visiblePages where doc.index(for: page) != NSNotFound {
                func toHost(_ p: CGPoint) -> CGPoint { host.convert(reader.convert(p, from: page), from: reader) }
                let o = toHost(.zero), ex = toHost(CGPoint(x: 1, y: 0)), ey = toHost(CGPoint(x: 0, y: 1))
                let map = CGAffineTransform(a: ex.x - o.x, b: ex.y - o.y, c: ey.x - o.x, d: ey.y - o.y, tx: o.x, ty: o.y)
                for a in page.annotations {
                    // Text boxes from other apps that contain LaTeX are typeset in place.
                    if a.type == "FreeText", ForeignTextView.hasMath(a.contents) {
                        let rect = a.bounds.applying(map).integral
                        guard rect.intersects(visible) else { continue }
                        let id = ObjectIdentifier(a); seen.insert(id)
                        let v = boxes[id] ?? { let v = ForeignTextView(annotation: a); host.addSubview(v); boxes[id] = v; return v }()
                        v.update(frame: rect, map: map, preamble: Settings.preamble(for: doc))
                        continue
                    }
                    guard Comments.hasCard(a) else { continue }
                    // PDFKit draws a sticky note's icon from a small bitmap (jagged, and black when the
                    // note has no colour). On screen Lemma draws it crisply on top; the file is untouched.
                    if a.type == "Text" {
                        // The bubble covers PDFKit's icon entirely; its tail hangs below.
                        let b = a.bounds.insetBy(dx: -1.5, dy: -1.5)
                        let tail = b.width * StickyIconView.tailRatio
                        let f = CGRect(x: b.minX, y: b.minY - tail, width: b.width, height: b.height + tail).applying(map).integral
                        if f.intersects(visible) {
                            let id = ObjectIdentifier(a); seenIcons.insert(id)
                            let v = stickyIcons[id] ?? { let v = StickyIconView(); host.addSubview(v); stickyIcons[id] = v; return v }()
                            if v.superview !== host { host.addSubview(v) }
                            if v.frame != f { v.frame = f }
                            v.color = Comments.color(a)
                        }
                    }
                    guard isOpen(a), a !== editing else { continue }
                    let r = cardRect(for: a, page: page)
                    let tail = self.tail(for: a, card: r)
                    let cover = tail.map { r.union(CGRect(origin: $0.tip, size: .zero)) } ?? r
                    let rect = cover.applying(map).insetBy(dx: -CardView.room, dy: -CardView.room).integral
                    guard rect.intersects(visible) else { continue }
                    let id = ObjectIdentifier(a); seen.insert(id)
                    var fresh = false
                    let v = cards[id] ?? {
                        let v = CardView(annotation: a)
                        host.addSubview(v)
                        cards[id] = v
                        fresh = true
                        return v
                    }()
                    if v.superview !== host { host.addSubview(v) }
                    v.update(frame: rect, map: map, card: r, tail: tail, layout: layout(for: a, page: page),
                             color: Comments.color(a), author: CommentCards.author(of: a), selected: a === selected)
                    // It grows out of its icon (or the passage), and folds back into it.
                    if fresh && justOpened.contains(id) { v.appear(from: (tail?.tip ?? CGPoint(x: r.minX, y: r.maxY)).applying(map)) }
                }
            }
        }
        justOpened.removeAll()
        for (id, v) in cards where !seen.contains(id) {
            cards[id] = nil
            let a = v.annotation
            // Closed (not scrolled away or turned into the editor): it folds back into its icon.
            if !reader.notesHidden, a.page != nil, a !== editing, !isOpen(a), v.window != nil { v.disappear() } else { v.removeFromSuperview() }
        }
        for (id, v) in boxes where !seen.contains(id) { v.removeFromSuperview(); boxes[id] = nil }
        for (id, v) in stickyIcons where !seenIcons.contains(id) { v.removeFromSuperview(); stickyIcons[id] = nil }
        syncLink()
        onSync?()
    }

    /// The selected comment's passage gets an accent outline, and a connector to its
    /// card when the card has been moved away from it.
    private func syncLink() {
        guard let reader, let a = selected, let page = a.page, Comments.markupTypes.contains(a.type ?? ""),
              !reader.notesHidden else {
            linkView?.removeFromSuperview(); linkView = nil; return
        }
        let host = reader.pageLayer
        func toHost(_ r: CGRect) -> CGRect { host.convert(reader.convert(r, from: page), from: reader) }
        let passage = Comments.lineRects(of: a).map(toHost)
        let card = isOpen(a) && a !== editing ? toHost(cardRect(for: a, page: page)) : nil
        let frame = passage.reduce(card ?? passage[0]) { $0.union($1) }.insetBy(dx: -6, dy: -6).integral
        let v = linkView ?? { let v = PassageLinkView(); host.addSubview(v, positioned: .below, relativeTo: nil); linkView = v; return v }()
        if v.superview !== host { host.addSubview(v, positioned: .below, relativeTo: nil) }
        v.frame = frame
        let local = Coordinates.hostToLocal(frame: frame, hostFlipped: host.isFlipped)
        v.passage = passage.map { $0.applying(local) }
        v.card = card?.applying(local)
        v.needsDisplay = true
    }
}

/// A sticky note's icon, drawn crisply at any zoom in the style of PDFKit's own note icon
/// for highlights: a rounded speech bubble with two lines.
final class StickyIconView: NSView {
    /// The tail's height, as a fraction of the bubble's width.
    static let tailRatio: CGFloat = 0.17
    var color: NoteColor = .yellow { didSet { if color != oldValue { needsDisplay = true } } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds
        let u = r.width / 20
        let tailH = r.width * StickyIconView.tailRatio
        let body = CGRect(x: r.minX, y: r.minY + tailH, width: r.width, height: r.height - tailH)
        let bubble = NSBezierPath(roundedRect: body, xRadius: 4.5 * u, yRadius: 4.5 * u)
        let tail = NSBezierPath()
        tail.move(to: CGPoint(x: body.minX + 4 * u, y: body.minY + 1))
        tail.line(to: CGPoint(x: body.minX + 3.5 * u, y: r.minY + 0.5))
        tail.line(to: CGPoint(x: body.minX + 9 * u, y: body.minY + 1))
        tail.close()
        bubble.append(tail)
        let fill = color.accent.blended(withFraction: 0.25, of: .white) ?? color.accent
        fill.setFill()
        bubble.fill()
        (color.accent.shadow(withLevel: 0.25) ?? color.accent).withAlphaComponent(0.55).setStroke()
        bubble.lineWidth = max(0.5, 0.6 * u)
        bubble.stroke()
        NSColor.white.withAlphaComponent(0.92).setFill()
        let lineH = max(1, 1.6 * u)
        for (i, w) in [CGFloat(10), 7].enumerated() {
            let y = body.midY + (i == 0 ? 1.6 * u : -2.4 * u)
            NSBezierPath(roundedRect: CGRect(x: body.minX + 4.5 * u, y: y, width: w * u, height: lineH),
                         xRadius: lineH / 2, yRadius: lineH / 2).fill()
        }
    }
}

/// One open comment's typeset card, drawn crisply at the current zoom.
final class CardView: NSView {
    let annotation: PDFAnnotation
    static let room: CGFloat = 6
    private var map: CGAffineTransform = .identity
    private var card: CGRect = .zero
    private var tail: CardTail?
    private var layout: NoteLayout?
    private var color: NoteColor = .yellow
    private var author: String?
    private var selected = false

    init(annotation: PDFAnnotation) {
        self.annotation = annotation
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOffset = CGSize(width: 0, height: -1.5)
        layer?.shadowRadius = 6
        layer?.shadowOpacity = 0.13
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }

    func update(frame target: CGRect, map: CGAffineTransform, card: CGRect, tail: CardTail?, layout: NoteLayout, color: NoteColor,
                author: String?, selected: Bool) {
        let changed = layout !== self.layout || color != self.color || author != self.author || selected != self.selected
            || card.size != self.card.size || tail != self.tail
            || map.a != self.map.a || map.b != self.map.b || map.c != self.map.c || map.d != self.map.d
        self.map = map; self.card = card; self.tail = tail; self.layout = layout; self.color = color; self.author = author
        self.selected = selected
        if target != frame { frame = target; needsDisplay = true }
        layer?.shadowOpacity = selected ? 0.2 : 0.13
        if changed { needsDisplay = true }
    }

    /// A transform that scales the layer about a point given in the superview's coordinates.
    private func scale(_ s: CGFloat, about hostPoint: CGPoint) -> CATransform3D {
        guard let layer else { return CATransform3DIdentity }
        var q = convert(hostPoint, from: superview)
        if isFlipped != (layer.isGeometryFlipped) { q.y = bounds.height - q.y }
        // Relative to the layer's anchor point.
        let ax = layer.anchorPoint.x * bounds.width, ay = layer.anchorPoint.y * bounds.height
        let dx = q.x - ax, dy = q.y - ay
        var t = CATransform3DMakeTranslation(-dx, -dy, 0)
        t = CATransform3DConcat(t, CATransform3DMakeScale(s, s, 1))
        return CATransform3DConcat(t, CATransform3DMakeTranslation(dx, dy, 0))
    }

    /// Opens out of the point where its note is (superview coordinates).
    func appear(from hostPoint: CGPoint) {
        guard let layer else { return }
        layer.removeAllAnimations()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0; fade.toValue = 1
        fade.duration = 0.14
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "fadeIn")
        guard !Glide.reduceMotion else { return }
        let grow = CASpringAnimation(keyPath: "transform")
        grow.fromValue = scale(0.55, about: hostPoint)
        grow.toValue = CATransform3DIdentity
        grow.mass = 1; grow.stiffness = 420; grow.damping = 30; grow.initialVelocity = 0
        grow.duration = grow.settlingDuration
        layer.add(grow, forKey: "grow")
    }

    /// Folds back into its note, then goes away.
    func disappear() {
        guard let layer else { removeFromSuperview(); return }
        let target = tail?.tip.applying(map) ?? CGPoint(x: card.minX, y: card.maxY).applying(map)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperview() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0
        let shrink = CABasicAnimation(keyPath: "transform")
        shrink.fromValue = CATransform3DIdentity
        shrink.toValue = Glide.reduceMotion ? CATransform3DIdentity : scale(0.6, about: target)
        let group = CAAnimationGroup()
        group.animations = [fade, shrink]
        group.duration = 0.13
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        layer.add(group, forKey: "fold")
        CATransaction.commit()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let layout else { return }
        let toLocal = map.concatenating(Coordinates.hostToLocal(frame: frame, hostFlipped: superview?.isFlipped ?? false))
        ctx.saveGState()
        ctx.concatenate(toLocal)
        CardStyle.draw(layout: layout, color: color, author: author, in: ctx, rect: card, fontSize: Settings.fontSize, tail: tail)
        if selected {
            // The ring follows the card's outline, point and all.
            let k = max(abs(map.a), abs(map.b), 0.01)
            let pad = 2.5 / k
            var ring = tail
            if let t = ring {
                switch t.edge {
                case .left: ring?.tip.x -= pad
                case .right: ring?.tip.x += pad
                case .top: ring?.tip.y += pad
                case .bottom: ring?.tip.y -= pad
                }
            }
            ctx.addPath(CardStyle.outline(card.insetBy(dx: -pad, dy: -pad), tail: ring, radius: CardStyle.radius + pad))
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1.5 / k)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }
}

// MARK: - Editing

/// Writing a comment: the card turns into its LaTeX source, in place. Only the
/// source is shown while editing; it is typeset again when you finish.
final class CommentEditor: NSView, NSTextViewDelegate {
    let annotation: PDFAnnotation
    let textView = LaTeXTextView()
    private let scroll = NSScrollView()
    private var swatches: [NSButton] = []
    private var textHeight: NSLayoutConstraint!
    private let footer = NSStackView()
    private let privateUndo = UndoManager()

    var onCommit: ((String) -> Void)?
    var onRevert: (() -> Void)?
    var onFirstEdit: (() -> Void)?
    var onColor: ((NoteColor) -> Void)?
    var onResize: (() -> Void)?

    static let minWidth: CGFloat = 300

    init(annotation: PDFAnnotation, source: String, color: NoteColor) {
        self.annotation = annotation
        super.init(frame: NSRect(x: 0, y: 0, width: CommentEditor.minWidth, height: 100))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 0.5
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.18
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -2)

        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = CommentEditor.mono
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.drawsBackground = false
        textView.delegate = self
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = source
        textView.setAccessibilityLabel("LaTeX source")
        textView.onCommit = { [weak self] in self?.commit() }
        textView.onRevert = { [weak self] in self?.revert() }
        textView.onResign = { [weak self] in
            guard let self, let fr = self.window?.firstResponder else { return }
            if fr !== self.textView && (fr as? NSView)?.isDescendant(of: self) != true { self.commit() }
        }
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        // Overlay scrollers never take width from the text, so the text never reflows
        // just because a scroller appeared.
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let colors = NSStackView()
        colors.spacing = 2
        for c in NoteColor.allCases {
            let b = NSButton(image: Swatch.image(c, diameter: 12, framed: true), target: self, action: #selector(pick(_:)))
            b.isBordered = false
            b.refusesFirstResponder = true
            b.toolTip = c.title
            b.identifier = NSUserInterfaceItemIdentifier(c.rawValue)
            b.setAccessibilityLabel("\(c.title)")
            swatches.append(b)
            colors.addArrangedSubview(b)
        }
        let hint = NSTextField(labelWithString: "⌘↩")
        hint.font = .systemFont(ofSize: 11, weight: .medium)
        hint.textColor = .tertiaryLabelColor
        let done = NSButton(title: "Done", target: self, action: #selector(doneClicked))
        done.bezelStyle = .glass
        done.controlSize = .small
        done.tintProminence = .primary
        done.refusesFirstResponder = true
        done.toolTip = "Finish (⌘↩ or Esc). ⌘. discards this edit."
        footer.setViews([colors, NSView(), hint, done], in: .leading)
        footer.spacing = 8
        footer.alignment = .centerY
        for v in [scroll, footer] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        textHeight = scroll.heightAnchor.constraint(equalToConstant: 40)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            textHeight,
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            footer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            footer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            // The frame is set from preferredHeight; the chain never fights it mid-resize.
            footer.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
        ])
        setColor(color)
        highlight()
        sizeText()
    }

    required init?(coder: NSCoder) { fatalError() }

    static let mono = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)

    private lazy var footerHeight: CGFloat = max(24, ceil(footer.fittingSize.height))
    var preferredHeight: CGFloat { textHeight.constant + 10 + 6 + footerHeight + 8 }

    func setColor(_ color: NoteColor) {
        for b in swatches {
            let c = NoteColor(rawValue: b.identifier?.rawValue ?? "") ?? .yellow
            b.image = Swatch.image(c, diameter: 12, selected: c == color, framed: true)
        }
    }

    @objc private func pick(_ sender: NSButton) {
        guard let c = NoteColor(rawValue: sender.identifier?.rawValue ?? "") else { return }
        setColor(c)
        onColor?(c)
    }

    @objc private func doneClicked() { commit() }

    private var committed = false
    func commit() {
        guard !committed else { return }
        committed = true
        onCommit?(textView.string)
    }

    /// Discards this round (⌘.); the editor is finished either way.
    func revert() {
        guard !committed else { return }
        committed = true
        onRevert?()
    }

    func focus() {
        window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
    }

    func undoManager(for view: NSTextView) -> UndoManager? { privateUndo }

    private var edited = false
    func textDidChange(_ notification: Notification) {
        if !edited { edited = true; onFirstEdit?() }
        highlight()
        if sizeText() { onResize?() }
    }

    /// A wider or narrower editor wraps the source differently: measure again, after this layout pass.
    private var measuredWidth: CGFloat = 0
    override func layout() {
        super.layout()
        let w = scroll.contentSize.width
        guard abs(w - measuredWidth) > 0.5 else { return }
        measuredWidth = w
        DispatchQueue.main.async { [weak self] in
            guard let self, self.sizeText() else { return }
            self.onResize?()
        }
    }

    @discardableResult
    private func sizeText() -> Bool {
        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return false }
        lm.ensureLayout(for: tc)
        let h = min(max(lm.usedRect(for: tc).height + 6, 36), 260)
        guard abs(h - textHeight.constant) > 0.5 else { return false }
        textHeight.constant = h
        return true
    }

    /// Quiet syntax colouring: math reads as normal text, its delimiters in the rubric,
    /// commands in a muted ink, comments faint.
    private func highlight() {
        guard let storage = textView.textStorage else { return }
        let full = NSRange(location: 0, length: storage.length)
        let s = storage.string
        storage.beginEditing()
        storage.setAttributes([.font: CommentEditor.mono, .foregroundColor: NSColor.labelColor], range: full)
        if let re = try? NSRegularExpression(pattern: "\\\\[A-Za-z@]+\\*?") {
            for m in re.matches(in: s, range: full) {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: m.range)
            }
        }
        let delims = "(?<!\\\\)\\$\\$?|\\\\[\\[\\]()]|\\\\(?:begin|end)\\{(?:equation|align|gather|multline|CD)\\*?\\}"
        if let re = try? NSRegularExpression(pattern: delims) {
            for m in re.matches(in: s, range: full) {
                storage.addAttribute(.foregroundColor, value: Palette.rubricUI, range: m.range)
            }
        }
        if let re = try? NSRegularExpression(pattern: "(?<!\\\\)%.*$", options: [.anchorsMatchLines]) {
            for m in re.matches(in: s, range: full) {
                storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: m.range)
            }
        }
        storage.endEditing()
        textView.typingAttributes = [.font: CommentEditor.mono, .foregroundColor: NSColor.labelColor]
    }
}

// MARK: - Other apps' text boxes, and the passage outline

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
    var card: CGRect?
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
        guard let card else { return }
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

enum Coordinates {
    /// From a superview's coordinates to an unflipped view's own, given the view's frame.
    static func hostToLocal(frame: CGRect, hostFlipped: Bool) -> CGAffineTransform {
        hostFlipped
            ? CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -frame.minX, ty: frame.maxY)
            : CGAffineTransform(translationX: -frame.minX, y: -frame.minY)
    }
}
