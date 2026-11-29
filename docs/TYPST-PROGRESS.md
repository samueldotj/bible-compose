# Typst migration: progress after phases 1–4

**Date:** 2026-11-28
**Branch:** `claude/typst-migration-plan-844bbb` (worktree). Nothing committed.
**Plan:** [TYPST-MIGRATION-PLAN.md](TYPST-MIGRATION-PLAN.md). **Spike:** [TYPST-G0-REPORT.md](TYPST-G0-REPORT.md).

## Against your three switch criteria

| Criterion | Where it stands |
|---|---|
| 1. Every feature implemented | Yes, with one exception: the quotation hang when quotations open **mid-line** (`quotes.start = in_line`) hangs from the mark correctly but breaks lines differently from SILE (below). |
| 2. Every test passes | **685 of 686** with Typst as the backend (`cargo test --workspace`, no environment needed). The one failure is that same in-line hang. |
| 3. Your projects build, similar or better | All five build. Four are within 1–3 pages of SILE and look nearly identical side by side; **IRV/usfm**, which SILE cannot build today, builds in Typst. |

## Your projects (debug build of the CLI)

| Project | SILE today | Typst now |
|---|---|---|
| MAR/osfm | 34 pp | 33 pp |
| bsb_usfm | 74 pp | 73 pp |
| Kotne vas | 271 pp | 268 pp |
| IRV/usfm2 | 86 pp | 85 pp |
| IRV/usfm | fails (SILE-010) | 74 pp |

Side-by-side checks (front matter, body pages, drop caps, chapter labels, margin verse numbers, heads, page frame) show the same structure; Typst fits a little more on some pages, so column and page breaks drift by a few lines.

## What was built

- **`crates/biblecompose-typst`** (new): Typst 0.15.1 linked in; the template compiled into the binary; a `World` over the project folder, the shipped fonts and the system's; errors mapped to the existing `SILE-*` diagnostic codes; a deterministic PDF (no clock).
- **`TypstBackend`** behind the existing `Backend` trait, now in `biblecompose-typst` with the emitter. A cancelled build stops waiting at once; a panic in Typst becomes a diagnostic. `arrange.rs` is not used by Typst (the front matter is set first, in place).
- **The template** (`crates/biblecompose-typst/typst/`), in modules: `core`, `inline` (verses, callers, notes, centre note column, study notes), `paragraphs` (atoms, quotation hang, margin numbers), `blocks` (headings, tables, figures, sidebars), `outline` (destinations, bookmarks), `chapters` (chapter openings in every placement, drop caps, labels, captions, side column, fit test, book title), `page` (geometry, heads and feet, rules, frames, note lines), `front` (front matter, contents).
- **Test kit**: the PDF reader now follows the transform matrix, literal strings, marked content, CID widths and kerning, so SILE's and Typst's PDFs read into the same coordinates, one mark per word. Every PDF test runs against either backend, and the SILE backend still passes them.
- **Architecture test**: the Typst crate is held to ADR-004's rule.

## Known differences, decided or open

1. **In-line quotation hang** (`a_quotation_that_wraps_hangs_from_its_mark`). Lines hang from the mark exactly, but SILE re-breaks the whole paragraph against the hang shape and Typst cannot give a paragraph a per-line shape, so the template breaks it in measured stretches. On the test's paragraph the inner quotation's mark lands further right than SILE's, and the last line does not return to the margin. None of your projects uses `in_line` (IRV uses `new_line`, which matches SILE line for line).
2. **Vertical rhythm** follows SILE's rule (baseline-skip, 1pt line-skip, glyph extents) at the title and chapter lines; elsewhere it can differ by a point or two, which moves breaks by a line now and then.
3. **Progress**: Typst reports the page count at the end, not page by page.
4. **PDF size**: still larger than SILE's (tagged PDF is on).

## How to work on it

- Edit the template and re-run a test without relinking: set `BIBLECOMPOSE_TYPST_TEMPLATE` to `crates/biblecompose-typst/typst/biblecompose.typ`.
- See what the tests read from a PDF: `cargo run -p biblecompose-testkit --example pdflines -- file.pdf [page]`.

## Phase 5: the switch (done)

SILE is removed: the `biblecompose-sile` crate (its emitter and `Backend` trait moved into `biblecompose-typst`), the Lua class, the runtime bundle and its staging script, the SILE build and cross-build jobs in the release workflow, and the packaging spike. The shipped fonts are compiled into the executable. Backend diagnostics are `TYPESET-nnn`. [ADR-009](adr/009-typst-replaces-sile.md) records the decision. `BIBLECOMPOSE_BACKEND` no longer exists. The template override for development is still `BIBLECOMPOSE_TYPST_TEMPLATE`, and `scripts/dev.mjs` sets it for a development window.
