import AppKit
import PDFKit
import QuartzCore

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
        if LaTeXTextView.isCommandPeriod(event) { onRevert?(); return }
        if event.characters == "$", selectedRange().length > 0 {
            let r = selectedRange()
            let s = (string as NSString).substring(with: r)
            insertText("$\(s)$", replacementRange: r)
            return
        }
        super.keyDown(with: event)
        if let c = event.characters, c.count == 1, c.first!.isLetter, !completing { offerCompletion() }
    }

    /// ⌘. never reaches `keyDown` in the key window: AppKit offers it as a key equivalent, then turns
    /// it into Cancel, which a text view does not answer (it beeps). So it is taken here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        if LaTeXTextView.isCommandPeriod(event) { onRevert?(); return true }
        // ⌘↑ and ⌘↓ (with ⇧, selecting) go to the start and end of the text; the menu would take them
        // for First Page and Last Page.
        if event.type == .keyDown, event.keyCode == 125 || event.keyCode == 126,
           event.modifierFlags.intersection([.command, .option, .control]) == .command {
            interpretKeyEvents([event])
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Under a Chinese input method the key without ⌘ is "。", and only `characters` says ".".
    private static func isCommandPeriod(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.contains(.command) else { return false }
        let period: Set<String> = [".", "。"]
        return period.contains(event.characters ?? "") || period.contains(event.charactersIgnoringModifiers ?? "")
    }

    // MARK: Text replacement

    /// System text replacements ("etale" to "étale") apply to prose only: never to math, where
    /// "(c)" would become "©", nor to a command's name or a label.
    override func handleTextCheckingResults(_ results: [NSTextCheckingResult], forRange range: NSRange,
                                            types checkingTypes: NSTextCheckingTypes,
                                            options: [NSSpellChecker.OptionKey: Any] = [:],
                                            orthography: NSOrthography, wordCount: Int) {
        typedSinceCheck = false
        let kept = results.filter { $0.resultType != .replacement || LaTeXTextView.isProse($0.range, in: string) }
        super.handleTextCheckingResults(kept, forRange: range, types: checkingTypes, options: options,
                                        orthography: orthography, wordCount: wordCount)
    }

    /// Something was typed that AppKit has not checked yet. Undoing a replacement is not typing, so
    /// a word put back with ⌘Z stays.
    private var typedSinceCheck = false

    override func insertText(_ string: Any, replacementRange: NSRange) {
        typedSinceCheck = true
        super.insertText(string, replacementRange: replacementRange)
    }

    /// AppKit replaces a word a moment after it is typed; the last word of a note finished at once
    /// with ⌘↩ is replaced here.
    func replaceLastWord() {
        let caret = selectedRange()
        guard typedSinceCheck, isAutomaticTextReplacementEnabled, caret.length == 0, caret.location > 0 else { return }
        let found = NSSpellChecker.shared.check(string, range: NSRange(location: 0, length: (string as NSString).length),
                                                types: NSTextCheckingResult.CheckingType.replacement.rawValue,
                                                options: nil, inSpellDocumentWithTag: spellCheckerDocumentTag,
                                                orthography: nil, wordCount: nil)
        guard let r = found.first(where: { NSMaxRange($0.range) == caret.location }), let new = r.replacementString,
              LaTeXTextView.isProse(r.range, in: string) else { return }
        insertText(new, replacementRange: r.range)
    }

    private static let delimiters = try! NSRegularExpression(pattern:
        #"(?<!\\)\$\$?|\\[\[\]()]|\\(?:begin|end)\{(?:equation|align|gather|multline|CD)\*?\}"#)
    private static let names = try! NSRegularExpression(pattern:
        #"\\(?:begin|end|label|ref|eqref|cite|url|href)\{[^}]*\}?|\\[A-Za-z@]+\*?"#)

    /// Whether a range of a note's source is plain text: not math, nor a command's name or label.
    static func isProse(_ range: NSRange, in source: String) -> Bool {
        let ns = source as NSString
        let before = NSRange(location: 0, length: range.location)
        var closing: String?   // what ends the math the range is in
        for m in delimiters.matches(in: source, range: before) {
            let d = ns.substring(with: m.range)
            if let end = closing { if d == end { closing = nil }; continue }
            switch d {
            case "$", "$$": closing = d
            case "\\(": closing = "\\)"
            case "\\[": closing = "\\]"
            default: if d.hasPrefix("\\begin") { closing = d.replacingOccurrences(of: "\\begin", with: "\\end") }
            }
        }
        if closing != nil { return false }
        return !names.matches(in: source, range: NSRange(location: 0, length: ns.length))
            .contains { NSIntersectionRange($0.range, range).length > 0 }
    }

    // MARK: Completion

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
