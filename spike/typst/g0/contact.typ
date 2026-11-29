#let files = sys.inputs.files.split(",")
#let cols = int(sys.inputs.at("cols", default: "5"))
#set page(width: auto, height: auto, margin: 4pt)
#grid(columns: cols, gutter: 4pt, ..files.map(f => box(stroke: 0.5pt + gray, image(f, width: 2.4in))))
