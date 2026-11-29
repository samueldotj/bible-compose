//! The backend boundary (ADR-004, ADR-009): what `biblecompose-app` hands a
//! typesetter and what it hears back.
//!
//! One trait and one implementation. The three inputs to emission —
//! document, settings, styles — are backend-neutral, so this is the portable
//! boundary: a second backend would be a second implementation reading the
//! same three, as SILE was until ADR-009 retired it.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use biblecompose_diagnostics::Diagnostic;
use camino::Utf8PathBuf;

/// One invocation of the typesetting backend.
#[derive(Debug, Clone)]
pub struct BackendJob {
    /// The emitted document. A `String`, not a path: the caller decides where
    /// it lands, and `keep_intermediates` is its decision to make.
    pub xml: String,
    /// A scratch directory this job owns. Never the project, never the output.
    pub work_dir: Utf8PathBuf,
    /// Where the PDF should be written *inside* `work_dir`. Publishing it to
    /// the project is a separate step, so a failure cannot reach the
    /// destination (BLD-009, BLD-010).
    pub pdf_name: String,
    /// Directories searched for a `biblecompose.typ` to use in place of the
    /// built-in template: a development and test override, empty in use.
    pub template_dirs: Vec<Utf8PathBuf>,
    /// Resolved as the file root, so relative asset paths in the document
    /// mean what the project means by them.
    pub project_root: Utf8PathBuf,
    /// Resolved settings, as the template reads them.
    ///
    /// An ordered `Vec` rather than a map: the order is part of what makes two
    /// runs of the same build identical (DET-001), and a `HashMap` would
    /// reorder it per process.
    ///
    /// Plain strings, and there is no way to pass anything else — [ADR-005]
    /// requires that provenance cannot reach the backend, because a file path
    /// that can influence the output is a file path that can reach a golden
    /// file.
    ///
    /// [ADR-005]: ../../../docs/adr/005-provenance.md
    pub settings: Vec<(String, String)>,
}

impl BackendJob {
    pub fn xml_path(&self) -> Utf8PathBuf {
        self.work_dir.join("document.xml")
    }

    pub fn pdf_path(&self) -> Utf8PathBuf {
        self.work_dir.join(&self.pdf_name)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BackendOutcome {
    /// The PDF, inside the job's work directory.
    pub pdf: Utf8PathBuf,
    pub version: BackendVersion,
    pub exit_code: Option<i32>,
}

/// Recorded in every build log (SILE-002).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BackendVersion {
    /// The whole banner, verbatim.
    pub raw: String,
    pub semver: Option<String>,
}

impl std::fmt::Display for BackendVersion {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.raw)
    }
}

/// A line of backend output, tagged with the stream it belongs to.
///
/// SILE-006: nothing is dropped. The log keeps both.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LogLine {
    pub stream: Stream,
    pub text: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stream {
    Stdout,
    Stderr,
}

/// Everything a running backend has to say.
///
/// Two kinds, because a log line and a page are different things to a person
/// watching: one is evidence for a support question, the other is evidence
/// that the wait is finite.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BackendEvent {
    Log(LogLine),
    /// The document has this many pages set.
    Page(u32),
    /// Still working. Sent a few times a second while the typesetter runs,
    /// because Typst says nothing until it has finished: the application
    /// turns the time it has taken into an estimate for the progress bar.
    Tick,
}

/// Cooperative cancellation, shared with whoever can press the button.
///
/// Cheap to clone and safe to poll from any thread.
#[derive(Debug, Clone, Default)]
pub struct CancelToken(Arc<AtomicBool>);

impl CancelToken {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn cancel(&self) {
        self.0.store(true, Ordering::SeqCst);
    }

    pub fn is_cancelled(&self) -> bool {
        self.0.load(Ordering::SeqCst)
    }
}

/// The only route to typesetting (SILE-001).
pub trait Backend {
    fn version(&self) -> Result<BackendVersion, Diagnostic>;

    fn run(
        &self,
        job: &BackendJob,
        cancel: &CancelToken,
        report: &mut dyn FnMut(BackendEvent),
    ) -> Result<BackendOutcome, Diagnostic>;

    /// Directories this backend will find fonts in, beyond the system's.
    ///
    /// Pre-flight has to check the face the backend will actually use
    /// (ARCHITECTURE §7.1), and the application ships fonts the operating
    /// system has never heard of — including the built-in default.
    fn font_dirs(&self) -> Vec<Utf8PathBuf> {
        Vec::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cancel_token_is_shared_across_clones() {
        let a = CancelToken::new();
        let b = a.clone();
        assert!(!b.is_cancelled());
        a.cancel();
        assert!(b.is_cancelled(), "a clone must observe the cancellation");
    }

    #[test]
    fn job_paths_stay_inside_the_work_directory() {
        let job = BackendJob {
            xml: String::new(),
            work_dir: Utf8PathBuf::from("/tmp/build-1"),
            pdf_name: "MyBible.pdf".to_owned(),
            template_dirs: vec![],
            project_root: Utf8PathBuf::from("/project"),
            settings: Vec::new(),
        };
        assert_eq!(job.xml_path(), "/tmp/build-1/document.xml");
        assert_eq!(job.pdf_path(), "/tmp/build-1/MyBible.pdf");
    }
}
