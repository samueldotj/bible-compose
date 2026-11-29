//! A project folder becoming a `ScriptureDocument`.
//!
//! P1.7's other half. Everything below this was built and tested in isolation
//! — discovery (P1.3), the canon plan (P1.4), normalization (P1.5) — and this
//! is the first thing that runs them in order against a real folder.
//!
//! Orchestration lives here rather than in any of those crates because none of
//! them may know about the others: `biblecompose-project` does not know what a
//! publication is, and `biblecompose-scripture` does not know what a folder
//! is. [ARCHITECTURE §2](../../../docs/ARCHITECTURE.md) puts the arrow from
//! `biblecompose-app` to both of them and nowhere else.

use biblecompose_config::{cascade, ConfigDocument, ResolvedStyles, Settings, TomlFile};
use biblecompose_diagnostics::{Diagnostic, Diagnostics, SourceLoc};
use biblecompose_project::discover;
use biblecompose_scripture::normalize::normalize;
use biblecompose_scripture::plan::BookPlan;
use biblecompose_scripture::BookCode;
use biblecompose_scripture::{BookSource, ScriptureDocument};
use camino::{Utf8Path, Utf8PathBuf};

/// What a project folder holds, as a publication.
pub struct Loaded {
    pub document: ScriptureDocument,
    pub diagnostics: Diagnostics,
    /// Books on disk that the settings leave out of the publication.
    ///
    /// Carried because a window has to show them: a book that vanishes from
    /// the list is a book nobody can put back without editing TOML, and
    /// "which books are in" is a question you answer by looking at all of
    /// them. Not parsed — that is the point of leaving them out — so there is
    /// nothing here but the identity and the file.
    pub left_out: Vec<LeftOut>,
    /// The front matter is the built-in one: the folder has no `FRT` of its
    /// own, so the publication was given [`front_matter_template`]. The
    /// window says so, and offers to write it down.
    pub builtin_front: bool,
}

/// A book the project has but does not publish.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LeftOut {
    pub code: BookCode,
    pub path: Utf8PathBuf,
    /// Where it sat in the full ordered list before it was left out.
    ///
    /// Kept because the window shows one list: a book that is out still has a
    /// place among the ones that are in, and that place is what somebody is
    /// deciding when they tick it back on. Without it the excluded books
    /// could only be shown in a clump at the end, which is not where they are.
    pub position: usize,
}

impl Loaded {
    /// Whether anything found makes a build impossible.
    pub fn blocked(&self) -> bool {
        self.diagnostics.blocking().next().is_some()
    }
}

/// What a project's settings file is called, if it has one.
pub const SETTINGS_FILE: &str = "biblecompose.toml";

/// And its style sheet.
pub const STYLES_FILE: &str = "styles.toml";

/// Where the finished PDF goes, relative to the project folder.
///
/// A constant and not a setting. It was one, and it bought a publisher the
/// ability to move their own output somewhere the application then had to
/// reason about — an absolute path onto another volume, a path inside the
/// source tree, a path that changes between two machines sharing one project
/// — in exchange for a decision nobody was asking to make. The PDF belongs
/// with the book it was made from.
///
/// A subfolder rather than the root, so the one generated file in a folder of
/// Scripture is not sitting among the Scripture. `--output` on the CLI still
/// overrides it: that is an argument to one command, not a property of the
/// project, and a build script redirecting its own output is reasonable.
pub const OUTPUT_DIR: &str = "output";

/// What the PDF is called when the project has not been named.
pub const UNNAMED_OUTPUT: &str = "bible.pdf";

/// A publication's name, as a filename (BLD-003).
///
/// A name is a person's sentence and a filename is not: it may hold a colon, a
/// slash, a quotation mark, a trailing full stop — all of which are ordinary in
/// `The Holy Bible: New Testament` and none of which every filesystem accepts.
///
/// **The rule is what a filesystem rejects, not what an alphabet contains**,
/// and that distinction is the whole of it. Keeping "letters, digits and
/// spaces" reads as safe and is not: `char::is_alphanumeric` is false for a
/// combining mark, so `திருவிவிலியம்` loses its final virama and becomes a
/// different word. Scripture is not published only in Latin, so everything
/// survives except the characters that are actually reserved.
///
/// Returns `None` for a name with nothing usable left in it, because a file
/// called `.pdf` is worse than one called `bible.pdf`.
pub fn output_name(publication: &str) -> Option<String> {
    // Reserved on Windows, on POSIX, or by convention — plus the control
    // characters, which no filesystem wants and some accept.
    const RESERVED: [char; 9] = ['<', '>', ':', '"', '/', '\\', '|', '?', '*'];

    let mut out = String::with_capacity(publication.len());
    let mut spaced = false;
    for c in publication.chars() {
        let reject = RESERVED.contains(&c) || c.is_control();
        if !reject && !(c == ' ' && spaced) {
            out.push(c);
            spaced = c == ' ';
        } else if reject && !spaced && !out.is_empty() {
            // One space where a run of reserved characters was, so
            // `Genesis/Exodus` does not become `GenesisExodus`.
            out.push(' ');
            spaced = true;
        }
    }
    // A trailing space or dot makes a name Windows silently renames.
    let trimmed = out.trim().trim_end_matches('.').trim();
    (!trimmed.is_empty()).then(|| format!("{trimmed}.pdf"))
}

/// What a folder holds, asked before it becomes a project (PRJ-001).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FolderCheck {
    /// It already has a `biblecompose.toml`: it is a project, and the thing
    /// to do with it is open it.
    pub is_project: bool,
    /// Files that are not USFM. A project folder is expected to hold only
    /// Scripture, so these are warned about — not refused, because a README
    /// or a stray PDF does a build no harm.
    pub other_files: Vec<Utf8PathBuf>,
}

/// Look at a folder that is about to become a project, changing nothing.
pub fn check_folder(root: &Utf8Path) -> FolderCheck {
    FolderCheck {
        is_project: root.join(SETTINGS_FILE).exists(),
        other_files: biblecompose_project::other_files(root),
    }
}

/// Start a project: the chosen folder, with a settings file added to it.
///
/// A project is a folder of USFM, so there is nothing to create but the one
/// file that says what the publication is. Everything else has a built-in
/// answer (CFG-001), which is why a new project is two keys and not a
/// template — a `styles.toml` full of the defaults would be a file a publisher
/// has to maintain in order to change nothing.
///
/// The folder is used as it is — usually it already holds the Scripture —
/// and the publication is named after it. Refuses when the folder already has
/// a `biblecompose.toml`: that folder is a project, and "new project" over it
/// would be overwriting somebody's settings rather than opening them.
pub fn create(root: &Utf8Path, language: &str) -> Result<Utf8PathBuf, Diagnostic> {
    let language = language.trim();
    let root = root.to_owned();

    let settings = root.join(SETTINGS_FILE);
    if settings.exists() {
        return Err(Diagnostic::error(
            biblecompose_diagnostics::code::COULD_NOT_CREATE,
            format!("{root} is already a project"),
        )
        .at(SourceLoc::file(settings))
        .help("open it instead, or choose a different folder"));
    }

    let Some(name) = root
        .file_name()
        .map(str::to_owned)
        .filter(|n| !n.trim().is_empty())
    else {
        return Err(Diagnostic::error(
            biblecompose_diagnostics::code::COULD_NOT_CREATE,
            format!("{root} cannot be a project"),
        )
        .at(SourceLoc::file(root.clone()))
        .help(
            "choose a folder rather than the top of a drive; the publication is named after it",
        ));
    };

    std::fs::create_dir_all(root.as_std_path()).map_err(|e| {
        Diagnostic::error(
            biblecompose_diagnostics::code::COULD_NOT_CREATE,
            format!("could not create {root}"),
        )
        .at(SourceLoc::file(root.clone()))
        .detail(e.to_string())
    })?;

    let mut file = TomlFile::create(
        root.join(SETTINGS_FILE),
        &TomlFile::settings_header(biblecompose_config::SCHEMA_VERSION),
    );
    file.set("project.name", name);
    if !language.is_empty() {
        file.set("project.language", language.to_owned());
    }
    file.save()?;

    Ok(root)
}

/// The front matter's file, where [`add_front_matter`] writes it.
pub const FRONT_MATTER_FILE: &str = "FRT.usfm";

/// Give a project a title page and a copyright page to edit.
///
/// **The one place this application writes a `.usfm`**, and the reason it is
/// allowed to: the file does not exist yet. BLD-004's promise is that a build
/// never modifies its source, and every suite checks the checksum of every
/// file it started with; this writes a file nobody started with, once, into a
/// folder that has no front matter, when a publisher presses a button that
/// says so. If the folder already has front matter — under this name or any
/// other, since a book is its `\id` and not its filename (PRJ-003) — it
/// refuses, because "add front matter" to a project that has some is a
/// different verb.
///
/// What is written is the built-in front matter (see
/// [`front_matter_template`]) **and the parts of it nobody has filled in
/// yet**: a printing-information page, the ISBN for each binding, the year
/// and holder of the copyright, each a line of its own with a bracketed
/// placeholder — `[ISBN]` — to replace or delete. The built-in front matter
/// leaves those out, because a page reading "ISBN [ISBN]" looks finished and
/// is not; a file the publisher is about to edit is the place for them, since
/// a section is far easier to delete than to remember to write. Every word is
/// the publisher's from then on, in any USFM editor.
pub fn add_front_matter(root: &Utf8Path) -> Result<Utf8PathBuf, Diagnostic> {
    let path = root.join(FRONT_MATTER_FILE);
    let refuse = |message: String, help: &str| {
        Diagnostic::error(biblecompose_diagnostics::code::COULD_NOT_CREATE, message)
            .at(SourceLoc::file(path.clone()))
            .help(help)
    };

    if path.exists() {
        return Err(refuse(
            format!("{path} already exists"),
            "edit the file that is there, or move it aside first",
        ));
    }
    let found = discover(root);
    if let Some(have) = found.books.iter().find(|b| b.book.is_peripheral()) {
        return Err(refuse(
            format!("{} already holds the front matter", have.path),
            "edit that file; a publication has one FRT",
        ));
    }

    let (settings, _) = settings(root);
    let (book_plan, _) = plan(&settings);
    let books: Vec<BookCode> = found
        .books
        .iter()
        .map(|b| b.book)
        .filter(|&b| book_plan.includes(b))
        .collect();
    let usfm = front_matter_starter(root, &settings, &books);

    std::fs::write(path.as_std_path(), usfm).map_err(|e| {
        refuse(
            format!("could not write {path}"),
            "check that the folder can be written to",
        )
        .detail(e.to_string())
    })?;
    Ok(path)
}

/// The front matter a project gets when it has none of its own.
///
/// USFM's `FRT` book with four `\periph` divisions — a title page carrying
/// the publication's name and edition, what it contains (*the Old and New
/// Testaments*, *the New Testament*: worked out from the books the
/// publication includes) and the publisher; a copyright page; a presentation
/// page with lines to write a gift's giver, recipient and occasion on; and a
/// table of contents, which the build fills with every book and the page it
/// starts on. Every project is set with it unless the project turns the
/// front matter off (`books.include`) or carries an `FRT` of its own, which
/// always wins.
///
/// Written from the settings and the list of books, never from the words of
/// the Scripture, so it says only what the publisher has already said. Where
/// they have said nothing, the line is left out rather than left blank: a
/// copyright page reading "Copyright ©" and no more would be a page that
/// looks finished and is not. The fixed words — *Contents*, *Presented to* —
/// are English; a publisher whose edition is not presses *Add to project*
/// and writes their own.
pub fn front_matter_template(root: &Utf8Path, settings: &Settings, books: &[BookCode]) -> String {
    front_matter(root, settings, books, false)
}

/// The front matter [`add_front_matter`] writes: the built-in one, with a
/// line for everything it leaves out because nobody has said it yet —
/// printing information, ISBNs, the copyright's year and holder — each with
/// a bracketed placeholder to replace, or a line to delete.
pub fn front_matter_starter(root: &Utf8Path, settings: &Settings, books: &[BookCode]) -> String {
    front_matter(root, settings, books, true)
}

/// What the title page says the book contains, from the books it includes;
/// nothing when it includes no Scripture at all.
fn contents_line(books: &[BookCode]) -> Option<&'static str> {
    use biblecompose_scripture::Testament;
    let has = |t: Testament| books.iter().any(|b| b.testament() == t);
    let (old, new, dc) = (
        has(Testament::Old),
        has(Testament::New),
        has(Testament::Deuterocanon),
    );
    Some(match (old, new, dc) {
        (true, true, true) => {
            "Containing the Old and New Testaments, with the Deuterocanonical Books"
        }
        (true, true, false) => "Containing the Old and New Testaments",
        (false, true, _) => "The New Testament",
        (true, false, _) => "The Old Testament",
        (false, false, true) => "The Deuterocanonical Books",
        (false, false, false) => return None,
    })
}

/// Both of the above. Every page is lines of USFM, one thing to a line, so
/// that taking something out — the hardcover's ISBN, the whole ISBN list, the
/// presentation page — is deleting lines and nothing else: no line depends
/// on another being there.
fn front_matter(root: &Utf8Path, settings: &Settings, books: &[BookCode], starter: bool) -> String {
    let name = settings
        .project
        .name
        .as_deref()
        .map(|n| n.to_string())
        .or_else(|| root.file_name().map(str::to_owned))
        .unwrap_or_else(|| "The Holy Bible".to_owned());
    let subject = settings.project.subject.as_deref().map(|s| s.to_string());
    let author = settings.project.author.as_deref().map(|a| a.to_string());
    let contents = contents_line(books);

    let mut usfm = String::new();
    let mut line = |s: &str| {
        usfm.push_str(s);
        usfm.push('\n');
    };
    line(&format!("\\id FRT Front matter for {name}"));
    // No backslash in a remark: a marker named in passing is a marker.
    line(
        "\\rem Each periph line below starts a page. Edit the words; add a page with another one.",
    );
    if starter {
        line("\\rem Every line is one thing. Delete a line that does not apply, and a heading when nothing is left under it.");
        line("\\rem Delete a whole page from its periph line to the next. Replace each word in square brackets.");
    }
    line("\\h Front matter");

    line("\\periph Title Page|id=\"title\"");
    line(&format!("\\mt1 {name}"));
    if let Some(subject) = &subject {
        line(&format!("\\mt2 {subject}"));
    }
    if let Some(contents) = contents {
        line(&format!("\\mt3 {contents}"));
    }
    if let Some(author) = &author {
        line(&format!("\\mt4 {author}"));
    }

    if starter {
        line("\\periph Printing Information|id=\"printing\"");
        line("\\imt1 Printing Information");
        match &subject {
            Some(subject) => line(&format!("\\m Edition: {subject}, first printing")),
            None => line("\\m Edition: [Edition], first printing"),
        }
        line(&format!("\\m Text: {name}"));
        line("\\m Typeset with BibleCompose in [Typeface]");
        line("\\m Paper: [Paper]");
        line("\\m Binding: [Binding]");
        line("\\m Printed by [Printer]");
        line("\\b");
        line("\\is1 ISBN");
        line("\\m Hardcover: [ISBN]");
        line("\\m Imitation leather: [ISBN]");
        line("\\m Paperback: [ISBN]");
        line("\\b");
        line("\\m 10 9 8 7 6 5 4 3 2 1");
        line("\\m Printed in [Country]");
    }

    line("\\periph Copyright|id=\"copyright\"");
    line(&format!("\\pc {name}"));
    if let Some(subject) = &subject {
        line(&format!("\\pc {subject}"));
    }
    match &author {
        Some(author) => line(&format!("\\pc Copyright © {author}. All rights reserved.")),
        None if starter => line("\\pc Copyright © [Year] [Copyright holder]. All rights reserved."),
        None => {}
    }
    if starter {
        line("\\b");
        line("\\pc The text may be quoted in any form up to and including [number] verses without written permission of the publisher, provided the verses quoted do not amount to a complete book and do not make up [percent] percent or more of the work in which they are quoted.");
        line("\\pc Permission requests beyond these should be sent to [Publisher], [Address].");
        line("\\b");
        match &author {
            Some(author) => line(&format!("\\pc Published by {author}")),
            None => line("\\pc Published by [Publisher], [City]"),
        }
    }

    line("\\periph Presentation|id=\"presentation\"");
    line("\\mt2 Presentation");
    // Each label, room to write in, then the line to write on: a name or a
    // signature needs more than one line of type's height above its rule.
    for label in ["Presented to", "By", "On the occasion of", "Date"] {
        line("\\b");
        line(&format!("\\pc {label}"));
        line("\\b");
        line("\\b");
        line("\\pc ________________________________________");
    }

    line("\\periph Table of Contents|id=\"toc\"");
    line("\\imt1 Contents");
    usfm
}

/// Read the project's settings.
///
/// CFG-001: a folder with no settings file is the common case and not an
/// error — it gets the built-in defaults. A settings file that will not parse
/// is a different matter: the diagnostic blocks the build, so the defaults
/// returned alongside it are never the ones a PDF gets made from. CFG-003
/// asks for exactly that, because a publisher whose file has a typo in it
/// should not get a book laid out to settings they did not write.
pub fn settings(root: &Utf8Path) -> (Settings, Diagnostics) {
    let path = root.join(SETTINGS_FILE);
    if !path.exists() {
        return (Settings::builtin(), Diagnostics::new());
    }

    match ConfigDocument::read(&path) {
        Ok(doc) => biblecompose_config::resolve(Some(&doc)),
        Err(d) => {
            let mut diagnostics = Diagnostics::new();
            diagnostics.push(d);
            (Settings::builtin(), diagnostics)
        }
    }
}

/// The book plan those settings describe (BOOK-002, BOOK-003).
///
/// Separate from [`settings`] because the canon lives in
/// `biblecompose-scripture` and the settings layer has no business knowing
/// it — resolving `"MAT"` into a book, and saying which codes do not exist, is
/// that crate's job.
pub fn plan(settings: &Settings) -> (BookPlan, Diagnostics) {
    BookPlan::from_settings(
        &settings.books.order,
        settings.books.include.as_ref().map(|i| i.as_slice()),
    )
}

/// A project folder, opened: its settings, its books, and everything either
/// of them had to say about it.
///
/// The composition the CLI and the window both need, in the one crate allowed
/// to orchestrate. Without it each of them would call [`settings`], [`plan`]
/// and [`load`] in the right order and merge three sets of diagnostics — the
/// same four lines, twice, and a chance for the two to disagree about what
/// opening a project means.
pub struct Opened {
    pub root: Utf8PathBuf,
    pub settings: Settings,
    pub styles: ResolvedStyles,
    pub document: ScriptureDocument,
    pub diagnostics: Diagnostics,
    /// Books the folder has and the settings leave out (see [`Loaded`]).
    pub left_out: Vec<LeftOut>,
    /// The front matter is the built-in one (see [`Loaded`]).
    pub builtin_front: bool,
}

impl Opened {
    /// Whether anything found makes a build impossible.
    pub fn blocked(&self) -> bool {
        self.diagnostics.has_blocking()
    }

    /// Where the PDF goes unless the caller says otherwise (CFG-002, BLD-003).
    ///
    /// The settings file wins; otherwise the publication's name; otherwise the
    /// folder's. The folder's name is allowed here and not in the PDF's
    /// properties, and the difference is not a slip: a *filename* is
    /// somewhere the publisher can already see the folder's name, and a
    /// document *property* travels with the file to people who cannot
    /// (ADR-005).
    pub fn output(&self) -> Utf8PathBuf {
        // A name and not a path. A separator or `..` is rejected rather than
        // sanitised, because a publisher who wrote one meant something this
        // application does not do, and quietly doing something else is worse
        // than the file keeping the name it already had.
        let chosen = self
            .settings
            .output
            .name
            .as_deref()
            .map(|n| n.to_string())
            .filter(|n| !n.contains('/') && !n.contains('\\') && n != ".." && !n.is_empty())
            .map(|n| {
                if n.ends_with(".pdf") {
                    n
                } else {
                    format!("{n}.pdf")
                }
            });
        if let Some(name) = chosen {
            return self.root.join(OUTPUT_DIR).join(name);
        }
        let from_settings = self
            .settings
            .project
            .name
            .as_deref()
            .and_then(|n| output_name(n));
        let from_folder = self.root.file_name().and_then(output_name);
        let name = from_settings
            .or(from_folder)
            .unwrap_or_else(|| UNNAMED_OUTPUT.to_owned());
        self.root.join(OUTPUT_DIR).join(name)
    }
}

/// Read the settings, then the books the settings select.
///
/// Every stage runs even when an earlier one produced errors (DIA-002) —
/// except that a settings file which will not parse closes itself, which
/// [`settings`] handles by returning the built-in values alongside a blocking
/// diagnostic.
pub fn open(root: &Utf8Path) -> Opened {
    let (settings, mut diagnostics) = settings(root);

    let (styles, style_diagnostics) = styles(root, *settings.strict);
    diagnostics.extend(style_diagnostics);

    let (book_plan, plan_diagnostics) = plan(&settings);
    diagnostics.extend(plan_diagnostics);

    let template = |books: &[BookCode]| front_matter_template(root, &settings, books);
    let loaded = load_with_front(root, &book_plan, Some(&template));
    diagnostics.extend(loaded.diagnostics);

    Opened {
        root: root.to_owned(),
        settings,
        styles,
        document: loaded.document,
        diagnostics,
        left_out: loaded.left_out,
        builtin_front: loaded.builtin_front,
    }
}

/// Read the project's style sheet over the built-in one.
///
/// Same shape as [`settings`], and the same reasoning about a file that will
/// not parse: the diagnostic blocks the build, so the built-in styles returned
/// beside it never lay out a page. `strict` comes from the settings, because a
/// publisher who asked to be stopped by an unrecognised key meant that about
/// the styles too.
pub fn styles(root: &Utf8Path, strict: bool) -> (ResolvedStyles, Diagnostics) {
    let path = root.join(STYLES_FILE);
    if !path.exists() {
        return cascade::resolve(None, strict);
    }

    match ConfigDocument::read(&path) {
        Ok(doc) => cascade::resolve(Some(&doc), strict),
        Err(d) => {
            let (styles, mut diagnostics) = cascade::resolve(None, strict);
            diagnostics.push(d);
            (styles, diagnostics)
        }
    }
}

/// Read a project folder into a publication, applying `plan`.
///
/// **Every stage runs even when an earlier one produced errors** (DIA-002). A
/// publisher fixing a folder wants the whole list, not the first item — so a
/// duplicate book code does not stop the other books from being parsed and
/// reported on.
pub fn load(root: &Utf8Path, plan: &BookPlan) -> Loaded {
    load_with_front(root, plan, None)
}

/// Writes the built-in front matter's USFM for a publication holding these
/// books.
pub type FrontTemplate<'a> = &'a dyn Fn(&[BookCode]) -> String;

/// [`load`], giving the project `front` as its front matter when the folder
/// has none.
///
/// The built-in front matter joins the books discovery found, before
/// selection — so `books.include` can leave it out like any other book, a
/// `books.order` naming it is not told the file is missing, and nothing after
/// this point knows it did not come from disk except the flag that says so.
/// Its path is the one [`add_front_matter`] would write, because that is
/// what it is: the file this project would have.
///
/// `front` is given the books the publication includes, because the title
/// page says which testaments it holds.
pub fn load_with_front(root: &Utf8Path, plan: &BookPlan, front: Option<FrontTemplate>) -> Loaded {
    let mut found = discover(root);
    let mut builtin_front = false;
    if let Some(template) = front {
        if !found.books.iter().any(|b| b.book.is_peripheral()) {
            if let Some(code) = BookCode::parse("FRT") {
                let included: Vec<BookCode> = found
                    .books
                    .iter()
                    .map(|b| b.book)
                    .filter(|&b| plan.includes(b))
                    .collect();
                found.books.push(biblecompose_project::DiscoveredBook {
                    book: code,
                    path: root.join(FRONT_MATTER_FILE),
                    source: template(&included),
                });
                builtin_front = true;
            }
        }
    }
    let mut diagnostics = found.diagnostics;

    // Selection before parsing: a book the project leaves out should not spend
    // time being parsed, and should not contribute diagnostics about a file
    // nobody asked to publish. Ordered first and partitioned second, so the
    // ones left out keep their place among the rest for the window to show.
    let ordered = plan.in_order(found.books, |b| b.book);
    let left_out: Vec<LeftOut> = ordered
        .iter()
        .enumerate()
        .filter(|(_, b)| !plan.includes(b.book))
        .map(|(position, b)| LeftOut {
            code: b.book,
            path: b.path.clone(),
            position,
        })
        .collect();
    let selected: Vec<_> = ordered
        .into_iter()
        .filter(|b| plan.includes(b.book))
        .collect();

    let present = selected.iter().map(|b| b.book).collect();
    for absent in plan.configured_but_absent(&present) {
        diagnostics.push(
            Diagnostic::warning(
                biblecompose_diagnostics::code::UNKNOWN_BOOK_CODE,
                format!("{absent} is configured but no file in the project declares it"),
            )
            .help("add the file, or remove the book from the project's order"),
        );
    }

    let mut books = Vec::new();
    let mut provenance = Vec::new();

    for found in selected {
        let parsed = biblecompose_scripture::usfm::parse(found.path.clone(), found.source);
        // The parser reads front matter as a chapterless book of Scripture
        // and says so, as an error. It is not one here: a title page has
        // divisions, not chapters.
        let peripheral = found.book.is_peripheral();
        diagnostics.extend(
            parsed.diagnostics.into_iter().filter(|d| {
                !(peripheral && biblecompose_scripture::usfm::presumes_chapters(d.code))
            }),
        );

        let (book, normalized) = normalize(found.book, &found.path, &parsed.document);
        diagnostics.extend(normalized);

        provenance.push(BookSource {
            code: found.book,
            path: found.path,
        });
        books.push(book);
    }

    let mut document = ScriptureDocument::new(books);
    document.provenance = provenance;

    Loaded {
        document,
        diagnostics,
        left_out,
        builtin_front,
    }
}

#[cfg(test)]
mod output_name_tests {
    use super::output_name;

    /// A publication's name is a person's sentence; a filename is not.
    #[test]
    fn a_name_becomes_something_a_filesystem_will_take() {
        assert_eq!(output_name("My Bible").as_deref(), Some("My Bible.pdf"));
        assert_eq!(
            output_name("The Holy Bible: New Testament").as_deref(),
            Some("The Holy Bible New Testament.pdf"),
            "a colon is reserved on Windows"
        );
        assert_eq!(
            output_name("Genesis/Exodus").as_deref(),
            Some("Genesis Exodus.pdf"),
            "a slash would be a directory"
        );
        assert_eq!(
            output_name("A  Bible").as_deref(),
            Some("A Bible.pdf"),
            "runs collapse rather than leaving a double space"
        );
    }

    /// **Scripture is not published only in Latin**, so the rule is what a
    /// filesystem rejects rather than what an alphabet contains.
    #[test]
    fn a_name_in_another_script_survives() {
        assert_eq!(
            output_name("திருவிவிலியம்").as_deref(),
            Some("திருவிவிலியம்.pdf")
        );
        assert_eq!(
            output_name("الكتاب المقدس").as_deref(),
            Some("الكتاب المقدس.pdf")
        );
    }

    /// A trailing space or dot is a name Windows silently renames, which is
    /// worse than being told.
    #[test]
    fn nothing_ends_in_a_space_or_a_dot() {
        assert_eq!(output_name("My Bible.").as_deref(), Some("My Bible.pdf"));
        assert_eq!(output_name("My Bible   ").as_deref(), Some("My Bible.pdf"));
        assert_eq!(output_name("  Bible  ").as_deref(), Some("Bible.pdf"));
    }

    /// And a name with nothing usable in it is no name at all — a file called
    /// `.pdf` is worse than one called `bible.pdf`.
    #[test]
    fn a_name_of_nothing_but_punctuation_is_refused() {
        assert_eq!(output_name("///").as_deref(), None);
        assert_eq!(output_name("").as_deref(), None);
        assert_eq!(output_name("   ").as_deref(), None);
        assert_eq!(output_name("...").as_deref(), None);
    }
}
