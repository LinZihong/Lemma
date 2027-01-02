import AppKit
import PDFKit

/// LEMMA_SIDEBAR_TEST=<pdf>: closes and opens the sidebar in a window nobody sees and reports, for
/// every frame, how wide the reader is, how far the page is zoomed and what margins are left beside
/// it, and how long the main thread was busy. Run it through tools/sidebar-test.sh, which makes a copy
/// of the app with its own bundle identifier: this refuses to run as Lemma itself. Development aid only.
///
/// - LEMMA_SIDEBAR_TEST_CASES: some of `fit-contents,fit-pages,fit-notes,small,large,single,two,cards,cards-notes` (default all)
/// - LEMMA_SIDEBAR_TEST_ROUNDS: how often each case closes and opens (default 3)
/// - LEMMA_SIDEBAR_TEST_PAGES: first makes a file of this many pages, with contents, from the PDF's
/// - LEMMA_SIDEBAR_TEST_FULL: also prints every frame of each case's first round
/// - LEMMA_SIDEBAR_TEST_SHOW: shows the window
@MainActor enum SidebarTest {
    private static let env = ProcessInfo.processInfo.environment
    private static var activity: NSObjectProtocol?
    private static var wc: DocumentWindowController!
    private static var reader: ReaderView { wc.reader }
    private static var scroll: NSScrollView { reader.documentView!.enclosingScrollView! }
    private static var side: NSSplitViewItem { wc.split.splitViewItems[0] }

    static func startIfRequested() {
        guard let path = env["LEMMA_SIDEBAR_TEST"] else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Bundle.main.bundleIdentifier != "app.lemma.reader" else {
            print("sidebar test: run a copy with its own bundle identifier (tools/sidebar-test.sh)"); exit(2)
        }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled], reason: "sidebar test")
        if env["LEMMA_SIDEBAR_TEST_SHOW"] == nil { NSApp.setActivationPolicy(.accessory) }
        Task { await run(path); exit(0) }
    }

    private static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    private static func prepare(_ path: String) -> URL? {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("lemma-sidebar-test-\(getpid()).pdf")
        guard let src = PDFDocument(url: URL(fileURLWithPath: path)), src.pageCount > 0 else { return nil }
        if let n = env["LEMMA_SIDEBAR_TEST_PAGES"].flatMap(Int.init) {
            let d = PDFDocument(), root = PDFOutline()
            for i in 0..<n { d.insert(src.page(at: i % src.pageCount)!.copy() as! PDFPage, at: i) }
            for i in stride(from: 0, to: n, by: 4) {
                let o = PDFOutline(); o.label = "Section \(i / 4 + 1). A heading as long as they are in books"
                o.destination = PDFDestination(page: d.page(at: i)!, at: CGPoint(x: 72, y: 500))
                root.insertChild(o, at: root.numberOfChildren)
            }
            d.outlineRoot = root
            guard d.write(to: out) else { return nil }
        } else { try? FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: out) }
        return out
    }

    private static func run(_ path: String) async {
        guard let url = prepare(path) else { print("sidebar test: cannot read \(path)"); return }
        defer { try? FileManager.default.removeItem(at: url) }
        let shown = env["LEMMA_SIDEBAR_TEST_SHOW"] != nil
        await wait(0.5)
        guard let (doc, _) = try? await NSDocumentController.shared.openDocument(withContentsOf: url, display: false) else { print("sidebar test: cannot open"); return }
        if doc.windowControllers.isEmpty { doc.makeWindowControllers() }
        wc = doc.windowControllers.first as? DocumentWindowController
        guard let window = wc?.window else { print("sidebar test: no window"); return }
        // Transparent rather than off screen or not ordered in: AppKit animates it as it does a visible one.
        if !shown { window.alphaValue = 0; window.ignoresMouseEvents = true }
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        window.setFrame(NSRect(x: area.minX + 20, y: area.minY + 20, width: min(1150, area.width - 40), height: min(860, area.height - 40)), display: true)
        window.orderFrontRegardless()
        await wait(1.5)
        side.isCollapsed = false
        await wait(0.5)
        wc.split.splitView.setPosition(250, ofDividerAt: 0)
        reader.autoScales = true
        await wait(0.5)
        let os = ProcessInfo.processInfo.operatingSystemVersionString, hz = window.screen?.maximumFramesPerSecond ?? 0
        print("macOS \(os); \(hz) Hz; \(reader.document?.pageCount ?? 0) pages; window \(Int(window.frame.width))x\(Int(window.frame.height)) at \(window.backingScaleFactor)x, \(shown ? "shown" : "invisible"); scrollers \(scroll.scrollerStyle == .legacy ? "stay" : "overlay"); reduce motion \(Glide.reduceMotion)")
        let fit = reader.scaleFactor
        let all = ["fit-contents", "fit-pages", "fit-notes", "small", "large", "single", "two", "cards", "cards-notes"]
        let cases = env["LEMMA_SIDEBAR_TEST_CASES"].map { $0.split(separator: ",").map(String.init) } ?? all
        let rounds = env["LEMMA_SIDEBAR_TEST_ROUNDS"].flatMap(Int.init) ?? 3
        for c in cases {
            switch c {
            case "fit-pages": wc.navigator.show(.thumbnails)
            case "fit-notes", "cards-notes": wc.navigator.show(.notes)
            default: wc.navigator.show(.outline)
            }
            reader.displayMode = c == "single" ? .singlePage : c == "two" ? .twoUpContinuous : .singlePageContinuous
            if c == "small" { reader.autoScales = false; reader.scaleFactor = fit * 0.6 }
            else if c == "large" { reader.autoScales = false; reader.scaleFactor = fit * 1.6 }
            else { reader.autoScales = true }
            if c.hasPrefix("cards") { addCards() }
            let n = reader.document!.pageCount
            if let p = reader.document!.page(at: min(n - 1, max(0, n / 2))) { reader.go(to: PDFDestination(page: p, at: CGPoint(x: 0, y: 640))) }
            await wait(1.2)
            var totals: [Bool: [Recorder.Summary]] = [:]
            for i in 1...max(1, rounds) {
                for _ in 0..<2 {
                    let closing = !side.isCollapsed
                    let r = Recorder(reader: reader, scroll: scroll, side: wc.navigator.view)
                    wc.split.toggleSidebar(nil)
                    await wait(1.0)
                    let s = r.stop()
                    if side.isCollapsed != closing { print("\(c): the sidebar did not \(closing ? "close" : "open")") }
                    totals[closing, default: []].append(s)
                    if i == 1, env["LEMMA_SIDEBAR_TEST_FULL"] != nil { print("\(c) \(closing ? "closing" : "opening"), every frame:"); r.printAll() }
                }
            }
            for closing in [true, false] { print("\(c) \(closing ? "closing" : "opening"): \(Recorder.describe(totals[closing] ?? []))") }
        }
    }

    /// Ten notes with mathematics on the page the test looks at, all open.
    private static func addCards() {
        let doc = reader.document!, page = doc.page(at: doc.pageCount / 2)!
        if Comments.onPage(page).count < 10, let text = page.selection(for: page.bounds(for: .cropBox)) {
            let lines = text.selectionsByLine().filter { ($0.string ?? "").count > 25 }
            for k in 0..<10 where !lines.isEmpty {
                guard let a = Comments.makeHighlight(for: lines[k * lines.count / 10], on: page, color: NoteColor.allCases[k % NoteColor.allCases.count]) else { continue }
                a.contents = "Note \(k + 1): the sum $\\sum_{n\\ge1} \\frac{\\mu(n)}{n^s} = \\frac1{\\zeta(s)}$ converges for $\\Re s > 1$, and so $$\\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt\\pi}2.$$"
                page.addAnnotation(a)
            }
        }
        wc.openAll(nil)
    }

    /// What stands on screen after every pass of the run loop that changed it, and every screen refresh.
    @MainActor final class Recorder: NSObject {
        struct Sample { var t, width, zoom, left, right, line: Double }
        struct Summary { var ms, margin, centre, mean, line: Double; var refreshes, still, late: Int; var busy, longest: Double; var layers: Double }

        private let reader: ReaderView, scroll: NSScrollView, side: NSView
        private var samples: [Sample] = [], ticks: [Double] = [], passes: [(Double, Double)] = []
        private var link: CADisplayLink!, observers: [CFRunLoopObserver] = [], t0 = CACurrentMediaTime(), woke: Double?
        private let page: PDFPage, point: CGPoint
        private var layers = 0.0

        init(reader: ReaderView, scroll: NSScrollView, side: NSView) {
            self.reader = reader; self.scroll = scroll; self.side = side
            let at = CGPoint(x: reader.clearRect.midX, y: reader.isFlipped ? reader.clearRect.minY + 1 : reader.clearRect.maxY - 1)
            page = reader.page(for: at, nearest: true)!; point = reader.convert(at, to: page)
            super.init()
            samples = [now()]
            link = (reader.window?.screen ?? NSScreen.screens[0]).displayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            // Work is from waking to the last thing before waiting; what shows is read after Core Animation's commit (order 2000000).
            add([.afterWaiting, .entry], .min) { [weak self] in if self?.woke == nil { self?.woke = self?.time } }
            add([.beforeWaiting, .exit], 2_000_001) { [weak self] in self?.note() }
            add([.beforeWaiting, .exit], .max) { [weak self] in
                guard let self, let w = self.woke else { return }
                self.passes.append((w, self.time - w)); self.woke = nil
            }
        }
        private var time: Double { (CACurrentMediaTime() - t0) * 1000 }
        private func add(_ a: CFRunLoopActivity, _ order: CFIndex, _ f: @escaping @MainActor () -> Void) {
            let o = CFRunLoopObserverCreateWithHandler(nil, a.rawValue, true, order) { _, _ in MainActor.assumeIsolated(f) }!
            CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes); observers.append(o)
        }
        private func now() -> Sample {
            let clip = scroll.contentView, v = reader.convert(clip.bounds, from: clip), p = reader.convert(page.bounds(for: reader.displayBox), from: page)
            let c = reader.clearRect, q = reader.convert(point, from: page).y, line = reader.isFlipped ? q - c.minY - 1 : c.maxY - 1 - q
            return Sample(t: time, width: reader.bounds.width, zoom: reader.scaleFactor, left: p.minX - v.minX, right: v.maxX - p.maxX, line: line)
        }
        private func note() {
            let s = now(), l = samples.last!
            if abs(s.width - l.width) > 0.05 || abs(s.zoom - l.zoom) > 0.0001 || abs(s.left - l.left) > 0.05 || abs(s.right - l.right) > 0.05 || abs(s.line - l.line) > 0.05 { samples.append(s) }
        }
        @objc private func tick() {
            ticks.append(time)
            // Whether the screen shows something other than these numbers (an animation run by the render server).
            if let l = reader.layer, let p = l.presentation() { layers = max(layers, abs(p.frame.minX - l.frame.minX), abs(p.frame.width - l.frame.width)) }
        }
        /// The margin that belongs to a width: on the line between the margins at rest before and after.
        private func share(_ s: Sample) -> Double { let a = samples.first!, z = samples.last!; return abs(z.width - a.width) < 1 ? 1 : (s.width - a.width) / (z.width - a.width) }
        private func off(_ s: Sample) -> (Double, Double) {
            let a = samples.first!, z = samples.last!, k = share(s)
            return (s.left - a.left - k * (z.left - a.left), s.right - a.right - k * (z.right - a.right))
        }
        func stop() -> Summary {
            link.invalidate(); observers.forEach(CFRunLoopObserverInvalidate)
            guard samples.count > 1 else { return Summary(ms: 0, margin: 0, centre: 0, mean: 0, line: 0, refreshes: 0, still: 0, late: 0, busy: 0, longest: 0, layers: 0) }
            let from = samples[1].t, to = samples.last!.t
            let offs = samples.map(off), during = ticks.filter { $0 >= from - 1 && $0 <= to + 1 }
            var still = 0, late = 0
            let period = 1000 / Double(max(reader.window?.screen?.maximumFramesPerSecond ?? 60, 1))
            for (a, b) in zip(during, during.dropFirst()) {
                if b - a > period * 1.5 { late += Int(((b - a) / period).rounded()) - 1 }
                if !samples.contains(where: { $0.t > a && $0.t <= b }) { still += 1 }
            }
            let work = passes.filter { $0.0 + $0.1 >= from - 20 && $0.0 <= to }.map(\.1)
            return Summary(ms: to - from, margin: offs.map { max(abs($0.0), abs($0.1)) }.max()!, centre: offs.map { abs($0.0 - $0.1) / 2 }.max()!,
                           mean: offs.map { (abs($0.0) + abs($0.1)) / 2 }.reduce(0, +) / Double(offs.count), line: samples.map { abs($0.line) }.max()!,
                           refreshes: during.count, still: still, late: late, busy: work.reduce(0, +), longest: work.max() ?? 0, layers: layers)
        }
        static func describe(_ all: [Summary]) -> String {
            guard !all.isEmpty else { return "nothing" }
            func mean(_ k: KeyPath<Summary, Double>) -> Double { all.map { $0[keyPath: k] }.reduce(0, +) / Double(all.count) }
            func most(_ k: KeyPath<Summary, Double>) -> Double { all.map { $0[keyPath: k] }.max()! }
            func sum(_ k: KeyPath<Summary, Int>) -> Int { all.map { $0[keyPath: k] }.reduce(0, +) }
            return String(format: "%.0f ms | margin off by up to %.1f pt, %.1f on average; off centre %.1f; line off %.1f | %d refreshes: %d showed nothing new, %d late | main thread busy %.0f ms, longest %.0f | layers differ %.1f",
                          mean(\.ms), most(\.margin), mean(\.mean), most(\.centre), most(\.line), sum(\.refreshes), sum(\.still), sum(\.late), mean(\.busy), most(\.longest), most(\.layers))
        }
        func printAll() {
            print("   ms  width  done%   zoom  done%    left  right   off: left  right   line   work ms")
            let a = samples.first!, z = samples.last!
            for s in samples {
                let o = off(s), zoomed = abs(z.zoom - a.zoom) < 0.001 ? 0 : (s.zoom - a.zoom) / (z.zoom - a.zoom)
                let work = passes.last { $0.0 <= s.t }.map(\.1) ?? 0
                print(String(format: "%5.0f %6.1f %5.0f%% %7.4f %5.0f%% %7.1f %6.1f %11.1f %6.1f %6.1f %8.1f", s.t, s.width, share(s) * 100, s.zoom, zoomed * 100, s.left, s.right, o.0, o.1, s.line, work))
            }
        }
    }
}
