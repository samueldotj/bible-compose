<script lang="ts">
  /**
   * The book open in easy-usfm, in the centre of the window (ADR-010).
   *
   * Takes the place of the book list while a book is open. A bar names the
   * book and says whether it has unsaved work; Close goes back to the list,
   * asking first if there is anything to lose. Below it easy-usfm fills the
   * rest of the pane, mounted on `host` in a shadow root of its own
   * (`/editor/easy-usfm.js`, see `lib/editor.svelte.ts`).
   *
   * Mounted once per book and kept while the publisher visits other sections:
   * `App.svelte` hides this pane rather than removing it, because removing it
   * would throw away whatever had been typed.
   */
  import { bookEditor } from "../lib/editor.svelte";
  import { t } from "../lib/i18n";
  import { session } from "../lib/session.svelte";

  let host: HTMLElement | undefined = $state();

  // Once per book: `App.svelte` keys this component on the path, so a new
  // book is a new element and a new mount.
  $effect(() => {
    if (host) void bookEditor.mount(host);
  });

  async function close(): Promise<void> {
    await bookEditor.close();
  }

  // `• GEN.usfm — Easy USFM` is easy-usfm's window title; here the bar is
  // the title, and the dot is said in words beside it.
  const name = $derived(bookEditor.title.replace(/^•\s*/, "").replace(/\s+—\s+Easy USFM$/, ""));
</script>

<section class="editor" aria-label={t("editorRegion")}>
  <div class="bar">
    <span class="kicker">{t("editorRegion")}</span>
    <span class="name mono">{name}</span>
    {#if bookEditor.dirty}
      <span class="badge warning">{t("editorUnsaved")}</span>
    {/if}
    <span class="spacer"></span>
    <button type="button" class="btn small" onclick={() => void close()} disabled={session.opening}>
      {t("closeEditor")}
    </button>
  </div>

  {#if bookEditor.failure}
    <p class="failure" role="alert">
      {t("editorFailed")} <span class="mono">{bookEditor.failure}</span>
    </p>
  {/if}

  <div class="host" data-editor-host bind:this={host}></div>
</section>

<style>
  .editor {
    display: flex;
    flex-direction: column;
    flex: 1;
    min-inline-size: 0;
    min-block-size: 0;
  }
  .bar {
    flex: none;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 8px 20px;
    border-block-end: 1px solid var(--line);
  }
  .name {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .spacer {
    flex: 1;
  }
  .failure {
    flex: none;
    margin: 0;
    padding: 8px 20px;
    border-inline-start: 3px solid var(--err);
    background: var(--err-bg);
    color: var(--err-ink);
    font-size: 12.5px;
  }
  /* easy-usfm fills what is left, and scrolls inside itself. */
  .host {
    display: block;
    flex: 1;
    min-block-size: 0;
    overflow: hidden;
  }
</style>
