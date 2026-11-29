//! G0 spike: Typst as a library.
//!
//!   bc-typst-embed <root> <document.xml> <options.json> <out.pdf> [font-dir...]
//!
//! The template is compiled into the binary; the XML and options are read
//! from `root` as data, which is the whole of the injection story (ADR-002).

use std::path::{Path, PathBuf};
use std::time::Instant;

use typst::diag::FileResult;
use typst::foundations::{Bytes, Datetime, Dict, Duration, IntoValue};
use typst_layout::PagedDocument;
use typst::syntax::{FileId, RootedPath, Source, VirtualPath, VirtualRoot};
use typst::text::{Font, FontBook};
use typst::utils::LazyHash;
use typst::{Library, LibraryExt, World};
use typst_kit::files::{FileLoader, FileStore, FsRoot};
use typst_kit::fonts::{self, FontStore};

const TEMPLATE: &str = include_str!("../../biblecompose.typ");

struct Loader {
    main: FileId,
    root: FsRoot,
}

impl FileLoader for Loader {
    fn load(&self, id: FileId) -> FileResult<Bytes> {
        if id == self.main {
            return Ok(Bytes::new(TEMPLATE.as_bytes().to_vec()));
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
        None // deterministic output: no clock
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 5 {
        eprintln!("usage: bc-typst-embed <root> <document.xml> <options.json> <out.pdf> [font-dir...]");
        std::process::exit(2);
    }
    let root = PathBuf::from(&args[1]).canonicalize().expect("root");
    let rel = |p: &str| -> String {
        let abs = PathBuf::from(p).canonicalize().expect("input path");
        let r = abs.strip_prefix(&root).expect("input under root");
        format!("/{}", r.to_string_lossy().replace('\\', "/"))
    };
    let inputs: Dict = [
        ("doc", rel(&args[2])),
        ("opts", rel(&args[3])),
    ]
    .into_iter()
    .map(|(k, v)| (k.into(), v.as_str().into_value()))
    .collect();

    let t0 = Instant::now();
    let mut store = FontStore::new();
    for dir in &args[5..] {
        store.extend(fonts::scan(Path::new(dir)));
    }
    store.extend(fonts::system());
    let t_fonts = t0.elapsed();

    let main = RootedPath::new(VirtualRoot::Project, VirtualPath::new("/__biblecompose__.typ").unwrap()).intern();
    let world = BcWorld {
        library: LazyHash::new(Library::builder().with_inputs(inputs).build()),
        fonts: store,
        files: FileStore::new(Loader { main, root: FsRoot::new(root.clone()) }),
        main,
    };

    let t1 = Instant::now();
    let result = typst::compile::<PagedDocument>(&world);
    for w in &result.warnings {
        eprintln!("warning: {}", w.message);
    }
    let doc = match result.output {
        Ok(doc) => doc,
        Err(errors) => {
            for e in errors.iter() {
                eprintln!("error: {}", e.message);
            }
            std::process::exit(1);
        }
    };
    let t_compile = t1.elapsed();
    let t2 = Instant::now();
    let pdf = typst_pdf::pdf(&doc, &typst_pdf::PdfOptions::default()).expect("pdf export");
    std::fs::write(&args[4], &pdf).expect("write pdf");
    eprintln!(
        "pages={} fonts={:?} compile={:?} pdf={:?} bytes={}",
        doc.pages().len(),
        t_fonts,
        t_compile,
        t2.elapsed(),
        pdf.len()
    );
}
