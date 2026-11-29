// R2 probe: where do footnotes go under page-level two columns?
#set page(width: 6in, height: 9in, margin: (inside: 0.7in, outside: 0.55in, top: 0.8in, bottom: 0.7in), columns: 2)
#set columns(gutter: 18pt)
#set text(size: 9.5pt, font: "DejaVu Serif")
#set par(justify: true, leading: 0.45em)
#set footnote.entry(separator: line(length: 100%, stroke: 0.4pt), gap: 0.4em)

#let filler(n) = for i in range(n) [
  Word #i of verse text that keeps the line going and needs breaking.
]

#for v in range(1, 60) [
  #super[#v] #filler(calc.rem(v * 7, 5) + 2)
  #if calc.rem(v, 4) == 0 [#footnote[Note on verse #v. #filler(calc.rem(v, 3) * 3 + 1)]]
]
