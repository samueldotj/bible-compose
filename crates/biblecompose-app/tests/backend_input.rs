//! P2.3 part 2 and P3.4 — resolved configuration reaching the page.
//!
//! The interesting failure here is not a wrong value, it is a value the
//! template has never heard of: a setting the application sends and nothing
//! reads is a knob that turns nothing, and one the template reads and nothing
//! sends is a feature no publisher can reach. The last two tests hold both
//! ends together.

use biblecompose_app::backend_input::class_options;
use biblecompose_config::{settings, ConfigDocument, Settings};
use biblecompose_testkit::repo_root;

fn options(toml: &str) -> Vec<(String, String)> {
    let doc = ConfigDocument::parse("biblecompose.toml", toml.to_owned()).expect("valid fixture");
    let (settings, diagnostics) = settings::resolve(Some(&doc));
    assert!(
        diagnostics.is_empty(),
        "the fixture should be clean: {:?}",
        diagnostics
            .iter()
            .map(|d| d.to_string())
            .collect::<Vec<_>>()
    );
    class_options(&settings)
}

fn get<'a>(options: &'a [(String, String)], key: &str) -> &'a str {
    options
        .iter()
        .find(|(k, _)| k == key)
        .map(|(_, v)| v.as_str())
        .unwrap_or_else(|| panic!("no `{key}` among {options:?}"))
}

#[test]
fn the_built_in_settings_produce_the_page_the_class_produced_before_there_was_one() {
    let o = class_options(&Settings::builtin());

    assert_eq!(get(&o, "papersize"), "432pt x 648pt", "6x9in");
    assert_eq!(get(&o, "columns"), "2");
    // The class's own fallbacks are percentages of the page; these are those
    // percentages at 6x9in, so wiring settings through did not move any type.
    assert_eq!(get(&o, "margintop"), "58.32pt"); // 9%ph
    assert_eq!(get(&o, "marginbottom"), "77.76pt"); // 12%ph
    assert_eq!(get(&o, "margininner"), "47.52pt"); // 11%pw
    assert_eq!(get(&o, "marginouter"), "34.56pt"); // 8%pw
    assert_eq!(get(&o, "gutter"), "15.12pt"); // 3.5%pw
    assert_eq!(get(&o, "headsep"), "25.92pt"); // 4%ph
    assert_eq!(get(&o, "footsep"), "19.44pt"); // 3%ph

    assert_eq!(get(&o, "fontfamily"), "DejaVu Serif");
    assert_eq!(get(&o, "fontsize"), "9.2pt");
    assert_eq!(get(&o, "leading"), "11.2pt");
}

#[test]
fn a_setting_reaches_the_backend_as_points_however_it_was_written() {
    for written in ["0.55in", "39.6pt", "13.97mm"] {
        let o = options(&format!(
            "schema_version = 1\n[page]\nmargin_top = \"{written}\"\n"
        ));
        assert_eq!(
            get(&o, "margintop"),
            "39.6pt",
            "{written} must produce the same argument as every other spelling"
        );
    }
}

#[test]
fn booleans_cross_as_the_words_the_class_reads() {
    let o = options("schema_version = 1\n[numbering]\nshow_verse_numbers = false\n");
    assert_eq!(get(&o, "versenumbers"), "false");
    assert_eq!(get(&o, "chapternumbers"), "true");
}

#[test]
fn the_option_list_is_ordered_so_two_identical_builds_are_identical() {
    let a = class_options(&Settings::builtin());
    let b = class_options(&Settings::builtin());
    assert_eq!(a, b);
    assert_eq!(a.first().map(|(k, _)| k.as_str()), Some("papersize"));
}

/// ADR-005: nothing that reaches the backend can say where it came from.
///
/// The type system already guarantees this — `class_options` returns
/// `Vec<(String, String)>` and there is no way to put an `Origin` in one — so
/// what this checks is the thing a type cannot: that no value happens to
/// *contain* a file path.
#[test]
fn no_option_value_carries_a_file_path() {
    let o = options("schema_version = 1\n[page]\nsize = \"a5\"\n");
    for (key, value) in &o {
        assert!(
            !value.contains("biblecompose.toml") && !value.contains(':'),
            "`{key}` carries something that looks like a location: {value:?}"
        );
    }
}

/// The settings the template reads: every key named in a call to `opt`,
/// `flag`, `thick` or `rule-ink` in any of its modules. Read out of the
/// template itself rather than a list kept here, because a second list is a
/// second thing to forget.
fn read_by_the_template() -> Vec<String> {
    let dir = repo_root().join("crates/biblecompose-typst/typst");
    let mut keys = Vec::new();
    for entry in std::fs::read_dir(dir.as_std_path()).expect("the template folder") {
        let path = entry.expect("an entry").path();
        if path.extension().and_then(|e| e.to_str()) != Some("typ") {
            continue;
        }
        let text = std::fs::read_to_string(&path).expect("a readable module");
        for call in ["opt(\"", "flag(\"", "thick(\"", "rule-ink(\""] {
            for (at, _) in text.match_indices(call) {
                let rest = &text[at + call.len()..];
                let key: String = rest
                    .chars()
                    .take_while(|c| c.is_ascii_lowercase())
                    .collect();
                if !key.is_empty() && rest[key.len()..].starts_with('"') && !keys.contains(&key) {
                    keys.push(key);
                }
            }
        }
    }
    assert!(
        keys.len() > 20,
        "the template's settings were not found: {keys:?}"
    );
    keys
}

/// The running head's twelve slots are read by a name the template puts
/// together — `recto` or `verso`, `header` or `footer`, and the position.
fn a_head_slot(key: &str) -> bool {
    ["recto", "verso"].iter().any(|side| {
        key.strip_prefix(side).is_some_and(|rest| {
            ["header", "footer"].iter().any(|line| {
                rest.strip_prefix(line)
                    .is_some_and(|pos| ["left", "center", "right"].contains(&pos))
            })
        })
    })
}

/// Every setting the application sends is one the template reads.
#[test]
fn every_option_the_application_sends_is_one_the_template_reads() {
    let read = read_by_the_template();
    for (key, _) in class_options(&Settings::builtin()) {
        assert!(
            read.contains(&key) || a_head_slot(&key),
            "the application sends `{key}`, which no module of the template reads — \
             a setting that changes nothing on the page.\n  read: {read:?}"
        );
    }
}

/// And the other direction: a setting the template reads that nothing sends
/// is a feature a publisher cannot reach.
#[test]
fn every_option_the_template_reads_is_one_the_application_sends() {
    let sent = class_options(&Settings::builtin());
    for key in read_by_the_template() {
        assert!(
            sent.iter().any(|(k, _)| *k == key),
            "the template reads `{key}`, but no setting reaches it — it is a knob \
             with nothing attached to it"
        );
    }
}
