/**
 * The only place in the frontend that knows Tauri exists.
 *
 * ADR-003 requires that no component import a Tauri API. Everything
 * privileged — the filesystem, dialogs, process control, the build — arrives
 * through an interface declared here, so a component can be rendered in a test
 * against a plain object and the frontend stays portable if the shell is ever
 * revisited (which ADR-003 now says is possible).
 *
 * `scripts/lint-frontend.mjs` fails the build if anything outside this
 * directory reaches for `@tauri-apps`.
 */

import { convertFileSrc, invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { open } from "@tauri-apps/plugin-dialog";

/** Mirrors `biblecompose_app::BuildState`. */
export type BuildState =
  | "idle"
  | "loading"
  | "loaded"
  | "validating"
  | "blocked"
  | "emitting"
  | "typesetting"
  | "publishing"
  | "succeeded"
  | "failed"
  | "cancelled";

export type Severity = "error" | "warning" | "info";

export interface SourceLocation {
  readonly path: string;
  readonly line?: number;
  readonly column?: number;
}

/** Mirrors `biblecompose_diagnostics::Diagnostic`. */
export interface Diagnostic {
  readonly code: string;
  readonly severity: Severity;
  readonly message: string;
  readonly location?: SourceLocation;
  readonly help?: string;
  readonly detail?: string;
}

/**
 * Which part of the canon a book belongs to, from the canon table.
 *
 * Sent with each book rather than derived here: sixty-six codes divided into
 * testaments is exactly the sort of list that drifts when it is written twice.
 */
/**
 * Which group of the book list a book sits in. `front` is not a testament:
 * it is the front matter, USFM's `FRT`, listed above the testaments.
 */
export type Testament = "front" | "old" | "new" | "deuterocanon";

export interface BookSummary {
  readonly code: string;
  readonly name: string;
  readonly path: string;
  readonly chapters: number;
  readonly errors: number;
  readonly warnings: number;
  /**
   * Whether the book is in the publication (BOOK-003).
   *
   * A book that is out is still listed — it is on disk and it has a place in
   * the order — but it is never parsed, so it has no chapters and no
   * diagnostics.
   */
  readonly included: boolean;
  readonly testament: Testament;
  /**
   * The pages of the front matter, by title — `Title Page`, `Copyright`.
   * Empty for a book of Scripture, which has chapters instead.
   */
  readonly sections: readonly string[];
  /**
   * The built-in front matter: the folder has no `FRT` of its own, so this
   * is the application's text, not a file. `path` is where the file would
   * go; the window offers to write it there.
   */
  readonly builtin: boolean;
}

/** Which control a setting needs, decided by the schema and not by the form. */
export type SettingKind =
  | "text"
  /** A font family, which the window offers as a list rather than a spelling. */
  | "font"
  /** A BCP-47 language tag, likewise. */
  | "language"
  /** One of a closed set of spellings, which `Setting.choices` lists. */
  | "choice"
  | "length"
  | "page_size"
  /** `#rrggbb`. */
  | "color"
  | "integer"
  | "boolean"
  | "path"
  | "list";

export interface Setting {
  readonly key: string;
  readonly kind: SettingKind;
  readonly value: string;
  /**
   * For `choice`, every spelling the resolver accepts, in the order to offer
   * them.
   *
   * From the schema rather than written here, so a dropdown cannot offer a
   * value the settings file would reject, nor miss one it would accept.
   */
  readonly choices?: readonly string[];
  /** The project file set it, so it can be reset (CFG-007). */
  readonly overridden: boolean;
  readonly location?: SourceLocation;
}

/** The cover that `makeCover` wrote. */
export interface CoverResult {
  readonly path: string;
  readonly binding: string;
  /** The whole sheet, and the spine, in inches. */
  readonly width_in: number;
  readonly height_in: number;
  readonly spine_in: number;
  readonly pages: number;
  /** Where the page count came from, which says whether the spine can be trusted. */
  readonly pages_from: "setting" | "book" | "estimate" | "not_needed";
  readonly diagnostics: readonly Diagnostic[];
}

/** The cover as the Cover section draws it, before it is made. */
export interface CoverPreview {
  /** The whole sheet as SVG, drawn by the code that draws the PDF. Absent when nothing can be drawn. */
  readonly svg?: string;
  readonly binding: string;
  readonly width_in: number;
  readonly height_in: number;
  readonly spine_in: number;
  readonly pages: number;
  readonly pages_from: CoverResult["pages_from"];
  readonly diagnostics: readonly Diagnostic[];
}

/** Where a build would find a font, which decides whether it travels with the book. */
export type FontSource = "project" | "backend" | "system";

/** One font the picker offers (GUI-003). */
export interface FontChoice {
  readonly family: string;
  readonly source: FontSource;
  /**
   * How many of the open Scripture's distinct characters it cannot draw.
   * Absent when no project is open to check against — not the same as zero.
   */
  readonly missing?: number;
}

/** Which face a build could select, once a family is in the project. */
export type FontFace = "regular" | "bold" | "italic" | "bold-italic";

/**
 * One openly licensed family BibleCompose can fetch for this project
 * (FONT-006).
 *
 * The answer to the question {@link FontChoice} leaves open. The picker can
 * only list what the machine has, so a translator whose machine has no face
 * for their script gets a list in which nothing covers the book — true, and a
 * dead end. These are the families that do cover it.
 */
export interface FontSuggestion {
  readonly family: string;
  /** One sentence on why it is worth choosing. */
  readonly note: string;
  /** The script it is offered for, by name. */
  readonly script: string;
  /**
   * The faces a build could select once it is packaged.
   *
   * Short of four is normal and worth showing: a project font is passed to
   * the typesetter as a *file*, and a file is one face, so a family that
   * ships only a regular will set a style asking for bold in the regular
   * (FONT-005). Saying so before the download beats saying so after.
   */
  readonly faces: readonly FontFace[];
  /** What fetching the whole family costs, licence included. */
  readonly bytes: number;
  /** Whether `assets/fonts/` already holds every file of it. */
  readonly packaged: boolean;
}

/** What a font that was just fetched and written amounts to (FONT-006). */
export interface PackagedFont {
  readonly family: string;
  readonly files: readonly string[];
  readonly licence: string;
  readonly faces: readonly FontFace[];
  /**
   * How many of the open Scripture's characters it still cannot draw. Zero is
   * the answer a publisher is hoping for and absent means there was nothing to
   * check it against.
   */
  readonly missing?: number;
}

/**
 * The page as numbers, in points, for the diagram beside the page settings.
 *
 * Points and not the written units: `biblecompose-config` already parses
 * `0.55in`, `39.6pt` and `13.97mm` into one number, and a second unit parser
 * here would be a second answer to what a margin is.
 */
export interface Geometry {
  readonly pageWidth: number;
  readonly pageHeight: number;
  readonly marginTop: number;
  readonly marginBottom: number;
  readonly marginInner: number;
  readonly marginOuter: number;
  readonly columnGap: number;
  readonly headerGap: number;
  readonly footerGap: number;
  readonly columns: number;
}

/** One of the editions a project can be started from (P6.2). */
export interface Preset {
  readonly id: string;
  readonly title: string;
  readonly description: string;
}

/** A field a head or foot template can name, with its documentation. */
export interface HeadField {
  /** The canonical spelling, without braces: `FirstChapter`. */
  readonly name: string;
  readonly label: string;
  readonly description: string;
  /** What it might read on a page of 1 John. */
  readonly example: string;
}

/** A folder about to become a project (PRJ-001). */
export interface FolderCheck {
  /** It already has a `biblecompose.toml`. */
  readonly isProject: boolean;
  /** How many files in it are not USFM. */
  readonly otherFiles: number;
}

/** A project the window has opened before (GUI-001). */
/** One entry in a menu of the menu bar (`app_menu.rs`). */
export type MenuEntry =
  | { kind: "item"; id: string; label: string; accelerator?: string; enabled?: boolean }
  | { kind: "separator" }
  | { kind: "predefined"; name: string }
  | { kind: "submenu"; label: string; items: MenuEntry[] };

/** A menu on the menu bar. */
export interface TopMenu {
  label: string;
  items: MenuEntry[];
}

export interface Recent {
  readonly root: string;
  /** The publication's name if its settings give one, else the folder's. */
  readonly name: string;
  /** The folder is gone. The row stays, so it can be forgotten deliberately. */
  readonly missing: boolean;
}

export type StyleOrigin = "builtin" | "file" | "inherited";

export interface StyleProperty {
  readonly name: string;
  readonly value: string;
  readonly origin: StyleOrigin;
  /** The selector it was inherited from, when it was. */
  readonly from?: string;
  readonly location?: SourceLocation;
}

export interface Style {
  readonly selector: string;
  readonly properties: readonly StyleProperty[];
}

/**
 * What the application does before any project says otherwise.
 *
 * CFG-001 and STY-001 both say there is always an answer, so the window can
 * show one before a folder is open.
 */
export interface Defaults {
  readonly settings: readonly Setting[];
  readonly styles: readonly Style[];
  readonly geometry: Geometry;
}

/** What has changed on disk since the window last read the project. */
export interface Changes {
  readonly modified: readonly string[];
  readonly added: readonly string[];
  readonly removed: readonly string[];
}

export interface Project {
  readonly root: string;
  readonly books: readonly BookSummary[];
  readonly diagnostics: readonly Diagnostic[];
  readonly settings: readonly Setting[];
  readonly styles: readonly Style[];
  /** The same books in canonical order, whatever `books.order` says. */
  readonly canonicalOrder: readonly string[];
  readonly geometry: Geometry;
  readonly output: string;
  readonly blocked: boolean;
  /**
   * Keys in the project's two files this release cannot use — not recognised,
   * or holding a value it cannot read — which the Problems list offers to
   * remove all at once.
   */
  readonly invalidKeys: readonly InvalidKey[];
}

/** One key the window can offer to remove. */
export interface InvalidKey {
  /** `biblecompose.toml` or `styles.toml`. */
  readonly file: string;
  /** The dotted key, `page.gribble` or `heading.s1.shimmer`. */
  readonly key: string;
}

/**
 * One stream rather than one event per kind, so a state change cannot arrive
 * before the diagnostic that explains it.
 */
export type BuildEvent =
  | { kind: "state"; state: BuildState }
  | { kind: "diagnostic"; diagnostic: Diagnostic }
  | { kind: "log"; stream: string; text: string }
  | { kind: "backend"; version: string }
  | { kind: "output"; path: string }
  | { kind: "pages"; done: number; expected?: number }
  /** How far typesetting has probably got, from the time taken: 0 to just under 1. */
  | { kind: "estimate"; fraction: number }
  | { kind: "logFile"; path: string }
  | { kind: "finished"; state: BuildState };

/** Stops delivering events. */
export type Unsubscribe = () => void;

/**
 * What the shell can do for the interface.
 *
 * An interface rather than a set of functions so a test can supply a fake
 * without a module mock, and so the surface stays small enough to read.
 */
/**
 * A PDF opened for the preview (GUI-008): how many pages, and how big each is
 * in points, so the whole document can be laid out before a page is drawn.
 */
export interface PreviewDocument {
  /** Names this drawing of this file; every page address carries it. */
  readonly generation: number;
  /** `[width, height]` per page, in points, rotation applied. */
  readonly pages: readonly (readonly [number, number])[];
}

/**
 * What asking for a newer release found (ADR-008).
 *
 * `unavailable` is a copy built without the key an update is checked against
 * — a development build, or a release cut without one — and it means the
 * question was not asked at all.
 */
export type UpdateCheck =
  | { readonly state: "unavailable" }
  | { readonly state: "current"; readonly version: string }
  | {
      readonly state: "available";
      readonly version: string;
      readonly current: string;
      /** The release's own notes, as plain text. */
      readonly notes: string | null;
    };

export interface Backend {
  /** Application and typesetting-backend versions, for the about box and the log. */
  versions(): Promise<{ app: string; contract: string; backend: string }>;
  /** Ask the operating system for a folder. `null` if the person cancelled. */
  chooseFolder(): Promise<string | null>;
  /** The built-in settings and styles, with no project involved. */
  defaults(): Promise<Defaults>;
  /** Discover and validate a project folder without building it. */
  openProject(root: string): Promise<Project>;
  /** Stop watching the open project. Nothing on disk is touched. */
  closeProject(): Promise<void>;
  /** Show a folder in the platform's own file manager (GUI-009). */
  openFolder(path: string): Promise<void>;
  /**
   * Open a finished PDF in the platform's own viewer (GUI-009).
   *
   * There is no preview inside the window and this is deliberate
   * (ADR-003): the viewer a publisher already trusts is the one
   * their printer will use.
   */
  openPdf(path: string): Promise<void>;
  /**
   * Show a PDF of the open project inside the window (GUI-008). The shell
   * refuses anything that is not a PDF inside the open project.
   */
  openPreview(path: string): Promise<PreviewDocument>;
  /** Let go of the previewed file. Its page addresses stop answering. */
  closePreview(): Promise<void>;
  /**
   * Where one page of the previewed document can be fetched, drawn `width`
   * device pixels wide, as an image. `page` counts from one. An address and
   * not the picture, so the webview fetches, caches and discards pages the
   * way it does any other image.
   */
  previewPage(generation: number, page: number, width: number): string;
  /**
   * Give easy-usfm one book to edit, in this window (ADR-010).
   *
   * The two share the engine that reads USFM, so a diagnostic means the same
   * thing in both — this is the short way between seeing a warning against a
   * book and being in the file that caused it. The shell refuses a path that
   * is not inside the open project, so this takes a book's own path and
   * nothing else. The editor's interface is then mounted (`EditorPane`) and
   * opens it.
   */
  openInEditor(path: string): Promise<void>;
  /** The editor has closed: the window edits no book until the next one. */
  closeEditor(): Promise<void>;
  /** Put up the window's menu bar, as described. */
  setAppMenu(menus: TopMenu[]): Promise<void>;
  /** A choice from the menu bar, by its id without the `app:` prefix. */
  onAppMenu(handler: (id: string) => void): Promise<Unsubscribe>;
  /**
   * Asked before the window closes, so unsaved work in the editor can be
   * kept. The handler answers whether the window may close.
   */
  onCloseRequested(handler: () => Promise<boolean>): Promise<Unsubscribe>;
  /**
   * Open a web address in the machine's browser.
   *
   * Not by following a link: this is a webview showing the application, so a
   * link that navigated would replace the application with a website. The
   * backend refuses anything that is not `https`.
   */
  openUrl(url: string): Promise<void>;
  /** The editions a project can be started from (P6.2). */
  presets(): Promise<readonly Preset[]>;
  /**
   * The fields a head or foot template can name — from the table the
   * backend checks templates against, so what the window documents is what
   * the file accepts.
   */
  headFields(): Promise<readonly HeadField[]>;
  /**
   * Write one into the project's settings file.
   *
   * A preset is written rather than layered, so what comes back is a project
   * whose settings say what the edition is — editable, and visible in the
   * inspector as having come from the publisher's own file.
   */
  applyPreset(root: string, id: string): Promise<Project>;
  /**
   * Remove every key the project's settings and style sheet hold that this
   * release cannot use, so those settings fall back to their built-in values.
   */
  removeInvalidSettings(root: string): Promise<Project>;
  /** The projects this machine has opened, most recent first. */
  recentProjects(): Promise<readonly Recent[]>;
  /** Drop one from that list. The folder is not touched. */
  forgetProject(root: string): Promise<readonly Recent[]>;
  /**
   * Make the chosen folder a project — write its settings, named after the
   * folder — and open it. Rejects with the reason, having written nothing,
   * when the folder already has a `biblecompose.toml`.
   */
  createProject(root: string, language: string): Promise<Project>;
  /** What a folder holds before it becomes a project. Changes nothing. */
  checkProjectFolder(root: string): Promise<FolderCheck>;
  /**
   * Write a starter `FRT.usfm` — title, printing, copyright, presentation
   * and contents pages — into a
   * project that has no front matter, and reread it. Rejects, having written
   * nothing, when the project already has some.
   */
  addFrontMatter(root: string): Promise<Project>;
  /**
   * Write `output/book_cover.pdf` — back, spine and front on one sheet —
   * from the `[cover]` settings. Rejects with the reason, having written
   * nothing.
   */
  makeCover(root: string): Promise<CoverResult>;
  /** Draw the cover from the settings as they stand, writing nothing. */
  coverPreview(root: string, guides: boolean): Promise<CoverPreview>;
  /** What has changed on disk since then (FUN-007). */
  changedFiles(): Promise<Changes>;
  /**
   * Write one setting. Rejects with the diagnostics the new value would cause,
   * having changed nothing.
   */
  setSetting(root: string, key: string, value: string): Promise<Project>;
  /** Remove one setting, so the built-in value applies again (CFG-007). */
  resetSetting(root: string, key: string): Promise<Project>;
  /** Write one style property (STY-005). Rejects with the reason, unchanged. */
  setStyle(root: string, selector: string, property: string, value: string): Promise<Project>;
  /** Remove one, so the cascade decides it again. */
  resetStyle(root: string, selector: string, property: string): Promise<Project>;
  /**
   * Every font a build could resolve, each with how much of the open
   * Scripture it cannot draw (GUI-003).
   */
  fonts(root: string | null): Promise<readonly FontChoice[]>;
  /**
   * Which openly licensed families would suit this project (FONT-006).
   *
   * The Scripture's own characters decide the script where there are any, and
   * the language tag where there are not — which is a new project's case, and
   * the case where a suggestion is worth most.
   */
  fontSuggestions(root: string | null, language: string): Promise<readonly FontSuggestion[]>;
  /**
   * Fetch one family and write it into `assets/fonts/`, where it travels with
   * the book (FONT-003).
   *
   * The one call in this interface that waits on something outside the
   * machine. Rejects with diagnostics, having written nothing.
   */
  installFont(root: string, family: string): Promise<PackagedFont>;
  /**
   * Ask this project's releases whether there is a newer version (ADR-008).
   *
   * The second call that waits on something outside the machine, and like
   * the first it is only ever made because somebody clicked for it. Rejects
   * with a sentence.
   */
  checkForUpdate(): Promise<UpdateCheck>;
  /**
   * Install what {@link checkForUpdate} found, and restart into it. Refused —
   * with a sentence — while a build is running or an editor is open.
   */
  installUpdate(): Promise<void>;
  /**
   * Returns as soon as the build is handed to a thread (GUI-012). Every
   * build is the whole publication, typeset afresh.
   */
  startBuild(root: string): Promise<void>;
  /** Ask the running build to stop. `false` if there was not one. */
  cancelBuild(): Promise<boolean>;
  /** Everything the build has to say, in order. */
  onBuildEvent(handler: (event: BuildEvent) => void): Promise<Unsubscribe>;
}

/** The real one, talking to the Rust side. */
export const tauriBackend: Backend = {
  versions: () => invoke("versions"),
  chooseFolder: async () => {
    const chosen = await open({ directory: true, multiple: false });
    // The plugin's type allows an array; `multiple: false` means it never is.
    return typeof chosen === "string" ? chosen : null;
  },
  defaults: () => invoke("defaults"),
  openProject: (root) => invoke("open_project", { root }),
  closeProject: () => invoke("close_project"),
  openFolder: (path) => invoke("open_folder", { path }),
  openPdf: (path) => invoke("open_pdf", { path }),
  openPreview: (path) => invoke("open_preview", { path }),
  closePreview: () => invoke("close_preview"),
  // `bcpdf://localhost/…` on macOS and Linux, `http://bcpdf.localhost/…` on
  // Windows; Tauri knows which, and the CSP allows both.
  previewPage: (generation, page, width) =>
    convertFileSrc(`${generation}_${page}_${Math.round(width)}`, "bcpdf"),
  openInEditor: (path) => invoke("open_in_editor", { path }),
  closeEditor: () => invoke("close_editor"),
  setAppMenu: (menus) => invoke("set_app_menu", { menus }),
  onAppMenu: async (handler) => listen<string>("app-menu", (event) => handler(event.payload)),
  onCloseRequested: async (handler) => {
    const { getCurrentWindow } = await import("@tauri-apps/api/window");
    return getCurrentWindow().onCloseRequested(async (event) => {
      if (!(await handler())) event.preventDefault();
    });
  },
  openUrl: (url) => invoke("open_url", { url }),
  presets: () => invoke("presets"),
  headFields: () => invoke("head_fields"),
  applyPreset: (root, id) => invoke("apply_preset", { root, id }),
  removeInvalidSettings: (root) => invoke("remove_invalid_settings", { root }),
  recentProjects: () => invoke("recent_projects"),
  forgetProject: (root) => invoke("forget_project", { root }),
  createProject: (root, language) => invoke("create_project", { root, language }),
  checkProjectFolder: (root) => invoke("check_project_folder", { root }),
  addFrontMatter: (root) => invoke("add_front_matter", { root }),
  makeCover: (root) => invoke("make_cover", { root }),
  coverPreview: (root, guides) => invoke("cover_preview", { root, guides }),
  changedFiles: () => invoke("changed_files"),
  setSetting: (root, key, value) => invoke("set_setting", { root, key, value }),
  resetSetting: (root, key) => invoke("reset_setting", { root, key }),
  setStyle: (root, selector, property, value) =>
    invoke("set_style", { root, selector, property, value }),
  resetStyle: (root, selector, property) =>
    invoke("reset_style", { root, selector, property }),
  fonts: (root) => invoke("fonts", { root }),
  fontSuggestions: (root, language) => invoke("font_suggestions", { root, language }),
  installFont: (root, family) => invoke("install_font", { root, family }),
  checkForUpdate: () => invoke("check_for_update"),
  installUpdate: () => invoke("install_update"),
  startBuild: (root) => invoke("start_build", { root }),
  cancelBuild: () => invoke("cancel_build"),
  onBuildEvent: async (handler) => {
    const stop = await listen<BuildEvent>("build", (event) => handler(event.payload));
    return stop;
  },
};

/**
 * Swappable so components never reach for the real one directly. A test calls
 * `setBackend` with a stub; nothing else changes.
 */
let current: Backend = tauriBackend;

export function backend(): Backend {
  return current;
}

export function setBackend(next: Backend): void {
  current = next;
}

/**
 * What a rejected command carries.
 *
 * Tauri rejects with whatever the command returned as its error, which for
 * `set_setting` and `reset_setting` is a list of diagnostics. Anything else —
 * a panic, a plugin failure — arrives as a string, and is worth showing rather
 * than swallowing.
 */
export function asDiagnostics(error: unknown): Diagnostic[] {
  if (Array.isArray(error)) return error as Diagnostic[];
  return [
    {
      code: "GUI-000",
      severity: "error",
      message: String(error),
    },
  ];
}
