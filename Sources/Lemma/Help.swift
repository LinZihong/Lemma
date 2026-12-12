import AppKit
import SwiftUI

struct HelpView: View {
    private let rows: [(String, String)] = [
        ("Note on selected text", "⌃⌘N"),
        ("Note anywhere", "⌃⌘N with nothing selected, then click"),
        ("Finish writing · discard the edit", "⌘↩, Esc or click the page  ·  ⌘."),
        ("Open or close a note", "Click its icon or its passage; click the page or press Esc to fold it"),
        ("Open · close all notes", "⌥⇧⌘→  ·  ⌥⇧⌘←"),
        ("Edit a note", "Double-click its card, or select it and press ↩"),
        ("Next / previous note", "⌃⌘↓  /  ⌃⌘↑"),
        ("Move · delete a note", "Drag it · select it and press ⌫"),
        ("Highlight selection", "⌃⌘H"),
        ("Preview a reference (Theorem 2.1, (3.4), [12])", "Hover over the link; ⌘[ or ‹ to come back after clicking, ⌘] or › to go forward"),
        ("Follow a reference in a book without links", "Hold ⌘ over “(5.3)” or “Theorem 4.3” to preview it; ⌘-click to go there"),
        ("Come back to a place", "⌘D remembers it; Go ▸ Recent Places lists where you have been"),
        ("Find in the paper · filter your notes", "⌘F  ·  ⌥⌘F"),
        ("Contents · pages · notes", "⌥⌘2  ·  ⌥⌘3  ·  ⌥⌘4"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Writing in the margin").font(.custom("Charter-Roman", size: 24))
            Text("Notes are LaTeX: write text normally and math between $…$ or \\[…\\]. \\emph, \\textbf, itemize/enumerate, align, pmatrix, CD diagrams and \\newcommand all work. Your own macros live in Settings → Macros.")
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
            Text("Each note is an ordinary PDF annotation, a highlight with a note or a sticky note, whose text is its LaTeX source, so other readers show it, and Preview can edit a note on a highlight. Lemma typesets it on screen. To send someone the typeset notes, use File → Export Reading Copy.")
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
