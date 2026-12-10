import Foundation

/// Parses the LaTeX-flavoured text of a comment into paragraphs of text and
/// math. Text mode understands the everyday subset people actually type in a
/// margin note: inline/display math, \emph, \textbf, \textit, lists, quotes,
/// dashes, escapes and comments. Everything inside math goes to MathJax.
enum TextStyle: Hashable {
    case regular, italic, bold, boldItalic, mono

    func adding(bold b: Bool = false, italic i: Bool = false) -> TextStyle {
        let isBold = b || self == .bold || self == .boldItalic
        let isItalic = i || self == .italic || self == .boldItalic
        switch (isBold, isItalic) {
        case (true, true): return .boldItalic
        case (true, false): return .bold
        case (false, true): return .italic
        default: return .regular
        }
    }

    var toggledItalic: TextStyle {
        switch self {
        case .italic: return .regular
        case .boldItalic: return .bold
        case .bold: return .boldItalic
        default: return .italic
        }
    }
}

enum Inline: Equatable {
    case text(String, TextStyle)
    case math(String)
}

enum Block: Equatable {
    case paragraph([Inline], indent: Int, label: String?)
    case display(String)
}

struct NoteParser {
    /// Commands that define macros. They are lifted out of the note and
    /// applied to all of its formulas (like a tiny local preamble).
    static let definitionCommands = ["\\newcommand", "\\renewcommand", "\\providecommand", "\\def",
                                     "\\DeclareMathOperator", "\\let", "\\newenvironment", "\\renewenvironment"]

    static let displayEnvironments: Set<String> = [
        "equation", "equation*", "align", "align*", "gather", "gather*", "multline", "multline*",
        "flalign", "flalign*", "alignat", "alignat*", "eqnarray", "eqnarray*", "displaymath", "math", "CD",
    ]

    private let s: [Character]
    private var i = 0
    private(set) var blocks: [Block] = []
    private(set) var definitions = ""

    private var inlines: [Inline] = []
    private var styleStack: [TextStyle] = [.regular]
    private var listStack: [(ordered: Bool, counter: Int)] = []
    private var pendingLabel: String?

    static func parse(_ source: String) -> (blocks: [Block], definitions: String) {
        var p = NoteParser(source)
        p.run()
        return (p.blocks, p.definitions)
    }

    private init(_ source: String) {
        s = Array(source.replacingOccurrences(of: "\r\n", with: "\n"))
    }

    private var style: TextStyle { styleStack.last ?? .regular }

    private func peek(_ k: Int = 0) -> Character? { i + k < s.count ? s[i + k] : nil }

    private func starts(with str: String) -> Bool {
        var k = i
        for c in str { guard k < s.count, s[k] == c else { return false }; k += 1 }
        return true
    }

    private mutating func emitText(_ t: String) {
        guard !t.isEmpty else { return }
        if case .text(let prev, let st)? = inlines.last, st == style {
            inlines[inlines.count - 1] = .text(prev + t, st)
        } else {
            inlines.append(.text(t, style))
        }
    }

    private mutating func endParagraph() {
        // Trim surrounding whitespace of the paragraph.
        while case .text(let t, let st)? = inlines.first {
            let trimmed = String(t.drop(while: { $0 == " " }))
            if trimmed.isEmpty { inlines.removeFirst() } else { inlines[0] = .text(trimmed, st); break }
        }
        while case .text(let t, let st)? = inlines.last {
            var trimmed = t
            while trimmed.last == " " { trimmed.removeLast() }
            if trimmed.isEmpty { inlines.removeLast() } else { inlines[inlines.count - 1] = .text(trimmed, st); break }
        }
        if !inlines.isEmpty || pendingLabel != nil {
            blocks.append(.paragraph(inlines, indent: listStack.count, label: pendingLabel))
        }
        inlines = []
        pendingLabel = nil
    }

    /// Reads a balanced {...} group starting at the current "{".
    private mutating func readGroup() -> String? {
        guard peek() == "{" else { return nil }
        var depth = 0
        var out = ""
        while i < s.count {
            let c = s[i]
            if c == "\\", i + 1 < s.count { out.append(c); out.append(s[i + 1]); i += 2; continue }
            if c == "{" { depth += 1; if depth == 1 { i += 1; continue } }
            if c == "}" { depth -= 1; if depth == 0 { i += 1; return out } }
            out.append(c); i += 1
        }
        return out
    }

    private mutating func skipSpaces() {
        while let c = peek(), c == " " || c == "\t" { i += 1 }
    }

    private mutating func readCommandName() -> String {
        // At a backslash.
        var name = "\\"
        i += 1
        guard let c = peek() else { return name }
        if c.isLetter {
            while let d = peek(), d.isLetter || d == "@" { name.append(d); i += 1 }
            if peek() == "*" { name.append("*"); i += 1 }
        } else {
            name.append(c); i += 1
        }
        return name
    }

    /// Reads math until `terminator`, honouring escapes and braces.
    private mutating func readMath(until terminator: String) -> String {
        var out = ""
        var depth = 0
        while i < s.count {
            if depth == 0 && starts(with: terminator) { i += terminator.count; return out }
            let c = s[i]
            if c == "\\", i + 1 < s.count { out.append(c); out.append(s[i + 1]); i += 2; continue }
            if c == "{" { depth += 1 } else if c == "}" { depth = max(0, depth - 1) }
            out.append(c); i += 1
        }
        return out
    }

    /// Lifts a definition like \newcommand{\R}{\mathbb R} out of the text.
    private mutating func readDefinition(_ name: String) -> String {
        var out = name
        func take(_ c: Character) { out.append(c); i += 1 }
        switch name {
        case "\\def":
            // \def\foo#1{...}
            while let c = peek(), c != "{" { take(c) }
            if let g = readGroup() { out += "{\(g)}" }
        case "\\let":
            // \let\a\b or \let\a=\b
            skipSpaces()
            if peek() == "\\" { out += readCommandName() }
            skipSpaces()
            if peek() == "=" { take("=") }
            skipSpaces()
            if peek() == "\\" { out += readCommandName() } else if let c = peek() { take(c) }
        default:
            // Up to: {name}[n][default]{body} (environments take two bodies).
            let bodies = name.contains("environment") ? 2 : 1
            var groups = 0
            skipSpaces()
            if peek() == "*" { take("*") }
            while i < s.count, groups < 1 + bodies {
                skipSpaces()
                if peek() == "{" {
                    out += "{\(readGroup() ?? "")}"; groups += 1
                } else if peek() == "[" {
                    while let c = peek(), c != "]" { take(c) }
                    if peek() == "]" { take("]") }
                } else if peek() == "\\" && groups == 0 {
                    out += "{\(readCommandName())}"; groups += 1
                } else { break }
            }
        }
        return out
    }

    private mutating func run() {
        while i < s.count {
            let c = s[i]
            switch c {
            case "%":
                while let d = peek(), d != "\n" { i += 1 }
                i += 1
                // A comment eats the newline and leading spaces of the next line.
                skipSpaces()
            case "\n":
                // Blank line => new paragraph; single newline => space.
                var k = i + 1
                while k < s.count, s[k] == " " || s[k] == "\t" { k += 1 }
                if k < s.count, s[k] == "\n" {
                    endParagraph()
                    while let d = peek(), d == "\n" || d == " " || d == "\t" { i += 1 }
                } else {
                    emitText(" "); i += 1
                }
            case "$":
                if peek(1) == "$" {
                    i += 2
                    let m = readMath(until: "$$")
                    endParagraph(); blocks.append(.display(m))
                } else {
                    i += 1
                    inlines.append(.math(readMath(until: "$")))
                }
            case "{":
                styleStack.append(style); i += 1
            case "}":
                if styleStack.count > 1 { styleStack.removeLast() }
                i += 1
            case "~":
                emitText("\u{00A0}"); i += 1
            case "-":
                if starts(with: "---") { emitText("\u{2014}"); i += 3 }
                else if starts(with: "--") { emitText("\u{2013}"); i += 2 }
                else { emitText("-"); i += 1 }
            case "`":
                if starts(with: "``") { emitText("\u{201C}"); i += 2 } else { emitText("\u{2018}"); i += 1 }
            case "'":
                if starts(with: "''") { emitText("\u{201D}"); i += 2 } else { emitText("\u{2019}"); i += 1 }
            case "\\":
                handleCommand()
            case " ", "\t":
                if case .text(let t, _)? = inlines.last, t.last == " " { } else { emitText(" ") }
                i += 1
            default:
                emitText(String(c)); i += 1
            }
        }
        endParagraph()
    }

    private mutating func handleCommand() {
        if starts(with: "\\(") { i += 2; inlines.append(.math(readMath(until: "\\)"))); return }
        if starts(with: "\\[") { i += 2; let m = readMath(until: "\\]"); endParagraph(); blocks.append(.display(m)); return }
        if starts(with: "\\\\") {
            i += 2
            if peek() == "[" { while let c = peek(), c != "]" { i += 1 }; i += 1 }
            endParagraph(); return
        }
        let name = readCommandName()
        switch name {
        case "\\emph":
            if let g = readGroupAfterSpaces() { withStyle(style.toggledItalic, g) }
        case "\\textit", "\\textsl", "\\itshape", "\\it", "\\em":
            if peek() == "{" || name.hasPrefix("\\text") {
                if let g = readGroupAfterSpaces() { withStyle(style.adding(italic: true), g) }
            } else { replaceTopStyle(name == "\\em" ? style.toggledItalic : style.adding(italic: true)) }
        case "\\textbf", "\\bfseries", "\\bf":
            if name == "\\textbf" {
                if let g = readGroupAfterSpaces() { withStyle(style.adding(bold: true), g) }
            } else { replaceTopStyle(style.adding(bold: true)) }
        case "\\texttt", "\\verb":
            if let g = readGroupAfterSpaces() { withStyle(.mono, g) }
        case "\\textrm", "\\textup", "\\textnormal", "\\text", "\\mbox", "\\textsc", "\\underline", "\\textsf":
            if let g = readGroupAfterSpaces() { withStyle(style, g) }
        case "\\begin":
            guard let env = readGroupAfterSpaces() else { return }
            beginEnvironment(env)
        case "\\end":
            guard let env = readGroupAfterSpaces() else { return }
            if env == "itemize" || env == "enumerate" || env == "description" {
                endParagraph()
                if !listStack.isEmpty { listStack.removeLast() }
            } else if ["proof", "quote", "quotation", "center", "flushleft", "flushright"].contains(env) {
                if env == "proof" { emitText("\u{00A0}\u{25A1}") }
                endParagraph()
            } else if ["theorem", "lemma", "proposition", "corollary", "definition", "remark", "example",
                       "claim", "conjecture"].contains(env) {
                endParagraph()
                replaceTopStyle(.regular)
            }
        case "\\item":
            endParagraph()
            var label = "\u{2022}"
            if peek() == "[" {
                i += 1
                var custom = ""
                while let c = peek(), c != "]" { custom.append(c); i += 1 }
                i += 1
                label = custom
            } else if var top = listStack.last, top.ordered {
                top.counter += 1
                listStack[listStack.count - 1] = top
                label = "\(top.counter)."
            } else if listStack.count >= 2 {
                label = "\u{2013}"
            }
            pendingLabel = label
            skipSpaces()
        case "\\par":
            endParagraph()
        case "\\newline", "\\linebreak":
            endParagraph()
        case "\\ldots", "\\dots", "\\textellipsis": emitText("\u{2026}")
        case "\\LaTeX": emitText("LaTeX")
        case "\\TeX": emitText("TeX")
        case "\\qed", "\\qedsymbol": emitText("\u{00A0}\u{25A1}")
        case "\\S": emitText("\u{00A7}")
        case "\\P": emitText("\u{00B6}")
        case "\\dag": emitText("\u{2020}")
        case "\\ddag": emitText("\u{2021}")
        case "\\copyright": emitText("\u{00A9}")
        case "\\textbackslash": emitText("\\")
        case "\\quad": emitText("\u{2003}")
        case "\\qquad": emitText("\u{2003}\u{2003}")
        case "\\,", "\\;", "\\:", "\\thinspace": emitText("\u{2009}")
        case "\\ ", "\\space": emitText(" ")
        case "\\-", "\\/", "\\noindent", "\\indent", "\\centering", "\\smallskip", "\\medskip", "\\bigskip",
             "\\normalfont", "\\rmfamily", "\\upshape", "\\mdseries", "\\label":
            if name == "\\label" { _ = readGroupAfterSpaces() }
            if name == "\\normalfont" || name == "\\rmfamily" || name == "\\upshape" { replaceTopStyle(.regular) }
        case "\\%", "\\&", "\\$", "\\#", "\\_", "\\{", "\\}":
            emitText(String(name.dropFirst()))
        case "\\cite", "\\ref", "\\eqref", "\\url", "\\href":
            let arg = readGroupAfterSpaces() ?? ""
            switch name {
            case "\\cite": emitText("[\(arg)]")
            case "\\eqref": emitText("(\(arg))")
            case "\\href": withStyle(style, readGroupAfterSpaces() ?? arg)
            default: emitText(arg)
            }
        default:
            if NoteParser.definitionCommands.contains(name) {
                definitions += readDefinition(name) + "\n"
            } else {
                // Unknown in text mode: most likely a math macro typed outside $…$
                // (e.g. \alpha). Typeset it as math rather than showing junk.
                var cmd = name
                while peek() == "{" { cmd += "{\(readGroup() ?? "")}" }
                inlines.append(.math(cmd))
            }
        }
    }

    private mutating func readGroupAfterSpaces() -> String? {
        skipSpaces()
        return readGroup()
    }

    private mutating func replaceTopStyle(_ st: TextStyle) {
        styleStack[styleStack.count - 1] = st
    }

    /// Parses a group's contents in a nested style (contents may include math).
    private mutating func withStyle(_ st: TextStyle, _ content: String) {
        var sub = NoteParser(content)
        sub.styleStack = [st]
        sub.run()
        definitions += sub.definitions
        for (n, b) in sub.blocks.enumerated() {
            switch b {
            case .paragraph(let ins, _, _):
                if n > 0 { endParagraph() }
                for x in ins {
                    if case .text(let t, let st2) = x, case .text(let prev, let st3)? = inlines.last, st2 == st3 {
                        inlines[inlines.count - 1] = .text(prev + t, st3)
                    } else { inlines.append(x) }
                }
            case .display(let m):
                endParagraph(); blocks.append(.display(m))
            }
        }
    }

    private mutating func beginEnvironment(_ env: String) {
        if NoteParser.displayEnvironments.contains(env) {
            let body = readMath(until: "\\end{\(env)}")
            endParagraph()
            if env == "displaymath" || env == "math" {
                blocks.append(.display(body))
            } else {
                blocks.append(.display("\\begin{\(env)}\(body)\\end{\(env)}"))
            }
            return
        }
        switch env {
        case "itemize", "description":
            endParagraph(); listStack.append((false, 0))
        case "enumerate":
            endParagraph(); listStack.append((true, 0))
        case "proof":
            endParagraph()
            inlines.append(.text("Proof.", .italic))
            emitText(" ")
        case "theorem", "lemma", "proposition", "corollary", "definition", "remark", "example", "claim", "conjecture":
            endParagraph()
            inlines.append(.text(env.prefix(1).uppercased() + env.dropFirst() + ".", .bold))
            emitText(" ")
            // Statement body is italic for theorem-like environments.
            if ["theorem", "lemma", "proposition", "corollary", "claim", "conjecture"].contains(env) {
                replaceTopStyle(.italic)
            }
        default:
            endParagraph()
        }
    }
}
