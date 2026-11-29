// outline.typ — what the PDF knows about its own structure: named
// destinations (SCR-008) and bookmarks.
//
// Typst writes a named destination for a labelled heading and for nothing
// else, so every destination is a heading: hidden, out of the outline, and
// placed, so it takes no room. The label is the name — `JHN`, `JHN.3`,
// `JHN.3.16`: the book code, the chapter, the verse — and a prefix of a
// verse's name is the name of what contains it. A name already given is
// not given again (Typst keeps the first), so no two places share one.

#import "core.typ": *

// `none`, `chapter` (the default) or `verse`.
#let anchors() = opt("anchors", "chapter")

// Unbookmarked, it sits deeper than any bookmark: the outline nests by
// level over every heading, so a destination at level 1 would close the
// book above it and leave its chapters at the top.
#let anchor-heading(name, title: [], level: 6, bookmarked: false) = {
  let h = heading(level: level, outlined: false, bookmarked: bookmarked, numbering: none, title)
  place(hide(if name != "" { [#h#label(name)] } else { h }))
}

// A destination between blocks. A book or a chapter is one by default.
#let destination(name) = if anchors() != "none" and name != "" { anchor-heading(name) }

// A verse's destination, inside its paragraph: boxed, or the heading would
// end the paragraph it stands in. Only when the project asks for verses —
// one per verse is what costs, in build time and in file size.
#let verse-destination(name) = if anchors() == "verse" and name != "" { box(anchor-heading(name)) }

// A bookmark, under the name a reader sees. Given `name`, it is also that
// destination, so the outline entry goes to the named place itself rather
// than to a copy of it; give a name either here or to `destination`, not
// both. With no anchors there is no outline: an entry that points nowhere
// is worse than none.
#let bookmark(title, level, name: "") = if anchors() != "none" {
  anchor-heading(name, title: title, level: level, bookmarked: true)
}
