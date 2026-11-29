# Typst G0 report: can Typst replace SILE?

**Date:** 2026-11-28
**Branch:** `claude/typst-migration-plan-844bbb` (worktree)
**Plan:** [TYPST-MIGRATION-PLAN.md](TYPST-MIGRATION-PLAN.md), phase 0
**Typst:** 0.15.1, both the CLI and linked as a crate

## Verdict

**Go.** The risks that could have ended the project (R1, R2, R6, R8) all work, either natively or with a technique that has been demonstrated. Typst also does two things the current SILE build cannot:

- It sets the IRV project.
- It sets a whole Tamil Bible.

Nothing found needs a change to Typst itself.

Three risks were not exercised. None of your projects uses them, and each has a known approach (§3):

- R3, the centre note column
- R5, side-heads and margin verse numbers grouped on one line
- the "auto" chapter-start fit test from R4

## 1. Results against today's SILE

Typst times are for the embedded binary (release build, template compiled in). SILE times are for the CLI with the bundled SILE 0.15.13. Both run on this machine.

| Project | SILE today | Typst (spike template) |
|---|---|---|
| MAR/osfm (Marathi, 2 col) | 34 pp, about 6 s | 32 pp, **0.65 s** |
| bsb_usfm (English, 1 col, 119 notes) | 74 pp, about 8 s | 68 pp, **0.62 s** |
| Kotne vas (Gujarati, 2 col, 27 books, drop caps) | 271 pp, **43 s** | 257 pp, **4.7 s** |
| IRV/usfm2 (Tamil, 1 col) | 86 pp, about 8 s | 82 pp, **0.84 s** |
| IRV/usfm (Tamil, 2 col, quotation hang) | **fails**: SILE-010, "Multiliner stack inconsistency" on page 6 | 71 pp, **1.25 s** |
| IRV, all 66 books (the same settings) | **fails** after 248 s at page 1925 (445 internal typesetter errors before that) | 2,247 pp, **44 s** |

Typst's page counts run a few percent lower. That is expected while template features are missing: the page frame, the chapter ornaments, the note-caller formatting, and different head and foot spacing.

The SILE failure on IRV/usfm is a **current defect, independent of this migration**. Your project cannot build today.

## 2. Each risk

### R2: a shared note area under two columns → **works natively**

Put the text in a `columns()` block inside the page, not page-level `columns`. Typst then places the notes in one full-width area under both columns, as the SILE class does. A caller in column B is noted in the same area.

The stress test had long notes on every third verse. Notes split across pages, and the continuation goes at the top of the next page's note area. See [r2-notes-stress.png](../spike/typst/g0/r2-notes-stress.png).

There is one difference, which I think is an improvement: Typst keeps a note on the same page as its caller by moving the caller's line. The SILE class instead carries the note to the next page while the text keeps going. There is no 75% cap on the note area; Typst decides that itself.

Callers work as follows:

- Two independent sequences: footnotes as numbers, cross-references as letters (or symbols).
- `+`, `-` and literal callers are honoured.
- Restart per chapter.

This is done with Typst counters and `footnote(numbering: …)`.

### R1: quotation hang → **works, exactly, for `quotestart = new_line`** (your IRV setting)

Typst does not expose its line breaks, so the template measures them. A paragraph containing a quotation is cut into atoms: a word plus everything glued to it (verse number, note caller, character style). The paragraph is then set as a run of blocks:

- The quotation opens a new line, indented 12pt per level.
- Its later lines hang after the opening mark (`after_quote`) plus 3pt per level.
- At the closing mark, a binary search with `measure` finds how many of the following words still fit on the closer's line. That line is filled from them, so the hang ends with a full justified line, not a ragged break.
- Nesting is handled.

See [irv-quotation-hang.png](../spike/typst/g0/irv-quotation-hang.png): MAT 3:7–12 hangs on every line, across the column break, and "என்றான்." finishes the closing line.

The cost is acceptable: the whole Bible with the hang on took 44–72 s.

**`quotestart = in_line` is not done.** There the quotation opens mid-line, so the hang depends on where that line broke. The approach is to read the opening mark's x position with `locate` after the first pass (Typst iterates until positions settle) and hang the following block to it. This is plausible but unproven. Your projects don't use it.

### R4: drop caps and the carried hang → **works**

The same measuring technique sets the cap N lines deep with exactly N lines beside it. If the first paragraph is shorter than the cap, the next paragraphs or poetry lines fill the rest, which is the class's carried hang. The chapter label `\cl` is centred above the cap. See [kotne-vas-sile-vs-typst.png](../spike/typst/g0/kotne-vas-sile-vs-typst.png): the two pages are near-identical in structure.

"auto" chapter start was not tested. The natural Typst form is an unbreakable block holding the label plus the cap group, which moves to the next column if it doesn't fit. That is simpler than the class's character-count estimate.

### R6: running heads over 31k verses, and speed → **works**

Every verse leaves a `metadata` mark. A head is built in `context` from the marks after `here()` on the same page; a page with no verse carries the last one before it. `{Book} {Range} {FirstReference} {Page}` and the rest are filled from a template string, as the class does. See [irv-full-bible-heads.png](../spike/typst/g0/irv-full-bible-heads.png).

Speed: 2,247 pages in 37 s without drop caps and the hang, and 44–72 s with them. That is several times faster than SILE on the books SILE can finish.

### R8: complex scripts → **works**

All 14 corpus books set with no missing glyphs, using Windows system fonts as fallbacks: Limbu, Chinese, Serbian Cyrillic, Thai, Malayalam, Hindi, Myanmar, Khmer, Assamese, Tamil, English, Hebrew, Greek and Arabic.

- **Arabic and Hebrew** set right to left, and the columns run right to left.
- **Indic shaping** matches SILE glyph for glyph in the zooms compared (Marathi, Gujarati, Tamil).

See [corpus-14-scripts.png](../spike/typst/g0/corpus-14-scripts.png) and [arabic-rtl.png](../spike/typst/g0/arabic-rtl.png).

One problem: **Myanmar takes 50 s** for one book with Typst's optimised line breaker. It has a break opportunity at almost every syllable, and its paragraphs are long. The simple breaker takes 3 s. The template should use the simple breaker for Myanmar, Thai, Khmer and Lao, and for any paragraph over a length threshold.

### Embedding (plan §2) → **works**

[spike/typst/embed](../spike/typst/embed/src/main.rs) is about 130 lines of Rust:

- `typst`, `typst-pdf` and `typst-kit` as crates.
- The template compiled in with `include_str!`.
- The document XML and options read from disk as data.
- Fonts from the project, the shipped set and the system.

It builds on Windows with plain `cargo build`: no C toolchain, no MSYS, no bundle.

- **Binary:** 36 MB release. The Windows SILE runtime is 78 MB, and it all goes. Trimming Typst features (HTML, SVG and the rest) should reduce this.
- **Deterministic:** two builds of the same input are byte-identical. SILE cannot do this, because of its random font subset tags.

## 3. Findings that change the plan

1. **The XML contract carries over unchanged.** Typst's `xml()` reads `document.xml` directly, so the emitter, its 13 golden files and ADR-002's "Scripture is data" guarantee are all kept. Only the `-O` options need a JSON form. The spike writes `options.json` beside the XML; see the spike-only block in `crates/biblecompose-app/src/lib.rs`.
2. **`arrange.rs` goes.** The template sets the front matter first, and the contents page gets its page numbers in the same build.
3. **Paragraphs built from atoms must be explicit `par(...)` elements.** In Typst 0.15, inline content alone in a `stack` or grid cell is not a paragraph, and its indents are silently ignored. This cost an hour; it is now in the template.
4. **Lone words on a line in narrow Tamil columns are the measure's fault, not Typst's.** With 50–60pt unhyphenated words in a 147pt column, the only alternative is an overfull line, so any optimiser makes the same choice. A patch to Typst's line costs was tried and made no difference, and was dropped. Your earlier SILE build (`trest.pdf`) shows the same loose lines.
5. **PDFs are larger.** Kotne vas is 8.2 MB against 3.7 MB. Of that:
   - About 2.5 MB is Typst's default tagged (accessible) PDF. It can be switched off, or kept as a feature.
   - The rest is page content streams.

   This is worth a look in phase 2. It is not a blocker.
6. **Progress:** as expected, Typst reports nothing per page. The per-book option in plan §4.1 stands. A whole Bible in under a minute also makes it less pressing.
7. **Not tested:**
   - R3, the centre note column.
   - R5, side-heads and grouped margin verse numbers.
   - `quotestart = in_line`.
   - "auto" chapter start.

   Approach for R3 and R5: `place` with positions read back by `locate`. Typst lays out repeatedly until those positions settle, which is the multi-pass behaviour SILE achieves with output-time hooks.

## 4. What the spike left behind

| Path | What it is |
|---|---|
| `spike/typst/biblecompose.typ` | The spike template, about 650 lines. It reads contract-v1 XML plus `options.json`. It covers page geometry, one and two columns, styles, paragraphs, poetry, lists, headings, verse numbers, chapter numbers, drop caps with carry, chapter labels, the quotation hang, notes and callers, running heads and feet, front matter with a linked contents page, tables, and figures. Not yet: page and column rules, the page frame, ornaments, study notes, sidebar styling, the centre and side columns, margin numbers, and PDF bookmarks and destinations. |
| `spike/typst/embed/` | Typst linked as a library; it builds a PDF from a project's emitted XML. |
| `spike/typst/r2-notes.typ` | The note-area probe. |
| `spike/typst/g0/` | The comparison images above, and the scripts that made them (`tbuild.sh`, `cmp.sh`, `compare.typ`). |
| `crates/biblecompose-app/src/lib.rs` | **Spike-only**: writes `options.json` beside `document.xml`. Not for `main`. |

## 5. Next, if you continue

Phase 1 in the plan, the `biblecompose-typst` crate behind `Backend`, with the embed spike as its seed. Then phase 2, starting with the items above that the template does not yet draw. That order gets the existing PDF tests running against Typst as early as possible, so they measure the rest of the port.
