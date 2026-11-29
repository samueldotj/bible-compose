// BibleCompose — the Typst template.
//
// Reads the contract-v1 XML the emitter writes and the settings as a JSON
// object of strings: `sys.inputs.doc` and `sys.inputs.opts`. Scripture is
// only ever data here (ADR-002): nothing from the XML is evaluated as markup.
//
// The modules, in the order each imports the ones before it:
//   core        the document, the settings, the styles, shared state
//   inline      verse numbers, character styles, callers and notes
//   paragraphs  paragraphs, poetry, list items; atoms; the quotation hang
//   blocks      headings, tables, figures, sidebars
//   chapters    a book's body: chapter openings, numbers, drop caps, title
//   page        geometry, running heads and feet, page furniture
//   front       the front matter and the contents page

#import "core.typ": *
#import "page.typ": page-setup
#import "chapters.typ": render-book
#import "front.typ": render-front

#set document(
  title: if opt("title", "") != "" { opt("title", "") } else { none },
  author: if opt("author", "") != "" { (opt("author", ""),) } else { () },
  description: if opt("subject", "") != "" { opt("subject", "") } else { none },
)
#set text(font: FONT, size: SIZE, lang: LANG, hyphenate: flag("hyphenate"), overhang: false,
          top-edge: 0.8em, bottom-edge: -0.2em)
#let body-opsz = opsz-for(opt("fontfamily", ""), SIZE)
#set text(variations: (opsz: body-opsz)) if body-opsz != none
#set par(leading: GAP, spacing: GAP, justify: flag("justify"),
  first-line-indent: (amount: LEAD, all: true),
  // Emergency stretch, as the class gives every measure: in a narrow column
  // of long unhyphenated words a loose line must cost less than a lone word.
  justification-limits: (spacing: (min: 100% * 2 / 3, max: float(sys.inputs.at("stretch", default: "150")) * 1%),
    // Where words are not broken across lines (Tamil and the other scripts
    // pre-flight turns hyphenation off for), letters may close up a little,
    // never open: a line a few points too long for two long words then fits,
    // where it would leave one of them alone. Never wider — a word alone must
    // stay a word alone to the line breaker. Hyphenated text needs none.
    tracking: (min: if flag("hyphenate") { 0em } else { -0.02em }, max: 0em)),
  // Optimized, ragged text too: Typst's default for unjustified text fills
  // each line in turn and leaves a short line before a long word, where the
  // paragraph taken as a whole could have evened them out.
  linebreaks: sys.inputs.at("linebreaks", default: "optimized"))
// The note area as the class sets it: no rule, the first note a line of the
// text's leading under the text, and each next one closer than the lines of
// a note — the class's 1ex between notes, measured from the ink rather than
// from Typst's line box, comes to two fifths of the note's size.
#let NOTE-SIZE = len(st("note.f").at("font_size", default: ""), d: SIZE)
#set footnote.entry(separator: none, clearance: LEAD, gap: 0.4 * NOTE-SIZE)
// The caller is the numbering function's own box (`caller-box`): Typst's
// marker would set it again as a superscript, smaller and higher.
#show footnote: it => if type(it.numbering) == function { (it.numbering)(1) } else { it }
#show footnote.entry: it => {
  set par(hanging-indent: 0pt, first-line-indent: 0pt)
  it.note.body
}
#set heading(numbering: none)
#show heading: it => it.body

#show: page-setup

#let fronts = DOC.children.filter(c => type(c) == dictionary and c.tag == "front")
#let books = DOC.children.filter(c => type(c) == dictionary and c.tag == "book")
#for f in fronts { render-front(f) }
#for (i, b) in books.enumerate() { render-book(b, first: i == 0) }
