//! The typesetting backend (ADR-009): the XML emitter, the template, the
//! `World` it runs in, the compile, and [`TypstBackend`] behind [`Backend`].
//!
//! ADR-004: nothing but `biblecompose-app` may depend on this crate, and
//! nothing above the app ever names [`TypstBackend`].
//!
//! **Scripture stays data (ADR-002).** The template is compiled into this
//! crate and is the only Typst source there is. The document and the settings
//! reach it as files it reads with `xml()` and `json()`; no Typst markup is
//! ever generated from user text, so there is nothing to escape.

pub mod backend;
pub mod emit;
mod process;

pub use backend::{
    Backend, BackendEvent, BackendJob, BackendOutcome, BackendVersion, CancelToken, LogLine, Stream,
};
pub use emit::{emit, emit_hiding, Emitted, Hidden, LineMap, LineRef, StyleRule, CONTRACT_VERSION};
pub use process::{TypstBackend, PROJECT_FONTS};

use std::path::{Path, PathBuf};
use std::sync::OnceLock;

use biblecompose_diagnostics::{code, Diagnostic, SourceLoc};
use camino::{Utf8Path, Utf8PathBuf};
use typst::diag::{FileError, FileResult, Severity, SourceDiagnostic};
use typst::foundations::{Bytes, Datetime, Dict, Duration, IntoValue};
use typst::syntax::{FileId, RootedPath, Source, VirtualPath, VirtualRoot};
use typst::text::{Font, FontBook, FontInfo};
use typst::utils::LazyHash;
use typst::{Library, LibraryExt, World, WorldExt};
use typst_kit::files::{FileLoader, FileStore, FsRoot};
use typst_kit::fonts::{self, FontPath, FontStore};
use typst_layout::PagedDocument;

/// The template, compiled in: `biblecompose.typ` and the modules it imports.
/// There is no class file to find, so the class/application version mismatch
/// SILE-009 guards against cannot happen.
pub const TEMPLATE: &[(&str, &str)] = &[
    (
        "biblecompose.typ",
        include_str!("../typst/biblecompose.typ"),
    ),
    ("core.typ", include_str!("../typst/core.typ")),
    ("inline.typ", include_str!("../typst/inline.typ")),
    ("paragraphs.typ", include_str!("../typst/paragraphs.typ")),
    ("blocks.typ", include_str!("../typst/blocks.typ")),
    ("outline.typ", include_str!("../typst/outline.typ")),
    ("chapters.typ", include_str!("../typst/chapters.typ")),
    ("page.typ", include_str!("../typst/page.typ")),
    ("front.typ", include_str!("../typst/front.typ")),
];

/// Read the template from this file — and its modules from the same folder —
/// instead of the compiled-in copy. A development aid: edit and re-run a test
/// without relinking. Never set by the application.
pub const TEMPLATE_ENV: &str = "BIBLECOMPOSE_TYPST_TEMPLATE";

/// The folder the template's files sit in, in the virtual file system. A name
/// no project folder has, so a project's own files are never mistaken for it.
const DIR: &str = "/__biblecompose__/";

/// The entry point.
const MAIN: &str = "/__biblecompose__/biblecompose.typ";

/// Faces Windows, macOS and Linux carry for scripts a publisher's font may
/// not cover, in the order the template falls back through them.
const FALLBACK: &[&str] = &[
    "Nirmala UI",
    "Leelawadee UI",
    "Myanmar Text",
    "Microsoft YaHei",
    "Ebrima",
    "Segoe UI Historic",
    "Noto Sans",
    "Noto Serif",
    "Times New Roman",
    "DejaVu Serif",
    "Libertinus Serif",
];

/// The Typst release linked in.
pub const TYPST_VERSION: &str = "0.15.1";

/// The banner recorded in every build log (SILE-002).
pub fn version() -> String {
    format!(
        "Typst {TYPST_VERSION} (BibleCompose template {})",
        env!("CARGO_PKG_VERSION")
    )
}

/// One compilation.
#[derive(Debug, Clone)]
pub struct Job {
    /// The root of the virtual file system: the project. Relative figure paths
    /// in the document resolve against it, as they did against SILE's working
    /// directory.
    pub root: Utf8PathBuf,
    /// The emitted contract-v1 document. Must be inside `root`.
    pub document: Utf8PathBuf,
    /// The settings, as a JSON object of strings. Must be inside `root`.
    pub settings: Utf8PathBuf,
    /// Where the PDF is written.
    pub pdf: Utf8PathBuf,
    /// Directories searched for fonts before the system's: the project's own
    /// `assets/fonts`, then the ones this installation ships.
    pub font_dirs: Vec<Utf8PathBuf>,
    /// Extra `sys.inputs`, for tests and diagnostics (`debug`, `figures`).
    pub inputs: Vec<(String, String)>,
    /// A template to use in place of the compiled-in entry point, its
    /// modules still the compiled-in ones: the Typst counterpart of a class
    /// found on SILE's path, which is how the failure-mapping tests force a
    /// failure without corrupting the Scripture.
    pub template: Option<Utf8PathBuf>,
}

/// What a successful compilation produced.
#[derive(Debug, Clone)]
pub struct Compiled {
    pub pages: usize,
    pub bytes: usize,
    /// Typst's warnings, as text. Logged, never blocking.
    pub warnings: Vec<String>,
}

/// Compile one job to a PDF on disk.
///
/// Synchronous and uninterruptible: Typst has no cancellation hook. The caller
/// runs this on a thread it can walk away from, which is the cancellation
/// story (BLD-006) until the worker process lands.
pub fn compile(job: &Job) -> Result<Compiled, Diagnostic> {
    let root = job.root.as_std_path().canonicalize().map_err(|e| {
        Diagnostic::error(code::NOT_FOUND, "the project folder could not be opened")
            .at(SourceLoc::file(job.root.clone()))
            .detail(e.to_string())
    })?;
    let inside = |p: &Utf8Path| -> Result<String, Diagnostic> {
        let abs = p.as_std_path().canonicalize().map_err(|e| {
            Diagnostic::error(code::NO_OUTPUT, "the backend input could not be read")
                .at(SourceLoc::file(p.to_owned()))
                .detail(e.to_string())
        })?;
        let rel = abs.strip_prefix(&root).map_err(|_| {
            Diagnostic::error(code::NO_OUTPUT, "the backend input is outside the project")
                .at(SourceLoc::file(p.to_owned()))
        })?;
        Ok(format!("/{}", rel.to_string_lossy().replace('\\', "/")))
    };

    let mut inputs: Vec<(String, String)> = vec![
        ("doc".into(), inside(&job.document)?),
        ("opts".into(), inside(&job.settings)?),
    ];
    inputs.extend(job.inputs.iter().cloned());
    let mut store = FontStore::new();
    for dir in &job.font_dirs {
        if dir.as_std_path().is_dir() {
            store.extend(fonts::scan(dir.as_std_path()));
        }
    }
    for (path, index, info) in system_fonts() {
        store.push((
            FontPath {
                path: path.clone(),
                index: *index,
            },
            info.clone(),
        ));
    }

    // The fallback faces the template may name, narrowed to those this
    // machine has: naming one it has not got is a warning in every build log.
    let fallback: Vec<&str> = FALLBACK
        .iter()
        .copied()
        .filter(|f| store.book().contains_family(&f.to_lowercase()))
        .collect();
    inputs.push(("fallback".into(), fallback.join(",")));
    let inputs: Dict = inputs
        .into_iter()
        .map(|(k, v)| (k.as_str().into(), v.as_str().into_value()))
        .collect();

    let main = RootedPath::new(
        VirtualRoot::Project,
        VirtualPath::new(MAIN).expect("a valid virtual path"),
    )
    .intern();
    let world = BcWorld {
        library: LazyHash::new(Library::builder().with_inputs(inputs).build()),
        fonts: store,
        files: FileStore::new(Loader {
            main,
            root: FsRoot::new(root.clone()),
            template: job.template.as_ref().map(|t| t.as_std_path().to_path_buf()),
        }),
        main,
    };

    let result = typst::compile::<PagedDocument>(&world);
    let warnings: Vec<String> = result
        .warnings
        .iter()
        .map(|w| describe(&world, w))
        .collect();
    let doc = result.output.map_err(|errors| {
        let mut lines: Vec<String> = errors.iter().map(|e| describe(&world, e)).collect();
        lines.dedup();
        to_diagnostic(&errors, lines.join("\n"))
    })?;

    let options = typst_pdf::PdfOptions::default();
    let pdf = typst_pdf::pdf(&doc, &options).map_err(|errors| {
        let lines: Vec<String> = errors.iter().map(|e| describe(&world, e)).collect();
        Diagnostic::error(code::CLASS_DEFECT, "the PDF could not be written")
            .detail(lines.join("\n"))
    })?;
    std::fs::write(job.pdf.as_std_path(), &pdf).map_err(|e| {
        Diagnostic::error(code::NO_OUTPUT, "the PDF could not be written")
            .at(SourceLoc::file(job.pdf.clone()))
            .detail(e.to_string())
    })?;
    Ok(Compiled {
        pages: doc.pages().len(),
        bytes: pdf.len(),
        warnings,
    })
}

/// A failure, classified the way `biblecompose-sile::failure` classifies
/// SILE's: by what the publisher can do about it.
fn to_diagnostic(errors: &[SourceDiagnostic], detail: String) -> Diagnostic {
    let first = errors.first().map(|e| e.message.as_str()).unwrap_or("");
    if first.contains("failed to parse XML") || first.contains("failed to parse JSON") {
        return Diagnostic::error(
            code::MALFORMED_DOCUMENT,
            "the generated document could not be read by the typesetter",
        )
        .help("this is a defect in BibleCompose, not in your Scripture; please report it with the build log")
        .detail(detail);
    }
    if first.to_lowercase().contains("font") {
        return Diagnostic::error(
            code::FONT_UNAVAILABLE,
            "a font the book needs could not be loaded",
        )
        .help("install the font, or put its file in assets/fonts/")
        .detail(detail);
    }
    if first.contains("file not found") || first.contains("failed to load file") {
        return Diagnostic::error(code::NO_OUTPUT, "a file the book needs could not be loaded")
            .help("check that every figure the Scripture names is in the project")
            .detail(detail);
    }
    if first.contains("maximum") && first.contains("depth") {
        return Diagnostic::error(code::BACKEND_EXHAUSTED, "the typesetter ran out of room")
            .detail(detail);
    }
    Diagnostic::error(
        code::CLASS_DEFECT,
        "the typesetter failed while composing the book",
    )
    .help("this is a defect in BibleCompose; please report it with the build log")
    .detail(detail)
}

/// One diagnostic as a line: severity, where, what, and the call trace.
fn describe(world: &BcWorld, d: &SourceDiagnostic) -> String {
    let sev = match d.severity {
        Severity::Error => "error",
        Severity::Warning => "warning",
    };
    let mut s = format!("{sev}: {}", d.message);
    if let Some(at) = locate(world, d.span) {
        s = format!("{at}: {s}");
    }
    for hint in &d.hints {
        s.push_str(&format!("\n  hint: {}", hint.v));
    }
    for point in d.trace.iter().take(4) {
        if let Some(at) = locate(world, point.span) {
            s.push_str(&format!("\n  at {at}: {}", point.v));
        }
    }
    s
}

fn locate(world: &BcWorld, span: impl Into<typst::syntax::DiagSpan> + Copy) -> Option<String> {
    let span = span.into();
    let id = span.id()?;
    let range = world.range(span)?;
    let path = id.vpath().get_without_slash().to_owned();
    let name = path
        .strip_prefix(DIR.trim_start_matches('/'))
        .map(str::to_owned)
        .unwrap_or(path.clone());
    let line = match world.source(id) {
        Ok(src) => src.lines().byte_to_line(range.start).map(|l| l + 1),
        Err(_) => world.file(id).ok().map(|b| {
            b.as_slice()[..range.start.min(b.len())]
                .iter()
                .filter(|c| **c == b'\n')
                .count()
                + 1
        }),
    }?;
    Some(format!("{name}:{line}"))
}

/// The system's fonts, scanned once per process.
///
/// A scan is a few hundred milliseconds and its answer does not change during
/// a session that matters; the project's and the shipped fonts are scanned per
/// build, because those are the ones a publisher changes.
fn system_fonts() -> &'static [(PathBuf, u32, FontInfo)] {
    static FONTS: OnceLock<Vec<(PathBuf, u32, FontInfo)>> = OnceLock::new();
    FONTS.get_or_init(|| {
        fonts::system()
            .map(|(p, info)| (p.path, p.index, info))
            .collect()
    })
}

struct Loader {
    main: FileId,
    root: FsRoot,
    template: Option<PathBuf>,
}

impl FileLoader for Loader {
    fn load(&self, id: FileId) -> FileResult<Bytes> {
        let vpath = format!("/{}", id.vpath().get_without_slash());
        if id.root() == &VirtualRoot::Project {
            if let Some(name) = vpath.strip_prefix(DIR) {
                if let (true, Some(path)) = (id == self.main, &self.template) {
                    return std::fs::read(path)
                        .map(Bytes::new)
                        .map_err(|e| FileError::from_io(e, path));
                }
                if let Ok(main) = std::env::var(TEMPLATE_ENV) {
                    let dir = Path::new(&main).parent().unwrap_or(Path::new("."));
                    let path = if id == self.main {
                        PathBuf::from(&main)
                    } else {
                        dir.join(name)
                    };
                    return std::fs::read(&path)
                        .map(Bytes::new)
                        .map_err(|e| FileError::from_io(e, &path));
                }
                return TEMPLATE
                    .iter()
                    .find(|(n, _)| *n == name)
                    .map(|(_, text)| Bytes::new(text.as_bytes().to_vec()))
                    .ok_or_else(|| FileError::NotFound(PathBuf::from(name)));
            }
        }
        if id.root() != &VirtualRoot::Project {
            // No packages: the template imports nothing, and a document that
            // could reach the network could not be reproduced (DET-001).
            return Err(FileError::AccessDenied);
        }
        self.root.load(id.vpath())
    }
}

struct BcWorld {
    library: LazyHash<Library>,
    fonts: FontStore,
    files: FileStore<Loader>,
    main: FileId,
}

impl World for BcWorld {
    fn library(&self) -> &LazyHash<Library> {
        &self.library
    }
    fn book(&self) -> &LazyHash<FontBook> {
        self.fonts.book()
    }
    fn main(&self) -> FileId {
        self.main
    }
    fn source(&self, id: FileId) -> FileResult<Source> {
        self.files.source(id)
    }
    fn file(&self, id: FileId) -> FileResult<Bytes> {
        self.files.file(id)
    }
    fn font(&self, index: usize) -> Option<Font> {
        self.fonts.font(index)
    }
    fn today(&self, _offset: Option<Duration>) -> Option<Datetime> {
        // No clock: two builds of the same input are the same bytes (DET-001).
        None
    }
}

/// The settings as the JSON object the template reads.
///
/// From the same ordered list the SILE class takes as `-O`, quotes stripped,
/// so the two backends cannot read different settings from one build.
pub fn settings_json(options: &[(String, String)]) -> String {
    let mut map = serde_json::Map::new();
    for (k, v) in options {
        let v = v
            .strip_prefix('"')
            .and_then(|s| s.strip_suffix('"'))
            .unwrap_or(v);
        map.insert(k.clone(), serde_json::Value::String(v.to_owned()));
    }
    serde_json::to_string_pretty(&serde_json::Value::Object(map)).expect("strings serialize")
}

// The faces in `tests/fonts/`, compiled in by `build.rs`.
include!(concat!(env!("OUT_DIR"), "/fonts.rs"));

/// The fonts shipped with this installation: `BIBLECOMPOSE_FONTS` first, if
/// set, then the faces compiled into the binary, unpacked once into the
/// user's cache folder.
///
/// A folder rather than fonts loaded from memory, because the font
/// pre-flight (ARCHITECTURE §7.1) reads faces from directories, and it has to
/// check the face the build will use.
pub fn shipped_font_dirs() -> Vec<Utf8PathBuf> {
    let mut out = Vec::new();
    if let Ok(p) = std::env::var("BIBLECOMPOSE_FONTS") {
        out.push(Utf8PathBuf::from(p));
    }
    if let Some(dir) = unpacked_fonts() {
        out.push(dir);
    }
    out
}

/// Where the embedded faces are unpacked, unpacking them if they are not
/// there yet. Named after the release and the bytes' total length, so a
/// release with different faces unpacks beside the old ones rather than
/// trusting them.
fn unpacked_fonts() -> Option<Utf8PathBuf> {
    static DIR: OnceLock<Option<Utf8PathBuf>> = OnceLock::new();
    DIR.get_or_init(|| {
        let total: usize = SHIPPED_FONTS.iter().map(|(_, b)| b.len()).sum();
        let dir = cache_root()?.join(format!("fonts-{}-{total}", env!("CARGO_PKG_VERSION")));
        let complete = SHIPPED_FONTS.iter().all(|(name, bytes)| {
            std::fs::metadata(dir.join(name).as_std_path())
                .is_ok_and(|m| m.len() == bytes.len() as u64)
        });
        if !complete {
            // Into a temporary folder beside it, then renamed: two processes
            // starting at once never see half a set.
            let tmp = dir.with_file_name(format!("{}.{}", dir.file_name()?, std::process::id()));
            std::fs::create_dir_all(tmp.as_std_path()).ok()?;
            for (name, bytes) in SHIPPED_FONTS {
                std::fs::write(tmp.join(name).as_std_path(), bytes).ok()?;
            }
            let _ = std::fs::remove_dir_all(dir.as_std_path());
            if std::fs::rename(tmp.as_std_path(), dir.as_std_path()).is_err() {
                let _ = std::fs::remove_dir_all(tmp.as_std_path());
            }
        }
        dir.as_std_path().is_dir().then_some(dir)
    })
    .clone()
}

/// The per-user cache folder for this application.
fn cache_root() -> Option<Utf8PathBuf> {
    let base = if cfg!(windows) {
        std::env::var("LOCALAPPDATA").ok().map(PathBuf::from)
    } else if cfg!(target_os = "macos") {
        std::env::var("HOME")
            .ok()
            .map(|h| Path::new(&h).join("Library/Caches"))
    } else {
        std::env::var("XDG_CACHE_HOME")
            .ok()
            .map(PathBuf::from)
            .or_else(|| {
                std::env::var("HOME")
                    .ok()
                    .map(|h| Path::new(&h).join(".cache"))
            })
    }
    .unwrap_or_else(std::env::temp_dir);
    Utf8PathBuf::from_path_buf(base.join("biblecompose")).ok()
}
