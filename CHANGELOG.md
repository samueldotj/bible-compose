# Changelog

Notable changes, newest first. Versions follow [semantic versioning](https://semver.org/).

## Unreleased

* **A menu bar.** File, Edit, View and Help: open, create and reopen
  projects, generate and open the PDF, find a setting, the window's theme and
  zoom, and checking for updates. While a book is open in the editor its
  commands join the menu bar: Save and Save As in File, Find and Replace in
  Edit, Insert and Go to as menus of their own, and the editor's views in
  View. The editor's own menu bar inside the pane is gone. The shortcuts shown
  beside the items are the ones that work. While the editor is showing, Ctrl K
  and the zoom keys are the editor's.

* **A book opens inside the main window.** Double-clicking a book, or its
  pencil, opens it in easy-usfm in the centre of the window, in place of the
  book list, with the inspector still beside it. There is no second window. A
  bar names the book and says when there is unsaved work; Close goes back to
  the list. The editor stays open while you look at other sections, so nothing
  typed is lost by going to check the page settings. Opening another book,
  closing the project or closing the window asks first if there is unsaved
  work ([ADR-010](docs/adr/010-editor-in-the-main-window.md)).
  Saving the book updates the project at once, with no reload notice; a
  change made outside the window still asks.

* **Typst replaces SILE as the typesetter** ([ADR-009](docs/adr/009-typst-replaces-sile.md)).
  The same XML reaches a template compiled into the application, so there is
  no runtime to unpack and nothing to install: the executable and its fonts
  are the whole of it. Every page a project sets is set the same way it was —
  your five projects were compared page by page — with three differences you
  may notice. **Builds are several times faster** (a whole Tamil Bible in
  under a minute). **Projects SILE could not finish now build**: one stopped
  at page 6 with "Multiliner stack inconsistency". **The contents page is set
  in place**, first, rather than last and moved. Messages from the typesetter
  now begin `TYPESET-` where they began `SILE-`, with the same numbers. The
  build's progress bar fills at the end of typesetting rather than page by
  page. One known difference: a quotation that opens mid-line
  (`quotes.start = "in_line"`) with a hang breaks its lines differently from
  SILE; `new_line`, the usual choice, is unchanged.

* **More front matter, every word of it yours to change.** The title page
  now says what the book contains, worked out from the books the
  publication includes: *Containing the Old and New Testaments*, or *The
  New Testament* for a New Testament, *The Old Testament* for an Old. The
  built-in front matter gains a **presentation page** after the copyright
  page — *Presented to*, *By*, *On the occasion of* and *Date*, each over a
  line to write on, set a third of the way down like the title. **Add to
  project** writes all of that and more: a **printing information** page
  (edition, text, typeface, paper, binding, printer, an ISBN for each
  binding, the printing line) and a fuller copyright page (year and holder,
  how much may be quoted, where to ask permission, the publisher), with a
  bracketed placeholder — `[ISBN]`, `[Year]` — wherever only the publisher
  knows the answer. Every line is one thing and depends on no other, so a
  book with no hardcover deletes that line, a book with no ISBN deletes the
  four, and a page nobody wants is deleted from its `\periph` line to the
  next. The built-in front matter prints no placeholder: it leaves out the
  printing page and every line nobody has filled in.

  Set the way a book sets them: the copyright page at the foot of its page,
  one centred block, rather than at the head of an empty one; and in front
  matter `\b` is the blank line USFM says it is, where it had been the 4pt
  gap between stanzas — a presentation page needed three in a row to leave
  room to write a name. The presentation page leaves two lines above each
  rule.

* **`\m` is set without a first-line indent.** It had no entry in the
  built-in sheet and took the body's indent, so a printing page of
  `Edition:`, `Paper:` lines had every line but the first pushed in. In
  Scripture too, a `\m` paragraph continuing after a quotation now starts
  at the margin, as it means to.

## 0.6.0

* **Switching templates clears what an older version of one set.** Applying
  a template resets what another template set, but only values a template
  still sets: a project made from an earlier Illuminated kept its double
  frame under the Modern page, because Illuminated's frame has since
  changed. Every value a template has ever set is now recognised.
  `scripts/retired-presets.py` collects them from the history.

* **Applying a template keeps a body font that draws your text.** A
  template names a Latin face; a Tamil project that applied one lost Mukta
  Malar for a face with no Tamil in it. The project's own body font is now
  kept when the template's cannot set the text and it can.

* **A dropped chapter number under a hidden chapter label** drops into the
  first paragraph again, rather than standing on a line of its own. The
  Modern template hides chapter labels, as its design marks a chapter with
  the figure alone.

* **The Modern edition matches its design more closely.** "The Gospel
  According to" stands in the side column beside the book's name, with a
  light rule across the page under them; each side-head has the verses its
  section covers under it; the head opens with a short blue bar and has a
  light rule under it; and the foot names the publication. New settings
  make each of these available to any template:
  `contents.show_title_lead` (with a `book_lead` style),
  `contents.section_ranges`, `title_ornament = "underline"`, a `▬` in a
  head template, and the head field `{Title}`.

* **The Illuminated edition matches its design more closely.** Its frame is
  a heavy rule outside a light one (`frame = "thick_thin"`); the head reads
  the book and the passage with a gold diamond between, over a gold rule;
  the page number has a short gold rule either side (`page.folio_rules`);
  the red initial has a fine gold line standing off it (the new `initial`
  properties `border_color` and `border_gap`); and poetry is centred in
  italic between gold rules (`contents.poetry_rules`). A project made from
  the template takes these by applying it again.

* **A head is upright on a page that ends in italic.** The running head was
  set in the font of the line the page broke in, so a page ending inside a
  line of italic poetry had an italic head. A style with `italic = false`
  is now upright wherever it is set.

* **A missing italic is slanted.** A family with no italic face, such as
  Mukta Malar, now has its regular slanted where a style asks for italic, as
  a word processor does. FONT-005 for a missing italic is now a note.

* **The chapter caption is in the book's language.** When the text labels
  its chapters (`\cl அத்தியாயம் 1`), the caption takes the label's word, with
  the number in the template's numerals ("அத்தியாயம் I"), and the label is
  not printed a second time. A chapter with no label is captioned in the
  project language's word for "Chapter" or "Psalm" where one is known.

* **A heading in another script keeps its words in order.** SILE's fallback
  shaping set a two-word Tamil heading with the second word inside the
  first; a word the style's face cannot draw is now shaped whole in the
  body's face. Letter spacing no longer pulls apart the letters of a script
  that joins them.

* **A dropped initial's block reaches the top of the first line** in any
  script. It was sized by the letter's own height, which in Tamil is lower
  than the vowel signs on the line beside it.

* **A template's display face no longer stops a Bible in another script.**
  What a style's own face cannot draw is now drawn in the body's family, at
  the style's size, weight and colour. The Illuminated edition sets its
  headings and running head in Cinzel, which has only Latin; a Tamil Bible
  in it stopped with FONT-002 for the running head, and its section
  headings would have printed as empty boxes. Now the Tamil in them is set
  in the body's Tamil face, and FONT-002 for the head is raised only when
  neither face can draw it.

* **Two Reference templates.** "Reference" keeps its notes at the foot of
  the page. The new "Reference, centre column" sets them in a narrow column
  between the two text columns, beside the verses that call them, as the
  Reference Bible design draws it. Both now match the design more closely:
  each verse starts its own line, indented; each chapter opens in a band
  between two rules; the section heading is set in the italic of the
  design's chapter summary; and a note's verse is in bold.

* **A centre note column.** `page.note_column` sets the notes of a
  two-column page in a column of that width between the text columns,
  instead of at the foot.

* **A chapter band.** `contents.chapter_ornament = "band"` sets a chapter's
  opening between two rules the column wide.

* **An indented verse line.** With verses starting on a line of their own,
  the `verse` style's `first_line_indent` indents each verse's first line.

* **Verse 1's number no longer touches the text.** When a chapter opened
  with its verse 1 numbered and no drop cap, the space after the number was
  lost, and the line read "1Now".

* **The Reader's edition is the text alone.** It now hides study notes,
  word studies and other sidebars, section headings, introductions and
  outlines, as well as the footnotes and cross-references it already hid,
  however many the text carries. Hiding section headings now hides the
  parallel passages (`\r`) under them too; a psalm's own title stays.

* **Optical size.** A variable font with an optical-size axis, such as
  Literata, can be drawn in the cut for its size, set by
  `typography.optical_size`. The Study Bible uses it to match the finer text
  of its design.

* **A parallel passage can sit beside its heading.** With `own_line = false`
  in `heading.r1`, a section heading's `\r` line is set at the right end of
  the heading's line. The Study Bible sets its headings this way.

* **Text no longer runs over the footnotes on a crowded page.** When the
  room left on a page could not hold even one line of a note, the
  typesetter forced a line in anyway, and the page's last line of text was
  printed over the first note. Such a note now opens the next page's notes.
  A block of study notes or a word study is also measured properly when the
  page is filled, so the text after it no longer overruns the page.

* **Study notes and word studies.** USFM's extended footnotes (`\ef`) are now
  set as study notes. A passage's notes are gathered and set together after
  it, under a label and a rule, in one column or two. Sidebars
  (`\esb … \esbe`) are now set as a box on a ground of colour: the `\cat`
  label and the headings at the left, the text at the right, as a word study
  is laid out. The Study Bible template sets both as its design has them. The
  new settings are `notes.show_study_notes`, `notes.study_notes_label`,
  `notes.study_notes_columns`, `notes.study_notes_rule` and
  `notes.show_sidebars`. The new styles are `note.ef`, `study_notes`,
  `sidebar`, `sidebar_category`, `sidebar_title` and `sidebar_subtitle`.

* **Switching templates no longer leaves the old one's look behind.**
  Choosing a template now clears any setting or style another template
  gave a value and this one doesn't use, so a Study Bible chosen after
  Standard two-column no longer keeps its diamond under the title or its
  italic headings. A value you changed yourself is kept, and so are your
  books, name and language.

* **A dropped chapter number no longer collides with the next paragraph.**
  When the paragraph it opens is shorter than the drop, as Genesis 1:1 is
  in the Berean Study Bible, the next paragraph now wraps around the number
  instead of running into it. A book title set flush left now starts at the
  margin rather than a paragraph indent in from it.

* **Settings this version cannot use can be removed in one step.** When
  `biblecompose.toml` or `styles.toml` holds keys this version does not
  recognise, or values it cannot read, the Problems list names them and a
  **Remove them** button deletes exactly those keys, keeping your comments
  and every other setting. A file of another `schema_version` is left alone.

* Running BibleCompose from its source tree now typesets with that tree's
  own class, so a class option added in the source is no longer refused as
  SILE-006 by an older class found beside an installed SILE. The SILE-006
  message now says how to fix it either way.

* **Templates now come with a look.** Five templates now set styles too:
  Standard two-column, Reader's edition, Journaling Bible, Study Bible and
  Reference. Choosing one writes its headings, drop cap, chapter and verse
  numbers, running head and accent colour into the project's `styles.toml`,
  as well as its page into `biblecompose.toml`. The Reference template is
  red-letter. Two templates are new: **Modern**, one column set ragged right
  with blue numbers and bold headings, and **Illuminated**, a gift edition
  with a framed chapter number, a dropped initial and red headings. A style
  you set before choosing a template is kept unless the template sets it
  too. Only Standard two-column sets a font.

* **Rules, a page frame and note lines.** A new Rules & frame section can
  draw a rule under the running head, over the foot line and down the gutter
  between columns, a single or double frame round every page, and ruled lines
  in the outer margin for notes. None is drawn unless you ask. Each rule has
  its own thickness and colour. A thickness can be a length or a named
  weight: `hairline`, `thin`, `medium` or `thick`. The head and foot rules
  each have a gap to the text you can set.

* **Standard two-column now matches its design.** It is set in EB Garamond,
  which BibleCompose now ships, with small-capital running heads, a light
  gutter rule and foot rule under a dark head rule, the design's leading,
  sizes and spacing, and a foot line.

* **Study Bible and Reference match their designs.** The Study Bible is now
  one column of Literata, as its design is. It has large bold headings, the
  parallel passages at the right, and green numbers, with its labels, notes,
  head and foot in IBM Plex Sans. Reference is set in Libre Caslon, with bold
  verse numbers on the line and a large chapter figure dropped two lines. Its
  head and foot are in Libre Franklin's spaced capitals, and the column rule
  is lighter.

* **Journaling Bible matches its design.** Text is in Crimson Pro, ragged
  right. Its labels are small spaced capitals in Josefin Sans: the head, a
  "CHAPTER 12" label over a dropped amber letter, the headings, the verse
  numbers and an edition line at the foot. The note lines in the outer margin
  are now closer together and in a warmer grey.

* **Illuminated matches its design.** It is set in EB Garamond with Cinzel
  capitals. Each chapter opens as "CHAPTER II" in spaced Roman capitals,
  over gold rules and a red diamond. The first letter is dropped in cream on
  a block of red, inside the double red frame. A new `background` style
  property draws the block. A new `contents.ornament_rule_color` setting
  gives the ornaments' rules a colour of their own.

* **Modern matches its design, with side-heads.** Its section headings sit
  in a column at the left of the text, beside the paragraph each opens, set
  by the new `page.side_column` and `page.side_gap` settings. Text is in
  Source Serif 4, and headings and numbers in Inter, with a large tight
  title, a dropped blue figure, and a 7x10in page.

* `letter_spacing` can be negative, to set letters tighter.

* Fixed footnotes in a template whose paragraphs have space above: each
  note's number and text were on separate lines.

* **The Reader's edition matches its design.** It is set in Cormorant
  Garamond, ragged right on a narrow measure. Verse numbers sit in the
  margin. Each chapter opens with a spaced "PSALM" or "CHAPTER" caption over
  a large italic number, then an ornament, then a dropped first letter. The
  running head is in spaced capitals.

* **Every template's typefaces now ship with BibleCompose**, under the SIL
  Open Font License, so a template looks the same on any machine.

* **New style properties: `uppercase` and `letter_spacing`**, for a line of
  spaced capitals.

* **Chapter captions, Roman numerals and a chapter ornament.**
  `numbering.chapter_caption` and `numbering.psalm_caption` set a word with
  each chapter number, in a new `chapter_caption` style.
  `numbering.chapter_numerals` can set the number as `roman`, and
  `contents.chapter_ornament` draws a line under it.

* **A dropped first letter can now open poetry.** The lines after it make
  room for it. Before, a chapter that opened with poetry, such as most
  psalms, had no dropped letter.

* Fixed an empty line above every heading that was both centred and
  coloured. Also fixed a verse number in the margin, which left the line
  it opened one space in from the lines under it.

* **The book title can span both columns, with an ornament under it.** In
  two columns, a book that starts a page now has its title set across both
  columns, with the columns starting below it. A new `book` style sets the
  title's look. A new setting, `contents.title_ornament`, draws a short rule
  or two rules with a diamond under the title. Standard two-column uses the
  diamond in red, sets the title in 24pt medium, uses the design's 12.2pt
  line spacing, and adds no extra space between poetry lines.

* Fixed builds that sometimes failed with `Could not open TTF/dfont file`
  when two books using a variable font were built at the same moment. Two
  builds could pick the same temporary font file, and the first to finish
  deleted it.

* **Two-column pages with footnotes no longer end the right column early.**
  A footnote called in the right column used to end the page when the
  footnote area had no room left. The right column was then only a few
  lines deep, on most pages of a book with notes. Now the text keeps filling
  the column, and that footnote goes to the top of the next page's footnote
  area.

* **A dropped chapter number now sits under the chapter's heading**, beside
  the first paragraph. Before, it dropped beside the heading itself, in the
  heading's italic. It now also stands `gap_after` clear of every line beside
  it; before, the text touched it.

* **Paragraphs can indent their first line.** `paragraph.p` has a first-line
  indent. A paragraph that opens a chapter or follows a heading is set flush
  whatever it says. Headings are no longer indented, and neither is the line
  that opens a chapter, which was indented by one line of leading before.

* **The dropped initial has a style of its own**, `initial`: its face,
  weight, colour and an optional box round it.

* **The foot line is set in its own style.** It used the running head's face
  before. Head and foot now each take their own style's colour as well.

* The templates use all of this: the classic two-column page has its head,
  foot and gutter rules and indented paragraphs; the journaling page rules its
  margin for writing; the illuminated page is framed in a double red rule,
  with a boxed red initial.

## 0.5.0

* **BibleCompose can update itself, when you ask.** The start screen has a
  Check for updates button. It asks this project's GitHub releases whether a
  newer version has been published and, if one has, offers to install it and
  restart. It never checks on its own, and it sends nothing about you or your
  projects. It won't install while a build is running or an editor is open.
  Only releases signed for updating can be installed this way; a copy built
  without that key says it cannot update itself.

* **The editor opens inside BibleCompose.** Double-clicking a book opens it
  in an easy-usfm window of this application's own, rather than starting a
  separate program that had to be unpacked first. The editor opens the book
  it was asked for and only that book. Asking for a book that is already open
  brings its window forward, and closing BibleCompose asks each editor to
  close, so unsaved work is still offered for saving. Installers are about
  8 MB smaller, and the copy of the editor that earlier versions unpacked
  into the cache (about 9 MB per version) is removed on first launch.

* **The built PDF can be read inside the window.** After a build, the Output
  tab shows the pages, one at a time or as facing spreads, with zoom and a
  page box. A build that succeeds opens on its pages; one that fails opens on
  its problems, and a switch moves between the two. Pages are drawn as they
  come into view, so a whole Bible opens as quickly as one book. Open PDF still
  opens the file in the platform's own reader, which is the one to print from.

## 0.4.3

* **The window opens at once on Windows.** It took more than five seconds:
  the first thing it does is ask the typesetter its version, and on Windows
  every run of the typesetter was given a console window of its own — on
  Windows 11 a Windows Terminal window, which takes seconds to start. The
  window waited for it before drawing its start screen, and could not even
  load its own fonts in the meantime. Every build paid the same toll. The
  typesetter now runs with no console at all, and so does the `taskkill`
  that closes the editor when the application exits.

## 0.4.2

* **The installers carry the editor.** Double-clicking a book's USFM in an
  installed copy said *"this build was compiled to carry the editor but
  without an editor to carry"* — in every installer since 0.3.0. The release
  workflow staged the editor and then built the window without pointing at
  it, and the build quietly took a placeholder in its place. The installers
  are now built against the staged editor, and the release refuses to build
  one that is missing either the editor or the typesetter.

## 0.4.1

Everything listed under 0.4.0, which was tagged and never released: its
Linux installer job built the editor in place of the application.

* **The release builds the right application.** `tauri build` finds its app
  by searching the folder tree, and the installer job had checked the editor
  out inside that tree to stage it — so there were two to find, and which one
  came first was the runner's filesystem order. The checkout is now removed
  once the editor is staged.

## 0.4.0

* **A `\rem` no longer hides the chapter after it.** When a `\rem` came
  while a paragraph was open — typically the last line of an introduction,
  written by the tool that exported the file — the parser made the next `\c`
  or `\p` part of that paragraph. Chapter 1 then did not exist as far as
  validation could tell: every paragraph in it was "not allowed before the
  first `\c` marker", chapter 2 was out of sequence, and a one-chapter book
  had no chapter at all. A Gujarati New Testament exported through Prince
  reported 214 such errors across 27 books, none of them real, and could not
  build. Fixed in easy-usfm, which this release now uses; that also stops a
  Septuagint `18α` verse being reported as a duplicate of verse 18.

* **The problems can be copied.** The Build page has a **Copy** button that
  puts the problems the filter shows on the clipboard as one report: each
  distinct problem once, with how often it happened and every place, per
  book. 4,888 lines from one project became 88. The text of a row can now
  be selected; only *Fix in* moves to the section.

* **A book's missing verses are one note.** A gap was reported one verse at
  a time, so one stray `\v 2017` in 1 Thessalonians was 1,998 notes. Now it
  is one per book, with runs as ranges — `1TH is missing 2,017 verses: 2:17,
  2:20–2016, 3:1` — where a huge range points straight at the run-together
  verse number behind it.

* **A character the font cannot draw is found by its line.** `FONT-002`
  names the file, line and column of each place the character occurs, and
  the problems list points there rather than at the font file. Two U+FFFD
  left in a book by a bad conversion were reported only by a chapter and a
  title every book in the project shared.

* **A cover.** `biblecompose cover`, and **Make cover PDF** in a new Cover
  section of the window, write `output/book_cover.pdf`: the back, the spine
  and the front on one sheet, sized from `page.size`, the paper and the
  binding. The spine is the page count — counted in the built book, or
  `cover.pages`, or estimated with a warning — times the thickness of a page
  of `bible`, `thin`, `white` or `cream` paper, or `cover.spine_width` when the
  printer has said. A `paperback` is the trim with a bleed; a `hardcover` a
  case wrap with boards, hinges and a turn-in. The page carries a `TrimBox`
  and a `BleedBox`. Everything on it is a `[cover]` setting: the title,
  subtitle, spine and back text, the font (embedded whole), capitals, the
  cover and foil colours, ornaments, proof guides, and nine borders — `none`,
  `single`, `double`, `triple`, `thick_thin`, `panel`, `corners`, `rules`,
  `dotted`. The built-in cover is black and gold with no picture. Drawn by
  the application rather than the typesetter, so it needs no backend and
  takes a moment; the lettering is not shaped, which the guide says.
  The Cover section shows the whole sheet as it will be printed, redrawn as
  each setting changes: the PDF's own drawing written out as SVG, the
  lettering as the font's outlines, with the trim, spine and hinges drawn
  over it on request (`biblecompose cover --preview` writes the same file).
  The title and the back text are edited in boxes that keep line breaks.
  New diagnostics `OUT-004` (spine from an estimate), `OUT-005` (no page
  count at all) and `OUT-006` (spine too narrow to letter). A colour setting
  has a swatch in the settings form.

* **A title page and a copyright page.** Front matter is USFM's peripheral
  book `FRT`, and the application now knows it: a file beginning `\id FRT`
  is bound before Genesis whatever the book order says, each `\periph` in it
  is a page, and the pages are set in one column with no running head and no
  folio however the body is set. The first book of Scripture after it opens
  on a right-hand page numbered 1, the pages before it counted and not
  printed, which is what a bound book does. Each `\periph` with an `id` is a
  bookmark under its own title, so the outline reads *Title Page, Copyright,
  Genesis*. `\mt1`–`\mt4` on a title page are headings in the sheet
  (`heading.mt1`–`mt4`, large and centred) rather than the book's name, which
  is what they are in a book of Scripture and still are there. The parser's
  rule that a book without a `\c` is broken is set aside for a book that has
  divisions instead of chapters, and nothing else is: an unclosed marker in a
  copyright notice is reported like any other.

  **Books** lists the front matter in a row of its own above the testaments,
  with the titles of its pages where a book has its chapter count. The one
  USFM file BibleCompose creates is the front matter it writes on request
  (below): a new file, into a folder that has no front matter, on a button
  press; it refuses when the folder has some under any name, and every build
  still checks the checksum of every file it started with.

  Found on the way: `\pc`, the centred paragraph, had no entry in the
  built-in sheet and was set flush left. It is centred now. And the folio
  package was being switched back on by the blank page a right-hand book
  start inserts, which would have printed a second, centred page number under
  the class's own from that page on; the class now keeps it off on every
  page.

* **A table of contents, generated.** A `\periph Table of Contents|id="toc"`
  in the front matter is filled with every book in the publication and the
  page it begins on — the book's `\toc1` name where the file gives one, its
  running-head name where it does not, dot leaders, and the number the page
  prints — each line a link to the book where the project writes
  destinations. A list typed into that division is set aside for the
  generated one and the file is told so, once, as information. **Without a
  second pass over the publication.** Page numbers are known only once the
  books are set, and the usual answer is to set everything twice, which on a
  Bible is minutes to learn numbers the first run knew by the time it
  finished. Instead the typesetter sets the front matter *last*, after the
  books, reports how many pages it took, and the application moves those
  pages to the front of the file — a page tree in a different order, which
  nothing else in a PDF cares about, and the outline's front entries moved
  up with them. The body is numbered from 1 and never learns how long the
  front matter is, so the numbers the contents page prints are the numbers
  on the pages. The front matter is padded to an even count, so the first
  book still opens on a right-hand page.

* **Every project has front matter unless it says otherwise.** A folder
  with no `FRT` of its own is given the built-in one: a title page with the
  publication's name, edition and publisher where the settings give them, a
  copyright page, and a table of contents. It appears in Books marked
  *built-in*, on by default, and its switch leaves it out like any other
  book — `books.include` without `FRT`. **Add to project** writes it down as
  `FRT.usfm` so the words can be edited, which is the one USFM file this
  application creates, and after that the project's own file is what sets.
  Where the settings say nothing — no publisher, no edition — the line is
  left out rather than left blank, so the built-in pages never print a
  "Copyright ©" with nobody after it. *Contents* is the one English word in
  them; an edition in another language writes its own.

## 0.3.1

* The 0.3.0 build stopped at its own new step. Staging the editor runs that
  project's `tauri build`, which builds its interface with `wasm-pack` first,
  and the step that installs `wasm-pack` had been added to the job that builds
  the typesetter rather than the one that builds the installers — so all three
  installer jobs failed together on `wasm-pack: not found`. It is on the right
  job now. Nothing else changed, and 0.3.0 was never drafted.

## 0.3.0

* **The progress bar knows how long the book is.** It had one source for that
  — the page count of the previous build of the same project — which left the
  first build of anything showing a bar with no end, and could not say which
  settings produced the number it had, so taking the body size from 9.2pt to
  14pt left the bar measuring against a document a third shorter than the one
  being set. A finished build is now remembered against the six settings that
  decide a publication's length, and shared between projects, so the second
  Marathi New Testament at 11pt is counted exactly from its first page. Where
  nothing has been built in that shape yet there is an estimate instead, from
  the document's own chapter count against one measured constant: a whole
  canon of 1189 chapters at 11pt on 13.4pt leading is 3776 pages, and the same
  canon at 9.2pt on 11.2pt is predicted within 0.4% of the 2651 it sets in.
  It scales by `size × leading` and by the area of the text block, because
  each of those moves the length as much as the type size does — margins alone
  swung that canon by a fifth. On a handful of books with long chapters it can
  be a quarter out, which is why the window still says *about* and why a
  remembered count always wins. A count is remembered against the books it
  covered as well as the settings, so adding Acts and Romans to the four
  gospels no longer answers with the gospels' length.

* **A font for your language, fetched into the book.** The font picker could
  only ever offer what was installed, so a translator on a machine with no face
  for their script saw a list in which every entry reported a coverage gap —
  true, and a dead end. It now opens with the openly licensed families that
  *do* cover the Scripture, worked out from the text where there is any and
  from the language setting where there is not. **Add to project** fetches one
  into `assets/fonts/`, where a build finds it first and the book then carries
  its own typeface, so the page sets the same way on the machine of whoever
  prints it. 35 families over 28 scripts, from one pinned commit of Google
  Fonts, each with a recorded length and checksum; a download is checked
  against both, parsed, asked what family it belongs to and asked for a glyph
  in the script it was offered for, and if any of that fails nothing at all is
  written. Each family says up front which faces it brings, because a project
  font is passed to the typesetter as a file and a file is one face.

  This is the only thing BibleCompose uses a network for, it happens on a
  click about a named font, and the request goes to one host that is checked
  before anything is dialled. The HTTP client lives in the desktop shell and
  not in the crate that composes a page, so loading, validating, composing and
  writing a PDF have no network code in them to reach — which is NFR-004 held
  up by the dependency graph rather than by good intentions.

  Two defects between that and a page. A font path crosses to the typesetter
  through an option list that ends a value at a comma or a `]`, and a Google
  Fonts variable font is called `NotoSerifDevanagari[wdth,wght].ttf` — so the
  path arrived cut in half, and a publication called `Genesis, Exodus` had
  been losing its subtitle from the PDF's properties the same way, silently.
  And a variable font could not be loaded at all on Windows, where the
  typesetter writes the instance to a temporary file and the name it is given
  cannot be created: 23 of the 35 families on offer are variable, so on that
  platform most of the catalogue reported an internal error. A family that
  carries its weights on an axis is also no longer said to have no bold.

* **A whole Bible composes.** A footnote called in the last lines of the left
  column is reached by the page builder only after that column has been set,
  so the typesetter went looking for the line that called it in order to carry
  both onto the next page together — and that line was no longer there. It died
  with `attempt to index a nil value` from inside its own note machinery,
  naming no book, chapter or page. Every sixty-six-book build hit it and a
  handful of books usually did not, which is what made it look like a limit on
  size. Such a note now moves to the next page on its own, and all eight
  presets compose a full Bible.

* **Edit a book's USFM without leaving the publication.** Double-click a book
  — or use the pencil beside it, which is the same thing and reachable from
  the keyboard — and it opens in easy-usfm, which this application now
  carries: nothing to install, and the two share the engine that reads USFM,
  so a warning means the same thing in both. An editor opened this way closes
  when the window does, and is *asked* to close rather than killed, so one
  with unsaved work puts its own question up instead of losing it.

* **Smaller things in the window.** The path along the bottom is now the
  control that opens the PDF — the buttons that used to sit there vanished
  under the pointer as the help text replaced them, which made them
  impossible to click rather than merely awkward. Keep intermediates and
  Strict settings have left that line for Build, where the rest of a build's
  settings are. Generate PDF goes to Build, and Build says so with a spinner
  while it works. A language can be found by typing its name — the list
  matched on the tag, so typing “Hindi” offered nothing at all — and eighteen
  Indian languages were added to it, Assamese and Sanskrit among them, both
  of which this project's own corpus already had books in.

## 0.2.3

* The 0.2.2 build stopped at its own new import check, which did not know
  `bcryptprimitives.dll` is part of Windows. The check now does. Nothing
  else changed, and 0.2.2 was never drafted.

## 0.2.2

* **The Windows runtime is whole again.** MSYS2 split the GCC runtime that
  SILE's ICU needs into separate packages, and the 0.2.1 build, made after
  the split, left libstdc++ and libatomic out — so its typesetter would not
  load on a fresh Windows machine and no 0.2.1 was published. The
  cross-build now fetches every piece and refuses to stage a runtime with
  an import nothing in it satisfies.

## 0.2.1

Housekeeping, so the build is trusted again.

* **CI is green on every platform.** The Linux jobs now install the GTK and
  WebKit packages the window links, the corpus is pinned to LF so a Windows
  checkout cannot change its checksums, and two tests follow the files the
  new window renamed. Nothing in the application changed.

## 0.2.0

The window, rebuilt around the page.

* **A new window, built from the BibleCompose v2 design.** Three panes around a
  page: a rail of sections on the left, a proof spread in the centre set to
  your trim, margins and columns, and the open section's settings in an
  inspector on the right. Click anything on the page to open its setting;
  point at a setting to light what it governs. Trim & margins draws the
  margins as guides and takes inches, millimetres or points; Headers &
  footers puts the six slot controls on the page itself, with the right page
  following the left, mirrored, until you say otherwise; Styles outlines the
  chosen element on the page. Books is a table of switches; Template a
  gallery; Build a table of problems, each naming the section that fixes it,
  beside the build's stages and options. **Find a setting** (Ctrl K) replaces
  the search box. Newsreader, Source Sans 3 and IBM Plex Mono ship with the
  application. Scripture is now Books, Page is Trim & margins, and
  Cross-references is Notes.

* **Close project** is back at the top of the window for as long as a
  project is open. It had been shown only while files had changed on disk.

## 0.1.4

The settings, rearranged, and a status line.

* **No scrollbar on the example tabs.** Contents, Paragraph and
  Cross-references give the example page the height the window leaves and
  cut it off at its foot rather than scroll.

* **A status line** along the bottom of the window says what the control under the
  pointer does — every setting, tab, section, style property and template.
* **Three tabs where Contents was.** Contents keeps the front matter and
  where things start; Paragraph has justification, poetry, quotations and
  drop caps; Cross-references has the footnotes and cross-references; the
  numbers stay on Contents.
* **Quotations** can begin on a line of their own, indented by a chosen
  gap (twice it for a quotation inside one), and the lines after a
  quotation begins can hang from its opening mark, or from the word after
  it, with a quotation inside one standing further in.
* **Numbers in the margin.** Chapter and verse numbers can sit in the left
  or right margin of the column, level with their line, with the text
  running clear of them; several verses on one line share the margin in
  order.

## 0.1.3

Where things start, and how the window looks.

* **Where things start.** A Start group on the Contents tab: a book on the
  run, the next column, the next page, a chosen side, or after a blank page;
  a chapter likewise, short of the blank; a verse on the run or on a line of
  its own. And over every start, "Verses that must fit": a book or chapter
  with fewer than that many of its opening verses fitting in the column
  moves to the next column, whatever its start says. The chapter's column and page decisions move here from the
  chapter style.
* **Theme and zoom.** A control at the end of the tab strip chooses a light,
  dark or system theme; Ctrl with `+`, `−`, `0` or the mouse wheel zooms the
  window. Both are remembered on the machine. The tab strip has a colour of
  its own, with the open tab joining the page.

## 0.1.2

The page is more yours to arrange: what a chapter opens with, what a head
says, which side of the spread it is on — and a box to find any of it.

* **Drop caps.** On the Contents tab: each chapter opens with its first letter
  dropped into the text, spanning a chosen number of lines. The letter is the
  chapter's first *syllable* — a Tamil consonant with its vowel sign, a
  Devanagari conjunct — rather than its first code point, which would set half
  a syllable three lines tall. With drop caps on, the chapter number takes a
  line of its own and the first verse goes unnumbered — and "Hide first
  verse number" is set with it, and held while drop caps are on.
* **A search box** at the end of the tab strip finds any tab, setting, style
  or template by name — including ones added later, since it reads the
  window's own schema — and opens the tab with the control lit up.
* **The chapter number has its own page decisions.** Under Styles → Chapter
  and verse: alignment, a line of its own with space above and below, gaps
  before and after, a border of a chosen thickness, and whether each chapter
  opens a new column or a new page — the next one, or a left- or right-hand
  one. On the Contents tab, a drop cap can be the chapter's first letter or
  the chapter number.
* **Every build is a full, fresh build.** The Draft and Clean boxes beside
  Generate PDF are gone, with the draft mark, the `-draft.pdf` file and the
  build cache that let an unchanged project skip the typesetter. The CLI's
  `--draft` and `--clean` are gone with them.
* **Head and foot slots are templates.** Each slot is text with fields in
  braces — `{Book}:{FirstChapter}-{FirstVerse}` — chosen from a dropdown of
  the fields or typed into a Custom box; a **?** beside the box opens the list
  of fields.
  The old names (`book_name`, `page_number`…) still read.
* **Left and right pages have their own heads and feet.** The Headers &
  Footers tab shows the spread — the left-hand page beside the right-hand
  one — with six slots on each, so a page number can sit at the outer edge
  of both. In the file, `[headers]` is now `[headers.left_page]` and
  `[headers.right_page]`; a file with the old keys is told so, key by key.
* **Five more templates**: single column, reference, study Bible, pocket
  Bible and journaling Bible, beside the three there were.
* The templates have a tab of their own, and so does what the PDF says
  about itself: publisher, subject, file name and bookmarks are on a **PDF
  metadata** tab instead of an "Other" box under Contents.
* The command-line executable, double-clicked, now says what it is and waits
  instead of closing; it is named `biblecompose-cli-*` on the release page.

## 0.1.1

The start screen now says how to get a Bible.

* **Where to find Scripture to typeset.** The screen used to explain what a
  project is — true, and no use to somebody who has no USFM, which is most
  people opening this for the first time. It now links to
  [Open.Bible](https://www.open.bible/bibles), says how to unpack what you
  download, and says that starting a new translation means selecting an empty
  folder.
* A link on that screen opens in your own browser rather than in the
  application's window, and only `https` addresses are opened.
* Fixed: the three steps were laid out as separate boxes rather than as
  sentences, so the link sat apart from the words before it.

## 0.1.0 — never published

Superseded by 0.1.1 before any artefact was built. Its contents are below
because they are the substance of the first release rather than history.

The first release. A folder of USFM becomes a printable PDF, on a machine with
nothing else installed.

### Composition

* **Scripture**: paragraphs, poetry `q1`–`q4`, section headings `s1`–`s4`,
  `\d`, `\sp`, `\r`, `\sr`, lists `li1`–`li4` and `lim1`–`lim4`, tables with
  measured columns, and the common character styles.
* **Apparatus**: footnotes and cross-references as separate types, with their
  own caller sequences, styles and numbering policies. Cross-references can be
  set at the foot, inline, or under the paragraph that called them.
* **Figures** from project assets, with format sniffed from the bytes rather
  than the extension, and a containment check that a path cannot escape.
* **Running heads and folios** with live verse ranges, correct across a column
  break and on a page whose first verse began earlier.
* **Chapter openings** as drop figures the text runs into.
* A heading is never left alone at the foot of a column.

### The publication

* **Three presets** to start from: standard two-column, a reader's edition, and
  large print. Applying one writes into your settings file, where you can then
  change one line at a time.
* **Styles** keyed by USFM marker, with inheritance by level and an inspector
  that says which file decided each value.
* **PDF properties** — title, author and subject — and named destinations for
  every book and chapter, in the `JHN.3.16` form reference parsers already
  speak. Verse-level anchors are available with `output.anchors = "verse"`.
* **Draft builds**, stamped on every page and written beside the finished PDF
  rather than over it.
* The PDF is named after the publication, in `output/` inside the project.

### Before the build, not after it

Every one of these used to be discovered from the page, or from the backend, or
not at all:

* A font that cannot draw your Scripture, naming the character, its count and a
  verse it appears in.
* A font that resolves but has not got the face a style asked for — silently
  substituted otherwise.
* A figure that is missing, outside the project, or not an image.
* An output folder that does not exist or cannot be written to.
* A settings file that will not parse, which now blocks the build rather than
  being reported and then ignored.

### Building

* **One executable per platform**, carrying its own typesetter. Nothing to
  install alongside it.
* **No internet connection is used or needed.** Nothing below the window links
  an HTTP client, and the shipped typesetter has no socket code in it at all.
* **Your Scripture is never written to**, asserted by checksum after every
  acceptance test.
* A build with nothing changed is skipped and returns at once; `Clean` runs it
  anyway.
* Backend failures arrive as sentences saying what happened and whose fault it
  is, with the raw log kept and collapsed.

### Known limitations

* **The bundled font has no italic**, so styles asking for italic are set in
  the regular face. The build warns (`FONT-005`) and names them. Put a family
  that has one in `assets/fonts/`, or choose one that is installed.
* **Artefacts are unsigned.** Windows shows a SmartScreen warning and macOS
  requires an explicit override in System Settings. Signing needs certificates
  that are bought rather than written.
* **Linux and macOS carry SILE but not the system libraries it links against**
  — HarfBuzz, fontconfig, ICU. The machine that builds them is the machine the
  smoke test runs on, so *works on a fresh machine* is proved on Windows and
  assumed on the other two. The Windows executable carries its own copies.
* **Table cells do not wrap.** A table wider than its column says so on the
  backend log and runs past the margin rather than looking fine and being
  wrong.
* **In two columns, a word wider than the column overhangs it.** Measured at
  five glyph runs on two lines of a Tamil book; there is no legal break inside
  a Tamil word. One column is clean.
* Diagnostics are English only. The window's own text is a catalogue a second
  locale can replace without touching Rust; the diagnostics are not, because
  they interpolate values a template would have to be given.

### Platforms

Windows, macOS and Linux. Windows is verified end to end; the other two are
built by the same workflow and have not yet been run.
