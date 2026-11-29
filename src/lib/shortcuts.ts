/**
 * The menu bar's shortcuts, run from the page.
 *
 * **Why this exists.** On Windows a native menu's accelerators do not fire
 * while the webview has the keyboard, and in this window the webview always
 * has it. So the shortcut shown beside an item would do nothing.
 *
 * So the keys are read here, against the same description the menu is built
 * from (`appMenu.svelte.ts`): one list of what each key does, shown by the
 * menu and run by this. Where a platform's menu does take the key itself, the
 * command would arrive twice — once from the menu, once from here — and
 * `once` lets the second one go.
 */

import type { MenuEntry, TopMenu } from "./services/backend";

/** What the menu's own items are called, without their `app:` prefix. */
const PREFIX = "app:";

/**
 * A key press, written the way the menu writes its accelerators:
 * `CmdOrCtrl+Shift+S`, `F8`, `CmdOrCtrl+=`.
 *
 * From `code` rather than `key`, so that Shift and the keyboard layout do not
 * change which key it was: Ctrl Shift 8 is `Digit8` whatever Shift makes of it.
 */
export function pressed(event: KeyboardEvent): string | null {
  const code = event.code;
  let key: string | null = null;
  if (/^Key[A-Z]$/.test(code)) key = code.slice(3);
  else if (/^Digit[0-9]$/.test(code)) key = code.slice(5);
  else if (/^F([1-9]|1[0-2])$/.test(code)) key = code;
  else if (code === "Equal" || code === "NumpadAdd") key = "=";
  else if (code === "Minus" || code === "NumpadSubtract") key = "-";
  if (key === null) return null;
  return normalized([
    ...(event.ctrlKey || event.metaKey ? ["CmdOrCtrl"] : []),
    ...(event.altKey ? ["Alt"] : []),
    ...(event.shiftKey ? ["Shift"] : []),
    key,
  ]);
}

/** An accelerator with its modifiers in one order, so two spellings compare. */
function normalized(parts: readonly string[]): string {
  const order = ["CmdOrCtrl", "Alt", "Shift"];
  const modifiers = order.filter((m) => parts.includes(m));
  const key = parts.filter((p) => !order.includes(p)).join("+").toUpperCase();
  return [...modifiers, key].join("+");
}

/** `CmdOrCtrl+Shift+S` as `normalized` writes it. `+` itself is never a key here. */
export function canonical(accelerator: string): string {
  return normalized(accelerator.split("+").filter(Boolean));
}

/** Every enabled item with a shortcut, by the shortcut. */
export function shortcuts(menus: readonly TopMenu[]): Map<string, string> {
  const found = new Map<string, string>();
  const walk = (entries: readonly MenuEntry[]) => {
    for (const entry of entries) {
      if (entry.kind === "submenu") walk(entry.items);
      else if (entry.kind === "item" && entry.accelerator && entry.enabled !== false) {
        const id = entry.id.startsWith(PREFIX) ? entry.id.slice(PREFIX.length) : entry.id;
        found.set(canonical(entry.accelerator), id);
      }
    }
  };
  for (const menu of menus) walk(menu.items);
  return found;
}

/** How close together the same command from a key and from the menu is one press. */
const TWICE_MS = 400;

let last: { id: string; at: number } | null = null;

/**
 * Whether to run a command now: `false` for the second arrival of a command
 * that a key and the native menu both delivered for the same press.
 */
export function once(id: string, now = Date.now()): boolean {
  if (last && last.id === id && now - last.at < TWICE_MS) {
    last = null;
    return false;
  }
  last = { id, at: now };
  return true;
}
