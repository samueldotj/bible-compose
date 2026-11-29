//! The Typst backend behind [`Backend`]: write the two inputs, compile on a
//! thread, and turn the outcome into the events and diagnostics the build
//! understands.
//!
//! **Cancellation.** Typst cannot be interrupted, so the compile runs on its
//! own thread and a cancelled build stops *waiting* for it: the build reports
//! cancelled within one poll, and the abandoned thread finishes into a work
//! directory nobody reads. A panic in the compiler is caught at the thread
//! boundary and becomes a diagnostic rather than taking the window down
//! (NFR-007).

use std::sync::mpsc;
use std::time::Duration;

use biblecompose_diagnostics::{code, Diagnostic, SourceLoc};
use camino::Utf8PathBuf;

use crate::backend::{
    Backend, BackendEvent, BackendJob, BackendOutcome, BackendVersion, CancelToken, LogLine, Stream,
};

/// Where a project keeps the fonts it ships, relative to its root.
pub const PROJECT_FONTS: &str = "assets/fonts";

#[derive(Debug, Clone, Default)]
pub struct TypstBackend {
    /// Extra `sys.inputs`, for experiments (`debug`, `linebreaks`).
    pub inputs: Vec<(String, String)>,
}

impl TypstBackend {
    pub fn new() -> Self {
        Self::default()
    }
}

impl Backend for TypstBackend {
    fn version(&self) -> Result<BackendVersion, Diagnostic> {
        Ok(BackendVersion {
            raw: crate::version(),
            semver: Some(crate::TYPST_VERSION.to_owned()),
        })
    }

    fn font_dirs(&self) -> Vec<Utf8PathBuf> {
        crate::shipped_font_dirs()
    }

    fn run(
        &self,
        job: &BackendJob,
        cancel: &CancelToken,
        report: &mut dyn FnMut(BackendEvent),
    ) -> Result<BackendOutcome, Diagnostic> {
        let version = self.version()?;
        let xml_path = job.xml_path();
        write(&xml_path, job.xml.as_bytes())?;
        let settings = job.work_dir.join("settings.json");
        write(&settings, crate::settings_json(&job.settings).as_bytes())?;

        let mut font_dirs = vec![job.project_root.join(PROJECT_FONTS)];
        font_dirs.extend(self.font_dirs());
        let tj = crate::Job {
            root: job.project_root.clone(),
            document: xml_path,
            settings,
            pdf: job.pdf_path(),
            font_dirs,
            inputs: self.inputs.clone(),
            // A template in one of the job's template directories stands in
            // for the built-in one.
            template: job
                .template_dirs
                .iter()
                .map(|d| d.join("biblecompose.typ"))
                .find(|p| p.as_std_path().is_file()),
        };

        log(report, Stream::Stdout, version.raw.clone());
        let (tx, rx) = mpsc::channel();
        let worker = std::thread::Builder::new()
            .name("typst".into())
            // Typst recurses through the document tree; a whole Bible's worth
            // of nested content wants more than the default 2 MB.
            .stack_size(256 << 20)
            .spawn(move || {
                let r = std::panic::catch_unwind(|| crate::compile(&tj));
                let _ = tx.send(r);
            })
            .map_err(|e| {
                Diagnostic::error(code::NONZERO_EXIT, "the typesetter could not be started")
                    .detail(e.to_string())
            })?;

        // A heartbeat for the progress bar, a few times a second.
        let mut last_tick = std::time::Instant::now();
        let result = loop {
            if cancel.is_cancelled() {
                // Walk away; see the module comment.
                drop(worker);
                return Err(Diagnostic::error(
                    code::CANCELLED,
                    "the build was cancelled",
                ));
            }
            if last_tick.elapsed() >= Duration::from_millis(200) {
                last_tick = std::time::Instant::now();
                report(BackendEvent::Tick);
            }
            match rx.recv_timeout(Duration::from_millis(50)) {
                Ok(r) => break r,
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                Err(mpsc::RecvTimeoutError::Disconnected) => {
                    return Err(Diagnostic::error(
                        code::CLASS_DEFECT,
                        "the typesetter stopped without a result",
                    ))
                }
            }
        };
        let _ = worker.join();

        let compiled = match result {
            Ok(Ok(c)) => c,
            Ok(Err(d)) => {
                if let Some(detail) = &d.detail {
                    for line in detail.lines() {
                        log(report, Stream::Stderr, line.to_owned());
                    }
                }
                return Err(d);
            }
            Err(panic) => {
                let what = panic
                    .downcast_ref::<String>()
                    .cloned()
                    .or_else(|| panic.downcast_ref::<&str>().map(|s| (*s).to_owned()))
                    .unwrap_or_default();
                log(report, Stream::Stderr, format!("panic: {what}"));
                return Err(Diagnostic::error(
                    code::CLASS_DEFECT,
                    "the typesetter crashed while composing the book",
                )
                .help("this is a defect in BibleCompose; please report it with the build log")
                .detail(what));
            }
        };
        for w in &compiled.warnings {
            for line in w.lines() {
                log(report, Stream::Stderr, line.to_owned());
            }
        }
        // Typst lays the whole document out before it has a page to report,
        // so progress arrives at the end, in one step.
        report(BackendEvent::Page(compiled.pages as u32));
        log(
            report,
            Stream::Stdout,
            format!("{} pages, {} bytes", compiled.pages, compiled.bytes),
        );

        let pdf = job.pdf_path();
        let ok = std::fs::metadata(pdf.as_std_path())
            .map(|m| m.len() > 0)
            .unwrap_or(false);
        if !ok {
            return Err(
                Diagnostic::error(code::NO_OUTPUT, "the typesetter produced no PDF")
                    .at(SourceLoc::file(pdf)),
            );
        }
        Ok(BackendOutcome {
            pdf,
            version,
            exit_code: Some(0),
        })
    }
}

fn write(path: &camino::Utf8Path, bytes: &[u8]) -> Result<(), Diagnostic> {
    std::fs::write(path.as_std_path(), bytes).map_err(|e| {
        Diagnostic::error(code::PUBLISH_FAILED, "could not write the backend input")
            .at(SourceLoc::file(path.to_owned()))
            .detail(e.to_string())
    })
}

fn log(report: &mut dyn FnMut(BackendEvent), stream: Stream, text: String) {
    report(BackendEvent::Log(LogLine { stream, text }));
}
