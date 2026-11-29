//! The chapter number's own decisions, read off the page (GUI-004, STY-005).
//!
//! Every one of these is a claim about *where* something is — the number on
//! a line by itself, a rule round it, the text starting further along, the
//! next chapter at the top of the next column or page — so every one is
//! measured rather than asserted from the argument list. And each is measured
//! in one column and in two, because a column break and a page break are
//! the same command in one and different commands in two, and the difference
//! is where the bugs live.
//!
//! Skipped, loudly, when no backend is installed.

mod common;

use biblecompose_app::{build, project, BuildReporter, BuildRequest, BuildState, CancelToken};
use biblecompose_testkit::pdf::{Line, Mark, Pdf, Rule};
use camino::Utf8PathBuf;
use common::{have_backend, BODY};

/// Two short chapters: enough lines for an initial to drop into, few enough
/// that both fit on one page in either column count, and no notes, so the
/// only rules on a page are the ones a border draws.
const TWO_CHAPTERS: &str = concat!(
    "\\id GEN\n\\h Genesis\n\\c 1\n\\p\n",
    "\\v 1 In the beginning God created the heavens and the earth.\n",
    "\\v 2 Now the earth was formless and void, and darkness was over the ",
    "surface of the deep. And the Spirit of God was hovering over the ",
    "surface of the waters.\n",
    "\\v 3 And God said, Let there be light, and there was light.\n",
    "\\v 4 God saw that the light was good, and He separated the light from ",
    "the darkness.\n",
    "\\v 5 God called the light day, and the darkness He called night. And ",
    "there was evening, and there was morning, the first day.\n",
    "\\c 2\n\\p\n",
    "\\v 1 Thus the heavens and the earth were completed in all their vast ",
    "array.\n",
    "\\v 2 And by the seventh day God had finished the work He had been ",
    "doing; so on that day He rested from all His work.\n",
    "\\v 3 Then God blessed the seventh day and sanctified it, because on ",
    "that day He rested from all the work of creation that He had ",
    "accomplished.\n",
);

/// The size the built-in sheet gives the number, which is how it is found.
const NUMBER: f64 = 21.0;

/// One build, with what the page looks like.
struct Built {
    _guard: tempfile::TempDir,
    lines: Vec<Line>,
    rules: Vec<Rule>,
    /// The text block's left and right edges on page 1, a recto.
    left: f64,
    right: f64,
    gap: f64,
    columns: usize,
    top: f64,
}

impl Built {
    /// The left and right edges of column `i` (from 0) on page 1.
    fn column(&self, i: usize) -> (f64, f64) {
        let n = self.columns as f64;
        let width = (self.right - self.left - self.gap * (n - 1.0)) / n;
        let left = self.left + i as f64 * (width + self.gap);
        (left, left + width)
    }

    /// The mark that is chapter `n`'s number, at whatever size it was set.
    fn number(&self, n: &str) -> &Mark {
        self.lines
            .iter()
            .flat_map(|l| &l.marks)
            .filter(|m| m.text == n && m.size > BODY * 1.5)
            .min_by(|a, b| a.page.cmp(&b.page).then(b.y.partial_cmp(&a.y).unwrap()))
            .unwrap_or_else(|| panic!("chapter {n}'s number is on a page"))
    }

    /// The line a mark sits on.
    fn line_of(&self, mark: &Mark) -> &Line {
        self.lines
            .iter()
            .find(|l| l.page == mark.page && l.y.to_bits() == mark.y.to_bits())
            .expect("a mark is on a line")
    }

    /// Where the text starts after a chapter's number, on its line or the
    /// line after when the number has one to itself. On the number's line
    /// that is the first mark after it — verse 1's number when it is
    /// numbered, which is raised and so read as a line of its own — since
    /// the space after that number stretches with the line and the
    /// chapter number's own gap does not.
    fn text_after(&self, n: &str) -> f64 {
        let number = self.number(n);
        let on_line = self
            .lines
            .iter()
            .filter(|l| l.page == number.page && (l.y - number.y).abs() < 8.0)
            .flat_map(|l| &l.marks)
            .filter(|m| !std::ptr::eq(*m, number) && m.x > number.x)
            .map(|m| m.x)
            .fold(f64::INFINITY, f64::min);
        if on_line.is_finite() {
            return on_line;
        }
        let body = |l: &Line| {
            l.marks
                .iter()
                .filter(|m| (m.size - BODY).abs() < 0.01)
                .map(|m| m.x)
                .fold(f64::INFINITY, f64::min)
        };
        self.lines
            .iter()
            .filter(|l| l.page == number.page && l.y < number.y)
            .map(body)
            .find(|x| x.is_finite())
            .expect("text follows the number")
    }

    /// Pages that carry body text.
    fn pages_with_text(&self) -> Vec<usize> {
        let mut pages: Vec<usize> = self
            .lines
            .iter()
            .filter(|l| l.sizes().iter().any(|s| (s - BODY).abs() < 0.01))
            .map(|l| l.page)
            .collect();
        pages.dedup();
        pages
    }
}

/// A bare project of two chapters, with the styles given.
fn built(columns: usize, styles: &str) -> Built {
    built_with(columns, styles, "drop_caps = false")
}

/// The same, with a line of the `[contents]` settings chosen.
fn built_with(columns: usize, styles: &str, contents: &str) -> Built {
    built_on(columns, "", styles, contents)
}

/// And with a line of the `[page]` settings as well.
fn built_on(columns: usize, page: &str, styles: &str, contents: &str) -> Built {
    built_from(TWO_CHAPTERS, columns, page, styles, contents)
}

/// And from any USFM at all.
fn built_from(usfm: &str, columns: usize, page: &str, styles: &str, contents: &str) -> Built {
    let guard = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(guard.path().to_path_buf()).expect("UTF-8 temp path");
    std::fs::write(root.join("GEN.usfm").as_std_path(), usfm).expect("the book");
    std::fs::write(
        root.join("biblecompose.toml").as_std_path(),
        // Genesis alone: these are measurements of a body page, and the
        // built-in front matter a project is given would put a title page
        // and a contents page in front of the one being measured.
        format!(
            "schema_version = 1\n[books]\ninclude = [\"GEN\"]\n[page]\ncolumns = {columns}\n{page}\n[contents]\n{contents}\n"
        ),
    )
    .expect("the settings");
    std::fs::write(root.join("styles.toml").as_std_path(), styles).expect("the styles");

    let opened = project::open(&root);
    assert!(
        !opened.blocked(),
        "{:?}",
        opened
            .diagnostics
            .iter()
            .map(|d| d.to_string())
            .collect::<Vec<_>>()
    );
    let mut request = BuildRequest::new(root.clone(), root.join("out.pdf"));
    request.settings = opened.settings.clone();
    request.styles = opened.styles.clone();
    request.prior = opened.diagnostics.clone();

    let (mut reporter, _events) = BuildReporter::new();
    let report = build(
        &opened.document,
        &request,
        &CancelToken::new(),
        &mut reporter,
    );
    assert_eq!(
        report.state,
        BuildState::Succeeded,
        "{:?}",
        report
            .diagnostics
            .iter()
            .map(|d| d.to_string())
            .collect::<Vec<_>>()
    );
    let raw =
        std::fs::read(report.output.as_ref().expect("a PDF").as_std_path()).expect("read the PDF");

    let page = &opened.settings.page;
    Built {
        _guard: guard,
        lines: Pdf::lines(&raw),
        rules: Pdf::rules(&raw),
        left: page.margin_inner.points(),
        right: page.size.width.points() - page.margin_outer.points(),
        gap: page.column_gap.points(),
        columns,
        top: -page.margin_top.points(),
    }
}

/// Both column counts, because that is the whole point of testing twice.
const COLUMNS: [usize; 2] = [1, 2];

/// **On its own line, where the alignment says.** The number's line holds
/// nothing else, and centred means centred in the *column*, not the page.
#[test]
fn the_number_takes_its_own_line_where_it_is_told() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        for (align, expect) in [("start", "left"), ("center", "middle"), ("end", "right")] {
            let b = built(
                columns,
                &format!("[chapter]\nown_line = true\nalign = \"{align}\"\n"),
            );
            let number = b.number("1");
            let line = b.line_of(number);
            assert_eq!(
                line.sizes(),
                vec![NUMBER],
                "{columns} columns, {align}: the number shares its line with nothing: {:?}",
                line.text()
            );
            let (l, r) = b.column(0);
            let middle = (l + r) / 2.0;
            match expect {
                "left" => assert!(
                    (number.x - l).abs() < 2.0,
                    "{columns} columns: at the margin: {} against {l}",
                    number.x
                ),
                "middle" => assert!(
                    (number.x - middle).abs() < 15.0,
                    "{columns} columns: centred in the column: {} against {middle}",
                    number.x
                ),
                _ => assert!(
                    number.x > r - 25.0 && number.x < r,
                    "{columns} columns: against the right edge: {} against {r}",
                    number.x
                ),
            }
            // And the text begins on the next line, at the margin — the
            // verse number first, which is the line's leftmost mark.
            let next = b
                .lines
                .iter()
                .filter(|x| x.page == number.page && x.y < number.y)
                .max_by(|a, c| a.y.partial_cmp(&c.y).unwrap())
                .expect("a line follows the number");
            let text = next.left();
            assert!(
                (text - l).abs() < 2.0,
                "{columns} columns: the line after an own-line number starts at the margin: {text} against {l}"
            );
        }
    }
}

/// **The gaps are the widths they say.** Measured as a difference against a
/// build without them, so the glyph's own width cancels out.
#[test]
fn the_gaps_before_and_after_are_what_they_say() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        let plain = built(columns, "");
        let after = built(columns, "[chapter]\ngap_after = \"30pt\"\n");
        // The default after-gap is 4pt, so 30pt moves the text 26pt.
        let moved = after.text_after("1") - plain.text_after("1");
        assert!(
            (moved - 26.0).abs() < 1.5,
            "{columns} columns: gap_after 30pt moves the text 26pt further than the 4pt default: {moved}"
        );

        let before = built(columns, "[chapter]\ngap_before = \"20pt\"\n");
        let shifted = before.number("1").x - plain.number("1").x;
        assert!(
            (shifted - 20.0).abs() < 1.0,
            "{columns} columns: gap_before 20pt moves the number 20pt: {shifted}"
        );
    }
}

/// **A border is four rules round the number, as thick as it says.** The
/// fixture has no notes, so a page without a border has no rules at all.
#[test]
fn a_border_is_drawn_round_the_number() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        let plain = built(columns, "");
        assert!(
            plain.rules.iter().all(|r| r.page != 1),
            "{columns} columns: nothing draws a rule on an unbordered page: {:?}",
            plain.rules
        );

        let b = built(
            columns,
            "[chapter]\nborder = true\nborder_width = \"1.5pt\"\n",
        );
        let number = b.number("1");
        let near: Vec<&Rule> = b
            .rules
            .iter()
            .filter(|r| {
                r.page == number.page
                    && (r.x1 - number.x).abs() < 40.0
                    && (r.y1 - number.y).abs() < 40.0
            })
            .collect();
        assert_eq!(
            near.len(),
            4,
            "{columns} columns: four rules round the number at ({}, {}): near {near:?}; all {:?}",
            number.x,
            number.y,
            b.rules
        );
        // Two of them run across and two stand, every one as thick as asked
        // and longer than the number is wide.
        assert!(
            near.iter()
                .all(|r| (r.thickness - 1.5).abs() < 0.05 && r.length() > 10.0),
            "{columns} columns: {near:?}"
        );
        assert_eq!(
            near.iter().filter(|r| r.is_horizontal()).count(),
            2,
            "{near:?}"
        );
        assert_eq!(
            near.iter().filter(|r| r.is_vertical()).count(),
            2,
            "{near:?}"
        );
        // And the number is inside them: a rule stands to its left, a rule
        // runs above its baseline and one below.
        let left = near
            .iter()
            .map(|r| r.x1.min(r.x2))
            .fold(f64::INFINITY, f64::min);
        let top = near
            .iter()
            .map(|r| r.y1.max(r.y2))
            .fold(f64::NEG_INFINITY, f64::max);
        let bottom = near
            .iter()
            .map(|r| r.y1.min(r.y2))
            .fold(f64::INFINITY, f64::min);
        assert!(
            left < number.x && top > number.y && bottom < number.y,
            "{columns} columns: the rules ({left}, {top}..{bottom}) enclose the number ({}, {})",
            number.x,
            number.y
        );
    }
}

/// **With the Contents tab's drop cap set to the chapter number, the number
/// drops** — set large, with the first lines indented past it and a later
/// one back at the margin — and the text's own initial does not drop beside
/// it.
#[test]
fn the_number_can_drop_into_the_text() {
    if !have_backend() {
        return;
    }
    const NUMBER_DROPS: &str = "drop_caps = true\ndrop_cap_of = \"chapter_number\"";
    for columns in COLUMNS {
        let b = built_with(columns, "", NUMBER_DROPS);
        let number = b.number("1");
        assert!(
            number.size > BODY * 2.5,
            "{columns} columns: a dropped number is set large: {}pt",
            number.size
        );

        // Lines of body text on page 1, top down.
        let mut body: Vec<&Line> = b
            .lines
            .iter()
            .filter(|l| l.page == 1 && l.sizes().iter().any(|s| (s - BODY).abs() < 0.01))
            .collect();
        body.sort_by(|a, b| b.y.partial_cmp(&a.y).unwrap());
        let text_left = |l: &Line| {
            l.marks
                .iter()
                .filter(|m| m.size <= BODY + 0.1)
                .map(|m| m.x)
                .fold(f64::INFINITY, f64::min)
        };
        let (l, _) = b.column(0);
        assert!(
            text_left(body[0]) > l + 5.0 && text_left(body[1]) > l + 5.0,
            "{columns} columns: the first lines are indented past the number: {} and {} against {l}",
            text_left(body[0]),
            text_left(body[1])
        );
        assert!(
            body.iter()
                .skip(3)
                .any(|line| (text_left(line) - l).abs() < 0.5),
            "{columns} columns: a later line returns to the margin"
        );

        // The number is the one dropped thing: no large `I` from "In the
        // beginning".
        let big: Vec<&Mark> = b
            .lines
            .iter()
            .flat_map(|l| &l.marks)
            .filter(|m| m.size > BODY * 2.0)
            .collect();
        assert!(
            big.iter().all(|m| m.text != "I"),
            "{columns} columns: only the number drops: {:?}",
            big.iter().map(|m| &m.text).collect::<Vec<_>>()
        );
    }
}

/// **A dropped number clears a chapter label** (`\cl`). USJ puts the chapter
/// inside the label's paragraph, and a number dropped there hung beside the
/// label's one line and down into the text, which was set at the margin
/// underneath it: the figure and the first words on top of each other. The
/// label is printed on a line of its own and the number drops into the text.
#[test]
fn a_dropped_number_waits_past_a_chapter_label() {
    if !have_backend() {
        return;
    }
    const NUMBER_DROPS: &str =
        "drop_caps = true\ndrop_cap_of = \"chapter_number\"\ndrop_cap_lines = 2";
    let usfm = TWO_CHAPTERS
        .replace("\\c 1\n", "\\c 1\n\\cl Chapter 1\n")
        .replace("\\c 2\n", "\\c 2\n\\cl Chapter 2\n");
    for columns in COLUMNS {
        let b = built_from(&usfm, columns, "", "", NUMBER_DROPS);
        let number = b.number("1");
        let text_left = |l: &Line| {
            l.marks
                .iter()
                .filter(|m| m.size <= BODY + 0.1)
                .map(|m| m.x)
                .fold(f64::INFINITY, f64::min)
        };
        let mut body: Vec<&Line> = b
            .lines
            .iter()
            .filter(|l| l.page == number.page && l.sizes().iter().any(|s| (s - BODY).abs() < 0.01))
            .filter(|l| text_left(l) < b.column(0).1)
            .collect();
        body.sort_by(|a, b| b.y.partial_cmp(&a.y).unwrap());
        let label = body
            .iter()
            .position(|l| l.text().contains("Chapter"))
            .expect("the label is printed");
        assert!(
            body[label].y > number.y + 1.0,
            "{columns} columns: the label stands above the number, not beside it"
        );
        let (l, _) = b.column(0);
        let first = body[label + 1];
        let second = body[label + 2];
        assert!(
            text_left(first) > number.x + 10.0 && text_left(second) > number.x + 10.0,
            "{columns} columns: the text under the label clears the number: {} and {} against {}",
            text_left(first),
            text_left(second),
            number.x
        );
        assert!(
            body.iter()
                .skip(label + 3)
                .any(|line| (text_left(line) - l).abs() < 0.5),
            "{columns} columns: a later line returns to the margin"
        );
    }
}

/// **A coloured chapter label stands as far off the text as it says.** A
/// colour closes with a node of its own; pushed after the label's paragraph
/// had ended, it opened an empty one, and the label's space below closed
/// that as a blank line. Colour is the only difference between the two
/// builds, so the text under the label starts at the same depth in both.
#[test]
fn a_coloured_chapter_label_keeps_its_spacing() {
    if !have_backend() {
        return;
    }
    let usfm = TWO_CHAPTERS.replace("\\c 1\n", "\\c 1\n\\cl Chapter 1\n");
    let contents = "drop_caps = false";
    let gap = |styles: &str| {
        let b = built_from(&usfm, 1, "", styles, contents);
        let mut lines: Vec<&Line> = b.lines.iter().filter(|l| l.page == 1).collect();
        lines.sort_by(|a, b| b.y.partial_cmp(&a.y).unwrap());
        let label = lines
            .iter()
            .position(|l| l.text().contains("Chapter"))
            .expect("the label is printed");
        let text = lines[label + 1..]
            .iter()
            .find(|l| l.text().contains("beginning"))
            .expect("verse 1 follows the label");
        lines[label].y - text.y
    };
    let plain = gap("[paragraph.cl]\nspace_below = \"3pt\"\n");
    let coloured = gap("[paragraph.cl]\nspace_below = \"3pt\"\ncolor = \"#7a1f1f\"\n");
    assert!(
        (plain - coloured).abs() < 0.5,
        "the label's colour moves the text under it: {plain}pt plain, {coloured}pt coloured"
    );
}

/// **A chapter can open a new column** (`contents.chapter_starts`). In two
/// columns that is the top of column B of the same page; in one column the
/// next frame is the next page.
#[test]
fn a_chapter_can_open_a_new_column() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        let plain = built(columns, "");
        let b = built_with(columns, "", "chapter_starts = \"next_column\"");
        let one = b.number("1");
        let two = b.number("2");
        assert_eq!(one.page, 1);
        match columns {
            2 => {
                let (bl, _) = b.column(1);
                assert_eq!(two.page, 1, "two columns: chapter 2 is still on page 1");
                assert!(
                    two.x >= bl - 1.0,
                    "two columns: chapter 2 opens column B: x={} y={} (page {}) against {bl}; chapter 1 at x={} y={}; plain chapter 2 at x={} y={} page {}",
                    two.x,
                    two.y,
                    two.page,
                    one.x,
                    one.y,
                    plain.number("2").x,
                    plain.number("2").y,
                    plain.number("2").page
                );
                assert!(
                    two.y > b.top - 40.0,
                    "two columns: at the top of the column: y={} (top {})",
                    two.y,
                    b.top
                );
                // Whereas left alone, chapter 2 follows chapter 1 in column A.
                assert!(
                    plain.number("2").x < bl,
                    "two columns: without the setting chapter 2 stays in column A"
                );
            }
            _ => {
                assert_eq!(two.page, 2, "one column: a new column is a new page");
                assert!(
                    two.y > b.top - 40.0,
                    "one column: at the top of it: y={}",
                    two.y
                );
                assert_eq!(
                    plain.number("2").page,
                    1,
                    "one column: without the setting, page 1"
                );
            }
        }
    }
}

/// **A chapter can open a new page, on the side it asks for.** `next` is
/// page 2; `left` is page 2, an even page; `right` is page 3, with page 2
/// left blank.
#[test]
fn a_chapter_can_open_a_new_page_on_a_side() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        for (where_, page, blank) in [
            ("next_page", 2, None),
            ("left_page", 2, None),
            ("right_page", 3, Some(2)),
        ] {
            let b = built_with(columns, "", &format!("chapter_starts = \"{where_}\""));
            let two = b.number("2");
            assert_eq!(
                two.page, page,
                "{columns} columns, new_page = {where_}: chapter 2 opens page {page}"
            );
            assert!(
                two.y > b.top - 40.0,
                "{columns} columns, {where_}: at the top of the page: y={}",
                two.y
            );
            assert_eq!(b.number("1").page, 1);
            if let Some(empty) = blank {
                assert!(
                    !b.pages_with_text().contains(&empty),
                    "{columns} columns, {where_}: page {empty} is left blank: {:?}",
                    b.pages_with_text()
                );
            }
        }
    }
}

/// Two books, each of one short chapter, for where a book begins.
const TWO_BOOKS: &str = concat!(
    "\\id GEN\n\\h Genesis\n\\c 1\n\\p\n",
    "\\v 1 In the beginning God created the heavens and the earth.\n",
    "\\v 2 Now the earth was formless and void.\n",
);
const SECOND_BOOK: &str = concat!(
    "\\id EXO\n\\h Exodus\n\\c 1\n\\p\n",
    "\\v 1 These are the names of the sons of Israel who went to Egypt.\n",
    "\\v 2 Reuben, Simeon, Levi and Judah.\n",
);

/// Two books built with the `[contents]` line given, and the page each
/// book's chapter 1 lands on, plus which pages carry any mark at all.
fn two_books(columns: usize, contents: &str) -> (usize, usize, Vec<usize>) {
    let guard = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(guard.path().to_path_buf()).expect("UTF-8 temp path");
    std::fs::write(root.join("GEN.usfm").as_std_path(), TWO_BOOKS).expect("Genesis");
    std::fs::write(root.join("EXO.usfm").as_std_path(), SECOND_BOOK).expect("Exodus");
    std::fs::write(
        root.join("biblecompose.toml").as_std_path(),
        format!(
            "schema_version = 1\n[books]\ninclude = [\"GEN\", \"EXO\"]\n[page]\ncolumns = {columns}\n[contents]\n{contents}\n"
        ),
    )
    .expect("the settings");
    let opened = project::open(&root);
    let mut request = BuildRequest::new(root.clone(), root.join("out.pdf"));
    request.settings = opened.settings.clone();
    request.styles = opened.styles.clone();
    let (mut reporter, _events) = BuildReporter::new();
    let report = build(
        &opened.document,
        &request,
        &CancelToken::new(),
        &mut reporter,
    );
    assert_eq!(
        report.state,
        BuildState::Succeeded,
        "{:?}",
        report.diagnostics
    );
    let raw = std::fs::read(report.output.expect("a PDF").as_std_path()).expect("read");
    let lines = Pdf::lines(&raw);
    // The chapter figure of each book: the first 21pt "1" on the page order.
    // In the order they were set — Genesis then Exodus — and not deduped,
    // since "continuous" puts both on one page.
    let figures: Vec<usize> = lines
        .iter()
        .flat_map(|l| &l.marks)
        .filter(|m| m.text == "1" && (m.size - NUMBER).abs() < 0.01)
        .map(|m| m.page)
        .collect();
    let mut inked: Vec<usize> = lines.iter().map(|l| l.page).collect();
    inked.sort_unstable();
    inked.dedup();
    assert_eq!(figures.len(), 2, "two chapter figures: {figures:?}");
    (figures[0], figures[1], inked)
}

/// **A book begins where `contents.book_starts` says**: on the run, the next
/// page, a chosen side, or after a blank page — which carries no head and
/// no folio, so it has no mark on it at all.
#[test]
fn a_book_begins_where_it_is_told() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        let cases: [(&str, usize, usize, &[usize]); 6] = [
            ("continuous", 1, 1, &[]),
            ("next_page", 1, 2, &[]),
            ("left_page", 1, 2, &[]),
            ("right_page", 1, 3, &[2]),
            ("blank_right_page", 1, 3, &[2]),
            ("blank_next_page", 1, 3, &[2]),
        ];
        for (where_, first, second, blank) in cases {
            let (a, b, inked) = two_books(columns, &format!("book_starts = \"{where_}\""));
            assert_eq!(a, first, "{columns} columns, {where_}: Genesis");
            assert_eq!(
                b, second,
                "{columns} columns, {where_}: Exodus opens page {second}"
            );
            for page in blank {
                assert!(
                    !inked.contains(page),
                    "{columns} columns, {where_}: page {page} is blank, with no head or folio: inked {inked:?}"
                );
            }
        }
        // A blank page and then a left page: Genesis on 1, blank 2, and 3 is
        // a right, so 4.
        let (_, b, inked) = two_books(columns, "book_starts = \"blank_left_page\"");
        assert_eq!(
            b, 4,
            "{columns} columns, blank_left_page: Exodus opens page 4"
        );
        assert!(!inked.contains(&2) && !inked.contains(&3), "{inked:?}");
    }
}

/// **A verse can begin on a line of its own** (`contents.verse_starts`):
/// every verse number then sits at the column's left edge.
#[test]
fn a_verse_can_begin_on_its_own_line() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        let b = built_with(
            columns,
            "",
            "verse_starts = \"next_line\"\n[numbering]\nhide_first_verse_number = false",
        );
        let (l, _) = b.column(0);
        let numbers: Vec<&Mark> = b
            .lines
            .iter()
            .flat_map(|m| &m.marks)
            .filter(|m| (m.size - 6.4).abs() < 0.01)
            .collect();
        assert!(numbers.len() >= 6, "eight verse numbers: {}", numbers.len());
        let at_margin = numbers.iter().filter(|m| (m.x - l).abs() < 1.0).count();
        assert!(
            at_margin >= numbers.len() - 2,
            "{columns} columns: every verse but the two after a chapter figure begins a line: {at_margin} of {} at {l}",
            numbers.len()
        );
        // Whereas on the run, most do not.
        let plain = built_with(columns, "", "verse_starts = \"continuous\"");
        let plain_at_margin = plain
            .lines
            .iter()
            .flat_map(|m| &m.marks)
            .filter(|m| (m.size - 6.4).abs() < 0.01 && (m.x - l).abs() < 1.0)
            .count();
        assert!(
            plain_at_margin < at_margin,
            "{columns} columns: {plain_at_margin} vs {at_margin}"
        );
    }
}

/// **A chapter whose opening verses would not fit moves on, whatever its
/// start says.** On a page short enough that chapter 1 leaves a line or
/// two, chapter 2 — set to continue — stays put with the rule off and
/// moves to the next page with three verses to fit; on a page with room it
/// stays.
#[test]
fn a_chapter_moves_on_when_its_verses_would_not_fit() {
    if !have_backend() {
        return;
    }
    // A page whose text block holds chapter 1 and a line or two more.
    const SHORT: &str = "size = \"6x4.3in\"";
    let cramped = built_on(
        1,
        SHORT,
        "",
        "chapter_starts = \"continuous\"\nstart_verses = 3",
    );
    let plain = built_on(
        1,
        SHORT,
        "",
        "chapter_starts = \"continuous\"\nstart_verses = 0",
    );
    assert_eq!(
        plain.number("2").page,
        1,
        "with the rule off, chapter 2 opens at the foot of page 1"
    );
    assert_eq!(
        cramped.number("2").page,
        2,
        "with three verses to fit, chapter 2 moves to page 2"
    );

    // And on the usual page, where the room is there, it does not move.
    let roomy = built_with(1, "", "chapter_starts = \"continuous\"\nstart_verses = 3");
    assert_eq!(roomy.number("2").page, 1);

    // The case that was reported: a heading after `\\c`, which carries the
    // chapter's anchor. Measured only within its own paragraph, the heading
    // has no verses after it, and a chapter opened at the foot of a page
    // with nothing under it. What follows is read across the book.
    let headed = TWO_CHAPTERS.replace("\\c 2\n\\p\n", "\\c 2\n\\s The Seventh Day\n\\p\n");
    let plain = built_from(&headed, 1, SHORT, "", "start_verses = 0");
    assert_eq!(
        plain.number("2").page,
        1,
        "the heading and its chapter fit at the foot of page 1"
    );
    let cramped = built_from(&headed, 1, SHORT, "", "start_verses = 3");
    assert_eq!(
        cramped.number("2").page,
        2,
        "with the anchor in a heading, the verses after it still have to fit"
    );

    // Two columns: the same, a column at a time.
    let cramped = built_on(2, SHORT, "", "start_verses = 3");
    let plain = built_on(2, SHORT, "", "start_verses = 0");
    let (bl, _) = cramped.column(1);
    assert!(
        cramped.number("2").x >= bl - 1.0 || cramped.number("2").page > plain.number("2").page,
        "chapter 2 moves to the next column or page: x={} page={} (plain x={} page={})",
        cramped.number("2").x,
        cramped.number("2").page,
        plain.number("2").x,
        plain.number("2").page
    );
}

/// **A chapter after a long paragraph stays where there is room.** A
/// paragraph's end builds one frame at most, so after a paragraph more than
/// two columns long the queue still held lines bound for the next column.
/// Counted against this one, the room left came out negative, and the
/// chapter moved on and left the column behind it half empty, which is how
/// a book in two columns came out with chapters opening at the top of a
/// column under a gap.
#[test]
fn a_chapter_after_a_long_paragraph_stays_where_there_is_room() {
    if !have_backend() {
        return;
    }
    let sentence = "And the word went out through all the land, and the people \
                    heard it and were glad, and they went on their way. ";
    let mut usfm = String::from("\\id GEN\n\\h Genesis\n\\c 1\n\\p\n");
    for v in 1..=30 {
        usfm.push_str(&format!("\\v {v} {}\n", sentence.repeat(2)));
    }
    usfm.push_str(&TWO_CHAPTERS[TWO_CHAPTERS.find("\\c 2").unwrap()..]);
    for columns in [1, 2] {
        let ruled = built_from(
            &usfm,
            columns,
            "",
            "",
            "drop_caps = false\nstart_verses = 3",
        );
        let plain = built_from(
            &usfm,
            columns,
            "",
            "",
            "drop_caps = false\nstart_verses = 0",
        );
        let (r, p) = (ruled.number("2"), plain.number("2"));
        assert!(
            r.page == p.page && (r.x - p.x).abs() < 1.0 && (r.y - p.y).abs() < 1.0,
            "{columns} columns: with room for its verses chapter 2 stays put: \
             page {} x={} y={} with the rule, page {} x={} y={} without",
            r.page,
            r.x,
            r.y,
            p.page,
            p.x,
            p.y
        );
    }
}

/// **Numbers in the margin sit outside the column, level with their line,
/// and the text runs clear of them.** Every verse number is left of the
/// column's left edge or right of its right, the chapter figure likewise,
/// and the text's own left edge is the column's — in one column and in two,
/// where the right margin of column A is the gap and the left of column B
/// is too.
#[test]
fn numbers_can_sit_in_the_margin() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        for side in ["left_margin", "right_margin"] {
            let b = built_with(
                columns,
                "",
                &format!(
                    "drop_caps = false\n[numbering]\nchapter_number_placement = \"{side}\"\nverse_number_placement = \"{side}\"\nhide_first_verse_number = false"
                ),
            );
            let number = b.number("1");
            let (l, r) = b.column(0);
            let verse_numbers: Vec<&Mark> = b
                .lines
                .iter()
                .flat_map(|x| &x.marks)
                .filter(|m| m.page == 1 && (m.size - 6.4).abs() < 0.01)
                .collect();
            assert!(
                verse_numbers.len() >= 6,
                "{columns} columns: {}",
                verse_numbers.len()
            );
            // Which column each number belongs to is the column whose edge
            // it hangs off: left of A's left, or of B's; right of A's right.
            let edges: Vec<(f64, f64)> = (0..columns).map(|i| b.column(i)).collect();
            for m in &verse_numbers {
                let outside = edges.iter().any(|(cl, cr)| {
                    if side == "left_margin" {
                        m.x < cl - 2.0 && m.x > cl - 40.0
                    } else {
                        m.x > cr + 2.0 && m.x < cr + 40.0
                    }
                });
                assert!(
                    outside,
                    "{columns} columns, {side}: verse number at x={} is outside a column (edges {edges:?})",
                    m.x
                );
            }
            if side == "left_margin" {
                assert!(
                    number.x < l - 2.0,
                    "{columns} columns: the chapter figure hangs left of {l}: {}",
                    number.x
                );
            } else {
                assert!(
                    number.x > r + 2.0,
                    "{columns} columns: the chapter figure hangs right of {r}: {}",
                    number.x
                );
            }
            // And the text itself starts at the column's edge, not after a number.
            let text_left = b
                .lines
                .iter()
                .filter(|x| x.page == 1 && x.marks.iter().any(|m| (m.size - BODY).abs() < 0.01))
                .map(|x| {
                    x.marks
                        .iter()
                        .filter(|m| (m.size - BODY).abs() < 0.01)
                        .map(|m| m.x)
                        .fold(f64::INFINITY, f64::min)
                })
                .fold(f64::INFINITY, f64::min);
            assert!(
                (text_left - l).abs() < 1.0,
                "{columns} columns, {side}: the text starts at the column's edge {l}: {text_left}"
            );
        }
    }
}

/// A long quotation beginning mid-line, with a quotation inside it, and more
/// than a line of text after it closes — so that, however the lines happen to
/// break, at least one begins after the quotation is over.
const QUOTED: &str = concat!(
    "\\id GEN\n\\h Genesis\n\\c 1\n\\p\n",
    "\\v 1 And God said, \u{201c}Let there be light in the expanse of the ",
    "heavens to separate the day from the night, and let them serve as signs ",
    "to mark the seasons and days and years, and let them be lights in the ",
    "expanse of the heavens to shine upon the earth; and the servant answered, ",
    "\u{2018}Lord, the seed you sowed in the field has grown, and the birds of ",
    "the air have come to rest in its branches, and the whole field is green ",
    "with it,\u{2019} and the master was glad.\u{201d} And there was light, and ",
    "God saw the light, that it was good, and God divided the light from the ",
    "darkness, and called the light day and the darkness night.\n",
);

/// Where a line's body text starts.
fn body_left(l: &Line) -> f64 {
    l.marks
        .iter()
        .filter(|m| (m.size - BODY).abs() < 0.01)
        .map(|m| m.x)
        .fold(f64::INFINITY, f64::min)
}

/// The lines of page 1 that carry body text, in reading order: down the first
/// column, then down the next. By height alone the columns of a two-column
/// page interleave, and the line after a column's last is the next column's
/// first, not its neighbour across the gutter.
fn body_lines(b: &Built) -> Vec<&Line> {
    let column_of = |l: &Line| {
        let x = body_left(l);
        (0..b.columns)
            .find(|&i| x < b.column(i).1 + b.gap / 2.0)
            .unwrap_or(b.columns.saturating_sub(1))
    };
    let mut rows: Vec<&Line> = b
        .lines
        .iter()
        .filter(|l| l.page == 1 && l.sizes().iter().any(|s| (s - BODY).abs() < 0.01))
        .collect();
    rows.sort_by(|a, c| {
        column_of(a)
            .cmp(&column_of(c))
            .then(c.y.partial_cmp(&a.y).unwrap())
    });
    rows
}

/// The same lines as (left edge, text).
fn body_rows(b: &Built) -> Vec<(f64, String)> {
    body_lines(b)
        .into_iter()
        .map(|l| (body_left(l), l.text()))
        .collect()
}

/// **The lines after a quotation begins line up with its mark**, a quotation
/// inside it stands further in, and both go back where they were when the
/// quotation closes. Measured against the mark's own position on the line
/// it opens on, in one column and in two.
#[test]
fn a_quotation_that_wraps_hangs_from_its_mark() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        let plain = built_from(
            QUOTED,
            columns,
            "",
            "",
            "drop_caps = false\n[quotes]\nhang = \"off\"",
        );
        let (l, _) = plain.column(0);
        let rows = body_rows(&plain);
        assert!(
            rows.len() >= 5,
            "{columns} columns: the quotation runs to several lines"
        );
        // Every line but the first, whose text follows the chapter figure,
        // starts at the margin of its column.
        let margins: Vec<f64> = (0..plain.columns).map(|i| plain.column(i).0).collect();
        assert!(
            rows.iter()
                .skip(1)
                .all(|(left, _)| margins.iter().any(|m| (left - m).abs() < 1.0)),
            "{columns} columns: off, every line starts at the margin: {rows:?}"
        );

        let hung = built_from(
            QUOTED,
            columns,
            "",
            "",
            "drop_caps = false\n[quotes]\nhang = \"at_quote\"",
        );
        let rows = body_rows(&hung);
        // The mark's own x, on the line it opens on.
        let mark = |b: &Built, ch: char| -> (usize, f64) {
            for (i, line) in body_lines(b).iter().enumerate() {
                if let Some(m) = line.marks.iter().find(|m| m.text.starts_with(ch)) {
                    return (i, m.x);
                }
            }
            panic!("{ch} opens on some line");
        };
        let (open_row, open_x) = mark(&hung, '\u{201c}');
        let (inner_row, inner_x) = mark(&hung, '\u{2018}');
        assert!(
            open_x > l + 5.0,
            "{columns} columns: the quotation opens mid-line: {open_x} vs {l}"
        );
        assert!(
            inner_row > open_row,
            "the inner quotation opens on a later line"
        );
        // Every line between the outer mark's and the inner mark's lines up
        // with the outer mark.
        for (i, (left, text)) in rows.iter().enumerate() {
            if i > open_row && i <= inner_row {
                assert!(
                    (left - open_x).abs() < 0.6,
                    "{columns} columns: line {i} ({text:?}) lines up with the mark at {open_x}: {left}"
                );
            }
        }
        // The lines after the inner mark stand at the inner mark.
        let inner_lines: Vec<&(f64, String)> = rows
            .iter()
            .enumerate()
            .filter(|(i, _)| *i > inner_row)
            .map(|(_, r)| r)
            .collect();
        assert!(!inner_lines.is_empty(), "the inner quotation runs on");
        assert!(
            (inner_lines[0].0 - inner_x).abs() < 0.6 && inner_x > open_x + 2.0,
            "{columns} columns: the inner quotation stands further in, at its own mark {inner_x} (row {inner_row}, outer row {open_row} at {open_x}): {} — rows {rows:?}",
            inner_lines[0].0
        );
        // And once both have closed the text is back at the margin. Not "the
        // last line": the line the closing mark is on began inside the
        // quotation and hangs with it, and where that line falls is the line
        // breaker's business. The lines that begin after it are the test.
        let close_row = rows
            .iter()
            .position(|(_, text)| text.contains('\u{201d}'))
            .expect("the quotation closes on some line");
        let after: Vec<&(f64, String)> = rows.iter().skip(close_row + 1).collect();
        assert!(
            !after.is_empty(),
            "{columns} columns: text runs on past the line the quotation closes on: {rows:?}"
        );
        // Each against the margin of the column it is in: on two columns the
        // text after the quotation may well be in the second.
        let margins: Vec<f64> = (0..hung.columns).map(|i| hung.column(i).0).collect();
        let at_a_margin = |x: f64| margins.iter().any(|m| (x - m).abs() < 1.0);
        for line in after {
            assert!(
                at_a_margin(line.0),
                "{columns} columns: after the quotation closes the text returns to the margin: {line:?}"
            );
        }

        // After the mark: a little further in than the mark itself.
        let after = built_from(
            QUOTED,
            columns,
            "",
            "",
            "drop_caps = false\n[quotes]\nhang = \"after_quote\"",
        );
        let (row, x) = mark(&after, '\u{201c}');
        let next = body_rows(&after)[row + 1].0;
        assert!(
            next > x + 1.0 && next < x + 9.0,
            "{columns} columns: after the mark: {next} vs mark {x}"
        );

        // And a gap adds to the alignment, once per level.
        let gapped = built_from(
            QUOTED,
            columns,
            "",
            "",
            "drop_caps = false\n[quotes]\nhang = \"at_quote\"\nindent_gap = \"6pt\"",
        );
        let (row, x) = mark(&gapped, '\u{201c}');
        let next = body_rows(&gapped)[row + 1].0;
        assert!(
            (next - (x + 6.0)).abs() < 0.6,
            "{columns} columns: mark {x} plus 6pt: {next}"
        );
    }
}

/// **A quotation can begin on a line of its own**, indented by the gap —
/// twice the gap for a quotation inside one — with the line before it
/// ended where the text was.
#[test]
fn a_quotation_can_begin_on_its_own_line() {
    if !have_backend() {
        return;
    }
    for columns in COLUMNS {
        let b = built_from(
            QUOTED,
            columns,
            "",
            "",
            "drop_caps = false\n[quotes]\nstart = \"new_line\"\nline_indent = \"12pt\"",
        );
        let (l, _) = b.column(0);
        let rows = body_rows(&b);
        let starts = |ch: char| -> Vec<(usize, f64)> {
            rows.iter()
                .enumerate()
                .filter(|(_, (_, text))| text.starts_with(ch))
                .map(|(i, (left, _))| (i, *left))
                .collect()
        };
        let outer = starts('\u{201c}');
        let inner = starts('\u{2018}');
        assert_eq!(
            outer.len(),
            1,
            "{columns} columns: the quotation begins a line: {rows:?}"
        );
        assert_eq!(
            inner.len(),
            1,
            "{columns} columns: and the one inside it: {rows:?}"
        );
        assert!(
            (outer[0].1 - (l + 12.0)).abs() < 0.6,
            "{columns} columns: the quotation's line is indented by the gap: {} vs {}",
            outer[0].1,
            l + 12.0
        );
        assert!(
            (inner[0].1 - (l + 24.0)).abs() < 0.6,
            "{columns} columns: the inner quotation's line, by twice the gap: {} vs {}",
            inner[0].1,
            l + 24.0
        );
        assert!(
            outer[0].0 >= 1 && inner[0].0 > outer[0].0,
            "in order: {rows:?}"
        );
        // The line before the quotation ends with what came before it.
        assert!(
            rows[outer[0].0 - 1].1.ends_with("said,"),
            "{columns} columns: the line before ends where the text was: {:?}",
            rows[outer[0].0 - 1].1
        );
    }
}
