import Foundation
import PDFKit

// References in books and papers without links: "(6.7)", "(II, Ex. 5.3)", "Theorem 3.1".
// An index of where numbered items are stated is built from the text layer in the background;
// ⌘-click on a reference jumps there. A wrong jump is worse than none: anything ambiguous,
// citing another work, or not fully understood is refused.

enum RefNS: Hashable { case statement, exercise, equation }

struct RefKey: Hashable {
    let scope: String?     // chapter id ("I"…"V", "A"…) when numbers restart per chapter
    let ns: RefNS
    let number: String     // normalized: "5.2A", "1.1.3"
}

struct RefTarget {
    let key: RefKey
    let kind: String
    let pageIndex: Int
    let labelRange: NSRange   // in page.string
    /// A printed page ("p. 45", a page number in the contents): the top of that page, no label.
    var isPage: Bool { kind == "Page" }
    static func page(_ printed: String, at index: Int) -> RefTarget {
        RefTarget(key: RefKey(scope: nil, ns: .statement, number: printed), kind: "Page", pageIndex: index,
                  labelRange: NSRange(location: 0, length: 0))
    }
}

enum RefResolution {
    case target(RefTarget)
    case selfDefinition
    case refused(String)
}

struct RefToken {
    let pageIndex: Int
    let range: NSRange
    let text: String
    let resolution: RefResolution
    var target: RefTarget? { if case .target(let t) = resolution { return t } else { return nil } }
}

final class RefIndex: @unchecked Sendable {   // immutable once built
    let chapters: [(id: String, title: String, firstPage: Int)]
    let pageChapter: [String?]
    let chapterRelative: Bool
    let bareNS: RefNS
    let targets: [RefKey: [RefTarget]]
    /// Items whose label names its chapter ("Proposition II.3."), by that chapter whatever chapters were found.
    let explicitTargets: [RefKey: [RefTarget]]
    let labelRanges: [Int: [NSRange]]
    /// Equation labels that are targets, per page: "(5.1)" there is the label itself, not a reference.
    let equationRanges: [Int: [NSRange]]
    /// Definitions, remarks and theorems are counted apart: a kind word must match its target's family.
    let kindChecked: Bool
    /// Bare numbers that are both a located equation and a statement in a one-counter document.
    let ambiguousBare: Set<String>
    /// Theorems, lemmas, propositions… numbered apart (Matsumura: "Lemma 22.2" is §22's second
    /// lemma, not Theorem 22.2): a kind word must name its target's very kind. Set once, by `build`.
    private(set) var exactKinds = false
    /// Sections and chapters from the document's outline, by number ("9.1", "II.4", "3"), with the
    /// outline's top-level entry each lies in; and, for each page, the top-level entry it lies in.
    private(set) var sectionTargets: [String: [(target: RefTarget, top: Int)]] = [:]
    private(set) var topOfPage: [Int] = []
    /// The outline's top-level entry for a chapter id ("II" for "Chapter II. Schemes").
    private(set) var topOfChapter: [String: Int] = [:]
    /// Statements numbered "I-27" (Eisenbud–Harris: "Definition I-27.", one counter per chapter
    /// for every kind), by that number. Set once, by `build`.
    private(set) var dashTargets: [String: RefTarget] = [:]
    /// Bibliography entries ("[Har77] R. Hartshorne…", "[1] …") by key, for citations. Set once, by `build`.
    private(set) var citeTargets: [String: RefTarget] = [:]
    /// Where printed page numbers and sections came from, for View ▸ Show Detected References.
    private(set) var pagesSource = "none"
    private(set) var sectionsSource = "none"
    /// Printed page numbers ("45", "ix") and the page each is printed on. Set once, by `build`.
    private(set) var printedPages: [String: Int] = [:]
    /// Page numbers on contents and index pages, and the contents' titles beside them, found by
    /// where they stand on the page. Set once, by `build`.
    private(set) var listingTokens: [Int: [RefToken]] = [:]
    /// "(II, §6)", "(1, §1)": the chapter just before a section sign.
    private static let chapterComma = re(#"[(\[{][ \t]*("# + roman + #"|[IVX]{1,5}|\d{1,2})[ \t]*,[ \t]*$"#)

    /// "thm." → "theorem", "Lemmas" → "lemma": the kind a word names, for comparing.
    static func kindRoot(_ k: String) -> String {
        let l = k.lowercased()
        for (p, r) in [("thm", "theorem"), ("theo", "theorem"), ("prop", "proposition"), ("lem", "lemma"), ("cor", "corollary"),
                       ("def", "definition"), ("exer", "exercise"), ("exam", "example"), ("rem", "remark"), ("conj", "conjecture"),
                       ("constr", "construction"), ("notat", "notation"), ("prob", "problem"), ("algo", "algorithm"), ("appl", "application")]
            where l.hasPrefix(p) {
            return r
        }
        return l
    }
    private let chapterIDs: Set<String>

    var statementCount: Int { targets.values.reduce(0) { $0 + $1.filter { $0.key.ns == .statement }.count } }

    // MARK: Patterns

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }
    private static let chapterHead = re(#"^[ \t]*(CHAPTER|Chapter|APPENDIX|Appendix)[ \t]+([IVX]{1,4}|\d{1,2}|[A-H])[ \t]*$"#)
    private static let contentsHead = re(#"^\s*(Table of )?Contents\b"#)
    private static let backHead = re(#"^(Bibliography|References|Index|Results from Algebra|Index of Notation|List of Symbols|Notes on (?:the )?Exercises|Answers(?: to (?:Selected )?Exercises)?|Hints(?: to Exercises)?|Solutions(?: to (?:Selected )?Exercises)?|List of Notation)\s*$"#)
    private static let kinds = "Theorem|Proposition-Definition|Proposition|Lemma|Corollary|Examples?|Remarks?|Notation|Caution|Conjecture|Claim|Definition|Exercise|Problem|Fact|Construction|Question|THEOREM|PROPOSITION|LEMMA|COROLLARY|REMARK|EXAMPLE|DEFINITION"
    private static let label = re(#"(?m)^[ \t]*(?:\(\d{1,2}\.[A-Z]\)[ \t]*)?("# + kinds + #")[ \t]+(?:\([ \t]?)?([0-9lIO]{1,2}(?:[ \t]?\.[ \t]?[0-9lIO]{1,2}){1,3}(?:\.?[A-Z])?)(?![\d.]*\d)([ \t]?\))?(?=[ \t]*(?:\.(?=\s|$)|:|$)|[ \t]+(?:[A-Z]|\([ \t]?(?!(?:[a-h]|i{1,3}|iv|vi{0,3}|ix|x)\))(?:[A-Z\[]|[a-z]{2,})|\(?(?:i|a|1)\)[ \t]+[A-Z]|\[[A-Z][^\]\n]{0,60}\]))"#)
    /// Where a `label` match's number ends, past its closing bracket ("THEOREM (1.2)." in Mori);
    /// nil when the brackets do not pair.
    private static func labelEnd(_ m: NSTextCheckingResult, in s: NSString) -> Int? {
        let num = m.range(at: 2), close = m.range(at: 3)
        var i = num.location - 1
        while i >= 0, s.character(at: i) == 0x20 || s.character(at: i) == 0x09 { i -= 1 }
        let opened = i >= 0 && s.character(at: i) == 0x28
        guard opened == (close.location != NSNotFound) else { return nil }
        return opened ? close.location + close.length : num.location + num.length
    }
    /// "Proposition II.3.", "Theorem IV.13 (Castelnuovo).": the chapter in the label itself (Beauville).
    private static let labelRoman = re(#"(?m)^[ \t]*("# + kinds + #")[ \t]+([IVX]{1,5})\.[ \t]?(\d{1,3}(?:\.\d{1,3})?)(?![\d.]*\d)(?=[ \t]*(?:\.(?=\s|$)|:|$)|[ \t]+(?:[A-Z]|\([ \t]?(?!(?:[a-h]|i{1,3}|iv|vi{0,3}|ix|x)\))(?:[A-Z\[]|[a-z]{2,})|\(?(?:i|a|1)\)[ \t]+[A-Z]|\[[A-Z][^\]\n]{0,60}\]))"#)
    /// "VI.15", "Theorem IV.13", "III.11(ii)", "(VIII.11.5a)": a chapter in Roman numerals and its item.
    private static let romanRef = re(#"(?<![A-Za-z.\-])(?:\b((?i:Theorems?|Propositions?|Lemmas?|Corollar(?:y|ies)|Examples?|Remarks?|Exercises?|Definitions?|Thm\.|Prop\.|Cor\.|Lem\.))[ \t]+)?\b([IVX]{1,5}|Il|Ill)\.[ \t]?(\d{1,3}(?:\.\d{1,3}){0,2})([a-d])?(?![\d.]*\d)(?![A-Za-z])(?![ \t]\d)"#)
    /// Not a reference to a chapter's item: "Figure II.3", "Part II.1", "SGA IV.3", "p. II.4".
    private static let romanRefBefore = re(#"(?:Fig(?:ure)?s?\.?|Tables?|Parts?|Vol\.?|pp?\.|EGA|SGA|Chap(?:ter)?\.?|Sections?|§)\s*$"#)
    /// "Section 9.1", "§3.2", "Sections 4 and 5", "Chapter 3": a section of this book.
    private static let sectionRef = re(#"\b(?:(?:Sub)?Sections?|Sect\.|Chapters?|Ch\.)[ \t]*\n?[ \t]*((?:[IVX]{1,5}|\d{1,2})(?:\.\d{1,2}){0,3})(?![A-Za-z\d])(?!\.\d)((?:\s*(?:,|and|or)\s+(?:[IVX]{1,5}|\d{1,2})(?:\.\d{1,2}){0,3}(?![A-Za-z\d]))*)|\b(?:sub)?sections?[ \t]*\n?[ \t]*(\d{1,2}(?:\.\d{1,2}){1,3})(?![A-Za-z\d])(?!\.\d)|(?:^|(?<=[\s(\[,;:]))§§?[ \t]*((?:[IVX]{1,5}\.)?\d{1,2}(?:\.\d{1,2}){0,3})(?![A-Za-z\d])"#)
    private static let sectionListNumber = re(#"(?<![A-Za-z])(?:[IVX]{1,5}|\d{1,2})(?:\.\d{1,2}){0,3}(?![A-Za-z\d])"#)
    private static let sectionEntry = re(#"^\s*(?:§\s*|Chapter\s+|Section\s+)?((?:[IVX]{1,5}|\d{1,2})(?:\.\d{1,2}){0,3})\.?(?:\s+|$)"#)
    /// "(1.1) Lemma.", "(4.2) Porteous' Formula.": the number first, in parentheses (ACGH and other older books).
    private static let labelFirst = re(#"(?m)^[ \t]*\([ \t]?([0-9lIO]{1,2}[ \t]?\.[ \t]?[0-9lIO]{1,2})[ \t]?\)[ \t]+((?:[A-Z][\w'’\-]*[ \t]+){0,3}(?:"# + kinds + #"|Formula|Principle|Criterion|Inequality|Hypothesis))(?:\.(?=\s|$)|[ \t]*\([A-Z][^()\n]{0,40}\)\.?(?=\s|$))"#)
    /// In such books displays share the counter: "(2.1)" at the start of a line, the formula set apart from it.
    private static let displayFirst = re(#"(?m)^[ \t]*\([ \t]?(\d{1,2}\.\d{1,2})[ \t]?\)(?=[ \t]|$)"#)
    /// Exercises lettered by batch: "A-1.", "D-5." (ACGH).
    private static let letterItem = re(#"(?m)^[ \t]*\*?[ \t]*([A-H])[ \t]?-[ \t]?([0-9lI]{1,2})\.(?=[ \t]|$)"#)
    private static let letterExercise = re(#"\b((?i:exercises?))(?:[ \t]+|[ \t]*\n[ \t]*)([A-H][ \t]?-[ \t]?\d{1,2})((?:\s*(?:,|and|or|through|to)\s+[A-H][ \t]?-[ \t]?\d{1,2})*)"#)
    private static let letterNum = re(#"[A-H][ \t]?-[ \t]?\d{1,2}"#)
    /// "… of Chapter II" after a reference (or a list of them) names its chapter.
    private static let chapterAfter = re(#"^\s*(?:of|in)\s+(?:Chapter|Appendix)\s+([IVX]{1,4}|Il|Ill|[A-H]|\d{1,2})\b"#)
    private static let groupChapterAfter = re(#"^(?:\s*(?:,|and|or|, and)\s*\([^()\n]{1,40}\))*\s*(?:of|in)\s+(?:Chapter|Appendix)\s+([IVX]{1,4}|Il|Ill|[A-H]|\d{1,2})\b"#)
    /// "(Section 6.4, formula (4.12))", "Chapter IV, (2.1)": the chapter is named just before.
    private static let chapterBefore = re(#"(?:Section|Sect\.|§)\s*(\d{1,2})\.\d{1,2}[,;]?\s*(?:formula|equation|eq\.|display)?\s*\(?\s*$|Chapter\s+([IVX]{1,4}|\d{1,2})[,;]?\s*(?:formula|equation|\(cf\.|\(see|cf\.|see)?\s*\(?\s*$"#)
    private static let groupCitedAfter = re(#"^\s*(?:of|in)\s+(?:\[|[A-Z][A-Za-z\-]+\s*\[)"#)
    private static let exerciseHead = re(#"(?mi)^[ \t]*(exercises|problems)(?:[ \t]+for[ \t]+§[ \t]*[\d.]+)?[ \t]*\.?[ \t]*$"#)
    private static let exerciseItem = re(#"(?m)^[ \t]*\*?[ \t]*([0-9lIO]{1,2}(?:[ \t]?\.[ \t]?[0-9lIO]{1,2}){1,2})(?![0-9lIO])\.?(?=[ \t])"#)
    private static let paragraph = re(#"(?m)^[ \t]*(\d{1,2}\.\d{1,2})\.[ \t]+[A-Z]"#)
    private static let equationStart = re(#"(?m)^[ \t]*\((\d{1,3}(?:\.\d{1,3}){1,2}[a-z]?)\)[ \t]"#)
    private static let equationEnd = re(#"(?m)[ \t]\((\d{1,3}(?:\.\d{1,3}){1,2}[a-z]?)\)[ \t]*$"#)
    /// An equation number at the start or end of a line, from the text alone (alone on its line counts too).
    private static let equationLabelText = re(#"(?m)^[ \t]*\((\d{1,3}(?:\.\d{1,3}){1,2}[a-z]?)\)(?=[ \t]|$)|[ \t]\((\d{1,3}(?:\.\d{1,3}){1,2}[a-z]?)\)[ \t]*$"#)
    /// The line before ends mid-sentence ("…described earlier in⏎Exercise 3.0.8. Hint:").
    private static let runOn = re(#"(?i)(?:^|[\s(])(?:in|of|by|see|from|to|with|using|earlier|cf\.?)\s*$"#)

    private static let roman = "I I I|III|Ill|II|Il|11|IV|V|I|1|l"
    private static let romanMap = ["I": "I", "1": "I", "l": "I", "II": "II", "Il": "II", "11": "II",
                                   "III": "III", "Ill": "III", "I I I": "III", "IV": "IV", "V": "V"]
    private static let seg = #"[0-9lIO](?: ?[0-9lIO])?"#
    static let num = #"\d(?: ?\d)?[ \t]?\.[ \t]?"# + seg + #"(?:[ \t]?\.[ \t]?"# + seg + #")?(?:\.?[A-D])?"#
    private static let atom = re(#"(?:App\.\s*(?<app>[ABC])\s*,\s*)?(?:(?<rom>"# + roman + #")\s*,\s*|(?<romd>[IVX]{1,5}|Ill|Il)\.\s?)?(?:(?<ex>E[x~])\.?\s*)?(?<num>"# + num + #")(?<sub> ?[a-h£](?:,[a-h])*)?(?!\w)"#)
    private static let group = re(#"[({]([^(){}\[\]\n]{1,160}(?:\n[^(){}\[\]\n]{1,160})?)([)}\]])"#)
    private static let hasDecimal = re(#"\d[ \t]?\.[ \t]?[\dlIO]"#)
    private static let tripleCite = re(#"^\s*\d{1,3}\s*,\s*(?:"# + roman + #")\s*,"#)
    private static let citeOpen = re(#"\[\s*(?:\d{1,3}|EGA|SGA|[A-Z][A-Za-z]{0,6}\d{0,4})(?:\s+[IVX0-9]{1,4})?\s*[,\]]"#)
    /// "[20], Section 6", "[16], V, Section 8", "Artin (1986, section 5": a part of another work.
    private static let citedBefore = re(#"(?:\]|\(\s*\d{4}[a-z]?|\b\d{4}[a-z]?\s*\))\s*,?\s*(?:[IVX]{1,5}\s*,\s*)?(?:pp?\.\s*\d+\s*,\s*)?$"#)
    private static let fillers = re(#"\b(cf|see|See|also|proof|of|by|and|or|e\.g|i\.e)\b\.?|[,;~\-\s.]|§\s*\d+"#)
    private static let keyword = re(#"(?i)\b(Theorems?|Propositions?|Lemmas?|Corollar(?:y|ies)|Examples?|Remarks?|Exercises?|Definitions?|Conjectures?|Constructions?|Notations?|Problems?|Algorithms?|Applications?|Thm\.|Prop\.|Cor\.|Lem\.|Def\.|Defn\.)(?:[ \t]+|[ \t]*\n[ \t]*|(?=\d))(\([ \t]?)?("# + num + #")(?![A-Za-z])([ \t]?\))?(?:\((?:[a-z]{1,4}|[ivx]{1,5})\))?((?:\s*(?:,|and|or|et)\s+\(?(?:"# + num + #")\)?(?:\((?:[a-z]{1,4}|[ivx]{1,5})\))?)*)"#)
    private static let numOnly = re(num)
    /// "Theorem 3.1 of [30]", "… in Hartshorne": another work. ("definition (2.0.1) of Pn" is not.)
    /// "p. 34", "pp. 84-5", "page 12": a page of this book, unless cited from another work.
    private static let pageRef = re(#"(?<![A-Za-z])(?:pp?\.[ \t]?|(?i:pages?)[ \t]+)(\d{1,4})(?!\d|\.\d|[A-Za-z])"#)
    /// Just before "p. 34": a citation ("[AM], p. 81", "Lang, Algebra, 1965, p. 3", "vol. II, p. 220").
    private static let pageCitedBefore = re(#"\]|\b(?:1[5-9]|20)\d{2}[a-z]?\b|(?i:\bvol\b)"#)
    /// "Exercise I-1.", "Definition II-27.", "Theorem II-1 (Nullstellensatz)." at the start of a line.
    private static let dashLabel = re(#"(?m)^[ \t]*("# + kinds + #")[ \t]+([IVX]{1,5})[ \t]?-[ \t]?(\d{1,3})(?:\.(?=[ \t]|$)|[ \t]+\((?=[^()\n]{2,}))"#)
    /// "Example I-22", "Exercises I-5 and I-6": a kind word, then numbers like "I-22".
    private static let dashRef = re(#"\b((?i:theorems?|propositions?|lemmas?|corollar(?:y|ies)|examples?|exercises?|definitions?|remarks?|conjectures?|claims?))[ \t]*\n?[ \t]*([IVX]{1,5}[ \t]?-[ \t]?\d{1,3})(?![\d\-])((?:\s*(?:,|and|or)\s+[IVX]{1,5}[ \t]?-[ \t]?\d{1,3}(?![\d\-]))*)"#)
    private static let dashNumber = re(#"[IVX]{1,5}[ \t]?-[ \t]?\d{1,3}(?![\d\-])"#)
    /// A bibliography's heading, alone on its line.
    private static let bibHead = re(#"^(?i:references|bibliography|literature|works cited)\.?$"#)
    /// A bibliography entry's key at the start of its line: "[Har77]", "[1]", "[EGA IV]".
    private static let bibEntry = re(#"^\[[ \t]?([A-Za-z0-9][A-Za-z0-9+\-'’. ]{0,11}?)[ \t]?\][ \t]+\S"#)
    /// Square brackets in the text, not right after a letter, digit or bracket ("k[x]", "B′[I]").
    private static let citeGroup = re(#"(?<![\p{L}\p{N}\]\)′'’])\[([^\[\]\n]{1,80})\]"#)
    /// A line that is only "Contents" (or "Table of Contents"): a contents block starts below it.
    private static let contentsLine = re(#"^(?i:(?:table of )?contents)\.?$"#)
    /// Years, by which a page of references is known.
    private static let year = re(#"\b(?:1[5-9]|20)\d{2}[a-z]?\b"#)
    private static let citedAfter = re(#"^\s*(of|in)\s*(?:\[|(?!(?:Section|Chapter|Appendix|Part|Lemma|Theorem|Proposition|Corollary|Remark|Example|Exercise|Definition)\b)[A-Z][a-z]{2,})"#)

    // MARK: Normalizing

    /// "l.llA" → "1.11A", "7 .6" → "7.6", "10.3.A" → "10.3A".
    static func normalize(_ s: String) -> String {
        var t = s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
        t = t.replacingOccurrences(of: #"\.(?=[A-Z]$)"#, with: "", options: .regularExpression)
        return String(t.map { c -> Character in
            switch c { case "l", "I": return "1"; case "O": return "0"; default: return c }
        })
    }

    private static func twoLevel(_ n: String) -> (Int, Int)? {
        let parts = n.split(separator: ".")
        guard let a = Int(parts.first?.prefix { $0.isNumber } ?? "") else { return nil }
        let b = parts.count > 1 ? Int(parts[1].prefix { $0.isNumber }) ?? 0 : 0
        return (a, b)
    }

    /// Kinds that share a counter in documents that count some kinds apart.
    static func family(_ kind: String) -> String {
        let k = kind.lowercased()
        if k == "paragraph" { return "any" }
        for f in ["example", "remark", "definition", "exercise", "problem", "notation", "construction", "caution", "question"] where k.hasPrefix(f) {
            return f == "problem" ? "exercise" : f
        }
        return "theorem"   // theorem, proposition, lemma, corollary, conjecture, claim, fact; thm. prop. cor. lem.
    }

    // MARK: Building

    /// `equationGap`: for a candidate equation number on a page, whether it stands apart from
    /// the text at the margin (pass nil to find no equations).
    init(texts: [String], outline: [(id: String, title: String, firstPage: Int)] = [], equationApart: ((Int, NSRange) -> Bool)? = nil) {
        let n = texts.count
        func lines(_ s: String) -> [String] { s.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        func matches(_ r: NSRegularExpression, _ s: String) -> Bool {
            r.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
        }

        // Chapters: a "CHAPTER II" line near the top of a page; contents pages are skipped.
        var chapters: [(id: String, title: String, firstPage: Int)] = []
        for (i, page) in texts.enumerated() {
            let ls = lines(page)
            if ls.filter({ matches(Self.chapterHead, $0) }).count >= 2 { continue }
            if let first = ls.first, matches(Self.contentsHead, first) { continue }
            for (k, l) in ls.prefix(3).enumerated() {
                let ns = l as NSString
                guard let m = Self.chapterHead.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)) else { continue }
                let id = ns.substring(with: m.range(at: 2))
                if chapters.last?.id == id { break }
                chapters.append((id, k + 1 < ls.count ? ls[k + 1] : "", i))
                break
            }
        }
        // Books whose chapter pages say only "2" over the title: the document's outline names
        // the chapters ("2 General properties of schemes"); failing that, a page that opens with
        // the bare number N and has a section N.1 on it, in order.
        if chapters.isEmpty, outline.count >= 3 { chapters = outline.sorted { $0.firstPage < $1.firstPage } }
        if chapters.isEmpty {
            var found: [(id: String, title: String, firstPage: Int)] = []
            for (i, page) in texts.enumerated() {
                let ls = lines(page)
                guard let first = ls.first?.trimmingCharacters(in: .whitespaces), let n = Int(first), n >= 1, n <= 40,
                      n == (found.last.flatMap { Int($0.id) } ?? 0) + 1,
                      ls.dropFirst().contains(where: { $0.hasPrefix("\(n).1 ") || $0.hasPrefix("\(n).1. ") }) else { continue }
                found.append(("\(n)", ls.count > 1 ? ls[1] : "", i))
            }
            if found.count >= 3 { chapters = found }
        }
        var back: Int?
        if let last = chapters.last {
            for i in last.firstPage..<n {
                if let first = lines(texts[i]).first, matches(Self.backHead, first) { back = i; break }
            }
        }
        var pageChapter = [String?](repeating: nil, count: n)
        for (k, c) in chapters.enumerated() {
            let end = k + 1 < chapters.count ? chapters[k + 1].firstPage : (back ?? n)
            for p in c.firstPage..<max(c.firstPage, end) { pageChapter[p] = c.id }
        }
        let noChapters = chapters.isEmpty
        let bodyPages = (0..<n).filter { noChapters || pageChapter[$0] != nil }

        // Definitions: theorem-like labels at the start of a line, exercises in their blocks,
        // bare numbered paragraphs, in reading order.
        enum Event { case label(String, String, Bool, NSRange), exHead, item(String, NSRange), para(String, NSRange),
                         display(String, NSRange, Bool), romanLabel(String, String, String, NSRange), letterItem(String, Int, NSRange) }
        // Books that put the number first, "(1.1) Lemma.", count displays with statements.
        var firstCount = 0, plainCount = 0, strongCount = 0
        for p in bodyPages {
            let ns = texts[p] as NSString
            let whole = NSRange(location: 0, length: ns.length)
            firstCount += Self.labelFirst.numberOfMatches(in: texts[p], range: whole)
            for m in Self.label.matches(in: texts[p], range: whole) {
                guard let after = Self.labelEnd(m, in: ns), m.range(at: 3).location == NSNotFound else { continue }
                plainCount += 1
                if after < ns.length, let c = UnicodeScalar(ns.character(at: after)), ".:".unicodeScalars.contains(c) { strongCount += 1 }
            }
        }
        // Books that put no full stop after a label's number (Huybrechts: "Remark 3.1.14 A different proof").
        let weakStyle = plainCount >= 20 && strongCount * 4 < plainCount
        let numberFirst = firstCount >= 5 && firstCount >= plainCount
        var events: [(page: Int, at: Int, event: Event)] = []
        var labelLike: [Int: [NSRange]] = [:]
        for p in bodyPages {
            let s = texts[p] as NSString
            let whole = NSRange(location: 0, length: s.length)
            if numberFirst {
                var starts = Set<Int>()
                for m in Self.labelFirst.matches(in: texts[p], range: whole) {
                    let phrase = s.substring(with: m.range(at: 2))
                    let kind = phrase.split(whereSeparator: { $0 == " " || $0 == "\t" }).last.map(String.init) ?? phrase
                    let open = s.range(of: "(", range: NSRange(location: m.range.location, length: m.range(at: 1).location - m.range.location)).location
                    let range = NSRange(location: open, length: m.range(at: 2).location + m.range(at: 2).length - open)
                    events.append((p, m.range.location, .label(kind, Self.normalize(s.substring(with: m.range(at: 1))), true, range)))
                    starts.insert(m.range(at: 1).location)
                }
                for m in Self.displayFirst.matches(in: texts[p], range: whole) where !starts.contains(m.range(at: 1).location) {
                    // Alone on its line, or set well apart from what follows (not "(2.1) we have").
                    let r = m.range(at: 1)
                    let lineEnd = s.lineRange(for: r).location + s.lineRange(for: r).length
                    let close = s.range(of: ")", range: NSRange(location: r.location + r.length, length: lineEnd - r.location - r.length)).location
                    let rest = s.substring(with: NSRange(location: close + 1, length: max(0, lineEnd - close - 1)))
                    let alone = rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    let strong = alone || (equationApart?(p, r) ?? false)
                    events.append((p, m.range.location, .display(s.substring(with: r), r, strong)))
                }
            }
            for m in Self.labelRoman.matches(in: texts[p], range: whole) {
                let kind = s.substring(with: m.range(at: 1)), rom = s.substring(with: m.range(at: 2))
                let range = NSRange(location: m.range(at: 1).location, length: m.range(at: 3).location + m.range(at: 3).length - m.range(at: 1).location)
                events.append((p, m.range.location, .romanLabel(kind, Self.romanMap[rom] ?? rom, s.substring(with: m.range(at: 3)), range)))
            }
            for m in Self.letterItem.matches(in: texts[p], range: whole) {
                events.append((p, m.range.location, .letterItem(s.substring(with: m.range(at: 1)), Int(Self.normalize(s.substring(with: m.range(at: 2)))) ?? 0,
                                                                 NSRange(location: m.range(at: 1).location, length: m.range(at: 2).location + m.range(at: 2).length - m.range(at: 1).location))))
            }
            let pageLines = texts[p].components(separatedBy: "\n")
            let firstNonEmpty = pageLines.firstIndex { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? 0
            for m in Self.label.matches(in: texts[p], range: whole) {
                let numRange = m.range(at: 2)
                guard let afterStart = Self.labelEnd(m, in: s) else { continue }
                // "THEOREM (1.2). If…" (Mori): with its number in brackets a label must end in a full
                // stop and begin a sentence, as "…the Vanishing⏎Theorem (2.64):" (a mention) does not.
                if m.range(at: 3).location != NSNotFound {
                    guard afterStart < s.length, s.character(at: afterStart) == 0x2E else { continue }
                    let lineStart = s.lineRange(for: NSRange(location: m.range(at: 1).location, length: 0)).location
                    let lineNo = s.substring(to: lineStart).components(separatedBy: "\n").count - 1
                    if lineNo > firstNonEmpty {
                        guard let prev = pageLines[..<lineNo].last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
                              prev.range(of: #"[.:)∎□]\s*$"#, options: .regularExpression) != nil else { continue }
                    }
                }
                let after = s.substring(with: NSRange(location: afterStart, length: min(3, s.length - afterStart)))
                    .trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
                let strong = after.first.map { ".(:".contains($0) } ?? false
                var ok = strong || weakStyle
                if !ok {
                    // A weak label ("Lemma 3.2 If…") only where a statement can start.
                    let lineStart = s.lineRange(for: NSRange(location: m.range(at: 1).location, length: 0)).location
                    let lineNo = s.substring(to: lineStart).components(separatedBy: "\n").count - 1
                    if lineNo == 0 { ok = false } else {
                        let prev = pageLines[lineNo - 1]
                        ok = lineNo - 1 == firstNonEmpty || prev.range(of: #"[.:)∎□]\s*$"#, options: .regularExpression) != nil
                    }
                }
                let kind = s.substring(with: m.range(at: 1))
                if ok {
                    // "…by⏎Exercise 1.2.6. It follows…", "…by⏎Lemma 15.2.": a mention, not a statement.
                    let lineStart = s.lineRange(for: NSRange(location: m.range(at: 1).location, length: 0)).location
                    let lineNo = s.substring(to: lineStart).components(separatedBy: "\n").count - 1
                    if let prev = pageLines[..<lineNo].last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
                       matches(Self.runOn, prev) { ok = false }
                }
                guard ok else { continue }
                let range = NSRange(location: m.range(at: 1).location, length: afterStart - m.range(at: 1).location)
                labelLike[p, default: []].append(range)
                events.append((p, m.range.location, .label(kind, Self.normalize(s.substring(with: numRange)), strong, range)))
            }
            for m in Self.exerciseHead.matches(in: texts[p], range: whole) { events.append((p, m.range.location, .exHead)) }
            for m in Self.exerciseItem.matches(in: texts[p], range: whole) {
                events.append((p, m.range.location, .item(Self.normalize(s.substring(with: m.range(at: 1))), m.range(at: 1))))
            }
            for m in Self.paragraph.matches(in: texts[p], range: whole) {
                events.append((p, m.range.location, .para(s.substring(with: m.range(at: 1)), m.range(at: 1))))
            }
        }
        events.sort { ($0.page, $0.at) < ($1.page, $1.at) }

        struct Cand { let scope: String?; let ns: RefNS; let num: String; let kind: String; let page: Int; let range: NSRange }
        var cands: [Cand] = []
        var inExercises = false, prevChapter: String?? = .none
        var exSection: String?, exLast = 0
        var romanCands: [Cand] = []
        var paraLast: [String: Int] = [:], letterLast: [String: Int] = [:], lastItem: [String: (Int, Int)] = [:]
        for e in events {
            let ch = pageChapter[e.page]
            if prevChapter == nil || prevChapter! != ch { inExercises = false; prevChapter = .some(ch) }
            switch e.event {
            case .exHead:
                inExercises = true; exSection = nil; exLast = 0
            case let .label(kind, num, _, range):
                inExercises = false
                if numberFirst, let v = Self.twoLevel(num) { lastItem[ch ?? "-"] = v }
                let lower = kind.lowercased()
                let ns: RefNS = (lower == "exercise" || lower == "problem") ? .exercise : .statement
                cands.append(Cand(scope: ch, ns: ns, num: num, kind: kind, page: e.page, range: range))
            case let .item(num, range):
                guard inExercises else { continue }
                let parts = num.split(separator: ".")
                guard parts.count >= 2, let k = Int(parts.last!) else { continue }
                let s = parts.dropLast().joined(separator: ".")
                if let sec = exSection {
                    if s == sec && exLast < k && k <= exLast + 2 {
                        exLast = k
                        cands.append(Cand(scope: ch, ns: .exercise, num: num, kind: "Exercise", page: e.page, range: range))
                    }
                } else if k == 1 {
                    exSection = s; exLast = 1
                    cands.append(Cand(scope: ch, ns: .exercise, num: num, kind: "Exercise", page: e.page, range: range))
                }
            case let .display(num, range, strong):
                guard !inExercises else { continue }
                // With text after it on its line, only as the next number of the shared counter: (5.2) → (5.3).
                if !strong {
                    guard let v = Self.twoLevel(num), let last = lastItem[ch ?? "-"],
                          v == (last.0, last.1 + 1) || (v.0 == last.0 + 1 && v.1 == 1) else { continue }
                }
                if let v = Self.twoLevel(num) { lastItem[ch ?? "-"] = v }
                cands.append(Cand(scope: ch, ns: .statement, num: num, kind: "Display", page: e.page, range: range))
            case let .romanLabel(kind, rom, num, range):
                inExercises = false
                let lower = kind.lowercased()
                let ns: RefNS = (lower.hasPrefix("exercise") || lower.hasPrefix("problem")) ? .exercise : .statement
                romanCands.append(Cand(scope: rom, ns: ns, num: num, kind: kind, page: e.page, range: range))
            case let .letterItem(letter, k, range):
                guard inExercises else { continue }
                let key = "\(ch ?? "-")/\(letter)"
                let last = letterLast[key] ?? 0
                guard last < k, k <= last + 2 else { continue }
                letterLast[key] = k
                cands.append(Cand(scope: ch, ns: .exercise, num: "\(letter)-\(k)", kind: "Exercise", page: e.page, range: range))
            case let .para(num, range):
                guard !inExercises, let (s, k) = Self.twoLevel(num) else { continue }
                let key = "\(ch ?? "-")/\(s)"
                let last = paraLast[key] ?? 0
                if (last == 0 && k == 1) || (last > 0 && k == last + 1) {
                    paraLast[key] = k
                    cands.append(Cand(scope: ch, ns: .statement, num: num, kind: "Paragraph", page: e.page, range: range))
                }
            }
        }
        // A bare paragraph number that is also a labelled statement: drop the paragraph.
        let labelled = Set(cands.filter { $0.kind != "Paragraph" }.map { "\($0.scope ?? "-")|\($0.num)|\($0.ns)" })
        cands.removeAll { $0.kind == "Paragraph" && labelled.contains("\($0.scope ?? "-")|\($0.num)|\(RefNS.statement)") }
        // Within a section, numbers only go up: one going back is a mention or a restatement.
        // A label dropped here that still goes up among its own kind family means families are
        // counted apart (Definition 1.1, Remark 1.1, Theorem 1.1 in one paper).
        var lastSeen: [String: (Int, Int)] = [:], familySeen: [String: (Int, Int)] = [:]
        var drops = 0, familyMonotoneDrops = 0
        cands = cands.filter { c in
            if c.num.contains("-") { return true }   // lettered exercises, already in sequence
            guard let v = Self.twoLevel(c.num) else { return false }
            let key = "\(c.scope ?? "-")|\(c.ns)|\(v.0)"
            let fkey = key + "|" + Self.family(c.kind)
            let fprev = familySeen[fkey]
            if fprev.map({ $0 < v }) ?? true { familySeen[fkey] = v }
            if let l = lastSeen[key], v < l {
                drops += 1
                if c.kind != "Paragraph", fprev.map({ $0 < v }) ?? true { familyMonotoneDrops += 1 }
                return false
            }
            if let l = lastSeen[key], !(l < v) { return true }
            lastSeen[key] = v
            return true
        }
        let separateKinds = familyMonotoneDrops >= 3 && familyMonotoneDrops * 2 >= drops
        // Sections only go up too: "13.4" among the 23.x labels is a misread 23.4 (OCR).
        // Only a few such labels, though: many means numbers restart where no chapter was found.
        var maxSection: [String: Int] = [:]
        var outOfOrder = Set<Int>()
        for (i, c) in cands.enumerated() {
            guard c.ns == .statement, c.num.split(separator: ".").count == 2, let v = Self.twoLevel(c.num) else { continue }
            let key = c.scope ?? "-", m = maxSection[key] ?? 0
            if v.0 < m { outOfOrder.insert(i); continue }
            if m == 0 || v.0 <= m + 3 { maxSection[key] = max(m, v.0) }
        }
        if outOfOrder.count * 20 <= cands.filter({ $0.ns == .statement }).count {
            cands = cands.enumerated().filter { !outOfOrder.contains($0.offset) }.map(\.element)
        }

        // Equation numbers at the margin, standing apart from the text.
        var equations: [Cand] = []
        if let apart = equationApart, !numberFirst {
            for p in bodyPages {
                let s = texts[p] as NSString
                let whole = NSRange(location: 0, length: s.length)
                for r in [Self.equationStart, Self.equationEnd] {
                    for m in r.matches(in: texts[p], range: whole) where apart(p, m.range(at: 1)) {
                        equations.append(Cand(scope: pageChapter[p], ns: .equation, num: s.substring(with: m.range(at: 1)),
                                              kind: "Equation", page: p, range: m.range(at: 1)))
                    }
                }
            }
            // A number used twice in one scope is local to a proof: no target.
            let counts = Dictionary(grouping: equations) { "\($0.scope ?? "-")|\($0.num)" }.mapValues(\.count)
            equations.removeAll { counts["\($0.scope ?? "-")|\($0.num)"]! > 1 }
        }

        // Do numbers restart per chapter? (Hartshorne: yes, so "(5.3)" means this chapter's 5.3.)
        let statements = cands.filter { $0.ns == .statement }
        let chaptersPerNumber = Dictionary(grouping: statements, by: \.num).mapValues { Set($0.map { $0.scope ?? "-" }).count }
        let reused = chaptersPerNumber.values.filter { $0 >= 2 }.count
        let chapterRelative = !noChapters && chaptersPerNumber.count > 0 && Double(reused) / Double(chaptersPerNumber.count) >= 0.05
        // Are equations numbered apart from statements (amsart, CLS: Theorem 3.2.6 and (3.2.6) differ)?
        // Then a bare "(3.2.6)" is an equation, and when that equation was not located, no jump.
        // Otherwise (Hartshorne, Bott-Tu: one counter) bare numbers mean statements, as before.
        func key(_ c: Cand) -> String { "\(chapterRelative ? (c.scope ?? "-") : "-")|\(c.num)" }
        let statementKeys = Set(statements.map(key))
        let equationKeys = Set(equations.map(key))
        let collisions = equationKeys.filter { statementKeys.contains($0) }.count
        // The same from the text alone, should the geometry find nothing: labels that go up in
        // reading order (references at a line edge do not), whose numbers are also statements'.
        var textLabels: [(num: String, v: [Int])] = []
        for p in bodyPages {
            let s = texts[p] as NSString
            for m in Self.equationLabelText.matches(in: texts[p], range: NSRange(location: 0, length: s.length)) {
                let num = s.substring(with: m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2))
                textLabels.append((num, num.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }))
            }
        }
        let rising = zip(textLabels, textLabels.dropFirst()).filter { $0.v.lexicographicallyPrecedes($1.v) }.count
        let textNums = Set(textLabels.map(\.num)), statementNums = Set(statements.map(\.num))
        let textCollisions = textNums.filter { statementNums.contains($0) }.count
        let textSeparate = !numberFirst && textNums.count >= 5 && Double(rising) >= 0.8 * Double(textLabels.count - 1)
            && textCollisions >= 3 && textCollisions * 2 >= textNums.count
        let separate = (collisions >= 3 && collisions * 4 >= equationKeys.count) || textSeparate
        let bareNS: RefNS = separate ? .equation : .statement
        // One counter, yet a number labels both an equation and a statement: a bare reference is ambiguous.
        let ambiguousBare = separate ? [] : Set(equations.filter { statementKeys.contains(key($0)) }.map(\.num))

        var targets: [RefKey: [RefTarget]] = [:]
        var labelRanges: [Int: [NSRange]] = [:]
        var equationRanges: [Int: [NSRange]] = [:]
        // A display's number at the margin is its label, whichever way bare numbers are read.
        for e in equations { equationRanges[e.page, default: []].append(e.range) }
        for c in cands + (bareNS == .equation ? equations : []) {
            let key = RefKey(scope: chapterRelative ? c.scope : nil, ns: c.ns, number: c.num)
            targets[key, default: []].append(RefTarget(key: key, kind: c.kind, pageIndex: c.page, labelRange: c.range))
            labelRanges[c.page, default: []].append(c.range)
        }
        self.chapters = chapters
        self.pageChapter = pageChapter
        self.chapterRelative = chapterRelative
        self.bareNS = bareNS
        self.targets = targets
        // A handful at least, so stray OCR does not count.
        var explicitTargets: [RefKey: [RefTarget]] = [:]
        if romanCands.count >= 3 {
            for c in romanCands {
                let key = RefKey(scope: c.scope, ns: c.ns, number: c.num)
                explicitTargets[key, default: []].append(RefTarget(key: key, kind: c.kind, pageIndex: c.page, labelRange: c.range))
                labelRanges[c.page, default: []].append(c.range)
            }
        }
        self.explicitTargets = explicitTargets
        // A line that reads as a label is never a reference, even when its number was not taken
        // (out of order, as OCR makes "23.3" into "13.3").
        for (p, rs) in labelLike { labelRanges[p, default: []] += rs.filter { r in !(labelRanges[p] ?? []).contains { NSIntersectionRange($0, r).length > 0 } } }
        self.labelRanges = labelRanges
        self.equationRanges = equationRanges
        self.kindChecked = separateKinds
        self.ambiguousBare = ambiguousBare
        self.chapterIDs = Set(chapters.map(\.id))
    }

    // MARK: References on a page

    private struct Parsed {
        let range: NSRange
        let chapter: String?
        let exercise: Bool
        let number: String
        let external: Bool
        let unparsed: Bool
        let keyword: Bool
        let selfDefinition: Bool
        let kind: String?   // the kind word, for references that have one
        var roman = false   // "VI.15": the chapter is in the reference
    }

    /// Whether `pos` lies inside a citation bracket opened on this line or the one before.
    private static func inCitation(_ s: NSString, _ pos: Int) -> Bool {
        var lineStart = s.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: pos)).location
        if lineStart != NSNotFound, lineStart > 0 {
            lineStart = s.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: lineStart)).location
        }
        let from = lineStart == NSNotFound ? 0 : lineStart
        let open = s.range(of: "[", options: .backwards, range: NSRange(location: from, length: pos - from))
        guard open.location != NSNotFound else { return false }
        let between = s.substring(with: NSRange(location: open.location, length: pos - open.location))
        if between.contains("]") { return false }
        return citeOpen.firstMatch(in: s as String, options: .anchored,
                                   range: NSRange(location: open.location, length: s.length - open.location)) != nil
    }

    func tokens(pageIndex p: Int, text: String) -> [RefToken] {
        let s = text as NSString
        let whole = NSRange(location: 0, length: s.length)
        var parsed: [Parsed] = []
        let labels = labelRanges[p] ?? []
        let equationLabels = (equationRanges[p] ?? []) + labels
        /// "Section 6.4, formula" or "Chapter IV," right before `start`: that chapter.
        func chapterBefore(_ start: Int) -> String? {
            guard chapterRelative else { return nil }
            let from = max(0, start - 50)
            let before = s.substring(with: NSRange(location: from, length: start - from)) as NSString
            guard let m = Self.chapterBefore.firstMatch(in: before as String, range: NSRange(location: 0, length: before.length)) else { return nil }
            let r = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
            let id = before.substring(with: r)
            return Self.romanMap[id] ?? id
        }
        /// "… of Chapter II" right after `end`: that chapter, as an id.
        func chapterAfter(_ end: Int, _ r: NSRegularExpression) -> String? {
            let after = s.substring(with: NSRange(location: end, length: min(160, s.length - end)))
            let a = after as NSString
            guard let m = r.firstMatch(in: after, range: NSRange(location: 0, length: a.length)) else { return nil }
            let id = a.substring(with: m.range(at: 1))
            return Self.romanMap[id] ?? id
        }
        for g in Self.group.matches(in: text, range: whole) {
            let bodyRange = g.range(at: 1)
            let body = s.substring(with: bodyRange)
            guard Self.hasDecimal.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)) != nil else { continue }
            let closing = s.substring(with: g.range(at: 2))
            let external = closing == "]"
                || Self.tripleCite.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)) != nil
                || Self.inCitation(s, g.range.location)
                || Self.groupCitedAfter.firstMatch(in: s.substring(with: NSRange(location: g.range.location + g.range.length, length: min(30, s.length - g.range.location - g.range.length))),
                                                   range: NSRange(location: 0, length: min(30, s.length - g.range.location - g.range.length))) != nil
            let named = chapterAfter(g.range.location + g.range.length, Self.groupChapterAfter) ?? chapterBefore(g.range.location)
            let bodyNS = body as NSString
            let atoms = Self.atom.matches(in: body, range: NSRange(location: 0, length: bodyNS.length))
            // Everything in the brackets must be understood, or none of it is used.
            var rest = Self.atom.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: bodyNS.length), withTemplate: "")
            rest = Self.fillers.stringByReplacingMatches(in: rest, range: NSRange(location: 0, length: (rest as NSString).length), withTemplate: "")
            var chapter: String?, exercise = false
            for a in atoms {
                func group(_ name: String) -> String? {
                    let r = a.range(withName: name)
                    return r.location == NSNotFound ? nil : bodyNS.substring(with: r)
                }
                if let app = group("app") { chapter = app; exercise = false }
                if let r = group("rom") ?? group("romd") { chapter = Self.romanMap[r] ?? r; exercise = false }
                if group("ex") != nil { exercise = true }
                guard let num = group("num") else { continue }
                let r = NSRange(location: bodyRange.location + a.range.location, length: a.range.length)
                parsed.append(Parsed(range: r, chapter: chapter ?? named, exercise: exercise, number: Self.normalize(num),
                                     external: external, unparsed: !rest.isEmpty, keyword: false,
                                     selfDefinition: equationLabels.contains { NSIntersectionRange($0, r).length > 0 }, kind: nil))
            }
        }
        var keywordParens: [NSRange] = []
        for m in Self.keyword.matches(in: text, range: whole) {
            // "Lemma (1.1" without its ")" is something else; the brackets are read on their own.
            let opened = m.range(at: 2).location != NSNotFound, closed = m.range(at: 4).location != NSNotFound
            if opened && !closed { continue }
            let kind = s.substring(with: m.range(at: 1)).lowercased()
            let exercise = kind.hasPrefix("exercise")
            // The first number with its kind word; any further ones ("Lemmas 2.1 and 2.3") on their own.
            var ranges = [NSRange(location: m.range.location, length: m.range(at: 3).location + m.range(at: 3).length - m.range.location)]
            if m.range(at: 5).length > 0 {
                // Further numbers are written like the first: "Lemmas (1.1) and (1.3)", "Lemma 3.2.5 and 3.2.6";
                // "Lemma 3.2.5 and (3.2.6)" goes on to an equation.
                for r in Self.numOnly.matches(in: text, range: m.range(at: 5)).map(\.range) {
                    let inParens = r.location > 0 && s.character(at: r.location - 1) == 0x28
                    if inParens != opened { break }
                    ranges.append(r)
                }
            }
            let used = NSRange(location: m.range.location, length: ranges.last!.location + ranges.last!.length - m.range.location)
            var end = used.location + used.length
            if opened, end < s.length, s.character(at: end) == 0x29 { end += 1 }
            let named = chapterAfter(end, Self.chapterAfter) ?? chapterBefore(m.range.location)
            let after = s.substring(with: NSRange(location: end, length: min(12, s.length - end)))
            let cited = named == nil && Self.citedAfter.firstMatch(in: after, range: NSRange(location: 0, length: (after as NSString).length)) != nil
                || Self.inCitation(s, m.range.location)
            let isSelf = labels.contains { NSIntersectionRange($0, used).length > 0 }
            // "the example (5.4.3)", "the initial value problem (9.20)": an ordinary noun before a
            // number in brackets, read as the brackets alone (in Lee an equation, in Hartshorne a statement).
            // A lowercase theorem, lemma, proposition or corollary still says "a statement".
            let descriptive = opened && Character(UnicodeScalar(s.character(at: m.range(at: 1).location)) ?? " ").isLowercase
            if descriptive, Self.family(kind) != "theorem" || ["conjecture", "construction", "notation", "algorithm", "application"].contains(where: kind.hasPrefix) { continue }
            if opened { keywordParens += ranges }
            for (k, r) in ranges.enumerated() {
                let num = k == 0 ? s.substring(with: m.range(at: 3)) : s.substring(with: r)
                parsed.append(Parsed(range: r, chapter: named, exercise: exercise, number: Self.normalize(num),
                                     external: cited, unparsed: false, keyword: true, selfDefinition: isSelf, kind: descriptive ? nil : kind))
            }
        }
        // "Lemma (1.1)": the brackets are the keyword's own number, read with its kind word.
        if !keywordParens.isEmpty {
            parsed.removeAll { t in !t.keyword && keywordParens.contains { NSIntersectionRange($0, t.range).length > 0 } }
        }
        for m in Self.letterExercise.matches(in: text, range: whole) {
            let end = m.range.location + m.range.length
            let named = chapterAfter(end, Self.chapterAfter)
            var ranges = [NSRange(location: m.range.location, length: m.range(at: 2).location + m.range(at: 2).length - m.range.location)]
            if m.range(at: 3).length > 0 { ranges += Self.letterNum.matches(in: text, range: m.range(at: 3)).map(\.range) }
            for (k, r) in ranges.enumerated() {
                let raw = k == 0 ? s.substring(with: m.range(at: 2)) : s.substring(with: r)
                let num = raw.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
                parsed.append(Parsed(range: r, chapter: named, exercise: true, number: num, external: Self.inCitation(s, m.range.location),
                                     unparsed: false, keyword: true, selfDefinition: false, kind: "exercise"))
            }
        }
        // "Section 9.1", "§3.2": the section's heading, from the outline.
        var sectionTokens: [RefToken] = []
        if !sectionTargets.isEmpty {
            let pageTop = p < topOfPage.count ? topOfPage[p] : -1
            for m in Self.sectionRef.matches(in: text, range: whole) {
                if Self.inCitation(s, m.range.location) { continue }
                let cfrom = max(0, m.range.location - 40)
                let cbefore = s.substring(with: NSRange(location: cfrom, length: m.range.location - cfrom))
                if Self.citedBefore.firstMatch(in: cbefore, range: NSRange(location: 0, length: (cbefore as NSString).length)) != nil { continue }
                let word = s.substring(with: NSRange(location: m.range.location, length: min(4, m.range.length))).lowercased()
                let wantsChapter = word.hasPrefix("ch")
                // "(II, §6)": that chapter's section 6.
                let from = max(0, m.range.location - 10)
                let lead = s.substring(with: NSRange(location: from, length: m.range.location - from))
                var top = pageTop
                if let c = Self.chapterComma.firstMatch(in: lead, range: NSRange(location: 0, length: (lead as NSString).length)) {
                    let raw = (lead as NSString).substring(with: c.range(at: 1))
                    guard let t = topOfChapter[Self.romanMap[raw] ?? raw] else { continue }
                    top = t
                }
                let qualified = top != pageTop
                var ranges: [NSRange] = []
                let first = [1, 3, 4].map { m.range(at: $0) }.first { $0.location != NSNotFound }!
                if m.range(at: 1).location != NSNotFound || m.range(at: 3).location != NSNotFound {
                    ranges.append(NSRange(location: m.range.location, length: first.location + first.length - m.range.location))
                    if m.range(at: 2).length > 0 {
                        ranges += Self.sectionListNumber.matches(in: text, range: m.range(at: 2)).map(\.range)
                    }
                } else {
                    ranges.append(m.range)
                }
                let end = m.range.location + m.range.length
                let after = s.substring(with: NSRange(location: end, length: min(12, s.length - end)))
                if Self.citedAfter.firstMatch(in: after, range: NSRange(location: 0, length: (after as NSString).length)) != nil { continue }
                for (k, r) in ranges.enumerated() {
                    let numRange = k == 0 ? first : r
                    let number = s.substring(with: numRange)
                    // "Chapter 3" is a chapter; "Section 3", "§3" a section within one.
                    let all = (sectionTargets[number] ?? []).filter { ($0.target.kind == "Chapter") == wantsChapter }
                    let here = all.filter { $0.top == top }
                    let pick = here.count == 1 ? here : (all.count == 1 && !qualified ? all : [])
                    let resolution: RefResolution
                    if let t = pick.first {
                        resolution = t.target.pageIndex == p && NSIntersectionRange(t.target.labelRange, r).length > 0 ? .selfDefinition : .target(t.target)
                    } else {
                        resolution = .refused(all.isEmpty ? "no such section" : "ambiguous")
                    }
                    sectionTokens.append(RefToken(pageIndex: p, range: r, text: s.substring(with: r), resolution: resolution))
                }
            }
        }
        // "VI.15", "Theorem IV.13" outside brackets (inside them the brackets were read above).
        if !explicitTargets.isEmpty || chapterIDs.contains(where: { $0.allSatisfy { "IVX".contains($0) } })
            || sectionTargets.keys.contains(where: { $0.first.map { "IVX".contains($0) } == true }) {
            let taken = parsed.map(\.range)
            for m in Self.romanRef.matches(in: text, range: whole) {
                let numRange = NSRange(location: m.range(at: 2).location, length: m.range.location + m.range.length - m.range(at: 2).location)
                guard !taken.contains(where: { NSIntersectionRange($0, numRange).length > 0 }) else { continue }
                // "V.2. Démonstration …" at the start of a line is a heading, not a reference.
                let lineStart = s.lineRange(for: NSRange(location: m.range.location, length: 0)).location
                let lead = s.substring(with: NSRange(location: lineStart, length: m.range.location - lineStart))
                let end = m.range.location + m.range.length
                if lead.trimmingCharacters(in: .whitespaces).isEmpty, end < s.length, s.character(at: end) == 0x2E { continue }
                let from = max(0, m.range.location - 12)
                let before = s.substring(with: NSRange(location: from, length: m.range.location - from))
                guard Self.romanRefBefore.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) == nil else { continue }
                let rom = s.substring(with: m.range(at: 2))
                var kind = m.range(at: 1).location != NSNotFound ? s.substring(with: m.range(at: 1)) : nil
                if kind == nil {
                    // "Exer-⏎cise II.3": the word was hyphenated over the line break.
                    let hfrom = max(0, m.range.location - 24)
                    let back = s.substring(with: NSRange(location: hfrom, length: m.range.location - hfrom))
                    if let h = back.range(of: #"([A-Za-z]+)-\s*\n\s*([a-z]+)\s*$"#, options: .regularExpression) {
                        let joined = back[h].replacingOccurrences(of: #"-\s*\n\s*"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                        let root = Self.kindRoot(joined)
                        if ["theorem", "proposition", "lemma", "corollary", "definition", "exercise", "example", "remark", "conjecture"].contains(root) { kind = joined }
                    }
                }
                var number = s.substring(with: m.range(at: 3)).replacingOccurrences(of: " ", with: "")
                if m.range(at: 4).location != NSNotFound { number += s.substring(with: m.range(at: 4)) }
                var t = Parsed(range: m.range, chapter: Self.romanMap[rom] ?? rom, exercise: kind?.lowercased().hasPrefix("exercise") ?? false,
                               number: number, external: Self.inCitation(s, m.range.location), unparsed: false, keyword: kind != nil,
                               selfDefinition: labels.contains { NSIntersectionRange($0, m.range).length > 0 }, kind: kind?.lowercased())
                t.roman = true
                parsed.append(t)
            }
        }
        // A section reference ("Section 3.2") is not also a statement's number.
        let sectionRanges = sectionTokens.map(\.range)
        let found = parsed.filter { t in !sectionRanges.contains { NSIntersectionRange($0, t.range).length > 0 } }.map { t in
            RefToken(pageIndex: p, range: t.range, text: s.substring(with: t.range), resolution: resolve(t, page: p))
        } + sectionTokens
        // Pages: "see p. 34" in the text; the numbers of contents and index pages.
        let pages = dashTokens(p, s) + pageTokens(p, s) + (listingTokens[p] ?? []) + citationTokens(p, s)
        return found + pages.filter { t in !found.contains { NSIntersectionRange($0.range, t.range).length > 0 } }
    }

    /// "Example I-22", "Exercises I-5 and I-6": statements numbered "I-22", when the book numbers
    /// its statements that way. A kind word of another family than the target's goes nowhere.
    private func dashTokens(_ p: Int, _ s: NSString) -> [RefToken] {
        guard !dashTargets.isEmpty else { return [] }
        var tokens: [RefToken] = []
        for m in Self.dashRef.matches(in: s as String, range: NSRange(location: 0, length: s.length)) {
            let kind = s.substring(with: m.range(at: 1))
            var ranges = [NSRange(location: m.range.location, length: m.range(at: 2).location + m.range(at: 2).length - m.range.location)]
            var numbers = [m.range(at: 2)]
            if m.range(at: 3).length > 0 {
                for n in Self.dashNumber.matches(in: s as String, range: m.range(at: 3)) { ranges.append(n.range); numbers.append(n.range) }
            }
            let cited = Self.inBrackets(s, m.range.location)
            for (r, n) in zip(ranges, numbers) {
                let key = s.substring(with: n).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
                let resolution: RefResolution
                if cited { resolution = .refused("citation") }
                else if let t = dashTargets[key] {
                    if t.pageIndex == p && NSIntersectionRange(t.labelRange, r).length > 0 { resolution = .selfDefinition }
                    else if Self.family(kind) != Self.family(t.kind) { resolution = .refused("kind mismatch") }
                    else { resolution = .target(t) }
                } else { resolution = .refused("not found") }
                tokens.append(RefToken(pageIndex: p, range: r, text: s.substring(with: r), resolution: resolution))
            }
        }
        return tokens
    }

    /// "[1]", "[Har77, II.3.4]", "[2, 5]": a work in the bibliography, when its first part is one
    /// of the bibliography's keys; further parts that are keys too.
    private func citationTokens(_ p: Int, _ s: NSString) -> [RefToken] {
        guard !citeTargets.isEmpty else { return [] }
        var tokens: [RefToken] = []
        for m in Self.citeGroup.matches(in: s as String, range: NSRange(location: 0, length: s.length)) {
            let body = m.range(at: 1)
            // "R+ [l1] + … + R+ [lr]", "[Z] = …": a class in a formula, not a citation.
            var b = m.range.location - 1, a = m.range.location + m.range.length
            while b >= 0, s.character(at: b) == 0x20 || s.character(at: b) == 0x0A { b -= 1 }
            while a < s.length, s.character(at: a) == 0x20 { a += 1 }
            let operators = "+=−-×·∘⊂⊆⊃∈∋≤≥<>*/^|≅⊕⊗→↦∼~"
            if b >= 0, let u = UnicodeScalar(s.character(at: b)), operators.unicodeScalars.contains(u) { continue }
            if a < s.length, let u = UnicodeScalar(s.character(at: a)), operators.unicodeScalars.contains(u) { continue }
            var parts: [NSRange] = []
            var start = body.location
            for i in body.location...(body.location + body.length) {
                if i == body.location + body.length || s.character(at: i) == 0x2C || s.character(at: i) == 0x3B {
                    var a = start, e = i
                    while a < e, s.character(at: a) == 0x20 { a += 1 }
                    while e > a, s.character(at: e - 1) == 0x20 { e -= 1 }
                    parts.append(NSRange(location: a, length: e - a))
                    start = i + 1
                }
            }
            guard let first = parts.first, citeTargets[s.substring(with: first)] != nil else { continue }
            for r in parts {
                let key = s.substring(with: r)
                guard let t = citeTargets[key] else { continue }
                tokens.append(RefToken(pageIndex: p, range: r, text: key,
                                       resolution: t.pageIndex == p && NSIntersectionRange(t.labelRange, r).length > 0 ? .selfDefinition : .target(t)))
            }
        }
        return tokens
    }

    /// Whether `pos` is inside square brackets opened on this line or the one before
    /// ("Matsumura [2: (a) p. 121; (b) p. 104 …]", "[loc. cit., Th. 72, p. 240]").
    private static func inBrackets(_ s: NSString, _ pos: Int) -> Bool {
        var lineStart = s.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: pos)).location
        if lineStart != NSNotFound, lineStart > 0 {
            lineStart = s.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: lineStart)).location
        }
        let from = lineStart == NSNotFound ? 0 : lineStart
        let before = NSRange(location: from, length: pos - from)
        let open = s.range(of: "[", options: .backwards, range: before).location
        guard open != NSNotFound else { return false }
        let close = s.range(of: "]", options: .backwards, range: before).location
        return close == NSNotFound || close < open
    }

    /// "p. 34", "pp. 84-5", "page 12" on a page: that printed page, unless cited from another work.
    private func pageTokens(_ p: Int, _ s: NSString) -> [RefToken] {
        guard !printedPages.isEmpty else { return [] }
        let text = s as String, whole = NSRange(location: 0, length: s.length)
        let matches = Self.pageRef.matches(in: text, range: whole)
        guard !matches.isEmpty else { return [] }
        // A page of references: its page numbers are other works' pages.
        if Self.year.numberOfMatches(in: text, range: whole) >= 4 { return [] }
        return matches.map { m in
            let numRange = m.range(at: 1)
            let number = s.substring(with: numRange)
            let resolution: RefResolution
            let from = max(0, m.range.location - 30)
            let before = s.substring(with: NSRange(location: from, length: m.range.location - from))
            let end = m.range.location + m.range.length
            let after = s.substring(with: NSRange(location: end, length: min(12, s.length - end)))
            if Self.inBrackets(s, m.range.location)
                || Self.pageCitedBefore.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) != nil
                || Self.citedAfter.firstMatch(in: after, range: NSRange(location: 0, length: (after as NSString).length)) != nil {
                resolution = .refused("citation")
            } else if let i = printedPages[number] {
                resolution = .target(.page(number, at: i))
            } else {
                resolution = .refused("no such page")
            }
            return RefToken(pageIndex: p, range: m.range, text: s.substring(with: m.range), resolution: resolution)
        }
    }

    private func resolve(_ t: Parsed, page p: Int) -> RefResolution {
        if t.selfDefinition { return .selfDefinition }
        if t.external { return .refused("citation") }
        if t.unparsed { return .refused("unparsed") }
        // An item whose label names its chapter ("Proposition II.3"), referred to with that chapter.
        if let c = t.chapter, !explicitTargets.isEmpty {
            let ns: RefNS = t.exercise ? .exercise : .statement
            var found = explicitTargets[RefKey(scope: c, ns: ns, number: t.number)] ?? []
            if found.isEmpty, let last = t.number.last, last.isLowercase {
                found = explicitTargets[RefKey(scope: c, ns: ns, number: String(t.number.dropLast()))] ?? []
            }
            if found.count == 1 {
                if let kind = t.kind, Self.family(kind) != Self.family(found[0].kind), Self.family(kind) == "example" || kindChecked {
                    return .refused("kind mismatch")
                }
                return .target(found[0])
            }
            if found.count > 1 { return .refused("ambiguous") }
        }
        // "VI.15" with no such labelled item: only a chapter found in the book can tell.
        if t.roman, !(chapterRelative && chapterIDs.contains(t.chapter ?? "")) {
            // "(II.4)" with no such item, where II.4 is a section heading: that section.
            if t.kind == nil, let c = t.chapter, let all = sectionTargets["\(c).\(t.number)"]?.filter({ $0.target.kind == "Section" }), all.count == 1 {
                return .target(all[0].target)
            }
            return .refused("not found")
        }
        let scope: String?
        if chapterRelative {
            guard let s = t.chapter ?? pageChapter[p] else { return .refused("no chapter here") }
            guard chapterIDs.contains(s) else { return .refused("no such chapter") }
            scope = s
        } else {
            // "(II, 3.4)" in a work without chapters refers to something else.
            if t.chapter != nil { return .refused("chapter in a work without chapters") }
            scope = nil
        }
        let ns: RefNS = t.exercise ? .exercise : (t.keyword ? .statement : bareNS)
        if !t.keyword, !t.exercise, ambiguousBare.contains(t.number) { return .refused("equation or statement") }
        // Literally, then as chapter c's s.k for "c.s.k" in books numbered per chapter (Qing Liu:
        // "3.2.5" is chapter 3's 2.5 when no 3.2.5 is stated here); "5.12c" is part (c) of 5.12.
        func lookup(_ n: String) -> [RefTarget] {
            let here = targets[RefKey(scope: scope, ns: ns, number: n)] ?? []
            if !here.isEmpty { return here }
            let parts = n.split(separator: ".").map(String.init)
            if chapterRelative, t.chapter == nil, parts.count == 3, chapterIDs.contains(parts[0]), Int(parts[0]) != nil {
                return targets[RefKey(scope: parts[0], ns: ns, number: parts[1] + "." + parts[2])] ?? []
            }
            return []
        }
        var found = lookup(t.number)
        // "(10.6)" where 10.6 is both a section and an item (Kollár numbers both c.n): no telling which.
        if !t.keyword, ns == .statement, !found.isEmpty, (sectionTargets[t.number] ?? []).contains(where: { $0.target.kind == "Section" }) {
            return .refused("section or item")
        }
        if found.isEmpty, let last = t.number.last, last.isLowercase, t.number.dropLast().last?.isNumber == true {
            found = lookup(String(t.number.dropLast()))
        }
        // "(2.51.2)": item 2 of 2.51, which has no label of its own; the reader goes to 2.51 (as the
        // book's own links do).
        if found.isEmpty, ns != .exercise, t.number.split(separator: ".").count >= 3 {
            let parent = t.number.split(separator: ".").dropLast().joined(separator: ".")
            let p = lookup(parent)
            if p.count == 1, p[0].kind != "Section" { found = p }
        }
        // A kind word names a statement, never a display.
        if found.count == 1, t.kind != nil, found[0].kind == "Display" { return .refused("kind mismatch") }
        if found.count == 1, let kind = t.kind, Self.kindRoot(kind) != Self.kindRoot(found[0].kind), !["Paragraph", "Display"].contains(found[0].kind) {
            return .refused("kind mismatch")
        }
        if found.count == 1, let kind = t.kind {
            // "Example 3.1.5" that is a theorem, "Remark 1.1" that is a definition: not what was meant.
            let want = Self.family(kind), have = Self.family(found[0].kind)
            if have != "any", want != have, want == "example" || kindChecked { return .refused("kind mismatch") }
        }
        if found.count == 1 { return .target(found[0]) }
        if found.count > 1 { return .refused("ambiguous") }
        // The one allowed correction: the author left off an "A" (results quoted from algebra).
        if ns == .statement, let last = t.number.last, last.isNumber {
            let a = targets[RefKey(scope: scope, ns: .statement, number: t.number + "A")] ?? []
            if a.count == 1 { return .target(a[0]) }
        }
        return .refused("not found")
    }

    // MARK: Building from a document

    /// Whether there is text to read (scans have none). Links of the document's own do not
    /// matter: many books link only their contents, and where a reference is a link the
    /// reader follows the link instead.
    static func worthIndexing(_ doc: PDFDocument) -> Bool {
        var chars = 0
        for i in 0..<min(40, doc.pageCount) { chars += doc.page(at: i)?.string?.count ?? 0 }
        return chars >= 2000
    }

    /// The page a link inside the document leads to, if it does.
    static func internalPage(of link: PDFAnnotation, in doc: PDFDocument) -> Int? {
        guard link.type == "Link" else { return nil }
        let d = link.destination ?? (link.action as? PDFActionGoTo)?.destination
        guard let p = d?.page else { return nil }
        let i = doc.index(for: p)
        return i == NSNotFound ? nil : i
    }

    /// Builds the index for a document (call off the main thread, on its own PDFDocument).
    static func build(_ doc: PDFDocument) -> RefIndex? {
        guard worthIndexing(doc) else { return nil }
        let texts = (0..<doc.pageCount).map { doc.page(at: $0)?.string ?? "" }
        // Chapters from the outline: top-level entries "2 General properties of schemes", "Appendix A …".
        var outline: [(id: String, title: String, firstPage: Int)] = []
        if let root = doc.outlineRoot {
            let entry = try! NSRegularExpression(pattern: #"^\s*(?:Chapter\s+|Appendix\s+)?(\d{1,2}|[IVX]{1,4}|[A-H])\.?\s+(\S.*)$"#)
            for i in 0..<root.numberOfChildren {
                guard let c = root.child(at: i), let label = c.label, let page = c.destination?.page else { continue }
                let ns = label as NSString
                guard let m = entry.firstMatch(in: label, range: NSRange(location: 0, length: ns.length)) else { continue }
                let p = doc.index(for: page)
                guard p != NSNotFound else { continue }
                outline.append((ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)), p))
            }
        }
        let index = RefIndex(texts: texts, outline: outline) { p, range in
            // At the margin, well apart from the text beside it.
            // Measured from the parentheses to the nearest ink, not to the space beside them: from the
            // bare number to that space is about the width of ")" whatever the layout.
            guard let page = doc.page(at: p), let text = page.string as NSString?,
                  let label = page.selection(for: NSRange(location: range.location - 1, length: range.length + 2))?.bounds(for: page)
            else { return false }
            let lineRange = text.lineRange(for: range)
            let before = NSRange(location: lineRange.location, length: range.location - 1 - lineRange.location)
            let afterStart = range.location + range.length + 1
            let after = NSRange(location: afterStart, length: max(0, lineRange.location + lineRange.length - afterStart))
            func extent(_ r: NSRange) -> CGRect? {
                var a = r.location, e = r.location + r.length
                while a < e, let u = UnicodeScalar(text.character(at: a)), CharacterSet.whitespacesAndNewlines.contains(u) { a += 1 }
                while e > a, let u = UnicodeScalar(text.character(at: e - 1)), CharacterSet.whitespacesAndNewlines.contains(u) { e -= 1 }
                guard a < e, let sel = page.selection(for: NSRange(location: a, length: e - a)) else { return nil }
                return sel.bounds(for: page)
            }
            if let b = extent(before) { return label.minX - b.maxX >= 12 }
            if let a = extent(after) { return a.minX - label.maxX >= 12 }
            return false
        }
        // Do kind words name other kinds often (Lemma 22.2 → Theorem 22.2)? Then kinds are counted apart.
        var named = 0, other = 0
        let family: Set<String> = ["theorem", "proposition", "lemma", "corollary"]
        for (p, text) in texts.enumerated() {
            for t in index.tokens(pageIndex: p, text: text) {
                guard let target = t.target, let word = t.text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "(" }).first else { continue }
                let a = kindRoot(String(word)), b = kindRoot(target.kind)
                guard family.contains(a), family.contains(b), word.first?.isUppercase == true else { continue }
                named += 1
                if a != b { other += 1 }
            }
        }
        index.exactKinds = other >= 5 && other * 5 >= named
        // Sections: outline entries numbered like "9.1 Intersection theory" whose heading is found
        // on its page (or the next) as a line starting with that number.
        if let root = doc.outlineRoot {
            var tops: [(start: Int, top: Int)] = []
            var chapterTops: [String: Int] = [:]
            let chapterEntry = try! NSRegularExpression(pattern: #"^\s*(?:Chapter|CHAPTER|Appendix|APPENDIX)?\s*([IVX]{1,5}|\d{1,2}|[A-H])\b"#)
            var sections: [String: [(target: RefTarget, top: Int)]] = [:]
            func walk(_ o: PDFOutline, top: Int, depth: Int) {
                for i in 0..<o.numberOfChildren {
                    guard let c = o.child(at: i) else { continue }
                    let t = depth == 0 ? i : top
                    let dest = c.destination ?? (c.action as? PDFActionGoTo)?.destination
                    if let pg = dest?.page {
                        let pi = doc.index(for: pg)
                        if depth == 0, pi != NSNotFound {
                            tops.append((pi, i))
                            let l = (c.label ?? "") as NSString
                            if let m = chapterEntry.firstMatch(in: l as String, range: NSRange(location: 0, length: l.length)) {
                                chapterTops[l.substring(with: m.range(at: 1))] = i
                            }
                        }
                        let label = c.label ?? ""
                        let lns = label as NSString
                        if pi != NSNotFound, let m = sectionEntry.firstMatch(in: label, range: NSRange(location: 0, length: lns.length)) {
                            let number = lns.substring(with: m.range(at: 1))
                            let kind = depth == 0 ? "Chapter" : "Section"
                            let title = lns.substring(from: m.range.location + m.range.length)
                            if let target = heading(texts, number: number, title: title, kind: kind, pages: [pi, pi - 1, pi + 1, pi - 2]) {
                                sections[number, default: []].append((target, t))
                            }
                        }
                    }
                    walk(c, top: t, depth: depth + 1)
                }
            }
            walk(root, top: -1, depth: 0)
            var topOfPage = [Int](repeating: -1, count: texts.count)
            for (k, e) in tops.sorted(by: { $0.start < $1.start }).enumerated() {
                let end = k + 1 < tops.count ? tops.sorted(by: { $0.start < $1.start })[k + 1].start : texts.count
                for q in e.start..<max(e.start, end) { topOfPage[q] = e.top }
            }
            index.sectionTargets = sections
            if !sections.isEmpty { index.sectionsSource = "the outline" }
            index.topOfPage = topOfPage
            index.topOfChapter = chapterTops
        }
        index.citeTargets = bibliography(texts)
        index.dashTargets = dashLabels(texts)
        index.printedPages = printedPageNumbers(doc, texts: texts)
        index.pagesSource = index.printedPages.isEmpty ? "none" : hasOwnPageLabels(doc) ? "the page labels" : "the page headers"
        index.listingTokens = listingTokens(doc, texts: texts, printed: index.printedPages)
        if index.sectionTargets.isEmpty { index.sectionsFromContents(texts) }
        return index
    }

    // MARK: Sections

    /// A section's heading on one of `pages`, tried in order: a line starting with the number (or
    /// "Chapter N"), with a word of the title on it or on the next line, and no page number at its
    /// end (a running header).
    static func heading(_ texts: [String], number: String, title: String, kind: String, pages: [Int]) -> RefTarget? {
        let word = title.split(whereSeparator: { !$0.isLetter }).first { $0.count >= 4 }.map { String($0.prefix(6)) } ?? ""
        let pat = "(?mi)^[ \\t]*(?:§[ \\t]*|Chapter[ \\t]+|Section[ \\t]+)?(" + NSRegularExpression.escapedPattern(for: number) + ")\\.?(?:[ \\t]|$)"
        guard !word.isEmpty, let r = try? NSRegularExpression(pattern: pat) else { return nil }
        for q in pages where q >= 0 && q < texts.count {
            let ts = texts[q] as NSString
            // The page's first line is its running header; the heading is further down if it is there at all.
            let firstLine = ts.lineRange(for: NSRange(location: 0, length: 0))
            let hits = r.matches(in: texts[q], range: NSRange(location: 0, length: ts.length))
            let ordered = hits.filter { $0.range.location >= firstLine.location + firstLine.length } + hits.filter { $0.range.location < firstLine.location + firstLine.length }
            for h in ordered {
                let line = ts.lineRange(for: h.range)
                let text = ts.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
                let next = line.location + line.length < ts.length ? ts.substring(with: ts.lineRange(for: NSRange(location: line.location + line.length, length: 0))) : ""
                guard text.contains(word) || next.contains(word) else { continue }
                if text.range(of: #"\s\d{1,4}$"#, options: .regularExpression) != nil { continue }
                return RefTarget(key: RefKey(scope: nil, ns: .statement, number: number), kind: kind, pageIndex: q, labelRange: h.range(at: 1))
            }
        }
        return nil
    }

    /// Sections and chapters from the printed contents, for books without an outline of their own:
    /// "I.1 Affine Schemes . . . 7", "III Projective Schemes 91", each found as a heading in the
    /// text, in order.
    func sectionsFromContents(_ texts: [String]) {
        // The contents: a "Contents" line in the front matter and the listing pages right after it.
        guard let first = (0..<min(40, texts.count)).first(where: { p in
            texts[p].components(separatedBy: "\n").contains { Self.contentsLine.firstMatch(in: $0.trimmingCharacters(in: .whitespaces), range: NSRange(location: 0, length: ($0.trimmingCharacters(in: .whitespaces) as NSString).length)) != nil }
        }) else { return }
        var pages = [first]
        while let q = pages.last.map({ $0 + 1 }), q < texts.count, listingTokens[q] != nil { pages.append(q) }
        let entry = Self.re(#"(?<![\w.])((?:[IVX]{1,5}|\d{1,2})(?:\.\d{1,2}){0,3})[ \t]+(?![IVX]{1,5}\.\d)([A-Z][^\n]*?)(?:(?:[ \t]*\.){2,}[ \t]*(\d{1,4})?|[ \t]+(\d{1,4}))?[ \t]*(?=\n|$|[ \t]+(?:[IVX]{1,5}|\d{1,2})\.\d)"#)
        var entries: [(number: String, title: String, page: Int?)] = []
        for p in pages {
            let t = texts[p] as NSString
            for m in entry.matches(in: texts[p], range: NSRange(location: 0, length: t.length)) {
                let pr = m.range(at: 3).location != NSNotFound ? m.range(at: 3) : m.range(at: 4)
                let page = pr.location != NSNotFound ? printedPages[t.substring(with: pr)] : nil
                entries.append((t.substring(with: m.range(at: 1)), t.substring(with: m.range(at: 2)), page))
            }
        }
        // A number without a point is a chapter when sections are numbered under it ("II" over "II.1").
        // Numbers without a point are sections only in a contents with no chapters at all, read in
        // order 1, 2, 3 (a paper); in a book they are sections of a chapter that only its place tells.
        let dotted = Set(entries.map(\.number).filter { $0.contains(".") }.compactMap { $0.split(separator: ".").first.map(String.init) })
        let plain = entries.map(\.number).filter { !$0.contains(".") && !dotted.contains($0) }
        let flat = dotted.isEmpty && !pages.contains { texts[$0].range(of: "chapter", options: .caseInsensitive) != nil }
            && plain.allSatisfy { Int($0) != nil } && plain.compactMap { Int($0) } == Array(1...max(1, plain.count)).prefix(plain.count).map { $0 }
        entries = entries.filter { $0.number.contains(".") || dotted.contains($0.number) || flat }
        var sections: [String: [(target: RefTarget, top: Int)]] = [:]
        var chapterTops: [String: Int] = [:], tops: [(start: Int, top: Int)] = []
        var top = -1, last = pages.last! + 1
        for e in entries {
            let chapter = !e.number.contains(".") && dotted.contains(e.number)
            let candidates = e.page.map { [$0, $0 - 1, $0 + 1, $0 - 2] } ?? Array(last..<min(texts.count, last + 60))
            guard let target = Self.heading(texts, number: e.number, title: e.title, kind: chapter ? "Chapter" : "Section",
                                            pages: candidates.filter { $0 > pages.last! }) else { continue }
            if chapter { top += 1; chapterTops[e.number] = top; tops.append((target.pageIndex, top)) }
            sections[e.number, default: []].append((target, top))
            last = target.pageIndex
        }
        guard sections.count >= 3 else { return }
        var topOfPage = [Int](repeating: -1, count: texts.count)
        for (k, e) in tops.enumerated() {
            let end = k + 1 < tops.count ? tops[k + 1].start : texts.count
            for q in e.start..<max(e.start, end) { topOfPage[q] = e.top }
        }
        sectionTargets = sections
        sectionsSource = "the printed contents"
        self.topOfPage = topOfPage
        topOfChapter = chapterTops
    }

    // MARK: Statements numbered "I-27"

    /// "Definition I-27." at the start of a line, by "I-27"; a number found twice is dropped, and
    /// a book needs a handful of them.
    static func dashLabels(_ texts: [String]) -> [String: RefTarget] {
        var found: [String: [RefTarget]] = [:]
        for (p, text) in texts.enumerated() {
            let s = text as NSString
            for m in dashLabel.matches(in: text, range: NSRange(location: 0, length: s.length)) {
                let key = s.substring(with: m.range(at: 2)) + "-" + s.substring(with: m.range(at: 3))
                let range = NSRange(location: m.range(at: 1).location, length: m.range(at: 3).location + m.range(at: 3).length - m.range(at: 1).location)
                found[key, default: []].append(RefTarget(key: RefKey(scope: nil, ns: .statement, number: key), kind: s.substring(with: m.range(at: 1)), pageIndex: p, labelRange: range))
            }
        }
        let once = found.compactMapValues { $0.count == 1 ? $0[0] : nil }
        return once.count >= 5 ? once : [:]
    }

    // MARK: Bibliography

    /// The bibliography's entries by key: lines starting "[key]" after the last "References" heading;
    /// none when a key occurs twice (books whose keys restart for every author).
    static func bibliography(_ texts: [String]) -> [String: RefTarget] {
        var found: [String: [RefTarget]] = [:]
        var inBib = false
        // The last such heading: the bibliography is at the end; a contents may name it earlier.
        var lastHead: (page: Int, at: Int)?
        for (p, text) in texts.enumerated() {
            let s = text as NSString
            s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: .byLines) { line, r, _, _ in
                guard let l = line?.trimmingCharacters(in: .whitespaces) else { return }
                if bibHead.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length)) != nil { lastHead = (p, r.location) }
            }
        }
        guard let head = lastHead else { return [:] }
        for (p, text) in texts.enumerated() where p >= head.page {
            let s = text as NSString
            s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: .byLines) { line, r, _, _ in
                guard let line else { return }
                let l = line.trimmingCharacters(in: .whitespaces)
                let lr = NSRange(location: 0, length: (l as NSString).length)
                if p == head.page && r.location == head.at { inBib = true; return }
                guard inBib, let m = bibEntry.firstMatch(in: l, range: lr) else { return }
                let lead = (line as NSString).range(of: "[").location
                let key = (l as NSString).substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let label = NSRange(location: r.location + lead, length: m.range(at: 1).location + m.range(at: 1).length + 1)
                found[key, default: []].append(RefTarget(key: RefKey(scope: nil, ns: .statement, number: key), kind: "Citation", pageIndex: p, labelRange: label))
            }
        }
        // A key twice: keys restart for every author ("Nagata [1], [2]"), and none can be told apart.
        guard found.count >= 2, found.values.allSatisfy({ $0.count == 1 }) else { return [:] }
        return found.mapValues { $0[0] }
    }

    // MARK: Printed pages

    /// Printed page numbers and the page each is on: from the document's page labels when it has
    /// its own ("i", "ii", …, "1", "2"), otherwise read from the numbers at the top or bottom of
    /// its pages. Empty when neither tells.
    /// Whether the document labels its pages itself ("i", "ii", …, "1"), not just 1, 2, 3.
    static func hasOwnPageLabels(_ doc: PDFDocument) -> Bool {
        (0..<doc.pageCount).contains { i in doc.page(at: i)?.label.map { $0 != "\(i + 1)" } ?? false }
    }

    static func printedPageNumbers(_ doc: PDFDocument, texts: [String]) -> [String: Int] {
        let n = doc.pageCount
        let labels = (0..<n).map { doc.page(at: $0)?.label }
        if hasOwnPageLabels(doc) {
            var map: [String: Int] = [:], twice = Set<String>()
            for (i, l) in labels.enumerated() {
                guard let l = l?.trimmingCharacters(in: .whitespaces).lowercased(), !l.isEmpty else { continue }
                if map[l] != nil { twice.insert(l) } else { map[l] = i }
            }
            for l in twice { map[l] = nil }
            return map
        }
        // "26 Prime ideals" at the top, "vii" or "12" at the bottom: (page, printed number).
        let head = re(#"^\s*(\d{1,4})(?:\s|$)"#), tail = re(#"(?:^|\s)(\d{1,4})\s*$"#)
        var seen: [(page: Int, number: Int)] = []
        for (i, t) in texts.enumerated() {
            let ls = t.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            var numbers = Set<Int>()
            for l in [ls.first, ls.last].compactMap({ $0 }) {
                for r in [head, tail] {
                    if let m = r.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length)),
                       let v = Int((l as NSString).substring(with: m.range(at: 1))), v >= 1, v <= n { numbers.insert(v) }
                }
            }
            for v in numbers where i - v >= -1 { seen.append((i, v)) }
        }
        // A number counts when another one near it agrees on the offset (stray OCR digits do not).
        let agreed = seen.filter { a in seen.contains { b in b.page != a.page && abs(b.page - a.page) <= 20 && b.page - b.number == a.page - a.number } }
        guard agreed.count >= 5 else { return [:] }
        let top = agreed.map(\.number).max()!
        var map: [String: Int] = [:]
        for v in 1...top {
            // The offset of the nearest agreed page numbers.
            let near = agreed.sorted { (abs($0.number - v), $0.page) < (abs($1.number - v), $1.page) }.prefix(3)
            // The offset most of them agree on; on a tie, the nearest one's.
            let votes = Dictionary(grouping: near, by: { $0.page - $0.number }).mapValues(\.count)
            let best = votes.values.max()!
            let offset = near.first { votes[$0.page - $0.number] == best }!.page - near.first { votes[$0.page - $0.number] == best }!.number
            let i = v + offset
            if i >= 0, i < n { map["\(v)"] = i }
        }
        return map
    }

    /// Page numbers on contents and index pages: "injective hull, 145, 280", a contents entry's
    /// number at the right margin (and its title, on the same row), each a jump to that page.
    static func listingTokens(_ doc: PDFDocument, texts: [String], printed: [String: Int]) -> [Int: [RefToken]] {
        guard !printed.isEmpty else { return [:] }
        let page = #"(?:\d{1,4}|[ivxl]{1,6})"#
        let commaRun = re(#",[ \t]*("# + page + #"(?:[ \t]*,[ \t]*"# + page + #")*)[ \t]*,?[ \t]*$"#)
        let alone = re(#"^("# + page + #"(?:[ \t]*,[ \t]*"# + page + #")*)[ \t]*,?$"#)
        let trailing = re(#"[A-Za-z][^\d\n]*?[ \t.]("# + page + #")$"#)
        let number = re(page)
        let ownNumber = Dictionary(printed.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        var result: [Int: [RefToken]] = [:]
        for (p, text) in texts.enumerated() {
            let s = text as NSString
            var lines: [NSRange] = []
            s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: [.byLines, .substringNotRequired]) { _, r, _, _ in
                var a = r.location, e = r.location + r.length
                while a < e, let u = UnicodeScalar(s.character(at: a)), CharacterSet.whitespaces.contains(u) { a += 1 }
                while e > a, let u = UnicodeScalar(s.character(at: e - 1)), CharacterSet.whitespaces.contains(u) { e -= 1 }
                if e > a { lines.append(NSRange(location: a, length: e - a)) }
            }
            // Lines ending in page numbers: 0 after a comma (an index), 1 numbers alone, 2 after a title.
            var cands: [(line: Int, kind: Int, numbers: [NSRange])] = []
            for (k, r) in lines.enumerated() {
                let l = s.substring(with: r), lr = NSRange(location: 0, length: (l as NSString).length)
                func nums(_ g: NSRange) -> [NSRange] { number.matches(in: l, range: g).map { NSRange(location: r.location + $0.range.location, length: $0.range.length) } }
                if let m = commaRun.firstMatch(in: l, range: lr) { cands.append((k, 0, nums(m.range(at: 1)))) }
                else if let m = alone.firstMatch(in: l, range: lr) { cands.append((k, 1, nums(m.range(at: 1)))) }
                else if let m = trailing.firstMatch(in: l, range: lr) { cands.append((k, 2, nums(m.range(at: 1)))) }
            }
            // A contents or index page is mostly such lines; a page of references ends its lines
            // in other works' pages. A paper's contents is a block under a "Contents" line, on a page
            // that is otherwise text: the entries right below it, up to the first line that is not one.
            let listingPage = lines.count >= 8 && cands.count >= 8 && cands.count * 10 >= lines.count * 3
                && Self.year.numberOfMatches(in: text, range: NSRange(location: 0, length: s.length)) < 4
            if !listingPage {
                guard let head = lines.firstIndex(where: { Self.contentsLine.firstMatch(in: s.substring(with: $0), range: NSRange(location: 0, length: $0.length)) != nil }) else { continue }
                var block: [(line: Int, kind: Int, numbers: [NSRange])] = []
                for c in cands where c.line > head && c.kind != 0 {
                    guard c.line == head + 1 + block.count else { break }
                    block.append(c)
                }
                guard block.count >= 3 else { continue }
                cands = block
            }
            guard let pg = doc.page(at: p) else { continue }
            func box(_ r: NSRange) -> CGRect? {
                guard let b = pg.selection(for: r)?.bounds(for: pg), !b.isEmpty else { return nil }
                return b
            }
            let boxes = lines.map(box)
            guard let right = boxes.compactMap({ $0?.maxX }).max(), let left = boxes.compactMap({ $0?.minX }).min() else { continue }
            func atRight(_ b: CGRect) -> Bool { b.maxX >= right - 15 && b.minX >= left + (right - left) / 2 }
            let candLines = Set(cands.map(\.line))
            var tokens: [RefToken] = []
            var column: [(range: NSRange, target: Int)] = []   // contents numbers at the right margin, in order
            for c in cands {
                let edge = c.line == 0 || c.line == lines.count - 1
                let afterComma = c.line > 0 && s.substring(with: lines[c.line - 1]).hasSuffix(",")
                for r in c.numbers {
                    let v = s.substring(with: r).lowercased()
                    if edge, ownNumber[p] == v { continue }   // the page's own number
                    guard let target = printed[v], target != p else { continue }
                    let ok: Bool
                    switch c.kind {
                    case 0: ok = true
                    case 1: ok = afterComma || (c.numbers.count == 1 && box(r).map(atRight) == true)
                    default: ok = box(r).map(atRight) == true
                    }
                    guard ok else { continue }
                    if c.kind != 0 && !afterComma { column.append((r, target)) }
                    tokens.append(RefToken(pageIndex: p, range: r, text: s.substring(with: r), resolution: .target(.page(v, at: target))))
                }
            }
            // A contents column reads in order; numbers out of order are something else, and none are used.
            let rises = zip(column, column.dropFirst()).filter { $0.target <= $1.target }.count
            if column.count >= 2, rises * 10 < (column.count - 1) * 7 {
                let drop = Set(column.map(\.range.location))
                tokens.removeAll { drop.contains($0.range.location) }
                column = []
            }
            // The contents' titles: on the same line before the number, or on the same row to its left.
            // Only in the front matter: an index entry's title may have several pages.
            for (r, target) in column where p < max(12, texts.count / 6) {
                guard let b = box(r) else { continue }
                let v = s.substring(with: r).lowercased()
                let line = lines.first { NSLocationInRange(r.location, $0) }!
                var titles: [NSRange] = []
                if line.location < r.location {
                    var e = r.location
                    while e > line.location, let u = UnicodeScalar(s.character(at: e - 1)), " \t.".unicodeScalars.contains(u) { e -= 1 }
                    // A line that holds more than one entry ("2. Examples … 3. Rees algebras … 32", as some
                    // text layers run a contents together) has no title of its own to give.
                    // On the same row too: a text layer may put another row's number at a line's end.
                    let title = NSRange(location: line.location, length: e - line.location)
                    if e > line.location, let tb = box(title), abs(tb.midY - b.midY) <= b.height * 0.6 { titles.append(title) }
                } else {
                    for (k, l) in lines.enumerated() where !candLines.contains(k) {
                        guard let lb = boxes[k], lb.maxX < b.minX, abs(lb.midY - b.midY) <= b.height * 0.6 else { continue }
                        titles.append(l)
                    }
                }
                titles.removeAll { s.substring(with: $0).range(of: #"\S\s+(?:\d{1,2}|[IVX]{1,5})(?:\.\d{1,2})*\.?\s+[A-Z]"#, options: .regularExpression) != nil }
                for t in titles {
                    tokens.append(RefToken(pageIndex: p, range: t, text: s.substring(with: t), resolution: .target(.page(v, at: target))))
                }
            }
            if !tokens.isEmpty { result[p] = tokens }
        }
        return result
    }
}
