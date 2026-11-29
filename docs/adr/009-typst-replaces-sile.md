# ADR-009 — Typst replaces SILE as the typesetter

**Status:** **Accepted** — decided on 2026-11-28 after the trial in [TYPST-MIGRATION-PLAN](../TYPST-MIGRATION-PLAN.md), with the evidence in [TYPST-G0-REPORT](../TYPST-G0-REPORT.md) and [TYPST-PROGRESS](../TYPST-PROGRESS.md)
**Supersedes:** [ADR-006](006-single-binary.md) (shipping SILE inside the executable), and in [ADR-002](002-sile-interface.md) everything about running SILE as a process. ADR-002's central decision — the backend input is XML, so Scripture is data — stands unchanged.
**Relates to:** SILE-001 to SILE-009, BLD-006, DET-001, NFR-001, NFR-004, NFR-007

## Context

SILE set every page this application produced up to version 0.6, through a 5,300-line Lua class. It worked, at a cost that grew with every release:

- **Packaging.** A 78 MB runtime of Lua, LuaRocks, HarfBuzz, ICU and fontconfig, built per platform, cross-compiled for Windows from a Fedora container, staged, embedded with `rust-embed` and unpacked at first run ([ADR-006](006-single-binary.md)). Most of the release workflow existed to do this.
- **Defects in the page builder.** On the day of the decision, SILE could not build one of the publisher's own projects (IRV: "Multiliner stack inconsistency" on page 6) nor a whole Tamil Bible (failure after 248 s at page 1,925).
- **Front matter set last.** SILE's contents page needs the page numbers, so the class set the front matter after the books and `arrange.rs` moved those pages to the front of the finished PDF.

Typst 0.15 is a typesetter written in Rust and usable as a library.

## Decision

**Typst, linked into the application as a crate, is the only typesetting backend.** SILE, its class, its bundle and everything that built them are removed.

- **The contract is kept.** The emitter still writes contract-v1 XML, and the template reads it with `xml()`; settings cross as a JSON object of strings with the old class-option names. Scripture is never evaluated as markup (ADR-002), and the thirteen XML golden files are unchanged.
- **One crate, `biblecompose-typst`**, holds the emitter, the `Backend` trait (ADR-004), the template (compiled in, in modules), the Typst `World`, and `TypstBackend`. Only `biblecompose-app` depends on it, as before.
- **Fonts ship inside the executable.** The faces in `tests/fonts/` are compiled in and unpacked once into the user's cache folder, where the font pre-flight reads them too.
- **In-process, on a thread.** Typst cannot be interrupted, so a cancelled build stops waiting for the thread at once and the thread finishes into a work directory nobody reads; a panic is caught at the thread boundary and becomes a diagnostic (BLD-006, NFR-007). This replaces ADR-006's child process.
- **The front matter is set first, in place.** Typst lays the document out until page numbers settle, so the contents page knows them; `arrange.rs` is gone.
- **Diagnostic codes** of the backend stage are renamed from `SILE-nnn` to `TYPESET-nnn`, numbers unchanged. The SRS requirement IDs `SILE-001`–`SILE-009` keep their names: they are the source document's, and each now reads as a requirement on the typesetting backend.

## Consequences

**Better.**
- The installer carries no runtime and nothing is unpacked but fonts; the release workflow builds three native executables with plain `cargo build`.
- Every test that sets a PDF runs on every platform in CI. Nothing is skipped for want of an installed typesetter.
- Two builds of the same input are byte-identical (DET-001).
- Builds are several times faster: a whole Tamil Bible in under a minute.

**Different, on purpose.**
- Progress is reported once, at the end, rather than page by page.
- PDFs are larger: tagged PDF is on.

**Open.**
- The quotation hang for quotations that open mid-line (`quotes.start = "in_line"`) hangs from the mark exactly but breaks lines differently from SILE, which re-broke the whole paragraph against the hang shape; `a_quotation_that_wraps_hangs_from_its_mark` asserts SILE's breaks and fails. `new_line` matches SILE line for line.

## Alternatives considered

- **Keep SILE.** Rejected on the evidence above: a defect blocking a real project, and a packaging pipeline larger than the application's own build.
- **Both backends behind the trait.** Kept for the trial only. Two template languages describing one page drift apart, and every PDF test would need running twice.
