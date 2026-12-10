import AppKit
import PDFKit
import SwiftUI

enum Settings {
    static let defaultPreamble = """
    % Macros available in every comment. Edit freely.
    \\newcommand{\\N}{\\mathbb{N}}
    \\newcommand{\\Z}{\\mathbb{Z}}
    \\newcommand{\\Q}{\\mathbb{Q}}
    \\newcommand{\\R}{\\mathbb{R}}
    \\newcommand{\\C}{\\mathbb{C}}
    \\newcommand{\\F}{\\mathbb{F}}
    \\newcommand{\\eps}{\\varepsilon}
    \\DeclareMathOperator{\\Hom}{Hom}
    \\DeclareMathOperator{\\End}{End}
    \\DeclareMathOperator{\\Aut}{Aut}
    \\DeclareMathOperator{\\Spec}{Spec}
    \\DeclareMathOperator{\\rank}{rank}
    \\DeclareMathOperator{\\tr}{tr}
    """

    private static let d = UserDefaults.standard

    static func registerDefaults() {
        d.register(defaults: [
            "preamble": defaultPreamble,
            "fontSize": 10.0,
            "maxWidth": 220.0,
            "noteColor": NoteColor.yellow.rawValue,
        ])
    }

    /// The preamble with TeX comments stripped (MathJax doesn't treat % as a comment
    /// inside a definition block the way LaTeX does).
    static var preamble: String { stripComments(d.string(forKey: "preamble") ?? defaultPreamble) }

    /// Global macros plus the paper's own (stored in the PDF as /LemmaMacros).
    static func preamble(for doc: PDFDocument?) -> String {
        let paper = PaperMacros.get(doc)
        return paper.isEmpty ? preamble : preamble + "\n" + stripComments(paper)
    }

    static func stripComments(_ raw: String) -> String {
        raw.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var out = ""
            var prev: Character = " "
            for c in line {
                if c == "%" && prev != "\\" { break }
                out.append(c); prev = c
            }
            return out
        }.joined(separator: "\n")
    }

    static var authorName: String {
        let custom = (d.string(forKey: "authorName") ?? "").trimmingCharacters(in: .whitespaces)
        if !custom.isEmpty { return custom }
        return NSFullUserName().isEmpty ? NSUserName() : NSFullUserName()
    }
    /// Comments on a selection go in the margin (when there is room) or just below the passage.
    static var prefersMargin: Bool { d.object(forKey: "placeInMargin") as? Bool ?? true }
    static var fontSize: CGFloat { CGFloat(d.double(forKey: "fontSize")) }
    static var maxWidth: CGFloat { CGFloat(d.double(forKey: "maxWidth")) }
    static var noteColor: NoteColor {
        get { NoteColor(rawValue: d.string(forKey: "noteColor") ?? "") ?? .yellow }
        set { d.set(newValue.rawValue, forKey: "noteColor") }
    }
}

// MARK: - Settings window

struct SettingsView: View {
    @AppStorage("preamble") private var preamble = Settings.defaultPreamble
    @AppStorage("fontSize") private var fontSize = 10.0
    @AppStorage("maxWidth") private var maxWidth = 220.0
    @AppStorage("noteColor") private var noteColor = NoteColor.yellow.rawValue
    @AppStorage("placeInMargin") private var placeInMargin = true
    @AppStorage("authorName") private var authorName = ""

    var body: some View {
        Form {
            Section {
                TextEditor(text: $preamble)
                    .font(.system(size: 12, design: .monospaced))
                    .autocorrectionDisabled()
                    .frame(minHeight: 200)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                HStack {
                    Text("Use \\newcommand, \\def and \\DeclareMathOperator. Applies to all comments.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore Defaults") { preamble = Settings.defaultPreamble }
                        .controlSize(.small)
                }
            } header: {
                Text("Macros")
            }

            Section {
                HStack {
                    Text("Text size")
                    Slider(value: $fontSize, in: 8...14, step: 0.5)
                    Text(String(format: "%.1f pt", fontSize)).monospacedDigit().frame(width: 52, alignment: .trailing)
                }
                HStack {
                    Text("Maximum width")
                    Slider(value: $maxWidth, in: 140...400, step: 10)
                    Text("\(Int(maxWidth)) pt").monospacedDigit().frame(width: 52, alignment: .trailing)
                }
                Picker("Default color", selection: $noteColor) {
                    ForEach(NoteColor.allCases, id: \.rawValue) { c in
                        Label {
                            Text(c.title)
                        } icon: {
                            Image(nsImage: Swatch.image(c, diameter: 10))
                        }.tag(c.rawValue)
                    }
                }
                Picker("Comments on a selection", selection: $placeInMargin) {
                    Text("In the margin").tag(true)
                    Text("Below the passage").tag(false)
                }
                TextField("Your name", text: $authorName, prompt: Text(NSFullUserName()))
            } header: {
                Text("New comments")
            } footer: {
                Text("Sizes are in PDF points, so 10 pt matches the text of most articles. In a narrow margin a comment takes the margin\u{2019}s width. Your name is the author other PDF readers show.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 640)
        .onChange(of: preamble) { _, _ in Settings.didChange() }
    }
}

extension Settings {
    private static var pending: DispatchWorkItem?

    /// Debounced: re-typesets every open comment after the preamble changes.
    static func didChange() {
        pending?.cancel()
        let work = DispatchWorkItem {
            MathEngine.shared.invalidate()
            NotificationCenter.default.post(name: .lemmaSettingsChanged, object: nil)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}

enum Swatch {
    /// A colour dot; selected or not, it occupies the same frame, so nothing shifts on pick.
    static func image(_ c: NoteColor, diameter: CGFloat, selected: Bool = false, framed: Bool = false) -> NSImage {
        let size = framed ? diameter + 8 : diameter + (selected ? 6 : 0)
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let pad: CGFloat = framed ? 4 : (selected ? 3 : 0)
            let inner = rect.insetBy(dx: pad, dy: pad)
            c.accent.setFill()
            NSBezierPath(ovalIn: inner).fill()
            if selected {
                NSColor.labelColor.withAlphaComponent(0.6).setStroke()
                let ring = NSBezierPath(ovalIn: framed ? inner.insetBy(dx: -2.5, dy: -2.5) : rect.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                ring.stroke()
            }
            return true
        }
        return img
    }
}

final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    init() {
        let host = NSHostingController(rootView: SettingsView())
        let window = NSWindow(contentViewController: host)
        window.title = "Lemma Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }
}


/// Macros that belong to one paper travel inside its PDF, in the document
/// information dictionary (/LemmaMacros); other readers simply ignore them.
enum PaperMacros {
    static let key = PDFDocumentAttribute(rawValue: "LemmaMacros")

    static func get(_ doc: PDFDocument?) -> String {
        (doc?.documentAttributes?[key] as? String) ?? ""
    }

    static func set(_ text: String, on doc: PDFDocument) {
        var attrs = doc.documentAttributes ?? [:]
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { attrs.removeValue(forKey: key) } else { attrs[key] = t }
        doc.documentAttributes = attrs
    }
}
