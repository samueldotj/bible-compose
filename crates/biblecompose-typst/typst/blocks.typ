// blocks.typ — everything set as a block that is not a paragraph of
// Scripture: headings, tables, figures, sidebars.

#import "core.typ": *
#import "inline.typ": *
#import "paragraphs.typ": *

// A heading: never indented, kept with what follows it (SCR-011), aligned
// as its style says. With `sectionranges`, a section heading is followed by
// the verses it covers in `heading.r1`.
#let render-heading(c, strip-chapter: true, lead: none) = {
  let a = c.attrs
  let kind = a.at("style", default: "s")
  let selector = "heading." + kind + a.at("level", default: "1")
  let s = st(selector)
  let kids = if strip-chapter { c.children.filter(k => not (type(k) == dictionary and k.tag == "chapter")) } else { c.children }
  if kids.all(k => is-ws(k)) { return }
  block(sticky: true, above: len(s.at("space_above", default: "0pt")) + GAP, below: len(s.at("space_below", default: "0pt")) + GAP, width: 100%, {
    set align(style-align(s))
    set par(justify: false, first-line-indent: 0pt, hanging-indent: 0pt)
    lead
    chars(s, render-inline(kids))
  })
  let span = a.at("span", default: "")
  if span != "" and flag("sectionranges") and kind == "s" {
    let r = st("heading.r1")
    block(sticky: true, above: len(r.at("space_above", default: "0pt")) + GAP, below: len(r.at("space_below", default: "0pt")) + GAP, width: 100%, {
      set align(style-align(r))
      set par(justify: false, first-line-indent: 0pt)
      chars(r, span)
    })
  }
}

// A table (SCR-009): its cells as the class measures them — natural width,
// never wrapped, each column as wide as its widest cell, and a spanning
// cell widening only the last column it covers, which is what auto columns
// do. A header row is set heavier. The class's spacing: 9pt between
// columns, 2pt more than the leading between rows, 5pt above and below.
#let TABLE-GUTTER = 9pt
#let TABLE-LEADING = 2pt
#let TABLE-AROUND = 5pt

#let render-table(c) = {
  let rows = elems(c).filter(r => r.tag == "row")
  if rows.len() == 0 { return }
  let span-of(x) = calc.max(1, int(x.attrs.at("span", default: "1")))
  let width-of(r) = elems(r).map(span-of).sum(default: 0)
  let n = calc.max(1, ..rows.map(width-of))
  let s = st("cell")
  let cells = ()
  for r in rows {
    let header = r.attrs.at("header", default: "false") == "true"
    for x in elems(r) {
      let al = x.attrs.at("align", default: "start")
      let body = chars(s, render-inline(x.children))
      if header { body = text(weight: 600, body) }
      cells.push(table.cell(colspan: span-of(x),
        align: if al == "end" or al == "right" { end } else if al == "center" { center } else { start }, body))
    }
    // A short row still fills its columns, so the next row starts a row.
    for _ in range(n - width-of(r)) { cells.push([]) }
  }
  block(above: GAP + TABLE-AROUND, below: GAP + TABLE-AROUND, {
    set par(justify: false, first-line-indent: 0pt, hanging-indent: 0pt)
    table(columns: n, stroke: none, inset: 0pt, column-gutter: TABLE-GUTTER,
      row-gutter: GAP + TABLE-LEADING, ..cells)
  })
}

// A figure from the project, at the column's width, with its caption.
#let render-figure(c) = {
  if sys.inputs.at("figures", default: "1") != "1" { return }
  let a = c.attrs
  let src = a.at("src", default: "")
  if src == "" { return }
  let path = if src.starts-with("/") { src } else { "/" + src }
  block(above: GAP, below: GAP, width: 100%, {
    set align(center)
    image(path, width: if a.at("size", default: "col") == "span" { 100% } else { 100% })
    let cap = c.children.filter(k => not is-ws(k))
    if cap.len() > 0 { block(above: 3pt, chars(st("caption"), render-inline(c.children))) }
  })
}

// A sidebar: a block of its own, set in its own style.
#let render-sidebar(c, render-block) = {
  if not flag("sidebars") { return }
  // As the class sets a sidebar (`\esb`): a panel on its own ground, the
  // category and the headings in a column at the left a little over a
  // quarter of its width, the body beside them on a looser leading.
  let s = st("sidebar")
  let pad = len(s.at("indent", default: ""), d: 9pt)
  let gap = len(s.at("gap_after", default: ""), d: 12pt)
  let heads = elems(c).filter(k => k.tag == "heading")
  let body = elems(c).filter(k => k.tag != "heading")
  let category = c.attrs.at("category", default: "")
  let bg = s.at("background", default: "")
  block(above: len(s.at("space_above", default: ""), d: 12pt), below: len(s.at("space_below", default: ""), d: 12pt),
    width: 100%, inset: pad, fill: if bg != "" { colour(bg) } else { none }, breakable: false,
    chars(s, layout(size => {
      let side = size.width * 0.27
      set par(first-line-indent: 0pt, hanging-indent: 0pt)
      grid(columns: (side, size.width - side - gap), column-gutter: gap,
        {
          set par(justify: false)
          if category != "" { block(below: 2pt, chars(st("sidebar_category"), category)) }
          for (i, h) in heads.enumerate() {
            let hs = st(if i == 0 { "sidebar_title" } else { "sidebar_subtitle" })
            block(above: len(hs.at("space_above", default: "0pt")) + 2pt, below: 2pt,
              chars(hs, render-inline(h.children)))
          }
        },
        {
          set par(leading: 0.5em)
          for k in body { render-block(k) }
        })
    })))
}

