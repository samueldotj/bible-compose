//! Opening a book's USFM in easy-usfm.
//!
//! The two applications already share the engine that reads USFM
//! ([ADR-001](../../../docs/adr/001-usfm-core.md)), so a diagnostic means the
//! same thing in both. What was missing is the short way between them: a
//! publisher who sees a warning against Genesis in the book list had to find
//! the file themselves and open it in whatever was to hand.
//!
//! # In the main window
//!
//! The editor is part of this application's own window
//! ([ADR-010](../../../docs/adr/010-editor-in-the-main-window.md)): a book
//! opens in the centre pane, where the book list was. Two halves, both from
//! easy-usfm at the revision `Cargo.toml` pins:
//!
//! - **The native half** is `tauri-plugin-easy-usfm`, registered here. Opening a
//!   book *attaches* it to the main window ([`open`]), which is what every
//!   command the editor sends from that window then acts on.
//! - **The interface** is easy-usfm's embeddable build, staged into `editor/`
//!   by `scripts/stage-editor.mjs` and mounted by `EditorPane.svelte` in a
//!   shadow root, so neither style sheet can touch the other.
//!
//! Before this the editor was a window of its own (ADR-007), and before that a
//! separate program carried inside this one. Neither is left.
//!
//! # What the editor may do
//!
//! The plugin is registered book-only: attached to Genesis, the editor opens
//! Genesis, offers no New, Open or Open Recent, and the shell refuses any other
//! path whatever the page asks for. Its recovery snapshots are kept in
//! `editor-recovery/`, apart from those of easy-usfm's own window. It never
//! checks for updates of its own (ADR-008).

use biblecompose_diagnostics::{code, Diagnostic};
use camino::Utf8Path;
use tauri::{AppHandle, Runtime};

/// The module the editor's interface is mounted from, inside this
/// application's own assets. `EditorPane.svelte` imports it.
pub const EDITOR_MODULE: &str = "editor/easy-usfm.js";

/// The window the editor is part of.
pub const WINDOW: &str = "main";

/// Where, in the application data directory, the editor keeps what it needs
/// to give back unsaved work after a crash. Its own folder, so it is never
/// confused with easy-usfm's.
pub const RECOVERY_FOLDER: &str = "editor-recovery";

/// The plugin, configured for this application.
pub fn plugin<R: Runtime>() -> tauri::plugin::TauriPlugin<R> {
    tauri_plugin_easy_usfm::Builder::new()
        .book_only()
        .recovery_folder(RECOVERY_FOLDER)
        .build()
}

/// Give the editor this book to open, in the main window.
///
/// The interface asks the plugin which book it is on once it is mounted, so
/// this is the whole of opening one: after it, the editor's commands from the
/// main window act on this file and no other.
pub fn open<R: Runtime>(app: &AppHandle<R>, file: &Utf8Path) -> Result<(), Diagnostic> {
    exists(file)?;

    // Without a stage the pane would import a module that is not there, and
    // say only that a script failed to load.
    if !staged(app) {
        return Err(Diagnostic::error(
            code::NOT_FOUND,
            "this build does not carry the USFM editor",
        )
        .help("stage it first: node scripts/stage-editor.mjs <easy-usfm checkout>"));
    }

    tauri_plugin_easy_usfm::attach(app, WINDOW, file.as_std_path());
    Ok(())
}

/// The editor has closed: the main window edits nothing until the next book.
pub fn close<R: Runtime>(app: &AppHandle<R>) {
    tauri_plugin_easy_usfm::detach(app, WINDOW);
}

/// Whether the editor's page is there to open.
///
/// A built application looks in its own assets. A development window has
/// none — Vite serves `public/` as it stands — so it looks there, in the
/// checkout this binary was built from.
fn staged<R: Runtime>(app: &AppHandle<R>) -> bool {
    if tauri::is_dev() {
        Utf8Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../public")
            .join(EDITOR_MODULE)
            .is_file()
    } else {
        app.asset_resolver()
            .get(EDITOR_MODULE.to_string())
            .is_some()
    }
}

/// Remove the editor 0.3.0 to 0.4.3 unpacked, if it is still there.
///
/// Those releases carried easy-usfm as an executable and unpacked it into
/// `editor/` in the cache, one folder per version — about 9 MB each, and
/// nothing reads them now. Only that folder: the typesetter beside it is
/// still this application's. Best-effort and silent, like any cache.
pub fn forget_unpacked_editor() {
    if let Some(cache) = cache_root() {
        forget_unpacked_editor_in(&cache);
    }
}

fn forget_unpacked_editor_in(cache: &Utf8Path) {
    let old = cache.join("editor");
    if old.is_dir() {
        let _ = std::fs::remove_dir_all(old.as_std_path());
    }
}

/// `biblecompose` in the platform's cache directory: where the releases that
/// unpacked an editor put it.
fn cache_root() -> Option<camino::Utf8PathBuf> {
    let root = if cfg!(windows) {
        std::env::var_os("LOCALAPPDATA").map(std::path::PathBuf::from)
    } else if cfg!(target_os = "macos") {
        std::env::var_os("HOME").map(|h| std::path::PathBuf::from(h).join("Library/Caches"))
    } else {
        std::env::var_os("XDG_CACHE_HOME")
            .map(std::path::PathBuf::from)
            .or_else(|| {
                std::env::var_os("HOME").map(|h| std::path::PathBuf::from(h).join(".cache"))
            })
    }?;
    camino::Utf8PathBuf::from_path_buf(root)
        .ok()
        .map(|r| r.join("biblecompose"))
}

/// A book that is not there is said so before anything is opened.
fn exists(file: &Utf8Path) -> Result<(), Diagnostic> {
    if file.is_file() {
        return Ok(());
    }
    Err(
        Diagnostic::error(code::NOT_FOUND, format!("{file} is not a file that exists"))
            .help("the book may have been moved or renamed since the project was opened"),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The module the editor is mounted from is the one the stage script
    /// writes and the pane imports.
    #[test]
    fn the_editor_module_is_where_the_stage_puts_it() {
        let script = include_str!("../../../scripts/stage-editor.mjs");
        assert!(
            script.contains(r#"join("public", "editor")"#),
            "stage-editor.mjs should stage into public/editor"
        );
        assert!(
            script.contains("easy-usfm.js"),
            "stage-editor.mjs should check for the module"
        );
        let pane = include_str!("../../../src/lib/editor.svelte.ts");
        assert!(
            pane.contains(&format!("/{EDITOR_MODULE}")),
            "lib/editor.svelte.ts should import /{EDITOR_MODULE}"
        );
    }

    /// Its recovery is its own, never easy-usfm's `recovery/`.
    #[test]
    fn the_editors_recovery_is_kept_apart() {
        assert_ne!(RECOVERY_FOLDER, "recovery");
    }

    /// **The declared commands are the handled ones.** `build.rs` declares
    /// this application's commands so an editor window can be refused them,
    /// and a command handled but not declared would be refused to `main` as
    /// well — at run time, as a click that does nothing.
    #[test]
    fn the_declared_commands_are_the_handled_ones() {
        let build = include_str!("../build.rs");
        let lib = include_str!("lib.rs");
        let handled = lib
            .split("tauri::generate_handler![")
            .nth(1)
            .and_then(|rest| rest.split(']').next())
            .expect("lib.rs has a handler list");
        let mut handled: Vec<&str> = handled
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        let declared = build
            .split("const COMMANDS: &[&str] = &[")
            .nth(1)
            .and_then(|rest| rest.split("];").next())
            .expect("build.rs has a command list");
        let mut declared: Vec<&str> = declared
            .split(',')
            .map(|s| s.trim().trim_matches('"'))
            .filter(|s| !s.is_empty())
            .collect();
        handled.sort_unstable();
        declared.sort_unstable();
        assert_eq!(handled, declared);

        let main = include_str!("../capabilities/default.json");
        for command in &declared {
            let grant = format!("\"allow-{}\"", command.replace('_', "-"));
            assert!(main.contains(&grant), "main is not granted {command}");
        }
    }

    /// **The editor does no update check of its own here** (ADR-008).
    ///
    /// easy-usfm's own application turns the plugin's `updater` feature on and
    /// asks its user on first run; inside BibleCompose the editor is updated
    /// with this application, by the one check a person clicks for, and must
    /// not ask a second question or make a second request. Two locks, both
    /// asserted: the feature is off in the graph this crate is actually built
    /// with — so a dependency that turned it on through feature unification
    /// fails here, not in a publisher's window — and the editor window is
    /// denied the command even so.
    #[test]
    fn the_editor_brings_no_update_check_of_its_own() {
        assert!(
            !tauri_plugin_easy_usfm::updates::updates_possible(),
            "tauri-plugin-easy-usfm was built with its `updater` feature on — \
             something in this workspace enabled it, and the editor would offer \
             BibleCompose's users a second update check"
        );
        let main = include_str!("../capabilities/default.json");
        assert!(
            main.contains("\"easy-usfm:deny-check-for-update\""),
            "the window the editor is in should be denied easy-usfm's update check"
        );
    }

    /// **The old editor goes and the typesetter stays.** They share the cache
    /// folder, and removing the wrong one costs a publisher an unpack.
    #[test]
    fn only_the_old_editor_is_removed_from_the_cache() {
        let dir = tempfile::tempdir().expect("temp dir");
        let cache = camino::Utf8PathBuf::from_path_buf(dir.path().to_path_buf()).expect("UTF-8");
        let old = cache.join("editor").join("0.4.3-9322496");
        std::fs::create_dir_all(old.as_std_path()).expect("old editor");
        std::fs::write(old.join("easy-usfm-tauri.exe").as_std_path(), b"x").expect("write");
        let sile = cache.join("sile").join("abc");
        std::fs::create_dir_all(sile.as_std_path()).expect("typesetter");

        forget_unpacked_editor_in(&cache);
        assert!(
            !cache.join("editor").exists(),
            "the old editor should be gone"
        );
        assert!(sile.is_dir(), "the typesetter must be left alone");

        // And a cache with no old editor is nothing to do.
        forget_unpacked_editor_in(&cache);
    }

    /// A book that is not there is said so before anything is opened.
    #[test]
    fn a_file_that_is_not_there_is_refused_without_opening_anything() {
        let err = exists(Utf8Path::new("/definitely/not/here/01_GEN.usfm"))
            .expect_err("a missing file is an error");
        assert_eq!(err.code, code::NOT_FOUND);
        assert!(err.message.contains("01_GEN.usfm"), "{}", err.message);
    }
}
