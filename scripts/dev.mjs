/**
 * `tauri` with the development environment a window wants.
 *
 * The typesetter is linked into the executable (ADR-009), so a development
 * window builds PDFs with nothing else installed. What this adds for `dev`:
 *
 * - **The template is read from the source tree**
 *   (`BIBLECOMPOSE_TYPST_TEMPLATE`), so editing
 *   `crates/biblecompose-typst/typst/*.typ` takes effect at the next build in
 *   the window, without recompiling.
 * - **A warning when the USFM editor is not staged**, since only
 *   `stage-editor.mjs` fills `public/editor/`.
 *
 * Every other command (`build`, `icon`, …) passes through untouched.
 */

import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { join, dirname } from "node:path";

const repo = dirname(dirname(fileURLToPath(import.meta.url)));

// `npm run app` is `dev`.
const args = process.argv.slice(2).length ? process.argv.slice(2) : ["dev"];
const env = { ...process.env };
if (args[0] === "dev") {
  const template = join(repo, "crates", "biblecompose-typst", "typst", "biblecompose.typ");
  if (!env.BIBLECOMPOSE_TYPST_TEMPLATE && existsSync(template)) {
    env.BIBLECOMPOSE_TYPST_TEMPLATE = template;
    console.log(`dev: the template is read from ${template}`);
  }

  // The editor a book opens in (ADR-007) is served from public/editor/, which
  // only `stage-editor.mjs` fills. Without it the window still opens; a book
  // does not, and the window says why.
  if (!existsSync(join(repo, "public", "editor", "easy-usfm.js"))) {
    console.warn(
      "dev: the USFM editor is not staged — opening a book will say so.\n" +
        "dev: run `node scripts/stage-editor.mjs ../easy-usfm` to stage it.",
    );
  }
}

// The Tauri CLI itself, run by this Node rather than through `npm run tauri`,
// because `npm run tauri` is this script: every `tauri` command goes through
// here.
const cli = join(repo, "node_modules", "@tauri-apps", "cli", "tauri.js");
const child = spawn(process.execPath, [cli, ...args], {
  cwd: repo,
  env,
  stdio: "inherit",
});
child.on("exit", (code) => process.exit(code ?? 0));
