// inline.typ — what goes inside a line: verse numbers, character styles,
// note callers and the notes themselves.

#import "core.typ": *
#import "outline.typ": verse-destination

// -------------------------------------------------------------- callers --
#let LETTERS = "abcdefghijklmnopqrstuvwxyz"
#let SYMBOLS = ("*", "†", "‡", "§", "‖", "¶")

// The nth mark of a sequence, counting from 1. Letters run a…z, aa, bb;
// symbols double after the sixth.
#let mark-for(kind, n) = {
  if kind == "none" { "" }
  else if kind == "letters" {
    let i = n - 1
    LETTERS.at(calc.rem(i, 26)) * (calc.quo(i, 26) + 1)
  } else if kind == "symbols" {
    let i = n - 1
    SYMBOLS.at(calc.rem(i, 6)) * (calc.quo(i, 6) + 1)
  } else { str(n) }
}

// Two independent sequences: footnotes and cross-references.
#let FN = counter("bc-fn")
#let XR = counter("bc-xr")
#let restart-notes(at) = if opt("restartnotes", "per_chapter") == at { FN.update(0); XR.update(0) }

// Cross-references gathered under their paragraph (`end_of_paragraph`).
#let PENDING-REFS = state("bc-pending-refs", ())

// The references a paragraph gathered, on a line under it: mark, origin,
// reference, each after the last with a space between.
#let flush-refs() = context {
  let waiting = PENDING-REFS.get()
  if waiting.len() == 0 { return }
  PENDING-REFS.update(())
  // Inline content alone in a block, not a `par`: a paragraph would run the
  // show rule that called this.
  block(above: GAP, below: 0pt, chars(st("reference"), {
    for (i, r) in waiting.enumerate() {
      if i > 0 { h(0.6em) }
      if r.mark != "" { r.mark; h(0.3em) }
      if r.origin != none and r.origin != "" { chars(st("character.xo"), r.origin); h(0.3em) }
      r.body
    }
  }))
}

// ---------------------------------------------------------- centre column --
// With `notecolumn` the notes leave the foot for a column of that width
// between the two text columns, the column gap either side of it; a note
// stands `NOTE-COL-INSET` in from the rules down its edges.
#let NOTE-COL = if COLS >= 2 { len(opt("notecolumn", "0pt")) } else { 0pt }
#let NOTE-COL-INSET = 2pt
// The space between the text columns: the gap, or the centre column and a
// gap either side of it.
#let COL-GUTTER = {
  let g = len(opt("gutter", "14pt"))
  if NOTE-COL > 0pt { 2 * g + NOTE-COL } else { g }
}

// ------------------------------------------------------------- study notes --
// Study notes (`\ef`) wait for the end of their passage.
#let STUDY = state("bc-study-notes", ())

// The mark where the note was called: raised, at the note style's size.
#let caller-box(mark, selector) = {
  if mark == "" { return }
  let size = st(selector).at("font_size", default: none)
  box(text(size: if size != none { len(size) } else { 0.75em }, baseline: -0.7 * 0.5em, mark))
}

// A note's text as the note area sets it: the mark, the origin reference
// (`\fr`, `\xo`), then the note.
#let note-entry(selector, mark, origin, body, in-column: false) = {
  let s = st(selector)
  // On the text's own line spacing, as the class sets a note at the foot:
  // the leading is what is left of it under the note's size. In the centre
  // column, close, on a leading of their own: the text's would space a 6pt
  // note on 11pt lines.
  let size = len(s.at("font_size", default: ""), d: SIZE)
  set par(first-line-indent: 0pt, hanging-indent: 0pt, justify: flag("justify"),
    leading: if in-column { 0.35 * size } else { LEAD - size })
  let the-mark = if mark != "" { mark; h(0.4em) }
  let the-origin = if origin != none and origin != "" {
    chars(st("character." + if selector == "reference" { "xo" } else { "fr" }), origin)
    h(0.4em)
  }
  // In the centre column the verse leads, as a centre column keys its notes.
  chars(s, if in-column { the-origin; the-mark; body } else { the-mark; the-origin; body })
}

// The caller and the note. `kind` is "f" or "x"; `caller` is USFM's: `+` for
// the next mark, `-` for none, anything else is the mark as written.
#let make-note(kind, caller, origin, selector, body) = {
  let is-x = kind == "x"
  if is-x and not flag("crossrefs") { return }
  if not is-x and not flag("footnotes") { return }
  let placement = if is-x { opt("crossrefplacement", "note_area") } else { "note_area" }
  if is-x and placement == "inline" {
    // Boxed: a slanted style (`noitalic`) is a skew, which alone is a block.
    return box(chars(st("reference"), [\[#body\]]))
  }
  let (ctr, scheme) = if is-x { (XR, opt("crossrefcallers", "letters")) } else { (FN, opt("footnotecallers", "numbers")) }
  let auto-mark = caller == "+" or caller == "" or caller == none
  if auto-mark { ctr.step() }
  context {
    let mark = if auto-mark { mark-for(scheme, ctr.get().first()) } else if caller == "-" { "" } else { caller }
    if is-x and placement == "end_of_paragraph" {
      caller-box(mark, selector)
      PENDING-REFS.update(r => r + ((mark: mark, origin: origin, body: body),))
    } else if NOTE-COL > 0pt {
      // In the centre column: the page sets the notes called on it.
      caller-box(mark, selector)
      [#metadata((selector: selector, mark: mark, origin: origin, body: body))<bc-colnote>]
    } else {
      // Typst's footnote, with our mark on both ends. The caller is drawn
      // by us (so its size and lift are the class's), the entry likewise.
      footnote(numbering: _ => caller-box(mark, selector), note-entry(selector, mark, origin, body))
    }
  }
}

// ------------------------------------------------------------------ verses --
// The number, where the verse begins, and the mark the running head reads.
#let verse-number(a) = {
  let n = a.at("n", default: "")
  let start = a.at("start", default: n)
  let first = (flag("hidefirstverse") or flag("dropcaps")) and str(start) == "1"
  if not flag("versenumbers") or first { return none }
  let vs = st("verse")
  box(chars(vs, text(baseline: -len(vs.at("raise", default: "0pt")), n)))
  h(0.13em)
}

#let verse-mark(a) = context {
  let b = BOOK.get()
  let start = a.at("start", default: a.at("n", default: "0"))
  let v = int(str(start).split("-").first().split("–").first().trim().match(regex("^\d+")).text)
  vmark(b.code, b.name, b.alt, CHAP.get(), v)
  if b.code != "" { verse-destination(b.code + "." + str(CHAP.get()) + "." + str(v)) }
}

// ------------------------------------------------------------------ inline --
#let render-inline(children) = {
  for c in children {
    if type(c) == str { c; continue }
    let t = c.tag
    let a = c.attrs
    if t == "char" {
      chars(st("character." + a.at("style", default: "")), render-inline(c.children))
    } else if t == "verse" {
      verse-mark(a)
      verse-number(a)
    } else if t == "note" {
      let style = a.at("style", default: "f")
      let body = {
        let first = true
        for k in c.children {
          // A newline between the XML's paragraphs is a space, not a break.
          if type(k) == str { k.replace(regex("\s+"), " ") }
          else if k.tag == "para" { if not first [ ]; render-inline(k.children); first = false }
          else { render-inline((k,)) }
        }
      }
      // A study note has no caller: it waits for the end of its passage.
      if style == "ef" {
        if flag("studynotes") { STUDY.update(n => n + ((origin: a.at("origin", default: none), body: body),)) }
        continue
      }
      make-note(if style == "x" { "x" } else { "f" }, a.at("caller", default: "+"), a.at("origin", default: none), "note." + style, body)
    } else if t == "xref" {
      make-note("x", a.at("caller", default: "+"), a.at("origin", default: none), "reference", render-inline(c.children))
    } else if t == "initial" {
      render-inline(c.children)
    } else if t == "break" {
      linebreak()
    } else if t in ("chapter", "milestone", "unsupported") {
    } else {
      render-inline(c.children)
    }
  }
}

// The text of an element, flattened.
#let plain(c) = {
  if type(c) == str { return c }
  c.children.map(plain).join(default: "")
}

// ------------------------------------------------------- study notes, set --
// The study notes gathered since the last heading, under their passage: a
// rule the measure wide, `gap_before` above the label's capitals; the label;
// then the notes, each opening with its reference and running on, a
// baseline (1.45 times their size) apart throughout. In two columns the
// notes are divided at the note boundary nearest half way, so the two
// columns' rows stay level; a single note is divided by lines.
#let flush-study() = context {
  let notes = STUDY.get()
  if notes.len() == 0 { return }
  STUDY.update(())
  let ls = st("study_notes")
  let ns = st("note.ef")
  let cols = int(opt("studynotescolumns", "1"))
  let gap = len(ls.at("gap_after", default: "14pt"))
  let thick = len(opt("studynotesrule", "0pt"))
  let ink = colour(ls.at("color", default: ""), d: RULE-INK)
  let rule-gap = len(ls.at("gap_before", default: "3pt"))
  let label = opt("studynoteslabel", "")
  let size = len(ns.at("font_size", default: ""), d: SIZE)
  let bs = 1.45 * size
  let one(n) = par(first-line-indent: 0pt, hanging-indent: 0pt, leading: bs - size, chars(ns, {
    if n.origin != none and n.origin != "" { chars(st("character.fr"), n.origin); h(0.4em) }
    n.body
  }))
  let stack(ns) = { set par(spacing: bs - size); for n in ns { one(n) } }
  block(above: len(ls.at("space_above", default: "12pt")) + GAP, below: GAP, width: 100%, {
    set par(justify: flag("justify"))
    if label != "" {
      // The capitals' top: the rule sits `gap_before` over it.
      if thick > 0pt { block(above: 0pt, below: rule-gap, line(length: 100%, stroke: thick + ink)) }
      block(above: 0pt, below: len(ls.at("space_below", default: "3pt")),
        text(top-edge: "cap-height", chars(ls, label)))
    } else if thick > 0pt {
      block(above: 0pt, below: rule-gap, line(length: 100%, stroke: thick + ink))
    }
    if cols < 2 { stack(notes); return }
    layout(region => {
      let w = (region.width - gap) / 2
      let lines(n) = int(calc.round((measure(block(width: w, one(n))).height + bs - size) / bs))
      let counts = notes.map(lines)
      let total = counts.sum()
      if notes.len() == 1 {
        // One note, divided by lines: the first half down the left.
        let rows = calc.quo(total + 1, 2)
        block(height: rows * bs - (bs - size), columns(2, gutter: gap, stack(notes)))
        return
      }
      // The note boundary nearest half way; on a tie, the left the longer.
      let (split, best, before) = (1, none, 0)
      for i in range(1, notes.len()) {
        before += counts.at(i - 1)
        let d = calc.abs(before - total / 2)
        if best == none or d < best or (d == best and before >= total - before) { (best, split) = (d, i) }
      }
      grid(columns: (w, w), column-gutter: gap, stack(notes.slice(0, split)), stack(notes.slice(split)))
    })
  })
}
