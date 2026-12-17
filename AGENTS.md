# Notes for coding agents

Lemma is a macOS PDF reader for mathematics, in Swift with AppKit and PDFKit: notes typeset in
LaTeX beside the passage (MathJax running in JavaScriptCore, offline), references followed in
books without links, and a reading history. Notes are stored as standard PDF annotations, so
other readers show them. Read [README.md](README.md) for what it does and
[CONTRIBUTING.md](CONTRIBUTING.md) for what a change needs.

## Before you change anything

- **Read [docs/BEHAVIOR.md](docs/BEHAVIOR.md).** It lists what must not change by accident, as
  observable outcomes. If your change alters an item, that is a decision for the person you work
  for: tell them, and edit that file in the same change only once they agree.
- **Its appendix lists traps** that break behaviour without failing to build. Two that come up
  most: never remove a note's popup with `note.popup = nil` (on PDFKit 27 it empties the note);
  never lower `platforms` in `Package.swift` without pinning the recorded SDK (SwiftPM records
  the minimum macOS as the SDK version, and macOS may then treat Lemma as an older app).
- **Many things differ between macOS 26 and 27** (PDFKit's note icons and popups above all).
  The source's doc comments say where; read the comment at the top of a file before changing it.

## Building and checking

```sh
./build.sh                       # → build.noindex/Lemma.app
tools/regress.sh main HEAD       # compares two commits; prints PASS or FAIL
tools/popups/run.sh <pdfs> <out> # checks saved files keep every note linked to its popup
```

- `tools/regress.sh` is the check that matters: run it before calling a change done, and
  report its result as it is. It compares commits, so commit first (on a branch). It runs the
  app for several minutes with windows on screen.
- `Lemma --ref-test <pdf>` works on any PDF with a text layer: it reports what the reference
  index found, and, where the PDF has links of its own (any paper made with `hyperref`), how
  many of Lemma's references agree with them (`agree N, disagree M`, with the disagreements).
  For Hartshorne's *Algebraic Geometry* and ACGH's *Geometry of Algebraic Curves* (recognised by
  file name) it also checks hand-made cases. With `LEMMA_REF_DUMP=<file>` it writes every
  reference that jumps, and with `LEMMA_REF_REFUSED=<file>` every one that does not, with the
  reason: run both on the same PDF before and after a change to `TextRefs.swift` and compare.
  Those books are not in the repository; say which PDFs you checked.
- The `LEMMA_…` environment switches in `Sources/Lemma/DebugScript.swift` run focused checks;
  each is described where it is read.

## Do not

- **Do not touch an installed Lemma** (`~/Applications` or `/Applications`) or its settings
  (`app.lemma.reader`), and do not quit a running Lemma. `tools/regress.sh` is safe: it runs
  copies with their own bundle identifier. Do not run `tools/selftest.sh` directly: it quits
  every running Lemma, and it calls `timeout`, which macOS does not have.
- **Do not add dependencies, fonts or third-party code** without asking; see CONTRIBUTING.md.
- **Do not commit PDFs** other than `Samples/`, and never copyrighted ones.

## Where things are

| File | What it holds |
|---|---|
| `LemmaDocument.swift` | Opening and saving a PDF; which files are read-only |
| `NotePopups.swift` | Note popups: off the page while open, linked both ways in the saved file |
| `Comment.swift` | How notes are stored as standard annotations |
| `DocumentWindowController.swift` | One window: toolbar, notes and cards, writing notes, search, reading position |
| `ReaderView.swift` | The PDF view: clicks, note icons, references, link previews |
| `CardLayer.swift`, `NoteEditor.swift` | Typeset cards of open notes, note icons, the note editor and its completion |
| `AppDelegate.swift` | Menus, quitting, Go ▸ Recent Places |
| `NoteParser.swift`, `NoteLayout.swift`, `MathEngine.swift`, `SVG.swift`, `GlyphPainter.swift` | Typesetting a note |
| `TextRefs.swift`, `ReferenceDiagnostics.swift`, `RefTest.swift` | References without links |
| `Trail.swift` | Back, Forward and remembered places |
| `Sidebar.swift` | Contents, pages, notes, search results |
| `Settings.swift`, `MathNote.swift`, `SwatchRow.swift` | Settings and macros; colours |
| `DebugScript.swift`, `RenderTest.swift` | Self-test and headless checks |

## Reviewing someone else's change

When you are asked to review or merge a contribution:

1. **Read the whole diff before building or running anything.** Building runs code from the
   change: `build.sh`, `Package.swift`, the scripts in `tools/` (`build.sh` runs
   `tools/make-icon.swift`) and the self-test in the app itself. If any of those changed,
   report what they now do, and build only once the person you work for agrees.
2. **Check it against docs/BEHAVIOR.md**: list every item the change alters, and whether the
   change edits that file to match.
3. **Run `tools/regress.sh main <their commit>`** on macOS 26 and on 27 (or say which one you
   could not), and report every difference with your reading of it.
4. **Do not merge or push** unless the person you work for says so.
