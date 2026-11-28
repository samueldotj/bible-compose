//! The window's data path, without a window.
//!
//! Every command that does not need an `AppHandle` is an ordinary function, so
//! the interesting half of the shell — what the project pane shows, what the
//! settings form shows, what happens when a field is edited — is testable in
//! CI on a machine with no display. What is left needing a person is the
//! window itself.

use biblecompose_tauri_lib::{
    clear_setting, cover_preview_at, make_cover_at, project_at, write_setting,
};
use camino::Utf8PathBuf;

/// A project folder with one real book in it.
fn project(settings: Option<&str>) -> (tempfile::TempDir, Utf8PathBuf) {
    let dir = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");

    std::fs::write(
        root.join("JHN.usfm").as_std_path(),
        "\\id JHN\n\\h John\n\\c 1\n\\p\n\\v 1 In the beginning was the Word.\n\
         \\c 2\n\\p\n\\v 1 On the third day a wedding took place.\n",
    )
    .expect("write the book");

    if let Some(toml) = settings {
        std::fs::write(root.join("biblecompose.toml").as_std_path(), toml).expect("write settings");
    }
    (dir, root)
}

#[test]
fn a_folder_of_usfm_opens_with_its_books_and_its_defaults() {
    let (_dir, root) = project(None);
    let p = project_at(&root);

    // John, and the built-in front matter ahead of it: a project with no
    // `FRT` of its own is given one, on by default.
    assert_eq!(p.books.len(), 2);
    assert!(p.books[0].builtin, "{:?}", p.books[0].code);
    let john = &p.books[1];
    assert_eq!(john.code, "JHN");
    assert_eq!(john.name, "John", "the running head name, not the code");
    assert_eq!(john.chapters, 2);
    assert_eq!((john.errors, john.warnings), (0, 0));

    assert!(!p.blocked);
    // Named after the folder, since this project has no name of its own
    // (BLD-003), and inside the project either way.
    assert!(p.output.ends_with(".pdf"), "{}", p.output);
    assert!(p.output.contains("output"), "{}", p.output);

    // CFG-001: a folder with no settings file still has every setting.
    let size = p.settings.iter().find(|s| s.key == "page.size").unwrap();
    assert_eq!(size.value, "6x9in");
    assert!(!size.overridden);
    assert!(
        size.location.is_none(),
        "a built-in value invents no location"
    );
}

#[test]
fn a_setting_the_project_wrote_says_where() {
    let (_dir, root) = project(Some("schema_version = 1\n\n[page]\nsize = \"a5\"\n"));
    let p = project_at(&root);

    let size = p.settings.iter().find(|s| s.key == "page.size").unwrap();
    assert_eq!(size.value, "148x210mm");
    assert!(size.overridden);
    assert_eq!(size.location.as_ref().unwrap().line, Some(4));
}

/// GUI-002 end to end: editing a field writes the file and the next read sees
/// it, with no TOML typed by anyone.
#[test]
fn editing_a_field_writes_the_file() {
    let (_dir, root) = project(None);

    let p = write_setting(&root, "page.columns", "1").expect("1 is a column count");
    let columns = p.settings.iter().find(|s| s.key == "page.columns").unwrap();
    assert_eq!(columns.value, "1");
    assert!(columns.overridden);

    // The file exists now, and says only what was asked for.
    let written = std::fs::read_to_string(root.join("biblecompose.toml").as_std_path())
        .expect("a settings file was created");
    assert!(written.contains("schema_version = 1"));
    assert!(written.contains("columns = 1"));
    assert!(!written.contains("page.size"), "nothing else was written");
}

/// A bad value changes nothing and comes back as the reason.
#[test]
fn a_refused_edit_leaves_the_project_as_it_was() {
    let (_dir, root) = project(Some("schema_version = 1\n[page]\nsize = \"6x9in\"\n"));

    let refused =
        write_setting(&root, "page.size", "quarto").expect_err("quarto is not a page size");
    assert_eq!(refused.len(), 1);
    assert_eq!(refused[0].code, "CFG-003");
    assert!(
        refused[0].help.is_some(),
        "a refusal has to say what to write"
    );

    let after = project_at(&root);
    let size = after
        .settings
        .iter()
        .find(|s| s.key == "page.size")
        .unwrap();
    assert_eq!(size.value, "6x9in");
}

/// CFG-007 through the shell: reset removes the override and the built-in
/// value comes back.
#[test]
fn resetting_a_field_restores_the_default() {
    let (_dir, root) = project(Some("schema_version = 1\n[page]\ncolumns = 1\n"));

    let p = clear_setting(&root, "page.columns").expect("resets");
    let columns = p.settings.iter().find(|s| s.key == "page.columns").unwrap();
    assert_eq!(columns.value, "2");
    assert!(!columns.overridden);

    let written = std::fs::read_to_string(root.join("biblecompose.toml").as_std_path()).unwrap();
    assert!(
        !written.contains("columns"),
        "the key is gone, not defaulted"
    );
}

/// A setting that changes which books there are must change the pane too,
/// which is why the command returns the whole project and not just the field.
///
/// The book left out stays *listed* and stops being *included*. It is still on
/// disk and it still has a place in the order; a pane that hid it would be a
/// pane you could not tick it back on from, which is where BOOK-004's
/// checkboxes live.
#[test]
fn a_book_left_out_stays_listed_and_is_marked() {
    let (_dir, root) = project(None);
    let before = project_at(&root);
    let scripture =
        |p: &biblecompose_tauri_lib::WireProject| -> Vec<biblecompose_tauri_lib::WireBook> {
            p.books.iter().filter(|b| !b.builtin).cloned().collect()
        };
    assert_eq!(scripture(&before).len(), 1);
    assert!(scripture(&before)[0].included);

    let p = write_setting(&root, "books.include", "MAT").expect("MAT is a book code");
    let john = scripture(&p);
    assert_eq!(john.len(), 1, "still on disk, still listed");
    assert!(!john[0].included, "and no longer in the publication");
    assert_eq!(john[0].chapters, 0, "a book left out is never parsed");
}

/// A file that will not parse blocks the build, and says so on the first line
/// rather than falling back to defaults silently (CFG-003).
#[test]
fn a_broken_settings_file_blocks_and_explains() {
    let (_dir, root) = project(Some("schema_version = 1\n[page\nsize = \"a5\"\n"));
    let p = project_at(&root);

    assert!(p.blocked);
    let bad = p
        .diagnostics
        .iter()
        .find(|d| d.code == "CFG-001")
        .expect("the parse error is reported");
    assert_eq!(bad.severity, "error");
    assert_eq!(bad.location.as_ref().unwrap().line, Some(2));
    assert!(bad.detail.is_some(), "the parser's own rendering is kept");
}

/// A book with something wrong in it carries its own count, so the pane can
/// mark that row and only that row.
#[test]
fn a_book_carries_its_own_problem_count() {
    let dir = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");
    std::fs::write(
        root.join("JHN.usfm").as_std_path(),
        "\\id JHN\n\\h John\n\\c 1\n\\p\n\\v 1 Word.\n\\zz custom\n",
    )
    .expect("write");

    let p = project_at(&root);
    let john = p
        .books
        .iter()
        .find(|b| b.code == "JHN")
        .expect("John is listed");
    assert!(
        john.errors + john.warnings > 0,
        "an unknown marker should be reported against its own book"
    );
    // The pane's badge and the panel's list are the same diagnostics, filtered
    // the same way — but the badge counts problems, and an `info` is not one.
    // A book whose only remark is informational shows clean, which is the
    // point of having three severities.
    let problems = p
        .diagnostics
        .iter()
        .filter(|d| d.location.as_ref().is_some_and(|l| l.path == john.path))
        .filter(|d| d.severity != "info")
        .count();
    assert_eq!(problems, john.errors + john.warnings);
}

// ------------------------------------------------------- P3.5: styles

use biblecompose_tauri_lib::{clear_style, write_style};

/// GUI-004 end to end: a style edit writes `styles.toml` and the next read
/// sees it, with no TOML typed by anyone.
#[test]
fn editing_a_style_writes_the_sheet() {
    let (_dir, root) = project(None);

    let p = write_style(&root, "chapter", "font_size", "30pt").expect("30pt is a length");
    let chapter = p
        .styles
        .iter()
        .find(|s| s.selector == "chapter")
        .expect("chapter is styled");
    let size = chapter
        .properties
        .iter()
        .find(|p| p.name == "font_size")
        .unwrap();

    assert_eq!(size.value, "30pt");
    assert_eq!(size.origin, "file");

    // The header explains the file, so it is at the top of it.
    assert_eq!(size.location.as_ref().unwrap().line, Some(5));

    let written = std::fs::read_to_string(root.join("styles.toml").as_std_path())
        .expect("a style sheet was created");
    assert!(written.starts_with("# BibleCompose styles."), "{written}");
    assert!(written.contains("[chapter]"), "{written}");
    assert!(written.contains("font_size = \"30pt\""));
}

/// STY-008 through the shell: a value the project did not set says whether it
/// is a built-in or came from another style.
#[test]
fn a_style_property_says_where_it_came_from() {
    let (_dir, root) = project(None);
    let p = project_at(&root);

    let of = |selector: &str, property: &str| {
        p.styles
            .iter()
            .find(|s| s.selector == selector)
            .and_then(|s| s.properties.iter().find(|p| p.name == property))
            .unwrap_or_else(|| panic!("no {selector}.{property}"))
            .clone()
    };

    assert_eq!(of("chapter", "font_size").origin, "builtin");
    assert!(of("chapter", "font_size").location.is_none());

    // `qr2` has no entry of its own; its alignment comes from `qr1`.
    let inherited = of("poetry.qr2", "align");
    assert_eq!(inherited.origin, "inherited");
    assert_eq!(inherited.from.as_deref(), Some("poetry.qr1"));
}

/// A style that inherits follows an edit to what it inherits from — the whole
/// point of the cascade, seen through the window.
#[test]
fn editing_a_parent_moves_what_inherits_from_it() {
    let (_dir, root) = project(None);
    let p = write_style(&root, "poetry.q1", "space_above", "5pt").expect("a length");

    let q2 = p
        .styles
        .iter()
        .find(|s| s.selector == "poetry.q2")
        .unwrap()
        .properties
        .iter()
        .find(|p| p.name == "space_above")
        .expect("q2 now has one");

    assert_eq!(q2.value, "5pt");
    assert_eq!(q2.origin, "inherited");
    assert_eq!(q2.from.as_deref(), Some("poetry.q1"));
}

#[test]
fn a_refused_style_edit_writes_nothing() {
    let (_dir, root) = project(None);
    let refused = write_style(&root, "chapter", "font_size", "enormous").expect_err("not a length");

    assert_eq!(refused.len(), 1);
    assert_eq!(refused[0].code, "CFG-003");
    assert!(
        !root.join("styles.toml").exists(),
        "a refused first edit must not leave a file behind"
    );
}

#[test]
fn a_property_the_schema_does_not_have_is_refused_before_anything_is_written() {
    let (_dir, root) = project(None);
    let refused = write_style(&root, "chapter", "colour", "red").expect_err("not a property");
    assert_eq!(refused[0].code, "STY-002");
    assert!(!root.join("styles.toml").exists());
}

/// STY-005's other half: removing an override puts the cascade back in charge.
#[test]
fn resetting_a_style_restores_the_cascade() {
    let (_dir, root) = project(None);
    write_style(&root, "chapter", "font_size", "30pt").expect("writes");

    let p = clear_style(&root, "chapter", "font_size").expect("resets");
    let size = p
        .styles
        .iter()
        .find(|s| s.selector == "chapter")
        .unwrap()
        .properties
        .iter()
        .find(|p| p.name == "font_size")
        .unwrap();

    assert_eq!(size.value, "21pt", "the built-in size is back");
    assert_eq!(size.origin, "builtin");
}

/// A style edit must not disturb the rest of the sheet (CFG-006 applies to
/// both files).
#[test]
fn a_style_edit_leaves_the_rest_of_the_sheet_alone() {
    let (_dir, root) = project(None);
    let sheet = "# My design.\n\n[chapter]\nweight   = 700   # heavy\nfont_size = \"20pt\"\n";
    std::fs::write(root.join("styles.toml").as_std_path(), sheet).expect("write");

    write_style(&root, "chapter", "font_size", "22pt").expect("writes");

    let after = std::fs::read_to_string(root.join("styles.toml").as_std_path()).unwrap();
    assert_eq!(after, sheet.replace("\"20pt\"", "\"22pt\""));
    assert!(after.contains("# My design."));
    assert!(after.contains("weight   = 700   # heavy"));
}

/// The window shows something before a project is open. CFG-001 and STY-001
/// both say there is always an answer, so two empty panes were showing less
/// than the truth.
#[test]
fn the_defaults_are_available_without_a_project() {
    let d = biblecompose_tauri_lib::builtin_config();

    let size = d
        .settings
        .iter()
        .find(|s| s.key == "page.size")
        .expect("page.size is a setting");
    assert_eq!(size.value, "6x9in");
    assert!(!size.overridden, "nothing has overridden anything yet");

    let chapter = d
        .styles
        .iter()
        .find(|s| s.selector == "chapter")
        .expect("chapter is styled");
    assert!(chapter
        .properties
        .iter()
        .all(|p| p.origin == "builtin" || p.origin == "inherited"));

    // Every selector the editor offers must be in here, or a row would render
    // blank the moment the window opens.
    for selector in [
        "chapter",
        "verse",
        "note.f",
        "poetry.q1",
        "character.bd",
        "head",
    ] {
        assert!(
            d.styles.iter().any(|s| s.selector == selector),
            "no `{selector}` in the defaults"
        );
    }
}

/// STY-008: the inspector answers for *any* element, so the window is sent
/// every selector — including the ones nothing has set.
#[test]
fn every_selector_reaches_the_window() {
    let (_dir, root) = project(None);
    let p = project_at(&root);

    // `\p` renders as body text: the built-in sheet sets nothing for it, and
    // "nothing decides this" is the answer to why it looks the way it does.
    let plain = p
        .styles
        .iter()
        .find(|s| s.selector == "paragraph.p")
        .expect("an unstyled paragraph is still an element");
    assert!(plain.properties.is_empty());

    // And the whole schema is there, not a curated few.
    assert!(
        p.styles.len() > 100,
        "only {} selectors reached the window",
        p.styles.len()
    );
}

/// The chain the inspector walks: an inherited property names the selector it
/// came from, and that selector is one the window also has.
#[test]
fn an_inherited_property_names_a_selector_the_window_has() {
    let (_dir, root) = project(None);
    let p = project_at(&root);

    let inherited: Vec<(&str, &str)> = p
        .styles
        .iter()
        .flat_map(|s| {
            s.properties
                .iter()
                .filter(|prop| prop.origin == "inherited")
                .map(move |prop| (s.selector.as_str(), prop.from.as_deref().unwrap_or("")))
        })
        .collect();

    assert!(!inherited.is_empty(), "nothing inherits anything");
    for (selector, from) in inherited {
        assert!(!from.is_empty(), "`{selector}` inherits from nowhere");
        assert!(
            p.styles.iter().any(|s| s.selector == from),
            "`{selector}` inherits from `{from}`, which the window does not have"
        );
    }
}

// -------------------------------------------------- P3.7: external edits

/// STY-006: a style sheet edited outside the window is in force after a
/// reload, with no restart.
#[test]
fn an_external_style_edit_is_reflected_after_reload() {
    let (_dir, root) = project(None);

    let before = project_at(&root);
    let size_of = |p: &biblecompose_tauri_lib::WireProject| {
        p.styles
            .iter()
            .find(|s| s.selector == "chapter")
            .unwrap()
            .properties
            .iter()
            .find(|p| p.name == "font_size")
            .unwrap()
            .clone()
    };
    assert_eq!(size_of(&before).value, "21pt");
    assert_eq!(size_of(&before).origin, "builtin");

    // Somebody edits the file in a text editor while the window is open.
    std::fs::write(
        root.join("styles.toml").as_std_path(),
        "[chapter]\nfont_size = \"27pt\"\n",
    )
    .expect("write");

    let after = size_of(&project_at(&root));
    assert_eq!(after.value, "27pt");
    assert_eq!(after.origin, "file");
    assert_eq!(after.location.as_ref().unwrap().line, Some(2));
}

/// FUN-006: the same for settings, and for the books the settings select.
#[test]
fn an_external_settings_edit_is_reflected_after_reload() {
    let (_dir, root) = project(None);
    assert!(project_at(&root)
        .books
        .iter()
        .any(|b| b.code == "JHN" && b.included));

    std::fs::write(
        root.join("biblecompose.toml").as_std_path(),
        "schema_version = 1\n[books]\ninclude = [\"MAT\"]\n",
    )
    .expect("write");

    let after = project_at(&root);
    let john = after
        .books
        .iter()
        .find(|b| b.code == "JHN")
        .expect("the book is still in the folder");
    assert!(
        !john.included,
        "the reloaded project must honour the file as written"
    );
}

/// FUN-007: an externally edited book is noticed.
#[test]
fn an_external_book_edit_is_noticed() {
    use biblecompose_app::Fingerprint;

    let (_dir, root) = project(None);
    let fingerprint = Fingerprint::take(&root);
    assert!(fingerprint.changes(&root).is_empty());

    std::fs::write(
        root.join("JHN.usfm").as_std_path(),
        "\\id JHN\n\\h John\n\\c 1\n\\p\n\\v 1 Edited elsewhere.\n",
    )
    .expect("write");

    let changes = fingerprint.changes(&root);
    assert_eq!(changes.modified.len(), 1, "{changes:?}");
    assert!(changes.modified[0].ends_with("JHN.usfm"));
}

/// And the window's own writes are not external edits — otherwise every
/// settings change would put a "reload?" notice on screen.
#[test]
fn the_windows_own_write_is_not_a_change() {
    use biblecompose_app::Fingerprint;

    let (_dir, root) = project(None);
    write_setting(&root, "page.columns", "1").expect("writes");

    // What the shell does after a write: take the fingerprint again.
    let fingerprint = Fingerprint::take(&root);
    assert!(
        fingerprint.changes(&root).is_empty(),
        "a file we just wrote is not somebody else's edit"
    );
}

/// **The PDF is named after the publication** (BLD-003), and stays in the
/// project's own `output/` folder whatever the settings say.
#[test]
fn the_pdf_is_named_after_the_publication() {
    use biblecompose_app::project::{OUTPUT_DIR, UNNAMED_OUTPUT};

    // Named, so the file is called what the book is called.
    let (_dir, named) = project(Some(
        "schema_version = 1\n[project]\nname = \"The Holy Scriptures\"\n",
    ));
    assert_eq!(
        project_at(&named).output,
        named
            .join(OUTPUT_DIR)
            .join("The Holy Scriptures.pdf")
            .to_string()
    );

    // Unnamed, so the folder's name stands in — which it may do for a
    // *filename*, where the publisher can already see it, and may not for a
    // document property, which travels to people who cannot (ADR-005).
    let (_dir2, unnamed) = project(None);
    let expected =
        biblecompose_app::project::output_name(unnamed.file_name().expect("a folder name"))
            .unwrap_or_else(|| UNNAMED_OUTPUT.to_owned());
    assert_eq!(
        project_at(&unnamed).output,
        unnamed.join(OUTPUT_DIR).join(expected).to_string()
    );
}

/// **And `output.name` is a name, not a way out of the folder.**
///
/// `output.file` was removed so that a PDF stays with the book it was made
/// from, and that decision stands: a file still carrying the old key is told
/// so, and the new one refuses anything with a path in it rather than
/// sanitising it into something the publisher did not ask for.
#[test]
fn the_output_name_cannot_leave_the_project() {
    use biblecompose_app::project::OUTPUT_DIR;

    let (_dir, chosen) = project(Some(
        "schema_version = 1\n[output]\nname = \"Proof copy\"\n",
    ));
    assert_eq!(
        project_at(&chosen).output,
        chosen.join(OUTPUT_DIR).join("Proof copy.pdf").to_string()
    );

    for escape in ["../elsewhere.pdf", "sub/dir.pdf", ".."] {
        let (_d, root) = project(Some(&format!(
            "schema_version = 1\n[project]\nname = \"Book\"\n[output]\nname = \"{escape}\"\n"
        )));
        assert_eq!(
            project_at(&root).output,
            root.join(OUTPUT_DIR).join("Book.pdf").to_string(),
            "{escape} should be refused, not obeyed"
        );
    }

    // The key that no longer works still says so.
    let (_dir2, opinionated) = project(Some(
        "schema_version = 1\n[output]\nfile = \"somewhere/else.pdf\"\n",
    ));
    assert!(
        project_at(&opinionated)
            .diagnostics
            .iter()
            .any(|d| d.code == "CFG-002"),
        "the key that no longer works says so"
    );
}

// ------------------------------------------------- PRJ-001: a new project

use biblecompose_app::project as app_project;

/// A new project is the chosen folder plus one settings file, and it opens.
#[test]
fn creating_a_project_writes_its_settings_into_the_chosen_folder() {
    let dir = tempfile::tempdir().expect("temp dir");
    let parent = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");
    let chosen = parent.join("Tamil Bible");
    std::fs::create_dir(chosen.as_std_path()).expect("mkdir");

    let root = app_project::create(&chosen, "ta").expect("a new project");
    assert_eq!(root, chosen, "the folder itself, not one made inside it");

    let written = std::fs::read_to_string(root.join("biblecompose.toml").as_std_path())
        .expect("the settings file was written");
    assert!(written.contains("schema_version = 1"), "{written}");
    assert!(written.contains("\"Tamil Bible\""), "{written}");
    assert!(written.contains("\"ta\""), "{written}");
    // Two keys and no more: everything else has a built-in answer, and a file
    // full of defaults is a file somebody has to maintain to change nothing.
    assert!(!written.contains("page"), "{written}");

    // And it is a project: it opens, with no books of Scripture yet — only
    // the built-in front matter — and nothing blocking.
    let p = project_at(&root);
    assert!(p.books.iter().all(|b| b.builtin), "{:?}", p.books);
    let name = p.settings.iter().find(|s| s.key == "project.name").unwrap();
    assert_eq!(name.value, "Tamil Bible");
    assert!(name.overridden);
}

/// A folder of Scripture becomes a project with its books left where they are.
#[test]
fn a_folder_of_usfm_becomes_a_project_in_place() {
    let dir = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");
    std::fs::write(
        root.join("JHN.usfm").as_std_path(),
        "\\id JHN\n\\c 1\n\\v 1 In\n",
    )
    .expect("write");

    let check = app_project::check_folder(&root);
    assert!(!check.is_project);
    assert!(check.other_files.is_empty(), "{:?}", check.other_files);

    app_project::create(&root, "en").expect("a new project");
    assert!(
        root.join("JHN.usfm").exists(),
        "nothing of theirs was touched"
    );
    let p = project_at(&root);
    assert!(p.books.iter().any(|b| b.code == "JHN"), "{:?}", p.books);
}

/// A folder that already has a `biblecompose.toml` is a project: it is
/// refused, and its settings are not overwritten.
#[test]
fn a_folder_that_is_already_a_project_is_refused() {
    let dir = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");
    let settings = root.join("biblecompose.toml");
    std::fs::write(settings.as_std_path(), "schema_version = 1\n").expect("write");

    assert!(app_project::check_folder(&root).is_project);
    let refused = app_project::create(&root, "en").expect_err("already a project");
    assert_eq!(refused.code.as_str(), "PRJ-005");
    assert!(refused
        .help
        .as_deref()
        .is_some_and(|h| h.contains("open it")));
    assert_eq!(
        std::fs::read_to_string(settings.as_std_path()).unwrap(),
        "schema_version = 1\n",
        "and their settings are as they were"
    );
}

/// Files that are not USFM are counted, so the window can warn about them;
/// what nobody put there on purpose is not.
#[test]
fn files_other_than_usfm_are_counted() {
    let dir = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");
    for name in [
        "GEN.usfm",
        "MAT.SFM",
        "notes.txt",
        "cover.png",
        ".DS_Store",
        "desktop.ini",
    ] {
        std::fs::write(root.join(name).as_std_path(), "x").expect("write");
    }
    std::fs::create_dir(root.join("drafts").as_std_path()).expect("mkdir");
    std::fs::write(root.join("drafts/old.docx").as_std_path(), "x").expect("write");
    std::fs::create_dir(root.join("output").as_std_path()).expect("mkdir");
    std::fs::write(root.join("output/bible.pdf").as_std_path(), "x").expect("write");

    let check = app_project::check_folder(&root);
    let mut names: Vec<&str> = check
        .other_files
        .iter()
        .filter_map(|p| p.file_name())
        .collect();
    names.sort_unstable();
    // `drafts/` is not looked into, as discovery does not look into it.
    assert_eq!(names, ["cover.png", "notes.txt"]);
}

/// The front matter reaches the window as a book grouped under `front`, with
/// the titles of its pages where a book of Scripture has a chapter count.
#[test]
fn front_matter_is_listed_first_with_its_pages() {
    let dir = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");
    std::fs::write(
        root.join("JHN.usfm").as_std_path(),
        "\\id JHN\n\\h John\n\\c 1\n\\p\n\\v 1 In the beginning was the Word.\n",
    )
    .expect("write");
    std::fs::write(
        root.join("FRT.usfm").as_std_path(),
        concat!(
            "\\id FRT\n\\h Front matter\n",
            "\\periph Title Page|id=\"title\"\n\\mt1 The Holy Bible\n",
            "\\periph Copyright|id=\"copyright\"\n\\pc Copyright.\n",
        ),
    )
    .expect("write");

    let p = project_at(&root);
    assert!(!p.blocked, "{:?}", p.diagnostics);
    let codes: Vec<&str> = p.books.iter().map(|b| b.code.as_str()).collect();
    assert_eq!(codes, ["FRT", "JHN"]);
    let front = &p.books[0];
    assert_eq!(front.testament, "front");
    assert_eq!(front.name, "Front matter");
    assert_eq!(front.chapters, 0);
    assert_eq!(front.sections, ["Title Page", "Copyright"]);
    assert!(
        front.errors == 0,
        "a chapterless front matter is not an error"
    );
    assert!(
        p.books[1].sections.is_empty(),
        "a book of Scripture has chapters, not pages"
    );
    assert_eq!(p.canonical_order, ["FRT", "JHN"]);
    assert!(!front.builtin, "the project's own file");
}

/// A project with no front matter of its own gets the built-in one — listed,
/// marked as built-in, and on by default — and `books.include` can leave it
/// out like any other book, after which it is still listed, off.
#[test]
fn a_project_without_front_matter_gets_the_built_in_one() {
    let dir = tempfile::tempdir().expect("temp dir");
    let root = Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8 temp path");
    std::fs::write(
        root.join("JHN.usfm").as_std_path(),
        "\\id JHN\n\\h John\n\\c 1\n\\p\n\\v 1 In the beginning was the Word.\n",
    )
    .expect("write");
    std::fs::write(
        root.join("biblecompose.toml").as_std_path(),
        "schema_version = 1\n[project]\nname = \"Vedapusthakam\"\n",
    )
    .expect("write");

    let p = project_at(&root);
    assert!(!p.blocked, "{:?}", p.diagnostics);
    let codes: Vec<&str> = p.books.iter().map(|b| b.code.as_str()).collect();
    assert_eq!(codes, ["FRT", "JHN"]);
    let front = &p.books[0];
    assert!(front.builtin);
    assert!(front.included);
    assert_eq!(
        front.sections,
        [
            "Title Page",
            "Copyright",
            "Presentation",
            "Table of Contents"
        ]
    );
    assert!(
        front.path.ends_with("FRT.usfm"),
        "where the file would go: {}",
        front.path
    );
    assert!(!root.join("FRT.usfm").exists(), "and nothing was written");

    write_setting(&root, "books.include", "JHN").expect("leave the front matter out");
    let p = project_at(&root);
    let front = &p.books[0];
    assert_eq!(front.code, "FRT");
    assert!(front.builtin);
    assert!(!front.included);
    assert!(
        !p.diagnostics
            .iter()
            .any(|d| d.message.contains("configured but no file")),
        "the built-in front matter is present: {:?}",
        p.diagnostics
    );
}

// ------------------------------------------------------------- open_url ----

/// **What may be handed to a shell handler, and what may not.**
///
/// The start screen links to where an open-licensed Bible can be downloaded.
/// The address reaches the operating system's URL handler, which opens far
/// more than web pages — so the rule is an allowlist of one scheme rather than
/// a list of things to refuse, which would be a list somebody has to keep
/// complete.
#[test]
fn only_an_https_address_is_opened() {
    use biblecompose_tauri_lib::openable;

    assert!(openable("https://www.open.bible/bibles"));
    assert!(openable("https://example.org/a?b=c#d"));

    // Not even `http`: every address this application has reason to open is
    // one it can reach securely, and the other invites a link rewritten in
    // transit.
    assert!(!openable("http://www.open.bible/bibles"));

    // The schemes that make this worth checking at all. Each opens something
    // that is not a web page, and each is one character of typo away from a
    // check written as "does not start with file:".
    for hostile in [
        "file:///C:/Windows/System32",
        "file:///etc/passwd",
        "ms-settings:privacy",
        "vbscript:msgbox(1)",
        "javascript:alert(1)",
        "data:text/html,<script>alert(1)</script>",
        "shell:startup",
        r"\\server\share",
        r"C:\Windows\System32\cmd.exe",
        "",
    ] {
        assert!(!openable(hostile), "{hostile} should be refused");
    }

    // A space or a control character is not part of an address, and both are
    // how an argument gets split into two.
    assert!(!openable("https://example.org/a b"));
    assert!(!openable("https://example.org/a\nb"));
    assert!(!openable("https://example.org/a\0b"));

    // And nothing unbounded, since it is a process argument.
    assert!(!openable(&format!(
        "https://example.org/{}",
        "a".repeat(3000)
    )));
}

/// The address the window actually passes is one the rule allows — which is
/// the half that would otherwise be found by clicking it.
#[test]
fn the_start_screens_link_is_openable() {
    use biblecompose_tauri_lib::openable;

    let screen = std::fs::read_to_string(
        biblecompose_testkit::repo_root()
            .join("src/components/Welcome.svelte")
            .as_std_path(),
    )
    .expect("the welcome screen is readable");

    let links: Vec<&str> = screen
        .match_indices("https://")
        .map(|(at, _)| {
            let rest = &screen[at..];
            let end = rest.find(['"', '\'', ' ', '\n']).unwrap_or(rest.len());
            &rest[..end]
        })
        .collect();

    assert!(!links.is_empty(), "the start screen should link somewhere");
    for link in links {
        assert!(openable(link), "{link} is on the start screen and refused");
    }
}

/// The window's Make cover: `output/book_cover.pdf` beside the book, sized
/// from the settings, with the font the project ships.
#[test]
fn the_window_makes_a_cover_beside_the_book() {
    let (_dir, root) = project(Some(
        "schema_version = 1\n[cover]\nbinding = \"hardcover\"\npages = 1200\nfont_family = \"Newsreader\"\n",
    ));
    let fonts = root.join("assets/fonts");
    std::fs::create_dir_all(fonts.as_std_path()).unwrap();
    std::fs::copy(
        biblecompose_testkit::repo_root()
            .join("src/assets/fonts/Newsreader-Variable.ttf")
            .as_std_path(),
        fonts.join("Newsreader-Variable.ttf").as_std_path(),
    )
    .unwrap();

    let cover = make_cover_at(&root).expect("a cover");
    assert!(cover.path.ends_with("book_cover.pdf"), "{}", cover.path);
    assert!(Utf8PathBuf::from(&cover.path).is_file());
    assert_eq!(cover.binding, "hardcover");
    assert_eq!(cover.pages, 1200);
    assert_eq!(cover.pages_from, "setting");
    assert!(cover.spine_in > 1.0, "{}", cover.spine_in);

    // And the cover is a setting like any other: written by the form.
    let p = project_at(&root);
    assert!(p
        .settings
        .iter()
        .any(|s| s.key == "cover.border" && s.kind == "choice"));
    assert!(p
        .settings
        .iter()
        .any(|s| s.key == "cover.foil" && s.kind == "color"));
}

/// The Cover section's canvas: the same cover, as SVG, redrawn from the
/// settings as they stand — and a setting changed is a preview changed.
#[test]
fn the_cover_preview_follows_the_settings() {
    let (_dir, root) = project(Some(
        "schema_version = 1
[cover]
pages = 800
font_family = \"Newsreader\"
",
    ));
    let fonts = root.join("assets/fonts");
    std::fs::create_dir_all(fonts.as_std_path()).unwrap();
    std::fs::copy(
        biblecompose_testkit::repo_root()
            .join("src/assets/fonts/Newsreader-Variable.ttf")
            .as_std_path(),
        fonts.join("Newsreader-Variable.ttf").as_std_path(),
    )
    .unwrap();

    let paper = cover_preview_at(&root, true);
    let svg = paper.svg.expect("a drawing");
    assert!(svg.starts_with("<svg"));
    // The lettering is outlines, not text the window would need the font for.
    assert!(svg.contains("<path id=\"cover-g"));
    // Guides were asked for, in magenta.
    assert!(svg.contains("#ff00ff"));
    assert_eq!(paper.binding, "paperback");
    // Nothing was written.
    assert!(!root.join("output/book_cover.pdf").exists());

    write_setting(&root, "cover.binding", "hardcover").expect("a valid value");
    let hard = cover_preview_at(&root, false);
    assert_eq!(hard.binding, "hardcover");
    assert!(hard.width_in > paper.width_in);
    assert!(!hard.svg.unwrap().contains("#ff00ff"));
}

#[test]
fn a_cover_with_no_font_previews_nothing_and_says_why() {
    let (_dir, root) = project(Some(
        "schema_version = 1
[cover]
pages = 800
font_family = \"No Such Family 9\"
",
    ));
    let p = cover_preview_at(&root, false);
    assert!(p.svg.is_none());
    assert!(p.diagnostics.iter().any(|d| d.code == "FONT-001"));
}

/// A cover title's line break is a line on the cover, so the form must be
/// able to write one and read it back.
#[test]
fn a_cover_title_keeps_its_line_break_through_the_form() {
    let (_dir, root) = project(Some("schema_version = 1\n"));
    let p = write_setting(&root, "cover.title", "The Holy\nBible").expect("a valid value");
    let title = p.settings.iter().find(|s| s.key == "cover.title").unwrap();
    assert_eq!(title.value, "The Holy\nBible");
}

// ------------------------------------------------- P6.2: preset looks

use biblecompose_tauri_lib::write_preset;

/// An edition with a look writes it into `styles.toml` as well as its
/// settings into `biblecompose.toml`, and keeps a style the publisher set.
#[test]
fn applying_an_edition_writes_its_look() {
    let (_dir, root) = project(None);
    write_style(&root, "poetry.q1", "indent", "20pt").expect("a length");

    write_preset(&root, "reference").expect("the reference edition applies");

    let settings =
        std::fs::read_to_string(root.join("biblecompose.toml").as_std_path()).expect("settings");
    assert!(settings.contains("columns = 2"), "{settings}");

    let styles = std::fs::read_to_string(root.join("styles.toml").as_std_path()).expect("styles");
    assert!(
        styles.contains("[character.wj]"),
        "red letter missing: {styles}"
    );
    assert!(styles.contains("#a12a22"), "{styles}");
    assert!(
        styles.contains("indent = \"20pt\""),
        "the publisher's style went: {styles}"
    );
}

/// **An edition keeps the project's body font when its own cannot set the
/// text.** Georgian, which DejaVu Serif draws and the Modern edition's
/// Source Serif 4 does not, keeps DejaVu Serif; an English project takes
/// Source Serif 4.
#[test]
fn an_edition_keeps_a_body_font_that_draws_the_text_its_own_cannot() {
    if biblecompose_app::backend_font_dirs().is_empty() {
        return;
    }
    let (_dir, root) = project(Some(
        "schema_version = 1\n[typography]\nfont_family = \"DejaVu Serif\"\n",
    ));
    std::fs::write(
        root.join("JHN.usfm").as_std_path(),
        "\\id JHN\n\\h იოანე\n\\c 1\n\\p\n\\v 1 დასაბამიდან იყო სიტყვა.\n",
    )
    .expect("write the book");
    write_preset(&root, "modern").expect("modern applies");
    let settings =
        std::fs::read_to_string(root.join("biblecompose.toml").as_std_path()).expect("settings");
    assert!(
        settings.contains("font_family = \"DejaVu Serif\""),
        "{settings}"
    );

    let (_dir, root) = project(Some(
        "schema_version = 1\n[typography]\nfont_family = \"DejaVu Serif\"\n",
    ));
    write_preset(&root, "modern").expect("modern applies");
    let settings =
        std::fs::read_to_string(root.join("biblecompose.toml").as_std_path()).expect("settings");
    assert!(
        settings.contains("font_family = \"Source Serif 4\""),
        "{settings}"
    );
}

/// An edition that is only a page writes no style sheet at all.
#[test]
fn an_edition_without_a_look_leaves_the_sheet_alone() {
    let (_dir, root) = project(None);
    write_preset(&root, "large-print").expect("large print applies");
    assert!(!root.join("styles.toml").exists());
}

// ------------------------------------- removing what this release cannot use

use biblecompose_tauri_lib::remove_invalid_keys;

/// The project lists the keys it cannot use, from both files, and removing
/// them leaves a project with nothing to complain about and its good settings
/// intact.
#[test]
fn invalid_keys_are_listed_and_removed() {
    let (_dir, root) = project(Some(
        "schema_version = 1\n[project]\nname = \"Kept\"\n[page]\ncolumns = \"two\"\nshimmer = 1\n",
    ));
    std::fs::write(
        root.join("styles.toml").as_std_path(),
        "[verse]\ncolor = \"#123456\"\nsparkle = true\n[chaptr]\nfont_size = \"20pt\"\n",
    )
    .expect("styles");

    let before = project_at(&root);
    let mut listed: Vec<(String, String)> = before
        .invalid_keys
        .iter()
        .map(|k| (k.file.clone(), k.key.clone()))
        .collect();
    listed.sort();
    assert_eq!(
        listed,
        [
            ("biblecompose.toml".to_owned(), "page.columns".to_owned()),
            ("biblecompose.toml".to_owned(), "page.shimmer".to_owned()),
            ("styles.toml".to_owned(), "chaptr".to_owned()),
            ("styles.toml".to_owned(), "verse.sparkle".to_owned()),
        ]
    );

    let after = remove_invalid_keys(&root).expect("removed");
    assert!(after.invalid_keys.is_empty(), "{:?}", after.invalid_keys);
    assert!(
        after
            .diagnostics
            .iter()
            .all(|d| !d.code.starts_with("CFG") && !d.code.starts_with("STY")),
        "{:?}",
        after
            .diagnostics
            .iter()
            .map(|d| &d.code)
            .collect::<Vec<_>>()
    );
    let settings =
        std::fs::read_to_string(root.join("biblecompose.toml").as_std_path()).expect("settings");
    assert!(settings.contains("name = \"Kept\""), "{settings}");
    let styles = std::fs::read_to_string(root.join("styles.toml").as_std_path()).expect("styles");
    assert!(styles.contains("color = \"#123456\""), "{styles}");
}

/// A project with nothing wrong offers nothing, and removing nothing writes
/// nothing.
#[test]
fn a_clean_project_has_nothing_to_remove() {
    let (_dir, root) = project(Some("schema_version = 1\n[page]\ncolumns = 1\n"));
    assert!(project_at(&root).invalid_keys.is_empty());
    let path = root.join("biblecompose.toml");
    let modified = std::fs::metadata(path.as_std_path())
        .and_then(|m| m.modified())
        .expect("mtime");
    remove_invalid_keys(&root).expect("nothing to do");
    let again = std::fs::metadata(path.as_std_path())
        .and_then(|m| m.modified())
        .expect("mtime");
    assert_eq!(modified, again, "the file was rewritten");
}
