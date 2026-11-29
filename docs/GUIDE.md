# BibleCompose

Turn a folder of USFM into a printable PDF.

This guide assumes nothing except that you have some Scripture in USFM and want
a book out of it. If you get to the end and have a PDF, it has done its job.

Related: [RELEASING](RELEASING.md) · [ROADMAP](ROADMAP.md)

---

## 1. Start with a folder

A BibleCompose project **is a folder**. There is no database, no import step
and no project file you have to create — a folder with `GEN.usfm` and
`JHN.usfm` in it is already a project, and copying it to another machine
copies everything.

```
My Bible/
  GEN.usfm
  JHN.usfm
```

Sub-folders are searched too, so a folder organised by testament or by
translator works as it is.

**Books are identified by their `\id` marker, not by their filename.** A file
called `genesis-draft-3.usfm` beginning `\id GEN` is Genesis. If two files
claim the same book, the build stops and names both — that is the one thing a
compositor must not guess about.

## 2. Open it

Press **Open a project…** and choose the folder. The window fills in with the
books it found, in canonical order rather than filesystem order.

If anything is wrong with the Scripture, the **Problems** button says how many
and opening it says what. A red count means the build is blocked; a grey one
means there are warnings, which are worth reading and do not stop anything.

## 3. Press Generate PDF

That is the whole of the minimum. Everything unset uses a built-in default that
produces a conventional Bible page: 6×9 inches, two columns, footnotes at the
foot, a running head with the book and the verse range.

The PDF lands in `output/` inside the project, named after the publication.
Click the path on the bar to open it in your usual PDF reader.

---

## Making it look like your edition

### Start from a template

The **Template** section offers ten to start from:

| | |
|---|---|
| **Standard two-column** | The conventional Bible page; the chapter number dropped two lines in deep red, centred italic headings, the page's first and last reference in the head |
| **Single column** | The same page in one column, with slightly larger type |
| **Reader's edition** | One narrow column set like a book of verse, ragged right, the verse numbers in the margin and no apparatus; each chapter opens with a spaced "PSALM" or "CHAPTER" over a large italic number, an ornament and a dropped initial |
| **Large print** | 14pt in one column, ragged right |
| **Reference** | Two dense columns of Libre Caslon on a 5.5×8.5in page; the words of Christ in red, bold verse numbers on the line, a large chapter figure dropped two lines; the head gives the page's first and last reference; every verse is a PDF destination |
| **Study Bible** | One column of Literata on 7×10in with introductions, outlines, headings, footnotes and cross-references all on; large bold headings, the parallel passages at the right, green chapter and verse numbers, sans labels and notes |
| **Pocket Bible** | 4.25×6.75in, small type in one column, cross-references left out |
| **Journaling Bible** | One column beside a two-inch outer margin ruled for notes; spaced sans labels — the head, "CHAPTER 12", the headings — over a dropped amber initial |
| **Modern** | One column set ragged right on 7×10in with side-heads — the headings in a column at the text's left — a large tight sans title, and the chapter and verse numbers in blue |
| **Illuminated** | A gift edition in a double red frame: "CHAPTER II" in spaced capitals over a gold-and-red ornament, the first letter in cream on a block of red, headings and numbers in red |

Choosing one **writes its settings into your project**, and — for the
templates that have a look of their own — **its styles into `styles.toml`**,
where you can then change them one at a time. A style you had already set
that the template does not mention is kept.

Each template sets its text in the typeface its design was drawn in, and
BibleCompose ships every one of them, so a template looks the same on any
machine:

| Template | Typefaces |
|---|---|
| Standard two-column | EB Garamond |
| Reader's edition | Cormorant Garamond |
| Modern | Source Serif 4, with Inter for headings and numbers |
| Journaling Bible | Crimson Pro, with Josefin Sans |
| Illuminated | EB Garamond, with Cinzel |
| Study Bible | Literata, with IBM Plex Sans |
| Reference | Libre Caslon Text, with Libre Franklin |

They cover Latin, and most cover Greek and Cyrillic too. For any other
script, choose your own font after applying the template. Text in a script
the font cannot draw blocks the build (FONT-002): Psalm 119's Hebrew letter
headings in an English Bible are an example.

A template is a starting point, not a mode: after you apply
one there is no preset any more, only settings — which is why nothing in the
window claims you are "in" large print.

### Change one thing at a time

The window is three panes around a page. A rail of sections runs down the
left; the centre shows a spread of two pages set to your trim, margins and
columns, with everything the settings switch on and off; the right-hand pane
holds the settings of the open section. Click anything on the page — a
heading, a verse number, a margin, a slot of the running head — and its
setting opens. Point at a setting and the thing it governs lights up on the
page. The spread is an illustration and not the typesetter's output: it is
exact about what is on the page and its shape, and makes no claim about
where a line breaks.

**Find a setting** in the top bar (or Ctrl K) goes to any section, setting,
style or template by name. The status line along the bottom of the window
says what the control under the pointer does. The theme button cycles light,
dark and the system's choice, and the window zooms with Ctrl and `+`, `−` or
`0`, or Ctrl and the mouse wheel. Both are remembered on this machine.

Every section is settings, and every setting writes to `biblecompose.toml` in
your folder as you change it. There is no Save. Anything you set shows where
in your file it came from, and a **Reset** beside it puts the built-in value
back.

| Section | |
|---|---|
| **Books** | Which books, and in what order; the front matter |
| **Template** | Ten kinds of book to start from |
| **Contents** | What appears — introductions, headings, chapter and verse numbers — and where books, chapters and verses start |
| **Paragraph** | How a paragraph is set: justification, poetry indents, quotations, drop caps |
| **Notes** | Footnotes and cross-references: whether, their marks, where they go |
| **Trim & margins** | Trim size, columns, margins and the head and foot gaps, drawn as guides on the spread, in inches, millimetres or points |
| **Headers & footers** | The six slots on each side of the spread, on the page itself — see below |
| **Rules & frame** | Rules under the head, over the foot and down the gutter; a frame round the page; ruled note lines in the outer margin |
| **Figures** | What a figure with no file does to the build |
| **Styles** | Typography, and every marker's appearance, with the chosen element outlined on the page |
| **PDF metadata** | The publication's name and language, publisher, subject, the file's name, how far its bookmarks reach |
| **Build** | Every problem and the section that fixes it; the build's progress and its two options |

### Heads and feet

The **Headers & footers** section shows the spread: the left-hand page beside the
right-hand one, each with three slots across the head and three across the
foot. Every slot is a small template — text with fields in braces — so
`{Book} {Range}` reads “1 John 1:1–2:6”, and `{Book}:{FirstChapter}-{FirstVerse}`
reads “1 John:1-1”. Each slot's dropdown offers the fields one at a time;
**Custom…** opens a box for anything else, with a **?** beside it that lists the
fields.

| Field | What it reads | For example |
|---|---|---|
| `{Book}` | The book's running-head name, from USFM's `\h` | 1 John |
| `{AltBook}` | The fuller form of the name: `\toc1`, or the title | The First Epistle of John |
| `{Page}` | The page number | 413 |
| `{Title}` | The publication's name, from `project.name` | King James Version |
| `{Range}` | The span of Scripture on the page, first to last; a page inside one verse gives that verse alone | 1:1–2:6 |
| `{FirstReference}` | Chapter and verse where the page starts | 1:1 |
| `{LastReference}` | Chapter and verse where the page ends | 2:6 |
| `{FirstChapter}` | The chapter the page starts in | 1 |
| `{FirstVerse}` | The verse the page starts in | 1 |
| `{LastChapter}` | The chapter the page ends in | 2 |
| `{LastVerse}` | The verse the page ends in | 6 |

Names read without regard to case or underscores, so `{first_chapter}` is
`{FirstChapter}`. Write `{{` or `}}` for a brace of your own. A `◆` in a slot
is drawn as a small diamond in `ornament_rule_color`, whatever face the head
is set in, and a `▬` as a short thick bar in the same ink. A slot whose
fields all have nothing on a page — the reference range on a page with no
verse — prints nothing there rather than a stray dash; a field with nothing
among fields with something is simply left out. In the file these are
`[headers.left_page]` and `[headers.right_page]`, each with `header_left`,
`header_center`, `header_right`, `footer_left`, `footer_center` and
`footer_right`; an empty slot is `""`.

### Quotations that wrap

Under **Quotations** in Paragraph, **A quotation begins** either in
the line, where the text reaches it, or on a line of its own: the line before
it ends there, and the quotation starts the next line indented by **Its
line's indent**, twice that for a quotation inside one. Only a quotation
that begins a word moves; one opening inside a word stays put. In the file,
`quotes.start` (`in_line`, `new_line`) and `quotes.line_indent`.

**Lines after a quotation begins**
can line up with the opening quotation mark, or with the word after it, so a
quotation that begins mid-line and runs on stands as a block in its
paragraph; a quotation inside one stands further in, and the text returns
to the margin when the quotation closes. **Extra indent per quotation** adds
to that alignment once per level. Off unless asked for. In the file:
`quotes.hang` (`off`, `at_quote`, `after_quote`) and `quotes.indent_gap`.
Set in the PDF, not on the example page.

### Numbers in the margin

In Contents, **Chapter numbers** and **Verse numbers** are each one
dropdown: don't show, show in the text as most Bibles do, or in the left or
right margin of the column, level with the line the chapter or verse begins
on, so the text runs clear of them. Several verses beginning on one line
share the margin, in order. **Gap to the margin numbers**, on the Styles
section under Chapter and verse, is the space between a number and the column. In the file: `numbering.chapter_number_placement`,
`numbering.verse_number_placement` (`in_text`, `left_margin`, `right_margin`)
and `numbering.margin_gap`. In the margin a chapter number is set plainly in
its style — no line of its own, no drop cap, no border.

### Where things start

The **Start** group in Contents decides where a book, a chapter and
a verse begin. A book: on the run (`continuous`), the next column, the next
page, a left- or right-hand page, or a blank page and then a left, right or
next page — the blank carries no head and no folio. A chapter (every one but
a book's first, whose place the book decides): on the run, the next column,
the next page, or a chosen side. A verse: on the run, or on a line of its own.
Over all of that stands **Verses that must fit**: a book or chapter with
fewer than that many of its opening verses fitting in what is left of the
column moves to the next column — the next page, in one column — whatever its
start says, so a chapter never opens at the foot of a column with nothing
under it. Three unless set; 0 turns it off. It is an estimate from the
verses' length at the body size, not a trial setting, so it errs by a line
now and then. In the file these are `contents.book_starts`,
`contents.chapter_starts`, `contents.verse_starts` and
`contents.start_verses`; in one column, "next column" is the next page.

### Title page, copyright page, table of contents

Every publication opens with front matter: a title page carrying the
publication's name, edition and publisher where **PDF metadata** gives them
and what it contains — *the Old and New Testaments*, *the New Testament* or
*the Old Testament*, from the books you include — a copyright page, a
presentation page with lines for a gift's recipient, giver, occasion and
date, and a table of contents listing every book with the page it begins on. **Books** shows it in a row of its own above the testaments,
marked *built-in*. Its switch turns it off, like any book.

To change the words, press **Add to project**. That writes the same front
matter into the folder as `FRT.usfm` — the one USFM file BibleCompose ever
creates, and only when the project has none — and from then on the file is
yours. The file has more in it than the built-in pages print: a
**printing information** page (edition, typeface, paper, binding, printer,
an ISBN for each binding, the printing line) and a fuller copyright page,
with `[ISBN]`, `[Year]` and the like wherever only you know the answer.
Every line holds one thing, so you take out what does not apply by deleting
lines: no hardcover, delete `\m Hardcover: [ISBN]`; no ISBN at all, delete
the `\is1 ISBN` heading and the lines under it; no presentation page, delete
from its `\periph` line to the next. Every word can be changed — a New
Testament keeps *The New Testament* on its title page, or says something
else.

It is a USFM book like the others, the peripheral book `FRT`, and each
`\periph` in it is a page:

```
\id FRT
\h Front matter
\periph Title Page|id="title"
\mt1 The Holy Bible
\mt2 Berean Standard Bible
\periph Copyright|id="copyright"
\pc Copyright © 2026 The Publisher. All rights reserved.
\pc Scripture quotations may be reproduced …
\periph Table of Contents|id="toc"
\imt1 Contents
```

The division with `id="toc"` is where the generated list goes, under
whatever heading you give it; the list itself uses each book's `\toc1` name,
or its `\h` name when there is none. Rows you type there are not printed —
the build says so, once — because the page numbers come from the typesetting
and a typed list goes wrong the first time a font changes. Leave that
division out and there is no contents page. A preface, or any other
`\periph`, is a page named by its words. Paratext writes this file, so one
from a translation project drops in as it is.

The front matter is bound first whatever the book order says, set in one
column however many the body has, and its pages carry no running head and no
page number; it is padded to an even number of pages so the first book opens
on a right-hand page, numbered 1. Every `\periph` with an `id` is a bookmark
in the PDF under its title. `\mt1`–`\mt4` on a title page are the
`heading.mt1`–`mt4` styles, and `\pc` is `paragraph.pc`.

The contents page costs no second build. The typesetter sets the front
matter after the last book, when the page numbers are known, and
BibleCompose moves its pages to the front of the file.

### The cover

**Cover**, under Output, makes the book's cover as a PDF of its own,
`book_cover.pdf` in the output folder: the back, the spine and the front on
one sheet, the way a printer asks for it. The middle of the window shows the
whole sheet as it will be printed, redrawn as each setting changes — the
same drawing that goes into the PDF, so what you see is what is made.
**Guides** draws the trim, the spine and the hinges over it in magenta;
**Plain** shows the cover alone. The built-in cover is black with
gold lettering and no picture — *HOLY* over a larger *BIBLE*, a double
border, a small ornament above and below.

Its size comes from three things:

* **The page.** Each face of the cover is `page.size`, so a 6×9in book has a
  6×9in front.
* **The paper.** The spine is the page count times the thickness of one page:
  `bible` paper (about 1,250 pages to the inch), `thin`, `white` or `cream`.
  The page count is counted in the book's PDF, so **build the book first**.
  With no PDF yet the count is estimated and the cover says so; set
  `cover.pages`, or `cover.spine_width` to the printer's own figure, to be
  exact.
* **The binding.** A `paperback` is the trim with `cover.bleed` all round. A
  `hardcover` is a case wrap: boards 1/8in larger than the page at the head,
  the foot and the fore-edge, a 3/8in hinge either side of the spine, and
  3/4in folded round the boards on every edge. Printers' templates differ
  by a fraction; check yours against **Trim guides**, which draws hairlines
  at the trim, the spine and the hinges.

The words are settings too: `title` (a line break is a line on the cover,
every line but the last set smaller), `subtitle`, `spine_title`, `spine_foot`
for the publisher, `back_text` for a paragraph on the back, and
`font_family` — any TrueType or OpenType font, ideally one in
`assets/fonts` so it travels with the book. The look is `background`,
`foil` (the lettering and the border), `ornaments`, and `border`:

| `border` | |
|---|---|
| `none` | no frame |
| `single` | one line |
| `double` | two lines close together — the default |
| `triple` | three lines, the middle one heavier |
| `thick_thin` | a heavy line outside a hairline, as tooled leather |
| `panel` | a frame with its corners cut, doubled |
| `corners` | brackets at the four corners only |
| `rules` | a double rule across the head and the foot |
| `dotted` | a line of dots |

`border_inset` is how far in from the edge it sits, and `border_width` its
heaviest line.

```toml
[cover]
binding = "hardcover"
paper = "bible"
title = "Holy\nBible"
subtitle = "Berean Standard Bible"
spine_foot = "The Publisher"
border = "thick_thin"
```

The lettering is drawn one glyph per character, without the shaping a
script whose letters join needs; for such a script, letter the cover in a
design program and use this one for its measurements.

### The chapter number

**Styles → Chapter and verse → Chapter number** decides more than a face and
a size. Left alone, the number sits at the start of the chapter's first
paragraph with the text running into it. The other keys of the `[chapter]`
style, in the file or in the window:

| Key | What it does |
|---|---|
| `align` | Where the number sits on its line, when it has one: `start`, `center`, `end` |
| `own_line` | The number takes a line of its own, with `space_above` and `space_below` around it |
| `gap_before`, `gap_after` | Horizontal space either side of the number when it sits in the text (after: 4pt unless set). When the number is dropped, `gap_after` is the space between it and every line beside it |
| `border`, `border_width` | A rule around the number, and how thick |

### Rules, frame and note lines

**Rules & frame** draws furniture on every page. Each rule is a thickness,
and `0pt` draws none, which is the built-in page. A thickness is a length
such as `0.6pt` or one of five weights by name:

| Weight | Thickness |
|---|---|
| `none` | no rule |
| `hairline` | 0.25pt |
| `thin` | 0.5pt |
| `medium` | 0.8pt |
| `thick` | 1.2pt |

Each rule has its own colour, so a page can have a firm dark rule under the
head and lighter ones beside the text. The head and foot rules also have a
gap to the text:

| Key | What it draws |
|---|---|
| `header_rule`, `header_rule_color` | A rule under the running head, across the text block |
| `header_rule_gap` | From that rule down to the first line of text (10pt unless set) |
| `footer_rule`, `footer_rule_color` | A rule over the foot line; on a page with notes it sets them off from the text |
| `footer_rule_gap` | From the foot of the text down to that rule (6pt unless set) |
| `column_rule`, `column_rule_color` | A rule down the middle of the gutter, in two columns |
| `frame` | `none`, `single`, `double` or `thick_thin`: a rule round every page, `frame_inset` in from the trim, each line `frame_width` thick — except in `thick_thin`, whose inner line is half that. Front-matter pages are framed too; a page left blank is not |
| `folio_rules` | A short rule either side of the foot's middle slot, the page number, in `footer_rule_color` |
| `note_lines` | Ruled lines across the outer margin, `note_line_spacing` apart, for a journaling edition |

The frame and the note lines are drawn in `rule_color`.

### Side-heads

With **`page.side_column`** set wider than zero, section headings and the
reference lines under them leave the text. They are set in a column of that
width at the left of the text block, right-aligned and level with the first
line of the paragraph they open. The text moves right by the column plus
`page.side_gap`; the footnotes still run the full width. The Modern template
uses this.

**`contents.section_ranges`** sets the verses each section heading covers,
"1:1–5", under it in the `heading.r1` style, as a side-head's passage.

### A centre note column

With **`page.note_column`** set wider than zero on a two-column page, the
notes leave the foot. They are set in a column of that width down the middle
of the page, between the two text columns, with `page.column_gap` either
side of it. Footnotes go there, and so do cross-references whose placement
is `note_area`. Each page's column holds the notes called on that page, in
order, from the column's head; notes that do not fit go on at the head of
the next page's column. With a `page.column_rule`, the column is ruled off
down both sides. A note in the column leads with its verse, then its mark,
and is aligned as its style's `align` says. The "Reference, centre column"
template uses this.

### A chapter band

**`contents.chapter_ornament = "band"`** sets a chapter's opening between
two rules the column wide, as a reference Bible does, when the chapter
number has a line of its own. Each rule is as thick as the `chapter` style's
`border_width`, in `ornament_rule_color`. The upper rule is left out at the
head of a column, where the running head's rule already stands. Both
Reference templates use this.

### A verse on a line of its own

With **`contents.verse_starts = "next_line"`**, each verse starts a new
line. The `verse` style's **`first_line_indent`** indents that line, so
each verse is set as a paragraph of its own, as older reference Bibles set
them.

### Capitals and letter spacing

Any style can set its text in capitals with **`uppercase`**, whatever case
the text is written in, and space its letters with **`letter_spacing`** (a
length, such as `1.5pt`). Together they set a running head or a label as a
line of spaced capitals.

### Optical size

A variable font with an optical-size axis (Literata, Source Serif 4, Inter)
has a cut for each size: sturdier and wider for small text, finer for large.
**`typography.optical_size`** is how many points of optical size each point
of type gets. 0 keeps the font's default cut at every size, and 1 gives the
cut for the size printed. A web page draws its text finer than print, so a
page matching a design made for the screen wants more: the Study Bible uses
1.6. Fonts without the axis are left alone.

### A parallel passage beside its heading

A section heading's parallel passage (`\r`) goes on a line of its own under
the heading. With **`own_line = false`** in `heading.r1`, it is set at the
right end of the heading's line instead, as a study Bible sets it.

### The chapter's opening

When the chapter number stands on a line of its own (the `chapter` style's
`own_line`, or a dropped first letter), three settings add to it:

| Setting | What it does |
|---|---|
| `numbering.chapter_caption` | A word set with the number, such as `Chapter`. Empty is none |
| `numbering.psalm_caption` | The word the Psalms take instead, such as `Psalm` |
| `numbering.chapter_numerals` | `arabic` (12) or `roman` (XII) |
| `contents.chapter_ornament` | `none`, `rule` or `diamond`, drawn under the number |

The caption is set in the **`chapter_caption`** style: on a line above the
number when that style has `own_line`, and before the number on its line
otherwise. A chapter that opens with a heading sets its number first and
the heading after it.

A dropped first letter can open a psalm: the lines of poetry after the first
make room for it, as many as it spans.

### The book's title

Each book opens with its name, in the **`book`** style (**Styles → Chapter
and verse → Book title**): 16pt semibold and centred unless you change it.
In two columns, when the book starts a page, the title spans both columns
and the columns start below it. When a book starts partway down a page, the
title stays in its column.

`contents.title_ornament` draws a line under the title:

| Value | What it draws |
|---|---|
| `none` | Nothing (the default) |
| `rule` | A short rule, centred |
| `diamond` | Two short rules with a diamond between them, in `title_ornament_color` |
| `underline` | A rule across the whole text block, side column included, in `page.rule_color`. The book's opening page then has no rule under its head: the title's stands in for it |

The rules are drawn in `contents.ornament_rule_color`, for both the title's ornament and the chapter's.

**`contents.show_title_lead`** prints the line a book's title opens with —
`\mt2` before `\mt1`, "The Gospel According to" over "John" — in the
`book_lead` style. Over the title as a line of its own; or, with side-heads
and the title set flush left, in the side column beside it, right-aligned,
its last line on the title's baseline.

### Paragraphs and the dropped initial

`paragraph.p`'s **first-line indent** (`first_line_indent`) indents the first
line of each paragraph, not the whole block, which is what `indent` does. A
paragraph that opens a chapter or follows a heading is set flush however it
is styled, as a book sets it, and a heading itself is never indented.

The `initial` style's **`background`** sets the letter on a block of that
colour, as an illuminated Bible's is.

When `contents.drop_caps` drops the first letter, the **`initial`** style
decides how it looks: its face, weight, colour, and a box round it with
`border` and `border_width`. `border_color` draws that box in its own ink,
and `border_gap` stands it off the letter's block, as the fine gold line
round the Illuminated edition's red initial. Its size comes from the number
of lines it spans.

**`contents.poetry_rules`** draws a rule above and below each run of poetry,
a tenth of the column in from each side, in `ornament_rule_color`, so a song
stands apart from the prose round it. A blank line between stanzas does not
break the run.

The **running head** and the **foot line** are each set in their own style,
`head` and `folio`, colour included.

### Study notes and word studies

**Study notes** are USFM's extended footnotes, `\ef … \ef*`. They have no
mark in the text. A passage's notes are gathered and set together after it,
before the next heading (or at the end of the book), under a label and a rule.
Each note opens with its `\fr` reference, then its `\fk` keyword:

```
\v 1 In the beginning God created the heavens and the earth.\ef - \fr 1:1 \fk In the beginning.\fk* \ft The opening words give no date.\ef*
```

`notes.study_notes_label` is the label ("Study notes"; empty for none), and
`notes.study_notes_rule` is the rule above it, in the label's colour.
`notes.study_notes_columns` sets them in one column or two; in two, the
columns divide between notes. Their look is the `note.ef` style. The label's
look is the `study_notes` style, whose `gap_before` is the gap between the
rule and the label and whose `gap_after` is the gap between the columns. `character.fr` and `character.fk` style the reference and the
keyword. `notes.show_study_notes` turns them off.

A **word study**, or any box of study material, is a sidebar, `\esb … \esbe`.
Its `\cat` names the kind of box, and is set at the top of its left side. Its
first heading is the word, and its other headings are set under it: the
original word, say. Its paragraphs are set beside them, at the right:

```
\esb \cat Word study\cat*
\s1 Created
\r Hebrew bara’
\p Used in the Old Testament only with God as its subject.
\esbe
```

The box is the `sidebar` style. Its `background` is the box's ground, its
`indent` the padding inside it, and its `gap_after` the gap between its two
sides. `sidebar_category`, `sidebar_title` and `sidebar_subtitle` style the
kind of box, the word and the lines under it. A box is kept whole, so one
too tall for what is left of a page moves to the next.
`notes.show_sidebars` turns them off.

The Study Bible template sets both as its design has them: the box on a pale
green ground, and the notes in two columns under a green rule.

### Styles

The **Styles** section is where `\q1`'s indent and `\s1`'s size live. They are
keyed by USFM marker, so a change to `poetry.q1` moves every first-level poetry
line and nothing else. Deeper levels inherit from shallower ones: setting
`heading.s1` moves `s2` through `s4` unless they say otherwise.

**Inspect** answers the other question — for any element, what it ended up
looking like and which file decided.

---

## When something goes wrong

### The build is blocked

Open **Problems**. A blocked build lists *every* reason at once rather than
stopping at the first, so one pass through the panel is enough.

The common ones:

| | |
|---|---|
| Two files declare the same book | Delete or move one; nothing else can be decided for you |
| A font cannot draw your Scripture | The message names the character and a verse it appears in |
| A figure's file is not there | Add it, fix the path, or set `assets.missing_figure = "omit"` while you work |
| `biblecompose.toml` will not parse | The message gives the line and column |
| A setting or style this version cannot use | **Remove them**, above the Problems list — see below |

### Settings this version cannot use

A file written by another version of BibleCompose, or edited by hand, can
hold keys this version does not know — a setting added later, a misspelled
style property — or a value it cannot read, such as `columns = "two"`. Each
is listed on the Problems list, and the line above it names them all.
**Remove them** deletes exactly those keys from `biblecompose.toml` and
`styles.toml`, and nothing else: your comments and every other setting stay,
and each removed setting goes back to its built-in value. A file of a
different `schema_version` is not touched, because every key in it would look
unknown.

### The typesetter failed

Messages beginning `TYPESET-` come from the typesetter. Most of them are defects
in BibleCompose rather than in your Scripture, and the message says which — if
it says to report it, please do, with the backend log. Every build writes one,
and the **Open folder** button's tooltip says where it is.

### It is slow

A full Bible takes minutes, and almost all of it is the typesetter. Every
build typesets the whole of what is ticked, afresh — there is no cached
result to be stale, and nothing outside the project can be missed.

* **Turn some books off** in Books while you are adjusting things.
  One book is one book's work; tick the rest back when the page is right.

### Nothing on this machine can set my script

Open the body font setting and look at the top of the list. BibleCompose keeps
a catalogue of openly licensed families — Charis SIL and the two Gentiums for
Latin, Greek and Cyrillic, Scheherazade New for Arabic, Annapurna SIL for
Devanagari, Padauk for Myanmar, Abyssinica SIL for Ethiopic, and a Noto serif
for most of the rest — and offers the ones that cover your Scripture. It works
out the script from your text where you have some and from your language
setting where you do not.

**Add to project** fetches the family and writes it, with its licence, into
`assets/fonts/` inside your project. That is the folder a build looks in
first, so from then on the font travels with the book: whoever else opens the
project, or prints it, gets the same page without installing anything. The
size beside the button is what will be downloaded.

Each family says which faces it brings. Some bring only a regular, and that is
worth reading before you choose — see below.

This is the one thing BibleCompose uses the internet for. Nothing else it does
leaves your machine, and it never fetches anything without being asked.

### The italics are not italic

The built-in font, DejaVu Serif, has a regular and a bold face and no italic,
so styles asking for italic are set in the regular face. The build warns about
this (`FONT-005`) and names the styles. Choose a family that has an italic, or
put the font file in `assets/fonts/` inside your project.

The same thing happens to a family you fetched that brings only a regular, and
for a reason worth knowing: a font inside your project is handed to the
typesetter as a *file*, and a file is one face. Several of the catalogue's
families are a single variable font — one file that holds every weight from
thin to black — and a build can only use the weight that file opens at. The
picker says which faces each family brings before you fetch it, so if your
styles need a bold, choose a family that lists one.

---

## Things worth knowing

**Your Scripture is never written to.** Not by a build, not by a settings
change, not ever. Every acceptance test checks the checksum of every source
file afterwards. The one USFM file BibleCompose writes is the front matter,
a new file into a project that has none, when you press the button that
says so.

**Nothing needs the internet.** Not opening a project, not validating, not
building. There is no HTTP client anywhere below the window, and the shipped
typesetter has no socket code in it at all.

**A font a project ships travels with it.** Put a `.ttf` or `.otf` in
`assets/fonts/` and it is found before anything installed on the machine, so a
publication sets the same way on a machine that has never seen that font.

**Hiding a number does not remove the place it marks.** A reader's edition with
no verse numbers still knows its own verse ranges — which is how its running
heads stay right — and can still be linked into.

---

## From a terminal

Everything above is available without the window:

```bash
biblecompose build --books ./My\ Bible --project ./My\ Bible
```

```bash
biblecompose validate --books ./My\ Bible
```

`build` takes `--output` and `--keep-intermediates`.

```bash
biblecompose cover --project ./My\ Bible
```

writes `output/book_cover.pdf` from the `[cover]` settings and prints the
sheet's size and the spine's. `--binding hardcover` and `--pages 1400`
override the settings for one run, `--output` puts it elsewhere, and
`--font-path` adds a folder to look for the cover's font in.
`--preview cover.svg` writes the window's preview, guides and all, instead
of the PDF.
`biblecompose version` reports the application and the typesetter it carries.
