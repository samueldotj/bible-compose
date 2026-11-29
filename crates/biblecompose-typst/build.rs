//! Compile the shipped fonts into the binary (ADR-009).
//!
//! The faces in `tests/fonts/` are what a publisher gets with the application:
//! the built-in `typography.font_family` names one of them, and every preset
//! names another. Under SILE they travelled inside its runtime bundle; there is
//! no bundle now, so they are embedded here and unpacked once at run time
//! (`shipped_font_dirs`), into a folder the font pre-flight can read as well.
//!
//! One directory, so the face the tests resolve against is the face a
//! publisher gets.

use std::fmt::Write as _;
use std::path::Path;

fn main() {
    let manifest = std::env::var("CARGO_MANIFEST_DIR").expect("cargo sets this");
    let dir = Path::new(&manifest).join("../../tests/fonts");
    println!("cargo:rerun-if-changed={}", dir.display());

    let mut files: Vec<_> = std::fs::read_dir(&dir)
        .expect("tests/fonts exists")
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| {
            matches!(
                p.extension()
                    .and_then(|e| e.to_str())
                    .map(str::to_lowercase)
                    .as_deref(),
                Some("ttf" | "otf" | "txt")
            )
        })
        .collect();
    // Sorted, so the embedded list — and the folder it unpacks to — is the
    // same on every machine (DET-001).
    files.sort();

    let mut out = String::from("pub const SHIPPED_FONTS: &[(&str, &[u8])] = &[\n");
    for f in &files {
        let name = f.file_name().and_then(|n| n.to_str()).expect("UTF-8 name");
        let abs = f.canonicalize().expect("readable font");
        let _ = writeln!(
            out,
            "    ({name:?}, include_bytes!({:?})),",
            abs.display().to_string()
        );
    }
    out.push_str("];\n");
    let dest = Path::new(&std::env::var("OUT_DIR").expect("cargo sets this")).join("fonts.rs");
    std::fs::write(dest, out).expect("write fonts.rs");
}
