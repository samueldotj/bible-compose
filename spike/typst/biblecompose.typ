// BibleCompose Typst template — G0 spike.
//
// Reads the same contract-v1 XML the SILE class reads, plus the class
// options as a flat JSON object. Scripture is only ever data here: nothing
// from the XML is evaluated as markup.
//
//   typst compile --input doc=document.xml --input opts=options.json biblecompose.typ

#let DOC = xml(sys.inputs.at("doc", default: "document.xml")).first()
#let O = json(sys.inputs.at("opts", default: "options.json"))

// ---------------------------------------------------------------- values --
#let opt(k, d) = O.at(k, default: d)
#let flag(k) = opt(k, "false") == "true"
#let len(s, d: 0pt) = {
  if s == none or s == "" { return d }
  let m = s.trim().match(regex("^(-?[0-9.]+)\s*(pt|in|mm|cm|em)?$"))
  if m == none { return d }
  let n = float(m.captures.at(0))
  let u = m.captures.at(1)
  if u == "in" { n * 1in } else if u == "mm" { n * 1mm } else if u == "cm" { n * 1cm } else if u == "em" { n * 1em } else { n * 1pt }
}
#let colour(s, d: black) = if s == none or s == "" { d } else { rgb(s) }

#let SIZE = len(opt("fontsize", "10pt"))
#let LEAD = len(opt("leading", "12pt"))
#let DEBUG = sys.inputs.at("debug", default: "") == "1"
#let COLS = int(opt("columns", "1"))
#let LANG = opt("language", "en")
#let FONT = (opt("fontfamily", "Libertinus Serif"), "Nirmala UI", "Leelawadee UI", "Myanmar Text", "Khmer UI", "Microsoft YaHei", "Times New Roman", "Ebrima", "Segoe UI Historic", "Libertinus Serif")

// ---------------------------------------------------------------- styles --
#let STYLES = {
  let m = (:)
  for c in DOC.children {
    if type(c) == dictionary and c.tag == "styles" {
      for s in c.children {
        if type(s) == dictionary and s.tag == "style" { m.insert(s.attrs.for, s.attrs) }
      }
    }
  }
  m
}
#let st(key) = STYLES.at(key, default: (:))

// Character-level properties of a style, applied to a body.
#let chars(s, body) = {
  if s.len() == 0 { return body }
  let args = (:)
  if "font_size" in s { args.size = len(s.font_size) }
  if "weight" in s { args.weight = int(s.weight) }
  if s.at("italic", default: "") == "true" { args.style = "italic" }
  if "color" in s { args.fill = colour(s.color) }
  if "font_family" in s { args.font = (s.font_family,) + FONT }
  if "letter_spacing" in s { args.tracking = len(s.letter_spacing) }
  let b = text(..args, body)
  if s.at("smallcaps", default: "") == "true" { b = smallcaps(b) }
  if s.at("uppercase", default: "") == "true" { b = upper(b) }
  b
}

// ------------------------------------------------------------ book state --
#let BOOK = state("book", (code: "", name: "", alt: ""))
#let CHAP = state("chap", 0)

// A verse's place, for the running heads.
#let vmark(code, name, alt, c, v) = [#metadata((b: code, n: name, a: alt, c: c, v: v))<bcv>]

// -------------------------------------------------------------- callers --
#let LETTERS = "abcdefghijklmnopqrstuvwxyz"
#let SYMBOLS = ("*", "†", "‡", "§", "‖", "¶")
#let caller-text(kind, n) = {
  if kind == "numbers" { str(n) }
  else if kind == "letters" {
    let i = n - 1
    let s = LETTERS.at(calc.rem(i, 26))
    let r = calc.quo(i, 26)
    if r == 0 { s } else { s * (r + 1) }
  } else if kind == "symbols" {
    let i = n - 1
    SYMBOLS.at(calc.rem(i, 6)) * (calc.quo(i, 6) + 1)
  } else { "" }
}
#let FN = counter("bc-fn")
#let XR = counter("bc-xr")

// ---------------------------------------------------------------- inline --
#let is-ws(s) = type(s) == str and s.trim() == ""


#let make-note(kind, caller, body, style) = {
  let (ctr, scheme) = if kind == "x" { (XR, opt("crossrefcallers", "letters")) } else { (FN, opt("footnotecallers", "numbers")) }
  let show-it = if kind == "x" { flag("crossrefs") } else { flag("footnotes") }
  if not show-it { return }
  if kind == "x" and opt("crossrefplacement", "note_area") == "inline" {
    return [ \[#chars(st("reference"), body)\]]
  }
  if caller == "+" { ctr.step() }
  context {
    let mark = if caller == "+" { caller-text(scheme, ctr.get().first()) } else if caller == "-" { "" } else { caller }
    footnote(numbering: _ => mark, chars(style, body))
  }
}

#let render-inline(children) = {
  for c in children {
    if type(c) == str { c; continue }
    let t = c.tag
    let a = c.attrs
    if t == "char" {
      chars(st("character." + a.style), render-inline(c.children))
    } else if t == "verse" {
      let n = a.n
      context {
        let b = BOOK.get()
        vmark(b.code, b.name, b.alt, CHAP.get(), int(a.start))
      }
      let hide = n == "1" and (flag("hidefirstverse") or flag("dropcaps"))
      if flag("versenumbers") and not hide {
        let vs = st("verse")
        box(chars(vs, super(typographic: false, baseline: -len(vs.at("raise", default: "0pt")) - 0.35em, size: 1em, n)))
        h(0.13em)
      }
    } else if t == "note" {
      let kind = if a.style == "x" { "x" } else { "f" }
      if a.style == "ef" { continue }
      let body = for k in c.children {
        if type(k) == str { k } else if k.tag == "para" { render-inline(k.children); [ ] } else { render-inline((k,)) }
      }
      make-note(kind, a.at("caller", default: "+"), body, st("note." + a.style))
    } else if t == "xref" {
      make-note("x", a.at("caller", default: "+"), render-inline(c.children), st("reference"))
    } else if t == "initial" {
      render-inline(c.children)
    } else if t == "break" {
      linebreak()
    } else if t == "chapter" {
      // handled by the block that holds it
    } else if t in ("milestone", "unsupported") {
    } else {
      render-inline(c.children)
    }
  }
}

// ------------------------------------------------------------ paragraphs --
//
// Most paragraphs go to Typst whole. Two things need to know where lines
// break — a drop cap (how many words sit beside the cap) and the quotation
// hang (where a quotation's last line ends) — and Typst does not expose its
// line breaks. So those paragraphs are cut into *atoms* (a word with
// everything glued to it: its verse number, note callers, styling) and the
// break is found by measuring: the longest run of atoms that sets in N lines.

#let J(s) = flag("justify") and s.at("align", default: none) == none

#let verse-content(a) = {
  context {
    let b = BOOK.get()
    vmark(b.code, b.name, b.alt, CHAP.get(), int(a.start))
  }
  let n = a.n
  let hide = n == "1" and (flag("hidefirstverse") or flag("dropcaps"))
  if flag("versenumbers") and not hide {
    let vs = st("verse")
    box(chars(vs, super(typographic: false, baseline: -len(vs.at("raise", default: "0pt")) - 0.35em, size: 1em, n)))
  }
}

// Pieces: (c, t, s) — content, its plain text, and whether it sticks to the
// next piece across a space — or "SP" for a breakable space.
#let pieces(children, wrap: x => x) = {
  let out = ()
  for c in children {
    if type(c) == str {
      let parts = c.split(regex("\s+"))
      for (i, p) in parts.enumerate() {
        if i > 0 { out.push("SP") }
        if p != "" { out.push((c: wrap(p), t: p, s: false)) }
      }
      continue
    }
    let t = c.tag
    let a = c.attrs
    if t == "char" { out += pieces(c.children, wrap: x => wrap(chars(st("character." + a.style), x))) }
    else if t == "verse" { out.push((c: verse-content(a), t: "", s: true)) }
    else if t == "note" or t == "xref" { out.push((c: render-inline((c,)), t: "", s: false)) }
    else if t == "break" { out.push("SP"); out.push((c: linebreak(), t: "", s: false)); out.push("SP") }
    else if t in ("chapter", "milestone", "unsupported") { }
    else { out += pieces(c.children, wrap: wrap) }
  }
  out
}

#let atomize(children) = {
  let atoms = ()
  let cur = none
  let sticky = false
  for p in pieces(children) {
    if p == "SP" {
      if cur == none { continue }
      if sticky { cur = (c: cur.c + [~], t: cur.t + " "); sticky = false }
      else { atoms.push(cur); cur = none }
    } else {
      if cur == none { cur = (c: p.c, t: p.t) } else { cur = (c: cur.c + p.c, t: cur.t + p.t) }
      sticky = p.s
    }
  }
  if cur != none { atoms.push(cur) }
  atoms
}

#let join(atoms) = if atoms.len() == 0 { none } else { atoms.map(a => a.c).join([ ]) }

// One paragraph's text, set as the paragraph is set.
// An explicit `par`: inline content alone in a stack or grid cell is not a
// paragraph in Typst 0.15, and its indents would be ignored.
#let par-body(s, atoms, fi: 0pt, hang: 0pt, justify-last: false) = chars(s, par(
  first-line-indent: (amount: fi, all: true), hanging-indent: hang, justify: J(s),
  { join(atoms); if justify-last and J(s) { linebreak(justify: true) } },
))

// How many lines a body sets in at width w. Exact because every line box is
// one em deep (top-edge 0.8em, bottom-edge -0.2em) and leading fills the rest.
#let nlines(body, w) = {
  let h = measure(block(width: w, body)).height
  int(calc.round((h + LEAD - SIZE) / LEAD))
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

#let space(s) = (
  above: len(s.at("space_above", default: "0pt")) + LEAD - SIZE,
  below: len(s.at("space_below", default: "0pt")) + LEAD - SIZE,
)

// A paragraph as data, so the drop cap and the hang can take it apart.
#let item-of(c) = {
  let a = c.attrs
  let kind = c.tag
  let key = if kind == "para" { "paragraph." + a.style } else if kind == "poetry" { "poetry." + a.style + a.level } else { "list." + a.style + a.level }
  let s = st(key)
  let indent = if kind == "poetry" and flag("poetryindent") { len(s.at("indent", default: "0pt")) } else if kind == "item" { len(s.at("indent", default: "0pt")) } else { 0pt }
  let (fi, hang) = if kind == "poetry" { (0pt, indent) } else { (len(s.at("first_line_indent", default: "0pt")), 0pt) }
  (kind: kind, s: s, atoms: atomize(c.children), fi: fi, hang: hang, inset: if kind == "item" { indent } else { 0pt })
}

// ---- quotation hang -------------------------------------------------------

#let OPENERS = ("“": "”", "‘": "’", "«": "»", "‹": "›", "„": "“")
#let opens(t) = {
  let n = 0
  for ch in t.clusters() { if ch in OPENERS { n += 1 } else if ch in ("(", "[") { } else { break } }
  n
}
// Closers at the end of a word, before trailing punctuation, matching what
// is open.
#let closes(t, stack) = {
  let n = 0
  for ch in t.clusters().rev() {
    if ch in (".", ",", ";", ":", "!", "?", ")", "]", "—") and n == 0 { continue }
    if stack.len() > n and stack.at(stack.len() - 1 - n) == ch { n += 1 } else { break }
  }
  n
}
#let has-quote(atoms) = atoms.any(a => opens(a.t) > 0)

// A paragraph with quotations, as blocks: each quotation starts a line
// (quotestart=new_line) indented by its depth, its later lines hang after
// the opening mark, and the line its closing mark falls on is filled from
// what follows before the indent goes back.
#let hang-para(it) = layout(size => {
  let W = size.width - it.inset
  let s = it.s
  let qi = len(opt("quoteindent", "12pt"))
  let gap = len(opt("quotegap", "0pt"))
  let after = opt("quotehang", "off") == "after_quote"
  let blocks = ()
  let qs = ()
  let hangs = (it.hang,)
  let seg = ()
  let (fi, hang) = (it.fi, it.hang)
  let i = 0
  let atoms = it.atoms
  while i < atoms.len() {
    let a = atoms.at(i)
    let o = opens(a.t)
    if o > 0 {
      if seg.len() > 0 { blocks.push(par-body(s, seg, fi: fi, hang: hang)) }
      let mark = a.t.clusters().filter(ch => ch in OPENERS).join()
      for ch in mark.clusters() { qs.push(OPENERS.at(ch)) }
      let d = qs.len()
      let f = qi * d
      let m = if after { measure(chars(s, mark)).width } else { 0pt }
      fi = f
      hang = f + m + gap * d
      hangs.push(hang)
      seg = ()
    }
    seg.push(a)
    let c = closes(a.t, qs)
    if c > 0 {
      for _ in range(c) { let _ = qs.pop(); let _ = hangs.pop() }
      // Fill the closing line from what follows, up to the next quotation.
      let rest = ()
      let j = i + 1
      while j < atoms.len() and opens(atoms.at(j).t) == 0 { rest.push(atoms.at(j)); j += 1 }
      let n = nlines(par-body(s, seg, fi: fi, hang: hang), W)
      let (lo, hi) = (0, rest.len())
      while lo < hi {
        let mid = calc.quo(lo + hi + 1, 2)
        if nlines(par-body(s, seg + rest.slice(0, mid), fi: fi, hang: hang, justify-last: true), W) <= n { lo = mid } else { hi = mid - 1 }
      }
      let take = seg + rest.slice(0, lo)
      let ends = i + 1 + lo >= atoms.len()
      blocks.push(par-body(s, take, fi: fi, hang: hang, justify-last: not ends))
      i = i + 1 + lo
      seg = ()
      let h = hangs.last()
      (fi, hang) = (h, h)
      continue
    }
    i += 1
  }
  if seg.len() > 0 { blocks.push(par-body(s, seg, fi: fi, hang: hang)) }
  pad(left: it.inset, { set block(spacing: LEAD - SIZE); for b in blocks { block(stroke: if DEBUG { 0.3pt + blue } else { none }, b) } })
})

#let QUOTE-HANG = opt("quotehang", "off") != "off" and opt("quotestart", "in_line") == "new_line"

// One paragraph, whole.
#let set-item(it, fi: auto) = {
  let s = it.s
  let al = s.at("align", default: none)
  block(..space(s), width: 100%, {
    set align(if al == "center" { center } else if al == "end" { end } else { start })
    let it2 = if fi == auto { it } else { it + (fi: fi) }
    if QUOTE-HANG and has-quote(it.atoms) {
      hang-para(it2)
    } else {
      pad(left: it.inset, par-body(s, it.atoms, fi: it2.fi, hang: it.hang))
    }
  })
}

// ---- chapter numbers and drop caps ---------------------------------------

#let numeral(n) = if opt("chapternumerals", "arabic") == "roman" { numbering("I", n) } else { str(n) }

// The cap, N lines deep: its top on the first line's cap height, its foot on
// the Nth line's baseline.
#let cap-box(cap, lines) = {
  let cs = st("chapter") + st("initial")
  let cap-h = (lines - 1) * LEAD + 0.7 * SIZE
  box(height: cap-h, {
    set text(top-edge: "cap-height", bottom-edge: "baseline")
    text(size: cap-h / 0.7, weight: int(cs.at("weight", default: "700")), fill: colour(cs.at("color", default: "")), cap)
  })
}

// A drop cap beside the opening of `items`: the first paragraph and, when
// that is shorter than the cap, the ones after it (the class's carried hang).
#let drop-group(cap, items, lines) = layout(size => {
  let capbox = cap-box(cap, lines)
  let cw = measure(capbox).width + 4pt
  let w = size.width - cw
  let beside = ()
  let after = ()
  let used = 0
  let i = 0
  while i < items.len() {
    let it = items.at(i)
    if used >= lines { after.push(set-item(it)); i += 1; continue }
    let fi = if i == 0 { 0pt } else { it.fi }
    let n = nlines(par-body(it.s, it.atoms, fi: fi, hang: it.hang), w - it.inset)
    if used + n <= lines {
      beside.push(pad(left: it.inset, par-body(it.s, it.atoms, fi: fi, hang: it.hang)))
      used += n
    } else {
      let k = fit(it.s, it.atoms, lines - used, w - it.inset, fi: fi, hang: it.hang)
      beside.push(pad(left: it.inset, par-body(it.s, it.atoms.slice(0, k), fi: fi, hang: it.hang, justify-last: true)))
      after.push(block(above: LEAD - SIZE, below: space(it.s).below, pad(left: it.inset, par-body(it.s, it.atoms.slice(k), fi: 0pt, hang: it.hang))))
      used = lines
    }
    i += 1
  }
  block(above: space(items.first().s).above, below: LEAD - SIZE, grid(columns: (cw, w), pad(top: 0.1 * SIZE, capbox), stack(spacing: LEAD - SIZE, ..beside)))
  for b in after { b }
})

#let chapter-label(children) = block(sticky: true, above: LEAD, below: LEAD - SIZE + 2pt, width: 100%,
  align(center, text(size: SIZE * 1.1, weight: 600, render-inline(children))))

#let render-heading(c) = {
  let a = c.attrs
  let s = st("heading." + a.style + a.at("level", default: "1"))
  block(sticky: true, above: len(s.at("space_above", default: "6pt")) + 2pt, below: len(s.at("space_below", default: "2pt")) + 2pt, width: 100%, {
    set align(if s.at("align", default: "center") == "start" { start } else { center })
    set par(justify: false)
    chars(s, render-inline(c.children))
  })
}

#let render-table(c) = {
  let rows = c.children.filter(r => type(r) == dictionary and r.tag == "row")
  let n = calc.max(..rows.map(r => r.children.filter(x => type(x) == dictionary).len()))
  table(columns: n, stroke: none, inset: 2pt,
    ..rows.map(r => r.children.filter(x => type(x) == dictionary).map(x => {
      let cell = render-inline(x.children)
      if r.attrs.at("header", default: "false") == "true" { strong(cell) } else { cell }
    })).flatten())
}

#let render-block(c) = {
  if type(c) == str { return }
  let t = c.tag
  if t in ("para", "poetry", "item") { set-item(item-of(c)) }
  else if t == "heading" { render-heading(c) }
  else if t == "table" { render-table(c) }
  else if t == "break" { v(4pt) }
  else if t == "figure" { if sys.inputs.at("figures", default: "1") == "1" { block(image(c.attrs.src, width: 100%)) } }
  else if t == "sidebar" { block(fill: luma(240), inset: 6pt, width: 100%, for k in c.children { render-block(k) }) }
  else if t == "note" or t == "xref" { render-inline((c,)) }
  else { render-inline((c,)) }
}

// --------------------------------------------------------- running heads --
#let range-text(f, l) = {
  if f == none { return "" }
  let a = str(f.c) + ":" + str(f.v)
  if l == none or (f.c == l.c and f.v == l.v) { return a }
  if f.c == l.c { a + "–" + str(l.v) } else { a + "–" + str(l.c) + ":" + str(l.v) }
}

#let FRONT = state("front", false)

#let fill-template(tpl, f, l) = {
  if tpl == "" { return none }
  let b = if f != none { f } else { l }
  let fields = (
    "Page": context counter(page).display(),
    "Book": if b != none { b.n } else { "" },
    "AltBook": if b != none { b.a } else { "" },
    "Title": opt("title", ""),
    "Range": range-text(f, l),
    "FirstReference": if f != none { str(f.c) + ":" + str(f.v) } else { "" },
    "LastReference": if l != none { str(l.c) + ":" + str(l.v) } else { "" },
    "FirstChapter": if f != none { str(f.c) } else { "" },
    "FirstVerse": if f != none { str(f.v) } else { "" },
    "LastChapter": if l != none { str(l.c) } else { "" },
    "LastVerse": if l != none { str(l.v) } else { "" },
  )
  let res = []
  let i = 0
  for m in tpl.matches(regex("\{([A-Za-z]+)\}")) {
    res += tpl.slice(i, m.start)
    res += box(fields.at(m.captures.first(), default: m.text))
    i = m.end
  }
  res + tpl.slice(i)
}

// The verses on this page: the first and last <bcv> between this page's
// head and its foot. A page with none carries the last verse before it.
#let page-refs() = {
  let here-loc = here()
  let p = here-loc.page()
  let after = query(selector(<bcv>).after(here-loc))
  let on = ()
  for m in after {
    if m.location().page() != p { break }
    on.push(m.value)
  }
  if on.len() == 0 {
    let before = query(selector(<bcv>).before(here-loc))
    if before.len() > 0 { let v = before.last().value; return (v, v) }
    return (none, none)
  }
  (on.first(), on.last())
}

#let head-row(side, which) = context {
  if FRONT.get() { return }
  let (f, l) = page-refs()
  let pre = side + which
  let cell(pos) = {
    let tpl = opt(pre + pos, "")
    fill-template(tpl, f, l)
  }
  let hs = st(if which == "header" { "head" } else { "folio" })
  set text(size: len(hs.at("font_size", default: "8pt")))
  chars(hs, grid(columns: (1fr, auto, 1fr), align(start, cell("left")), align(center, cell("center")), align(end, cell("right"))))
}

// ------------------------------------------------------------------ page --
#let paper = opt("papersize", "6in x 9in").split("x").map(s => len(s.trim()))

#set document(title: opt("title", ""))
#set page(
  width: paper.at(0), height: paper.at(1),
  margin: (
    inside: len(opt("margininner", "0.75in")), outside: len(opt("marginouter", "0.6in")),
    top: len(opt("margintop", "0.75in")), bottom: len(opt("marginbottom", "0.75in")),
  ),
  header: context {
    let side = if calc.odd(here().page()) { "recto" } else { "verso" }
    head-row(side, "header")
  },
  header-ascent: 40%,
  footer: context {
    let side = if calc.odd(here().page()) { "recto" } else { "verso" }
    head-row(side, "footer")
  },
)
#set text(font: FONT, size: SIZE, lang: LANG, hyphenate: flag("hyphenate"),
          top-edge: 0.8em, bottom-edge: -0.2em)
#set par(leading: LEAD - SIZE, spacing: LEAD - SIZE, justify: flag("justify"),
  // Emergency stretch, as the class gives Tamil: in a narrow measure of long
  // unhyphenated words a loose line must cost less than a lone word.
  justification-limits: (spacing: (min: 100% * 2 / 3, max: float(sys.inputs.at("stretch", default: "150")) * 1%)),
  linebreaks: sys.inputs.at("linebreaks", default: auto))
#set footnote.entry(separator: line(length: 30%, stroke: 0.4pt), gap: 0.2em, clearance: 0.6em)
#show footnote.entry: set par(hanging-indent: 0pt)

// ----------------------------------------------------------------- books --
// A book's blocks in order, with the chapter openings: a chapter number
// waits for the first paragraph after it (and its label), which it drops
// into or opens.
#let is-par(k) = type(k) == dictionary and k.tag in ("para", "poetry", "item")
#let chapter-of(k) = if is-par(k) { k.children.find(x => type(x) == dictionary and x.tag == "chapter") } else { none }
#let initial-of(k) = if is-par(k) { k.children.find(x => type(x) == dictionary and x.tag == "initial") } else { none }

#let book-body(body) = {
  let lines = int(opt("dropcaplines", "2"))
  let drops = flag("dropcaps") and flag("chapternumbers")
  let of = opt("dropcapof", "first_letter")
  let pending = none
  let i = 0
  while i < body.len() {
    let k = body.at(i)
    let ch = chapter-of(k)
    if ch != none {
      let n = int(ch.attrs.n)
      CHAP.update(n)
      if opt("restartnotes", "per_chapter") == "per_chapter" { FN.update(0); XR.update(0) }
      pending = n
    }
    if is-par(k) and k.attrs.at("style", default: "") == "cl" {
      chapter-label(k.children)
      i += 1
      continue
    }
    if pending != none and is-par(k) and drops {
      // The paragraph and those after it, for a cap that outlasts the first.
      let items = (item-of(k),)
      let j = i + 1
      while j < body.len() and items.len() < lines and is-par(body.at(j)) and chapter-of(body.at(j)) == none {
        items.push(item-of(body.at(j)))
        j += 1
      }
      let cap = if of == "chapter_number" { numeral(pending) } else {
        let ini = initial-of(k)
        if ini == none { numeral(pending) } else { ini.children.join() }
      }
      if of != "chapter_number" and initial-of(k) != none {
        // The initial is the cap: take it out of the first word.
        let kids = k.children.filter(x => not (type(x) == dictionary and x.tag == "initial"))
        items.at(0) = item-of((tag: k.tag, attrs: k.attrs, children: kids))
      }
      drop-group(cap, items, lines)
      pending = none
      i = j
      continue
    }
    if pending != none and is-par(k) and flag("chapternumbers") {
      let it = item-of(k)
      let num = (c: box(chars(st("chapter"), text(size: SIZE * 2, weight: 700, numeral(pending)))), t: "")
      it.atoms = (num,) + it.atoms
      set-item(it, fi: 0pt)
      pending = none
      i += 1
      continue
    }
    render-block(k)
    i += 1
  }
}

#let render-book(b) = {
  let a = b.attrs
  BOOK.update((code: a.code, name: a.name, alt: a.at("altname", default: a.name)))
  CHAP.update(0)
  FN.update(0)
  XR.update(0)
  let starts = opt("bookstarts", "next_page")
  if starts in ("right_page", "blank_right_page") { pagebreak(weak: true, to: "odd") }
  else if starts in ("left_page", "blank_left_page") { pagebreak(weak: true, to: "even") }
  else if starts != "continuous" { pagebreak(weak: true) }
  let title = block(width: 100%, below: 10pt, {
    set align(center)
    chars(st("book"), text(size: SIZE * 1.8, a.at("tocname", default: a.name)))
  })
  let body = b.children.filter(k => not is-ws(k))
  [#title #label(a.code)]
  let content = book-body(body)
  if COLS > 1 {
    columns(COLS, gutter: len(opt("gutter", "14pt")), content)
  } else {
    content
  }
}

#let render-front(f) = {
  FRONT.update(true)
  for d in f.children.filter(k => type(k) == dictionary and k.tag == "division") {
    pagebreak(weak: true)
    if d.attrs.id in ("title", "halftitle", "presentation") { v(22%) }
    if d.attrs.id == "toc" {
      heading(level: 1, outlined: false, d.attrs.at("title", default: "Contents"))
      context {
        for b in DOC.children.filter(k => type(k) == dictionary and k.tag == "book") {
          let loc = locate(label(b.attrs.code))
          link(loc, [#b.attrs.at("tocname", default: b.attrs.name) #box(width: 1fr, repeat[.]) #counter(page).at(loc).first()])
          linebreak()
        }
      }
    }
    for k in d.children { render-block(k) }
  }
  pagebreak(weak: true)
  FRONT.update(false)
}

// The front matter first: Typst knows the page numbers its contents page
// needs without setting it last (the SILE class's reason for `arrange`).
#for c in DOC.children.filter(c => type(c) == dictionary and c.tag == "front") { render-front(c) }
#for c in DOC.children.filter(c => type(c) == dictionary and c.tag == "book") { render-book(c) }
