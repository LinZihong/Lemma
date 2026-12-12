import AppKit
import PDFKit

/// Where you have been, for Back and Forward.
///
/// Two kinds of place are remembered:
/// - where you were when you jumped (a link, the outline, a thumbnail, search, the next note,
///   a reference): the view moves a screen or more in one step;
/// - where you had been reading before a long scroll: you stayed a while (`dwell`), then
///   scrolled and came to rest at least `farScreens` screens away. Skimming past without
///   stopping, or reading on a page at a time, records nothing.
/// Places within half a screen of each other count as one. Nothing is written to the PDF.
final class Trail {
    struct Place {
        let page: Int
        let point: CGPoint
        var label: String
        var marked = false
    }

    /// First guesses, to be tuned by use.
    static let settle: TimeInterval = 0.5     // no movement this long: scrolling has stopped
    static let dwell: TimeInterval = 3        // stopped this long: you were reading there
    static let farScreens: CGFloat = 2        // a scroll this long leaves a place behind
    static let jumpScreens: CGFloat = 1.25    // moved this far in one step: a jump (Page Down is less)
    static let sameScreens: CGFloat = 0.5     // closer than this: the same place
    static let cap = 60

    private(set) var back: [Place] = []
    private(set) var forward: [Place] = []
    var onChange: (() -> Void)?

    private weak var reader: ReaderView?
    private var observer: NSObjectProtocol?
    private var zoomObserver: NSObjectProtocol?
    private var started = false
    private var travelling = false
    private var arrivedByJump = false
    private var last: Place?
    private var lastMove = Date.distantPast
    private var lastScale: CGFloat = 0
    private var lastZoom = Date.distantPast
    private var zoomedSinceSettle = false
    private var travelStart = Date.distantPast
    private var settled: Place?
    private var settleTimer: Timer?
    private var dwellTimer: Timer?

    func attach(_ reader: ReaderView) {
        self.reader = reader
        guard observer == nil, let clip = reader.documentView?.enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip,
                                                          queue: .main) { [weak self] _ in self?.moved() }
        zoomObserver = NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: reader,
                                                              queue: .main) { [weak self] _ in
            self?.lastZoom = Date(); self?.zoomedSinceSettle = true
        }
    }

    /// A new document (or the same one reloaded): forget everything, then start once the
    /// saved reading position has been restored.
    func reset() {
        back = []; forward = []; settled = nil; last = nil
        started = false; travelling = false; arrivedByJump = false; zoomedSinceSettle = false
        settleTimer?.invalidate(); dwellTimer?.invalidate()
        onChange?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, !self.started else { return }
            self.started = true
            self.lastScale = self.reader?.scaleFactor ?? 0
            self.last = self.here()
            self.settled = self.last
        }
    }

    deinit {
        for o in [observer, zoomObserver].compactMap({ $0 }) { NotificationCenter.default.removeObserver(o) }
        settleTimer?.invalidate(); dwellTimer?.invalidate()
    }

    // MARK: Where the view is

    /// The place at the top-left of the visible page area.
    func here() -> Place? {
        guard let reader, let doc = reader.document else { return nil }
        // The top of what you can see: below the toolbar, where go(to:) puts a destination.
        let r = reader.clearRect
        let corner = CGPoint(x: r.minX + 1, y: reader.isFlipped ? r.minY + 1 : r.maxY - 1)
        guard let page = reader.page(for: corner, nearest: true) else { return nil }
        let idx = doc.index(for: page)
        guard idx != NSNotFound else { return nil }
        let p = reader.convert(corner, to: page)
        return Place(page: idx, point: p, label: "")
    }

    /// The same place with its label (worked out only when it is kept: it reads the page's text).
    private func labelled(_ p: Place) -> Place {
        guard p.label.isEmpty, let page = reader?.document?.page(at: p.page) else { return p }
        var q = p
        q.label = Trail.label(page: page, index: p.page, y: p.point.y)
        return q
    }

    /// Vertical distance between two places, in screens, at the current zoom.
    private func screens(_ a: Place, _ b: Place) -> CGFloat {
        guard let reader, let doc = reader.document,
              let pa = doc.page(at: a.page), let pb = doc.page(at: b.page) else { return .infinity }
        let shown = Set(reader.visiblePages.map { doc.index(for: $0) })
        // Single-page modes: turning to the next page is about a screen (reading on, not a jump);
        // further pages count a screen each.
        if !reader.displayMode.isContinuous, a.page != b.page, !(shown.contains(a.page) && shown.contains(b.page)) {
            let perSpread: CGFloat = reader.displayMode == .twoUp ? 2 : 1
            let spreads = (CGFloat(abs(a.page - b.page)) / perSpread).rounded(.up)
            return spreads <= 1 ? 0.8 : spreads
        }
        let ya = reader.convert(a.point, from: pa).y, yb = reader.convert(b.point, from: pb).y
        let h = max(reader.bounds.height, 1)
        return abs(ya - yb) / h
    }

    /// "p. 37 · Proposition 6.7. Let X be…": the page's label and the words at that height.
    static func label(page: PDFPage, index: Int, y: CGFloat) -> String {
        let name = "p. " + (page.label ?? String(index + 1))
        let box = page.bounds(for: .cropBox)
        let band = CGRect(x: box.minX, y: max(box.minY, y - 60), width: box.width, height: min(60, y - box.minY))
        let text = (page.selection(for: band)?.string ?? "")
            .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.count > 3 } ?? ""
        guard !text.isEmpty else { return name }
        let words = text.split(separator: " ").prefix(8).joined(separator: " ")
        return name + " · " + (words.count > 48 ? String(words.prefix(47)) + "…" : words)
    }

    // MARK: Watching

    private func moved() {
        guard started, let now = here() else { return }
        let restingBefore = Date().timeIntervalSince(lastMove) >= Trail.settle
        // Zooming (or the sidebar resizing the page) moves the corner, not you.
        if abs((reader?.scaleFactor ?? 0) - lastScale) > 0.001 { lastZoom = Date(); zoomedSinceSettle = true }
        lastScale = reader?.scaleFactor ?? 0
        // Just after zooming, Lemma may scroll a selected note back into view: not a jump either.
        let zoomed = Date().timeIntervalSince(lastZoom) < 1.0
        // Travelling ends when you arrive, or once you take over (scrolling on, say).
        if travelling, Date().timeIntervalSince(travelStart) > 1.0 { travelling = false; settled = last }
        if !travelling, !zoomed, let prev = last, screens(prev, now) >= Trail.jumpScreens {
            // A jump: remember where you were — exactly there if you were at rest, otherwise
            // (dragging the scroller, say) where you last read.
            record(restingBefore ? prev : (settled ?? prev))
            arrivedByJump = true
        }
        last = now
        lastMove = Date()
        dwellTimer?.invalidate()
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: Trail.settle, repeats: false) { [weak self] _ in
            self?.didSettle()
        }
    }

    private func didSettle() {
        guard let now = here() else { return }
        last = now
        if travelling || arrivedByJump || zoomedSinceSettle {
            // Zoomed: the old place is measured afresh from here (the zoom moved the corner, not you).
            // You came here on purpose: this is where you are now.
            travelling = false; arrivedByJump = false; zoomedSinceSettle = false
            settled = now
            return
        }
        t("settle \(d(now)) settled \(d(settled)) dist \(settled.map { screens($0, now) } ?? -1)")
        if let s = settled, screens(s, now) >= Trail.farScreens { record(s) }
        dwellTimer = Timer.scheduledTimer(withTimeInterval: max(0.1, Trail.dwell - Trail.settle), repeats: false) { [weak self] _ in
            guard let self else { return }
            self.settled = self.here()
        }
    }

    static let trace = ProcessInfo.processInfo.environment["LEMMA_TRACE_TRAIL"] != nil
    private func t(_ s: @autoclosure () -> String) { if Trail.trace { Swift.print("[trail]", s()) } }
    private func d(_ p: Place?) -> String { p.map { String(format: "%d@%.0f", $0.page, $0.point.y) } ?? "nil" }

    private func record(_ p: Place) {
        t("record \(d(p)) settled \(d(settled)) here \(d(here())) mode \(reader?.displayMode.rawValue ?? -1)")
        var p = labelled(p)
        if let top = back.last, screens(top, p) < Trail.sameScreens {
            p.marked = p.marked || top.marked
            back.removeLast()
        }
        back.append(p)
        if back.count > Trail.cap { back.removeFirst(back.count - Trail.cap) }
        forward.removeAll()
        onChange?()
    }

    /// About to follow a link or reference: remember exactly where you are.
    func departing() {
        guard started, !travelling, let h = here() else { return }
        record(h)
        arrivedByJump = true
    }

    // MARK: Going

    /// Keeps this place, so Back comes here (a temporary bookmark for this session).
    func markHere() {
        guard var p = here() else { return }
        p.marked = true
        record(p)
        settled = here()
    }

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    func goBack() {
        guard var h = here().map(labelled) else { return }
        // A place you are already at (just remembered with ⌘D, say) is passed over, keeping its mark.
        while let top = back.last, screens(top, h) < Trail.sameScreens {
            h.marked = h.marked || top.marked
            back.removeLast()
        }
        guard let p = back.popLast() else { onChange?(); NSSound.beep(); return }
        forward.append(h)
        travel(to: p)
    }

    func goForward() {
        guard let p = forward.popLast() else { return }
        if let h = here().map(labelled) { back.append(h) }
        travel(to: p)
    }

    /// Moves the view (Next Page, say) without leaving a place behind.
    func quietly(_ move: () -> Void) {
        travelling = true
        travelStart = Date()
        move()
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: Trail.settle, repeats: false) { [weak self] _ in
            self?.didSettle()
        }
    }

    /// Goes straight to a place in the Back list, as Safari's History does.
    func goBack(to index: Int) {
        guard back.indices.contains(index) else { return }
        let p = back[index]
        var passed = Array(back[(index + 1)...])
        back.removeSubrange(index...)
        if let h = here().map(labelled) { passed.append(h) }
        forward.append(contentsOf: passed.reversed())
        travel(to: p)
    }

    private func travel(to p: Place) {
        guard let reader, let page = reader.document?.page(at: p.page) else { return }
        travelling = true
        travelStart = Date()
        reader.go(to: PDFDestination(page: page, at: p.point))
        t("travel to \(d(p)) now \(d(here())) insets \(reader.documentView?.enclosingScrollView?.contentInsets.top ?? -1)")
        // Arriving where you already are moves nothing: settle anyway.
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: Trail.settle, repeats: false) { [weak self] _ in
            self?.didSettle()
        }
        onChange?()
    }
}

private extension PDFDisplayMode {
    var isContinuous: Bool { self == .singlePageContinuous || self == .twoUpContinuous }
}
