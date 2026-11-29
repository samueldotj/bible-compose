// front.typ — the front matter, set first and in place: Typst knows the page
// numbers its contents page needs without setting it last, so there is no
// `arrange` step. One column, no head, no folio; each division opens a page;
// padded to an even count so the body still opens on a recto.

#import "core.typ": *
#import "inline.typ": *
#import "paragraphs.typ": *
#import "chapters.typ": render-block
#import "outline.typ": *
#import "page.typ": MT, TEXT-BOTTOM

// The contents: every book, a row of dots, and the page it begins on, each
// line a link to the book.
#let table-of-contents() = context {
  let entries = query(<bc-toc>)
  set par(first-line-indent: 0pt, hanging-indent: 0pt, justify: false, spacing: 2pt + GAP)
  for e in entries {
    let loc = e.location()
    let n = counter(page).at(loc).first()
    let line = [#e.value.name #box(width: 1fr, repeat(gap: 0.15em)[.]) #n]
    // A link to the book's named destination, where it has one, so the
    // entry and a link from anywhere else go to the same place.
    let code = e.value.at("code", default: "")
    let has-dest = code != "" and query(label(code)).len() == 1
    if anchors() != "none" { link(if has-dest { label(code) } else { loc }, line) } else { line }
    parbreak()
  }
}

#let render-front(f) = {
  mark-front-start
  let code = f.attrs.at("code", default: "FRT")
  let first = true
  for d in elems(f).filter(k => k.tag == "division") {
    if not first { pagebreak() }
    first = false
    let id = d.attrs.at("id", default: "")
    // Named `FRT.title`, and bookmarked under the title it was given, so
    // the outline reads "Title Page, Copyright, Genesis…" and never names a
    // page by anything it does not print.
    if id != "" {
      let title = d.attrs.at("title", default: "")
      if title != "" { bookmark(title, 1, name: code + "." + id) } else { destination(code + "." + id) }
    }
    // A title sits in the upper third of its page.
    if id in ("title", "halftitle", "presentation") { v(0.22 * (TEXT-BOTTOM - MT)) }
    // A copyright page is set at the foot of its page, where a reader turning
    // past the title expects the small print — not at the head of an
    // otherwise empty page, where it reads as a page that ran out.
    if id == "copyright" { v(1fr) }
    for k in elems(d) { render-block(k) }
    if id == "toc" { table-of-contents() }
  }
  // Padded to an even number of pages, so the body opens on a recto.
  open-side(true)
  mark-body-start
  counter(page).update(1)
}
