# Typst migration plan

**Status:** Done. You chose to switch on 2026-11-28; phase 5 is recorded in [ADR-009](adr/009-typst-replaces-sile.md). Progress in [TYPST-PROGRESS.md](TYPST-PROGRESS.md).
**Where:** this worktree, branch `claude/typst-migration-plan-844bbb`, cut from `main` at `078c7d4`. `main` and the main checkout are not touched until the switch is decided.
**Switch criteria (yours):**

1. Every feature the SILE class has is implemented.
2. Every test passes.
3. Every project in `C:\Users\samue\OneDrive\BibleProjects` builds a PDF that is as good as today's or better.

---

## 1. What is being replaced

| Piece | Size | Fate under Typst |
|---|---|---|
| `sile/classes/biblecompose.lua` | 5,321 lines; about 95 class options; about 20 hooks into SILE's page builder and line breaker | Rewritten as a Typst template, `typst/biblecompose.typ` |
| `crates/biblecompose-sile` (emit, process, bundle, cache, failure) | about 3,200 lines | New crate `biblecompose-typst`. The XML emitter is kept; process, bundle and cache are mostly deleted |
| `biblecompose-app`: `backend_input.rs` (the `-O` options), `arrange.rs` (moves the front matter to the front), `hyphenation.rs` | — | Options become a JSON settings blob. `arrange.rs` is no longer needed. Hyphenation rules are kept |
| Packaging (ADR-006): a 78 MB Windows SILE bundle, a mingw cross-compile, ICU | — | **Deleted.** Typst is pure Rust and links into the binary |
| Tests | 687 `#[test]`. About 130 typeset a PDF; the rest are emitter, config and parser tests | The PDF tests are made backend-neutral; see §5 |

### Why Typst is worth the try

- **Packaging collapses.** There is no bundle, no extraction, no C libraries and no Windows cross-build. ADR-006's option B (the binary runs itself again as a worker) becomes trivial, so we keep the child-process boundary that gives cancellation (BLD-006) and crash isolation (NFR-007) for free.
- **Front matter is set in place.** Typst runs several passes until the page numbers settle, so the table of contents knows its page numbers in the first build. `arrange.rs` and the stderr `biblecompose-front-pages` line go away.
- **The PDF is deterministic.** Font subset tags come from a hash, not from chance, so DET-001 byte-reproducibility becomes reachable.
- **Many fiddly class pieces map onto native features:**

  | SILE class code | Typst equivalent |
  |---|---|
  | Book title across the columns | `place(top, float: true, scope: "parent")` |
  | Keep-with-next on headings | `block(sticky: true)` |
  | Tables | `table` |
  | Sidebars | `block(fill)` + `grid` |
  | Optical size | Native |
  | Fallback fonts | Native |
  | Fake italic | `skew` |
  | Bookmarks and named destinations | Labels and the outline |

### Why it might fail

These are the class features that reach inside SILE's page builder and line breaker. They are ranked by risk, with which of your projects depend on each.

| # | Feature | What SILE does | Typst position | Used by |
|---|---|---|---|---|
| R1 | **Quotation hang** (`[quotes] hang`) | Breaks the paragraph, finds where the opening quote marks landed, builds a per-line shape and breaks it again, up to 8 rounds | Typst exposes neither the line-break results nor per-line indents. The only native tool is `par(hanging-indent)` | **IRV/usfm** (`after_quote`) |
| R2 | **Shared note area under two columns** | Notes span the full width while their callers sit in a column. The note area stops at the space left under column A. A note is carried to the next page while the text keeps flowing. A note splits only if at least one line fits | Native footnotes in `columns` exist, but their placement rules differ, and carry-without-text has no equivalent | IRV/usfm, Kotne vas, MAR (all two-column with notes) |
| R3 | **Centre note column** (in a widened gutter) | Filled page by page at output time, with overflow carried line by line | Columns cannot have content in the gutter. Needs `query` of caller positions plus a custom page layout over several passes | Not used by your projects; covered by tests |
| R4 | **"auto" chapter start fit test**, and **drop-cap hang carried across paragraphs and poetry lines** | Measures the lines left in the frame before breaking; counts the lines each paragraph produced | Possible only through `measure` + `here().position()` over several passes; convergence is a risk | Drop caps: all 5 projects. Auto start: tests |
| R5 | **Side-heads; several margin verse numbers on one line** | Zero-width boxes that place content at the line's baseline at output time | `place` + `context` positions; grouping several numbers on one line is awkward | Tests only |
| R6 | **Running heads over 31k verses** | Collects marks per page as it goes | `query` per page is O(verses × pages). Must be designed for speed, e.g. per-chapter state and a page-keyed index | All |
| R7 | **Progress per page** | Parses SILE's `[12]` on stderr | Typst reports nothing during layout. See §4.3 | All (GUI progress bar) |
| R8 | **Complex scripts** | HarfBuzz + ICU; a custom word-by-word fallback shaper | rustybuzz + ICU4X. Thai, Myanmar and Khmer dictionary breaking, Indic clusters and Arabic RTL must be proven on the corpus (`ECC-thaKJV`, `EZR-mya`, `GAL-sankhm`, `ROM-arbnav`, `NEH-hbo`, and others) | Tamil, Gujarati, Marathi projects; the corpus |

**R1 and R2 decide the project.** They are why §3 starts with a time-boxed spike that can end everything before the big rewrite. If either one fails, the honest answer is "don't switch", and the spike will have cost days, not weeks.

For each risk, there is a fallback if the native approach fails:

- **R1:** compute the line shape in Rust. Pre-break the paragraph with a Typst `measure` pass per paragraph, or approximate with `hanging-indent` per quotation block. The second is "similar", not identical, so it is a judgment call.
- **R2:** write our own page layout. Typst 0.13+ lets a template drive placement with `place(float)` and per-page `context`. As a last resort, use two `columns` and a page-level footnote region.

---

## 2. Architecture

```
ScriptureDocument + ResolvedSettings + ResolvedStyles     (unchanged; ADR-004's neutral boundary)
          │
          ▼
biblecompose-typst::emit  ──► document.xml   (the same contract-v1 XML, data only)
                              settings.json  (what used to be -O options)
          │
          ▼
Worker process:  biblecompose --typst-worker <job-dir>
   └─ typst::compile(World{ main: biblecompose.typ (embedded), xml(), json(), fonts })
          │
          ▼
       PDF  (+ pages.json sidecar: page count, book and chapter → page, for the GUI)
```

Decisions, each one revisited after the spike:

- **Scripture stays data (§15, ADR-002).** The template reads `xml("document.xml")` and `json("settings.json")`. No Typst markup is ever generated from user text, so there is nothing to escape and no injection path. This means we reuse **the existing emitter and its 13 XML golden files unchanged**.
  - Fallback if walking the XML in Typst is too slow for a whole Bible: emit JSON instead. It is the same tree, and Typst's JSON is cheaper.
- **The `Backend` trait is unchanged.** `TypstBackend` implements it. `BackendJob.class_options` becomes settings data. A feature flag and the env var `BIBLECOMPOSE_BACKEND=typst|sile` choose the backend, so both live side by side until the switch, and the comparison harness (§5.3) can run both.
- **In-process compile in a child process.** The parent spawns itself. Cancel kills the child, and a panic in shaping kills only the child. No bundle, no `cache.rs`, no `bundle.rs`.
- **Fonts.** The `World` uses `typst-kit` font search over system fonts, the project font directory and the shipped default font. `Backend::font_dirs` returns the same set, so the pre-flight checks the same face (FONT-002/003).
- **Diagnostics.** A Typst error carries a span into `document.xml`. `LineMap` turns it into "Matthew 3:1" as today (SILE-007).
- **Version contract (SILE-009).** The template is embedded in the binary, so the class/app version mismatch cannot happen.

---

## 3. Phases

Each phase ends with something you can look at. **Gate G0, after phase 0, is the go/no-go.**

### Phase 0 — Feasibility spike (time box: about 1 week) → **G0**

No changes to production code. Work in `spike/typst/`, adding standalone `.typ` files and fixture XML.

1. Add the `typst` and `typst-pdf` crates (current release) to a scratch binary. Confirm the binary builds on Windows with no C toolchain surprises, and measure its size.
2. **R2:** set `apparatus.xml` and a heavy-note chapter from `IRV/usfm` in two columns with a full-width note area. Check notes falling at a column B head, long notes splitting, and the 75% cap.
3. **R1:** quotation hang on a Tamil IRV chapter full of quotations, with an exact and an approximate implementation. Compare against today's PDF.
4. **R4:** a 2- and 3-line drop cap carried into a poetry run; the "auto" start test.
5. **R6 + performance:** one whole book (PSA), then the whole Bible of `IRV/usfm`. Targets: running heads correct, and full-Bible compile time within 2× of SILE's today. The current timing is measured first.
6. **R8:** one page from each corpus script. Look at line breaking, shaping and RTL.

**G0 output:** a short report listing each risk as works, works approximately or doesn't, with PDFs side by side. **You decide whether to continue.**

### Phase 1 — Backend skeleton (about 3 days)

- Create the `biblecompose-typst` crate: `World`, worker re-exec, cancellation, error-to-diagnostic mapping, version banner (SILE-002).
- Add backend selection to `biblecompose-app`. Extend the ADR-004 architecture test so that the Typst crate is held to the same isolation rule.
- Start the template: page geometry for one and two columns with mirrored margins, styles from `<styles>`, `para`, `char`, `verse`, `chapter`. `john_1_1_5.xml` should then come out as a PDF.

### Phase 2 — Feature parity with the template

Ported in the inventory's order, easy pieces first so the hard ones are measured against a working base. Each item lands with the tests that cover it running under Typst (§5).

| Step | Areas (sections of the class inventory) | Notes |
|---|---|---|
| 2a | Geometry and frames, page furniture (rules, page frame), start policies, book title across the columns, ornaments | Mostly native |
| 2b | Running heads and feet: all `{Field}`s, carry-over, verso/recto, RTL number boxing, ◆/▬ ornaments | R6 design from the spike |
| 2c | Verse numbers (hidden, raised, `next_line`, margin), chapter numbers in every placement, captions in 8 languages, `\cl` labels, roman numerals | |
| 2d | Drop caps: lines, border or background, the hang carried across paragraphs | R4 |
| 2e | Headings, side-heads, section ranges, parallel passages, keep-with-next | R5 |
| 2f | Paragraphs, poetry (hanging indents), stanza rules, lists, `\b` | |
| 2g | Footnotes and cross-references: callers (numbers, letters, symbols), restart rules, `inline`, `end_of_paragraph`, `note_area` | R2, the largest single item |
| 2h | Centre note column | R3 |
| 2i | Quotation hang | R1 |
| 2j | Study notes (one or two columns), sidebars, tables, figures | Easier than in SILE |
| 2k | Front matter in place: divisions, TOC with leaders and links, even padding. Delete the `arrange.rs` path for Typst | |
| 2l | PDF metadata, destinations (`BOOK.C.V`), bookmarks, `pages.json` for the GUI | |
| 2m | Fonts: fallback chains, fake italic, small caps, letter spacing (not for complex scripts), opsz, project font files, hyphenation on or off by script | |

### Phase 3 — Tests green under Typst (runs alongside phase 2)

See §5.

### Phase 4 — Your projects

Build all five through the comparison harness: `bsb_usfm`, `IRV/usfm`, `IRV/usfm2`, `Kotne vas`, `MAR/osfm`. Iterate until each one meets the bar in §5.3. `_PTXprint` is not a BibleCompose project and is skipped.

### Phase 5 — Packaging and cleanup (only after you say switch)

- Delete the SILE crate, the class, the bundle feature, `spike/s1-*`, the SILE CI steps and `BIBLECOMPOSE_SILE`.
- Write ADR-009, "Typst replaces SILE", superseding ADR-002's process and ADR-006. Update ARCHITECTURE, GUIDE, SRS-REVIEW and TRACEABILITY.
- Rename the `SILE-*` requirement IDs or map them.
- Check installer size and CI time against today's.

---

## 4. Things that change on purpose

1. **No per-page `[12]` progress while setting.** Typst reports nothing until it finishes. Two options:
   - **(a)** compile each book in its own worker, in parallel, and merge with `lopdf`. That gives progress per book and probably a faster build, but costs cross-book page numbering, which a page offset in `settings.json` solves.
   - **(b)** show phases only, using the existing estimate in `pages.rs`.

   I recommend (a) if the spike shows the merge is clean.
2. **Byte-identical PDFs.** Tests can tighten from structural checks to hash checks where useful.
3. **The cover can move into Typst**, which gives shaped lettering for joining scripts (today's `cover.rs` limitation). This is optional and out of scope for the switch criteria.
4. **No graphite shaping.** SILE doesn't use it either today, so nothing is lost.

---

## 5. Tests and the "similar or better" bar

### 5.1 Test inventory

- **Backend-free** (config, scripture, project, emitter goldens, font pre-flight, tauri commands, offline/architecture): about 550 tests. These must stay green untouched. The 13 XML goldens stay valid because the emitter is kept.
- **PDF-asserting** (acceptance, apparatus, chapter_number, cover, dropcaps, figures, front_matter, heads, metadata, page_furniture, presets, tables, corpus_build, backend): about 130 tests.
  - They assert through `biblecompose-testkit::pdf`: text via ToUnicode, faces, sizes, marks, rules, lines, bookmarks and destinations.
  - Typst's PDF writer lays out text and objects differently, so the testkit parser is extended to read both. This is the first item of phase 3.
  - A test that encodes a SILE accident rather than a requirement (for example an exact x-position) gets its tolerance argued case by case, written down in the commit, never silently loosened.
- **Front-matter tests** that assert the moved page order now check the page order Typst produces directly.

### 5.2 How "all tests pass" is checked

- A single command runs everything with Typst as the backend:

  ```powershell
  $env:BIBLECOMPOSE_BACKEND='typst'; cargo test --workspace
  ```

- **No silent skips.** Today PDF tests skip without `BIBLECOMPOSE_SILE`. Under Typst there is nothing to install, so skipping is removed and every PDF test always runs.
- The CI matrix runs both backends until the switch.

### 5.3 Comparison harness for your projects

`scripts/compare-backends.mjs <project>`:

1. Builds the project with SILE and with Typst.
2. Renders both PDFs to PNG. Typst renders its own output with `typst-render`; a small Rust tool using `pdfium-render` or `hayro` renders both alike.
3. Writes an HTML report, recto and verso side by side for each page, with these checks:
   - page count
   - overfull and underfull lines
   - empty or near-empty pages
   - running-head text per page
   - missing glyphs (`.notdef`)
   - notes that land on a different page from their caller
   - build time

**"Similar or better"** means, per project:

- no missing text (the extracted text is the same, ignoring line breaks)
- no layout defect the harness can detect
- page count within ±3%
- your side-by-side review of the report

The last one is the real criterion; the numbers only say where to look.

---

## 6. Estimate

| Phase | Effort |
|---|---|
| 0 Spike | about 1 week |
| 1 Skeleton | about 3 days |
| 2 Parity (2g and 2i dominate) | about 4–6 weeks |
| 3 Tests | about 1–2 weeks, overlapping phase 2 |
| 4 Projects | about 1 week of iteration |
| 5 Cleanup | about 3 days, after the decision |

The estimate assumes G0 passes. If R1 or R2 come back as "approximate", the plan stops at G0 for your decision rather than drifting into a rewrite that cannot meet criterion 3.

## 7. Open questions for you

1. **Quotation hang (R1):** if only an approximation is possible, is that acceptable for IRV, or does the hang have to match exactly?
2. **Progress (§4.1):** is per-book progress acceptable in place of per-page progress?
3. **During the trial:** may the branch add a temporary `BIBLECOMPOSE_BACKEND` switch to the shipped app, or should Typst only be reachable from the CLI and tests?
