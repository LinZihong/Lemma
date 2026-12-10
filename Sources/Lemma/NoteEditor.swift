import AppKit
import PDFKit
import QuartzCore

// MARK: - Card overlay

/// A live stand-in for a comment card, floating over the page. PDFKit cannot
/// animate annotation redraws, so while a card is edited (or peeked at when
/// folded) this view draws it instead and lets it grow and fade smoothly.
final class CardOverlayView: NSView {
    private(set) var layout: NoteLayout
    private var color: NoteColor
    private var fontSize: CGFloat
    private(set) var cardSize: CGSize
    var zoom: CGFloat = 1 { didSet { if oldValue != zoom { needsDisplay = true } } }
    var placeholder = "Comment"

    init(layout: NoteLayout, color: NoteColor, fontSize: CGFloat, floating: Bool) {
        self.layout = layout
        self.color = color
        self.fontSize = fontSize
        self.cardSize = MathNote.cardSize(for: layout, fontSize: fontSize)
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .topLeft
        if floating {
            shadow = NSShadow()
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = 0.18
            layer?.shadowRadius = 10
            layer?.shadowOffset = CGSize(width: 0, height: -3)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Swaps in a new typeset card with a short cross-fade.
    func update(layout: NoteLayout, color: NoteColor, animated: Bool) {
        self.layout = layout
        self.color = color
        cardSize = MathNote.cardSize(for: layout, fontSize: fontSize)
        if animated, let layer {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.12
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "contents")
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        // Anchor to the top-left so the card reads naturally while the frame animates.
        ctx.translateBy(x: 0, y: bounds.height - cardSize.height * zoom)
        ctx.scaleBy(x: zoom, y: zoom)
        MathNote.drawCard(layout: layout, color: color, in: ctx, rect: CGRect(origin: .zero, size: cardSize),
                          selected: false, fontSize: fontSize, placeholder: placeholder)
        ctx.restoreGState()
    }
}

// MARK: - Source slip

/// The glass slip that holds a comment's LaTeX source, tucked under its card.
final class SourceSlip: NSGlassEffectView, NSTextViewDelegate {
    let textView = LaTeXTextView()
    private let scroll = NSScrollView()
    private let caption = NSTextField(wrappingLabelWithString: "")
    private var captionHeight: NSLayoutConstraint!
    private let hint = NSTextField(labelWithString: "⌘↩")
    private var swatches: [NSButton] = []
    private var textHeight: NSLayoutConstraint!
    private let privateUndo = UndoManager()

    var onText: ((String) -> Void)?
    var onColor: ((NoteColor) -> Void)?
    var onDone: (() -> Void)?

    static let width: CGFloat = 384
    private lazy var widthConstraint = contentWidthAnchorPlaceholder()
    private func contentWidthAnchorPlaceholder() -> NSLayoutConstraint { NSLayoutConstraint() }
    /// The slip is as wide as its card allows: 300 to 384 points.
    var width: CGFloat = SourceSlip.width {
        didSet { widthConstraint.constant = width }
    }

    init(source: String, color: NoteColor) {
        super.init(frame: NSRect(x: 0, y: 0, width: SourceSlip.width, height: 120))
        cornerRadius = 18
        style = .regular

        let content = NSView()
        widthConstraint = content.widthAnchor.constraint(equalToConstant: SourceSlip.width)
        // Calm the glass over busy page text so the source reads cleanly.
        tintColor = NSColor.textBackgroundColor.withAlphaComponent(0.72)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = SourceSlip.mono
        textView.textContainerInset = NSSize(width: 2, height: 4)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.drawsBackground = false
        textView.insertionPointColor = Palette.rubricUI
        textView.delegate = self
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = source
        textView.onCommit = { [weak self] in self?.onDone?() }
        textView.setAccessibilityLabel("LaTeX source")

        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let colors = NSStackView()
        colors.spacing = 5
        for c in NoteColor.allCases {
            let b = NSButton(image: Swatch.image(c, diameter: 13, framed: true), target: self, action: #selector(pick(_:)))
            b.isBordered = false
            b.refusesFirstResponder = true
            b.toolTip = c.title
            b.identifier = NSUserInterfaceItemIdentifier(c.rawValue)
            b.setAccessibilityLabel("\(c.title) colour")
            swatches.append(b)
            colors.addArrangedSubview(b)
        }

        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .secondaryLabelColor
        caption.maximumNumberOfLines = 3
        caption.isSelectable = true
        hint.font = .systemFont(ofSize: 11, weight: .medium)
        hint.textColor = .tertiaryLabelColor
        hint.toolTip = "Press ⌘↩ or Esc to finish"

        let done = NSButton(title: "Done", target: self, action: #selector(doneClicked))
        done.bezelStyle = .glass
        done.borderShape = .capsule
        done.controlSize = .small
        done.tintProminence = .primary
        done.keyEquivalent = ""
        done.refusesFirstResponder = true

        let footer = NSStackView(views: [colors, NSView(), hint, done])
        footer.spacing = 8
        footer.alignment = .centerY
        for v in [scroll, caption, footer] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        textHeight = scroll.heightAnchor.constraint(equalToConstant: 44)
        captionHeight = caption.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            textHeight,
            caption.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 2),
            caption.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 15),
            caption.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            captionHeight,
            footer.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 4),
            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -9),
            widthConstraint,
        ])
        contentView = content
        highlight()
        setColor(color)
        sizeText()
    }

    required init?(coder: NSCoder) { fatalError() }

    static let mono = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)

    var preferredHeight: CGFloat { textHeight.constant + 10 + 2 + captionHeight.constant + 4 + 22 + 9 }

    /// Called when the caption appears or goes, so the session can re-place the slip.
    var onCaptionChange: (() -> Void)?

    func setCaption(_ text: String?) {
        if (text ?? "") == caption.stringValue { return }
        caption.stringValue = text ?? ""
        caption.toolTip = text
        hint.isHidden = text != nil
        // The whole message, wrapped, on its own line under the source.
        let width = self.width - 27
        let h = text == nil ? 0 : ceil(caption.attributedStringValue.boundingRect(
            with: NSSize(width: width, height: 100), options: [.usesLineFragmentOrigin]).height) + 2
        captionHeight.constant = min(h, 48)
        if text != nil { Fade.in(caption, duration: 0.15) }
        onCaptionChange?()
    }

    func setColor(_ color: NoteColor) {
        for b in swatches {
            let c = NoteColor(rawValue: b.identifier?.rawValue ?? "") ?? .yellow
            b.image = Swatch.image(c, diameter: 13, selected: c == color, framed: true)
        }
    }

    @objc private func pick(_ sender: NSButton) {
        guard let c = NoteColor(rawValue: sender.identifier?.rawValue ?? "") else { return }
        setColor(c)
        onColor?(c)
    }

    @objc private func doneClicked() { onDone?() }

    func undoManager(for view: NSTextView) -> UndoManager? { privateUndo }

    /// Whether the last edit changed the slip's height (so it should glide).
    private(set) var heightChanged = false

    func textDidChange(_ notification: Notification) {
        highlight()
        heightChanged = sizeText()
        onText?(textView.string)
    }

    @discardableResult
    func sizeText() -> Bool {
        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return false }
        lm.ensureLayout(for: tc)
        let h = min(max(lm.usedRect(for: tc).height + 8, 36), 220)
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
        storage.setAttributes([.font: SourceSlip.mono, .foregroundColor: NSColor.labelColor], range: full)
        if let re = try? NSRegularExpression(pattern: "\\\\[A-Za-z@]+\\*?") {
            for m in re.matches(in: s, range: full) {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: m.range)
            }
        }
        // Math delimiters: $, $$, \[ \], \( \), \begin{…}/\end{…} of display environments.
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
        textView.typingAttributes = [.font: SourceSlip.mono, .foregroundColor: NSColor.labelColor]
    }
}

/// ⌘↩ and Esc finish; `$` wraps a selection in math; typing `\` and two
/// letters offers matching commands (your macros first).
final class LaTeXTextView: NSTextView {
    var onCommit: (() -> Void)?
    /// ⌘. throws away this round of edits.
    var onRevert: (() -> Void)?
    /// Focus left the source (another field, the Notes list, the page…).
    var onResign: (() -> Void)?
    private var completing = false

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.onResign?() } }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76), event.modifierFlags.contains(.command) {
            onCommit?(); return
        }
        if event.keyCode == 53 { onCommit?(); return }
        if event.charactersIgnoringModifiers == ".", event.modifierFlags.contains(.command) { onRevert?(); return }
        if event.characters == "$", selectedRange().length > 0 {
            let r = selectedRange()
            let s = (string as NSString).substring(with: r)
            insertText("$\(s)$", replacementRange: r)
            return
        }
        super.keyDown(with: event)
        if let c = event.characters, c.count == 1, c.first!.isLetter, !completing { offerCompletion() }
    }

    /// The `\command` being typed at the caret, if any.
    private var commandRange: NSRange? {
        let sel = selectedRange()
        guard sel.length == 0 else { return nil }
        let ns = string as NSString
        var i = sel.location
        while i > 0, let u = UnicodeScalar(ns.character(at: i - 1)), CharacterSet.letters.contains(u) { i -= 1 }
        guard i > 0, ns.character(at: i - 1) == 92 /* \ */, sel.location - i >= 2 else { return nil }
        return NSRange(location: i - 1, length: sel.location - i + 1)
    }

    private func offerCompletion() {
        guard let r = commandRange else { return }
        let prefix = (string as NSString).substring(with: r)
        let options = LaTeXCommands.matching(prefix)
        // Nothing to offer, or the prefix is already a whole command (\\in, not \\int).
        guard !options.isEmpty, !options.contains(prefix) else { return }
        completing = true
        complete(nil)
        completing = false
    }

    override var rangeForUserCompletion: NSRange { commandRange ?? super.rangeForUserCompletion }

    override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        let prefix = (string as NSString).substring(with: charRange)
        guard prefix.hasPrefix("\\") else { return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index) }
        index.pointee = -1   // nothing pre-selected: typing on never commits a guess
        return Array(LaTeXCommands.matching(prefix).prefix(40))
    }
}

/// Command names for completion: the user's macros, then common LaTeX math.
enum LaTeXCommands {
    static let common: [String] = """
    alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota kappa lambda mu nu xi pi varpi rho varrho sigma \
    tau upsilon phi varphi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma Upsilon Phi Psi Omega \
    frac dfrac tfrac binom sqrt sum prod coprod int iint oint lim limsup liminf sup inf max min log ln exp sin cos tan \
    det dim ker deg gcd arg mod bmod pmod infty partial nabla cdot cdots ldots dots vdots ddots times otimes oplus \
    circ bullet leq geq neq approx equiv sim simeq cong propto ll gg subset subseteq supset supseteq in notin ni \
    cup cap bigcup bigcap setminus emptyset varnothing forall exists nexists neg land lor implies iff to mapsto \
    rightarrow leftarrow Rightarrow Leftarrow leftrightarrow Leftrightarrow hookrightarrow twoheadrightarrow \
    longrightarrow longmapsto uparrow downarrow mathbb mathcal mathfrak mathscr mathrm mathbf mathit mathsf \
    operatorname text textbf textit emph overline underline widehat widetilde hat tilde bar vec dot ddot \
    overbrace underbrace left right big Big bigg Bigg langle rangle lfloor rfloor lceil rceil mid \
    quad qquad begin end align aligned gather cases pmatrix bmatrix vmatrix matrix substack \
    newcommand DeclareMathOperator ell hbar Re Im aleph wp perp parallel angle triangle square Box \
    prime star ast dagger flat sharp natural top bot vdash models
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { "\\" + $0 }

    /// The paper's own macros, for the document being edited.
    nonisolated(unsafe) static var extra = ""

    static func userMacros() -> [String] {
        let defs = Settings.preamble + "\n" + extra
        guard let re = try? NSRegularExpression(pattern: "\\\\(?:newcommand|renewcommand|DeclareMathOperator)\\*?\\{(\\\\[A-Za-z]+)\\}|\\\\def(\\\\[A-Za-z]+)") else { return [] }
        let ns = defs as NSString
        return re.matches(in: defs, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            for g in 1...2 where m.range(at: g).location != NSNotFound { return ns.substring(with: m.range(at: g)) }
            return nil
        }
    }

    static func matching(_ prefix: String) -> [String] {
        var seen = Set<String>()
        let user = Set(userMacros())
        return (userMacros() + common).filter { $0.hasPrefix(prefix) && seen.insert($0).inserted }
            .sorted { a, b in
                // Your macros first, then the shortest (most likely) command.
                if user.contains(a) != user.contains(b) { return user.contains(a) }
                return a.count != b.count ? a.count < b.count : a < b
            }
    }
}

// MARK: - Editing session

/// Writing a comment in place: the card on the page is the preview, the
/// source sits in a glass slip beneath it. The card re-typesets as you type;
/// while a formula is unfinished it keeps showing the last good rendering,
/// and only reports a problem once you pause.
final class NoteEditSession {
    let note: MathNote
    let isNew: Bool
    let originalSource: String
    let highlights: [(PDFAnnotation, PDFPage)]
    private weak var reader: ReaderView?
    let card: CardOverlayView
    let slip: SourceSlip
    private var pendingError: DispatchWorkItem?
    private var pendingTypeset: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private(set) var isClosed = false

    var onClose: ((NoteEditSession) -> Void)?
    var onColor: ((NoteColor) -> Void)?
    /// Called after the note changed size, so the controller can keep it on the page.
    var onResize: ((MathNote) -> Void)?
    /// The first time the text really changes, so the document knows it has unsaved work.
    var onFirstEdit: (() -> Void)?
    /// Whether typing marked the document as changed (balanced when the edit is committed).
    private(set) var edited = false

    init(note: MathNote, isNew: Bool, highlights: [(PDFAnnotation, PDFPage)], reader: ReaderView) {
        self.note = note
        self.isNew = isNew
        self.originalSource = note.source
        self.highlights = highlights
        self.reader = reader
        card = CardOverlayView(layout: note.noteLayout, color: note.noteColor, fontSize: note.fontSize, floating: false)
        card.placeholder = "Write a comment…"
        slip = SourceSlip(source: note.source, color: note.noteColor)
        slip.onText = { [weak self] text in self?.textChanged(text) }
        slip.onDone = { [weak self] in self?.close() }
        slip.onCaptionChange = { [weak self] in self?.position(animated: false) }
        slip.textView.onRevert = { [weak self] in
            guard let self else { return }
            self.slip.textView.string = self.originalSource
            self.close()
        }
        slip.textView.onResign = { [weak self] in
            guard let self, !self.isClosed else { return }
            let fr = self.slip.window?.firstResponder
            if fr !== self.slip.textView && (fr as? NSView)?.isDescendant(of: self.slip) != true {
                self.close()
            }
        }
        slip.onColor = { [weak self] c in
            guard let self else { return }
            self.onColor?(c)
            self.card.update(layout: self.note.noteLayout, color: c, animated: true)
        }
    }

    func begin() {
        guard let reader else { return }
        note.isCoveredByOverlay = true
        reader.refresh(note)
        LaTeXCommands.extra = PaperMacros.get(note.page?.document)
        reader.overlayParent.addSubview(card)
        reader.overlayParent.addSubview(slip)
        position(animated: false)
        // Arrive gently.
        Fade.in(slip, duration: 0.2, rise: 6)
        reader.window?.makeFirstResponder(slip.textView)
        slip.textView.setSelectedRange(NSRange(location: (slip.textView.string as NSString).length, length: 0))

        let nc = NotificationCenter.default
        let reposition: (Notification) -> Void = { [weak self] _ in self?.position(animated: false) }
        if let clip = reader.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            observers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main, using: reposition))
        }
        observers.append(nc.addObserver(forName: .PDFViewScaleChanged, object: reader, queue: .main, using: reposition))
        reader.postsFrameChangedNotifications = true
        observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: reader, queue: .main, using: reposition))
    }

    /// Used by the self-test.
    func debugType(_ text: String) {
        slip.textView.string = text
        slip.textDidChange(Notification(name: NSText.didChangeNotification))
        flush()
    }

    private func textChanged(_ text: String) {
        if slip.heightChanged { position(animated: true) }
        pendingTypeset?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.typeset(text) }
        pendingTypeset = work
        // Coalesce bursts of keystrokes; typesetting itself takes a few ms.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    /// Errors shown on the card right now; the same ones again need no pause.
    private var shownErrors: [String] = []

    private func typeset(_ text: String) {
        pendingTypeset = nil
        let trial = NoteLayout(source: text, preamble: Settings.preamble(for: note.page?.document), fontSize: note.fontSize, maxWidth: note.maxWidth)
        pendingError?.cancel()
        if trial.errors.isEmpty {
            slip.setCaption(nil)
            apply(text)
        } else if trial.errors == shownErrors {
            // A known problem elsewhere in the note: keep the card live.
            apply(text)
        } else {
            // A new problem, probably a formula still being typed: keep the last good card,
            // and mention it only once you pause.
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.slip.setCaption(MathErrors.friendly(trial.errors[0]))
                self.apply(text)
            }
            pendingError = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }

    private func markEdited() {
        if !edited { edited = true; onFirstEdit?() }
    }

    private func apply(_ text: String) {
        guard note.source != text else { return }
        markEdited()
        let oldSize = card.cardSize
        note.source = text
        shownErrors = note.noteLayout.errors
        onResize?(note)
        // Cross-fade only when the card changes shape; otherwise just redraw, so glyphs never shimmer.
        let reshaped = MathNote.cardSize(for: note.noteLayout, fontSize: note.fontSize) != oldSize
        card.update(layout: note.noteLayout, color: note.noteColor, animated: reshaped)
        position(animated: reshaped)
    }

    /// Commits whatever is typed now, errors included.
    func flush() {
        pendingTypeset?.cancel(); pendingTypeset = nil
        pendingError?.cancel(); pendingError = nil
        let text = slip.textView.string
        if note.source != text {
            markEdited()
            note.source = text
            onResize?(note)
        }
        card.update(layout: note.noteLayout, color: note.noteColor, animated: false)
        position(animated: false)
    }

    /// Decided once per session so the slip never jumps while you type.
    private enum SlipPlacement { case left, right, below }
    private var placement: SlipPlacement?
    private var anchorTop: CGFloat?

    func position(animated: Bool) {
        guard let reader, let page = note.page else { return }
        let zoom = reader.scaleFactor
        card.zoom = zoom
        let pageRect = CGRect(x: note.bounds.minX, y: note.bounds.maxY - card.cardSize.height,
                              width: card.cardSize.width, height: card.cardSize.height)
        let cardFrame = reader.convert(pageRect, from: page).integral
        // The card's reserved column (its maximum width), so a growing card doesn't drag the slip.
        let reserved = (note.maxWidth + 2 * MathNote.padX + MathNote.spine) * zoom
        let w = min(SourceSlip.width, max(300, reserved + 12))
        if slip.width != w { slip.width = w }
        // The toolbar floats over the top of the reader; keep clear of it.
        let visible = reader.clearRect.insetBy(dx: 8, dy: 8)
        let h = slip.preferredHeight
        // Where the slip lives is decided once. Beside a margin card is best: its first line then
        // never moves, however tall the typeset card grows. Two lines below the card's top, so
        // the passage being annotated stays visible.
        let flipped = reader.isFlipped
        let cardTop = flipped ? cardFrame.minY : cardFrame.maxY
        if placement == nil {
            let gap: CGFloat = 12
            if cardFrame.midX > reader.bounds.midX && cardFrame.minX - gap - w >= visible.minX {
                placement = .left
            } else if cardFrame.midX <= reader.bounds.midX && cardFrame.minX + reserved + gap + w <= visible.maxX {
                placement = .right
            } else {
                placement = .below
            }
        }
        var slipFrame = CGRect(x: 0, y: 0, width: w, height: h)
        let drop = note.fontSize * 2.8 * zoom
        switch placement! {
        case .left, .right:
            slipFrame.origin.x = placement == .left ? cardFrame.minX - 12 - w : cardFrame.minX + reserved + 12
            let top = flipped ? cardTop + drop : cardTop - drop
            slipFrame.origin.y = flipped ? top : top - h
        case .below:
            let cardBottom = flipped ? cardFrame.maxY : cardFrame.minY
            let wanted = flipped ? cardBottom + 8 : cardBottom - 8
            slipFrame.origin.x = cardFrame.minX + reserved - w > visible.minX && cardFrame.midX > reader.bounds.midX
                ? cardFrame.minX + reserved - w : cardFrame.minX
            slipFrame.origin.y = flipped ? wanted : wanted - h
        }
        slipFrame.origin.x = min(max(slipFrame.minX, visible.minX), visible.maxX - slipFrame.width)
        // Kept inside the window when editing begins; after that its top edge keeps the same
        // distance from the card's top, so scrolling takes the slip away with its passage and
        // the slip only ever grows downward.
        let slipTopEdge = flipped ? slipFrame.minY : slipFrame.maxY
        if anchorTop == nil {
            slipFrame.origin.y = min(max(slipFrame.minY, visible.minY), visible.maxY - h)
            anchorTop = (flipped ? slipFrame.minY : slipFrame.maxY) - cardTop
        } else if let off = anchorTop {
            var top = cardTop + off
            if placement == .below {
                // Never let the growing card run under the slip.
                top = flipped ? max(top, slipTopEdge) : min(top, slipTopEdge)
                anchorTop = top - cardTop
            }
            slipFrame.origin.y = flipped ? top : top - h
        }
        let oldCard = card.frame, oldSlip = slip.frame
        card.frame = cardFrame
        slip.frame = slipFrame
        if animated {
            // Explicit layer animations from the old geometry; the model is already final.
            Glide.from(oldCard, to: cardFrame, layer: card.layer)
            Glide.from(oldSlip, to: slipFrame, layer: slip.layer)
        }
    }

    /// Takes the editor away without committing anything (the document was replaced).
    func cancel() {
        guard !isClosed else { return }
        isClosed = true
        pendingTypeset?.cancel(); pendingError?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        note.isCoveredByOverlay = false
        card.removeFromSuperview()
        slip.removeFromSuperview()
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        flush()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        note.isCoveredByOverlay = false
        reader?.refresh(note)
        let card = self.card, slip = self.slip
        Fade.out(slip, duration: 0.14)
        if note.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // An abandoned blank comment fades away rather than vanishing.
            Fade.out(card, duration: 0.14)
        } else {
            // The page now draws the same card underneath; let the overlay go once it has.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { card.removeFromSuperview() }
        }
        onClose?(self)
    }
}

/// Smooth frame changes done with plain layer animations (AppKit's animator
/// proxy left these overlay views undrawn).
enum Glide {
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func from(_ old: CGRect, to new: CGRect, layer: CALayer?, duration: CFTimeInterval = 0.18) {
        guard let layer, old != new, old.width > 0, old.height > 0, !reduceMotion else { return }
        // Views keep their content pinned to the top-left while growing.
        let fromPos = CGPoint(x: old.minX + layer.anchorPoint.x * old.width, y: old.minY + layer.anchorPoint.y * old.height)
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: fromPos)
        let size = CABasicAnimation(keyPath: "bounds.size")
        size.fromValue = NSValue(size: old.size)
        let group = CAAnimationGroup()
        group.animations = [move, size]
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "glide")
    }
}

extension Glide {
    /// A critically damped spring between two frames (no bounce).
    static func spring(from old: CGRect, to new: CGRect, layer: CALayer) {
        guard old != new, old.width > 0, old.height > 0, !reduceMotion else { return }
        let fromPos = CGPoint(x: old.minX + layer.anchorPoint.x * old.width, y: old.minY + layer.anchorPoint.y * old.height)
        let move = CASpringAnimation(perceptualDuration: 0.3, bounce: 0)
        move.keyPath = "position"
        move.fromValue = NSValue(point: fromPos)
        let size = CASpringAnimation(perceptualDuration: 0.3, bounce: 0)
        size.keyPath = "bounds.size"
        size.fromValue = NSValue(size: old.size)
        move.duration = move.settlingDuration
        size.duration = size.settlingDuration
        layer.add(move, forKey: "springPosition")
        layer.add(size, forKey: "springSize")
    }
}

/// Fades that never leave a view stuck half-way: the model value is set at
/// once and the motion is a layer animation layered on top.
enum Fade {
    static func `in`(_ view: NSView, duration: CFTimeInterval, rise: CGFloat = 0) {
        view.wantsLayer = true
        view.alphaValue = 1
        guard let layer = view.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0; fade.toValue = 1
        let group = CAAnimationGroup()
        var anims: [CAAnimation] = [fade]
        if rise != 0 && !Glide.reduceMotion {
            let move = CABasicAnimation(keyPath: "transform.translation.y")
            move.fromValue = -rise; move.toValue = 0
            anims.append(move)
        }
        group.animations = anims
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "fadeIn")
    }

    static func out(_ view: NSView, duration: CFTimeInterval, remove: Bool = true) {
        view.wantsLayer = true
        if let layer = view.layer {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1; fade.toValue = 0
            fade.duration = duration
            fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
            layer.add(fade, forKey: "fadeOut")
        }
        view.alphaValue = 0
        if remove { DispatchQueue.main.asyncAfter(deadline: .now() + duration) { view.removeFromSuperview() } }
    }
}

enum MathErrors {
    static func friendly(_ raw: String) -> String {
        var s = raw
        if s.hasPrefix("Undefined control sequence") {
            s = s.replacingOccurrences(of: "Undefined control sequence", with: "Unknown command")
            s += " — define it in Settings → Macros, or with \\newcommand."
        } else if s.contains("Missing close brace") || s.contains("Extra open brace") {
            s = "A { is missing its }."
        } else if s.contains("Extra close brace") {
            s = "There is an extra }."
        }
        return s
    }
}
