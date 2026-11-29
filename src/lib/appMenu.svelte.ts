/**
 * The window's menu bar: what it holds, and what a choice from it does.
 *
 * Described here and built natively by the shell (`app_menu.rs`), because
 * what it holds is this side's state: whether a project is open, its recent
 * list, and whether a book is showing in the editor.
 *
 * # The editor's commands, merged
 *
 * While a book is showing in the editor (ADR-010), its commands join the menu
 * bar. Save and Save As go in File; Find and Replace in Edit; the editor's
 * views in View; the marker reference in Help; and Insert and Go to arrive as
 * menus of their own. They come from the editor itself (`commands()` on its
 * handle), so the menu offers exactly what it would run, and a choice is sent
 * back to it by id. The editor is mounted with `hostMenu`, so its in-page menu
 * bar stands down and its own shortcuts give way to these menus' accelerators.
 *
 * A key both want goes to the editor while it is showing: Ctrl K is its
 * command palette rather than Find a Setting, and Ctrl + and Ctrl − zoom the
 * book rather than the window. The window's items are still there, without
 * the shortcut.
 */

import { bookEditor, type EditorCommand } from "./editor.svelte";
import { t } from "./i18n";
import { TABS } from "./labels";
import { resetZoom, setTheme, zoomIn, zoomOut, type Theme } from "./preferences.svelte";
import type { MenuEntry, TopMenu } from "./services/backend";
import { session } from "./session.svelte";
import { ui } from "./ui.svelte";

/** Every id this window's menu sends starts with this; the shell checks it. */
const PREFIX = "app:";

/** How many recent projects File › Open Recent lists. */
const RECENT_SHOWN = 10;

const MAC = typeof navigator !== "undefined" && /Mac/.test(navigator.platform);

function item(id: string, label: string, accelerator?: string, enabled = true): MenuEntry {
  return { kind: "item", id: PREFIX + id, label, accelerator, enabled };
}

const SEPARATOR: MenuEntry = { kind: "separator" };

/**
 * A shortcut as the palette writes it (`Ctrl Shift S`, `Shift F8`, `Ctrl +`)
 * as an accelerator the native menu takes (`CmdOrCtrl+Shift+S`).
 */
export function accelerator(keys: string | undefined): string | undefined {
  if (!keys) return undefined;
  return keys
    .split(" ")
    .filter(Boolean)
    .map((key) => {
      switch (key) {
        case "Ctrl":
          return "CmdOrCtrl";
        // `+` is the shifted `=`, and an accelerator names the key, not the
        // character: Ctrl + is pressed as Ctrl and `=`.
        case "+":
          return "=";
        // The palette writes a typographic minus.
        case "−":
          return "-";
        default:
          return key;
      }
    })
    .join("+");
}

/** Whether a book is open and its section is the one showing. */
export function editorShowing(): boolean {
  if (!bookEditor.path) return false;
  const tab = TABS.find((x) => x.id === session.pane) ?? TABS[0];
  return tab?.canvas === "books";
}

/** The editor's commands for one of its menus. */
function editorItems(commands: readonly EditorCommand[], category: string): MenuEntry[] {
  return commands
    .filter((command) => command.category === category)
    .map((command) => item(`ed:${command.id}`, command.label, accelerator(command.keys)));
}

/** `items`, then a separator and `more` if there is any more. */
function joined(items: MenuEntry[], more: MenuEntry[]): MenuEntry[] {
  return more.length > 0 ? [...items, SEPARATOR, ...more] : items;
}

/** The menu bar, as things stand. */
export function describeMenu(): TopMenu[] {
  const project = session.project !== null;
  const editing = editorShowing();
  const commands = editing ? bookEditor.commands : [];
  const bookOpen = bookEditor.path !== null;

  const recent = session.recent.slice(0, RECENT_SHOWN);
  const openRecent: MenuEntry = {
    kind: "submenu",
    label: t("menuOpenRecent"),
    items:
      recent.length === 0
        ? [item("none", t("menuNoRecent"), undefined, false)]
        : recent.map((r, i) => item(`bc:recent:${i}`, r.name, undefined, !r.missing)),
  };

  const file: MenuEntry[] = [
    item("bc:open-project", t("menuOpenProject"), "CmdOrCtrl+O"),
    item("bc:new-project", t("menuNewProject"), "CmdOrCtrl+N"),
    openRecent,
    ...joined([], editorItems(commands, "File")),
    SEPARATOR,
    item("bc:generate", t("menuGenerate"), undefined, session.canBuild),
    item("bc:open-pdf", t("menuOpenPdf"), undefined, session.output !== null),
    item("bc:show-folder", t("menuShowFolder"), undefined, project),
    SEPARATOR,
    ...(bookOpen ? [item("bc:close-book", t("menuCloseBook"))] : []),
    item("bc:close-project", t("menuCloseProject"), undefined, project),
    ...(MAC ? [] : [SEPARATOR, { kind: "predefined", name: "quit" } as MenuEntry]),
  ];

  const edit: MenuEntry[] = [
    { kind: "predefined", name: "undo" },
    { kind: "predefined", name: "redo" },
    SEPARATOR,
    { kind: "predefined", name: "cut" },
    { kind: "predefined", name: "copy" },
    { kind: "predefined", name: "paste" },
    { kind: "predefined", name: "select-all" },
    ...joined([], editorItems(commands, "Edit")),
    SEPARATOR,
    item("bc:find-setting", t("menuFindSetting"), editing ? undefined : "CmdOrCtrl+K", project),
  ];

  const theme: MenuEntry = {
    kind: "submenu",
    label: t("menuWindowTheme"),
    items: [
      item("bc:theme:system", t("menuThemeSystem")),
      item("bc:theme:light", t("menuThemeLight")),
      item("bc:theme:dark", t("menuThemeDark")),
    ],
  };
  const zoom: MenuEntry = {
    kind: "submenu",
    label: t("menuWindowZoom"),
    items: [
      item("bc:zoom-in", t("menuZoomIn"), editing ? undefined : "CmdOrCtrl+="),
      item("bc:zoom-out", t("menuZoomOut"), editing ? undefined : "CmdOrCtrl+-"),
      item("bc:zoom-reset", t("menuZoomReset"), editing ? undefined : "CmdOrCtrl+0"),
    ],
  };
  const view: MenuEntry[] = joined(editorItems(commands, "View"), [theme, zoom]);

  const help: MenuEntry[] = [
    ...joined(editorItems(commands, "Help"), []),
    ...(commands.some((c) => c.category === "Help") ? [SEPARATOR] : []),
    item("bc:check-updates", t("menuCheckUpdates")),
    ...(MAC ? [] : [SEPARATOR, { kind: "predefined", name: "about" } as MenuEntry]),
  ];

  const menus: TopMenu[] = [
    { label: t("menuFile"), items: file },
    { label: t("menuEdit"), items: edit },
  ];
  const insert = editorItems(commands, "Insert");
  if (insert.length > 0) menus.push({ label: t("menuInsert"), items: insert });
  const go = editorItems(commands, "Go to");
  if (go.length > 0) menus.push({ label: t("menuGo"), items: go });
  menus.push({ label: t("menuView"), items: view }, { label: t("menuHelp"), items: help });

  if (MAC) {
    // macOS puts an application menu first, and About and Quit live there.
    menus.unshift({
      label: "BibleCompose",
      items: [
        { kind: "predefined", name: "about" },
        SEPARATOR,
        { kind: "predefined", name: "services" },
        SEPARATOR,
        { kind: "predefined", name: "hide" },
        { kind: "predefined", name: "hide-others" },
        { kind: "predefined", name: "show-all" },
        SEPARATOR,
        { kind: "predefined", name: "quit" },
      ],
    });
  }
  return menus;
}

/** Does what a menu choice asks. `id` is without the prefix. */
export async function runMenu(id: string): Promise<void> {
  if (id.startsWith("ed:")) {
    await bookEditor.run(id.slice("ed:".length));
    return;
  }
  if (id.startsWith("bc:recent:")) {
    const chosen = session.recent[Number(id.slice("bc:recent:".length))];
    if (chosen && !chosen.missing) await session.open(chosen.root);
    return;
  }
  if (id.startsWith("bc:theme:")) {
    setTheme(id.slice("bc:theme:".length) as Theme);
    return;
  }
  switch (id) {
    case "bc:open-project":
      await session.choose();
      break;
    case "bc:new-project":
      // The new-project form belongs to the start screen, so a project that
      // is open is put down first (asking about unsaved work in the editor).
      if (session.project) await session.close();
      if (!session.project) ui.newProject = true;
      break;
    case "bc:generate":
      if (session.canBuild) await session.build();
      break;
    case "bc:open-pdf":
      await session.showPdf();
      break;
    case "bc:show-folder":
      await session.showFolder();
      break;
    case "bc:close-book":
      await bookEditor.close();
      break;
    case "bc:close-project":
      await session.close();
      break;
    case "bc:find-setting":
      if (session.project) ui.palette = true;
      break;
    case "bc:zoom-in":
      zoomIn();
      break;
    case "bc:zoom-out":
      zoomOut();
      break;
    case "bc:zoom-reset":
      resetZoom();
      break;
    case "bc:check-updates":
      await session.checkForUpdate();
      break;
  }
}
