/**
 * The book open in the editor, in this window (ADR-010).
 *
 * easy-usfm is part of the main window: a book opens in the centre pane, in
 * place of the book list, and stays there while the publisher looks at other
 * sections — the pane is hidden, not torn down, so nothing typed is lost by
 * going to look at the page settings. Its interface is easy-usfm's embeddable
 * build, imported from this application's own assets (`/editor/easy-usfm.js`,
 * staged by `scripts/stage-editor.mjs`); its native half is the plugin the
 * shell registers, which the book is attached to before the interface asks.
 *
 * One book at a time, because the editor's own state is one per page. Opening
 * another closes this one first, and closing asks about unsaved work — a
 * "no" leaves everything as it was.
 *
 * Kept apart from `session` because what the editor holds is not the
 * project's: the session reads the project, and this is the one thing in the
 * window that writes Scripture.
 */

import { backend } from "./services/backend";

/** Where the editor's module is served, inside this application's assets. */
export const EDITOR_MODULE = "/editor/easy-usfm.js";

/** One of the editor's commands, as its menu would show it. */
export interface EditorCommand {
  id: string;
  /** File, Edit, Insert, Go to, View or Help. */
  category: string;
  label: string;
  /** As the palette writes it: `Ctrl Shift S`. */
  keys?: string;
}

/** What `mountEditor` returns (easy-usfm `src/embed.ts`). */
interface EditorHandle {
  close(): Promise<boolean>;
  commands(): EditorCommand[];
  run(id: string): Promise<void>;
}

/** The module's surface, as much of it as this uses. */
interface EditorModule {
  mountEditor(
    host: HTMLElement,
    options: {
      onstate?: (state: { title: string; dirty: boolean }) => void;
      hostMenu?: boolean;
    },
  ): Promise<EditorHandle>;
}

class BookEditor {
  /** The book being edited, or `null` when the book list is showing. */
  path = $state<string | null>(null);
  /** The editor's title for it: the file name, and a mark while unsaved. */
  title = $state("");
  /** Whether there is work in the editor that has not been saved. */
  dirty = $state(false);
  /** Why the editor could not be shown, if it could not. */
  failure = $state<string | null>(null);
  /** What the editor offers, for the menu bar (`appMenu.svelte.ts`). */
  commands = $state<readonly EditorCommand[]>([]);

  #handle: EditorHandle | null = null;
  #mounting: Promise<void> | null = null;

  /**
   * Open a book, closing the one before it first.
   *
   * `false` when the book already open has unsaved work the publisher chose
   * to keep: nothing has changed. Throws what the shell refused, for the
   * caller to show.
   */
  async open(path: string): Promise<boolean> {
    if (this.path === path) return true;
    if (!(await this.close())) return false;
    await backend().openInEditor(path);
    this.title = path.split(/[\\/]/).pop() ?? path;
    this.dirty = false;
    this.failure = null;
    this.path = path;
    return true;
  }

  /**
   * Mount the interface on `host`. Called by `EditorPane` once its element
   * exists, which is after `open` has attached the book.
   */
  mount(host: HTMLElement): Promise<void> {
    this.#mounting = (async () => {
      try {
        // A whole URL rather than the path. In development Vite adds
        // `?import` to a dynamic import that starts with `/`, and then refuses
        // to serve a file from `public/` with that query ("Failed to fetch
        // dynamically imported module"); it leaves a URL with an origin alone.
        // The built application is served from its own origin, so this is the
        // same file either way.
        const url = new URL(EDITOR_MODULE, window.location.href).href;
        const module = (await import(/* @vite-ignore */ url)) as EditorModule;
        this.#handle = await module.mountEditor(host, {
          onstate: (state) => {
            this.title = state.title;
            this.dirty = state.dirty;
          },
          // The window's menu bar carries the editor's commands, so its own
          // in-page menu and shortcuts stand down.
          hostMenu: true,
        });
        this.commands = this.#handle.commands();
      } catch (e: unknown) {
        this.failure = e instanceof Error ? e.message : String(e);
      }
    })();
    return this.#mounting;
  }

  /** Run one of the editor's commands, from the menu bar. */
  async run(id: string): Promise<void> {
    await this.#mounting;
    await this.#handle?.run(id);
  }

  /**
   * Close the editor, asking first if there is unsaved work.
   *
   * `false` means the publisher chose to keep working, and the editor is still
   * open. `true` when nothing was open.
   */
  async close(): Promise<boolean> {
    if (this.path === null) return true;
    // A close asked for while the interface is still loading waits for it:
    // closing half a mount would leave the other half behind.
    await this.#mounting;
    if (this.#handle) {
      if (!(await this.#handle.close())) return false;
      this.#handle = null;
    }
    try {
      await backend().closeEditor();
    } catch {
      /* The window can let go of a book the shell failed to forget. */
    }
    this.path = null;
    this.title = "";
    this.dirty = false;
    this.failure = null;
    this.commands = [];
    this.#mounting = null;
    return true;
  }
}

export const bookEditor = new BookEditor();

/** The attribute `EditorPane` puts on the element easy-usfm is mounted on. */
export const EDITOR_HOST_ATTRIBUTE = "data-editor-host";

/**
 * Whether a key or a wheel happened inside the editor.
 *
 * The window's own shortcuts stand down for it: Ctrl K is easy-usfm's palette
 * there and Ctrl + is its zoom, and doing both would do neither well. The
 * composed path, because an event from inside the editor's shadow root reaches
 * the window retargeted to its host.
 */
export function fromEditor(event: Event): boolean {
  return event
    .composedPath()
    .some((node) => node instanceof Element && node.hasAttribute(EDITOR_HOST_ATTRIBUTE));
}
