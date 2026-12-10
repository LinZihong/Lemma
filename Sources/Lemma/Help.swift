import AppKit
import SwiftUI

struct HelpView: View {
    private let rows: [(String, String)] = [
        ("Comment on selected text", "⌃⌘N  (goes in the margin beside it)"),
        ("Place a comment anywhere", "⌃⌘N with nothing selected, then click"),
        ("Finish writing", "⌘↩  or  Esc  or click the page"),
        ("Edit a comment", "Double-click it, or select it and press ↩"),
        ("Fold / unfold a comment", "Click its number, or select it and press Space"),
        ("Fold / unfold all", "⌥⇧⌘←  /  ⌥⇧⌘→"),
        ("Peek at a folded comment", "Hover over its number"),
        ("Next / previous comment", "⌃⌘↓  /  ⌃⌘↑"),
        ("Move · delete a comment", "Drag it · select it and press ⌫"),
        ("Highlight selection", "⌃⌘H"),
        ("Preview a reference (Theorem 2.1, (3.4), [12])", "Hover over the link; ⌘[ to come back after clicking"),
        ("Find in the paper · filter your notes", "⌘F  ·  ⌥⌘F"),
        ("Contents · pages · notes", "⌥⌘2  ·  ⌥⌘3  ·  ⌥⌘4"),
        ("Hide comments on the page", "⇧⌘H"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Writing in the margin").font(.custom("LMRoman10-Regular", size: 24))
            Text("Comments are LaTeX: write text normally and math between $…$ or \\[…\\]. \\emph, \\textbf, itemize/enumerate, align, pmatrix, CD diagrams and \\newcommand all work. Your own macros live in Settings → Macros.")
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 7) {
                ForEach(rows, id: \.0) { row in
                    GridRow {
                        Text(row.0)
                        Text(row.1).foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            Text("Comments are saved into the PDF exactly as you see them, typeset or folded, so they look the same in Preview, Acrobat, Skim or a browser. Their LaTeX source is the comment text other readers show. Notes made in other readers appear in Lemma\u{2019}s Notes list, with any $…$ typeset; double-click one to turn it into a LaTeX comment.")
                .fixedSize(horizontal: false, vertical: true)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 560)
    }
}

final class HelpWindowController: NSWindowController {
    static let shared = HelpWindowController()

    init() {
        let window = NSWindow(contentViewController: NSHostingController(rootView: HelpView()))
        window.title = "Lemma Help"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }
}
