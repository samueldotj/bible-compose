/**
 * Which styles the editor offers, and what to call them.
 *
 * The schema has around a hundred and forty selectors and nine properties
 * each. Showing all of that is a spreadsheet, not an editor — so this is the
 * curated set GUI-004 names: paragraph spacing, heading size, poetry indent,
 * chapter and verse appearance, footnote style, and the common character
 * styles. Body font and size are settings rather than styles and live in the
 * settings form.
 *
 * Curation belongs here and not in `biblecompose-config` for the same reason
 * labels do: it is a decision about what to put in front of a person. The
 * schema still holds everything, the inspector can still show all of it, and a
 * publisher who wants a selector this list omits can write it in `styles.toml`
 * by hand and the cascade will honour it.
 */

export type PropertyKind =
  | "length"
  | "integer"
  | "boolean"
  | "align"
  | "font"
  | "color"
  | "choice";

export interface PropertyRow {
  readonly name: string;
  readonly label: string;
  readonly kind: PropertyKind;
  /** For a `choice`: the spellings the file takes, and what to call each. */
  readonly choices?: readonly { readonly value: string; readonly label: string }[];
}

export interface StyleRow {
  readonly selector: string;
  readonly label: string;
  readonly properties: readonly PropertyRow[];
}

export interface StyleGroup {
  readonly id: string;
  readonly title: string;
  readonly rows: readonly StyleRow[];
}

const FACE: PropertyRow = { name: "font_family", label: "Font", kind: "font" };
const SIZE: PropertyRow = { name: "font_size", label: "Size", kind: "length" };
const WEIGHT: PropertyRow = { name: "weight", label: "Weight", kind: "integer" };
const ITALIC: PropertyRow = { name: "italic", label: "Italic", kind: "boolean" };
const SMALLCAPS: PropertyRow = { name: "smallcaps", label: "Small caps", kind: "boolean" };
const ABOVE: PropertyRow = { name: "space_above", label: "Space above", kind: "length" };
const BELOW: PropertyRow = { name: "space_below", label: "Space below", kind: "length" };
const INDENT: PropertyRow = { name: "indent", label: "Indent", kind: "length" };
const RAISE: PropertyRow = { name: "raise", label: "Raise", kind: "length" };
const ALIGN: PropertyRow = { name: "align", label: "Alignment", kind: "align" };
const COLOR: PropertyRow = { name: "color", label: "Colour", kind: "color" };
const FIRST_LINE: PropertyRow = { name: "first_line_indent", label: "First-line indent", kind: "length" };
const UPPERCASE: PropertyRow = { name: "uppercase", label: "Capitals", kind: "boolean" };
const LETTER_SPACING: PropertyRow = { name: "letter_spacing", label: "Letter spacing", kind: "length" };
const BACKGROUND: PropertyRow = { name: "background", label: "Background", kind: "color" };

// The chapter number's own decisions: where it sits, whether it takes a
// line, what surrounds it. Where a chapter *opens* is a Contents setting.
const BORDER: PropertyRow = { name: "border", label: "Border", kind: "boolean" };
const BORDER_WIDTH: PropertyRow = { name: "border_width", label: "Border thickness", kind: "length" };
const BORDER_COLOR: PropertyRow = { name: "border_color", label: "Border colour", kind: "color" };
const BORDER_GAP: PropertyRow = { name: "border_gap", label: "Border gap", kind: "length" };
const OWN_LINE: PropertyRow = { name: "own_line", label: "On its own line", kind: "boolean" };
const GAP_BEFORE: PropertyRow = { name: "gap_before", label: "Gap before", kind: "length" };
const GAP_AFTER: PropertyRow = { name: "gap_after", label: "Gap after", kind: "length" };

// Alignment was missing here while the schema, the cascade and the class all
// supported it, so a centred section heading — one of the most ordinary
// decisions in Bible design — could only be made by editing TOML.
const HEADING = [FACE, SIZE, WEIGHT, ITALIC, SMALLCAPS, UPPERCASE, LETTER_SPACING, ALIGN, ABOVE, BELOW, COLOR];
const CHARACTER = [WEIGHT, ITALIC, SMALLCAPS, COLOR];

export const ALIGNMENTS = ["start", "center", "end", "justify"] as const;

/**
 * Every property, for the inspector.
 *
 * STY-008 asks what each property of an element is *and where it came from*,
 * which includes the ones nothing decides — "not set" is an answer, and one a
 * publisher wondering why a heading has no space above it needs.
 *
 * The editor's groups are a subset of these chosen per selector; this is the
 * whole set, in the order the schema lists them.
 */
export const ALL_PROPERTIES: readonly PropertyRow[] = [
  FACE,
  SIZE,
  WEIGHT,
  ITALIC,
  SMALLCAPS,
  ABOVE,
  BELOW,
  INDENT,
  RAISE,
  ALIGN,
  COLOR,
  BORDER,
  BORDER_WIDTH,
  BORDER_COLOR,
  BORDER_GAP,
  OWN_LINE,
  GAP_BEFORE,
  GAP_AFTER,
  FIRST_LINE,
];

export const STYLE_GROUPS: readonly StyleGroup[] = [
  {
    id: "headings",
    title: "Headings",
    rows: [
      { selector: "heading.s1", label: "Section", properties: HEADING },
      { selector: "heading.s2", label: "Subsection", properties: HEADING },
      { selector: "heading.r1", label: "Parallel references", properties: HEADING },
      { selector: "heading.d1", label: "Psalm superscription", properties: HEADING },
      { selector: "heading.sp1", label: "Speaker", properties: HEADING },
    ],
  },
  {
    id: "paragraphs",
    title: "Paragraphs",
    rows: [
      { selector: "paragraph.p", label: "Body", properties: [FIRST_LINE, ABOVE, BELOW, INDENT, ALIGN] },
      { selector: "paragraph.pc", label: "Centred", properties: [ABOVE, BELOW, ALIGN] },
      { selector: "paragraph.ip", label: "Introduction", properties: [SIZE, ITALIC, ABOVE, BELOW] },
    ],
  },
  {
    id: "poetry",
    title: "Poetry",
    rows: [
      { selector: "poetry.q1", label: "Level 1", properties: [INDENT, ABOVE, BELOW] },
      { selector: "poetry.q2", label: "Level 2", properties: [INDENT] },
      { selector: "poetry.q3", label: "Level 3", properties: [INDENT] },
      { selector: "poetry.q4", label: "Level 4", properties: [INDENT] },
      { selector: "poetry.qc1", label: "Centred line", properties: [ALIGN] },
      { selector: "poetry.qr1", label: "Right-aligned line", properties: [ALIGN] },
    ],
  },
  {
    id: "numbers",
    title: "Chapter and verse",
    rows: [
      {
        selector: "book",
        label: "Book title",
        properties: [FACE, SIZE, WEIGHT, ITALIC, SMALLCAPS, UPPERCASE, LETTER_SPACING, ALIGN, BELOW, COLOR],
      },
      {
        selector: "book_lead",
        label: "Title lead-in",
        properties: [FACE, SIZE, WEIGHT, ITALIC, SMALLCAPS, UPPERCASE, LETTER_SPACING, ALIGN, BELOW, COLOR],
      },
      {
        selector: "chapter",
        label: "Chapter number",
        properties: [
          FACE,
          SIZE,
          WEIGHT,
          ITALIC,
          COLOR,
          ALIGN,
          OWN_LINE,
          ABOVE,
          BELOW,
          GAP_BEFORE,
          GAP_AFTER,
          BORDER,
          BORDER_WIDTH,
        ],
      },
      {
        // USFM's `\cl` — "Chapter 1", "அத்தியாயம் 1" — a paragraph of its own
        // over the chapter's text. Was set as plain body text, at the margin,
        // with nothing but `styles.toml` to change it.
        selector: "paragraph.cl",
        label: "Chapter label",
        properties: [FACE, SIZE, WEIGHT, ITALIC, SMALLCAPS, UPPERCASE, LETTER_SPACING, ALIGN, ABOVE, BELOW, COLOR],
      },
      {
        selector: "initial",
        label: "Dropped initial",
        properties: [FACE, WEIGHT, ITALIC, COLOR, BACKGROUND, BORDER, BORDER_WIDTH, BORDER_COLOR, BORDER_GAP],
      },
      { selector: "verse", label: "Verse number", properties: [SIZE, WEIGHT, RAISE, COLOR] },
    ],
  },
  {
    id: "notes",
    title: "Notes",
    rows: [
      { selector: "note.f", label: "Footnote", properties: [FACE, SIZE, ITALIC] },
      { selector: "reference", label: "Cross-reference", properties: [FACE, SIZE, ITALIC] },
      { selector: "note.ef", label: "Study note", properties: [FACE, SIZE, ITALIC, COLOR] },
      {
        selector: "study_notes",
        label: "Study notes label",
        // Its colour is the rule's too, and its gap after is the gap between
        // the notes' columns.
        properties: [FACE, SIZE, WEIGHT, SMALLCAPS, UPPERCASE, LETTER_SPACING, COLOR, ABOVE, BELOW, GAP_AFTER],
      },
    ],
  },
  {
    id: "sidebars",
    title: "Sidebars",
    rows: [
      {
        selector: "sidebar",
        label: "Box",
        // Its indent is the padding inside the box, and its gap after the
        // gap between the box's two sides.
        properties: [FACE, SIZE, COLOR, BACKGROUND, INDENT, GAP_AFTER, ABOVE, BELOW],
      },
      {
        selector: "sidebar_category",
        label: "Kind of box",
        properties: [FACE, SIZE, WEIGHT, SMALLCAPS, UPPERCASE, LETTER_SPACING, COLOR],
      },
      { selector: "sidebar_title", label: "Word", properties: [FACE, SIZE, WEIGHT, ITALIC, COLOR, ABOVE] },
      { selector: "sidebar_subtitle", label: "Original", properties: [FACE, SIZE, ITALIC, COLOR] },
    ],
  },
  {
    id: "characters",
    title: "Character styles",
    rows: [
      { selector: "character.bd", label: "Bold", properties: CHARACTER },
      { selector: "character.it", label: "Italic", properties: CHARACTER },
      { selector: "character.em", label: "Emphasis", properties: CHARACTER },
      { selector: "character.add", label: "Added words", properties: CHARACTER },
      { selector: "character.nd", label: "Divine name", properties: CHARACTER },
      { selector: "character.wj", label: "Words of Jesus", properties: CHARACTER },
      { selector: "character.qt", label: "Quoted text", properties: CHARACTER },
    ],
  },
  {
    id: "furniture",
    title: "Page furniture",
    rows: [
      {
        selector: "head",
        label: "Running head",
        properties: [FACE, SIZE, WEIGHT, ITALIC, SMALLCAPS, UPPERCASE, LETTER_SPACING, COLOR],
      },
      {
        selector: "folio",
        label: "Foot line",
        properties: [FACE, SIZE, WEIGHT, ITALIC, SMALLCAPS, UPPERCASE, LETTER_SPACING, COLOR],
      },
      { selector: "caption", label: "Figure caption", properties: [SIZE, ITALIC] },
    ],
  },
];

/** What the editor calls a selector, where it has a name for it. */
export function labelForSelector(selector: string): string | undefined {
  for (const group of STYLE_GROUPS) {
    const row = group.rows.find((r) => r.selector === selector);
    if (row) return `${group.title} · ${row.label}`;
  }
  return undefined;
}
