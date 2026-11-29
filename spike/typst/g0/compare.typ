// Side by side: SILE page | Typst page, for a page range.
#let a = sys.inputs.a
#let b = sys.inputs.b
#let from = int(sys.inputs.at("from", default: "1"))
#let to = int(sys.inputs.at("to", default: "4"))
#let w = 2.6in
#set page(width: auto, height: auto, margin: 6pt)
#set text(size: 7pt, font: "Arial")
#grid(columns: 4, gutter: 6pt,
  ..range(from, to + 1).map(p => (
    stack(spacing: 2pt, [SILE p#p], box(stroke: 0.5pt + gray, image(a, page: p, width: w))),
    stack(spacing: 2pt, [Typst p#p], box(stroke: 0.5pt + red, image(b, page: p, width: w))),
  )).flatten())
