// core.typ — what every other module needs: the document, the settings, the
// styles, and the state shared across the run.
//
// Scripture is only ever data here (ADR-002): nothing read from the XML is
// evaluated as markup.

#let DOC = xml(sys.inputs.at("doc", default: "document.xml")).first()
#let O = json(sys.inputs.at("opts", default: "settings.json"))

// ---------------------------------------------------------------- values --
#let opt(k, d) = O.at(k, default: d)
#let flag(k) = opt(k, "false") == "true"
#let len(s, d: 0pt) = {
  if s == none or s == "" { return d }
  if type(s) == length { return s }
  let m = str(s).trim().match(regex("^(-?[0-9.]+)\s*(pt|in|mm|cm|em)?$"))
  if m == none { return d }
  let n = float(m.captures.at(0))
  let u = m.captures.at(1)
  if u == "in" { n * 1in } else if u == "mm" { n * 1mm } else if u == "cm" { n * 1cm } else if u == "em" { n * 1em } else { n * 1pt }
}
#let colour(s, d: black) = {
  if s == none or s == "" { return d }
  let t = str(s).trim()
  if not t.starts-with("#") { return d }
  rgb(t)
}
// A thickness setting: zero, absent or unreadable is no rule.
#let thick(k) = {
  let v = len(opt(k, ""), d: 0pt)
  if v > 0pt { v } else { none }
}

#let SIZE = len(opt("fontsize", "10pt"))
#let LEAD = len(opt("leading", "12pt"))
#let GAP = LEAD - SIZE
#let DEBUG = sys.inputs.at("debug", default: "") == "1"
#let COLS = calc.max(1, int(opt("columns", "1")))
#let LANG = opt("language", "en").split("-").first()
#let RULE-INK = colour(opt("rulecolor", ""), d: black)

// The body face, then faces Windows, macOS and Linux carry for the scripts a
// publisher's font may not: Typst falls back per glyph through the list.
// The crate passes the ones this machine has (`fallback`), so no build
// warns about a face that was never going to be there.
#let FALLBACK = sys.inputs.at("fallback", default: "DejaVu Serif").split(",").filter(f => f != "")
#let FONT = (opt("fontfamily", "DejaVu Serif"),) + FALLBACK

// The optical-size axis of each variable font that has one (`opszaxes`:
// `Family=min:max:default|…`), and how many points of optical size a point of
// type gets (`opticalsize`): 0 keeps the font's default cut, which Typst would
// otherwise replace with the cut for the size printed.
#let OPSZ = {
  let m = (:)
  for entry in opt("opszaxes", "").split("|").filter(e => e.contains("=")) {
    let (family, range) = entry.split("=")
    let v = range.split(":").map(float)
    if v.len() == 3 { m.insert(lower(family.trim()), v) }
  }
  m
}
#let OPSZ-FACTOR = float(opt("opticalsize", "0"))
#let opsz-for(family, size) = {
  let axis = OPSZ.at(lower(family), default: none)
  if axis == none { return none }
  let (lo, hi, def) = axis
  if OPSZ-FACTOR == 0 { def } else { calc.clamp(OPSZ-FACTOR * size.pt(), lo, hi) }
}

// The families with no italic, which are slanted instead (`noitalic`).
#let NOITALIC = opt("noitalic", "").split(",").map(s => lower(s.trim())).filter(s => s != "")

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
#let sv(s, k, d) = s.at(k, default: d)
#let is-true(s, k) = s.at(k, default: "") == "true"

// Character-level properties of a style, applied to a body.
#let chars(s, body) = {
  if s.len() == 0 { return body }
  let args = (:)
  if "font_size" in s { args.size = len(s.font_size) }
  if "weight" in s { args.weight = int(s.weight) }
  let fam = s.at("font_family", default: "")
  if fam != "" { args.font = (fam,) + FONT }
  if "color" in s { args.fill = colour(s.color) }
  if "letter_spacing" in s { args.tracking = len(s.letter_spacing) }
  let italic = is-true(s, "italic")
  let family = lower(if fam != "" { fam } else { opt("fontfamily", "") })
  let slant = italic and family in NOITALIC
  if italic and not slant { args.style = "italic" }
  if s.at("italic", default: "") == "false" { args.style = "normal" }
  // The optical size for this style's family and size.
  if "font_size" in s or fam != "" {
    let v = opsz-for(if fam != "" { fam } else { opt("fontfamily", "") }, args.at("size", default: SIZE))
    if v != none { args.variations = (opsz: v) }
  }
  let b = text(..args, body)
  if is-true(s, "smallcaps") { b = smallcaps(b) }
  if is-true(s, "uppercase") { b = upper(b) }
  // A slanted regular in place of a missing italic, word by word: a skew
  // of the whole run would set it as a block of its own, off the line.
  if slant {
    b = {
      // Leaning from the baseline, as the class's shear does: about the
      // box's foot, then back by the depth below the baseline.
      show regex("[^ ]+"): w => box(move(dx: -0.2em * calc.tan(11deg),
        skew(ax: -11deg, origin: bottom + left, reflow: false, w)))
      b
    }
  }
  b
}

// The alignment a style asks for.
#let style-align(s, d: start) = {
  let a = s.at("align", default: "")
  if a == "center" { center } else if a == "end" or a == "right" { end } else if a == "start" or a == "left" { start } else if a == "justify" { start } else { d }
}

// ------------------------------------------------------------ book state --
#let BOOK = state("bc-book", (code: "", name: "", alt: ""))
#let CHAP = state("bc-chap", 0)
#let FRONT = state("bc-front", false)

// Page markers, which the head and the foot read: where the front matter
// starts, where the body starts, and a page left blank on purpose. Markers
// rather than state, because a page's head is laid out before the content
// that would change the state on that page.
#let mark-front-start = [#metadata("front")<bc-front-start>]
#let mark-body-start = [#metadata("body")<bc-body-start>]

// Whether page `p` is front matter.
#let in-front(p) = {
  let fs = query(<bc-front-start>)
  if fs.len() == 0 { return false }
  let bs = query(<bc-body-start>)
  p >= fs.first().location().page() and (bs.len() == 0 or p < bs.first().location().page())
}

// A break to a new page, with a marker either side of it. A page strictly
// between the two is one the break left blank on purpose: it carries no
// head, no folio and no furniture, as the class's `open-spread` leaves it.
#let break-to(to: none, blank: false) = {
  [#metadata("from")<bc-from>]
  pagebreak(weak: true)
  // Typst folds a break straight after a break into it; something of no
  // size between them keeps the blank page.
  if blank { block(height: 0pt); pagebreak() }
  if to != none { pagebreak(weak: true, to: to) }
  [#metadata("to")<bc-to>]
}
#let is-blank(p) = {
  let froms = query(<bc-from>)
  let tos = query(<bc-to>)
  froms.zip(tos).any(((f, t)) => f.location().page() < p and p < t.location().page())
}

// Open a page on a side; `double` asks for at least one blank page first.
#let open-side(odd, double: false) = break-to(to: if odd { "odd" } else { "even" }, blank: double)

// A verse's place, for the running heads and the PDF's destinations.
#let vmark(code, name, alt, c, v) = [#metadata((b: code, n: name, a: alt, c: c, v: v))<bcv>]

// A chapter number as the settings write it.
#let roman(n) = numbering("I", n)
#let numeral(n) = if opt("chapternumerals", "arabic") == "roman" { roman(n) } else { str(n) }

// Element children only, without the whitespace laid out for humans.
#let elems(c) = c.children.filter(k => type(k) == dictionary)
#let is-ws(s) = type(s) == str and s.trim() == ""
