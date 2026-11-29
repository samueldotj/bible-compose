// chapters.typ — a book's body: where chapters open, their numbers in each
// placement, dropped initials, chapter labels, and the book's title.

#import "core.typ": *
#import "inline.typ": *
#import "paragraphs.typ": *
#import "blocks.typ": *
#import "outline.typ": *

// ---------------------------------------------------------------- starts --
// Begin where a `book_starts` or `chapter_starts` setting says.
#let start-at(where) = {
  if where == none or where == "continuous" { return }
  if where == "next_column" { if COLS > 1 { colbreak(weak: true) } else { pagebreak(weak: true) } }
  else if where == "left_page" { open-side(false) }
  else if where == "right_page" { open-side(true) }
  else if where == "blank_left_page" { open-side(false, double: true) }
  else if where == "blank_right_page" { open-side(true, double: true) }
  else if where == "blank_next_page" { break-to(blank: true) }
  else { break-to() }
}

// ---------------------------------------------------------- the captions --
#let CAPTIONS = (
  Chapter: (ta: "அதிகாரம்", hi: "अध्याय", es: "Capítulo", fr: "Chapitre", de: "Kapitel", pt: "Capítulo", it: "Capitolo", nl: "Hoofdstuk"),
  Psalm: (ta: "சங்கீதம்", hi: "भजन", es: "Salmo", fr: "Psaume", de: "Psalm", pt: "Salmo", it: "Salmo", nl: "Psalm"),
)

// The word set with this chapter's number: the Psalms' own when there is
// one, the chapter caption otherwise, translated when it is one of the two
// built-in words; a label's own word when it gave one.
#let chapter-caption(code, label-word: none) = {
  let caption = opt("chaptercaption", "")
  if code == "PSA" and opt("psalmcaption", "") != "" { caption = opt("psalmcaption", "") }
  if caption == "" { return "" }
  if label-word != none { return label-word }
  let words = CAPTIONS.at(caption, default: none)
  if words != none and LANG in words { words.at(LANG) } else { caption }
}

#let chapter-on-own-line() = {
  if not flag("chapternumbers") { return false }
  if opt("chapterplacement", "") in ("left_margin", "right_margin") { return false }
  if is-true(st("chapter"), "own_line") { return true }
  flag("dropcaps") and opt("dropcapof", "first_letter") != "chapter_number"
}

// A digit in ASCII or in one of the Indic scripts' own ranges.
#let is-digit(ch) = {
  let cp = ch.codepoints().first().to-unicode()
  if cp >= 0x30 and cp <= 0x39 { return true }
  let low = calc.rem(cp, 0x80)
  cp >= 0x0900 and cp <= 0x0DFF and low >= 0x66 and low <= 0x6F
}

// The word of a chapter label such as "அத்தியாயம் 1" — the label without its
// number — or none when the label is not a word and a number.
#let label-word(t) = {
  let cs = t.clusters()
  let (first, last) = (0, cs.len() - 1)
  while first <= last and (cs.at(first).trim() == "" or is-digit(cs.at(first))) { first += 1 }
  while last >= first and (cs.at(last).trim() == "" or is-digit(cs.at(last))) { last -= 1 }
  if first == 0 and last == cs.len() - 1 { return none }
  if cs.slice(first, last + 1).any(is-digit) { return none }
  let w = cs.slice(first, last + 1).join(default: "")
  if w == "" { none } else { w }
}

// ----------------------------------------------------------- ornaments --
#let ORN-INK = colour(opt("ornamentrulecolor", ""), d: black)

// What `title_ornament` / `chapter_ornament` draws under a title: a short
// rule, two with a diamond between, or a hairline the width of the frame.
#let ornament(kind) = {
  if kind == "underline" {
    v(14pt)
    line(length: 100%, stroke: 0.6pt + RULE-INK)
    return
  }
  if kind != "rule" and kind != "diamond" { return }
  let length = SIZE * 4.2
  let diamond = text(font: "DejaVu Serif", size: SIZE * 0.62, "◆")
  let lift = 0.35 * SIZE * 0.62
  let rule(w) = box(height: 0pt, baseline: -lift, line(length: w, stroke: 0.5pt + ORN-INK))
  block(above: 5pt + GAP, below: GAP, width: 100%, align(center, {
    if kind == "rule" { rule(length * 2); return }
    rule(length)
    h(SIZE * 0.6)
    text(fill: colour(opt("titleornamentcolor", ""), d: ORN-INK), diamond)
    h(SIZE * 0.6)
    rule(length)
  }))
}

// ------------------------------------------------------- the number itself --
// Inside a rule of the given thickness, a little padding between; with a
// gap, the rule stands that far outside, in its own ink.
#let bordered(body, width: 0.5pt, fill: none, ink: none, gap: 0pt) = {
  let pad = width + 1.5pt
  let inner = box(fill: fill, inset: pad, body)
  if gap > 0pt and width > 0pt {
    // The rule stands `gap` off the block, its own width beyond that.
    box(inset: gap + width / 2, stroke: width + if ink != none { ink } else { black }, outset: 0pt, inner)
  } else if width > 0pt {
    box(fill: fill, inset: pad, stroke: width + if ink != none { ink } else { black }, body)
  } else { inner }
}

#let number-content(n) = {
  let s = st("chapter")
  let body = chars(s, numeral(n))
  if is-true(s, "border") {
    bordered(body, width: len(s.at("border_width", default: "0.5pt")), ink: colour(s.at("border_color", default: ""), d: black), gap: len(s.at("border_gap", default: "0pt")))
  } else { body }
}

// A number set in the text, at the start of its line, with its gaps. Its
// extents those of a capital, not of its font size's em, so the line it
// opens is pushed down only as far as the figure's own height.
#let in-text-number(n) = {
  let s = st("chapter")
  box({
    h(len(s.at("gap_before", default: "0pt")))
    text(top-edge: "bounds", bottom-edge: -0.2 * SIZE, number-content(n))
    h(len(s.at("gap_after", default: "4pt")))
  })
}

// The number on a line of its own: caption, number, ornament.
#let chapter-own-line(n, code, label-word: none) = {
  let s = st("chapter")
  let c = st("chapter_caption")
  let caption = chapter-caption(code, label-word: label-word)
  let above = caption != "" and is-true(c, "own_line")
  let band = opt("chapterornament", "") == "band"
  let band-rule = block(above: 0pt, below: 0pt, line(length: 100%, stroke: len(s.at("border_width", default: "0.5pt")) + ORN-INK))
  block(sticky: true, above: len(s.at("space_above", default: "0pt")) + GAP, below: len(s.at("space_below", default: "0pt")) + GAP, width: 100%, {
    set par(first-line-indent: 0pt, hanging-indent: 0pt, justify: false)
    if band { band-rule; v(4pt) }
    if above {
      block(sticky: true, below: len(c.at("space_below", default: "0pt")) + GAP, align(style-align(c, d: style-align(s)), chars(c, caption)))
    }
    align(style-align(s), {
      if caption != "" and not above { chars(c, caption); h(len(c.at("gap_after", default: "0.3em"))) }
      number-content(n)
    })
    if band { v(3pt); band-rule }
    let kind = opt("chapterornament", "")
    if kind != "band" { ornament(kind) }
  })
}

// ---------------------------------------------------------- drop caps --
// The cap, N lines deep: its top on the first line's cap height, its foot on
// the Nth line's baseline.
#let cap-ratio(args) = measure(text(..args, size: 100pt, top-edge: "cap-height", bottom-edge: "baseline", "H")).height / 100pt
#let cap-box(cap, lines, s) = {
  let args = (weight: int(s.at("weight", default: "700")))
  if "color" in s { args.fill = colour(s.color) }
  if s.at("font_family", default: "") != "" { args.font = (s.font_family,) + FONT }
  // Each font's own cap height, measured: the letter's top on the first
  // line's capitals, its foot on the Nth line's baseline.
  let letter = context {
    let cap-h = (lines - 1) * LEAD + cap-ratio((:)) * SIZE
    let size = cap-h / cap-ratio(args)
    box(height: cap-h, {
      set text(top-edge: "cap-height", bottom-edge: "baseline")
      text(..args, size: size, cap)
    })
  }
  let border = is-true(s, "border")
  let bg = s.at("background", default: "")
  if border or bg != "" {
    bordered(letter, width: if border { len(s.at("border_width", default: "0.5pt")) } else { 0pt },
      fill: if bg != "" { colour(bg) } else { none }, ink: colour(s.at("border_color", default: ""), d: black),
      gap: len(s.at("border_gap", default: "0pt")))
  } else { letter }
}

// A drop cap beside the opening of `items`: the first paragraph and, when
// that is shorter than the cap, the ones after it (the class's carried hang).
#let drop-group(capbox, items, lines, standoff: 4pt) = layout(size => {
  let cw = measure(capbox).width + standoff
  let w = size.width - cw
  let beside = ()
  let after = ()
  let used = 0
  let i = 0
  while i < items.len() {
    let it = items.at(i)
    if used >= lines { after.push(set-item(it)); i += 1; continue }
    let fi = if i == 0 { 0pt } else { it.at("side-fi", default: it.fi) }
    let n = nlines(par-body(it.s, it.atoms, fi: fi, hang: it.hang), w - it.inset)
    if used + n <= lines {
      beside.push(pad(left: it.inset, par-body(it.s, it.atoms, fi: fi, hang: it.hang)))
      used += n
    } else {
      let k = fit(it.s, it.atoms, lines - used, w - it.inset, fi: fi, hang: it.hang)
      beside.push(pad(left: it.inset, par-body(it.s, it.atoms.slice(0, k), fi: fi, hang: it.hang, justify-last: true)))
      after.push(block(above: GAP, below: space(it.s).below, pad(left: it.inset, par-body(it.s, it.atoms.slice(k), fi: 0pt, hang: it.hang))))
      used = lines
    }
    i += 1
  }
  // A cap deeper than what stood beside it: the space it still needs.
  let short = calc.max(0, lines - used)
  block(above: space(items.first().s).above, below: GAP, grid(columns: (cw, w), pad(top: (0.8 - cap-ratio((:))) * SIZE, capbox), stack(spacing: GAP, ..beside, ..range(short).map(_ => v(SIZE)))))
  for b in after { b }
})

// --------------------------------------------------------------- labels --
#let chapter-label(c) = {
  let s = st("paragraph.cl")
  block(sticky: true, above: len(s.at("space_above", default: "0pt")) + LEAD, below: len(s.at("space_below", default: "0pt")) + GAP, width: 100%,
    align(style-align(s, d: center), chars(s, render-inline(c.children))))
}

// A stanza rule: half a point, a tenth of the column in from each side, in
// the ornament ink.
#let stanza-rule(above: 0pt, below: 0pt) = block(above: above, below: below, width: 100%,
  pad(x: 10%, line(length: 100%, stroke: 0.5pt + ORN-INK)))

// ---------------------------------------------------------- side column --
// With `sidecolumn`, the text stands in by the column and its gap; section
// headings and their ranges leave the text and are set in the column,
// right-aligned, level with the first line of the paragraph they open.
#let SIDE-W = len(opt("sidecolumn", "0pt"))
#let SIDE-LEAD = if SIDE-W > 0pt { SIDE-W + len(opt("sidegap", "0pt")) } else { 0pt }
#let side-kinds = ("s", "r", "sr")

// The waiting side-heads, as a box of no size at the head of a line.
#let side-box(heads) = {
  let first = st("heading." + heads.first().attrs.at("style", default: "s") + heads.first().attrs.at("level", default: "1"))
  let size = len(first.at("font_size", default: ""), d: SIZE)
  box(width: 0pt, height: 0pt, place(top + left, dx: -SIDE-LEAD, dy: -size * 0.95,
    block(width: SIDE-W, {
      set par(first-line-indent: 0pt, hanging-indent: 0pt, justify: false, leading: size * 0.3)
      let parts = ()
      for h in heads {
        let a = h.attrs
        let sel = "heading." + a.at("style", default: "s") + a.at("level", default: "1")
        let s = st(sel)
        parts.push(chars(s, render-inline(h.children.filter(k => not (type(k) == dictionary and k.tag == "chapter")))))
        let span = a.at("span", default: "")
        if span != "" and flag("sectionranges") and a.at("style", default: "s") == "s" {
          parts.push(chars(st("heading.r1"), span))
        }
      }
      // One ragged-left paragraph, a line to each: the column has no height
      // of its own here for blocks to flow in.
      align(end, par(parts.join(linebreak())))
    })))
}

// ------------------------------------------------------------ the body --
#let is-par(k) = type(k) == dictionary and k.tag in ("para", "poetry", "item")
#let is-heading(k) = type(k) == dictionary and k.tag == "heading"
#let chapter-in(k) = if type(k) == dictionary and k.tag == "chapter" { k } else if type(k) == dictionary and k.tag in ("para", "poetry", "item", "heading") {
  k.children.find(x => type(x) == dictionary and x.tag == "chapter")
} else { none }
#let initial-of(k) = if is-par(k) { k.children.find(x => type(x) == dictionary and x.tag == "initial") } else { none }
#let without(k, tag) = (tag: k.tag, attrs: k.attrs, children: k.children.filter(x => not (type(x) == dictionary and x.tag == tag)))

// ---------------------------------------------------------- the fit test --
// The width of one column of text.
#let COLUMN-W = {
  let paper = opt("papersize", "6in x 9in").split("x").map(s => len(s.trim()))
  let w = paper.at(0) - len(opt("margininner", "0.75in")) - len(opt("marginouter", "0.6in"))
  (w - COL-GUTTER * (COLS - 1)) / COLS
}
#let FRAME-H = {
  let paper = opt("papersize", "6in x 9in").split("x").map(s => len(s.trim()))
  let ph(s, d) = { let t = str(s).trim(); if t.ends-with("%ph") { float(t.slice(0, -3)) / 100 * paper.at(1) } else { len(t, d: d) } }
  paper.at(1) - len(opt("margintop", "0.75in")) - len(opt("marginbottom", "0.75in")) - ph(opt("footsep", "3%ph"), 0.03 * paper.at(1))
}

// The text of everything from a chapter's anchor to the end of its first `n`
// verses, read across the book's blocks.
#let opening-text(body, i, n) = {
  let out = ""
  let seen = 0
  let walk(c, out, seen) = {
    if type(c) == str { return (out + c, seen) }
    if c.tag == "verse" { seen += 1; if seen > n { return (out, seen) } }
    if c.tag in ("note", "xref", "chapter", "milestone", "unsupported") { return (out, seen) }
    for k in c.children { (out, seen) = walk(k, out, seen); if seen > n { break } }
    (out, seen)
  }
  let j = i
  while j < body.len() and seen <= n {
    let k = body.at(j)
    if type(k) == dictionary {
      if j > i and chapter-in(k) != none { break }
      (out, seen) = walk(k, out + " ", seen)
    }
    j += 1
  }
  out
}

// Keep room for a chapter's opening: an unbreakable block as tall as its
// first verses need, then as much space taken back. If the block does not fit
// in what is left of the column, it — and the chapter with it — moves on.
// Not when the opening could not fit a whole column anyway.
#let keep-room(sample) = context {
  let need = measure(block(width: COLUMN-W, par(first-line-indent: 0pt, sample))).height + LEAD + SIZE * 2.3
  if need > FRAME-H { return }
  block(height: need, width: 100%, breakable: false, above: 0pt, below: 0pt)
  v(-need - GAP, weak: false)
}

#let render-block(c) = {
  if type(c) == str { return }
  let t = c.tag
  if t in ("para", "poetry", "item") {
    if t == "para" and c.attrs.at("style", default: "") == "cl" { chapter-label(c) }
    else { set-item(item-of(c)) }
  }
  else if t == "heading" { render-heading(c) }
  else if t == "table" { render-table(c) }
  else if t == "break" { v(LEAD) }
  else if t == "figure" { render-figure(c) }
  else if t == "sidebar" { render-sidebar(c, render-block) }
  else if t == "note" or t == "xref" { render-inline((c,)) }
  else { render-inline((c,)) }
}

// One book's blocks in order. A chapter's number waits for the first
// paragraph after it (and after its heading and label), which it drops into
// or opens.
#let book-body(code, name, body, starts: true) = {
  let lines = int(opt("dropcaplines", "2"))
  let numbers = flag("chapternumbers")
  let placement = opt("chapterplacement", "")
  let drops = flag("dropcaps")
  let of = opt("dropcapof", "first_letter")
  // A number set on its own line by its style is not dropped as well.
  let number-drops = drops and of == "chapter_number" and not is-true(st("chapter"), "own_line")
  let own-line = chapter-on-own-line()
  let s = st("chapter")
  let pending = none      // a chapter whose number waits for its paragraph
  let first-chapter = true
  let flush = true        // the next paragraph is set flush
  let stanza = false      // a run of poetry is open, ruled above
  let side = ()           // side-heads waiting for their paragraph
  let i = 0
  while i < body.len() {
    let k = body.at(i)
    // A passage ends at a heading: its study notes are set under it.
    if is-heading(k) { flush-study() }
    // A run of poetry is ruled above and below (`poetryrules`).
    if flag("poetryrules") and type(k) == dictionary {
      let poetic = k.tag == "poetry"
      if poetic and not stanza { stanza-rule(above: 5pt, below: 4pt); stanza = true }
      else if not poetic and stanza { stanza-rule(above: 7pt, below: 5pt); stanza = false }
    }
    // The side-heads go with the paragraph they open.
    let side-lead = if side.len() > 0 and is-par(k) and k.attrs.at("style", default: "") != "cl" { side-box(side) } else { none }
    if side-lead != none { side = () }
    let with-side(x) = if side-lead == none { x } else if x == none { side-lead } else { side-lead + x }
    let ch = chapter-in(k)
    if ch != none {
      let n = int(ch.attrs.n)
      if not first-chapter and starts { start-at(opt("chapterstarts", "continuous")) }
      let verses = int(opt("startverses", "0"))
      if not first-chapter and verses > 0 { keep-room(opening-text(body, i, verses)) }
      first-chapter = false
      CHAP.update(n)
      restart-notes("per_chapter")
      bookmark(name + " " + str(n), 2, name: code + "." + str(n))
      // A label right after the chapter that is a word and a number gives
      // the caption its word.
      let lw = none
      let next = if is-heading(k) { none } else { body.slice(i + 1).find(x => type(x) == dictionary) }
      if numbers and own-line {
        // The label may be the paragraph the chapter arrives in.
        let label = if k.tag == "para" and k.attrs.at("style", default: "") == "cl" { k } else { body.slice(i + 1).find(x => type(x) == dictionary) }
        if label != none and label.tag == "para" and label.attrs.at("style", default: "") == "cl" {
          let w = label-word(plain(label))
          let captioned = opt("chaptercaption", "") != "" or (code == "PSA" and opt("psalmcaption", "") != "")
          if captioned and w != none { lw = w }
        }
        chapter-own-line(n, code, label-word: lw)
      }
      pending = (n: n, label-word: lw)
      flush = true
      // A chapter on its own (its label hidden): nothing to set here.
      if k.tag == "chapter" { i += 1; continue }
      k = without(k, "chapter")
      if is-heading(k) and SIDE-W > 0pt and k.attrs.at("style", default: "s") in side-kinds {
        side.push(k)
        i += 1
        continue
      }
      if is-heading(k) {
        // A number set in the text opens the heading it arrives in, as the
        // class sets it where the chapter is; only one that drops waits for
        // the paragraph.
        let in-text = numbers and not own-line and not number-drops and placement not in ("left_margin", "right_margin")
        if in-text {
          render-heading(k, lead: in-text-number(n))
          pending = none
        } else {
          render-heading(k)
        }
        i += 1
        continue
      }
    }
    if is-par(k) and k.attrs.at("style", default: "") == "cl" {
      // A label whose word became the caption is not printed again.
      if not (pending != none and pending.label-word != none) { chapter-label(k) }
      i += 1
      continue
    }
    if is-heading(k) and SIDE-W > 0pt and k.attrs.at("style", default: "s") in side-kinds {
      side.push(k); flush = true; i += 1; continue
    }
    if is-heading(k) { render-heading(k); flush = true; i += 1; continue }
    if pending != none and is-par(k) and numbers {
      let n = pending.n
      pending = none
      let ini = initial-of(k)
      if drops and of != "chapter_number" and ini != none {
        // The initial is the cap: take it out of the first word.
        let items = (item-of(without(k, "initial")),)
        let j = i + 1
        while j < body.len() and items.len() < lines and is-par(body.at(j)) and chapter-in(body.at(j)) == none {
          items.push(item-of(body.at(j)))
          j += 1
        }
        drop-group(cap-box(ini.children.join(default: ""), lines, st("initial")), items, lines)
        flush = false
        i = j
        continue
      }
      if number-drops {
        let items = (item-of(k),)
        let j = i + 1
        while j < body.len() and items.len() < lines and is-par(body.at(j)) and chapter-in(body.at(j)) == none {
          items.push(item-of(body.at(j)))
          j += 1
        }
        let cs = s
        let capbox = cap-box(numeral(n), lines, cs)
        drop-group(capbox, items, lines, standoff: len(s.at("gap_after", default: "4pt")))
        flush = false
        i = j
        continue
      }
      if placement in ("left_margin", "right_margin") {
        set-item(item-of(k), fi: 0pt, lead: with-side(margin-number(placement, chars(s, numeral(n)))))
        flush = false
        i += 1
        continue
      }
      if own-line {
        set-item(item-of(k), fi: 0pt, lead: with-side(none))
        flush = false
        i += 1
        continue
      }
      // In the text: the number opens the paragraph's first line.
      set-item(item-of(k), fi: 0pt, lead: with-side(in-text-number(n)))
      flush = false
      i += 1
      continue
    }
    if is-par(k) {
      // Poetry keeps its indent under a heading: the class never sets it flush.
      if flush and k.tag != "poetry" { set-item(item-of(k), fi: 0pt, lead: with-side(none)) } else { set-item(item-of(k), lead: with-side(none)) }
      flush = false
      i += 1
      continue
    }
    render-block(k)
    i += 1
  }
  if stanza { stanza-rule(above: 7pt, below: 5pt) }
  flush-study()
}

// ------------------------------------------------------------ the title --
#let book-title(a) = {
  let s = st("book")
  let lead = a.at("lead", default: "")
  let name = a.at("name", default: a.at("code", default: ""))
  // SILE spaces lines by their glyphs' own extents, a line of display type
  // standing `lineskip` (1pt) clear of the next rather than a leading's
  // worth: so the title is as tall as its letters and as deep as a line of
  // the body, and the gap under it is its space and that 1pt.
  block(width: 100%, below: len(s.at("space_below", default: "0pt")) + 1pt, {
    set par(first-line-indent: 0pt, hanging-indent: 0pt, justify: false)
    set text(top-edge: "bounds", bottom-edge: -0.2 * SIZE)
    if flag("showtitlelead") and lead != "" and not (SIDE-W > 0pt and s.at("align", default: "center") == "start") {
      let ls = st("book_lead")
      block(below: len(ls.at("space_below", default: "0pt")) + GAP, align(style-align(ls, d: center), chars(ls, lead)))
    }
    let al = s.at("align", default: "center")
    if SIDE-W > 0pt and al == "start" {
      // The lead-in in the side column beside the title, right-aligned,
      // its last line on the title's baseline.
      let beside = if flag("showtitlelead") and lead != "" {
        let ls = st("book_lead")
        let size = len(ls.at("font_size", default: ""), d: SIZE)
        box(width: 0pt, height: 0pt, place(bottom + right, dx: -(SIDE-LEAD - SIDE-W),
          block(width: SIDE-W, {
            set par(first-line-indent: 0pt, justify: false, leading: size * 0.4)
            set text(bottom-edge: "baseline", hyphenate: false)
            align(end, chars(ls, lead))
          })))
      }
      pad(left: SIDE-LEAD, { beside; chars(s, name) })
    } else {
      align(style-align(s, d: center), chars(s, name))
    }
    ornament(opt("titleornament", ""))
  })
}

#let render-book(b, first: false) = {
  let a = b.attrs
  let code = a.at("code", default: "")
  let name = a.at("name", default: code)
  if not first { start-at(opt("bookstarts", "next_page")) }
  BOOK.update((code: code, name: name, alt: a.at("altname", default: name)))
  CHAP.update(0)
  restart-notes("per_book")
  restart-notes("per_chapter")
  let body = b.children.filter(k => not is-ws(k))
  let title = book-title(a)
  let toc = [#metadata((name: a.at("tocname", default: name), code: code))<bc-toc>]
  bookmark(name, 1, name: code)
  toc
  // Across both columns: the title comes before the columns open. The marks
  // either side of it keep the column rule out of it.
  [#metadata(code)<bc-title-top>]
  title
  [#metadata(code)<bc-title-end>]
  let cs = opt("chapterstarts", "continuous")
  // Padded only for a side column: a pad is a container, and a page break
  // cannot fall inside one.
  let body-of(code, name, body, starts: true) = if SIDE-LEAD > 0pt {
    pad(left: SIDE-LEAD, book-body(code, name, body, starts: starts))
  } else { book-body(code, name, body, starts: starts) }
  if COLS > 1 and cs not in ("continuous", "next_column") {
    // A page break cannot fall inside a set of columns, so a chapter that
    // opens a page opens a new set of them, after the break.
    let segments = ((),)
    for k in body {
      if chapter-in(k) != none and segments.last().any(x => chapter-in(x) != none) { segments.push(()) }
      segments.last().push(k)
    }
    for (j, seg) in segments.enumerate() {
      if j > 0 { start-at(cs) }
      columns(COLS, gutter: COL-GUTTER, body-of(code, name, seg, starts: false))
    }
  } else if COLS > 1 {
    columns(COLS, gutter: COL-GUTTER, body-of(code, name, body))
  } else {
    body-of(code, name, body)
  }
}
