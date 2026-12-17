# Contributing to Lemma

Thank you for wanting to improve Lemma. This page says what a change needs before it can be
merged. It is short on purpose; ask in an issue if something is unclear.

## The one rule

Lemma's users trust it with their notes and their PDFs. A change may add or improve anything,
but it must not change by accident what Lemma already does. That behaviour is written down in
**[docs/BEHAVIOR.md](docs/BEHAVIOR.md)**, as outcomes you can observe: in the app, in the saved
file, in Preview.

- If your change **keeps** every item there, show it with `tools/regress.sh` (below).
- If your change **means to alter** an item, edit `docs/BEHAVIOR.md` in the same pull request
  and say why in its description. A change that alters an item without touching that file is
  a regression, however good the new behaviour is.

## Before you open a pull request

1. **Build it**: `./build.sh` (Xcode, or Apple's command line tools).
2. **Compare it with `main`**:

   ```sh
   tools/regress.sh main HEAD
   ```

   It builds both, runs the same checks on each and prints PASS, or FAIL with every
   difference. It takes about five minutes and opens windows while the self-test runs; leave
   the Mac alone meanwhile. It never touches an installed Lemma. Commit your work first: it
   compares commits, not uncommitted files.
3. **Paste its output** into the pull request, with the macOS and Xcode versions it prints at
   the top. Behaviour differs between macOS 26 and 27, so say which you ran it on; the
   maintainer runs the other.
4. **Explain every difference** it reports that your change means to make. Snapshot differences
   are drawn in red in the folder it names.

`docs/BEHAVIOR.md` marks some items `by hand` or `Preview`: no tool checks those yet. If your
change touches one, say in the pull request how you checked it.

## What needs extra care

These parts carry the behaviour that is easiest to break and hardest to notice. A change to them
is welcome, but keep it in a pull request of its own, and say what you checked.

| Area | Why |
|---|---|
| `Sources/Lemma/NotePopups.swift`, saving in `LemmaDocument.swift` | What is written to your PDF; PDFKit behaves differently on macOS 26 and 27 here |
| `Sources/Lemma/Comment.swift` | How notes are stored as standard annotations |
| `Sources/Lemma/Trail.swift` | Back, Forward and remembered places |
| `Sources/Lemma/TextRefs.swift` | References without links (see below) |
| `Package.swift`, `Info.plist`, `build.sh` | They change the app for everyone on every system; see the appendix of `docs/BEHAVIOR.md` |

**References** (`TextRefs.swift`): run `Lemma --ref-test <pdf>` (the binary in
`build.noindex/Lemma.app/Contents/MacOS/`) on PDFs you have, before and after your change. On a
paper with links of its own (one made with `hyperref`, as most arXiv papers are) it counts how
often Lemma agrees with them; a change must not add disagreements. `LEMMA_REF_DUMP=<file>` and
`LEMMA_REF_REFUSED=<file>` list every reference that jumps and every one that does not, so
two runs can be compared. Say in the pull request which PDFs you used. The maintainer also runs
it on a set of books that cannot be put in the repository; the commit messages record what
each gave before.

## Shape of a change

- **One idea per pull request.** A change that alters every screen (a new toolbar button, say)
  goes in a pull request of its own, so that it does not hide other differences in the
  snapshots.
- **Self-test steps** (`Sources/Lemma/DebugScript.swift`) are added at the end of the sequence,
  or behind a `LEMMA_…` switch of their own, never in the middle: every later snapshot would
  move and the comparison with `main` would show nothing useful.
- **No new dependencies, fonts or third-party code** without asking first in an issue: each
  brings a licence that `THIRD-PARTY-NOTICES.md` and the app must carry.
- **No copyrighted PDFs** in the repository, in issues or in pull requests. Most mathematics
  books are under copyright; make a sample with LaTeX instead, as `Samples/sample-paper.tex`
  does.

## Commit messages

Follow the style of the history (`git log`):

- **Subject**: what Lemma now does, as a plain statement of behaviour, not of code. An area
  name and a colon may come first. For example: *"New windows step aside from the front one;
  each book reopens in the window it had"*, *"References: page numbers ("see p. 34") go to
  that page"*.
- **Body**: what changed and why, in sentences, wrapped at about 95 characters. Say what you
  measured or checked, and on which macOS.

## Reporting a bug

Give the macOS version, what you did, what you expected and what happened. If it needs a PDF,
attach one you are free to share, or describe the page (a scanned book, a paper with numbered
equations, …).

## Licence

Lemma is licensed under the GNU General Public License, version 3 or later. By contributing,
you agree that your contribution is licensed the same way.
