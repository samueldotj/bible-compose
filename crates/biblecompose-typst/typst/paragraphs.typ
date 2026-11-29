// paragraphs.typ — paragraphs, poetry and list items, and the two things
// that need to know where a paragraph's lines break: the drop cap (how many
// words sit beside the cap) and the quotation hang (where a quotation's last
// line ends).
//
// Typst does not expose its line breaks, so those paragraphs are cut into
// *atoms* — a word with everything glued to it: its verse number, note
// callers, styling — and a break is found by measuring: the longest run of
// atoms that sets in N lines.

#import "core.typ": *
#import "inline.typ": *

#let J(s) = flag("justify") and s.at("align", default: "") in ("", "justify")

// ---- numbers in the margin ------------------------------------------------
// Set level with the line they are pushed on, in the margin beside the
// column: several on one line are set side by side, `between` apart, as the
// class groups them. Each drops a marker; the first of a line's group places
// them all — here, each places itself at its share of the group's width.
#let MNUM = counter("bc-mnum")
#let PAPER-W = len(opt("papersize", "6in x 9in").split("x").at(0).trim())
#let COL-W = {
  let w = PAPER-W - len(opt("margininner", "0.75in")) - len(opt("marginouter", "0.6in"))
  (w - len(opt("gutter", "14pt")) * (COLS - 1)) / COLS
}

// The left and right edges of the column a point on the page is in.
#let column-edges(x, page) = {
  let left = if calc.odd(page) { len(opt("margininner", "0.75in")) } else { len(opt("marginouter", "0.6in")) }
  let gut = len(opt("gutter", "14pt"))
  // The boundary is the middle of the gutter: a mark at the very start of a
  // column can report a point a little left of its edge.
  let k = calc.min(COLS - 1, calc.max(0, int(calc.floor(((x - left + gut / 2) / (COL-W + gut))))))
  let l = left + k * (COL-W + gut)
  (l, l + COL-W)
}

#let margin-number(placement, body) = {
  MNUM.step()
  box(width: 0pt, context {
    let me = here().position()
    let w = measure(body).width
    [#metadata((w: w, p: placement, y: me.y, page: me.page))<bc-mnum>]
    let all = query(<bc-mnum>)
    let i = MNUM.get().first() - 1
    // Before the markers are known — the first layout pass — every number is
    // a group of one. (Not a stand-in list of every number before it, which
    // grew quadratically and took 13 GB on a New Testament.)
    let known = i < all.len()
    let same(j) = {
      if not known or j < 0 or j >= all.len() { return false }
      let m = all.at(j).value
      m.page == me.page and m.p == placement and calc.abs((m.y - me.y).pt()) < 0.5
    }
    let first = i
    while same(first - 1) { first -= 1 }
    let last = i
    while same(last + 1) { last += 1 }
    let between = SIZE * 0.3
    let width(j) = if known { all.at(j).value.w } else { w }
    let total = range(first, last + 1).map(width).sum(default: 0pt) + between * (last - first)
    let before = range(first, i).map(j => width(j) + between).sum(default: 0pt)
    let (l, r) = column-edges(me.x, me.page)
    let gap = len(opt("margingap", "4pt"))
    let x = if placement == "left_margin" { l - gap - total + before } else { r + gap + before }
    place(bottom + left, dx: x - me.x, box(text(bottom-edge: "baseline", body)))
  })
}

#let VERSE-MARGIN = opt("verseplacement", "inline") in ("left_margin", "right_margin")

// Pieces: (c, t, s) — content, its plain text, and whether it sticks to the
// next piece across a space — or "SP" for a breakable space.
#let pieces(children, wrap: x => x) = {
  let out = ()
  for c in children {
    if type(c) == str {
      let parts = c.split(regex("[ \t\n\r]+"))
      for (i, p) in parts.enumerate() {
        if i > 0 { out.push("SP") }
        if p != "" { out.push((c: wrap(p), t: p, s: false)) }
      }
      continue
    }
    let t = c.tag
    let a = c.attrs
    if t == "char" { out += pieces(c.children, wrap: x => wrap(chars(st("character." + a.at("style", default: "")), x))) }
    else if t == "verse" {
      if VERSE-MARGIN {
        // In the margin, not raised, and the space after it is the
        // number's: a line the verse opens starts flush.
        let n = a.at("n", default: "")
        let start = a.at("start", default: n)
        let first = (flag("hidefirstverse") or flag("dropcaps")) and str(start) == "1"
        let num = if flag("versenumbers") and not first {
          let vs = st("verse")
          margin-number(opt("verseplacement", ""), chars(vs, n))
        }
        out.push((c: { verse-mark(a); num }, t: "", s: true, v: true, tight: true))
      } else {
        out.push((c: { verse-mark(a); verse-number(a) }, t: "", s: true, v: true))
      }
    }
    else if t == "note" or t == "xref" { out.push((c: render-inline((c,)), t: "", s: false)) }
    else if t == "break" { out.push("SP"); out.push((c: linebreak(), t: "", s: false)); out.push("SP") }
    else if t in ("chapter", "milestone", "unsupported") { }
    else { out += pieces(c.children, wrap: wrap) }
  }
  out
}

// A verse on a line of its own (`versestarts = next_line`): the line before
// it ends, ragged, and the paragraph goes on — not before a paragraph's
// first verse, which is at a line's start already.
#let VERSE-LINES = opt("versestarts", "continuous") == "next_line"

#let atomize(children) = {
  let atoms = ()
  let cur = none
  let sticky = false
  let verses = 0
  let tight = false
  let bind = false        // a verse number waiting for its word
  for p in pieces(children) {
    if VERSE-LINES and type(p) == dictionary and p.at("v", default: false) {
      if verses > 0 {
        if cur != none { atoms.push(cur); cur = none }
        let indent = len(st("verse").at("first_line_indent", default: "0pt"))
        atoms.push((c: { linebreak(); if indent > 0pt { h(indent) } }, t: "", brk: true))
      }
      verses += 1
    }
    if p == "SP" {
      if cur == none { continue }
      // A verse number keeps its word: a space that does not break, and
      // no no-break-space character in the text either.
      if sticky { cur = (c: if tight { cur.c } else { cur.c + h(0.32em) }, t: cur.t + " "); bind = true; sticky = false; tight = false }
      else { atoms.push(cur); cur = none }
    } else {
      // A verse number and the start of its word in one box: Typst may
      // break after an inline box, which left the number at the end of the
      // line before its verse.
      if cur == none { cur = (c: p.c, t: p.t) }
      else if bind or sticky { cur = (c: box(cur.c + p.c), t: cur.t + p.t) }
      else { cur = (c: cur.c + p.c, t: cur.t + p.t) }
      bind = false
      sticky = p.s
      tight = p.at("tight", default: false)
    }
  }
  if cur != none { atoms.push(cur) }
  atoms
}

#let join(atoms) = {
  if atoms.len() == 0 { return none }
  let out = []
  for (i, a) in atoms.enumerate() {
    // No space either side of a forced line end.
    let prev = if i > 0 { atoms.at(i - 1) } else { none }
    if prev != none and not a.at("brk", default: false) and not prev.at("brk", default: false) and not prev.at("glue", default: false) { out += [ ] }
    out += a.c
  }
  out
}

// One paragraph's text, set as the paragraph is set. An explicit `par`:
// inline content alone in a stack or grid cell is not a paragraph in Typst
// 0.15, and its indents would be ignored.
#let par-body(s, atoms, fi: 0pt, hang: 0pt, justify-last: false, ragged-last: true) = chars(s, par(
  first-line-indent: (amount: fi, all: true), hanging-indent: hang, justify: J(s),
  { join(atoms); if justify-last and J(s) { linebreak(justify: true) } },
))

// How many lines a body sets in at width w. Exact because every line box is
// one em deep (top-edge 0.8em, bottom-edge -0.2em) and leading fills the rest.
#let nlines(body, w) = {
  let h = measure(block(width: w, body)).height
  int(calc.round((h + GAP) / LEAD))
}

// The most atoms of `atoms` that set in at most `n` lines.
#let fit(s, atoms, n, w, fi: 0pt, hang: 0pt) = {
  let (lo, hi) = (0, atoms.len())
  while lo < hi {
    let mid = calc.quo(lo + hi + 1, 2)
    if nlines(par-body(s, atoms.slice(0, mid), fi: fi, hang: hang, justify-last: true), w) <= n { lo = mid } else { hi = mid - 1 }
  }
  lo
}

#let space(s, above: "0pt") = (
  above: len(s.at("space_above", default: above)) + GAP,
  below: len(s.at("space_below", default: "0pt")) + GAP,
)

// The style a paragraph-like element is set in.
#let key-of(c) = {
  let a = c.attrs
  if c.tag == "para" { "paragraph." + a.at("style", default: "p") }
  else if c.tag == "poetry" { "poetry." + a.at("style", default: "q") + a.at("level", default: "1") }
  else { "list." + a.at("style", default: "li") + a.at("level", default: "1") }
}

// A paragraph as data, so the drop cap and the hang can take it apart.
#let item-of(c) = {
  let kind = c.tag
  let s = st(key-of(c))
  let indent = if kind == "poetry" and flag("poetryindent") { len(s.at("indent", default: "0pt")) } else if kind == "item" { len(s.at("indent", default: "0pt")) } else { 0pt }
  // Poetry, as the class sets it: the paragraph's indent and then the
  // style's, on the first line only; a line that wraps starts at the margin.
  // A paragraph's first line is indented by its style, or else by one line
  // of leading — SILE's `document.parindent` default, which the class kept.
  // A list item has none; its whole body stands in instead.
  let (fi, hang) = if kind == "poetry" { (LEAD + indent, 0pt) }
    else if kind == "item" { (0pt, 0pt) }
    else { (len(s.at("first_line_indent", default: ""), d: LEAD), 0pt) }
  // Beside a dropped figure only a style's own indent applies: the figure's
  // hang stands in for the default one, as it did in the class.
  let side-fi = if kind == "poetry" { fi } else if kind == "item" { 0pt } else { len(s.at("first_line_indent", default: "0pt")) }
  (kind: kind, s: s, atoms: atomize(c.children), fi: fi, side-fi: side-fi, hang: hang, inset: if kind == "item" { indent } else { 0pt }, el: c)
}

// ---- quotations: a new line, and the hang --------------------------------
//
// The class's rule (`quote_shape`): each line is indented by what the open
// quotations say at the *start* of that line — the x of the innermost open
// mark (or just after it, `after_quote`), plus `quotegap` per level — so an
// indent changes only on the line after a mark opens or closes. With
// `quotestart = new_line` a quotation that does not open the paragraph
// starts a line of its own, indented `quoteindent` per level, the line
// before it ended ragged.
//
// Typst breaks a paragraph whole and does not say where, so the paragraph is
// set as a run of blocks, each a stretch of lines with one indent: cut at
// the end of a line where the indent changes, the cut found by measuring
// (`fit`), the cut line filled and justified. Where a mark sits mid-line its
// x is read back from the page (`query` on a label at the mark) — Typst lays
// the document out again until such positions settle.

#let OPENERS = ("“": "”", "‘": "’", "«": "»", "‹": "›", "„": "“")
#let QUOTE-START = opt("quotestart", "in_line")
#let HANG = opt("quotehang", "off")
#let QPAR = counter("bc-quote-par")

// The opening marks at the start of a word, before any bracket.
#let openers-of(t) = {
  let out = ()
  for ch in t.clusters() { if ch in OPENERS { out.push(ch) } else if ch in ("(", "[") { } else { break } }
  out
}
// Closers at the end of a word, before trailing punctuation, matching what
// is open (innermost first).
#let closes(t, qs) = {
  let n = 0
  for ch in t.clusters().rev() {
    if ch in (".", ",", ";", ":", "!", "?", ")", "]", "—") and n == 0 { continue }
    if qs.len() > n and qs.at(qs.len() - 1 - n) == ch { n += 1 } else { break }
  }
  n
}
#let has-quote(atoms) = atoms.any(a => openers-of(a.t).len() > 0)

#let hang-para(it) = {
  QPAR.step()
  layout(size => context {
    let W = size.width - it.inset
    let s = it.s
    let qi = len(opt("quoteindent", "12pt"))
    let gap = len(opt("quotegap", "0pt"))
    let pid = QPAR.get().first()
    let lbl(m) = label("bcq-" + str(pid) + "-" + str(m))
    // Each opener atom carries a label at its mark, to be found again.
    let atoms = it.atoms.enumerate().map(((m, a)) => {
      if openers-of(a.t).len() > 0 { a + (c: [#metadata(m)#lbl(m)] + a.c) } else { a }
    })
    // The x of atom m's mark from the column's text edge, once laid out.
    let mark-x(m) = {
      let found = query(lbl(m))
      if found.len() == 0 { return 0pt }
      let pos = found.first().location().position()
      pos.x - column-edges(pos.x, pos.page).first() - it.inset
    }
    let base = it.hang
    let stack = ()          // (closer, indent)
    let blocks = ()
    let (fi, hang) = (it.fi, it.hang)
    let start = 0
    let words = 0
    let i = 0
    // Ends the current block after the line holding atom `e`, applying every
    // opening and closing on that line to the stack. Returns the new start.
    let n = atoms.len()
    while i < n {
      let a = atoms.at(i)
      let ops = openers-of(a.t)
      let cl = closes(a.t, stack.map(x => x.at(0)))
      if ops.len() == 0 and cl == 0 { i += 1; words += 1; continue }
      if ops.len() > 0 and QUOTE-START == "new_line" and words > 0 and i > start {
        // The quotation starts a line: the line before ends where it is.
        blocks.push((atoms: atoms.slice(start, i), fi: fi, hang: hang, last: false))
        start = i
        let depth = stack.len() + ops.len()
        fi = qi * depth
        hang = if HANG == "off" { base } else { hang }
      }
      if HANG == "off" {
        for ch in ops { stack.push((OPENERS.at(ch), 0pt)) }
        for _ in range(cl) { let _ = stack.pop() }
        i += 1; words += 1
        continue
      }
      // The line this atom ends: cut after it, filled.
      let seg = atoms.slice(start)
      let upto = i - start + 1
      let lines = nlines(par-body(s, seg.slice(0, upto), fi: fi, hang: hang), W)
      let k = calc.max(upto, fit(s, seg, lines, W, fi: fi, hang: hang))
      // Every mark on that line, in order.
      for j in range(i, start + k) {
        let b = atoms.at(j)
        let o2 = openers-of(b.t)
        let c2 = closes(b.t, stack.map(x => x.at(0)))
        if o2.len() > 0 {
          let x = if QUOTE-START == "new_line" and j == start and j > 0 and words > 0 { fi } else { mark-x(j) }
          for ch in o2 {
            let w = if HANG == "after_quote" { measure(chars(s, ch)).width } else { 0pt }
            stack.push((OPENERS.at(ch), x + w + gap * (stack.len() + 1)))
          }
        }
        for _ in range(c2) { let _ = stack.pop() }
      }
      let ends = start + k >= n
      blocks.push((atoms: atoms.slice(start, start + k), fi: fi, hang: hang, last: not ends))
      let ind = if stack.len() > 0 { stack.last().at(1) } else { base }
      (fi, hang) = (ind, ind)
      words += k - (i - start)
      start = start + k
      i = start
    }
    if start < n { blocks.push((atoms: atoms.slice(start), fi: fi, hang: hang, last: false)) }
    pad(left: it.inset, {
      set block(spacing: GAP)
      for b in blocks {
        block(stroke: if DEBUG { 0.3pt + blue } else { none },
          par-body(s, b.atoms, fi: b.fi, hang: b.hang, justify-last: b.last, ragged-last: not b.last))
      }
    })
  })
}

#let QUOTE-HANG = HANG != "off" or QUOTE-START == "new_line"

// One paragraph, whole. `lead` is content set before its first word (a
// chapter number running into the text); `fi` overrides the first-line indent.
#let set-item(it, fi: auto, lead: none) = {
  let s = it.s
  // Spacing rather than a block round the paragraph: Typst lays a breakable
  // block out a second time, shorter, once its footnotes are placed, and the
  // lines that called them move on while the notes stay behind.
  // Poetry stands 1pt off what is above it unless its style says otherwise.
  v(space(s, above: if it.kind == "poetry" { "1pt" } else { "0pt" }).above, weak: true)
  {
    set align(style-align(s))
    let it2 = if fi == auto { it } else { it + (fi: fi) }
    // A lead (a chapter number running in) is glued to the first word: its
    // gap is its own, not a space the line may stretch.
    if lead != none { it2.atoms = ((c: lead, t: "", glue: true),) + it2.atoms }
    if QUOTE-HANG and has-quote(it.atoms) {
      hang-para(it2)
    } else if it2.atoms.any(a => a.t.clusters().len() > 14) {
      // A word wider than the column cannot break, and Typst would set it
      // after the words before it, hanging far out: it starts a line of its
      // own instead, as the class's line breaker leaves it.
      layout(size => {
        let W = size.width - it.inset
        let atoms = ()
        for a in it2.atoms {
          if a.t.clusters().len() > 14 and measure(chars(s, a.c)).width > W and atoms.len() > 0 {
            atoms.push((c: linebreak(), t: "", brk: true))
          }
          atoms.push(a)
        }
        let b = par-body(s, atoms, fi: it2.fi, hang: it.hang)
        if it.inset > 0pt { pad(left: it.inset, b) } else { b }
      })
    } else {
      let b = par-body(s, it2.atoms, fi: it2.fi, hang: it.hang)
      if it.inset > 0pt { pad(left: it.inset, b) } else { b }
    }
  }
  v(space(s).below, weak: true)
}
