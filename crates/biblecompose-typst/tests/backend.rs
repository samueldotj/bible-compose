//! The backend on its own: a fixture through the emitter and `TypstBackend`,
//! with no application around it.
//!
//! The typesetter is linked in (ADR-009), so nothing here skips.

use biblecompose_scripture::fixtures;
use biblecompose_typst::{
    emit, Backend, BackendEvent, BackendJob, CancelToken, LogLine, Stream, TypstBackend,
};
use camino::Utf8PathBuf;

fn tmp() -> (tempfile::TempDir, Utf8PathBuf) {
    let guard = tempfile::tempdir().expect("temp dir");
    let path = Utf8PathBuf::from_path_buf(guard.path().to_path_buf()).expect("UTF-8 temp path");
    (guard, path)
}

fn job_for(name: &str, root: &Utf8PathBuf) -> BackendJob {
    let doc = fixtures::by_name(name).expect("a known fixture");
    let work = root.join("work");
    std::fs::create_dir_all(work.as_std_path()).expect("work directory");
    BackendJob {
        xml: emit(&doc, &[]).xml,
        work_dir: work,
        pdf_name: "out.pdf".to_owned(),
        template_dirs: Vec::new(),
        project_root: root.clone(),
        settings: vec![
            ("columns".to_owned(), "1".to_owned()),
            ("versenumbers".to_owned(), "true".to_owned()),
            ("chapternumbers".to_owned(), "true".to_owned()),
            ("rectoheaderleft".to_owned(), "\"{Book}\"".to_owned()),
        ],
    }
}

fn logs(events: &[BackendEvent]) -> Vec<LogLine> {
    events
        .iter()
        .filter_map(|e| match e {
            BackendEvent::Log(l) => Some(l.clone()),
            BackendEvent::Page(_) | BackendEvent::Tick => None,
        })
        .collect()
}

/// SILE-002: the version is detected and recorded — the typesetter's and the
/// template's, which is this release's.
#[test]
fn the_backend_reports_a_version() {
    let v = TypstBackend::new().version().expect("a version");
    assert!(v.raw.contains("Typst"), "{v}");
    assert!(v.raw.contains(env!("CARGO_PKG_VERSION")), "{v}");
    assert!(v.semver.is_some());
}

/// SILE-009: the template is versioned with the application, because it is
/// compiled into it. There is no class file on disk to be a different
/// release's: a build with no template override uses the built-in one.
#[test]
fn the_template_is_the_one_built_in() {
    let (_g, root) = tmp();
    let job = job_for("john_1_1_5", &root);
    let mut events = Vec::new();
    let out = TypstBackend::new()
        .run(&job, &CancelToken::new(), &mut |e| events.push(e))
        .expect("the fixture builds with the built-in template");
    let raw = std::fs::read(out.pdf.as_std_path()).expect("the PDF");
    assert!(raw.starts_with(b"%PDF"), "a PDF");
    assert!(
        biblecompose_typst::TEMPLATE
            .iter()
            .any(|(name, _)| *name == "biblecompose.typ"),
        "the entry point is compiled in"
    );
}

/// SILE-006: what the backend says is captured and goes with the build: the
/// version line first, the page count, and its warnings on their own stream.
#[test]
fn backend_output_is_captured_from_both_streams() {
    let (_g, root) = tmp();
    let job = job_for("john_1_1_5", &root);
    let mut events = Vec::new();
    TypstBackend::new()
        .run(&job, &CancelToken::new(), &mut |e| events.push(e))
        .expect("builds");
    let lines = logs(&events);
    assert!(
        lines
            .iter()
            .any(|l| l.stream == Stream::Stdout && l.text.contains("Typst")),
        "{lines:?}"
    );
    assert!(lines.iter().any(|l| l.text.contains("pages")), "{lines:?}");
    assert!(
        events
            .iter()
            .any(|e| matches!(e, BackendEvent::Page(n) if *n > 0)),
        "the page count is reported"
    );

    // And a failure's words reach the log on stderr, not only the diagnostic.
    let templates = root.join("templates");
    std::fs::create_dir_all(templates.as_std_path()).expect("template directory");
    std::fs::write(
        templates.join("biblecompose.typ").as_std_path(),
        "#panic(\"said on stderr\")\n",
    )
    .expect("write the template");
    let mut failing = job_for("john_1_1_5", &root);
    failing.template_dirs = vec![templates];
    let mut events = Vec::new();
    let err = TypstBackend::new()
        .run(&failing, &CancelToken::new(), &mut |e| events.push(e))
        .expect_err("the template fails");
    assert!(err.code.to_string().starts_with("TYPESET-"), "{err}");
    assert!(
        logs(&events)
            .iter()
            .any(|l| l.stream == Stream::Stderr && l.text.contains("said on stderr")),
        "{:?}",
        logs(&events)
    );
}

/// BLD-006: a cancelled build says so, at once.
#[test]
fn a_cancelled_build_reports_cancellation() {
    let (_g, root) = tmp();
    let job = job_for("john_1_1_5", &root);
    let cancel = CancelToken::new();
    cancel.cancel();
    let err = TypstBackend::new()
        .run(&job, &cancel, &mut |_| {})
        .expect_err("cancelled");
    assert_eq!(err.code, biblecompose_diagnostics::code::CANCELLED);
}

/// The backend writes inside its work directory and nowhere else in the
/// project.
#[test]
fn the_backend_writes_only_inside_its_work_directory() {
    let (_g, root) = tmp();
    let job = job_for("john_1_1_5", &root);
    TypstBackend::new()
        .run(&job, &CancelToken::new(), &mut |_| {})
        .expect("builds");
    let top: Vec<String> = std::fs::read_dir(root.as_std_path())
        .expect("readable")
        .filter_map(Result::ok)
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .collect();
    assert_eq!(top, vec!["work".to_owned()], "{top:?}");
}
