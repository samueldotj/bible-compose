#let f = sys.inputs.f
#let ps = sys.inputs.p.split(",").map(int)
#set page(width: auto, height: auto, margin: 4pt)
#set text(size: 7pt, font: "Arial")
#grid(columns: ps.len(), gutter: 4pt, ..ps.map(p => stack(spacing: 2pt, [p#p], box(stroke: 0.5pt, image(f, page: p, width: 3.2in)))))
