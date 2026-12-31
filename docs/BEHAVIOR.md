# How Lemma behaves

This is the list of what Lemma does that must not change by accident. Each item is something you
can **observe**: in the app, in a saved file, or in another reader such as Preview. How the code
gets there is free to change; these outcomes are not.

- **Where it applies.** Every item holds on macOS 26 and macOS 27. A port to another system (an
  older macOS, an Intel Mac) aims for the same outcomes there. It must leave them unchanged on 26
  and 27.
- **Changing an item.** Do it on purpose, in a change of its own, and edit this file in the same
  change. A change that alters an item without touching this file is a regression.
- **Where it came from.** Most items are written up in more detail in the source's comments and
  in the commit messages. The *Code* column says where to start reading.

**Before merging any change**, run `tools/regress.sh main <branch>` on macOS 26 and on 27. It
builds both, runs the checks marked `popups` and `selftest` below on each, and the open-only check
of F1, and prints PASS, or FAIL with every difference. It covers what those checks cover; the
items marked `by hand` and `Preview` still need a look.

How each item can be checked (the *Check* column):

| Mark | What it means |
|---|---|
| `popups` | `tools/popups/run.sh <dir-of-pdfs> <out>` prints OK or FAIL for each file |
| `selftest` | `tools/selftest.sh <out>` drives the app and writes snapshots, which you compare by eye with a run before the change |
| `LEMMA_…` | a focused run: `LEMMA_SELFTEST=<out> LEMMA_SELFTEST_FILE=<pdf> LEMMA_… build.noindex/Lemma.app/Contents/MacOS/Lemma`. Each is described where it is read in `Sources/Lemma/DebugScript.swift` |
| `ref-test` | `Lemma --ref-test <Hartshorne.pdf>` checks 61 cases. The PDF is not in the repo |
| `Preview` | open the saved file in Preview on macOS 26 and on 27 |
| `by hand` | no tool checks it yet: try it in the app |

---

## 1. The file

| # | What you observe | Check | Code |
|---|---|---|---|
| F1 | Opening a PDF and closing it without editing leaves the file **byte for byte** as it was, and the window never shows it as edited. | `LEMMA_SELFTEST_OPENONLY` | `LemmaDocument.read` |
| F2 | Saving writes only your own edits. Every other annotation in the file keeps its kind, its text and its order. | `popups` | `NotePopups.fileData` |
| F3 | Every note with text is saved as a standard PDF note (a Highlight whose text is the LaTeX, or a sticky note), with a popup linked to it both ways. **Preview on 26 and on 27 shows every note** Lemma saved, and can edit notes on highlights. | `popups`, `Preview` | `NotePopups` |
| F4 | A note on a selection that runs over several lines is one Highlight, so other readers show one note, not one per line. | `selftest`, `Preview` | `Comments` |
| F5 | A sticky note is saved with the standard 24 pt box, so other readers show it. | `popups`, `Preview` | `Comment.swift` (`stickySize`) |
| F6 | Lemma adds only two things of its own to a file: `/LemmaCard` (where a card was dragged) and `/LemmaMacros` (the paper's macros). Other readers ignore both. | `Lemma --inspect` | `Comment.swift`, `Settings.swift` |
| F7 | Highlight colours are opaque pastels, so a highlight looks the same while open in Lemma, after reopening, and in Preview. | `Preview` | `MathNote.swift` (`highlight`) |
| F8 | A signed PDF, a locked one, or one whose permissions forbid comments opens read-only, is never marked edited, and is never written. An encrypted PDF that allows comments saves normally and stays encrypted. | `by hand` | `LemmaDocument.readOnlyReason` |
| F9 | If Lemma cannot write a file that holds every note exactly as it is on screen, it refuses to save and says so. It never writes a file that loses a note. | `popups` | `NotePopups.fileData` |
| F10 | Notes made in other readers (highlights with text, sticky notes, text boxes) show and work as Lemma notes. An old Preview popup that lost its links, sitting where Preview puts a note's popup, is linked back to that note. | `popups`, `by hand` | `NotePopups.detach` |
| F11 | **File ▸ Export Reading Copy** writes a separate file with every note typeset on the page, the passages still highlighted, and no second note bubble beside each card. The original file is untouched. | `selftest` | `DocumentWindowController` (Sharing) |
| F12 | **Tools ▸ Export Notes as Markdown** writes every note, including one still being written, in reading order with its passage, the LaTeX kept as it is. | `by hand` | `DocumentWindowController` |
| F13 | **File ▸ Open in Preview** (**⌥⌘P**) shows the file in Preview with every note as it is now: changes are saved first, what is being written too, and the editor stays open. A file without changes is not written. | `by hand` | `LemmaDocument` |

## 2. Notes on screen

| # | What you observe | Check | Code |
|---|---|---|---|
| N1 | Every note with text shows **exactly one** icon beside it: never PDFKit's yellow square as well as Lemma's, and never none. The icon is the note bubble (`text.bubble.fill`) in the note's colour, crisp at any zoom, the same for a sticky note as for a passage. A highlight with an empty note from another app keeps PDFKit's icon, and clicking that icon opens Lemma's editor. | `LEMMA_SELFTEST_NOTEICON`, `LEMMA_SELFTEST_POPUPS` | `CardLayer`, `NotePopups` |
| N2 | After a jump (outline, link, reference, next note), the icons and open cards arrive in the same frame as the page, with no gap in which they are missing. | `LEMMA_SELFTEST_JUMP`, `LEMMA_SELFTEST_JUMPS` with `LEMMA_DEBUG_ICONTIMING=1` | `CardLayer` (pages in view) |
| N3 | Notes start folded, as in Preview, unless Settings says to open them. Which notes are open is never saved. | `selftest` | `DocumentWindowController` |
| N4 | Every click on an icon opens or closes its card, however fast the clicks come. Only the icon does: a click on the passage is a click on the paper (N7). Clicking the icon of the note being written finishes it and leaves it open. Dragging across a passage still selects text, and a link inside a passage is followed. | `selftest` | `ReaderView` (Mouse) |
| N5 | A card opens beside its icon, reaching toward it: to the right if there is room, otherwise just above (over lines already read), otherwise below the passage. It never covers its own passage or icon, and open cards never overlap. A card you dragged stays where you put it, also after reopening. | `selftest` | `DocumentWindowController` (Where cards go) |
| N6 | A card grows out of its icon only when you open it, not when it scrolls back into view or opens with the document. It is opaque at once, so its text never sits over the page's text, and it folds back into its icon. | `by hand` | `CardLayer` |
| N7 | A plain click on the paper (not on a note's icon, a card, a link or a selection; a noted passage counts as paper) folds the notes you opened by clicking, but not the note just finished by that click. Notes opened by default stay open. | `selftest` | `ReaderView`, `DocumentWindowController` |
| N8 | Lemma's notes never show PDFKit's yellow popup. The right-click menu offers Lemma's own items, not PDFKit's "Add Note", second "Remove Highlight" or style picker, and shows one row of colours: for what was clicked, not for the selection elsewhere. | `LEMMA_SELFTEST_JUMP` (menu), `by hand` | `ReaderView`, `PDFContextMenu` |
| N9 | A text box from another app whose text holds LaTeX is shown typeset on the page. The file is untouched. | `by hand` | `CardLayer` (`ForeignTextView`) |

## 3. Writing notes

| # | What you observe | Check | Code |
|---|---|---|---|
| W1 | **⌃⌘N** with text selected adds a note to that passage. With nothing selected, a hint asks you to click on the page where the note should go, and Esc cancels. **⌃⌘H** highlights without a note. | `selftest` | `DocumentWindowController` |
| W2 | While you write, the note shows its LaTeX source in place. **⌘↩** or **Esc** finishes and typesets it, and leaves its card open, whether the note is new, added to a highlight or was folded before. **⌘.** discards this round of edits and puts the note back as it was, in the file too if it was saved meanwhile. | `selftest` | `DocumentWindowController` (Writing notes) |
| W3 | A new note left empty disappears. A change of whitespace only is not a change. | `selftest` | same |
| W4 | The first keystroke marks the document edited. Quitting or closing while writing keeps the note being written. | `by hand` | `AppDelegate`, `LemmaDocument` |
| W5 | Adding, editing, deleting, recolouring and moving a note can each be undone and redone. Deleting a note you are still writing leaves no undo step. | `selftest` | `DocumentWindowController` (Undoable changes) |
| W6 | The colour picked in the toolbar is used by both buttons, by ⌃⌘H and by ⌃⌘N, until Lemma quits. Recolouring one note from its right-click menu changes only that note. Only Settings changes the default colour. | `by hand` | `DocumentWindowController` |
| W7 | The editor opens without scrolling the page unless it does not fit. An editor above its note grows upward, so it never covers the note. | `by hand` | `DocumentWindowController` |
| W8 | A note being written for the first time shows its icon beside the editor from the start, a note on a passage as a sticky note does; left empty, it goes with its icon. The editor is tinted in the note's colour, as its card is, follows the swatch picked, and stays light in dark mode. | `LEMMA_SELFTEST_FRESHNOTE` | `CardLayer` |
| W9 | Text replacements set up in System Settings (say "etale" to "étale") apply while you write a note, the last word before **⌘↩** included, but never inside math, a command's name or a label. Quotes and dashes are left as typed. | `by hand` | `NoteEditor` |
| W10 | While you write, **⌘↑** and **⌘↓** go to the start and end of the note, not to the first or last page. | `by hand` | `NoteEditor` |

## 4. Typesetting

| # | What you observe | Check | Code |
|---|---|---|---|
| T1 | Math is typeset with no TeX installation and with no network. | `by hand` (offline) | `MathEngine` |
| T2 | The README's list keeps working: `align`, `gather`, matrices, `cases`, `CD`; `theorem` and `proof`; lists; `\emph` and `\textbf`. | `Lemma --font-sheet`, `selftest` | `NoteParser`, `NoteLayout` |
| T3 | Notes are set in Charter unless Settings picks another font. Math is sized to match the prose font, between its x-height and its cap height. | `Lemma --font-sheet` | `NoteLayout` |
| T4 | Global macros and a paper's own macros both apply. Changing either re-typesets the open notes and the Notes list. A `%` comment in the macros is a comment. | `by hand` | `Settings` |

## 5. Back, Forward and remembered places

The distances and times below are the current values (in `Trail.swift`, called "first guesses, to
be tuned by use"). Tuning them is allowed, but write the new values here when you do.

| # | What you observe | Check | Code |
|---|---|---|---|
| H1 | **⌘[** and **⌘]** go through Lemma's own list of places, not PDFKit's history. | `selftest` | `ReaderView` (Back and Forward) |
| H2 | A jump (a link, a reference, the outline, a thumbnail, search, the next note: the view moves 1.25 screens or more in one step) keeps the place you jumped from. | `selftest` | `Trail` |
| H3 | Reading somewhere for 3 seconds, then scrolling and coming to rest at least 2 screens away, keeps the place you were reading. | `selftest`, `by hand` | `Trail` |
| H4 | These keep nothing: skimming past without stopping, turning pages (Next Page, Page Down), zooming, opening or closing the sidebar, short scrolls. | `selftest`, `by hand` | `Trail` |
| H5 | Places less than half a screen apart count as one. **Back** skips the place you are at (⌘D then Back goes to the place before). | `selftest` | `Trail` |
| H6 | **⌘D** keeps the place you are at. **Go ▸ Recent Places** lists the kept places, newest first; highlighting one previews it beside the menu. | `LEMMA_PLACES_TEST` | `Trail`, `AppDelegate` |
| H7 | The Back and Forward buttons say where they lead. The list lasts until the window closes; nothing is written to the PDF. | `by hand` | `DocumentWindowController` |

## 6. Windows and reading position

| # | What you observe | Check | Code |
|---|---|---|---|
| P1 | A book reopens at the page, zoom, window size and window position it had, if that place is still on a screen. A window in full screen keeps the frame it had before. | `LEMMA_WINDOW_TEST` | `DocumentWindowController` (Reading position) |
| P2 | A new window opens a step below and to the right of the front window, never exactly over it. | `LEMMA_WINDOW_TEST` | same |
| P3 | PDFs open in windows of their own unless Settings asks for tabs. | `by hand` | `Settings` |
| P4 | Opening or closing the sidebar zooms the page to its new fit in the same animation, and you stay at the same spot. Zooming keeps a selected note in view. | `selftest` | `DocumentWindowController` (Keeping your place) |

## 7. References without links

| # | What you observe | Check | Code |
|---|---|---|---|
| R1 | Holding **⌘** over a reference ("Theorem 4.3", "(II, Ex. 3.5)", "[Har77]", "see p. 34") underlines it and previews its target. **⌘-click** goes there, briefly lights up the line, and Back returns. | `LEMMA_REFUI_TEST` | `ReaderView`, `TextRefs` |
| R2 | Where the PDF has a link of its own, the link is followed, not Lemma's guess. | `ref-test` | `ReaderView` |
| R3 | Lemma prefers no jump over a wrong one: a reference that is ambiguous, cites another work, or is not fully understood goes nowhere. | `ref-test` (with `LEMMA_REF_REFUSED`) | `TextRefs` |
| R4 | The same book gives the same references every time it is opened. | `ref-test`, run twice | `TextRefs` |
| R5 | Reading the book for references happens in the background and never holds up scrolling or opening. | `by hand` | `DocumentWindowController` |
| R6 | **View ▸ Detected References** lists what was found and why some references were not followed. | `LEMMA_SHOW_REFERENCES` | `ReferenceDiagnostics` |

For a change to `TextRefs.swift`, the commit messages record how many references each test book
gave and how many agreed with the book's own links. A change that should not touch references
must leave those numbers unchanged.

## 8. Everything else

| # | What you observe | Check | Code |
|---|---|---|---|
| O1 | Hovering a link previews its target before you click. | `by hand` | `ReaderView` (Link preview) |
| O2 | No pointing hand over images: on a scanned page you see an arrow between words, an I-beam on text and a hand on links. | `by hand` | `ReaderView` |
| O3 | Search starts as a button and becomes a field. Results take over the sidebar and give it back afterwards. Matches are tinted in a cool colour, never like your own highlights. Esc ends a search; clearing the field while typing does not. | `selftest` | `DocumentWindowController` (Search) |
| O4 | The Contents sidebar highlights the section you are reading. The Pages sidebar rings the current page. The Notes sidebar lists every note, typeset, in reading order, and its filter matches the passage and the author. | `selftest` | `Sidebar` |
| O5 | In the Notes sidebar, the selected note shows in full and folds back when another is chosen. The row you clicked stays where it is while others fold, except where the list cannot scroll further. After a click there, **↑** and **↓** go from note to note, each shown in the paper; **Return**, **⌫**, **Space** and **Esc** act on the note as on the page. | `by hand` | `Sidebar` |
| O6 | Near the sidebar's divider the resize cursor comes on and stays, over a strip about 10 pt wide, and a drag from anywhere in it moves the divider. The sidebar's lists and the two macro editors show a scroller only while they scroll, also with a mouse connected. The PDF's follows the system. | `by hand` | `LemmaSplitViewController`, `ReaderView`, `QuietScrollView` |

---

## Appendix: known ways to break these

These are not rules: the code may avoid them in other ways. Each is a mistake that has already
broken, or would break, an item above without anything failing to build.

| Trap | Breaks | Why |
|---|---|---|
| Removing a popup with `note.popup = nil` | F2, F3 | On PDFKit 27 this empties the note, and it is dropped from the file. |
| Leaving popups on their pages while a file is open | N1 | PDFKit 26 then draws its own yellow icon under Lemma's. |
| Keeping a sticky note's real 24 pt box in memory | N1 | PDFKit then draws its own jagged bitmap icon (black for a note with no colour). |
| Saving a sticky note while it is kept as a point | F5 | Lemma keeps a sticky note in memory as the top-left point of its box. PDFKit 27 would write that point as a 0 × 0 box, and other readers would show nothing. |
| Asking PDFKit which pages are in view right after a jump | N2 | It answers only a few run-loop turns later, so icons go missing for a moment. |
| Lowering `platforms` in `Package.swift` | everything on 26 and 27 | SwiftPM records the minimum system as the SDK version of the binary (check with `otool -l … \| grep -A4 LC_BUILD_VERSION`), and macOS may then treat Lemma as an older app. |
| Guarding the macOS 26 code with `#if compiler(…)` | the look on 26 and 27 | A build from an older Xcode quietly leaves out the macOS 26 branch. |
