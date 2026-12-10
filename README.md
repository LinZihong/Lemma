# Lemma

A native macOS PDF reader for math papers, with comments you write in LaTeX.
It works like Preview, plus LaTeX comments.

## Using it

- **Comment on a passage:** select text and press **⌃⌘N** (or the red **Comment** button). The passage is highlighted and the comment goes in the margin beside it, like marginalia; if the margin is too narrow, it goes just below the passage.
- **Comment anywhere:** press ⌃⌘N with nothing selected, then click on the page.
- **Write:** type normal text, with math between `$…$` or `\[…\]`. The card on the page *is* the preview: it re-typesets as you type, while the LaTeX source sits in a glass panel underneath. While a formula is unfinished the card keeps its last good rendering; an error is mentioned only once you pause. Finish with **⌘↩**, **Esc** or a click on the page.
- **Fold:** click a folded comment's mark, or select a comment and press **Space**, to fold it to a small blank slip in the margin. Hover over the mark to peek at it. **⌥⇧⌘←/→** folds or unfolds every comment.
- **Navigate:** **⌃⌘↓/↑** jumps to the next or previous comment. Hovering a reference such as “Theorem 2.1”, “(3.4)” or “[12]” previews its target; **⌘[** comes back after you follow one.
- **Notes inspector** (⌥⌘4, right): every comment in reading order, typeset, with a filter field (⌥⌘F). Notes made in other PDF readers are listed too.
- **Edit, move, delete:** double-click to edit, drag to move, **⌫** to delete. **⌘Z** undoes all of it.
- **Export:** Tools → Export Notes as Markdown writes every comment, with the passage it refers to, as Markdown with LaTeX math.
- **Macros:** your own in Settings → Macros (`\R`, `\Z`, `\Hom` and others are defined by default). Macros that belong to one paper go in **Macros** at the top of the Notes panel (or Tools → Macros for This Paper); they are saved inside that PDF, so they travel with it.
- **Search:** results appear in the left sidebar with page and context, as in Preview; Return and ⇧Return step through them, and clearing the field puts the sidebar back.
- **Protected PDFs:** a signed PDF, or one whose permissions forbid comments, opens read-only (saving would break the signature). Encrypted PDFs that allow comments are fine; their encryption is kept.

Supported in comments: inline and display math, `align`, `gather`, `pmatrix`, `cases` and `CD` diagrams. Also `\newcommand`, `\DeclareMathOperator`, `\emph`, `\textbf`, `itemize` and `enumerate`, `theorem` and `proof` environments, quotes, dashes and `%` comments.

## Working with other PDF readers

Comments are saved as standard PDF annotations (Stamp, with the LaTeX source as the comment text, plus author, date and a unique ID). Their appearance is drawn into the file exactly as Lemma shows it, typeset or folded, as pure vector outlines with no embedded fonts, so other readers show the same thing. Checked with PDFKit (Preview, Skim, QuickLook), MuPDF, Poppler (Okular, Evince) and Ghostscript; Acrobat, Chrome and Firefox were not tested but read the same standard appearance streams.

- The highlight linked to a comment carries the comment's text too, so readers that list highlights show it.
- If someone edits a comment's text in another reader, Lemma picks up the edit when it opens the file and re-typesets it. "Restore Lemma's Version" is in the comment's menu.
- Sticky notes, text boxes and commented highlights from other readers appear in the Notes inspector, with any `$…$` typeset. **Make LaTeX** (or a double-click) turns one into a Lemma comment; a colleague's highlight or drawing is left as it was. Their Popup notes keep their links through Lemma's saves.
- On screen Lemma draws comments itself, crisply at any zoom; the card is baked into the PDF only when saving or printing.
- A paper's own macros are stored as `/LemmaMacros` in the document information dictionary, which other tools ignore.

## No TeX installation needed

Math is typeset by [MathJax](https://www.mathjax.org) 3.2.2 running inside JavaScriptCore. Surrounding text is set in Latin Modern (GUST Font License). Both are bundled in the app (about 4 MB), so everything runs offline.

## Building

```sh
./build.sh            # → build/Lemma.app (Apple silicon, macOS 26+, ad-hoc signed)
```

`Resources/lemma-mathjax.js` is generated from `mathjax/entry.js` by `mathjax/build-mathjax.sh`. Only rebuilding it needs node.

Developer tools:
- `tools/selftest.sh [outdir]` drives the UI on a copy of the sample paper (add, edit, fold, drag, undo, convert, save, reopen) and writes snapshots.
- `tools/run.sh` rebuilds, relaunches and screenshots the window; `tools/shot.sh` screenshots it.
- `Samples/sample-paper.tex` is the source of the sample paper.
