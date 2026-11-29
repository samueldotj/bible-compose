# ADR-010 — The editor is part of the main window

**Status:** **Accepted**
**Supersedes:** the editor window of [ADR-007](007-editor-in-process.md) (one `editor-…` window per book). ADR-007's plugin, revision pin and book-only rule all stand.
**Relates to:** [ADR-001](001-usfm-core.md), [ADR-003](003-gui.md), [ADR-008](008-click-to-update.md)

## Context

ADR-007 moved easy-usfm into this application's process. A book opened in a window of its own, titled "Genesis — Easy USFM", with its own menu bar and taskbar button. One process, but it still looked and behaved like a second application: a publisher switched windows to edit, and a book could be left open behind the window they were working in.

The aim is that editing a book is something BibleCompose does, in the window the publisher is already in.

## Decision

**A book opens in the centre pane of the main window, in place of the book list.** A bar names the book, says when there is unsaved work, and has Close, which goes back to the list. The inspector stays beside it.

- **The interface.** easy-usfm's interface is mounted as part of this page, not loaded as one. easy-usfm builds an embeddable module (`npm run build:embed` gives `easy-usfm.js`, with its worker and WebAssembly beside it). `scripts/stage-editor.mjs` stages it into `public/editor/`, and `EditorPane.svelte` imports it and calls `mountEditor`.
- **In a shadow root.** easy-usfm's style sheet is written for a page of its own (`:root`, `html`, `body`, a universal reset, a theme on `<html>`). Mounted in a shadow root, with those selectors rewritten to `:host`, neither application's styles can reach the other's.
- **Embedded mode in easy-usfm.**
  - Its in-page menu bar stands in for the native one, and its keyboard shortcuts apply only while focus is in the editor.
  - It sets its theme and zoom on its own element, and reports its title and unsaved state to the host.
  - It offers no Print, which would print the whole BibleCompose window.
- **The native half.** The plugin gains `attach`: opening a book attaches it to `main`, and every editor command from that window then acts on that book. The plugin is still book-only, so the editor refuses to open any other path. Closing detaches it.
- **One book at a time.** The editor's state is one copy per page. Opening another book closes the current one first, which asks about unsaved work, and a "keep it" leaves everything as it was.
- **Kept while you look elsewhere.** Going to another section hides the pane instead of removing it, so nothing typed is lost by checking the page settings.
- **Closing.** Closing a project, opening another, or closing the window asks the editor first. A "keep it" keeps the project open and the window up.
- **Shortcuts.** BibleCompose's Ctrl K and zoom keys stand down while focus is in the editor, where easy-usfm has its own.

## Consequences

- **One window.** The `editor-…` windows and `capabilities/editor.json` are gone.
- **The main window's permissions widen.** It now holds what the editor needs:
  - easy-usfm's shell commands, which still act only on the attached book;
  - the save, ask, confirm and message dialogs;
  - the link opener;
  - destroying the window, which is what closing it becomes once the frontend listens for the close.

  easy-usfm's update check is still denied, and also compiled out (ADR-008).
- **No native menu for the editor.** Its commands are in its own menu bar inside the pane. On macOS this removes the menu swapping ADR-007 needed.
- **Both sides keep their own Svelte.** The module carries its own runtime, mounted on an element it is given, so BibleCompose's frontend takes no dependency on easy-usfm's.
- **easy-usfm's own window is unchanged.** The embeddable build is a second entry point to the same interface.
