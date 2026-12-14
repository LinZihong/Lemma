# Lemma

A native macOS PDF reader for math papers, with notes you write in LaTeX.
It works like Preview, plus LaTeX notes.

## Using it

- **Note on a passage:** select text and press **⌃⌘N** (or the **Note** button). The passage is highlighted and you write the note straight away.
- **Note anywhere:** press ⌃⌘N with nothing selected, then click on the page. This makes a sticky note, shown with the same note icon as a note on a passage.
- **Write:** type normal text, with math between `$…$` or `\[…\]`. While you write, the note shows only its LaTeX source; it is typeset when you finish with **⌘↩**, **Esc** or a click on the page. **⌘.** discards the edit. A new note you leave empty disappears.
- **Reading notes:** notes are folded, as in Preview: a note on a passage shows the same small note icon Preview draws at the end of the passage. Click the icon or the passage and the typeset note opens right beside the icon, pointing at it; click again, click anywhere on the page, or press **Esc** to fold it back. Every click on the icon opens or closes, however fast you click. Settings → Showing notes can open them all by default. **⌥⇧⌘→ / ←** opens or closes every note.
- **Color:** a note and its highlight are one thing and share one color; change it from the editor's swatches or the note's menu.
- **Navigate:** **⌃⌘↓/↑** jumps to the next or previous note and opens it. Hovering a reference such as “Theorem 2.1”, “(3.4)” or “[12]” previews its target. **⌘[ ‹** and **⌘] ›** go back and forward through where you have been: places you jumped from (links, the outline, search, notes) and places you read for a while before scrolling far away. **⌘D** remembers this place; Go ▸ Recent Places lists them all. Where a book has no links of its own, **⌘-click** a reference such as “(5.3)”, “(II, Ex. 3.5)” or “Theorem 4.3” to go where it is stated; a section or chapter (“Section III.1”, “§2”, “Chapter 3”, found through the outline or the printed contents); a citation such as “[Har77]” to go to its entry in the bibliography; or a page number (“see p. 34”, an entry or its number in the contents, a page in the index) to go to that page (hold ⌘ to see what is clickable and preview it). Lemma reads the book’s numbering in the background and stays silent when unsure, such as for citations of other works.
- **Sidebar** (one, on the left): contents, pages and notes (⌥⌘2, ⌥⌘3, ⌥⌘4). The notes list shows every note in reading order, typeset, with a filter (⌥⌘F). Search results take the sidebar over while you search.
- **Edit, move, delete:** double-click an open note (the card, not the icon) to edit it, drag it to move it, **⌫** to delete it. **⌘Z** undoes all of it. The note's menu can also remove just the note and keep the highlight.
- **Export:** File → Export Reading Copy writes a copy with every note typeset on the page, for sending to people without Lemma. Tools → Export Notes as Markdown writes every note, with its passage, as Markdown with LaTeX math.
- **Macros:** your own in Settings → Macros (`\R`, `\Z`, `\Hom` and others are defined by default). Macros for one paper go in the Notes list's ⋯ menu (or Tools → Macros for This Paper); they are saved inside that PDF.
- **Search:** the magnifying glass in the toolbar (⌘F) opens the search field; it folds away again when you clear it.
- **Protected PDFs:** a signed PDF, or one whose permissions forbid comments, opens read-only. Encrypted PDFs that allow comments are fine; their encryption is kept.

Supported in notes: inline and display math, `align`, `gather`, `pmatrix`, `cases` and `CD` diagrams. Also `\newcommand`, `\DeclareMathOperator`, `\emph`, `\textbf`, `itemize` and `enumerate`, `theorem` and `proof` environments, quotes, dashes and `%` comments.

## Working with other PDF readers

Every note is an ordinary PDF annotation with its LaTeX source as the annotation text:

- A note on a passage is one **Highlight** (several lines are one annotation) whose text is the note. Preview shows it as a highlight with a note that you can read and edit there (checked); Lemma typesets the edited text next time. Skim and Acrobat read the same standard annotation (not checked).
- A note anywhere is a **Text** (sticky note) annotation. Other readers show the note icon and its text. Preview lists these but does not let you edit a sticky note written by PDFKit, so edit those in Lemma.
- Lemma writes no drawn appearance of its own: what other readers show is their own rendering of the highlight and note. The typeset card exists only on screen in Lemma, and in an exported reading copy.
- Notes made in other readers (highlights with text, sticky notes, text boxes) are Lemma notes too, with any `$…$` typeset.
- Private keys that other readers ignore: `/LemmaCard` on a note whose card you moved, and `/LemmaMacros` in the document information for the paper's macros.
- Files saved by earlier versions of Lemma (which stored notes as drawn stamps) are converted when you open them.

## No TeX installation needed

Math is typeset by [MathJax](https://www.mathjax.org) 3.2.2 running inside JavaScriptCore, and drawn as outlines. Note text is set in Charter by default, a macOS font, with math scaled to its x-height; New York, STIX Two, Iowan Old Style, Palatino, Latin Modern (bundled, GUST Font License) and San Francisco are in Settings. Everything runs offline.

## Building

```sh
./build.sh            # → build.noindex/Lemma.app (Apple silicon, macOS 26+, ad-hoc signed; ".noindex" keeps this copy out of Spotlight)
```

The app icon is drawn by `tools/make-icon.swift` (a homage to Grothendieck's 1971 Riemann–Roch note, drawn from scratch; its `small` variant is the 16 and 32 px master). Every other icon design explored is kept in `tools/icon-proposals/`.

`Resources/lemma-mathjax.js` is generated from `mathjax/entry.js` by `mathjax/build-mathjax.sh`. Only rebuilding it needs node.

Developer tools:
- `tools/selftest.sh [outdir]` drives the UI on a copy of the sample paper (add, edit, open and close, color, drag, delete, undo, search, reading copy, save, reopen) and writes snapshots.
- `tools/realshots.sh [outdir]` runs the same session on screen and captures the real window, including a burst of frames while the sidebar closes.
- `Lemma --inspect file.pdf` lists a file's annotations as Lemma reads them; `Lemma --font-sheet out.png` renders one note in every text font.
- `tools/run.sh` rebuilds, relaunches and screenshots the window; `tools/shot.sh` screenshots it.
- `Samples/sample-paper.tex` is the source of the sample paper.
