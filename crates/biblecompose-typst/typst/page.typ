// page.typ — the page: its geometry, the running head and foot, and the
// furniture drawn on it (rules, the frame, note lines).
//
// Geometry follows the class's frames: the text block runs from the top
// margin to `marginbottom + footsep` above the foot; the head's line starts
// `headsep` above the text block, the folio's at the bottom margin.

#import "core.typ": *
#import "inline.typ": flush-refs, note-entry, NOTE-COL, NOTE-COL-INSET, COL-GUTTER

#let PAPER = opt("papersize", "6in x 9in").split("x").map(s => len(s.trim()))
#let PW = PAPER.at(0)
#let PH = PAPER.at(1)
// A percentage of the page height, as SILE's `%ph` reads.
#let ph(s, d) = {
  let t = str(s).trim()
  if t.ends-with("%ph") { float(t.slice(0, -3)) / 100 * PH } else { len(t, d: d) }
}
#let MT = len(opt("margintop", "0.75in"))
#let MB = len(opt("marginbottom", "0.75in"))
#let MI = len(opt("margininner", "0.75in"))
#let MO = len(opt("marginouter", "0.6in"))
#let HEADSEP = ph(opt("headsep", "4%ph"), 0.04 * PH)
#let FOOTSEP = ph(opt("footsep", "3%ph"), 0.03 * PH)
#let GUTTER = len(opt("gutter", "14pt"))
#let TEXT-W = PW - MI - MO
#let TEXT-BOTTOM = PH - MB - FOOTSEP

// ------------------------------------------------------------- fields --
// One field of a head or foot template, or none when this page has nothing
// for it. Names compare as the resolver's do: lower case, no underscores.
#let field-value(name, f, l) = {
  let key = lower(name.replace("_", ""))
  let b = if f != none { f } else { l }
  if key == "page" { return context counter(page).display() }
  if key == "book" { return if b != none { b.n } else { none } }
  if key == "title" { let t = opt("title", ""); return if t == "" { none } else { t } }
  if key == "altbook" { return if b != none and b.a != "" { b.a } else { none } }
  if f == none { return none }
  if key == "range" {
    return if f.c == l.c and f.v == l.v { str(f.c) + ":" + str(f.v) }
      else { str(f.c) + ":" + str(f.v) + "–" + str(l.c) + ":" + str(l.v) }
  }
  if key == "firstreference" { return str(f.c) + ":" + str(f.v) }
  if key == "lastreference" { return str(l.c) + ":" + str(l.v) }
  if key == "firstchapter" { return str(f.c) }
  if key == "firstverse" { return str(f.v) }
  if key == "lastchapter" { return str(l.c) }
  if key == "lastverse" { return str(l.v) }
  none
}

// Numbers and references are set in a box of their own, left to right: the
// head is one line, and beside an Arabic or Hebrew book name the bidi pass
// would otherwise reorder `6:12–7:23` run by run.
#let BOXED = ("page", "range", "firstreference", "lastreference", "firstchapter", "firstverse", "lastchapter", "lastverse")

#let ORN-INK = colour(opt("ornamentrulecolor", ""), d: black)

// A ◆ or ▬ in a template is an ornament in the ornament ink, not a letter.
#let ornament-text(t) = {
  let parts = t.split(regex("◆|▬"))
  let marks = t.matches(regex("◆|▬")).map(m => m.text)
  for (i, txt) in parts.enumerate() {
    if txt != "" { txt }
    let orn = marks.at(i, default: none)
    if orn == "▬" {
      box(width: 2em, height: 0.36em + 0.14em, place(bottom + left, dy: -0.36em + 0.14em, line(length: 2em, stroke: 0.28em + ORN-INK)))
      h(0.9em)
    } else if orn == "◆" {
      text(font: "DejaVu Serif", size: 0.7em, fill: ORN-INK, weight: 400, style: "normal", tracking: 0pt, "◆")
    }
  }
}

// A slot: its template with each field replaced. Nothing for an empty
// template, nor for one whose fields all have nothing on this page.
#let fill-template(tpl, f, l) = {
  if tpl == "" { return none }
  let pieces = ()
  let run = ""
  let (any-field, any-value) = (false, false)
  let cs = tpl.clusters()
  let i = 0
  while i < cs.len() {
    let c = cs.at(i)
    let next = if i + 1 < cs.len() { cs.at(i + 1) } else { none }
    if (c == "{" or c == "}") and next == c { run += c; i += 2; continue }
    if c == "{" {
      let close = none
      let j = i + 1
      while j < cs.len() { if cs.at(j) == "}" { close = j; break }; j += 1 }
      if close == none { run += cs.slice(i).join(); break }
      let name = cs.slice(i + 1, close).join(default: "")
      let v = field-value(name, f, l)
      any-field = true
      if v != none {
        any-value = true
        if lower(name.replace("_", "")) in BOXED {
          if run != "" { pieces.push(ornament-text(run)); run = "" }
          pieces.push(box(text(dir: ltr, tracking: 0pt, v)))
        } else if type(v) == str { run += v } else {
          if run != "" { pieces.push(ornament-text(run)); run = "" }
          pieces.push(v)
        }
      }
      i = close + 1
      continue
    }
    run += c
    i += 1
  }
  if run != "" { pieces.push(ornament-text(run)) }
  if any-field and not any-value { return none }
  pieces.join()
}

// The verses on this page: the first and last <bcv> after `from` (this
// page's head marker) on this page. A page with none carries the last verse
// before it — of the same book: nothing is carried across a book.
#let page-refs(from) = {
  let p = from.page()
  let on = ()
  for m in query(selector(<bcv>).after(from)) {
    if m.location().page() != p { break }
    on.push(m.value)
  }
  if on.len() > 0 { return (on.first(), on.last()) }
  let before = query(selector(<bcv>).before(from))
  if before.len() > 0 {
    let v = before.last().value
    if v.b == BOOK.at(from).code { return (v, v) }
  }
  (none, none)
}

// The page's head marker, which the head drops and the foot reads from.
#let top-of-page() = {
  let tops = query(<bc-top>)
  let p = here().page()
  let t = tops.at(p - 1, default: none)
  if t != none and t.location().page() == p { return t.location() }
  let found = tops.find(m => m.location().page() == p)
  if found != none { found.location() } else { here() }
}

// A short rule either side of the folio (`foliorules`).
#let flank() = {
  let ink = colour(opt("footerrulecolor", ""), d: black)
  box(width: 2.4em, height: 0.33em, place(bottom + left, dy: -0.33em, line(length: 2.4em, stroke: 0.5pt + ink)))
}

// One line of three slots.
#let slot-line(side, which, f, l) = {
  let pre = side + which
  let slots = ("left", "center", "right").map(pos => opt(pre + pos, ""))
  if slots.all(s => s == "") { return none }
  let cells = slots.map(t => fill-template(t, f, l))
  let s = st(if which == "header" { "head" } else { "folio" })
  let flanked = which == "footer" and flag("foliorules") and slots.at(1) != ""
  let centre = if flanked and cells.at(1) != none {
    { flank(); h(0.9em); cells.at(1); h(0.9em); flank() }
  } else { cells.at(1) }
  set par(first-line-indent: 0pt, hanging-indent: 0pt, justify: false)
  set text(style: "normal", weight: 400)
  chars(s, grid(columns: (1fr, auto, 1fr), align(start, cells.at(0)), align(center, centre), align(end, cells.at(2))))
}

// ---------------------------------------------------------------- rules --
#let rule-ink(k) = colour(opt(k, ""), d: RULE-INK)

// A horizontal rule of thickness `t` whose top edge is at `y` (page frame).
#let hrule(x, y, w, t, ink) = place(top + left, dx: x, dy: y + t / 2, line(length: w, stroke: t + ink))
#let vrule(x, y1, y2, t, ink) = place(top + left, dx: x, dy: y1, line(angle: 90deg, length: y2 - y1, stroke: t + ink))

#let is-recto() = calc.odd(here().page())
#let text-left() = if is-recto() { MI } else { MO }

// The rules a body page carries: under the head, over the foot, down the
// gutter, and the note lines in the outer margin. Drawn in the page's own
// frame from the foreground.
#let page-rules() = {
  let left = text-left()
  let right = left + TEXT-W
  let head = thick("headerrule")
  // On the page a book opens with an underlined title, the title's rule
  // stands in for the head's.
  let opening = opt("titleornament", "") == "underline" and query(<bc-toc>).any(m => m.location().page() == here().page())
  if head != none and not opening {
    let htop = MT - HEADSEP
    let y = calc.max(htop.pt(), (MT - len(opt("headerrulegap", "10pt")) - head).pt()) * 1pt
    hrule(left, y, TEXT-W, head, rule-ink("headerrulecolor"))
  }
  let foot = thick("footerrule")
  if foot != none {
    let ftop = PH - MB
    let y = calc.min((ftop - foot).pt(), (TEXT-BOTTOM + len(opt("footerrulegap", "3pt"))).pt()) * 1pt
    hrule(left, y, TEXT-W, foot, rule-ink("footerrulecolor"))
  }
  let gut = thick("columnrule")
  if gut != none and COLS >= 2 {
    let colw = (TEXT-W - COL-GUTTER * (COLS - 1)) / COLS
    for k in range(1, COLS) {
      let x0 = left + colw * k + COL-GUTTER * (k - 1)
      // Down the middle of the gutter; or, with a centre column there, one
      // down each side of it.
      let xs = if NOTE-COL > 0pt { (x0 + GUTTER, x0 + COL-GUTTER - GUTTER) } else { (x0 + GUTTER / 2,) }
      // Not through a book's title, which runs across the columns: the
      // rule stops above it and starts again where the columns open.
      let p = here().page()
      let on-page(lbl) = query(lbl).filter(m => m.location().page() == p).map(m => m.location().position().y)
      let tops = on-page(<bc-title-top>)
      let ends = on-page(<bc-title-end>)
      let spans = ()
      let y0 = MT
      for (i, t) in tops.enumerate() {
        if t > y0 { spans.push((y0, t)) }
        y0 = calc.max(y0.pt(), ends.at(i, default: TEXT-BOTTOM).pt()) * 1pt
      }
      if y0 < TEXT-BOTTOM { spans.push((y0, TEXT-BOTTOM)) }
      for (a, b) in spans { for x in xs { vrule(x, a, b, gut, rule-ink("columnrulecolor")) } }
    }
  }
  if flag("notelines") {
    let gap = 10pt
    let (start, stop) = (gap, PW - gap)
    if opt("frame", "none") in ("single", "double", "thick_thin") {
      let inset = len(opt("frameinset", "0pt"))
      (start, stop) = (inset + gap, PW - inset - gap)
    }
    let (x1, x2) = if is-recto() { (right + gap, stop) } else { (start, left - gap) }
    let spacing = len(opt("notelinespacing", "0pt"))
    if spacing > 2pt and x2 - x1 > 12pt {
      let y = MT + spacing
      while y <= TEXT-BOTTOM {
        hrule(x1, y, x2 - x1, 0.4pt, RULE-INK)
        y += spacing
      }
    }
  }
}

// ---------------------------------------------------------- centre column --
// The notes called on this page, in the centre column in the order they were
// called: from the top of the page's text, the reference leading, on a
// leading of their own (1.35 times their size), as the class keys them.
// What does not fit the column is not set: the class carries it to the next
// page's column, which this does not yet do.
#let column-notes() = {
  if NOTE-COL <= 0pt { return }
  let p = here().page()
  let notes = query(<bc-colnote>).filter(m => m.location().page() == p)
  if notes.len() == 0 { return }
  let colw = (TEXT-W - COL-GUTTER) / 2
  let x = text-left() + colw + GUTTER + NOTE-COL-INSET
  let w = NOTE-COL - 2 * NOTE-COL-INSET
  // Under a book's title, where the columns start, rather than behind it.
  let firsts = query(<bcv>).filter(m => m.location().page() == p).map(m => m.location().position().y)
  let y0 = if firsts.len() == 0 { MT } else { calc.max(MT.pt(), calc.min(..firsts.map(y => y.pt()))) * 1pt }
  place(top + left, dx: x, dy: y0, block(width: w, height: TEXT-BOTTOM - y0, clip: true, {
    for (i, m) in notes.enumerate() {
      let n = m.value
      let s = st(n.selector)
      let above = if i == 0 { 0pt } else { len(s.at("space_above", default: ""), d: 3pt) }
      block(above: above, below: 0pt, align(style-align(s),
        note-entry(n.selector, n.mark, n.origin, n.body, in-column: true)))
    }
  }))
}

// A frame round the page, inside the trim: one rule, two, or thick and thin.
#let page-frame() = {
  let kind = opt("frame", "none")
  if kind not in ("single", "double", "thick_thin") { return }
  let w = len(opt("framewidth", "0pt"))
  if w <= 0pt { return }
  let inset = len(opt("frameinset", "0pt"))
  let bx(x, y, width, height, w) = {
    hrule(x, y, width, w, RULE-INK)
    hrule(x, y + height - w, width, w, RULE-INK)
    vrule(x + w / 2, y, y + height, w, RULE-INK)
    vrule(x + width - w / 2, y, y + height, w, RULE-INK)
  }
  bx(inset, inset, PW - 2 * inset, PH - 2 * inset, w)
  if kind == "double" {
    let gap = w * 2 + 2pt
    bx(inset + gap, inset + gap, PW - 2 * (inset + gap), PH - 2 * (inset + gap), w)
  } else if kind == "thick_thin" {
    let gap = w + calc.max(2, w.pt() * 2.5) * 1pt
    bx(inset + gap, inset + gap, PW - 2 * (inset + gap), PH - 2 * (inset + gap), w / 2)
  }
}

// ----------------------------------------------------------------- setup --
#let page-setup(body) = {
  set page(
    width: PW, height: PH,
    margin: (inside: MI, outside: MO, top: MT, bottom: MB + FOOTSEP),
    header-ascent: 0pt,
    footer-descent: 0pt,
    header: context {
      [#metadata(here().page())<bc-top>]
      let p = here().page()
      if in-front(p) or is-blank(p) { return }
      let side = if is-recto() { "recto" } else { "verso" }
      let (f, l) = page-refs(here())
      place(top + left, dy: MT - HEADSEP, block(width: 100%, slot-line(side, "header", f, l)))
    },
    footer: context {
      let p = here().page()
      if in-front(p) or is-blank(p) { return }
      let side = if is-recto() { "recto" } else { "verso" }
      let (f, l) = page-refs(top-of-page())
      place(top + left, dy: FOOTSEP, block(width: 100%, slot-line(side, "footer", f, l)))
    },
    foreground: context {
      let p = here().page()
      if is-blank(p) { return }
      if not in-front(p) { page-rules(); column-notes() }
      page-frame()
    },
  )
  // References gathered under their paragraph go out after it. A show rule
  // rather than a call in each paragraph's maker, so every kind of paragraph
  // flushes. A note's text is inline in its entry, not a `par`, so the
  // references never land in the note area.
  show par: it => if opt("crossrefplacement", "note_area") == "end_of_paragraph" { it; flush-refs() } else { it }
  body
}
