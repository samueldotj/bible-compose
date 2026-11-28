--- biblecompose document class.
--
-- The rendering half of the contract in ADR-002: BibleCompose emits XML in a
-- semantic vocabulary, and this class decides how that vocabulary looks. It is
-- versioned and released with the application (SILE-009).
--
-- Written because SILE's bundled `bible` class cannot do the job: its
-- two-column path is unreachable (any value of `twocolumns`, including
-- "false", is truthy in Lua), and that path never loads `twoside`, so
-- `endPage` calls a nil `oddPage`. Measured in spike/NOTES.md F-5 and F-6.
--
-- What this keeps from upstream is the architecture, which is sound: masters
-- for mirrored page geometry, `twoside`, `infonode` + `chapterverse` for
-- page-scoped reference collection, and `insertions` for the note area. What
-- it does not keep is any of the hardcoding — geometry, the English word
-- "Chapter", and the Gentium font are all options here, because SRS CFG-002
-- requires them to come from settings.
--
-- **`balanced-frames` is deliberately not loaded**, and this is not a
-- preference. It reads a page-break penalty of -17777 or worse as a request to
-- balance the columns now, and `insertions` uses -20000 to force the break
-- after splitting a note that will not fit. The two together are a loop: the
-- balancer re-constrains both columns to the height of what is left in the
-- queue, the split insertion asks for another break, and the document runs to
-- thousands of pages and never finishes. Measured at 1,742 pages in 20 seconds
-- on a two-column page carrying one 29-line note; a note of 15 lines does not
-- reach it, which is why it survived until P4.1 went looking for a note long
-- enough to split. Its own documentation says the algorithm "does not work
-- particularly well"; nothing in this class ever asked it to balance, so all it
-- contributed was the hang.
--
-- Origin: the S0 typesetting spike. It sets a real Bible page in Latin and in
-- Tamil (spike/out/render/), and it carries one known defect — page 1 does not
-- follow the frame chain, so column B is empty on the first page of a document
-- while every later page is correct. Diagnosed in spike/NOTES.md F-8 and owned
-- by P0.4. Do not build on this class without reading that note.

local plain = require("classes.plain")

-- **A variable font needs a temporary file, and Windows will not give SILE
-- one.** `shapers/harfbuzz.lua` instantiates a variable font by writing the
-- instance out and reading it back, and asks `os.tmpname` where to put it.
-- LuaJIT's `os.tmpname` there is the C runtime's `tmpnam`, which answers with a
-- name at the root of the current drive — `\saeo.` on the machine this was
-- found on — that no ordinary process may create. `io.open` returns nil, the
-- shaper writes to it anyway, and the build dies with `attempt to index local
-- 'file' (a nil value)` from inside the shaper, naming neither the font nor the
-- one thing that matters about it.
--
-- Every variable font fails that way, and 23 of the 35 families the font
-- catalogue offers are variable — the whole Noto Serif set, which for eighteen
-- scripts is the only face there is. So this is not a corner: on Windows it was
-- most of the catalogue, and the only symptom was an internal error.
--
-- The name comes from `TEMP` instead, which is where a Windows program is meant
-- to put one. Forward slashes, because Windows accepts them everywhere and a
-- backslash inside a Lua string is an escape waiting to be misread — `"\\b"`
-- read as a backspace is how the first attempt at this fix appeared to fail.
-- The name is checked rather than trusted to be unique, because BibleCompose
-- composes several documents at once and two of them may well start in the same
-- second.
if package.config:sub(1, 1) == "\\" then
   local temp = os.getenv("TEMP") or os.getenv("TMP")
   if temp then
      -- **And the process's own id in it.** Checking that a name is free is
      -- not enough on its own: two processes started in the same second
      -- count from the same number, so both see the first name free, both
      -- write it, and the first to finish deletes it — `Could not open
      -- TTF/dfont file` from the PDF writer in the other, which still needs
      -- it. Seen as a test suite that failed one build in three once a
      -- template set its text in a variable font. The id comes from the
      -- kernel through LuaJIT's FFI; where that is not available, a random
      -- number makes a collision unlikely rather than impossible.
      local ok, pid = pcall(function ()
         local ffi = require("ffi")
         ffi.cdef("unsigned long GetCurrentProcessId(void);")
         return tonumber(ffi.C.GetCurrentProcessId())
      end)
      if not ok then
         math.randomseed(os.time() + math.floor(os.clock() * 1000000))
         pid = math.random(1, 2 ^ 30)
      end
      local stamp, nth = os.time(), 0
      os.tmpname = function ()
         while true do
            nth = nth + 1
            local path = ("%s/biblecompose-%d-%d-%d.tmp"):format(temp, pid, stamp, nth)
            local taken = io.open(path, "rb")
            if not taken then
               return path
            end
            taken:close()
         end
      end
   end
end

local class = pl.class(plain)
class._name = "biblecompose"

-- Every class option in one table, because the same list is needed in three
-- places — declaring, setting, and initialising — and three hand-kept copies
-- of a list is three chances for an option to work in one place and be
-- ignored in another.
--
-- The application supplies all of these from resolved settings (CFG-002),
-- passing them with `-O key=value`. The defaults below are what the class does
-- on its own, so it remains usable from a bare `sile` command line; the
-- geometry ones are percentages of the page for that reason, and are what
-- BibleCompose's own defaults were derived from at 6x9in.
local OPTIONS = {
   -- Geometry.
   { key = "columns", kind = "number", default = 2 },
   { key = "gutter", kind = "string", default = "3.5%pw" },
   { key = "margintop", kind = "string", default = "9%ph" },
   { key = "marginbottom", kind = "string", default = "12%ph" },
   { key = "margininner", kind = "string", default = "11%pw" },
   { key = "marginouter", kind = "string", default = "8%pw" },
   { key = "headsep", kind = "string", default = "4%ph" },
   -- The page's rules: down the gutter, under the head, over the foot. Each
   -- is a thickness, "0pt" for none, in its own ink; the head's and the
   -- foot's stand their gap off the text block. `rulecolor` is the frame's
   -- and the note lines'.
   { key = "columnrule", kind = "string", default = "0pt" },
   { key = "columnrulecolor", kind = "string", default = "#000000" },
   { key = "headerrule", kind = "string", default = "0pt" },
   { key = "headerrulecolor", kind = "string", default = "#000000" },
   { key = "headerrulegap", kind = "string", default = "10pt" },
   { key = "footerrule", kind = "string", default = "0pt" },
   { key = "footerrulecolor", kind = "string", default = "#000000" },
   { key = "footerrulegap", kind = "string", default = "6pt" },
   { key = "rulecolor", kind = "string", default = "#000000" },
   -- Side-heads: a column this wide at the left of the text block, and the
   -- gap between it and the text. "0pt" is none.
   { key = "sidecolumn", kind = "string", default = "0pt" },
   { key = "sidegap", kind = "string", default = "14pt" },
   -- A centre column this wide, between the two text columns, that the
   -- notes are set in instead of the foot. "0pt" is none.
   { key = "notecolumn", kind = "string", default = "0pt" },
   -- A frame round every page, `frameinset` in from the trim: none, single,
   -- double.
   { key = "frame", kind = "string", default = "none" },
   { key = "framewidth", kind = "string", default = "0.6pt" },
   { key = "frameinset", kind = "string", default = "0.3in" },
   -- Ruled lines across the outer margin, for the reader's own notes.
   { key = "notelines", kind = "boolean", default = false },
   -- A short rule either side of the foot's middle slot.
   { key = "foliorules", kind = "boolean", default = false },
   -- A rule above and below each run of poetry.
   { key = "poetryrules", kind = "boolean", default = false },
   -- The verses a section heading covers, under it; and the line a book's
   -- title opens with, over it or beside it.
   { key = "sectionranges", kind = "boolean", default = false },
   { key = "showtitlelead", kind = "boolean", default = false },
   { key = "notelinespacing", kind = "string", default = "18pt" },
   { key = "footsep", kind = "string", default = "3%ph" },
   -- Typography.
   { key = "fontfamily", kind = "string", default = "DejaVu Serif" },
   -- A font the project ships is named by path, not by family (FONT-003).
   -- fontconfig has never heard of it, and S0.5 confirmed SILE loads a face
   -- by filename and subsets and embeds it correctly.
   { key = "fontfile", kind = "string", default = "" },
   { key = "fontsize", kind = "string", default = "9.2pt" },
   { key = "leading", kind = "string", default = "11.2pt" },
   { key = "language", kind = "string", default = "en" },
   -- What the file says about itself (PDF-005). Empty means unset, and an
   -- unset property is not written: an empty `/Title` in a properties panel
   -- reads as an answer, and it is not one.
   { key = "title", kind = "string", default = "" },
   { key = "author", kind = "string", default = "" },
   { key = "subject", kind = "string", default = "" },
   -- How much of the text the file can be pointed at: chapter, verse, none.
   -- Chapters by default; the application's settings file carries the
   -- measurement that decided it.
   { key = "anchors", kind = "string", default = "chapter" },
   { key = "hyphenate", kind = "boolean", default = true },
   -- What appears on the page. Each of these hides something the document
   -- still carries: the model is unchanged and the XML is unchanged, because
   -- ADR-002 says the document says what and the class says how. Re-running
   -- with verse numbers back on needs no re-emission.
   { key = "chapternumbers", kind = "boolean", default = true },
   { key = "versenumbers", kind = "boolean", default = true },
   -- Verse 1 goes unnumbered where the chapter number already marks it.
   { key = "hidefirstverse", kind = "boolean", default = false },
   -- Where the numbers are set: "in_text", "left_margin" or "right_margin"
   -- of the column, with `margingap` between a number and the column.
   { key = "chapterplacement", kind = "string", default = "in_text" },
   { key = "verseplacement", kind = "string", default = "in_text" },
   { key = "margingap", kind = "string", default = "4pt" },
   -- What the lines after a quotation begins line up with: "off",
   -- "at_quote" or "after_quote", with `quotegap` more per level.
   { key = "quotestart", kind = "string", default = "in_line" },
   { key = "quoteindent", kind = "string", default = "12pt" },
   { key = "quotehang", kind = "string", default = "off" },
   { key = "quotegap", kind = "string", default = "0pt" },
   -- Whether a chapter's opening initial drops into the text, and how far.
   -- Which run *is* the initial arrives in the document as `<initial>`: a
   -- syllable in an Indic script is several characters, and telling them
   -- apart takes Unicode segmentation this class has not got.
   { key = "dropcaps", kind = "boolean", default = false },
   -- What drops: "first_letter" or "chapter_number".
   { key = "dropcapof", kind = "string", default = "first_letter" },
   -- Where a book, a chapter and a verse begin. The spellings are the
   -- settings' own; `start_at` reads the first two.
   { key = "bookstarts", kind = "string", default = "next_page" },
   { key = "chapterstarts", kind = "string", default = "continuous" },
   { key = "versestarts", kind = "string", default = "continuous" },
   -- For the auto starts: opening verses that must fit, or the start moves.
   { key = "startverses", kind = "string", default = "3" },
   { key = "dropcaplines", kind = "string", default = "3" },
   -- Under each book's title: none, rule, diamond; and the diamond's ink.
   { key = "titleornament", kind = "string", default = "none" },
   { key = "titleornamentcolor", kind = "string", default = "#000000" },
   -- And under a chapter's opening, when its number has a line of its own.
   { key = "chapterornament", kind = "string", default = "none" },
   { key = "ornamentrulecolor", kind = "string", default = "#000000" },
   -- A word with each chapter's number, the Psalms' own word, and whether
   -- the number is written in figures or Roman numerals.
   { key = "chaptercaption", kind = "string", default = "" },
   { key = "psalmcaption", kind = "string", default = "" },
   { key = "chapternumerals", kind = "string", default = "arabic" },
   -- How a paragraph and a line of verse are set.
   { key = "justify", kind = "boolean", default = true },
   { key = "poetryindent", kind = "boolean", default = true },
   { key = "footnotes", kind = "boolean", default = true },
   { key = "crossrefs", kind = "boolean", default = true },
   -- The apparatus. Two sequences, because a page carrying both has to say
   -- which mark belongs to which: numbers, letters, symbols, or none.
   { key = "footnotecallers", kind = "string", default = "numbers" },
   { key = "crossrefcallers", kind = "string", default = "letters" },
   -- per_chapter, per_book, never.
   { key = "restartnotes", kind = "string", default = "per_chapter" },
   -- note_area, inline, end_of_paragraph.
   { key = "crossrefplacement", kind = "string", default = "note_area" },
   -- Study notes (`\ef`), gathered and set after their passage: whether,
   -- the label over them, how many columns, and the rule above the label.
   { key = "studynotes", kind = "boolean", default = true },
   { key = "studynoteslabel", kind = "string", default = "Study notes" },
   { key = "studynotescolumns", kind = "string", default = "1" },
   { key = "studynotesrule", kind = "string", default = "0pt" },
   -- Sidebars (`\esb`), set as a box in the text.
   { key = "sidebars", kind = "boolean", default = true },
   -- Optical size: points of it per point of type (0, the font's default),
   -- and which families have the axis, `Family=min:max|…`.
   { key = "opticalsize", kind = "string", default = "0" },
   { key = "opszaxes", kind = "string", default = "" },
   -- The families with no italic face, `A|B`: an italic asked of one of
   -- them is its regular face slanted.
   { key = "noitalic", kind = "string", default = "" },
   -- Six slots, three at the top of the page and three at the foot. Each
   -- holds one of: empty, page_number, reference_range, first_reference,
   -- last_reference, book_name, alt_book_name. Positions rather than
   -- switches, because where a thing goes is as much a decision as whether
   -- it is there, and only the settings layer can make it.
   -- One set per side of the spread: verso is the left-hand (even) page,
   -- recto the right-hand (odd). `endPage` picks by the page's parity. Each
   -- is a template — text with fields in braces — that `slot_content` reads.
   { key = "versoheaderleft", kind = "string", default = "{Book}" },
   { key = "versoheadercenter", kind = "string", default = "" },
   { key = "versoheaderright", kind = "string", default = "{Range}" },
   { key = "versofooterleft", kind = "string", default = "" },
   { key = "versofootercenter", kind = "string", default = "{Page}" },
   { key = "versofooterright", kind = "string", default = "" },
   { key = "rectoheaderleft", kind = "string", default = "{Book}" },
   { key = "rectoheadercenter", kind = "string", default = "" },
   { key = "rectoheaderright", kind = "string", default = "{Range}" },
   { key = "rectofooterleft", kind = "string", default = "" },
   { key = "rectofootercenter", kind = "string", default = "{Page}" },
   { key = "rectofooterright", kind = "string", default = "" },
}

-- Option values arrive as strings. `SU.boolean` is the coercion upstream is
-- missing; without it "false" is truthy and selects two columns.
local function coerce (spec, value)
   if value == nil then
      return spec.default
   end
   if spec.kind == "number" then
      return tonumber(value) or spec.default
   end
   if spec.kind == "boolean" then
      return SU.boolean(value, spec.default)
   end
   return value
end

function class:declareOptions ()
   plain.declareOptions(self)
   for _, spec in ipairs(OPTIONS) do
      self:declareOption(spec.key, function (_, value)
         if value ~= nil then
            -- Coerce here, not in setOptions: plain.setOptions runs these
            -- setters afterwards with the raw document strings, so anything
            -- converted earlier gets overwritten by a string. This is the
            -- same defect as upstream's truthy "false". NOTES.md F-6.
            self._bcopts[spec.key] = coerce(spec, value)
         end
         return self._bcopts[spec.key]
      end)
   end
end

function class:setOptions (options)
   self._bcopts = self._bcopts or {}
   for _, spec in ipairs(OPTIONS) do
      self._bcopts[spec.key] = coerce(spec, options[spec.key])
   end
   plain.setOptions(self, options)
end

--- The one insertion class this document has, and the frame it fills.
--
-- One note area spanning the measure, and not one per column, which was tried
-- and is wrong here. A note is called while the *paragraph* is being typeset,
-- and SILE does not decide which column that paragraph's lines land in until
-- the page is broken — so at the moment a note would have to choose a column
-- frame, its own caller does not yet have one. Choosing anyway put notes under
-- column A whose callers had moved to column B.
local NOTES = "footnotes"

--- The centre note column's width in points, when the page has one: a
--- width set and two columns for it to stand between. Zero otherwise.
local function note_column_width (o, columns)
   if (columns or o.columns) < 2 then
      return 0
   end
   local ok, m = pcall(SILE.types.measurement, o.notecolumn or "0pt")
   return ok and m:tonumber() or 0
end

--- How far a note in the centre column stands in from its rules.
local NOTE_COLUMN_INSET = 2

--- The lean of a slanted regular standing in for an italic: the tangent of
--- about 11 degrees, near what a word processor gives and what most italics
--- lean.
local SLANT = 0.2

--- The families with no italic face, from the application (`noitalic`):
--- an italic asked of one of them is its regular, slanted by `SLANT`.
local NO_ITALIC = {}

--- Draw `body` leaning by `slant` from the point (`x`, `y`) on its
--- baseline: glyphs above the baseline move right in proportion to their
--- height. The PDF outputter's own transforms (`scaleFn`, `rotateFn`) do
--- not shear, so this does what they do with a shear's matrix.
local function sheared (x, y, slant, body)
   local outputter = SILE.outputter
   if outputter._name ~= "libtexpdf" then
      return body()
   end
   outputter:_ensureInit()
   local pdf = require("justenoughlibtexpdf")
   local paper = SILE.documentState.paperSize
   local sheet = SILE.documentState.sheetSize or paper
   local x0 = x + (sheet[1] - paper[1]) / 2
   local y0 = -(y + (sheet[2] - paper[2]) / 2)
   pdf:gsave()
   pdf.setmatrix(1, 0, 0, 1, x0, y0)
   pdf.setmatrix(1, 0, slant, 1, 0, 0)
   pdf.setmatrix(1, 0, 0, 1, -x0, -y0)
   body()
   pdf:grestore()
end

--- The most of a page the note area may take, in points.
--
-- **Absolute, not `75%ph`.** A relative length survives the fitting test, which
-- only compares it, and dies in the splitting path, which subtracts the top box
-- from it: `measurement.__sub` refuses a relative operand. So a note short
-- enough to fit typesets and a note long enough to split takes the class down
-- with `_error_if_relative`, which is the worst possible place for the
-- difference to show. Upstream's `footnotes` package has the same latent
-- defect; it goes unnoticed because a note that long is rare.
local function note_ceiling ()
   return SILE.types.length(SILE.types.measurement("75%ph"):tonumber())
end

-- Frames. `inner`/`outer` are resolved per master so the geometry mirrors
-- across the spread, which is what makes a bound book read correctly.
--
-- `columns` overrides the project's count: the front matter is set in one
-- column whatever the body is set in, because a title page in two columns is
-- not a title page.
function class:_frameset (inner, outer, columns)
   local o = self._bcopts
   local twocol = (columns or o.columns) >= 2
   -- **The parentheses are load-bearing.** SILE's frame grammar makes `-`
   -- right-associative (`core/frameparser.lua`: `minus` recurses into
   -- `additive` on its right), so `100%ph - a - b` means `100%ph - (a - b)`.
   -- Written without them at 6x9in this read as 91%ph rather than 85%ph, and
   -- the whole text block sat 38.88pt lower than the configured bottom margin —
   -- on every page, silently, since the note frames are what the content frames
   -- derive their bottom from.
   local notefoot = "100%ph - (" .. o.marginbottom .. " + " .. o.footsep .. ")"
   local outermost = twocol and "right(contentB)" or "right(contentA)"
   local frames = {
      runningHead = {
         left = "left(contentA)",
         right = outermost,
         top = "top(contentA) - " .. o.headsep,
         bottom = "top(contentA)",
      },
      -- The folio sits *below* the text block, inside the bottom margin.
      -- Deriving its bottom from marginbottom (as upstream's arithmetic
      -- invites) puts bottom above top and overfills the frame by its own
      -- height on every page. NOTES.md F-7.
      --
      -- Off the note frame's *fixed* bottom rather than its top, so a page with
      -- notes and a page without put the folio in the same place.
      folio = {
         left = "left(contentA)",
         right = outermost,
         top = "bottom(footnotes) + " .. o.footsep,
         bottom = "bottom(footnotes) + " .. o.footsep .. " + 4%ph",
      },
      footnotes = {
         left = "left(contentA)",
         right = outermost,
         height = "0",
         bottom = notefoot,
      },
   }

   if twocol then
      frames.contentA = {
         left = inner,
         right = "left(gutter)",
         top = o.margintop,
         bottom = "top(footnotes)",
         next = "contentB",
      }
      -- With a centre column the gutter holds it, the column gap standing
      -- either side: the notes' frame is the gutter less those gaps, and
      -- less a little more, so its text stands clear of the rules.
      local column = note_column_width(o, columns)
      frames.gutter = {
         left = "right(contentA)",
         right = "left(contentB)",
         width = column > 0 and ("(" .. o.gutter .. ") + (" .. o.gutter .. ") + " .. column .. "pt")
            or o.gutter,
      }
      if column > 0 then
         local inset = "(" .. o.gutter .. ") + " .. NOTE_COLUMN_INSET .. "pt"
         frames.notecolumn = {
            left = "left(gutter) + " .. inset,
            right = "right(gutter) - (" .. inset .. ")",
            top = o.margintop,
            bottom = "top(footnotes)",
         }
      end
      frames.contentB = {
         left = "right(gutter)",
         width = "width(contentA)",
         right = "100%pw - " .. outer,
         top = o.margintop,
         bottom = "top(footnotes)",
      }
   else
      frames.contentA = {
         left = inner,
         right = "100%pw - " .. outer,
         top = o.margintop,
         bottom = "top(footnotes)",
      }
   end
   return frames
end

-- Declared before `_init`, whose post-init closure calls it; defined far
-- below with the rest of the quotation hang. A Lua upvalue is bound where
-- the closure is written, so a later `local` would leave that a nil global.
local quote_hang_lines
local page_rules, page_frame
local roman, chapter_caption, title_ornament, chapter_on_own_line, label_word
local side_width, side_lead, side_heads_into
local parallel_beside

function class:_init (options)
   -- Parse options and install the frameset BEFORE plain._init, because that
   -- is what lays out page 1. Defining masters afterwards (as upstream does)
   -- leaves the first page on plain's single full-width frame with no `next`
   -- chain, so column B is empty on page 1 and correct everywhere after.
   -- NOTES.md F-8.
   -- A 6x9in trim rather than plain's A4: this is a Bible class, and a
   -- default that has to be overridden on every document is not a default.
   options = options or {}
   if not options.papersize then
      options.papersize = "6in x 9in"
   end

   self._bcopts = {}
   for _, spec in ipairs(OPTIONS) do
      self._bcopts[spec.key] = coerce(spec, options[spec.key])
   end
   for family in (self._bcopts.noitalic or ""):gmatch("[^|]+") do
      NO_ITALIC[family] = true
   end
   self.defaultFrameset = self:_frameset(self._bcopts.margininner, self._bcopts.marginouter)
   self.firstContentFrame = "contentA"

   plain._init(self, options)
   -- `color` is loaded unconditionally rather than when a style asks for one:
   -- styles are read after the class is initialised, and a package loaded
   -- halfway through a document is a difference between two builds of the
   -- same project (DET-001).
   self:loadPackage("color")
   self:loadPackage("masters")
   self:loadPackage("infonode")
   self:loadPackage("chapterverse")
   self:loadPackage("image")
   -- Destinations, bookmarks and document properties (PDF-005, SCR-008).
   self:loadPackage("pdf")
   -- The dots between a book's name and its page in the table of contents.
   self:loadPackage("leaders")
   -- A second face behind a style's own, for the characters it lacks (see
   -- the document's start).
   self:loadPackage("font-fallback")
   -- The dropped initial, when `dropcaps` asks for one.
   self:loadPackage("dropcaps")
   -- **A paragraph shorter than its initial is padded to clear it.** The
   -- package makes room for the initial by indenting the paragraph's own
   -- lines and nothing else: a one-line opening — a psalm's first verse, say
   -- — leaves the initial hanging two lines below the paragraph, and whatever
   -- follows sets straight through it. Measured: a section heading's baseline
   -- 5.6pt above the initial's own.
   --
   -- `boxUpNodes` is where a paragraph becomes lines, so it is where their
   -- number is known. When the paragraph carrying the initial comes through
   -- short, the missing lines are added as glue behind it.
   self:registerPostinit(function (_)
      -- Quotation hang: a paragraph is broken twice or more (see
      -- `quote_hang_lines`), so the lines after a quotation begins can be
      -- indented to its mark. Installed only when asked for, so a book set
      -- as prose breaks its lines exactly once, as it always did.
      if self._bcopts.quotehang ~= "off" or self._bcopts.quotestart == "new_line" then
         local break_into_lines = SILE.typesetter.breakIntoLines
         SILE.typesetter.breakIntoLines = function (typesetter, nodelist, breakWidth)
            return quote_hang_lines(typesetter, nodelist, breakWidth, break_into_lines)
         end
      end

      local box_up = SILE.typesetter.boxUpNodes
      SILE.typesetter.boxUpNodes = function (typesetter)
         local vboxes = box_up(typesetter)
         -- Read off `SILE.scratch` directly rather than through `scratch()`:
         -- that helper is a file-level local defined further down, and a
         -- closure made here would resolve the name to a global that does
         -- not exist. The table is created by the first `scratch()` call, so
         -- before that there is nothing pending and nothing to do.
         local s = SILE.scratch.biblecompose
         -- A footnote called from the opening paragraph is boxed up first,
         -- mid-paragraph, and is not the paragraph.
         -- A line of poetry, or a paragraph, carrying an initial's hang
         -- counts its lines off.
         if s and s.hang_carry and (s.in_poetry or s.in_para) and not s.in_note then
            local got = 0
            for _, v in ipairs(vboxes) do
               if v.is_vbox then
                  got = got + 1
               end
            end
            s.hang_carry.lines = s.hang_carry.lines - got
            if s.hang_carry.lines <= 0 then
               s.hang_carry = nil
            end
         end
         if s and s.initial_lines and not s.in_note then
            local want = s.initial_lines
            s.initial_lines = nil
            local got = 0
            for _, v in ipairs(vboxes) do
               if v.is_vbox then
                  got = got + 1
               end
            end
            -- A short line of poetry, or a short paragraph, is not padded
            -- out: the lines after it make room for the rest of the initial
            -- instead, as the text runs on round it on a printed page.
            if (s.in_poetry or s.in_para) and got > 0 and got < want and s.initial_hang then
               s.hang_carry = { indent = s.initial_hang, lines = want - got }
               got = want
            end
            if got > 0 and got < want then
               local bs = SILE.settings:get("document.baselineskip").height:tonumber()
               vboxes[#vboxes + 1] = SILE.types.node.vglue((bs * (want - got)) .. "pt")
            end
         end
         return vboxes
      end
   end)

   -- **Optical size, at every change of font.** A font with the axis is
   -- given the cut for its size, `opticalsize` points of it per point of
   -- type, within the range the font has; a font without it is given none,
   -- rather than the last font's, which its instancer would refuse.
   self:registerPostinit(function (self_)
      local o = self_._bcopts
      local ratio = tonumber(o.opticalsize) or 0
      if ratio <= 0 then
         return
      end
      local axes = {}
      for family, min, max in (o.opszaxes or ""):gmatch("([^|=]+)=([%d.]+):([%d.]+)") do
         axes[family] = { min = tonumber(min), max = tonumber(max) }
      end
      local font = SILE.Commands["font"]
      SILE.Commands["font"] = function (options, content)
         options = options or {}
         if not options.variations and not options.filename then
            local copy = {}
            for k, v in pairs(options) do
               copy[k] = v
            end
            local family = copy.family or SILE.settings:get("font.family")
            local axis = axes[family]
            if axis then
               local size = copy.size and SILE.types.measurement(copy.size):tonumber()
                  or SILE.settings:get("font.size")
               local opsz = math.max(axis.min, math.min(axis.max, size * ratio))
               -- To the half point: each cut is a font instanced to a file,
               -- and a cut per fractional size would be a file per size.
               copy.variations = ("opsz=%g"):format(math.floor(opsz * 2 + 0.5) / 2)
            elseif copy.family then
               copy.variations = ""
            end
            options = copy
         end
         return font(options, content)
      end
   end)

   self:registerPostinit(function (self_)
      local o = self_._bcopts
      self_.firstContentFrame = "contentA"
      -- The front matter's pair: the same margins, one column. Defined
      -- first, so that the body's pair below is what `SILE.frames` holds
      -- when the document opens — `defineMaster` registers every frame it
      -- builds under its id, last one wins, and the root element measures
      -- `contentA` to set the emergency stretch.
      self_:defineMaster({
         id = "front-right",
         firstContentFrame = "contentA",
         frames = self_:_frameset(o.margininner, o.marginouter, 1),
      })
      self_:defineMaster({
         id = "front-left",
         firstContentFrame = "contentA",
         frames = self_:_frameset(o.marginouter, o.margininner, 1),
      })
      self_:defineMaster({
         id = "right",
         firstContentFrame = "contentA",
         frames = self_:_frameset(o.margininner, o.marginouter),
      })
      self_:defineMaster({
         id = "left",
         firstContentFrame = "contentA",
         frames = self_:_frameset(o.marginouter, o.margininner),
      })

      -- Loaded for BOTH column counts. Upstream loads it only on the
      -- single-column path, which is what makes `endPage` fail in two.
      self_:loadPackage("twoside", { oddPageMaster = "right", evenPageMaster = "left" })

      -- **Page 1 has to be put on a master the same way every later page is**,
      -- and this is not cosmetic.
      --
      -- `defineMaster` builds its frames with `SILE.newFrame`, which registers
      -- each one in the global `SILE.frames` under its id — so defining the two
      -- masters above replaces `SILE.frames.contentA` with the left master's
      -- frame. Meanwhile the typesetter was created, one postinit earlier,
      -- holding the frame `initialFrame` copied out of `declareFrames`. From
      -- page 2 on, `twoside`'s newpage hook switches masters and the class
      -- repoints the typesetter, and the two agree. On page 1 nothing switched,
      -- and they did not.
      --
      -- The note machinery is where that split showed. `setShrinkage` takes the
      -- note height off `SILE.getFrame("contentA")`; `getTargetLength` reads it
      -- back off `SILE.typesetter.frame`. Two objects, one id: on page 1 the
      -- steal went into a frame the page was not being set in, the target never
      -- shrank, and the last lines of the column were typeset straight over the
      -- first lines of the notes — 70pt of overprinting on the opening page of
      -- Mark, and nothing wrong on any page after it. Spike F-10's first
      -- defect, and this is the whole of the fix.
      --
      -- Through `initialFrame` rather than `switchMaster`, which looks like the
      -- obvious call and is a trap: it installs the master's *own* frame
      -- objects, so the first page's shrinkage is committed onto the master
      -- itself and every later page that uses it starts already short by the
      -- notes of page 1. `initialFrame` deep-copies, which is exactly what
      -- `newPage` does for every page after this one.
      self_.pageTemplate = SILE.scratch.masters["right"]
      SILE.typesetter:initFrame(self_:initialFrame())
   end)

   -- These load here, not in postinit: page 1 is laid out before postinit runs,
   -- so a note frame or a balancer registered there never applies to it.
   -- NOTES.md F-8.
   --
   -- `insertions` directly, not the `footnotes` package on top of it. That
   -- package hardwires one insertion class named "footnote", a caller that is
   -- always the value of a global arabic counter, and a note body that always
   -- begins with that counter and a full stop. All three are settings here —
   -- there are two apparatus with two sequences, USFM notes carry callers of
   -- their own, and the sequence restarts — so what is left of the package
   -- after overriding it is the two lines below.
   self:loadPackage("insertions")
   self:loadPackage("raiselower")
   self:loadPackage("counters")
   local steal = self._bcopts.columns >= 2 and { "contentA", "contentB" } or { "contentA" }
   self:initInsertionClass(NOTES, {
      insertInto = NOTES,
      -- Every content frame, because the area spans them all. Upstream's
      -- `book` steals from one, which is right for one column and puts a note
      -- called in the left column under the right one in two.
      stealFrom = steal,
      -- Three quarters, so a page of notes is still a page of Scripture. Past
      -- it the insertion splits and the rest goes to the next page, which is
      -- what a long note is supposed to do. `_note_headroom` lowers it for the
      -- rest of a page once the first column is committed.
      maxHeight = note_ceiling(),
      topBox = SILE.types.node.vglue("2ex"),
      interInsertionSkip = SILE.types.length("1ex"),
   })

   -- **A note whose caller is already on the page has nothing to be carried
   -- back with.** Upstream's `processInsertion` makes one of three decisions
   -- about a note the page builder has just reached: it fits on this page, part
   -- of it fits and the rest goes to the next, or none of it fits. The third
   -- carries the note *and the line that called it* over together, so a mark is
   -- never left on a page whose note has moved, and it finds that line by
   -- walking back up the page's vertical list for the nearest vbox.
   --
   -- In two columns there need not be one. A note called in the last lines of
   -- column A is reached by the page builder only after column A has been
   -- broken and output, so the insertion arrives at the head of column B's list
   -- with its caller already committed to the page: `{ vglue, insertion,
   -- vglue }`, and no vbox anywhere before it. The walk runs off the start of
   -- the list and indexes nil, which SILE reports as `attempt to index a nil
   -- value` inside `insertions`, from `findBestBreak`, naming no part of the
   -- document. Every full-Bible build died this way and a single book usually
   -- did not, which is what made it look like a size limit rather than a page.
   --
   -- So that case is decided here instead, and so is every note met below a
   -- committed column, whether its caller is in the list or not. The note
   -- either fits the area as it stands — upstream's own test, after which
   -- upstream places it — or it goes to the next page whole while the text
   -- goes on filling this column. Splitting it is not offered and cannot be
   -- missed: below a committed column `_note_headroom` has already capped the
   -- area at what that column left beneath it, and no part of a note fits in
   -- nothing. A note at the head of a *page* — a carried one included —
   -- arrives with the ceiling back at `note_ceiling` and is upstream's to
   -- place and split, exactly as before.
   local upstream_insertion = SILE.insertions.processInsertion
   SILE.insertions.processInsertion = function (vboxlist, i, totalHeight, target)
      local ins = vboxlist[i]
      -- A note already committed to this page is upstream's first line and
      -- has to stay upstream's: the page builder reruns a list it has not
      -- broken yet, so the same insertion is offered again — from the head of
      -- the next column, once the break is taken at the penalty in front of
      -- it — and the only right answer is the one upstream gives, which is to
      -- leave the page alone. Deciding it here instead broke a page that was
      -- not full.
      if ins.seen then
         return upstream_insertion(vboxlist, i, totalHeight, target)
      end
      local options = SILE.scratch.insertions.classes[ins.class]
      -- In a column the area is not capped for — the first of a page — the
      -- caller can still be carried with its note, so that is upstream's.
      -- Below a committed column it cannot, wherever the caller is: the
      -- area there has only what that column left, and upstream's answer to
      -- a note that does not fit it is to split it and end the page, which
      -- ends this column a few lines in.
      local capped = options.maxHeight < note_ceiling()
      local area = self.thisPageInsertionBoxForClass(ins.class)
      -- The skip above a note, at its largest: `topBox` opens the area and
      -- `interInsertionSkip` divides the notes in it, both are set just above,
      -- and the first is the taller. Upstream measures whichever one it will
      -- actually use, which is never taller than this, so a note this says fits
      -- is a note it agrees fits.
      local lead = options.topBox.height:absolute() + options.topBox.depth:absolute()
      local needed = ins.contentHeight:absolute() + ins.contentDepth:absolute() + lead
      local ratio = options.stealFrom[SILE.typesetter.frame.id]
      local in_area = area.height:absolute() + area.depth:absolute() + needed <= options.maxHeight
      local on_page = not ratio or totalHeight + needed * ratio <= target
      -- **A note is split only where a line of it fits.** Upstream splits a
      -- note that does not fit into the part that does and the rest, and
      -- when the room left on the page is less than the skip above the notes
      -- and one line of the note, the part that "fits" is a line forced in
      -- anyway — and the page is that much too full, the last line of text
      -- over the first of the notes. Found on a Genesis page with 4.6pt left
      -- and a 9.6pt skip. Such a note goes to the next page whole instead.
      local first_line = 0
      for _, node in ipairs(ins.nodes or {}) do
         if node.is_vbox then
            first_line = node.height:absolute():tonumber() + node.depth:absolute():tonumber()
            break
         end
      end
      local room = (target - totalHeight):tonumber()
      local function carry ()
         self._carried_notes = self._carried_notes or {}
         table.insert(self._carried_notes, ins)
         vboxlist[i] = SILE.types.node.vglue(SILE.types.length(0))
         return target
      end
      local function upstream_split ()
         if not (in_area and on_page) and ratio and room < lead:tonumber() + first_line then
            return carry()
         end
         return upstream_insertion(vboxlist, i, totalHeight, target)
      end
      local has_caller = false
      for k = i, 1, -1 do
         if vboxlist[k].is_vbox then
            has_caller = true
            break
         end
      end
      if has_caller and not capped then
         return upstream_split()
      end
      -- **Only where moving the note can help.** The area is at its full
      -- ceiling on every page `_note_headroom` has not capped — the first
      -- column of one, which is where a note that moved lands — and a note
      -- upstream cannot place in a whole ceiling it cannot place on any page
      -- either. Moving that one is not a decision but a loop: the page ends,
      -- the note arrives at the head of the next page, and nothing has
      -- changed. Upstream splits it instead, which is what P4.1 asks of a note
      -- that long, so an uncapped area is upstream's to answer. Found as a
      -- backend suite that never finished rather than one that failed.
      if options.maxHeight >= note_ceiling() then
         return upstream_split()
      end
      if in_area and on_page then
         return upstream_insertion(vboxlist, i, totalHeight, target)
      end
      -- **The note goes to the next page; the text does not.** Ending the
      -- page here — upstream's answer, and this class's until it was seen on
      -- a real book — leaves the rest of this column empty: a column of a few
      -- lines and then a new page, wherever a note was called low on a page,
      -- which in a translation with notes is most pages. So the text goes on
      -- filling the column, and the note opens the next page's note area,
      -- ahead of that page's own, in the order the notes were called. Its
      -- caller stays where the text put it, a page before it.
      self._carried_notes = self._carried_notes or {}
      table.insert(self._carried_notes, ins)
      vboxlist[i] = SILE.types.node.vglue(SILE.types.length(0))
      return target
   end

   if self._bcopts.columns >= 2 then
      -- A narrow column needs a looser breaker than a full measure does.
      SILE.settings:set("linebreak.tolerance", 9000)
      -- After the insertions package's own frame-break hook, which is what
      -- commits the column's height: this reads that committed height back.
      self:registerPostinit(function (self_)
         SILE.typesetter:registerFrameBreakHook(function (_, nodelist)
            self_:_note_headroom()
            return nodelist
         end)
      end)
   end

   -- The folio package prints the page number into the folio frame by itself
   -- and centred. That frame is now three slots wide and the number is only
   -- one of the things that can go in it, so the package is silenced and this
   -- class fills the frame in `endPage`. The frame stays either way: the text
   -- block's bottom is derived from it, and removing it would move type on the
   -- page as a side effect of hiding a number.
   SILE.scratch.counters.folio.off = true
end

--- What the note area may still grow to on this page.
--
-- The residue of spike F-10's first defect, and the only part of it that
-- survives one pass over the document.
--
-- SILE fills column A, breaks it, then fills column B. A note steals its height
-- from the columns when the page builder reaches it, so column A reserves for
-- every note seen while column A was being filled — including the ones whose
-- callers end up in column B, which is conservative and right. What it cannot
-- reserve for is a note called *after* the break, because column A is set by
-- then. Left alone, the note area grows upward past column A's last line and
-- prints over it: measured on Mark, 22 of 47 pages.
--
-- So once a column is committed, the note area is capped at the space actually
-- left beneath it. A note that no longer fits splits, and the remainder goes to
-- the next page — which is what the insertions machinery does with a note too
-- long for its page anyway, and what P4.1 asks a long note to do. Never below
-- what is already in the area, or a note already on the page would be asked to
-- shrink, which nothing can do.
function class:_note_headroom ()
   local left = SILE.getFrame(SILE.typesetter.frame.id)
   local area = SILE.getFrame(NOTES)
   local options = SILE.scratch.insertions.classes[NOTES]
   if not (left and area and options) then
      return
   end
   local room = area:bottom():tonumber() - left:bottom():tonumber()
   -- A plain function on the class, not a method: the insertions package
   -- exports it taking the class *name* as its first argument, unlike the
   -- two beside it.
   local used = self.thisPageInsertionBoxForClass(NOTES)
   used = used and (used.height:tonumber() + used.depth:tonumber()) or 0
   options.maxHeight = SILE.types.length(math.max(room, used))
end

--- Undo it, so the next page starts with the whole area available again.
function class:newPage ()
   local options = SILE.scratch.insertions and SILE.scratch.insertions.classes[NOTES]
   if options then
      options.maxHeight = note_ceiling()
   end
   -- The notes a full area sent on, ahead of everything else this page will
   -- set, so they open its note area in the order they were called.
   local carried = self._carried_notes
   if carried and #carried > 0 then
      self._carried_notes = nil
      local queue = SILE.typesetter.state.outputQueue
      for k = #carried, 1, -1 do
         table.insert(queue, 1, carried[k])
      end
   end
   -- Kept off on every page, not only at the start. `open-spread` silences
   -- the folio package for the blank page it inserts with `nofoliothispage`,
   -- which the package honours by setting its switch to "once" and then,
   -- having skipped that page, to *on* — so from the next page the package
   -- would print a centred number of its own under the one this class sets.
   SILE.scratch.counters.folio.off = true
   return plain.newPage(self)
end

-- Declared here and defined below `style` and `face`, which they need and
-- which are locals further down the file. `endPage` and `registerCommands`
-- close over these names, so the names have to exist before they do — a Lua
-- upvalue is bound where the closure is written, not where it runs, so a
-- `local function` further down would be a nil global here.
local slot_content, set_line, restart_notes, carry_reference, close_stanza, title_lead_beside
-- `scratch` and the two anchor helpers, for the same reason: the chapter
-- and verse commands name a place in Scripture, and both are registered
-- above the state they read it from.
local scratch, anchor, destination, o_anchors, start_at, margin_number
-- The three an "auto" start measures with, for the same reason.
local opening_text, lines_left, lines_needed
-- And the style lookup, which the verse command reads its indent from.
local style

--- End the document — and, when it ends in front matter, square the front
-- matter off first.
--
-- The last page of the front matter is still in the typesetter here. It is
-- built, the count is made even with a blank page if it has to be — the
-- body's first page was set as a recto and must land on one — and the count
-- is written to the backend's log in a form the application reads back:
-- how many pages to move from the end of the file to its front, and how
-- many bookmarks to move with them.
function class:finish ()
   local s = SILE.scratch.biblecompose
   local front = s and s.in_front
   if front then
      -- The page the typesetter is on is the front matter's last and has
      -- not been counted: `plain.finish` ends it, and ends *only* it — an
      -- eject here would leave an empty page open for `finish` to output
      -- as a blank after everything. Measured: a fifth page, after the
      -- count was reported. So the count is read as one more than the
      -- pages already out, and a blank is added only when that makes an
      -- odd number — the blank is ended here, and the box on it is what
      -- `finish` then ends as the last page, with nothing on it.
      if ((s.front_pages or 0) + 1) % 2 == 1 then
         SILE.typesetter:leaveHmode()
         SILE.call("supereject")
         SILE.typesetter:leaveHmode()
         SILE.call("hbox")
      end
   end
   local result = plain.finish(self)
   if front then
      io.stderr:write(
         "\nbiblecompose-front-pages " .. tostring(s.front_pages or 0) .. " " .. tostring(s.front_marks or 0) .. "\n"
      )
   end
   return result
end

function class:endPage ()
   local o = self._bcopts
   -- A page left blank to open the next on the right side carries neither
   -- head nor folio: `open-spread` marks it, and the mark is for one page.
   local headers = SILE.scratch.headers
   local blank = headers and headers.skipthispage
   local s = SILE.scratch.biblecompose
   -- Where each book began, for the table of contents: the info nodes that
   -- landed on this page, with the number this page prints. Read here and
   -- not in `newPage`, which is where the package clears them.
   local began = SILE.scratch.info and SILE.scratch.info.thispage.toc
   if s and began then
      local counters = self.packages.counters
      local page = counters:formatCounter(SILE.scratch.counters.folio)
      s.toc = s.toc or {}
      for _, entry in ipairs(began) do
         s.toc[#s.toc + 1] = { name = entry.name, dest = entry.dest, page = page }
      end
   end
   if s and s.in_front then
      -- Counted, blank or not, because the application moves exactly this
      -- many pages from the end of the file to its front.
      s.front_pages = (s.front_pages or 0) + 1
   end
   if blank then
      headers.skipthispage = false
   elseif s and s.in_front then
      -- A page of front matter carries neither: a title page is not headed
      -- with its own title, and the copyright page is not numbered. The
      -- pages are counted and the count is simply not printed, which is what
      -- a bound book does; the body before them is numbered from 1.
   else
      -- Which side of the spread this page is. `twoside` answers by the
      -- folio's parity; page 1 is a recto, as in every bound book.
      local side = (self.oddPage and self:oddPage()) and "recto" or "verso"
      set_line(SILE.getFrame("runningHead"), {
         o[side .. "headerleft"], o[side .. "headercenter"], o[side .. "headerright"],
      }, "head")
      set_line(SILE.getFrame("folio"), {
         o[side .. "footerleft"], o[side .. "footercenter"], o[side .. "footerright"],
      }, "folio")
      -- A book's opening page has its title's rule; the head's would be a
      -- second one over it.
      page_rules(o, side == "recto", began and #began > 0 and o.titleornament == "underline")
      self:_set_column_notes()
   end
   -- The frame goes round every page that is not left blank, front matter
   -- included: a title page inside the book's frame is the same book.
   if not blank then
      page_frame(o)
   end
   -- **After the head, not before.** The head for this page is built from the
   -- references collected on it; this records the last of them so that the
   -- *next* page knows which verse it opens in the middle of. Doing it first
   -- would answer the next page's question on this one.
   carry_reference()
   return plain.endPage(self)
end

function class:registerCommands ()
   plain.registerCommands(self)

   -- chapterverse stores content[1] verbatim and later tostring()s it. Reached
   -- through \define, content[1] is a content node, not a string, so the
   -- running head renders "table: 0x55f…" instead of "1:14". Flattening to
   -- text at the boundary is the fix. NOTES.md F-9.
   local function flat (content)
      return { SU.ast.contentToString(content) }
   end

   -- Saving the number and printing it are separate, and only printing is
   -- optional: the running head's reference range is a different setting, and
   -- a page whose verse numbers are hidden still knows which verses are on it.
   self:registerCommand("bc:verse", function (options, content)
      -- The number is withheld, never the verse: `save-verse-number` still
      -- runs below, so a running head asking for the reference range on a page
      -- that starts at verse 1 still knows where it starts.
      -- Anchored whether or not the number is printed, for the same reason
      -- the chapter is: the anchor is where the verse *is*, and that does not
      -- depend on whether a reader can see its number.
      local s = scratch()
      -- A verse on a line of its own: the line before it is ended, ragged,
      -- and the paragraph goes on — no paragraph space, no indent. Not
      -- before a paragraph's first verse, which is at a line's start already.
      if self._bcopts.versestarts == "next_line" and (s.verses_in_paragraph or 0) > 0 then
         SILE.call("hfill")
         SILE.call("penalty", { penalty = -10000 })
         -- Indented, when the verse style says so: a verse set as a
         -- paragraph of its own, as the old reference Bibles set every one.
         local indent = style("verse").first_line_indent
         if indent then
            SILE.call("kern", { width = indent })
         end
      end
      s.verses_in_paragraph = (s.verses_in_paragraph or 0) + 1
      destination(anchor(s.code, s.chapter, options.start or options.n), "verse")
      -- With a dropped initial the opening is already marked — a superscript
      -- "1" wedged between the chapter's own line and a three-line letter is
      -- a second marker for the same place — so drop caps imply the setting.
      local first = (self._bcopts.hidefirstverse or self._bcopts.dropcaps)
         and tostring(options.start) == "1"
      if self._bcopts.versenumbers and not first then
         SILE.call("bc:verse-number", options, content)
      end
      SILE.call("save-verse-number", options, flat(content))
   end)

   self:registerCommand("bc:chapter", function (options, content)
      -- Where the chapter begins, for every chapter but a book's first: the
      -- book's own opening decides that one (see `book`).
      local s0 = scratch()
      s0.chapters_in_book = (s0.chapters_in_book or 0) + 1
      s0.after_verse_number = nil
      if s0.chapters_in_book > 1 then
         start_at(self._bcopts.chapterstarts)
      end
      -- Then, whatever the start said: the opening's verses have to fit in
      -- what is left of the column, or the chapter moves to the next one.
      -- A rule over every start, so a chapter set to continue never opens
      -- at the foot of a column with nothing under it. A book's first
      -- chapter is judged here too, where the verses it has to fit are
      -- known; after a start that moved to a fresh column the room is the
      -- whole column, and the rule finds nothing to do.
      local verses = tonumber(self._bcopts.startverses) or 0
      if verses > 0 then
         -- Ship every frame the queue already fills before asking what is
         -- left. A paragraph's end builds one frame at most, so after a long
         -- one the queue can still hold a column or more of lines bound for
         -- the frames after this one; counted against this column they made
         -- the room left negative, and a chapter that had room moved on and
         -- left the column before it half empty.
         local t = SILE.typesetter
         while t:buildPage() do
            t:initNextFrame()
         end
         local chars = opening_text(s0.book_items or {}, s0.book_index or 1, options.n, verses)
         -- The verses' lines, and one more for the number's own line or
         -- the first line the number sits in.
         local need = lines_needed(chars) + 1
         -- Not when the opening would not fit a whole column either — a
         -- verse that runs to a page by itself — since moving would gain
         -- nothing and leave a column empty.
         local whole = SILE.typesetter.frame:height():tonumber()
            / SILE.settings:get("document.baselineskip").height:tonumber()
         if need <= whole and lines_left() < need then
            start_at("next_column")
         end
      end
      SILE.call("save-chapter-number", options, flat(content))
      -- Outside the `chapternumbers` guard below, and that is the point:
      -- SCR-001 says hiding a number does not remove its anchor, and an
      -- edition set without chapter numbers is still navigable by chapter.
      local s = scratch()
      s.chapter = tostring(options.n or "")
      local dest = anchor(s.code, s.chapter)
      destination(dest, "chapter")
      if dest ~= "" and s.chapter ~= "" and o_anchors() ~= "none" then
         SILE.call("pdf:bookmark", {
            dest = dest,
            title = (scratch().book_title or s.code) .. " " .. s.chapter,
            level = 2,
         })
      end
      -- The restart happens whether or not the number is printed. Hiding
      -- chapter numbers is a decision about the page; where a note sequence
      -- begins again is a decision about the apparatus, and a reader-format
      -- edition that hides one still has chapters.
      restart_notes("per_chapter")
      if self._bcopts.chapternumbers then
         SILE.call("bc:chapter-number", options, content)
      end
   end)

   self:registerCommand("bc:book", function (options, content)
      SILE.call("save-book-title", options, flat(content))
   end)

   self:registerXmlCommands()
end

-- ---------------------------------------------------------------------------
-- The XML vocabulary — the other half of ADR-002's contract.
--
-- BibleCompose emits XML; SILE maps each element name to a command of the same
-- name; these are those commands. Scripture arrives as text nodes and never as
-- syntax, which is the whole reason the contract is XML rather than SIL.
--
-- Two things are deliberate here.
--
-- Whitespace between BLOCK elements is formatting in the emitted file, not
-- content, so block containers process only their element children. Inside a
-- paragraph every character is Scripture and is processed verbatim.
--
-- Appearance arrives in the document, as a `<styles>` block of resolved
-- values (P3.4). It used to be a table here; it is not any more, because
-- STY-001 makes it a publisher's to change and a table in this file is not.
-- The document still says *what* and this file still says *how* — but "how"
-- is now a lookup rather than a constant.
--
-- Values arrive as attributes and never as command fragments (ADR-002). A
-- style file travels with a project, by email, from a third party, and a
-- property that could carry `\command` would make one executable.
-- ---------------------------------------------------------------------------

--- This class's document-scoped state, created once.
--
-- `SILE.scratch` is where SILE keeps per-document state, and a second document
-- processed in the same process must not inherit the first one's appearance or
-- its book count.
--
-- One initialiser, because two is how the first version of this broke: the
-- style lookup created the table without `books`, so the guard that gives the
-- second and later books a page break compared a number with nil.
function scratch ()
   local s = SILE.scratch.biblecompose
   if not s then
      s = {}
      SILE.scratch.biblecompose = s
   end
   s.books = s.books or 0
   s.styles = s.styles or {}
   -- How many marks each apparatus has issued since it last restarted, and the
   -- references waiting to be set under the paragraph that called them.
   s.issued = s.issued or { note = 0, ref = 0 }
   s.pending_refs = s.pending_refs or {}
   s.altbooks = s.altbooks or {}
   -- Where in Scripture the typesetter currently is, for naming destinations.
   -- The book code is carried rather than looked up because a verse knows its
   -- own number and nothing else about where it sits.
   s.code = s.code or ""
   s.chapter = s.chapter or ""
   return s
end

--- The name of one place in the text (SCR-008).
---
--- `JHN.3.16` — the book code, the chapter, the verse; the form Paratext and
--- every reference parser already speak, so a link written against it later
--- needs nothing from this file. A chapter is `JHN.3` and a book is `JHN`,
--- which makes a prefix of a verse name the name of the thing containing it.
---
--- The book code and not the printed name: a name is a setting, translated,
--- and may hold a space; a code is three characters and is the same in every
--- edition of the same Scripture.
function anchor (...)
   local parts = { ... }
   local out = {}
   for _, part in ipairs(parts) do
      local text = tostring(part or "")
      if text ~= "" then
         out[#out + 1] = text
      end
   end
   return table.concat(out, ".")
end

--- Put a destination here, if there is anywhere to put it and anyone asked.
---
--- Guarded on the book code because a document may carry a book that never
--- declared one, and a destination named `.3.16` is worse than none: it
--- collides with every other book missing a code in the same document, and a
--- PDF with two destinations of one name resolves to whichever came last.
---
--- `depth` is what the caller is: `"chapter"` for a book or a chapter,
--- `"verse"` for a verse. A verse anchor is skipped unless it was asked for,
--- because it is the one that costs — 15% of the build and 14% of the file on
--- a 4,950-verse document, measured.
--- What the project asked for. A function because the class options are not
--- reachable until a document is being processed.
function o_anchors ()
   return SILE.documentState.documentClass._bcopts.anchors
end

function destination (name, depth)
   local want = SILE.documentState.documentClass._bcopts.anchors
   if want == "none" then
      return
   end
   if depth == "verse" and want ~= "verse" then
      return
   end
   if name and name ~= "" then
      SILE.call("pdf:destination", { name = name })
   end
end

--- The resolved styles, keyed by selector.
local function sheet ()
   return scratch().styles
end

--- One selector's properties, or an empty table.
--
-- Empty is a real answer and not a missing one: the built-in sheet leaves most
-- paragraph markers unstyled, meaning "renders as body text".
function style (selector)
   return sheet()[selector] or {}
end

--- The font attributes a style asks for, or nil when it asks for none.
--
-- `nil` rather than an empty table so a caller can skip the `\font` call
-- entirely — wrapping every run in a font switch that changes nothing costs a
-- shaper round trip per element.
local function face (s)
   local f = nil
   local function want (key, value)
      if value ~= nil then
         f = f or {}
         f[key] = value
      end
   end
   -- One or the other. A project font arrives as a path because fontconfig
   -- has never heard of it (FONT-003); anything else arrives as a family
   -- name, so its bold and italic remain reachable.
   want("filename", s.font_file)
   if s.font_file == nil then
      want("family", s.font_family)
   end
   want("size", s.font_size)
   want("weight", s.weight and tonumber(s.weight) or nil)
   -- Upright said as well as italic: a style set inside an italic run — a
   -- verse number in a line of poetry, a head on a page that breaks in one —
   -- would otherwise be italic because its surroundings are.
   if s.italic ~= nil then
      want("style", SU.boolean(s.italic, false) and "italic" or "normal")
   end
   if SU.boolean(s.smallcaps, false) then
      want("features", "+smcp")
   end
   return f
end

--- Run `body` with a style's font and ink applied, if it asks for either.
--
-- Both are wrapped rather than set, so they end where the element ends: a
-- red-letter `\wj` must not leave the rest of the verse red, and a heading in
-- a display face must not carry it into the paragraph beneath.
--
-- Colour inside the font call rather than outside it because the font switch
-- is what changes the shaping, and a colour that wrapped it would be a group
-- around a group for nothing.
--- The references `chapterverse` collected on the page being closed.
--
-- Empty rather than nil when there are none, so a caller can index it without
-- asking first. A page of front matter has no verse on it and that is an
-- ordinary thing for a page to be.
local function collected ()
   local info = SILE.scratch.info
   return (info and info.thispage and info.thispage.references) or {}
end

--- What is on this page, including the verse it opened in the middle of.
--
-- `chapterverse` records a reference where a verse *number* is typeset, so a
-- page wholly inside one long verse collects nothing at all — and the head
-- went blank on it. Measured on a book whose second verse ran to fourteen
-- pages: the first page read `1:1–1:2` and the thirteen after it read nothing,
-- which is the head saying a page has no Scripture on it while a reader is
-- looking at Scripture.
--
-- So the last reference of each page is carried into the next, and a page that
-- collects none reports the verse it is still in. That is what a reader
-- searching for 1:2 needs the head to say.
local function page_references ()
   local refs = collected()
   if #refs > 0 then
      return refs
   end
   local carried = scratch().carried
   return carried and { carried } or {}
end

--- Which book this page is in.
--
-- From the page's own references and not from `chapterverse`'s running book,
-- which is a different thing: the running value is whatever was most recently
-- *typeset*, and SILE sets material well ahead of outputting the page it lands
-- on. With two books in a document that showed as a first page carrying
-- Genesis and headed `John 1:1–1:5` — the head naming a book the reader cannot
-- see, which is worse than naming none.
--
-- Every reference carries the book it belongs to, because `save-verse-number`
-- records one at the moment the verse number is set. So the page's own
-- collection answers it, and the running value is only a fallback for a page
-- with no verse on it at all and none carried into it — front matter, where it
-- is the best guess available and cannot be wrong about a page of Scripture.
local function page_book ()
   local first = page_references()[1]
   if first and first.book then
      return tostring(first.book)
   end
   local running = SILE.scratch.chapterverse and SILE.scratch.chapterverse.book
   return running and tostring(running) or nil
end

--- Remember where this page ended, for the next one. See [`page_references`].
function carry_reference ()
   local refs = collected()
   if #refs > 0 then
      scratch().carried = refs[#refs]
   end
end

--- One reference, as `chapter:verse`.
--
-- **Never with the book name**, because the book name is its own head slot,
-- and this is written here rather than passed as `showbook=false` because that
-- argument does not work. Upstream's `first-reference` takes options and
-- discards them — `function (_, _)`, then `format-reference` with an empty
-- table, which defaults `showbook` to true. So the same argument was honoured
-- by `last-reference` and ignored by `first-reference`, and the default head
-- read `Mark        Mark 1:1–1:10`: the book twice, once from each end of the
-- line, which is the arrangement the six slots exist to let a publisher avoid.
--
-- Overriding `format-reference` does not help either: the class registers its
-- commands during `plain._init`, and `chapterverse` is loaded after that and
-- registers its own on top. Reading the collection directly has no ordering to
-- get wrong.
--- `chapter:verse`, or nothing for a page that has no reference.
local function reference_text (ref)
   if not (ref and ref.chapter) then
      return nil
   end
   return tostring(ref.chapter) .. ":" .. tostring(ref.verse)
end

--- What one field of a head or foot template reads on this page, or nil for
-- a field this page has nothing for. The names are the resolver's
-- `HEAD_FIELDS`, compared the way it compares them: lower-case, without
-- underscores.
local function field_value (name)
   local key = name:gsub("_", ""):lower()
   local s = scratch()
   local refs = page_references()
   local first, last = refs[1], refs[#refs]
   if key == "page" then
      -- Through the counters package rather than the raw value, so a project
      -- numbering its front matter in roman gets roman here too.
      local counters = SILE.documentState.documentClass.packages.counters
      return counters:formatCounter(SILE.scratch.counters.folio)
   elseif key == "book" then
      return page_book()
   elseif key == "title" then
      local o = SILE.documentState.documentClass._bcopts
      return (o.title and o.title ~= "") and o.title or nil
   elseif key == "altbook" then
      local book = page_book()
      local alt = book and s.altbooks[book]
      return (alt and alt ~= "") and alt or nil
   elseif key == "range" then
      if not first then
         return nil
      end
      -- A page holding one verse gets that verse, not `1:5–1:5`: a range
      -- whose ends are the same place is not a range.
      if last.chapter ~= first.chapter or last.verse ~= first.verse then
         return reference_text(first) .. "–" .. reference_text(last)
      end
      return reference_text(first)
   elseif key == "firstreference" then
      return reference_text(first)
   elseif key == "lastreference" then
      return reference_text(last)
   elseif key == "firstchapter" then
      return first and first.chapter and tostring(first.chapter) or nil
   elseif key == "firstverse" then
      return first and first.chapter and tostring(first.verse) or nil
   elseif key == "lastchapter" then
      return last and last.chapter and tostring(last.chapter) or nil
   elseif key == "lastverse" then
      return last and last.chapter and tostring(last.verse) or nil
   end
   return nil
end

--- The fields whose value is a number or a reference rather than a name.
--
-- **Each is set in a box of its own, because the head is one line and the
-- bidi algorithm reads it as one paragraph.** A reference has no direction of
-- its own — digits, a colon, a dash — so as text it takes one from its
-- neighbours, and in a book whose name is Arabic or Hebrew its neighbour is
-- the book name. After an Arabic letter the digits become Arabic numbers, the
-- dash between two of them resolves right to left, and the range was
-- reordered run by run: Romans 6:12–7:23 printed as `-6:127:23` and Nehemiah
-- 5:16–6:19 as `-5:16:19`, in every reader, because that is the order the
-- glyphs were placed in.
--
-- A box is shaped where it is made and is one object to the line it goes in:
-- the bidi pass sees a neutral, places it, and does not reach inside. So the
-- reference reads left to right, the direction both scripts write digits in,
-- and the book name beside it is still text and still set in its own
-- direction. The Unicode isolates (U+2068, U+2069) say the same thing in the
-- text and were tried first; the shaper sets each as a space glyph, and the
-- head's text layer read " 1 " where the page said "1".
local BOXED_FIELDS = {
   page = true,
   range = true,
   firstreference = true,
   lastreference = true,
   firstchapter = true,
   firstverse = true,
   lastchapter = true,
   lastverse = true,
}

--- What one slot puts on the page: its template, with each field replaced by
-- what it reads here.
--
-- Nothing at all for an empty template, and nothing for a template whose
-- fields *all* have nothing on this page — a page with no verse on it has no
-- reference range, and a head reading "–" or ":" would be worse than a head
-- reading nothing. A field with nothing among fields with something is simply
-- left out: "{Book} {Range}" on such a page reads the book alone. The
-- resolver has already refused a template that names no real field or leaves
-- a brace open, so this reads what it is given.
function slot_content (template)
   -- Runs of text, and boxed values between them, in template order.
   local pieces, text, any_field, any_value = {}, {}, false, false
   local function flush ()
      if #text > 0 then
         pieces[#pieces + 1] = { text = table.concat(text) }
         text = {}
      end
   end
   local i, n = 1, #template
   while i <= n do
      local c = template:sub(i, i)
      local following = template:sub(i + 1, i + 1)
      if (c == "{" or c == "}") and following == c then
         -- A doubled brace is a brace of the publisher's own.
         text[#text + 1] = c
         i = i + 2
      elseif c == "{" then
         local close = template:find("}", i, true)
         if not close then
            text[#text + 1] = template:sub(i)
            break
         end
         local name = template:sub(i + 1, close - 1)
         local v = field_value(name)
         any_field = true
         if v then
            any_value = true
            if BOXED_FIELDS[name:gsub("_", ""):lower()] then
               flush()
               pieces[#pieces + 1] = { text = v, boxed = true }
            else
               text[#text + 1] = v
            end
         end
         i = close + 1
      else
         text[#text + 1] = c
         i = i + 1
      end
   end
   flush()
   if any_field and not any_value then
      return
   end
   for _, piece in ipairs(pieces) do
      if piece.boxed then
         -- Without the head's letter spacing: the shaper splits a reference
         -- at its colon and dash, the spacing lands only inside the runs of
         -- figures between them, and "1:79" read "1:7 9".
         SILE.settings:temporarily(function ()
            SILE.settings:set("document.letterspaceglue", nil)
            SILE.call("hbox", {}, { piece.text })
         end)
      elseif piece.text ~= "" then
         -- A ◆ or a ▬ in a template is an ornament, not a letter: few faces
         -- a head is set in have either, and a design draws them in the
         -- ornament's ink rather than the head's — a small diamond, or a
         -- short thick bar before the passage.
         local rest = piece.text
         while rest ~= "" do
            local at, stop = rest:find("◆", 1, true)
            local bar_at, bar_stop = rest:find("▬", 1, true)
            local is_bar = bar_at and (not at or bar_at < at)
            if is_bar then
               at, stop = bar_at, bar_stop
            end
            if not at then
               SILE.typesetter:typeset(rest)
               break
            end
            if at > 1 then
               SILE.typesetter:typeset(rest:sub(1, at - 1))
            end
            local o = SILE.documentState.documentClass._bcopts
            local size = SILE.settings:get("font.size")
            SILE.call("color", { color = o.ornamentrulecolor or "#000000" }, function ()
               if is_bar then
                  local length, thick, lift = size * 2, size * 0.28, size * 0.36
                  SILE.typesetter:pushHbox({
                     width = SILE.types.length(length),
                     height = SILE.types.length(lift + thick / 2),
                     depth = SILE.types.length(0),
                     outputYourself = function (node, typesetter, _)
                        local x = typesetter.frame.state.cursorX
                        local y = typesetter.frame.state.cursorY
                        SILE.outputter:drawRule(x, y - lift - thick / 2, length, thick)
                        typesetter.frame:advanceWritingDirection(node.width)
                     end,
                  })
                  -- As much room after it as the design leaves.
                  SILE.call("kern", { width = size * 0.9 .. "pt" })
                  return
               end
               SILE.call("font", { family = "DejaVu Serif", size = size * 0.7 .. "pt", weight = 400, style = "normal" }, function ()
                  SILE.settings:temporarily(function ()
                     SILE.settings:set("document.letterspaceglue", nil)
                     SILE.typesetter:typeset("◆")
                  end)
               end)
            end)
            rest = rest:sub(stop + 1)
         end
      end
   end
end

--- `body` with every run of text it sets in capitals, as the language
--- writes them — ICU's casing, not ASCII's, so a dotted i stays one.
local function in_capitals (body)
   local icu = require("justenoughicu")
   local t = SILE.typesetter
   local own = rawget(t, "typeset")
   t.typeset = function (self, text)
      local lang = SILE.settings:get("document.language") or "en"
      return getmetatable(self).__index.typeset(self, icu.case(text, lang, "upper"))
   end
   local ok, err = pcall(body)
   t.typeset = own
   if not ok then
      error(err, 0)
   end
end

--- Whether `text` is in a script whose letters join when shaped: from
--- Hebrew (U+0590) on, outside the punctuation, letterlike and symbol
--- blocks (U+2000–U+2BFF) and the presentation forms Latin uses.
local function joining_script (text)
   for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
      local cp = SU.codepoint(ch)
      if cp >= 0x0590 and not (cp >= 0x2000 and cp <= 0x2BFF) and not (cp >= 0xFB00 and cp <= 0xFB06) then
         return true
      end
   end
   return false
end

--- SILE's fallback shaper, made to keep words whole.
--
-- Upstream's shaper switches face glyph by glyph and stitches the runs back
-- together by offset, and with more than one run in a token the offsets go
-- wrong: a Tamil heading in Cinzel, "சிருஷ்டிப்பின் வரலாறு", came out with its
-- second word set inside its first. A glyph at a time is also wrong for a
-- script whose letters combine — a vowel sign shaped apart from its
-- consonant is not the syllable they make together.
--
-- So a token is shaped in the style's own face, and when that face cannot
-- draw all of a word, the whole word is shaped again in the first fallback
-- that can. Spaces stay in the style's face. Each run of one face then
-- becomes nodes with its indexes counted from the run's own start, which is
-- what the node maker measures them against.
--
-- And a run in a script whose letters join is not letter-spaced: SILE spaces
-- letters by setting each glyph as a word of its own, which takes a vowel
-- sign off its consonant. The spacing a template gives its display capitals
-- is for those capitals.
local function word_by_word_fallback (shaper)
   local base = shaper._base
   local function missing (items)
      for _, item in ipairs(items) do
         if item.gid == 0 or item.name == ".notdef" or item.name == ".null" then
            return true
         end
      end
      return false
   end
   shaper.shapeToken = function (self, text, options)
      local whole = base.shapeToken(self, text, options)
      local fallbacks = self:dumpFallbacks()
      local out = {}
      if #fallbacks == 0 or not missing(whole) then
         for _, item in ipairs(whole) do
            local c = pl.tablex.copy(item)
            c.fontOptions = options
            out[#out + 1] = c
         end
         return out
      end
      local pos = 1
      while pos <= #text do
         local s, e = text:find("^%s+", pos)
         local space = s ~= nil
         if not space then
            s, e = text:find("^[^%s]+", pos)
         end
         local piece = text:sub(s, e)
         local items, used = base.shapeToken(self, piece, options), options
         if not space and missing(items) then
            for _, font in ipairs(fallbacks) do
               local tried = pl.tablex.merge(options, font, true)
               tried.size = SILE.types.measurement(tried.size):tonumber()
               local shaped = base.shapeToken(self, piece, tried)
               if not missing(shaped) then
                  items, used = shaped, tried
                  break
               end
            end
         end
         for _, item in ipairs(items) do
            local c = pl.tablex.copy(item)
            c.index = c.index + (s - 1)
            c.fontOptions = used
            out[#out + 1] = c
         end
         pos = e + 1
      end
      return out
   end
   shaper.createNnodes = function (self, token, options)
      options.tracking = SILE.settings:get("shaper.tracking")
      local items = self:shapeToken(token, options)
      if #items < 1 then
         return {}
      end
      SILE.languageSupport.loadLanguage(options.language)
      local nodeMaker = SILE.nodeMakers[options.language] or SILE.nodeMakers.unicode
      local runs = {}
      for _, item in ipairs(items) do
         local run = runs[#runs]
         if not run or run.options ~= item.fontOptions then
            run = { options = item.fontOptions, items = {}, from = item.index, text = "" }
            runs[#runs + 1] = run
         end
         item.index = item.index - run.from
         run.items[#run.items + 1] = item
         run.text = run.text .. item.text
      end
      local nodes = {}
      for _, run in ipairs(runs) do
         -- An italic asked of a family that has none — the regular is
         -- what fontconfig gives for it — leans. Decided here, from the
         -- run's own font, because a paragraph is shaped when it ends,
         -- long after the font command that set the italic has closed.
         local o = run.options
         local slant = 0
         if (o.style or ""):lower() == "italic" and o.family and NO_ITALIC[o.family] then
            slant = SLANT
         end
         local function make ()
            for node in nodeMaker(run.options):iterator(run.items, run.text) do
               if slant ~= 0 and node.is_nnode then
                  -- Leaning from where it starts on the baseline, as it is
                  -- drawn: a missing italic, slanted from the regular.
                  local draw = node.outputYourself
                  node.outputYourself = function (self_, typesetter, line)
                     -- A measurement, or a plain number where a margin
                     -- number has set the cursor itself.
                     local function at (v)
                        return type(v) == "number" and v or v:tonumber()
                     end
                     local state = typesetter.frame.state
                     sheared(at(state.cursorX), at(state.cursorY), slant, function ()
                        draw(self_, typesetter, line)
                     end)
                  end
               end
               nodes[#nodes + 1] = node
            end
         end
         if SILE.settings:get("document.letterspaceglue") and joining_script(run.text) then
            SILE.settings:temporarily(function ()
               SILE.settings:set("document.letterspaceglue", nil)
               make()
            end)
         else
            make()
         end
      end
      return nodes
   end
end

--- `body` in the capitals and letter spacing a style asks for, if any.
local function lettered (s, body)
   local inner = body
   if SU.boolean(s.uppercase, false) then
      local cased = inner
      inner = function ()
         in_capitals(cased)
      end
   end
   if s.letter_spacing then
      local spaced = inner
      inner = function ()
         SILE.settings:temporarily(function ()
            SILE.settings:set("document.letterspaceglue", SILE.types.node.glue(s.letter_spacing))
            spaced()
         end)
      end
   end
   return inner
end

--- Set one line of three slots into a frame.
--
-- `\hfill` between the parts is what makes three slots out of one line: the
-- left one starts at the margin, the right one ends at it, and the middle one
-- lands between them wherever they leave it. An empty slot contributes
-- nothing but its glue, so two empties and a centre still centre.
function set_line (frame, slots, selector)
   if not frame then
      return
   end
   local anything = false
   for _, slot in ipairs(slots) do
      if slot ~= "" then
         anything = true
      end
   end
   if not anything then
      return
   end

   SILE.typesetNaturally(frame, function ()
      SILE.settings:set("current.parindent", SILE.types.node.glue())
      SILE.settings:set("document.lskip", SILE.types.node.glue())
      SILE.settings:set("document.rskip", SILE.types.node.glue())
      SILE.settings:set("typesetter.parfillskip", SILE.types.node.glue())
      -- Nor the body's hanging indent. A drop cap's hang lasts until its
      -- paragraph is ended, and SILE clears it only after the page that
      -- paragraph's end finished has been output: a page ending there had
      -- its head and foot set under the hang, the left slot pushed in by
      -- the width of the drop cap. Inside `typesetNaturally`'s own
      -- `temporarily`, so the body's hang is back when this is done.
      SILE.settings:set("current.hangIndent", nil)
      SILE.settings:set("linebreak.hangIndent", nil)
      SILE.settings:set("current.hangAfter", nil)
      SILE.settings:set("linebreak.hangAfter", nil)
      -- Each line in its own style — the head in `head`, the foot in
      -- `folio` — and in its colour as well as its face: a rubricated head
      -- is red.
      local s = style(selector or "head")
      local o = SILE.documentState.documentClass._bcopts
      -- A short rule either side of the foot's middle slot, on the middle
      -- of its figures, when the edition asks for them and the slot has
      -- something in it.
      local flanked = selector == "folio" and o.foliorules and slots[2] ~= ""
      local function flank ()
         local size = SILE.settings:get("font.size")
         local length, thick = size * 2.4, 0.5
         local lift = size * 0.33
         SILE.call("color", { color = o.footerrulecolor or "#000000" }, function ()
            SILE.typesetter:pushHbox({
               width = SILE.types.length(length),
               height = SILE.types.length(lift + thick),
               depth = SILE.types.length(0),
               outputYourself = function (node, typesetter, _)
                  local x = typesetter.frame.state.cursorX
                  local y = typesetter.frame.state.cursorY
                  SILE.outputter:drawRule(x, y - lift - thick / 2, length, thick)
                  typesetter.frame:advanceWritingDirection(node.width)
               end,
            })
         end)
      end
      local function line ()
         for i, slot in ipairs(slots) do
            if i > 1 then
               SILE.call("hfill")
            end
            if i == 2 and flanked then
               local gap = SILE.settings:get("font.size") * 0.9 .. "pt"
               flank()
               SILE.call("kern", { width = gap })
               slot_content(slot)
               SILE.call("kern", { width = gap })
               flank()
            else
               slot_content(slot)
            end
         end
      end
      line = lettered(s, line)
      -- Upright and regular unless the style says otherwise: the page can
      -- end inside an italic line of poetry or a bold heading, and the head
      -- is set while that line's font is still the current one.
      local f = face(s) or {}
      f.style = f.style or "normal"
      f.weight = f.weight or 400
      SILE.call("font", f, function ()
         if s.color then
            SILE.call("color", { color = s.color }, line)
         else
            line()
         end
      end)
      SILE.call("par")
   end)
end


--- A thickness option as points; zero, absent or unreadable is no rule.
local function thickness (value)
   if not value or value == "" then
      return 0
   end
   local ok, m = pcall(SILE.types.measurement, value)
   if not ok then
      return 0
   end
   return m:tonumber()
end

--- Draw `body`'s rules in `ink`, or the page's rule ink without one.
local function in_rule_ink (o, body, ink)
   local ok, color = pcall(SILE.types.color, ink or o.rulecolor or "#000000")
   if ok and color then
      SILE.outputter:pushColor(color)
      body()
      SILE.outputter:popColor()
   else
      body()
   end
end

--- The text block's edges on this page: left, right, top and bottom, in
--- points from the page's top left. The bottom is the note area's, which is
--- fixed, so a page with notes and one without put the foot rule in one place.
local function text_block ()
   local a = SILE.getFrame("contentA")
   -- Looked up in the table rather than through `getFrame`, which warns
   -- about a frame a one-column page never had.
   local b = SILE.frames.contentB
   local ok = b ~= nil
   local right = (ok and b) and b:right():tonumber() or a:right():tonumber()
   local notes = SILE.getFrame("footnotes")
   local bottom = notes and notes:bottom():tonumber() or a:bottom():tonumber()
   return a:left():tonumber(), right, a:top():tonumber(), bottom
end

--- The rules a body page carries: under the head, over the foot, down the
--- gutter, and the note lines in the outer margin.
--
-- Drawn at the end of the page, when every frame's place is final, straight
-- to the outputter. They are furniture: nothing typeset moves to make room
-- for them, and the gaps the settings already give the head and the foot are
-- where they go.
function page_rules (o, recto, opening)
   local left, right, top, bottom = text_block()
   local width = right - left

   -- The head's rule its gap above the text block, never above the head's
   -- own frame; the foot's its gap below the text block, never below the
   -- foot line's top.
   local head = thickness(o.headerrule)
   local frame = SILE.getFrame("runningHead")
   if head > 0 and frame and not opening then
      local htop = frame:top():tonumber()
      -- The head's own foot, which is where the text block begins on every
      -- page but one opening a book in two columns, where the title spans
      -- the columns and the text starts below it.
      local textop = frame:bottom():tonumber()
      local y = math.max(htop, textop - thickness(o.headerrulegap) - head)
      in_rule_ink(o, function ()
         SILE.outputter:drawRule(left, y, width, head)
      end, o.headerrulecolor)
   end

   local foot = thickness(o.footerrule)
   local folio = SILE.getFrame("folio")
   if foot > 0 and folio then
      local ftop = folio:top():tonumber()
      local y = math.min(ftop - foot, bottom + thickness(o.footerrulegap))
      in_rule_ink(o, function ()
         SILE.outputter:drawRule(left, y, width, foot)
      end, o.footerrulecolor)
   end

   local gutter_rule = thickness(o.columnrule)
   local gutter = SILE.frames.gutter
   local ok = gutter ~= nil
   if gutter_rule > 0 and ok and gutter and (o.columns or 1) >= 2 then
      local a = SILE.getFrame("contentA")
      local y1, y2 = a:top():tonumber(), a:bottom():tonumber()
      -- Down the middle of the gutter; or, with a centre column there, one
      -- down each side of it.
      local xs = { (gutter:left():tonumber() + gutter:right():tonumber()) / 2 }
      local notes = SILE.frames.notecolumn
      if notes and note_column_width(o) > 0 then
         xs = {
            notes:left():tonumber() - NOTE_COLUMN_INSET,
            notes:right():tonumber() + NOTE_COLUMN_INSET,
         }
      end
      in_rule_ink(o, function ()
         for _, x in ipairs(xs) do
            SILE.outputter:drawRule(x - gutter_rule / 2, y1, gutter_rule, y2 - y1)
         end
      end, o.columnrulecolor)
   end

   in_rule_ink(o, function ()
      if o.notelines then
         -- From the column's outer edge, a gap out, to a gap short of the
         -- frame or the trim; from the top of the text block to its foot.
         local paper = SILE.documentState.paperSize[1]
         local gap = 10
         local start, stop = gap, paper - gap
         if o.frame == "single" or o.frame == "double" or o.frame == "thick_thin" then
            local inset = thickness(o.frameinset)
            start, stop = inset + gap, paper - inset - gap
         end
         local x1, x2
         if recto then
            x1, x2 = right + gap, stop
         else
            x1, x2 = start, left - gap
         end
         local spacing = thickness(o.notelinespacing)
         if spacing > 2 and x2 - x1 > 12 then
            local y = top + spacing
            while y <= bottom do
               SILE.outputter:drawRule(x1, y, x2 - x1, 0.4)
               y = y + spacing
            end
         end
      end
   end)
end

--- A frame round the page, inside the trim: one rule, or two a little apart.
function page_frame (o)
   if o.frame ~= "single" and o.frame ~= "double" and o.frame ~= "thick_thin" then
      return
   end
   local w = thickness(o.framewidth)
   if w <= 0 then
      return
   end
   local inset = thickness(o.frameinset)
   local pw, ph = SILE.documentState.paperSize[1], SILE.documentState.paperSize[2]
   local function box (x, y, width, height, w)
      SILE.outputter:drawRule(x, y, width, w)
      SILE.outputter:drawRule(x, y + height - w, width, w)
      SILE.outputter:drawRule(x, y, w, height)
      SILE.outputter:drawRule(x + width - w, y, w, height)
   end
   in_rule_ink(o, function ()
      box(inset, inset, pw - 2 * inset, ph - 2 * inset, w)
      if o.frame == "double" then
         local gap = w * 2 + 2
         box(inset + gap, inset + gap, pw - 2 * (inset + gap), ph - 2 * (inset + gap), w)
      elseif o.frame == "thick_thin" then
         -- The heavy rule outside, one of half its weight inside it, and
         -- the space between them a little more than twice the heavy one.
         local gap = w + math.max(2, w * 2.5)
         box(inset + gap, inset + gap, pw - 2 * (inset + gap), ph - 2 * (inset + gap), w / 2)
      end
   end)
end

local function styled (selector, body)
   local s = style(selector)
   local f = face(s)

   local inner = body
   if s.color then
      inner = function ()
         SILE.call("color", { color = s.color }, body)
      end
   end
   inner = lettered(s, inner)

   if f then
      SILE.call("font", f, inner)
   else
      inner()
   end
end

--- The alignment a style asks for, as the command that produces it.
--
-- Justified is SILE's own default for a paragraph, so it is the absence of a
-- command rather than one of its own.
local ALIGNMENT = {
   center = "center",
   end_ = "raggedleft",
   start = "raggedright",
}

local function alignment (s)
   -- A project set ragged overrides nothing a style says about centring: a
   -- centred line is still centred, and only the ones that would have been
   -- justified become ragged.
   if s.align == nil and not SILE.documentState.documentClass._bcopts.justify then
      return ALIGNMENT.start
   end
   if s.align == "center" then
      return ALIGNMENT.center
   elseif s.align == "end" then
      return ALIGNMENT.end_
   elseif s.align == "start" then
      return ALIGNMENT.start
   end
   return nil
end

--- Characters of everything from chapter `n`'s anchor to its first
-- `verses` verses, which is what an "auto" start has to find room for.
--
-- Read from the book's children, starting at the one the anchor is in
-- (`from`) and going on through the ones after it: the anchor sits in a
-- heading when a heading follows `\c`, and in a label paragraph when the
-- translation writes `\cl`, and in both the verses are in the paragraphs
-- after — which is exactly the case that left a chapter's heading alone at
-- the foot of a page, with no verse under it, when only its own paragraph
-- was read. The heading's and the label's own words count: they take lines.
function opening_text (items, from, n, verses)
   local chars, seen, started, done = 0, 0, false, false
   local function walk (list)
      for _, item in ipairs(list) do
         if done then
            return
         end
         if type(item) == "string" then
            if started then
               -- Characters, not bytes: a Tamil syllable is several bytes
               -- and one or two glyphs wide.
               chars = chars + #(item:gsub("[\128-\191]", ""))
            end
         elseif type(item) == "table" then
            if item.command == "chapter" then
               if started then
                  -- The next chapter: this one had fewer verses than asked.
                  done = true
                  return
               end
               started = tostring(item.options and item.options.n) == tostring(n)
            elseif item.command == "note" or item.command == "xref" then
               -- Set at the foot, not on the line.
            else
               if item.command == "verse" and started then
                  seen = seen + 1
                  if seen > verses then
                     done = true
                     return
                  end
               end
               walk(item)
            end
         end
      end
   end
   for i = from, #items do
      if done then
         break
      end
      if type(items[i]) == "table" then
         walk({ items[i] })
      end
   end
   return chars
end

--- Lines left in the current frame: its target length — the frame less
-- what the notes on this page have taken — less what is queued for it.
function lines_left ()
   local used = 0
   for _, node in ipairs(SILE.typesetter.state.outputQueue) do
      if node.height then
         used = used + node.height:tonumber() + (node.depth and node.depth:tonumber() or 0)
      end
   end
   local leading = SILE.settings:get("document.baselineskip").height:tonumber()
   local target = SILE.typesetter:getTargetLength()
   target = type(target) == "number" and target or target:tonumber()
   return (target - used) / leading
end

--- Lines a run of `chars` characters takes at the body size in this frame:
-- an estimate, a character taken as half an em, which is what a Latin text
-- averages and what a syllabic script does not fall far from.
function lines_needed (chars)
   local size = SILE.settings:get("font.size")
   local measure = SILE.typesetter.frame:width():tonumber()
   local per_line = math.max(1, measure / (0.5 * size))
   return math.ceil(chars / per_line)
end

--- Set a number in the margin, level with the line it is pushed on.
--
-- A box of no width on the line, whose output draws the number outside
-- the column: to the left of the column's left edge, or to the right of
-- its right, `margingap` away, on the line's own baseline. The number is
-- shaped now, in its style, and only drawn later — so the line's layout
-- is not disturbed, and the number lands wherever the line does.
--
-- **Several numbers on one line share the margin, in order.** When a line
-- holds more than one — three short verses, a chapter number and its
-- verse 1 — the first to be drawn draws them all, side by side and in the
-- order they were set, and the others draw nothing: a margin that showed
-- only one would lose a verse, and one that drew each where it stood would
-- pile them on one spot.
function margin_number (placement, selector, content)
   local hbox = SILE.typesetter:makeHbox(function ()
      styled(selector, function ()
         SILE.process(content)
      end)
   end)
   local o = SILE.documentState.documentClass._bcopts
   local gap = SILE.types.measurement(o.margingap or "4pt"):tonumber()
   local between = SILE.settings:get("font.size") * 0.3
   SILE.typesetter:pushHbox({
      width = SILE.types.length(0),
      height = SILE.types.length(0),
      depth = SILE.types.length(0),
      value = { margin = placement, glyphs = hbox },
      outputYourself = function (node, typesetter, line)
         -- Every number bound for this margin on this line, in order.
         local group = {}
         for _, other in ipairs(line.nodes or {}) do
            if other.value and other.value.margin == placement then
               group[#group + 1] = other
            end
         end
         if group[1] ~= node then
            return
         end
         local total = 0
         for i, member in ipairs(group) do
            total = total + member.value.glyphs.width:tonumber()
            if i > 1 then
               total = total + between
            end
         end
         local frame = typesetter.frame
         local x
         if placement == "left_margin" then
            x = frame:left():tonumber() - gap - total
         else
            x = frame:right():tonumber() + gap
         end
         local saved = frame.state.cursorX
         frame.state.cursorX = x
         for i, member in ipairs(group) do
            if i > 1 then
               frame:advanceWritingDirection(between)
            end
            member.value.glyphs:outputYourself(typesetter, line)
         end
         frame.state.cursorX = saved
      end,
   })
end

-- ---------------------------------------------------------------------------
-- Quotation hang (`quotehang`, `quotegap`).
--
-- A quotation that begins mid-line and runs on can have the lines after it
-- indented to its opening mark, so the speech stands as a block in the
-- paragraph, and a quotation inside it indents further. Where the mark
-- falls depends on how the line before was broken, and how a line is broken
-- depends on its width — so the paragraph is broken once as prose to find
-- the marks, the shape that puts is fed back through SILE's `parShape`, and
-- it is broken again, until the shape stops changing (four passes at most;
-- two is the rule).

local function utf8_chars (text)
   local out = {}
   for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
      out[#out + 1] = ch
   end
   return out
end

-- Each opener and the mark that closes it. Straight quotes close what
-- they opened; an apostrophe inside a word is neither.
local QUOTE_PAIRS = {
   ["“"] = "”",
   ["‘"] = "’",
   ["«"] = "»",
   ["‹"] = "›",
   ["„"] = "“",
   ['"'] = '"',
   ["'"] = "'",
}
local QUOTE_CLOSERS = { ["”"] = true, ["’"] = true, ["»"] = true, ["›"] = true, ['"'] = true, ["'"] = true }

local function wordish (ch)
   return ch ~= nil and ch ~= "" and not ch:match("^[%s%p]$")
end

--- Whether `ch`, between `prev` and `nxt`, opens or closes a quotation,
-- given the quotations open so far: "open", "close" or nil.
local function quote_role (ch, prev, nxt, stack)
   local inside_word = wordish(prev) and wordish(nxt)
   if inside_word then
      return nil
   end
   local top = stack[#stack]
   if QUOTE_CLOSERS[ch] and top and top.closer == ch then
      return "close"
   end
   if QUOTE_PAIRS[ch] and not wordish(prev) then
      return "open"
   end
   return nil
end

--- A node's width on a line set at `ratio`.
local function set_width (node, ratio)
   if node.is_glue then
      -- Worked out here rather than through `SU.rationWidth`, which adds
      -- the stretch into the length it is handed — the glue's own — and
      -- so would widen the space a little more each time it was measured.
      local width = node.width
      local set = width.length:tonumber()
      if ratio and ratio > 0 then
         set = set + width.stretch:tonumber() * ratio
      elseif ratio and ratio < 0 then
         set = set + width.shrink:tonumber() * ratio
      end
      return set
   elseif node.is_discretionary or node.is_penalty then
      -- A penalty's `width` is its penalty, not a width.
      return 0
   elseif node.width then
      return SILE.types.length(node.width):tonumber()
   end
   return 0
end

--- The indent each line of a broken paragraph should carry, read off the
-- lines as they are: `shape[n]` for line `n`, and `shape.tail` for any
-- line after the last. `shape` is the shape the lines were broken with,
-- which is where their own indents came from.
local function quote_shape (lines, shape, mode, gap)
   local out = {}
   local stack = {}
   local current = 0
   for n, line in ipairs(lines) do
      out[n] = current
      local x = shape[n] or shape.tail or 0
      local skipped_lskip = false
      for _, node in ipairs(line.nodes or {}) do
         local w = set_width(node, line.ratio)
         if node.is_glue and not skipped_lskip then
            -- The line's left skip — the first glue, after the paragraph's
            -- own zero box — carries the indent already counted.
            w = 0
            skipped_lskip = true
         end
         if node.is_nnode and node.text then
            local chars = utf8_chars(node.text)
            local per = #chars > 0 and w / #chars or 0
            for i, ch in ipairs(chars) do
               local role = quote_role(ch, chars[i - 1], chars[i + 1], stack)
               if role == "open" then
                  local mark_x = x + per * (i - 1)
                  local align = mode == "after_quote" and mark_x + per or mark_x
                  stack[#stack + 1] = { closer = QUOTE_PAIRS[ch], indent = align + gap * (#stack + 1) }
                  current = stack[#stack].indent
               elseif role == "close" then
                  stack[#stack] = nil
                  current = stack[#stack] and stack[#stack].indent or 0
               end
            end
         end
         x = x + w
      end
   end
   out.tail = current
   return out
end

local function same_shape (a, b, count)
   for n = 1, count do
      if math.abs((a[n] or a.tail or 0) - (b[n] or b.tail or 0)) > 0.05 then
         return false
      end
   end
   return math.abs((a.tail or 0) - (b.tail or 0)) <= 0.05
end

--- Move a line to a new indent: its left skip is replaced — replaced, not
-- widened, since a line with no hang shares one skip with every other —
-- and the line is justified again to the same measure, so the change of
-- indent comes out of the line's own glue.
local function move_line (typesetter, line, breakWidth, delta)
   for i, node in ipairs(line.nodes) do
      if node.is_glue and node.value == "margin" then
         local was = node.width
         local glue = SILE.types.node.glue({
            width = SILE.types.length(was.length:tonumber() + delta, was.stretch, was.shrink),
         })
         glue.value = "margin"
         line.nodes[i] = glue
         break
      end
   end
   line.ratio = typesetter:computeLineRatio(breakWidth, line.nodes)
end

--- End the line before each quotation that begins a word, and indent the
-- quotation's own line `indent` per level. In place, since the list is the
-- typesetter's own and the lines are cut from it.
--
-- Only before a quotation with words before it in the paragraph: a verse
-- that opens with a quotation would otherwise leave its number alone on a
-- line, and a number is not a word.
local function break_before_quotes (nodelist, indent)
   local out = {}
   local stack = {}
   local prev = nil
   local words = 0
   for _, node in ipairs(nodelist) do
      if node.is_nnode and node.text then
         local chars = utf8_chars(node.text)
         if quote_role(chars[1], prev, chars[2], stack) == "open" and words > 0 then
            out[#out + 1] = SILE.types.node.hfillglue()
            out[#out + 1] = SILE.types.node.penalty({ penalty = -10000 })
            local depth = #stack + 1
            if indent * depth > 0 then
               out[#out + 1] = SILE.types.node.kern(indent * depth)
            end
         end
         for i, ch in ipairs(chars) do
            local role = quote_role(ch, chars[i - 1] or prev, chars[i + 1], stack)
            if role == "open" then
               stack[#stack + 1] = { closer = QUOTE_PAIRS[ch] }
            elseif role == "close" then
               stack[#stack] = nil
            end
         end
         if node.text:match("%a") or node.text:match("[\194-\244]") then
            words = words + 1
         end
         prev = chars[#chars]
      elseif node.is_glue then
         prev = " "
      end
      out[#out + 1] = node
   end
   for i = #nodelist, 1, -1 do
      nodelist[i] = nil
   end
   for i, node in ipairs(out) do
      nodelist[i] = node
   end
end

--- Break a paragraph with its quotations hung. Replaces the typesetter's
-- `breakIntoLines` while `quotehang` or `quotestart` asks for it.
--
-- Twice through the line-breaker, then settled by hand. The first break is
-- as prose, to find where the marks fall; the second breaks to the shape
-- that gives. But a line's own justification moves with what follows it —
-- the breaker weighs the whole paragraph — so the marks move too, by a few
-- points, and a third break would move them again. So the lines the second
-- break made are kept, and each is moved to where its mark now is and
-- justified again to the same measure: a change of a few points in the
-- indent comes out of the line's glue, and the marks it moves settle in a
-- few rounds.
function quote_hang_lines (typesetter, nodelist, breakWidth, plain)
   local o = SILE.documentState.documentClass._bcopts
   local mode = o.quotehang
   local gap = SILE.types.measurement(o.quotegap or "0pt"):tonumber()
   typesetter:shapeAllNodes(nodelist)
   if o.quotestart == "new_line" then
      break_before_quotes(nodelist, SILE.types.measurement(o.quoteindent or "12pt"):tonumber())
   end
   if mode == "off" then
      return plain(typesetter, nodelist, breakWidth)
   end

   local function unmark ()
      -- A discretionary marked as a line's end on one break must not stay
      -- marked on the next, where it may fall mid-line.
      for _, node in ipairs(nodelist) do
         if node.is_discretionary then
            node.used = false
         end
      end
   end

   -- As prose, to find the marks.
   unmark()
   local lines = typesetter:breakpointsToLines(SILE.linebreak:doBreak(nodelist, breakWidth))
   local shape = quote_shape(lines, { tail = 0 }, mode, gap)
   local hangs = false
   for n = 1, #lines do
      if (shape[n] or 0) > 0.05 then
         hangs = true
      end
   end
   if not hangs then
      return lines
   end

   -- To that shape.
   unmark()
   local breakpoints
   SILE.settings:temporarily(function ()
      SILE.settings:set("linebreak.parShape", true)
      local saved = SILE.linebreak.parShape
      SILE.linebreak.parShape = function (_, n)
         return shape[n] or shape.tail or 0, nil, 0
      end
      breakpoints = SILE.linebreak:doBreak(nodelist, breakWidth)
      SILE.linebreak.parShape = saved
   end)
   lines = typesetter:breakpointsToLines(breakpoints)
   local indents = { tail = 0 }
   for n = 1, #lines do
      indents[n] = shape[n] or shape.tail or 0
   end

   -- Settled on the marks as they now fall.
   for _ = 1, 8 do
      local want = quote_shape(lines, indents, mode, gap)
      local moved = false
      for n, line in ipairs(lines) do
         local delta = (want[n] or want.tail or 0) - indents[n]
         if math.abs(delta) > 0.05 then
            move_line(typesetter, line, breakWidth, delta)
            indents[n] = indents[n] + delta
            moved = true
         end
      end
      if not moved then
         break
      end
   end
   return lines or plain(typesetter, nodelist, breakWidth)
end

--- Begin where a `book_starts` or `chapter_starts` setting says.
--
-- A page of a side, with a blank page (no head, no folio) in between when
-- the side needs it: `twoside`'s `open-spread` does the measuring, since it
-- cannot know which page comes next without ejecting and looking; `double`
-- asks it for at least one blank page. A column: a forced break, which in
-- two columns moves to the next frame — not `\eject`, which is built on
-- `\break`, and `\break` here is USFM's `\b`, a blank line — and in one
-- column, where there is no next frame, a `supereject`. Nothing at all for
-- "continuous".
function start_at (where)
   if where == nil or where == "continuous" then
      return
   end
   SILE.typesetter:leaveHmode()
   if where == "next_column" then
      SILE.call("vfill")
      if tonumber(SILE.documentState.documentClass._bcopts.columns) == 1 then
         SILE.call("penalty", { penalty = -20000 })
      else
         SILE.call("penalty", { penalty = -10000 })
      end
   elseif where == "left_page" then
      SILE.call("open-spread", { double = false, odd = false, blank = true })
   elseif where == "right_page" then
      SILE.call("open-spread", { double = false, odd = true, blank = true })
   elseif where == "blank_left_page" then
      SILE.call("open-spread", { double = true, odd = false, blank = true })
   elseif where == "blank_right_page" then
      SILE.call("open-spread", { double = true, odd = true, blank = true })
   elseif where == "blank_next_page" then
      -- The next page, left blank, and the one after it. The page needs a
      -- box on it to exist at all, which is what `open-spread` does too.
      SILE.call("supereject")
      SILE.typesetter:leaveHmode()
      SILE.call("hbox")
      SILE.typesetter:leaveHmode()
      SILE.scratch.headers = SILE.scratch.headers or {}
      SILE.scratch.headers.skipthispage = true
      SILE.call("supereject")
      SILE.typesetter:leaveHmode()
   else
      SILE.call("supereject")
   end
end

--- Set `body` as the first thing in its paragraph, though it is not.
--
-- The chapter's anchor — and, for an initial, the verse's — comes before it:
-- a PDF destination and the running head's note of where the verse is. Those
-- open the paragraph: SILE's `newPar` runs on the first node, pushes the
-- paragraph indent, and copies `current.hangIndent` into what the
-- line-breaker reads. By the time `\dropcap` sets it, nobody copies it
-- again, and the result is the dropped thing hanging in the margin with the
-- text at the margin beside it. Upstream never sees this because nothing
-- precedes `\dropcap` there.
--
-- So the paragraph is put back to unopened: its nodes are taken off, `body`
-- opens it — the package sets the hang and no indent — and the anchors go
-- back in after, a few points to the right of where they were. The first two
-- nodes are `newPar`'s own, the zero box and the indent glue, and are not
-- kept.
local function take_anchors ()
   local nodes = SILE.typesetter.state.nodes
   local anchors = {}
   for i = #nodes, 3, -1 do
      anchors[#anchors + 1] = table.remove(nodes, i)
   end
   for i = #nodes, 1, -1 do
      nodes[i] = nil
   end
   return anchors
end

--- Put back what `take_anchors` took, where the typesetter now is.
local function put_anchors (anchors)
   for i = #anchors, 1, -1 do
      SILE.typesetter:pushHorizontal(anchors[i])
   end
end

local function dropped (body)
   local anchors = take_anchors()
   body()
   put_anchors(anchors)
end

--- `content` with the chapter figure a heading held back put in front of it,
--- so it drops into this paragraph's first lines.
local function with_pending_drop (content)
   local drop = scratch().pending_drop
   scratch().pending_drop = nil
   local out = {
      function ()
         dropped(drop)
      end,
   }
   for _, child in ipairs(content) do
      out[#out + 1] = child
   end
   return out
end

--- Set `body` inside a rule of the given thickness, a little padding between.
--
-- Drawn the way the `rules` package draws a rule — four of them, on the box's
-- own `outputYourself` — because the framebox package is not in this
-- runtime and a rule is all a border is.
--
-- With `gap`, the rule stands that far outside the box, in `ink`: a gold
-- line round a block of red, as an illuminated initial has. It hangs over
-- the margin and the line above, as a border drawn outside a block does,
-- and the text beside it stands off by as much again.
local function bordered (thickness, body, fill, ink, gap)
   local hbox = SILE.typesetter:makeHbox(body)
   local bw = SILE.types.measurement(thickness):tonumber()
   local pad = bw + 1.5
   local off = 0
   if gap and gap ~= "" then
      local ok, m = pcall(SILE.types.measurement, gap)
      off = ok and m:tonumber() or 0
   end
   -- A filled box stands further off its letter, as a block of colour
   -- round an initial does.
   if fill then
      pad = pad + (hbox.height:tonumber() + hbox.depth:tonumber()) * 0.14
   end
   local width = hbox.width:tonumber() + 2 * pad
   local height = hbox.height:tonumber() + pad
   local depth = hbox.depth:tonumber() + pad
   local beside = (off > 0 and bw > 0) and off + bw or 0
   SILE.typesetter:pushHbox({
      width = SILE.types.length(width + beside),
      height = SILE.types.length(height),
      depth = SILE.types.length(depth),
      value = hbox,
      outputYourself = function (node, typesetter, line)
         local x = typesetter.frame.state.cursorX
         local y = typesetter.frame.state.cursorY
         local top = y - height
         if fill then
            local ok, ink = pcall(SILE.types.color, fill)
            if ok and ink then
               SILE.outputter:pushColor(ink)
               SILE.outputter:drawRule(x, top, width, height + depth)
               SILE.outputter:popColor()
            end
         end
         if bw > 0 then
            local function rules ()
               if beside > 0 then
                  -- Outside the block, `off` clear of it all round.
                  local l, t, w, h = x - beside, top - beside, width + 2 * beside, height + depth + 2 * beside
                  SILE.outputter:drawRule(l, t, w, bw)
                  SILE.outputter:drawRule(l, t + h - bw, w, bw)
                  SILE.outputter:drawRule(l, t, bw, h)
                  SILE.outputter:drawRule(l + w - bw, t, bw, h)
               else
                  SILE.outputter:drawRule(x, top, width, bw)
                  SILE.outputter:drawRule(x, y + depth - bw, width, bw)
                  SILE.outputter:drawRule(x, top, bw, height + depth)
                  SILE.outputter:drawRule(x + width - bw, top, bw, height + depth)
               end
            end
            local ok, color = false, nil
            if ink then
               ok, color = pcall(SILE.types.color, ink)
            end
            if ok and color then
               SILE.outputter:pushColor(color)
               rules()
               SILE.outputter:popColor()
            else
               rules()
            end
         end
         typesetter.frame:advanceWritingDirection(pad)
         node.value:outputYourself(typesetter, line)
         typesetter.frame:advanceWritingDirection(pad + beside)
      end,
   })
end

--- Process only element children, discarding whitespace laid out for humans.
local function elements (content)
   for _, item in ipairs(content) do
      if type(item) == "table" then
         SILE.process({ item })
      end
   end
end

local function skip (height)
   if height then
      SILE.call("skip", { height = height })
   end
end

-- ---------------------------------------------------------------------------
-- The book's title.

--- A rule `width` long, `lift` above the baseline, as a box on the line.
local function ornament_rule (width, thick, lift)
   SILE.typesetter:pushHbox({
      width = SILE.types.length(width),
      height = SILE.types.length(lift + thick),
      depth = SILE.types.length(0),
      outputYourself = function (node, typesetter, _)
         local x = typesetter.frame.state.cursorX
         local y = typesetter.frame.state.cursorY
         SILE.outputter:drawRule(x, y - lift - thick / 2, width, thick)
         typesetter.frame:advanceWritingDirection(node.width)
      end,
   })
end

--- What `contents.title_ornament` draws under the title, centred: a short
--- rule, or two with a diamond between them in its own ink.
function title_ornament (o, s, kind)
   kind = kind or o.titleornament
   if kind == "underline" then
      -- A hairline across the whole frame, side column and all, in the
      -- page's rule ink, a little under the title.
      skip("14pt")
      SILE.typesetter:leaveHmode()
      local thick = 0.6
      local rule = SILE.types.node.vbox({})
      rule.height = SILE.types.length(thick)
      rule.depth = SILE.types.length(0)
      rule.outputYourself = function (node, typesetter, _)
         local frame = typesetter.frame
         frame:advancePageDirection(node.height)
         local left, right = frame:left():tonumber(), frame:right():tonumber()
         local ok, ink = pcall(SILE.types.color, o.rulecolor or "#000000")
         if ok and ink then
            SILE.outputter:pushColor(ink)
         end
         SILE.outputter:drawRule(left, frame.state.cursorY - thick, right - left, thick)
         if ok and ink then
            SILE.outputter:popColor()
         end
         frame:advancePageDirection(node.depth)
         frame:newLine()
      end
      SILE.typesetter:pushVbox(rule)
      return
   end
   if kind ~= "rule" and kind ~= "diamond" then
      return
   end
   local body = SILE.settings:get("font.size")
   local length = body * 4.2
   local thick = 0.5
   local function in_ink (color, fn)
      if color then
         SILE.call("color", { color = color }, fn)
      else
         fn()
      end
   end
   skip("5pt")
   SILE.call("noindent")
   SILE.call("center", {}, function ()
      -- The rules on the diamond's middle, so the three read as one line.
      local diamond = SILE.typesetter:makeHbox(function ()
         SILE.call("font", { family = "DejaVu Serif", size = body * 0.62 .. "pt" }, function ()
            SILE.typesetter:typeset("◆")
         end)
      end)
      local lift = (diamond.height:tonumber() - diamond.depth:tonumber()) / 2
      if kind == "rule" then
         in_ink(o.ornamentrulecolor, function ()
            ornament_rule(length * 2, thick, lift)
         end)
         return
      end
      in_ink(o.ornamentrulecolor, function ()
         ornament_rule(length, thick, lift)
      end)
      SILE.call("kern", { width = body * 0.6 .. "pt" })
      in_ink(o.titleornamentcolor, function ()
         SILE.call("font", { family = "DejaVu Serif", size = body * 0.62 .. "pt" }, function ()
            SILE.typesetter:typeset("◆")
         end)
      end)
      SILE.call("kern", { width = body * 0.6 .. "pt" })
      in_ink(o.ornamentrulecolor, function ()
         ornament_rule(length, thick, lift)
      end)
   end)
   SILE.call("par")
end

--- The side-head column's width, in points; zero when there is none.
function side_width ()
   local o = SILE.documentState.documentClass._bcopts
   local ok, m = pcall(SILE.types.measurement, o.sidecolumn or "0pt")
   return ok and m:tonumber() or 0
end

--- How far the text stands in from the frame's left edge to clear the side
--- column: the column and its gap, or nothing.
function side_lead ()
   local width = side_width()
   -- A note's text is set across the note area, under the side column as
   -- well as the text.
   if width <= 0 or scratch().in_note then
      return 0
   end
   local o = SILE.documentState.documentClass._bcopts
   local ok, gap = pcall(SILE.types.measurement, o.sidegap or "0pt")
   return width + (ok and gap:tonumber() or 0)
end

--- `content` with the side-heads waiting for it set beside its first line.
--
-- A zero-width box at the head of the paragraph. When the line it is on is
-- output, it sets the headings into a frame of the side column's width at
-- the frame's left edge, right-aligned, their first baseline on the line's
-- — so a heading reads as the label of the paragraph beside it — and
-- takes no room in the text at all.
function side_heads_into (content)
   local heads = scratch().side_heads
   scratch().side_heads = nil
   local width = side_width()
   local body = SILE.settings:get("font.size")
   local place = function ()
      SILE.typesetter:pushHbox({
         width = SILE.types.length(0),
         height = SILE.types.length(0),
         depth = SILE.types.length(0),
         value = { side_heads = heads },
         outputYourself = function (_, typesetter, _)
            local frame = typesetter.frame
            local x = frame:left():tonumber()
            local y = typesetter.frame.state.cursorY:tonumber()
            -- The first baseline of the side frame sits a line's ascent
            -- below its top: start the frame that far above this baseline.
            local first = heads[1] and style(heads[1].selector) or {}
            local size = first.font_size and SILE.types.measurement(first.font_size):tonumber() or body
            local side = SILE.newFrame({
               id = "sideHead",
               left = x .. "pt",
               width = width .. "pt",
               top = (y - size * 0.95) .. "pt",
               height = "400pt",
            })
            SILE.typesetNaturally(side, function ()
               SILE.settings:set("document.lskip", SILE.types.node.glue())
               SILE.settings:set("document.parindent", SILE.types.node.glue())
               SILE.settings:set("current.parindent", SILE.types.node.glue())
               SILE.settings:set(
                  "document.baselineskip",
                  SILE.types.node.vglue(size * 1.3 .. "pt")
               )
               for _, head in ipairs(heads) do
                  local s = style(head.selector)
                  skip(s.gap_before)
                  SILE.call("raggedleft", {}, function ()
                     styled(head.selector, function ()
                        SILE.process(head.content)
                     end)
                  end)
                  SILE.call("par")
               end
            end)
         end,
      })
   end
   local out = { place }
   for _, child in ipairs(content) do
      out[#out + 1] = child
   end
   return out
end

--- Whether the chapter number is set on a line of its own: its style says
--- so, or a dropped first letter has taken its corner.
function chapter_on_own_line (o)
   if not o.chapternumbers then
      return false
   end
   if o.chapterplacement == "left_margin" or o.chapterplacement == "right_margin" then
      return false
   end
   if SU.boolean(style("chapter").own_line, false) then
      return true
   end
   return o.dropcaps and o.dropcapof ~= "chapter_number"
end

--- `n` in Roman numerals, capitals: 12 is XII.
function roman (n)
   local out = ""
   for _, step in ipairs({
      { 1000, "M" }, { 900, "CM" }, { 500, "D" }, { 400, "CD" }, { 100, "C" }, { 90, "XC" },
      { 50, "L" }, { 40, "XL" }, { 10, "X" }, { 9, "IX" }, { 5, "V" }, { 4, "IV" }, { 1, "I" },
   }) do
      while n >= step[1] do
         out = out .. step[2]
         n = n - step[1]
      end
   end
   return out
end

--- The word set with this chapter's number: the Psalms' own when there is
--- one, the chapter caption otherwise; empty for none.
-- The English captions a template writes, in the languages a Bible is most
-- often set in. Used only when the text does not label its chapters itself
-- (`\cl`), which is the better source: it is the translation's own word.
local CAPTIONS = {
   Chapter = {
      ta = "அதிகாரம்", hi = "अध्याय", es = "Capítulo", fr = "Chapitre",
      de = "Kapitel", pt = "Capítulo", it = "Capitolo", nl = "Hoofdstuk",
   },
   Psalm = {
      ta = "சங்கீதம்", hi = "भजन", es = "Salmo", fr = "Psaume",
      de = "Psalm", pt = "Salmo", it = "Salmo", nl = "Psalm",
   },
}

function chapter_caption (o)
   local caption = o.chaptercaption or ""
   if scratch().code == "PSA" and (o.psalmcaption or "") ~= "" then
      caption = o.psalmcaption
   end
   if caption == "" then
      return ""
   end
   -- The translation's own word for it, from the chapter's label.
   local labelled = scratch().label_caption
   if labelled then
      return labelled
   end
   local words = CAPTIONS[caption]
   local lang = (o.language or "en"):match("^(%a+)")
   return words and lang and words[lang:lower()] or caption
end

--- Whether a codepoint is a decimal digit: ASCII's, or one of the Indic
--- scripts' own (each block's digits run from its 0x66 to its 0x6F).
local function digit (cp)
   if cp >= 0x30 and cp <= 0x39 then
      return true
   end
   local low = cp % 0x80
   return cp >= 0x0900 and cp <= 0x0DFF and low >= 0x66 and low <= 0x6F
end

--- The word of a chapter label such as "அத்தியாயம் 1" — the label without
--- its number — or nil when the label is not a word and a number.
function label_word (text)
   local chars = utf8_chars(text)
   local function is_digit (ch)
      return digit(SU.codepoint(ch))
   end
   local first, last = 1, #chars
   while first <= last and (chars[first]:match("^%s$") or is_digit(chars[first])) do
      first = first + 1
   end
   while last >= first and (chars[last]:match("^%s$") or is_digit(chars[last])) do
      last = last - 1
   end
   -- A number at one end, or there is nothing to take off.
   if first == 1 and last == #chars then
      return nil
   end
   for i = first, last do
      if is_digit(chars[i]) then
         return nil
      end
   end
   local word = table.concat(chars, "", first, last)
   return word ~= "" and word or nil
end

--- Whether nothing has been set on this page yet: the main typesetter is at
--- the head of the first column, with nothing waiting to go there.
local function at_head_of_page ()
   local t = SILE.typesetter
   -- A book that starts a page asked for the break before it, and the
   -- break is taken when the page is next built; build it now, so the
   -- question is asked of the page the book is on.
   t:leaveHmode()
   while t:buildPage() do
   end
   if not t.frame or t.frame.id ~= "contentA" or #t.state.nodes > 0 then
      return false
   end
   -- A line with no height is not content: the book's own destination and
   -- bookmark arrive as one, ahead of the title.
   for _, node in ipairs(t.state.outputQueue) do
      if node.is_insertion then
         return false
      end
      if node.is_vbox and (node.height:tonumber() > 0 or node.depth:tonumber() > 0) then
         return false
      end
   end
   return math.abs(t.frame.state.cursorY:tonumber() - t.frame:top():tonumber()) < 0.5
end

--- Set `body` across both columns at the head of the page, and start both
--- columns below it.
--
-- There is no mid-flow way to reach across a gutter, but at the head of a
-- page there is no flow yet: the title is set into a frame of its own the
-- width of the text block, and the columns' tops are moved down by what it
-- took. Page-local — every page is built from fresh copies of the master's
-- frames — so the next page has its columns where they always are. The
-- running head hangs off the first column's top, so it is pinned first.
local function across_the_columns (body, below)
   local a = SILE.getFrame("contentA")
   local b = SILE.getFrame("contentB")
   local head = SILE.getFrame("runningHead")
   local top = a:top():tonumber()
   if head then
      local ht, hb = head:top():tonumber(), head:bottom():tonumber()
      head:constrain("top", ht .. "pt")
      head:constrain("bottom", hb .. "pt")
   end
   local band = SILE.newFrame({
      id = "bookTitle",
      left = a:left():tonumber() .. "pt",
      right = b:right():tonumber() .. "pt",
      top = top .. "pt",
      bottom = a:bottom():tonumber() .. "pt",
   })
   -- The book's destination and bookmark go with the title, where a reader
   -- following them should land. Left at the head of the first column they
   -- would hold the space above its first heading there, which the page
   -- otherwise drops, and the first column would start lower than the
   -- second.
   local queue = SILE.typesetter.state.outputQueue
   local carried = {}
   for k = #queue, 1, -1 do
      if queue[k].is_vbox then
         table.insert(carried, 1, table.remove(queue, k))
      end
   end
   SILE.typesetNaturally(band, function ()
      for _, node in ipairs(carried) do
         table.insert(SILE.typesetter.state.outputQueue, node)
      end
      body()
   end)
   local used = band.state.cursorY:tonumber() - top
   if below then
      used = used + SILE.types.measurement(below):tonumber()
   end
   a:constrain("top", top + used .. "pt")
   b:constrain("top", top + used .. "pt")
   -- And the centre note column with them, so the page's notes start under
   -- the title rather than behind it.
   local notes = SILE.frames.notecolumn
   if notes then
      notes:constrain("top", top + used .. "pt")
   end
   SILE.typesetter:initFrame(a)
end

--- The lead-in to a title, "The Gospel According to", in the side column
--- beside it: a box of no width at the head of the title's line that, when
--- the line is output, sets the words right-aligned in the side column, in
--- as many lines as they need, the last of them on the title's baseline.
function title_lead_beside (lead)
   local width = side_width()
   local gap = side_lead() - width
   local lines = {}
   styled("book_lead", function ()
      local words = {}
      for word in lead:gmatch("%S+") do
         words[#words + 1] = word
      end
      local current = nil
      for _, word in ipairs(words) do
         local try = current and (current .. " " .. word) or word
         local box = SILE.typesetter:makeHbox(function ()
            SILE.typesetter:typeset(try)
         end)
         if current and box.width:tonumber() > width then
            lines[#lines + 1] = current
            current = word
         else
            current = try
         end
      end
      if current then
         lines[#lines + 1] = current
      end
      for i, line in ipairs(lines) do
         lines[i] = SILE.typesetter:makeHbox(function ()
            SILE.typesetter:typeset(line)
         end)
      end
   end)
   local ls = style("book_lead")
   local size = ls.font_size and SILE.types.measurement(ls.font_size):tonumber() or SILE.settings:get("font.size")
   local step = size * 1.4
   SILE.typesetter:pushHbox({
      width = SILE.types.length(0),
      height = SILE.types.length(0),
      depth = SILE.types.length(0),
      outputYourself = function (_, typesetter, line)
         local state = typesetter.frame.state
         local x0, y0 = state.cursorX, state.cursorY
         local right = x0 - gap
         for i, box in ipairs(lines) do
            state.cursorX = right - box.width:tonumber()
            state.cursorY = y0 - (#lines - i) * step
            box:outputYourself(typesetter, line)
         end
         state.cursorX, state.cursorY = x0, y0
      end,
   })
end

--- The book's name where it opens, in the `book` style, with the ornament
--- under it. In two columns on a page of its own, across both columns.
local function book_title (o, name, entry, lead)
   local s = style("book")
   if not (o.showtitlelead and lead and lead ~= "") then
      lead = nil
   end
   -- With side-heads and a title set flush left, the lead-in goes in the
   -- side column beside it, right-aligned, its last line on the title's
   -- baseline; otherwise it is a line of its own over the title.
   local beside = lead and side_lead() > 0 and s.align == "start"
   local function body ()
      if lead and not beside then
         local ls = style("book_lead")
         SILE.call("noindent")
         SILE.call(alignment(ls) or ALIGNMENT.center, {}, function ()
            styled("book_lead", function ()
               SILE.typesetter:typeset(lead)
            end)
         end)
         SILE.call("par")
         skip(ls.space_below)
         SILE.call("noindent")
      end
      SILE.settings:temporarily(function ()
         -- With side-heads, a title set flush left starts where the text
         -- does.
         if side_lead() > 0 and s.align == "start" then
            SILE.settings:set("document.lskip", SILE.types.node.glue(side_lead() .. "pt"))
         end
         SILE.call(alignment(s) or ALIGNMENT.center, {}, function ()
            entry()
            if beside then
               title_lead_beside(lead)
            end
            styled("book", function ()
               SILE.typesetter:typeset(name)
            end)
         end)
         SILE.call("par")
      end)
      title_ornament(o, s)
   end
   if (tonumber(o.columns) or 1) >= 2 and at_head_of_page() then
      across_the_columns(body, s.space_below)
   else
      body()
      skip(s.space_below)
   end
end

-- ---------------------------------------------------------------------------
-- Tables (SCR-009).
--
-- A table is set in two passes, which is the fewest that can produce a column:
-- measure every cell, then set every cell to the width of the widest one in
-- its column. There is no way to know a column's width from the first cell in
-- it, so nothing can be typeset until the last row has been read.
--
-- Cells are measured as hboxes and therefore never wrap. That is a deliberate
-- limit rather than an oversight: a wrapping cell needs a nested typesetter
-- with its own measure, and the tables USFM carries are genealogies and
-- censuses -- a name and a number. What a too-wide table gets instead is a
-- warning on the backend's stderr, which reaches the build log, and a row that
-- visibly runs past the measure rather than one that silently looks fine.
-- ---------------------------------------------------------------------------

local TABLE = {
   -- Between columns. Enough to read as a division without becoming one.
   gutter = SILE.types.measurement("9pt"),
   -- Between rows.
   leading = "2pt",
   -- Above and below the whole table.
   around = "5pt",
}

--- The measured cells of one table, row by row.
---
--- Each cell keeps its natural hbox, so the second pass sets what the first
--- pass measured and no content is shaped twice.
local function measure_table (content)
   local rows = {}
   for _, node in ipairs(content) do
      if type(node) == "table" and node.command == "row" then
         local header = node.options and node.options.header == "true"
         local cells = {}
         for _, child in ipairs(node) do
            if type(child) == "table" and child.command == "cell" then
               local options = child.options or {}
               local hbox
               local weight = header and 600 or nil
               SILE.settings:temporarily(function ()
                  -- The cell's own typography, and the header's emphasis over
                  -- it. Measuring in a different font from the one it is set
                  -- in would produce columns that do not line up, so the
                  -- switch has to be inside the measurement.
                  styled("cell", function ()
                     if weight then
                        SILE.call("font", { weight = weight }, function ()
                           hbox = SILE.typesetter:makeHbox(child)
                        end)
                     else
                        hbox = SILE.typesetter:makeHbox(child)
                     end
                  end)
               end)
               cells[#cells + 1] = {
                  hbox = hbox,
                  align = options.align or "start",
                  span = math.max(1, math.floor(tonumber(options.span) or 1)),
               }
            end
         end
         rows[#rows + 1] = { header = header, cells = cells }
      end
   end
   return rows
end

--- The width of each column, in points.
---
--- Single-column cells set the widths. A cell that spans several is fitted
--- afterwards and only if it does not already fit: the columns it covers are
--- already as wide as their own contents need, and widening them for a
--- spanning cell that fits would push every row apart for nothing. The
--- shortfall goes to the last column it covers, which is the one choice that
--- leaves the columns to its left where the rest of the table put them.
local function column_widths (rows)
   local widths = {}
   local function at (col)
      return widths[col] or 0
   end

   for _, row in ipairs(rows) do
      local col = 1
      for _, cell in ipairs(row.cells) do
         if cell.span == 1 then
            local w = cell.hbox.width:tonumber()
            if w > at(col) then
               widths[col] = w
            end
         end
         col = col + cell.span
      end
   end

   local gutter = TABLE.gutter:tonumber()
   for _, row in ipairs(rows) do
      local col = 1
      for _, cell in ipairs(row.cells) do
         if cell.span > 1 then
            local have = (cell.span - 1) * gutter
            for i = col, col + cell.span - 1 do
               widths[i] = at(i)
               have = have + widths[i]
            end
            local want = cell.hbox.width:tonumber()
            if want > have then
               local last = col + cell.span - 1
               widths[last] = at(last) + (want - have)
            end
         end
         col = col + cell.span
      end
   end

   -- A column nothing landed in still has a width, so the arithmetic below
   -- does not have to care whether a row was short.
   local count = 0
   for _, row in ipairs(rows) do
      local n = 0
      for _, cell in ipairs(row.cells) do
         n = n + cell.span
      end
      count = math.max(count, n)
   end
   for i = 1, count do
      widths[i] = at(i)
   end
   return widths, count
end

--- Set one row, every cell padded out to its column.
---
--- Padding is a kern rather than glue on purpose. Glue between the cells would
--- be a legal line break, and a row broken in half is worse than a row that
--- runs wide; a kern makes the row a single unbreakable object, which is what
--- a row is.
local function set_row (row, widths)
   local gutter = TABLE.gutter
   local col = 1
   for index, cell in ipairs(row.cells) do
      local width = 0
      for i = col, col + cell.span - 1 do
         width = width + (widths[i] or 0)
      end
      width = width + (cell.span - 1) * gutter:tonumber()

      local slack = width - cell.hbox.width:tonumber()
      if slack < 0 then
         slack = 0
      end
      if cell.align == "end" then
         SILE.typesetter:pushHorizontal(SILE.types.node.kern(slack))
         SILE.typesetter:pushHbox(cell.hbox)
      else
         SILE.typesetter:pushHbox(cell.hbox)
         SILE.typesetter:pushHorizontal(SILE.types.node.kern(slack))
      end
      if index < #row.cells then
         SILE.typesetter:pushHorizontal(SILE.types.node.kern(gutter))
      end
      col = col + cell.span
   end
   SILE.typesetter:leaveHmode()
end

-- ---------------------------------------------------------------------------
-- Notes and cross-references (SCR-003 – SCR-005, USFM-002).
--
-- Two apparatus, kept apart at every level a reader can see: their own caller
-- sequences, their own styles, and — for references — their own placement.
-- What they share is the note area and the machinery below.
-- ---------------------------------------------------------------------------

--- The classic footnote symbols, in the classic order.
--
-- Doubled after the sixth rather than continuing into an eighth glyph nobody
-- recognises: `**` reads as "the seventh mark" and `⁂` does not.
local SYMBOLS = { "*", "†", "‡", "§", "‖", "¶" }

--- The nth mark of a sequence, counting from 1.
local function mark_for (kind, n)
   if kind == "none" then
      return ""
   elseif kind == "letters" then
      -- a…z, then aa, bb, cc. Repetition rather than base-26 counting,
      -- because `aa` after `z` is what a reader expects and `ba` is not.
      local cycle = math.floor((n - 1) / 26) + 1
      local letter = string.char(string.byte("a") + (n - 1) % 26)
      return string.rep(letter, cycle)
   elseif kind == "symbols" then
      local cycle = math.floor((n - 1) / #SYMBOLS) + 1
      return string.rep(SYMBOLS[(n - 1) % #SYMBOLS + 1], cycle)
   end
   return tostring(n)
end

--- The next mark for one apparatus, advancing its sequence.
--
-- `which` is the key in `scratch().issued`; `kind` the configured sequence.
local function next_mark (which, kind)
   local s = scratch()
   s.issued[which] = s.issued[which] + 1
   return mark_for(kind, s.issued[which])
end

--- What USFM's `caller` attribute asks for.
--
-- `+` is "give me the next mark", `-` is "no mark at all", and anything else is
-- the mark the editor chose, printed as written. An editor's own mark does not
-- take a place in the sequence: it was chosen precisely so that it would not be
-- one of them.
local function caller_for (caller, which, kind)
   if caller == "-" then
      return ""
   elseif caller == "+" or caller == nil or caller == "" then
      return next_mark(which, kind)
   end
   return caller
end

--- Both sequences start again, if the policy says they do at this boundary.
function restart_notes (at)
   if SILE.documentState.documentClass._bcopts.restartnotes == at then
      local s = scratch()
      s.issued.note = 0
      s.issued.ref = 0
   end
end

--- The mark, raised and reduced, where the note was called.
local function typeset_caller (mark, selector)
   if mark == "" then
      return
   end
   SILE.call("raise", { height = "0.7ex" }, function ()
      -- Off the note's own style rather than a fixed fraction, so a publisher
      -- who sets notes larger gets callers to match. Sized down again from
      -- there because a caller is a mark and not a word.
      local size = style(selector).font_size
      SILE.call("font", size and { size = size } or { size = "0.75em" }, function ()
         SILE.typesetter:typeset(mark)
      end)
   end)
end

--- Put one note into the note area.
--
-- Modelled on upstream's `\footnote`, which this class no longer loads, and
-- which is worth reading beside this: the frame swap, the settings push and the
-- two restores are all its work and all necessary. What differs is that the
-- caller and the origin reference are ours rather than a global counter and a
-- full stop.
local function insert_note (selector, mark, origin, body)
   local options = SILE.scratch.insertions.classes[NOTES]
   if not options then
      return
   end

   local class_ = SILE.documentState.documentClass
   local in_column = note_column_width(class_._bcopts) > 0 and SILE.frames.notecolumn ~= nil
   local frame = in_column and SILE.getFrame("notecolumn") or SILE.getFrame(options.insertInto.frame)
   local old_target = SILE.typesetter.getTargetLength
   local old_frame = SILE.typesetter.frame
   -- The note is measured, not fitted: how much of it lands on this page is the
   -- page builder's decision, made later, when it knows what else is there.
   SILE.typesetter.getTargetLength = function ()
      return SILE.types.length(0xFFFFFF)
   end
   SILE.settings:pushState()
   SILE.settings:toplevelState()
   SILE.typesetter:initFrame(frame)
   -- Hanging indentation belongs to the paragraph that called the note, not to
   -- the note. Upstream resets the same four, for the same reason.
   for _, key in ipairs({
      "current.hangAfter",
      "current.hangIndent",
      "linebreak.hangAfter",
      "linebreak.hangIndent",
   }) do
      SILE.settings:set(key, SILE.settings.defaults[key])
   end

   -- A note's body is a `<para>` like any other, so the `para` command runs
   -- inside it — and would flush the references waiting for the paragraph that
   -- called the note into the note itself. Found exactly that way: with
   -- `end_of_paragraph` placement the references appeared in the note area,
   -- under the footnote whose body happened to be next.
   local s = scratch()
   local outer_note = s.in_note
   s.in_note = true
   -- The note's paragraph is not the text's: the count of verses in the
   -- paragraph that called it, which a verse on a line of its own reads,
   -- goes on after the note as it was before it.
   local verses_before = s.verses_in_paragraph

   local material
   -- The font is applied outside the vbox, because a baselineskip expressed as
   -- a ratio has to be resolved against the size the note is actually set in.
   local function the_mark ()
      if mark ~= "" then
         SILE.typesetter:typeset(mark)
         SILE.call("kern", { width = "0.4em" })
      end
   end
   -- `\fr` and `\xo`: the reference the note is about. USFM separates it
   -- from the note's text precisely so that it can be set apart, and an
   -- edition that prints notes keyed by symbol relies on it to say which
   -- verse a note belongs to.
   local function the_origin ()
      if origin and origin ~= "" then
         styled("character." .. (selector == "reference" and "xo" or "fr"), function ()
            SILE.typesetter:typeset(origin)
         end)
         SILE.call("kern", { width = "0.4em" })
      end
   end
   styled(selector, function ()
      if in_column then
         -- On a leading of their own, close, as a centre column's notes
         -- are set: the text's would space a 6pt note on 11pt lines.
         local size = SILE.settings:get("font.size")
         SILE.settings:set("document.baselineskip", SILE.types.node.vglue((size * 1.35) .. "pt"))
      end
      material = SILE.call("vbox", {}, function ()
         SILE.call("noindent")
         local function content ()
            -- In the centre column the verse leads, as a centre column keys
            -- its notes: the reference, then the mark, then the note.
            if in_column then
               the_origin()
               the_mark()
            else
               the_mark()
               the_origin()
            end
            body()
         end
         local align = in_column and alignment(style(selector))
         if align then
            SILE.call(align, {}, content)
         else
            content()
         end
      end)
   end)

   s.in_note = outer_note
   s.verses_in_paragraph = verses_before
   SILE.settings:popState()
   SILE.typesetter.getTargetLength = old_target
   SILE.typesetter.frame = old_frame
   if not in_column then
      class_:insert(NOTES, material)
      return
   end
   -- In the centre column a note goes to whichever page its caller is set
   -- on, which is not known until that page is output: a mark of no width
   -- beside the caller hands it to the page as the line goes out, and the
   -- page sets what it was handed when it ends.
   local note = {
      lines = material and material.nodes or {},
      gap = style(selector).space_above,
   }
   SILE.typesetter:pushHbox({
      width = SILE.types.length(0),
      height = SILE.types.length(0),
      depth = SILE.types.length(0),
      outputYourself = function ()
         if not note.placed then
            note.placed = true
            class_._column_notes = class_._column_notes or {}
            table.insert(class_._column_notes, note)
         end
      end,
   })
end

--- Set the references a paragraph gathered, under that paragraph.
--
-- Only reached by `end_of_paragraph` placement. Called from `para` after its
-- content and before its space below, so the references sit with the paragraph
-- and a page break between them is as unlikely as SILE can make it.
local function flush_pending_refs ()
   local s = scratch()
   if s.in_note or #s.pending_refs == 0 then
      return
   end
   local waiting = s.pending_refs
   s.pending_refs = {}
   SILE.call("par")
   styled("reference", function ()
      for i, item in ipairs(waiting) do
         if i > 1 then
            SILE.call("kern", { width = "0.6em" })
         end
         if item.mark ~= "" then
            SILE.typesetter:typeset(item.mark)
            SILE.call("kern", { width = "0.3em" })
         end
         if item.origin and item.origin ~= "" then
            styled("character.xo", function ()
               SILE.typesetter:typeset(item.origin)
            end)
            SILE.call("kern", { width = "0.3em" })
         end
         SILE.process(item.content)
      end
   end)
   SILE.call("par")
end

-- ---------------------------------------------------------------------------
-- Study notes and sidebars.
--
-- Both are set at a width of their own: a study note in a column of the
-- notes block, a sidebar's label and its text in the two sides of its box.
-- Each is set by SILE's `vbox` at that width, which breaks it into lines
-- without placing them; the lines are then placed here, side by side.

local function num (value)
   if type(value) == "number" then
      return value
   end
   return value and value:tonumber() or 0
end

--- The lines `body` sets at `width` points: lines and the glue between
--- them, in order.
local function lines_at (width, body)
   local box = SILE.call("vbox", { width = width .. "pt" }, body)
   local out = {}
   for _, node in ipairs(box and box.nodes or {}) do
      out[#out + 1] = node
   end
   return out
end

--- Whether a node is a line with something on it. A paragraph ended
--- with nothing in it leaves an empty one, and the glue before it would
--- otherwise count as the box's.
local function a_line (node)
   return node.is_vbox and (num(node.height) > 0 or num(node.depth) > 0)
end

--- The parallel-passage heading (`\r`) that follows the section heading
--- being set, when its style puts it beside that heading rather than on a
--- line of its own: the element and its selector, or nil.
function parallel_beside ()
   local s = scratch()
   local items, index = s.book_items, s.book_index
   if not items or not index then
      return nil
   end
   for i = index + 1, #items do
      local item = items[i]
      if type(item) == "table" then
         local o = item.options or {}
         if item.command ~= "heading" or o.style ~= "r" then
            return nil
         end
         local selector = "heading.r" .. (o.level or "1")
         if SU.boolean(style(selector).own_line, true) then
            return nil
         end
         return { item = item, selector = selector }
      end
   end
   return nil
end

--- Put a block of a given height and depth on the page, drawn by its own
--- `outputYourself`.
--
-- Its size is set after the node is made, not passed in: SILE's vbox
-- works its height and depth out from its contents, and this has none, so
-- a size passed in is replaced by zero — and the page builder, seeing a
-- block of no height, fills the page as if it were not there.
local function push_block (spec)
   local node = SILE.types.node.vbox({})
   node.height = spec.height
   node.depth = spec.depth
   node.outputYourself = spec.outputYourself
   SILE.typesetter:pushVertical(node)
   return node
end

--- How tall a run of lines and glue stands.
local function stack_height (nodes)
   local h, pending = 0, 0
   local started = false
   for _, node in ipairs(nodes) do
      if a_line(node) then
         h = h + pending + num(node.height) + num(node.depth)
         pending = 0
         started = true
      elseif node.is_vglue and started then
         pending = pending + num(node.height)
      end
   end
   return h
end

--- Set a run of lines with its top at `top`, its lines starting at `x`.
local function output_stack (typesetter, nodes, x, top)
   local f = typesetter.frame
   f.state.cursorY = SILE.types.measurement(top)
   local started = false
   for _, node in ipairs(nodes) do
      if a_line(node) then
         f.state.cursorX = SILE.types.measurement(x)
         node:outputYourself(typesetter, node)
         started = true
      elseif node.is_vglue and started then
         f:advancePageDirection(num(node.height))
      end
   end
end

--- Set this page's notes down the centre column, from its head.
--
-- The notes are the ones whose callers went out on this page, in the
-- order they went out: the first column's, then the second's. What does
-- not fit — a page of short verses thick with notes — goes on to the head
-- of the next page's column, a line at a time, ahead of that page's own.
function class:_set_column_notes ()
   local frame = SILE.frames.notecolumn
   local waiting = self._column_carry or {}
   for _, note in ipairs(self._column_notes or {}) do
      waiting[#waiting + 1] = note
   end
   self._column_notes, self._column_carry = nil, nil
   if not frame or #waiting == 0 then
      return
   end
   local t = SILE.typesetter
   local saved = t.frame
   t.frame = frame
   local x, top, bottom = frame:left():tonumber(), frame:top():tonumber(), frame:bottom():tonumber()
   local y = top
   local carry = {}
   for _, note in ipairs(waiting) do
      if #carry > 0 then
         carry[#carry + 1] = note
      else
         if y > top then
            y = y + (note.gap and SILE.types.measurement(note.gap):tonumber() or 3)
         end
         local started = false
         for j, node in ipairs(note.lines) do
            if a_line(node) then
               local h = num(node.height) + num(node.depth)
               if y + h > bottom + 0.5 then
                  local rest = {}
                  for k = j, #note.lines do
                     rest[#rest + 1] = note.lines[k]
                  end
                  carry[1] = { lines = rest, gap = note.gap }
                  break
               end
               frame.state.cursorX = SILE.types.measurement(x)
               frame.state.cursorY = SILE.types.measurement(y)
               node:outputYourself(t, node)
               y = y + h
               started = true
            elseif node.is_vglue and started then
               y = y + num(node.height)
            end
         end
      end
   end
   t.frame = saved
   if #carry > 0 then
      self._column_carry = carry
   end
end

--- The text block's left edge and width where the text runs, clear of any
--- side-head column.
local function measure_here ()
   local frame = SILE.typesetter.frame
   local lead = side_lead()
   return frame:left():tonumber() + lead, frame:width():tonumber() - lead
end

--- The study notes gathered since the last heading, set after the passage.
--
-- Under a rule and a label, then the notes, each opening with its
-- reference and running on. In two columns the notes are broken into lines
-- at the column's width and the lines shared out, the first half down the
-- left and the rest down the right, a row at a time — so a page can still
-- break between rows, and both columns carry on over it.
local function flush_study_notes ()
   local s = scratch()
   if s.in_note or s.in_sidebar or not s.study_notes or #s.study_notes == 0 then
      return
   end
   local notes = s.study_notes
   s.study_notes = {}
   local o = SILE.documentState.documentClass._bcopts
   local label_style = style("study_notes")
   local x0, width = measure_here()
   local columns = tonumber(o.studynotescolumns) or 1
   local gap = label_style.gap_after and SILE.types.measurement(label_style.gap_after):tonumber() or 14

   SILE.call("par")
   skip(label_style.space_above or "12pt")

   -- The rule, the measure wide, in the label's ink, `gap_before` above
   -- the label's capitals.
   --
   -- Drawn from the label's own line rather than set as a line of its own
   -- above it: between two lines the typesetter puts a line's leading, and
   -- the gap under the rule came out three times what was asked for.
   local ok, rule = pcall(SILE.types.measurement, o.studynotesrule or "0pt")
   local thick = ok and rule:tonumber() or 0
   local ink = label_style.color
   local rule_gap = label_style.gap_before and SILE.types.measurement(label_style.gap_before):tonumber() or 3
   local function draw_rule_at (y)
      in_rule_ink(o, function ()
         SILE.outputter:drawRule(x0, y - thick, width, thick)
      end, ink)
   end

   local label = o.studynoteslabel or ""
   if label ~= "" then
      SILE.settings:temporarily(function ()
         SILE.call("noindent")
         styled("study_notes", function ()
            if thick > 0 then
               -- The capitals' top: a cap height under the font size.
               local cap = SILE.settings:get("font.size") * 0.72
               SILE.typesetter:pushHbox({
                  width = SILE.types.length(0),
                  height = SILE.types.length(cap + rule_gap + thick),
                  depth = SILE.types.length(0),
                  outputYourself = function (_, typesetter, _)
                     draw_rule_at(typesetter.frame.state.cursorY:tonumber() - cap - rule_gap)
                  end,
               })
            end
            SILE.typesetter:typeset(label)
         end)
         SILE.call("par")
      end)
      skip(label_style.space_below or "3pt")
   elseif thick > 0 then
      push_block({
         height = SILE.types.length(thick),
         depth = SILE.types.length(0),
         outputYourself = function (_, typesetter, _)
            local y = typesetter.frame.state.cursorY:tonumber()
            draw_rule_at(y + thick)
            typesetter.frame:advancePageDirection(thick)
         end,
      })
      SILE.typesetter:pushVglue({ height = SILE.types.length(rule_gap) })
   end

   local column = columns >= 2 and (width - gap) / 2 or width
   local outer = s.in_note
   s.in_note = true
   -- Every line of every note, a baseline apart, noting where each note
   -- starts. One spacing throughout, so the two columns' rows stay level.
   local items, bs = {}, 0
   SILE.settings:temporarily(function ()
      -- No hang from a dropped initial, and none of the text's indents.
      for _, key in ipairs({ "current.hangAfter", "current.hangIndent", "document.lskip" }) do
         SILE.settings:set(key, SILE.settings.defaults[key])
      end
      styled("note.ef", function ()
         bs = SILE.settings:get("font.size") * 1.45
         SILE.settings:set("document.baselineskip", SILE.types.node.vglue(bs .. "pt"))
         for _, note in ipairs(notes) do
            local first = true
            for _, node in ipairs(lines_at(column, function ()
               SILE.call("noindent")
               if note.origin and note.origin ~= "" then
                  styled("character.fr", function ()
                     SILE.typesetter:typeset(note.origin)
                  end)
                  SILE.call("kern", { width = "0.4em" })
               end
               elements(note.content)
               SILE.call("par")
            end)) do
               if node.is_vbox then
                  items[#items + 1] = { line = node, first = first }
                  first = false
               end
            end
         end
      end)
   end)
   s.in_note = outer
   local prev_depth
   for _, item in ipairs(items) do
      item.above = prev_depth and math.max(bs - prev_depth - num(item.line.height), 0) or 0
      prev_depth = num(item.line.depth)
   end

   if columns < 2 then
      for _, item in ipairs(items) do
         if item.above > 0 then
            SILE.typesetter:pushVglue({ height = SILE.types.length(item.above) })
         end
         SILE.typesetter:pushVertical(item.line)
      end
      return
   end

   -- Two columns, divided between notes: the note boundary nearest half
   -- way, so no note is broken over the top of the second column — unless
   -- there is only one note, which is then divided by lines.
   local split = math.ceil(#items / 2)
   local best
   for i, item in ipairs(items) do
      if item.first and i > 1 then
         local d = math.abs((i - 1) - #items / 2)
         if not best or d < best or (d == best and i - 1 >= #items - (i - 1)) then
            best, split = d, i - 1
         end
      end
   end
   local left, right = {}, {}
   for i, item in ipairs(items) do
      if i <= split then
         left[#left + 1] = item
      else
         right[#right + 1] = item
      end
   end
   if right[1] then
      right[1].above = left[1] and left[1].above or 0
   end
   -- A row is a line from each side; where one side has space before its
   -- line, the row is that much taller and the other side's line moves down
   -- with it, so the next row's baselines stay level.
   for i = 1, math.max(#left, #right) do
      local a, b = left[i], right[i]
      local above_a, above_b = a and a.above or 0, b and b.above or 0
      local h = math.max(
         a and (above_a + num(a.line.height)) or 0,
         b and (above_b + num(b.line.height)) or 0
      )
      local d = math.max(a and num(a.line.depth) or 0, b and num(b.line.depth) or 0)
      push_block({
         height = SILE.types.length(h),
         depth = SILE.types.length(d),
         outputYourself = function (_, typesetter, _)
            local f = typesetter.frame
            local top = f.state.cursorY:tonumber()
            if a then
               f.state.cursorY = SILE.types.measurement(top + h - num(a.line.height))
               f.state.cursorX = SILE.types.measurement(x0)
               a.line:outputYourself(typesetter, a.line)
            end
            if b then
               f.state.cursorY = SILE.types.measurement(top + h - num(b.line.height))
               f.state.cursorX = SILE.types.measurement(x0 + column + gap)
               b.line:outputYourself(typesetter, b.line)
            end
            f.state.cursorY = SILE.types.measurement(top + h + d)
            f:newLine()
         end,
      })
   end
end

--- A sidebar: a box across the measure on a ground of its style's
--- background colour, its category and headings at the left and the rest
--- at the right. Kept whole: a box broken over a page is two boxes.
local function sidebar (category, content)
   local s = scratch()
   local panel = style("sidebar")
   local x0, width = measure_here()
   local pad = panel.indent and SILE.types.measurement(panel.indent):tonumber() or 9
   local gap = panel.gap_after and SILE.types.measurement(panel.gap_after):tonumber() or 12
   local side = (width - 2 * pad) * 0.27
   local main = width - 2 * pad - side - gap

   local heads, body = {}, {}
   for _, child in ipairs(content) do
      if type(child) == "table" then
         if child.command == "heading" then
            heads[#heads + 1] = child
         else
            body[#body + 1] = child
         end
      end
   end

   SILE.call("par")
   skip(panel.space_above or "12pt")

   local outer = s.in_sidebar
   s.in_sidebar = true
   local left, right
   SILE.settings:temporarily(function ()
      for _, key in ipairs({ "current.hangAfter", "current.hangIndent", "document.lskip" }) do
         SILE.settings:set(key, SILE.settings.defaults[key])
      end
      styled("sidebar", function ()
         left = lines_at(side, function ()
            SILE.call("noindent")
            if category and category ~= "" then
               styled("sidebar_category", function ()
                  SILE.typesetter:typeset(category)
               end)
               SILE.call("par")
            end
            for i, head in ipairs(heads) do
               SILE.call("noindent")
               local selector = i == 1 and "sidebar_title" or "sidebar_subtitle"
               local hs = style(selector)
               skip(hs.space_above)
               styled(selector, function ()
                  local size = SILE.settings:get("font.size")
                  SILE.settings:set("document.baselineskip", SILE.types.node.vglue((size * 1.25) .. "pt"))
                  SILE.process(head)
                  SILE.call("par")
               end)
            end
         end)
         right = lines_at(main, function ()
            local size = SILE.settings:get("font.size")
            SILE.settings:set("document.baselineskip", SILE.types.node.vglue((size * 1.5) .. "pt"))
            elements(body)
         end)
      end)
   end)
   s.in_sidebar = outer

   local h = math.max(stack_height(left), stack_height(right)) + 2 * pad
   local fill = panel.background
   push_block({
      height = SILE.types.length(h),
      depth = SILE.types.length(0),
      outputYourself = function (_, typesetter, _)
         local f = typesetter.frame
         local top = f.state.cursorY:tonumber()
         if fill then
            local ok, ink = pcall(SILE.types.color, fill)
            if ok and ink then
               SILE.outputter:pushColor(ink)
               SILE.outputter:drawRule(x0, top, width, h)
               SILE.outputter:popColor()
            end
         end
         output_stack(typesetter, left, x0 + pad, top + pad)
         output_stack(typesetter, right, x0 + pad + side + gap, top + pad)
         f.state.cursorY = SILE.types.measurement(top + h)
         f:newLine()
      end,
   })
   skip(panel.space_below or "12pt")
end

function class:registerXmlCommands ()
   -- The root. The version attribute is the compatibility contract (SILE-009);
   -- refusing an unknown one turns a mismatched install into one clear line
   -- rather than a page of Lua stack traces.
   self:registerCommand("biblecompose", function (options, content)
      local want = "1"
      if options.version and options.version ~= want then
         SU.error(
            "this SILE class speaks BibleCompose contract version "
               .. want
               .. " but the document declares "
               .. tostring(options.version)
               .. " — the application and the class must be released together"
         )
      end
      local o = self._bcopts
      -- The body font comes from settings, not from `styles`. Everything else
      -- in `styles` is sized relative to it in spirit but not yet in code —
      -- P3.1 makes the rest overridable and can then express them as ratios.
      if o.fontfile ~= "" then
         SILE.call("font", { filename = o.fontfile, size = o.fontsize })
      else
         SILE.call("font", { family = o.fontfamily, size = o.fontsize })
      end
      SILE.settings:set("document.baselineskip", SILE.types.node.vglue(o.leading))
      -- The body's family behind every other: what a style's own face cannot
      -- draw is drawn in the body's, at the style's size, weight and posture.
      -- A template's display face is chosen for a script — Cinzel draws
      -- Latin capitals — and a Tamil book set in that template has Tamil in
      -- its headings and its running head, which Cinzel would set as empty
      -- boxes. The figures and Latin it can draw stay in it.
      if o.fontfile ~= "" then
         SILE.call("font:add-fallback", { family = "", filename = o.fontfile, variations = "" })
      else
         SILE.call("font:add-fallback", { family = o.fontfamily, variations = "" })
      end
      word_by_word_fallback(SILE.shaper)

      -- What the file says about itself (PDF-005).
      --
      -- Only what was given. An empty value is written as no property rather
      -- than as an empty one, because a properties panel showing `Title:` with
      -- nothing after it looks like an answer and is not.
      --
      -- `Lang` is not one of these. It belongs in the document catalogue and
      -- these go in the info dictionary, so it is set below where the
      -- outputter can put it in the right place.
      for key, value in pl.tablex.sort({ Title = o.title, Author = o.author, Subject = o.subject }) do
         if value ~= "" then
            SILE.call("pdf:metadata", { key = key, value = value })
         end
      end

      -- Hyphenation is per-language in SILE, and the way to have none is a
      -- language with no patterns. "und" is that language, and saying so
      -- here keeps the whole of it in one place rather than reaching into
      -- the hyphenator.
      SILE.settings:set("document.language", o.hyphenate and o.language or "und")

      -- Last-resort stretch, so a paragraph that cannot be broken within
      -- tolerance is set loose rather than overfull.
      --
      -- Without it, Scripture in a script that does not hyphenate runs off
      -- the measure and off the paper: measured on one book of Tamil in two
      -- columns, 20.6% of lines ended outside the column and the worst was
      -- 113pt past it, on a page 432pt wide. English on the same page never
      -- overflowed by a point, which is what makes this a breakpoint problem
      -- rather than a frame problem — Latin has a break every five or six
      -- characters and Tamil does not.
      --
      -- A quarter of the measure rather than a fixed length, because the
      -- measure is what it has to rescue: the same absolute stretch is
      -- nothing across a single-column page and a disfigurement in a narrow
      -- column. It costs nothing where the breaker was already succeeding —
      -- TeX only spends emergency stretch on a paragraph that would
      -- otherwise fail, so Latin setting is unchanged, byte for byte.
      local ok, measure = pcall(function ()
         return SILE.getFrame("contentA"):width()
      end)
      if ok and measure then
         SILE.settings:set("linebreak.emergencyStretch", measure * 0.25)
      end

      elements(content)
   end)

   -- The resolved style map. Read before anything is set, because every
   -- element below looks into it.
   self:registerCommand("styles", function (_, content)
      local into = sheet()
      for _, item in ipairs(content) do
         if type(item) == "table" and item.command == "style" then
            local o = item.options or {}
            local key = o["for"]
            if key then
               into[key] = o
            end
         end
      end
   end)

   -- Never reached: `styles` consumes its children itself. Registered so that
   -- a `<style>` arriving anywhere else is inert rather than "unknown command".
   self:registerCommand("style", function (_, _) end)

   self:registerCommand("book", function (options, content)
      -- A new book starts a new page — but the break goes at the START of the
      -- second and later books, never at the end of one. `\supereject` after
      -- the *final* book fills the frames with infinite glue and, while
      -- `balanced-frames` was loaded, could never be balanced away; SILE spun
      -- rather than failing.
      --
      -- **`\supereject` and not `\eject`.** `eject` is a `\break`, which the
      -- typesetter reads as "move on to the next frame" — and in two columns
      -- the next frame is the next *column*. A second book therefore began in
      -- column B of the page the first one ended on: measured on a two-book
      -- document that came out one page long, with Genesis and John under a
      -- single running head. Only a penalty at or past `supereject_penalty`
      -- reaches `newPage`.
      local s = scratch()
      if s.books > 0 then
         start_at(self._bcopts.bookstarts)
      end
      s.books = s.books + 1
      s.chapters_in_book = 0
      restart_notes("per_book")
      -- Nothing is carried across a book. A title page holding no verse should
      -- not be headed with the last verse of the book before it.
      s.carried = nil

      scratch().book_title = options.name or options.code or ""
      SILE.call("bc:book", {}, { options.name or options.code or "" })
      -- Keyed by the name the head shows, so a page can look up the alt form
      -- of *its own* book rather than of whichever was set last.
      local named = options.name or options.code or ""
      scratch().altbooks[named] = options.altname or named
      -- After `bc:book`, so the destination lands with the book's first
      -- content rather than before the page break that precedes it.
      s.code = options.code or ""
      s.chapter = ""
      -- The destination and the bookmark open the title's paragraph, so
      -- whatever indent it gets is decided here: none, or a title set flush
      -- starts a paragraph's indent in from the margin.
      SILE.call("noindent")
      destination(anchor(s.code), "chapter")
      if s.code ~= "" and o_anchors() ~= "none" then
         SILE.call("pdf:bookmark", { dest = anchor(s.code), title = named, level = 1 })
      end
      -- A note of where this book begins, for the table of contents. An
      -- info node is output with the line it sits in, so `endPage` learns
      -- which page that was once the page is built — which is the only
      -- moment anyone knows. Inside the title's own paragraph when there
      -- is one, because `center` complains about a paragraph already begun.
      local entry = function ()
         SILE.call("info", {
            category = "toc",
            value = { name = options.tocname or named, dest = anchor(s.code) },
         })
      end
      if options.name then
         book_title(self._bcopts, options.name, entry, options.lead)
      else
         entry()
      end
      -- One child at a time, noting which, so a chapter opening in any of
      -- them can measure what follows it — the rest of its heading or
      -- label paragraph, and the paragraphs after — for an "auto" start.
      for i, item in ipairs(content) do
         if type(item) == "table" then
            s.book_items = content
            s.book_index = i
            SILE.process({ item })
         end
      end
      s.book_items = nil
      close_stanza()
      -- The last passage's study notes, before the next book's page.
      flush_study_notes()
   end)

   -- The front matter: USFM's `FRT`, as the emitter writes it — **last**,
   -- after every book, though it is bound first. Its table of contents
   -- names the page each book starts on, and that is known only once the
   -- books are set; so the class sets the front matter at the end of the
   -- run, reports how many pages it took, and the application moves those
   -- pages to the front of the file. The body is numbered from 1 and never
   -- learns how long the front matter is.
   --
   -- Set in one column with no head and no folio, divided into pages by its
   -- divisions. It opens on a right-hand page — the position it will have at
   -- the front of the book — and is padded to an even number of pages, so
   -- that the body's first page, a recto when it was set, is still a recto
   -- once the front matter sits before it.
   --
   -- Nothing here is a setting, and that is deliberate for a first release:
   -- what a title page and a copyright page look like is decided by the
   -- `\mt` and `\pc` styles in the sheet, and where they sit is decided by
   -- convention. What a publisher can change is the words.
   self:registerCommand("front", function (options, content)
      local s = scratch()
      if s.books > 0 then
         -- The next page, whichever side it is: **not** a right-hand page,
         -- because the page that would make it one is a blank — and a
         -- blank set after the last book is a blank at the end of the
         -- finished file, which is the trailing-blank defect P5.3 owes a
         -- test to. The side is handled below instead.
         start_at("next_page")
         -- **Built now, not left on the queue.** `supereject` pushes a
         -- penalty and nothing builds the page until the next line of text
         -- arrives, by which time the front flag is up — so the last page
         -- of Scripture would go out with no head and no folio, and be
         -- counted as front matter. Measured, on exactly that page.
         SILE.typesetter:leaveHmode()
      end
      -- The front matter's first page will be page 1 of the book, a recto,
      -- whatever side it is set on here. So the masters are assigned by
      -- where this page *is*: a recto master on it and alternating from
      -- there, which puts the inner margin on the inside once the pages are
      -- moved. The page the typesetter is on was laid out on the body's
      -- master and is re-laid underneath it, which `switchMasterOnePage`
      -- does for a page with nothing on it yet.
      local odd = not self.oddPage or self:oddPage()
      self.oddPageMaster = odd and "front-right" or "front-left"
      self.evenPageMaster = odd and "front-left" or "front-right"
      self:switchMasterOnePage("front-right")
      s.in_front = true
      s.front_started = false
      s.front_pages = 0
      s.front_marks = 0
      s.books = s.books + 1
      s.chapters_in_book = 0
      s.carried = nil
      s.code = options.code or "FRT"
      s.chapter = ""
      -- Only element children, as `book` does: the whitespace between
      -- divisions is the emitter's layout and not a paragraph.
      elements(content)
      -- The last page is still in the typesetter; `finish` ends it, pads
      -- the front to an even count, and reports the count.
   end)

   --- The table of contents: every book, with the page it begins on.
   --
   -- From what `endPage` collected as the books went by, which is complete
   -- because the front matter is set after them. Each line is the name, a
   -- row of dots and the page number at the margin — `parfillskip` set to
   -- nothing so the last line of the entry is justified like the others,
   -- which is what puts the number at the edge — and the whole line is a
   -- link to the book when the project writes destinations at all.
   local function table_of_contents ()
      local entries = scratch().toc or {}
      if #entries == 0 then
         return
      end
      SILE.settings:temporarily(function ()
         SILE.settings:set("document.parindent", SILE.types.node.glue())
         SILE.settings:set("current.parindent", SILE.types.node.glue())
         SILE.settings:set("typesetter.parfillskip", SILE.types.node.glue())
         SILE.settings:set("document.parskip", SILE.types.node.vglue("2pt"))
         for _, entry in ipairs(entries) do
            local line = function ()
               SILE.typesetter:typeset(entry.name)
               SILE.call("dotfill")
               SILE.typesetter:typeset(entry.page)
            end
            if entry.dest and entry.dest ~= "" and o_anchors() ~= "none" then
               SILE.call("pdf:link", { dest = entry.dest }, line)
            else
               line()
            end
            SILE.call("par")
         end
      end)
   end

   -- One page of the front matter. The first opens on the page the front
   -- began on; each one after it opens a new page. Bookmarked under its own
   -- title, so the outline reads "Title Page, Copyright, Genesis…" and the
   -- front matter never appears in it under a name it does not print.
   self:registerCommand("division", function (options, content)
      local s = scratch()
      if s.in_front then
         if s.front_started then
            if s.front_at_foot then
               -- The page before was set at its foot: the fill is above its
               -- words, so it ends with the break alone. `supereject` would
               -- add a second fill below them, and the words would float
               -- halfway down instead.
               SILE.typesetter:leaveHmode()
               SILE.call("penalty", { penalty = -20000 })
            else
               start_at("next_page")
            end
            -- Built now, so the destination and bookmark below land on the
            -- page this division opens rather than the one it closes.
            SILE.typesetter:leaveHmode()
         end
         s.front_started = true
         s.front_at_foot = false
         local id = options.id or ""
         local dest = anchor(s.code, id)
         if id ~= "" then
            destination(dest, "chapter")
            if options.title and options.title ~= "" and o_anchors() ~= "none" then
               SILE.call("pdf:bookmark", { dest = dest, title = options.title, level = 1 })
               -- Counted so the application can move these to the head of
               -- the outline, where the pages they name are going.
               s.front_marks = (s.front_marks or 0) + 1
            end
         end
         -- A title sits in the upper third of its page rather than at the
         -- head of it: the eye expects the title of a book about a third of
         -- the way down, with more paper above it than a heading gets.
         if id == "title" or id == "halftitle" or id == "presentation" then
            local ok, frame = pcall(SILE.getFrame, "contentA")
            if ok and frame then
               skip((frame:height():tonumber() * 0.22) .. "pt")
            end
         end
         -- A copyright page is set at the foot of its page, where a reader
         -- turning past the title expects the small print — not at the head
         -- of an otherwise empty page, where it reads as a page that ran out.
         -- Explicit glue, so the top of the page does not discard it.
         if id == "copyright" then
            SILE.typesetter:leaveHmode()
            SILE.typesetter:pushExplicitVglue(SILE.types.node.vfillglue())
            s.front_at_foot = true
         end
      end
      -- In a book of Scripture a `\periph` is a division of nothing this
      -- class lays out differently, so its content simply follows on.
      elements(content)
      -- The division's own words first — a heading, usually — and then the
      -- list the build generates.
      if s.in_front and options.id == "toc" then
         table_of_contents()
      end
   end)

   self:registerCommand("heading", function (options, content)
      local selector = "heading." .. (options.style or "s") .. (options.level or "1")
      local s = style(selector)
      -- The verses the section covers, under its heading, as a line of
      -- passage references: the heading, then "1:1–5" in `heading.r1`.
      if options.span and self._bcopts.sectionranges and (options.style or "s") == "s" then
         local plain = {}
         for key, value in pairs(options) do
            if key ~= "span" then
               plain[key] = value
            end
         end
         SILE.call("heading", plain, content)
         SILE.call("heading", { style = "r", level = "1" }, { options.span })
         return
      end
      -- Already set, at the end of the section heading's line.
      if scratch().set_beside == content then
         scratch().set_beside = nil
         return
      end
      -- The passage above ends here, and its study notes are set under it.
      flush_study_notes()
      -- A heading does not run round an initial: what is left of one the
      -- text above was too short for is made room for above the heading.
      if scratch().hang_carry and not scratch().in_note then
         local bs = SILE.settings:get("document.baselineskip").height:tonumber()
         SILE.typesetter:pushVglue((bs * scratch().hang_carry.lines) .. "pt")
         scratch().hang_carry = nil
      end
      -- **A chapter that opens on a heading arrives inside it**, as the
      -- heading's first child. Where its number is set on a line of its own
      -- — the caption, the number and the ornament — that opening belongs
      -- before the heading, not inside its centring and its face: the
      -- chapter, then its first heading. A number that drops, or runs into
      -- the text, stays where it is and is handled where it is set.
      -- **Side-heads.** With a side column, a section heading and the
      -- references under it are not set in the text: they wait for the
      -- paragraph they open and are set beside it. A chapter they carry is
      -- set first, where it is — a dropped number still waits for the
      -- paragraph, as it does under any heading.
      local kind = options.style or "s"
      if side_width() > 0 and (kind == "s" or kind == "r" or kind == "sr") then
         local rest = {}
         for _, child in ipairs(type(content) == "table" and content or {}) do
            if type(child) == "table" and child.command == "chapter" then
               scratch().in_heading = true
               SILE.process({ child })
               scratch().in_heading = false
            else
               rest[#rest + 1] = child
            end
         end
         local waiting = scratch().side_heads or {}
         waiting[#waiting + 1] = { selector = selector, content = rest }
         scratch().side_heads = waiting
         scratch().flush_next = true
         return
      end
      if type(content) == "table" and chapter_on_own_line(self._bcopts) then
         for i, child in ipairs(content) do
            if type(child) == "table" then
               if child.command == "chapter" then
                  SILE.process({ child })
                  local rest = {}
                  for j, other in ipairs(content) do
                     if j ~= i then
                        rest[#rest + 1] = other
                     end
                  end
                  content = rest
               end
               break
            elseif type(child) == "string" and child:match("%S") then
               break
            end
         end
      end
      SILE.call("goodbreak")
      skip(s.space_above)
      -- A heading is never indented: a centred one would sit off centre by
      -- the indent, and a flush one would not be flush.
      SILE.call("noindent")
      scratch().flush_next = true
      local align = alignment(s)
      scratch().in_heading = true
      -- **The parallel passage beside its heading**, when its style says it
      -- is not on a line of its own (`own_line = false`): the section
      -- heading at the left and "(Luke 6:20–23)" at the right of the same
      -- line, as a study Bible sets them.
      local beside = (options.style or "s") == "s" and parallel_beside() or nil
      local function body ()
         styled(selector, function ()
            SILE.process(content)
         end)
         if beside then
            scratch().set_beside = beside.item
            SILE.call("hfill")
            styled(beside.selector, function ()
               SILE.process(beside.item)
            end)
         end
      end
      -- The alignment outside the face and the ink, not inside them: a
      -- colour opens the paragraph with a node of its own, and a centring
      -- begun after it breaks the paragraph first — an empty line above
      -- every heading that is both centred and coloured.
      if beside then
         -- The filler the only stretch on the line, so the passage goes to
         -- the right edge: no ragged margin and no end-of-paragraph fill to
         -- share the space with.
         SILE.settings:temporarily(function ()
            SILE.settings:set("document.rskip", SILE.types.node.glue())
            SILE.settings:set("typesetter.parfillskip", SILE.types.node.glue())
            body()
            SILE.call("par")
         end)
      elseif align then
         SILE.call(align, {}, body)
      else
         body()
      end
      scratch().in_heading = false
      -- A heading is not left standing at the foot of a column (SCR-011), and
      -- the order of these five calls is the whole of how that is arranged.
      --
      -- `\novbreak` comes *before* `\par`, which looks redundant and is not.
      -- It ends the paragraph itself, by way of `leaveHmode`, and then pushes
      -- its penalty — so the penalty is the node immediately after the heading
      -- box. `\par` then sees vertical mode with a penalty on the end of the
      -- queue and returns without doing anything, and that is the point:
      -- reaching it the other way round lets `\par` push `document.parskip`
      -- first, and glue directly after a box is a legal break, so the page
      -- would divide under the heading no matter how many penalties followed.
      --
      -- The penalty after the skip matters for the same reason, one node
      -- further on. `vertical` is what makes both of them land in the
      -- page-breaking list rather than the line-breaking one.
      SILE.call("novbreak")
      SILE.call("par")
      SILE.call("novbreak")
      skip(s.space_below)
      SILE.call("novbreak")
   end)

   self:registerCommand("para", function (options, content)
      -- A chapter label that is a word and a number — "அத்தியாயம் 1" — when
      -- the chapter's number is set with a caption: the word becomes the
      -- caption, in the translation's own language, and the number is the
      -- one the caption is set with. Printed again as a line of its own it
      -- would say the same thing twice.
      scratch().label_caption = nil
      if options.style == "cl" and type(content) == "table" and self._bcopts.chapternumbers then
         local text = ""
         for _, child in ipairs(content) do
            if type(child) == "string" then
               text = text .. child
            end
         end
         local word = label_word(text)
         local o = self._bcopts
         -- Only where a caption is set at all: with the number on a line of
         -- its own. Run into the text, the number has no caption, and the
         -- label is the only place the word is.
         local captioned = chapter_on_own_line(o)
            and ((o.chaptercaption or "") ~= "" or (scratch().code == "PSA" and (o.psalmcaption or "") ~= ""))
         if word and captioned then
            scratch().label_caption = word
            local kept = {}
            for _, child in ipairs(content) do
               if type(child) == "table" then
                  kept[#kept + 1] = child
               end
            end
            content = kept
         end
      end
      local selector = "paragraph." .. (options.style or "p")
      local s = style(selector)
      scratch().verses_in_paragraph = 0
      -- A note's text arrives as a paragraph of its own, after the note's
      -- caller and reference on the same line. Space above it would end
      -- that line and set the text under them.
      local in_note = scratch().in_note
      if not in_note then
         skip(s.space_above)
      end
      -- The first line's indent, when the style gives one. A paragraph that
      -- opens a chapter, or follows a heading, is set flush, as a book sets
      -- it: the indent marks a new paragraph, and those already have a mark.
      local flush = scratch().flush_next
      scratch().flush_next = false
      if type(content) == "table" then
         for _, child in ipairs(content) do
            if type(child) == "table" then
               if child.command == "chapter" then
                  flush = true
               end
               break
            end
         end
      end
      if scratch().pending_drop then
         flush = true
         content = with_pending_drop(content)
      end
      if scratch().side_heads then
         content = side_heads_into(content)
      end
      -- Running round an initial is indent enough: a first-line indent on
      -- top of it would set this line further in than the one above.
      if scratch().hang_carry and not in_note then
         flush = true
      end
      if flush then
         SILE.call("noindent")
      elseif s.first_line_indent then
         SILE.settings:set("current.parindent", SILE.types.node.glue(s.first_line_indent))
      end
      SILE.settings:temporarily(function ()
         local lead = side_lead()
         if s.indent then
            lead = lead + SILE.types.measurement(s.indent):tonumber()
         end
         if lead > 0 then
            SILE.settings:set("document.lskip", SILE.types.node.glue(lead .. "pt"))
         end
         -- The rest of an initial the paragraph before was too short for.
         local sc = scratch()
         if sc.hang_carry and not in_note then
            SILE.settings:set("current.hangIndent", sc.hang_carry.indent)
            SILE.settings:set("current.hangAfter", -sc.hang_carry.lines)
         end
         sc.in_para = not in_note
         -- A chapter label carries the chapter (USJ puts `<chapter>` inside
         -- it) but is not the chapter's text: a number dropped into it would
         -- hang beside the label's one line and down into the text under it,
         -- which makes no room for it. It waits for that text instead.
         sc.in_label = options.style == "cl"
         local align = alignment(s)
         -- The paragraph ends after its style does, not inside it. A colour
         -- closes with a node of its own, and pushed after the paragraph had
         -- ended that node opened an empty one, which the space below then
         -- closed as a blank line: a coloured label with space under it stood
         -- a whole line further off the text than it said.
         local function body ()
            styled(selector, function ()
               SILE.process(content)
            end)
         end
         if align then
            SILE.call(align, {}, body)
         else
            body()
            SILE.call("par")
         end
         sc.in_para = false
         sc.in_label = false
      end)
      -- Before the space below, so a paragraph and the references it gathered
      -- stay one block rather than two separated by it.
      flush_pending_refs()
      if not in_note then
         skip(s.space_below)
      end
   end)

   --- A rule across the column, a tenth of its width in from each side, in
   --- the ornament's ink: above a run of poetry, or below it.
   --
   -- The space under it is the rule's own depth, not a skip: an explicit
   -- skip is a place the page may break, and a rule over a stanza belongs
   -- with the stanza's first line.
   local function stanza_rule (below)
      local o = self._bcopts
      local thick = 0.5
      SILE.typesetter:leaveHmode()
      local rule = SILE.types.node.vbox({})
      rule.height = SILE.types.length(thick)
      rule.depth = SILE.types.length(below or 0)
      rule.outputYourself = function (node, typesetter, _)
         local frame = typesetter.frame
         frame:advancePageDirection(node.height)
         local left, right = frame:left():tonumber(), frame:right():tonumber()
         local inset = (right - left) * 0.1
         local y = frame.state.cursorY
         local ok, ink = pcall(SILE.types.color, o.ornamentrulecolor or "#000000")
         if ok and ink then
            SILE.outputter:pushColor(ink)
         end
         SILE.outputter:drawRule(left + inset, y - thick, right - left - 2 * inset, thick)
         if ok and ink then
            SILE.outputter:popColor()
         end
         frame:advancePageDirection(node.depth)
         frame:newLine()
      end
      SILE.typesetter:pushVbox(rule)
   end

   --- The rule under a run of poetry, if one is open: called as anything
   --- that is not a line of it begins, and as a book ends.
   close_stanza = function ()
      local sc = scratch()
      if sc.stanza_open and not sc.in_note then
         sc.stanza_open = false
         -- With the last line, not at the head of the next page.
         SILE.typesetter:leaveHmode()
         SILE.typesetter:pushVpenalty({ penalty = 10000 })
         skip("7pt")
         stanza_rule()
         skip("5pt")
      end
   end

   self:registerCommand("poetry", function (options, content)
      local selector = "poetry." .. (options.style or "q") .. (options.level or "1")
      local s = style(selector)
      -- The line's own space above goes into the rule over it when there is
      -- one, so nothing between the two is a place the page may break.
      local above = s.space_above or "1pt"
      if self._bcopts.poetryrules and not scratch().in_note and not scratch().stanza_open then
         scratch().stanza_open = true
         skip("5pt")
         stanza_rule(4 + SILE.types.measurement(above):tonumber())
         -- With the first line, not alone at the foot of a page.
         SILE.typesetter:pushVpenalty({ penalty = 10000 })
         above = nil
      end
      scratch().verses_in_paragraph = 0
      if scratch().pending_drop then
         content = with_pending_drop(content)
      end
      if scratch().side_heads then
         content = side_heads_into(content)
      end
      skip(above)
      local align = alignment(s)
      -- An indent on a poetry line is a first-line indent of the whole line,
      -- so it is glue at the start rather than a left skip: a line that wraps
      -- should hang, which is what a reader expects of verse.
      -- The lines after a line that opened with a dropped initial make room
      -- for the rest of it: each is its own paragraph, and the hang the
      -- initial set ends with the first.
      local sc = scratch()
      -- Inside `temporarily`, so the hang ends with this line: a setting
      -- left behind would hang every paragraph after it.
      SILE.settings:temporarily(function ()
         if side_lead() > 0 then
            SILE.settings:set("document.lskip", SILE.types.node.glue(side_lead() .. "pt"))
         end
         if sc.hang_carry then
            SILE.settings:set("current.hangIndent", sc.hang_carry.indent)
            SILE.settings:set("current.hangAfter", -sc.hang_carry.lines)
         end
         if s.indent and not align and self._bcopts.poetryindent then
            SILE.call("glue", { width = s.indent })
         end
         sc.in_poetry = true
         styled(selector, function ()
            if align then
               SILE.call(align, {}, function ()
                  SILE.process(content)
               end)
            else
               SILE.process(content)
               SILE.call("par")
            end
         end)
         sc.in_poetry = false
      end)
      skip(s.space_below)
   end)

   -- A list item is indented as a block, not as a first line. `\li2` inside a
   -- narrow column wraps, and a wrapped item whose second line returns to the
   -- margin has lost the only thing its indent was saying. So this is `lskip`
   -- and not the leading glue poetry uses, where hanging is the point.
   self:registerCommand("item", function (options, content)
      local selector = "list." .. (options.style or "li") .. (options.level or "1")
      local s = style(selector)
      skip(s.space_above)
      SILE.settings:temporarily(function ()
         local lead = side_lead()
         if s.indent then
            lead = lead + SILE.types.measurement(s.indent):tonumber()
         end
         if lead > 0 then
            SILE.settings:set("document.lskip", SILE.types.node.glue(lead .. "pt"))
         end
         -- No first-line indent on top of the left skip: an item's first line
         -- starts where the rest of it does.
         SILE.settings:set("current.parindent", SILE.types.node.glue())
         SILE.settings:set("document.parindent", SILE.types.node.glue())
         styled(selector, function ()
            SILE.process(content)
            SILE.call("par")
         end)
      end)
      flush_pending_refs()
      skip(s.space_below)
   end)

   self:registerCommand("table", function (_, content)
      skip(TABLE.around)
      SILE.settings:temporarily(function ()
         SILE.settings:set("document.lskip", SILE.types.node.glue())
         SILE.settings:set("document.rskip", SILE.types.node.glue())
         SILE.settings:set("document.parindent", SILE.types.node.glue())
         SILE.settings:set("current.parindent", SILE.types.node.glue())
         -- Nothing in a row stretches, so justification has nothing to do and
         -- would only report the row as underfull on every line.
         SILE.settings:set("document.spaceskip", nil)

         local rows = measure_table(content)
         local widths, columns = column_widths(rows)

         local total = (columns - 1) * TABLE.gutter:tonumber()
         for i = 1, columns do
            total = total + widths[i]
         end
         local measure = SILE.typesetter.frame:width():tonumber()
         if total > measure then
            SU.warn(
               ("table is %.1fpt wide in a %.1fpt column and will run past it; "):format(
                  total,
                  measure
               ) .. "shorten a cell or set the book in one column"
            )
         end

         for index, row in ipairs(rows) do
            set_row(row, widths)
            if index < #rows then
               skip(TABLE.leading)
            end
         end
      end)
      skip(TABLE.around)
   end)

   -- `row` and `cell` are read by `measure_table` rather than processed, so
   -- they are registered only to keep SILE from reporting them unknown if one
   -- ever reaches the processor on its own. A cell outside a table has no
   -- column to belong to, and setting its text is the most honest thing left.
   self:registerCommand("row", function (_, content)
      elements(content)
      SILE.call("par")
   end)

   self:registerCommand("cell", function (_, content)
      SILE.process(content)
   end)

   self:registerCommand("break", function (_, _)
      -- In Scripture `\b` is the space between stanzas, and a whole line
      -- there opens a hole in a column. In front matter it is how a page is
      -- spaced at all — room to write a name in, a gap before the ISBNs —
      -- and four points of it is nothing: a publisher typed three in a row
      -- to get a line's worth. There it is the blank line USFM says it is.
      if scratch().in_front then
         SILE.typesetter:leaveHmode()
         SILE.typesetter:pushExplicitVglue(SILE.types.node.vglue(SILE.settings:get("document.baselineskip").height:absolute()))
      else
         skip("4pt")
      end
   end)

   self:registerCommand("chapter", function (options, _)
      -- `n` arrives as a string and stays one all the way into chapterverse.
      -- Spike F-9: anything SILE later stringifies must already be a string,
      -- or the running head renders "table: 0x55f…".
      -- `n` is passed as an option as well as as content: the content is what
      -- gets set, and `bc:chapter` needs the number itself to name the
      -- chapter's anchor. Reading it back out of the content would work and
      -- would be the only place in this file that parsed its own output.
      SILE.call("bc:chapter", { n = tostring(options.n or "") }, { tostring(options.n or "") })
   end)

   -- The chapter number, four ways: in the text with the first line running
   -- into it (the default), on a line of its own, dropped into the lines
   -- that follow, or any of those inside a rule. The `chapter` style
   -- decides; see `docs/GUIDE.md` for what each key does.
   self:registerCommand("bc:chapter-number", function (_, content)
      local s = style("chapter")
      local placement = self._bcopts.chapterplacement
      if placement == "left_margin" or placement == "right_margin" then
         -- In the margin beside the line the chapter begins on, set plainly
         -- in its style: no line of its own, no drop, no border. The text
         -- opens the chapter itself.
         SILE.call("noindent")
         margin_number(placement, "chapter", content)
         return
      end
      local boxed = SU.boolean(s.border, false)
      if self._bcopts.chapternumerals == "roman" then
         local n = tonumber(SU.ast.contentToString(content))
         if n then
            content = { roman(n) }
         end
      end
      local function number ()
         if boxed then
            bordered(s.border_width or "0.5pt", function ()
               styled("chapter", function ()
                  SILE.process(content)
               end)
            end, nil, s.border_color, s.border_gap)
         else
            styled("chapter", function ()
               SILE.process(content)
            end)
         end
      end

      local drops = self._bcopts.dropcaps
      local number_drops = drops and self._bcopts.dropcapof == "chapter_number"
      if SU.boolean(s.own_line, false) or (drops and not number_drops) then
         -- On a line of its own, with the style's space around it and its
         -- alignment along it. Also when the initial drops: the number used
         -- to be the large thing at the chapter's corner, and two large
         -- things at one corner would fight. Through `dropped`, because the
         -- chapter's anchor has already opened the paragraph — with the
         -- paragraph indent — and the number's line must not carry that.
         -- The anchors go into the first line set here, not back after it:
         -- left in the paragraph after the number they would open it, and a
         -- heading that follows would start its centring after them.
         local anchors = take_anchors()
         -- A band: the opening between two rules the column wide, as a
         -- reference Bible sets it. The upper one is left out at the head of
         -- a column, where the rule under the running head already stands.
         local band = self._bcopts.chapterornament == "band"
         local function band_rule ()
            local thick = thickness(s.border_width or "0.5pt")
            local o = self._bcopts
            SILE.call("par")
            push_block({
               height = SILE.types.length(thick),
               depth = SILE.types.length(0),
               outputYourself = function (_, typesetter, _)
                  local f = typesetter.frame
                  local y = f.state.cursorY:tonumber()
                  if y > f:top():tonumber() + 1 then
                     in_rule_ink(o, function ()
                        SILE.outputter:drawRule(f:left():tonumber(), y, f:width():tonumber(), thick)
                     end, o.ornamentrulecolor)
                  end
                  f:advancePageDirection(thick)
               end,
            })
         end
         do
            skip(s.space_above)
            if band then
               band_rule()
               skip("4pt")
            end
            SILE.call("noindent")
            -- The caption on a line above the number when its style gives
            -- it one; otherwise before the number on the number's line.
            local caption = chapter_caption(self._bcopts)
            local c = style("chapter_caption")
            local above = caption ~= "" and SU.boolean(c.own_line, false)
            if above then
               SILE.call(alignment(c) or alignment(s) or ALIGNMENT.start, {}, function ()
                  put_anchors(anchors)
                  anchors = {}
                  styled("chapter_caption", function ()
                     SILE.typesetter:typeset(caption)
                  end)
                  SILE.call("par")
               end)
               skip(c.space_below)
               SILE.call("noindent")
            end
            SILE.call(alignment(s) or ALIGNMENT.start, {}, function ()
               put_anchors(anchors)
               if caption ~= "" and not above then
                  styled("chapter_caption", function ()
                     SILE.typesetter:typeset(caption)
                  end)
                  SILE.call("kern", { width = c.gap_after or "0.3em" })
               end
               number()
               SILE.call("par")
            end)
            if band then
               skip("3pt")
               band_rule()
            end
            title_ornament(self._bcopts, s, self._bcopts.chapterornament)
            skip(s.space_below)
            -- The text that follows opens a chapter, not a paragraph in the
            -- middle of one: flush, as the first paragraph under a heading.
            SILE.call("noindent")
         end
         return
      end

      if number_drops then
         -- Dropped into the text as an initial would be, and for the same
         -- reason reopening the paragraph. The style's face goes to the
         -- package as font options and its size does not: the package sets
         -- the size that spans the lines, and a `\font` inside with the
         -- style's own size would undo that.
         -- The gap between the figure and the text is the style's
         -- `gap_after`. The package without `join` hangs the text hard
         -- against the figure; with it, every line but the first stands
         -- `standoff` off, and a kern of the same width gives the first
         -- line the same gap.
         local gap = s.gap_after or "4pt"
         local drop = function ()
            local lines = tonumber(self._bcopts.dropcaplines) or 3
            local opts = {
               lines = lines,
               join = true,
               standoff = gap,
            }
            for key, value in pairs(face(s) or {}) do
               if key ~= "size" then
                  opts[key] = value
               end
            end
            if s.color then
               opts.color = s.color
            end
            SILE.call("dropcap", opts, content)
            SILE.call("kern", { width = gap })
            -- As the letter initial does: the paragraph has to run to that
            -- many lines, or the ones after it make room for the rest.
            scratch().initial_lines = lines
            scratch().initial_hang = SILE.settings:get("current.hangIndent")
         end
         -- A chapter that opens on a heading carries its number inside the
         -- heading; dropped there it would hang beside the heading, in the
         -- heading's face. It waits for the first paragraph instead, as the
         -- printed page has it: the heading, then the figure in the text.
         -- So does one set between blocks, in no paragraph at all: what a
         -- hidden chapter label (`\cl`) leaves behind is its anchor, and so
         -- does one inside a label that is printed.
         local sc = scratch()
         if sc.in_heading or sc.in_label or not (sc.in_para or sc.in_poetry) then
            sc.pending_drop = drop
            return
         end
         dropped(drop)
         return
      end

      SILE.call("noindent")

      if s.gap_before then
         SILE.call("kern", { width = s.gap_before })
      end
      number()
      SILE.call("kern", { width = s.gap_after or "4pt" })
   end)

   -- The chapter's opening initial: its first syllable, marked by the
   -- emitter. Dropped when the option says so; plain text otherwise, and in
   -- both cases followed by the rest of the word with nothing between, since
   -- the document put nothing between.
   self:registerCommand("initial", function (_, content)
      -- Only when the first letter is the dropped thing. When the number
      -- is, the letter stays: two initials at one corner would be the fight
      -- the number moved off the line to avoid.
      if not self._bcopts.dropcaps or self._bcopts.dropcapof == "chapter_number" then
         -- The space before the letter was left out for the drop, and with
         -- no drop it is wanted when a verse number stands before it: set
         -- without it, verse 1 reads "1Now".
         -- Adjacent when nothing with width has come between: a colour
         -- switch for red letters is a node, and has none.
         local after = scratch().after_verse_number
         local nodes = SILE.typesetter.state.nodes
         local adjacent = after ~= nil and after <= #nodes
         for k = (after or 0) + 1, #nodes do
            local w = nodes[k].width
            if w and (type(w) == "number" and w or w:tonumber()) ~= 0 then
               adjacent = false
            end
         end
         if adjacent then
            -- Not a place to break: the number would be left at the end of
            -- a line, apart from the verse it numbers.
            SILE.call("penalty", { penalty = 10000 })
            SILE.typesetter:typeset(" ")
         end
         SILE.process(content)
         return
      end
      -- **The initial has to be the first thing in its paragraph, and it is
      -- not.** The verse anchor comes before it — a PDF destination and the
      -- running head's note of where the verse is — and pushing those opens
      -- the paragraph: SILE's `newPar` runs on the first node, pushes the
      -- paragraph indent, and copies `current.hangIndent` into what the
      -- line-breaker reads. By the time `\dropcap` sets it, nobody copies it
      -- again, and the result is the initial hanging in the margin with the
      -- text at the margin beside it. Upstream never sees this because
      -- nothing precedes `\dropcap` there.
      --
      -- So the paragraph is put back to unopened: its nodes are taken off,
      -- the package opens it — with the hang set and no indent — and the
      -- anchors go back in after the initial, a few points to the right of
      -- where they were. The first two nodes are `newPar`'s own, the zero
      -- box and the indent glue, and are not kept.
      -- `join` sets the first line hard against the initial, which is right
      -- for a letter that is the start of its word; the standoff applies to
      -- the lines below it.
      local lines = tonumber(self._bcopts.dropcaplines) or 3
      -- In the `initial` style's face and colour; its size is the package's,
      -- which sets the size that spans the lines. A border, when it asks for
      -- one, is drawn round the letter at that size.
      local s = style("initial")
      local opts = { lines = lines, join = true }
      for key, value in pairs(face(s) or {}) do
         if key ~= "size" then
            opts[key] = value
         end
      end
      if s.color then
         opts.color = s.color
      end
      local letter = content
      local border = SU.boolean(s.border, false)
      if border or s.background then
         letter = function ()
            bordered(border and (s.border_width or "0.5pt") or "0pt", function ()
               SILE.process(content)
            end, s.background, s.border_color, s.border_gap)
         end
      end
      if border or s.background then
         -- A block's top meets the top of the first line's tallest
         -- letters, whatever the script. The package sizes the initial by
         -- the letter's own height, which in Latin is a capital's and
         -- meets the line; a Tamil initial such as ஆ stands lower than the
         -- vowel signs over the letters beside it, and the block stopped
         -- short of them. So the size is worked out here: the block runs
         -- from the last line's baseline up through every line above it
         -- and the first line's height.
         local o = self._bcopts
         local item = scratch().book_items and scratch().book_items[scratch().book_index]
         local sample = type(item) == "table" and SU.ast.contentToString(item) or ""
         local chars = utf8_chars((sample:gsub("%s+", " ")))
         sample = table.concat(chars, "", 1, math.min(#chars, 60))
         local first = SILE.typesetter:makeHbox(function ()
            SILE.typesetter:typeset(sample)
         end).height:tonumber()
         local body = SILE.settings:get("font.size")
         local function total (size)
            -- In the initial's own face, as the package will set it.
            local font = { size = size .. "pt" }
            for key, value in pairs(face(s) or {}) do
               if key ~= "size" then
                  font[key] = value
               end
            end
            local box = SILE.typesetter:makeHbox(function ()
               SILE.call("font", font, function ()
                  letter()
               end)
            end)
            return box.height:tonumber() + box.depth:tonumber()
         end
         local fixed = 2 * (SILE.types.measurement(border and (s.border_width or "0.5pt") or "0pt"):tonumber() + 1.5)
         local per_point = (total(body) - fixed) / body
         local want = (tonumber(o.dropcaplines) - 1) * SILE.types.measurement("1bs"):tonumber() + first
         if per_point > 0 and first > 0 then
            opts.size = ((want - fixed) / per_point) .. "pt"
         end
      end
      dropped(function ()
         SILE.call("dropcap", opts, letter)
      end)
      -- For the padding above: this paragraph has to run to that many lines.
      scratch().initial_lines = lines
      -- Or, in poetry, the lines after it have to make room for the rest.
      scratch().initial_hang = SILE.settings:get("current.hangIndent")
   end)

   self:registerCommand("verse", function (options, _)
      SILE.call("bc:verse", { start = options.start }, { tostring(options.n or "") })
   end)

   self:registerCommand("bc:verse-number", function (_, content)
      local s = style("verse")
      local placement = self._bcopts.verseplacement
      if placement == "left_margin" or placement == "right_margin" then
         -- In the margin beside the line the verse begins on, so the text
         -- runs clear of it — the number is not raised there, since it is
         -- not sitting among words.
         margin_number(placement, "verse", content)
         -- The space the text puts after a verse number belongs to the
         -- number; with the number in the margin, a line the verse opens
         -- would start a space in from the lines under it. The next run of
         -- text is set without it.
         local t = SILE.typesetter
         local own = rawget(t, "typeset")
         t.typeset = function (self_, text)
            t.typeset = own
            text = text:gsub("^%s+", "")
            if text == "" then
               return
            end
            return t:typeset(text)
         end
         return
      end
      SILE.call("raise", { height = s.raise or "0pt" }, function ()
         styled("verse", function ()
            SILE.process(content)
         end)
      end)
      SILE.call("kern", { width = "0.13em" })
      -- Where the number ends, so a chapter's first letter after it knows
      -- to put back the space before it (see `initial`).
      scratch().after_verse_number = #SILE.typesetter.state.nodes
   end)

   self:registerCommand("char", function (options, content)
      -- An unstyled character marker still processes its content. \wj is the
      -- example that matters: red-letter text is a style a publisher may set
      -- and may equally leave alone, and either way the words are Scripture.
      styled("character." .. (options.style or ""), function ()
         SILE.process(content)
      end)
   end)

   -- Hidden rather than omitted from the document: a publisher who turns
   -- footnotes back on gets them without a re-emission, and the application's
   -- warning about an unsupported marker inside a note stays true either way.
   --
   -- A hidden note does not take a mark either. Leaving the sequence to run
   -- would number the notes that are printed 3, 7, 11 — which is not what
   -- "hidden" means anywhere else in this class.
   self:registerCommand("note", function (options, content)
      -- A study note waits for the end of its passage, where it is set with
      -- the others; it has no caller in the text.
      if options.style == "ef" then
         if self._bcopts.studynotes and not scratch().in_note then
            local s = scratch()
            s.study_notes = s.study_notes or {}
            table.insert(s.study_notes, { origin = options.origin, content = content })
         end
         return
      end
      if not self._bcopts.footnotes then
         return
      end
      local selector = "note." .. (options.style or "f")
      local mark = caller_for(options.caller, "note", self._bcopts.footnotecallers)
      typeset_caller(mark, selector)
      insert_note(selector, mark, options.origin, function ()
         elements(content)
      end)
   end)

   -- A cross-reference is not a footnote (SCR-004), and the three placements
   -- are the whole of the difference a publisher can see. Its own sequence in
   -- every one of them, so a page carrying both apparatus reads `1` for a note
   -- and `a` for a reference rather than interleaving one count between them.
   self:registerCommand("xref", function (options, content)
      if not self._bcopts.crossrefs then
         return
      end
      local placement = self._bcopts.crossrefplacement
      -- A reference set in the text *is* its own mark: there is nothing for a
      -- caller to point at, and one would be a mark beside the thing it marks.
      local kind = placement == "inline" and "none" or self._bcopts.crossrefcallers
      local mark = caller_for(options.caller, "ref", kind)

      if placement == "inline" then
         styled("reference", function ()
            SILE.typesetter:typeset("[")
            SILE.process(content)
            SILE.typesetter:typeset("]")
         end)
         return
      end

      if placement == "end_of_paragraph" then
         typeset_caller(mark, "reference")
         table.insert(scratch().pending_refs, {
            mark = mark,
            origin = options.origin,
            content = content,
         })
         return
      end

      typeset_caller(mark, "reference")
      insert_note("reference", mark, options.origin, function ()
         SILE.process(content)
      end)
   end)

   self:registerCommand("sidebar", function (options, content)
      if not self._bcopts.sidebars or scratch().in_note then
         return
      end
      sidebar(options.category, content)
   end)

   self:registerCommand("figure", function (options, content)
      SILE.call("par")
      skip("4pt")
      -- S0.7 established that PNG, JPG and vector PDF all place, and that an
      -- included PDF brings its whole page box with it.
      --
      -- **One width, and no branch on `size`.** USFM's two values are `col`
      -- and `span`, and `100%fw` is the frame the text is flowing through — so
      -- in a single column it is the measure, which is what `span` asks for,
      -- and in two it is the column, which is what `col` asks for. There is no
      -- mid-flow way to reach across a gutter, so a two-column `span` cannot
      -- be honoured; the application says so once, in pre-flight, rather than
      -- this file quietly setting it narrow. The branch that used to be here
      -- had the same value on both sides.
      --
      -- **And no `pcall`.** It used to wrap this, and a project naming two
      -- figures that did not exist built to "completed" with two holes in the
      -- PDF. Every reason a figure will not draw — absent, outside the
      -- project, not an image — is now a diagnostic before the backend is
      -- started, so anything that fails here is a surprise and should behave
      -- like one.
      SILE.call("img", { src = options.src, width = "100%fw" })
      if content and #content > 0 then
         SILE.call("par")
         styled("caption", function ()
            SILE.process(content)
         end)
      end
      SILE.call("par")
      skip("4pt")
   end)

   -- Milestones are not tree-shaped and carry no appearance of their own; they
   -- are preserved in the contract so a later release can act on them.
   self:registerCommand("milestone", function (_, _) end)

   -- Rendered inert rather than dropped. The application has already warned
   -- about it (FUN-003); showing nothing here would make the warning look
   -- wrong to anyone comparing the log against the page.
   self:registerCommand("unsupported", function (_, _) end)

   -- Anything set as a block of its own ends a run of poetry, so the rule
   -- under it goes in first. A blank line (`\b`) between stanzas does not.
   for _, name in ipairs({ "heading", "para", "item", "table", "sidebar", "figure", "division" }) do
      local command = SILE.Commands[name]
      SILE.Commands[name] = function (options, content)
         close_stanza()
         return command(options, content)
      end
   end
end

return class
