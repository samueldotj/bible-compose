# typst-layout 0.15.1, patched

A copy of `typst-layout` 0.15.1 from crates.io (Apache-2.0, see `Cargo.toml`),
used through `[patch.crates-io]` in the workspace's `Cargo.toml`.

Three changes, all in `src/inline/linebreak.rs` and marked `BibleCompose`:
one break the line breaker no longer offers (`breakpoints`), how it prices a
ragged line, and how it prices a bad justified line (`raw_ratio`, `raw_cost`
and the constants above them).

## No break before a paragraph's first word

Typst collects a first-line or hanging indent as a space at the start of the
paragraph's text, and offers a break after it. Filling lines in turn never
takes it; optimized breaking sometimes does, and the paragraph then opens
with an empty line holding only the indent, its text a line lower and at the
margin. Ragged poetry showed it (Matthew 5:4 and 5:7) once ragged text was
set optimized. An ordinary break after nothing but spacing is no longer
offered; a mandatory one stays, the end of the text above all, so text that
is only spacing — an empty running head — still ends.

## A ragged line is priced by the room it leaves

Typst prices a ragged line as if it were to be justified: by how far each of
its spaces would have to stretch to fill it. That divides the room by the
number of spaces, so a line of one word with 115pt to spare cost about what
a two-word line with 43pt did — Matthew 6:26 in Tamil, ragged, set
`26 வானத்துப்` alone on a line. A ragged line is now priced by the room left
at its end against a fixed 3em, as TeX prices ragged-right text: the cost
grows with the cube of the empty space, and the optimiser evens the edge.

## The price of a bad justified line

Typst holds a stretched line's ratio — the extra space at each gap, in half
ems — at 10, so past that every loose line costs the same, and so does a line
with a lone word in it, set flush left because it has nowhere to stretch. In
a narrow column of long, unhyphenated Tamil words the optimiser met those
ties all the time, and broke them the wrong way: a word alone every few
lines (Matthew 1:17), two words 103pt apart where 47pt was possible (3:14).

Now the badness stays 100 × ratio³ up to a ratio of 100: a gap twice as wide
always costs eight times as much. (A first version kept a cap and let the
cost grow only a little past it; that priced one 96pt gap nearly like a 46pt
one, and Matthew 7:13 got the 96pt gap.) A lone word is priced by the room it
leaves, as one gap that wide — Typst's own formula, uncapped. And a line too
wide for the measure costs far more than any of these, so no number of loose
lines or lone words is traded for one hanging into the margin.

## Updating

To update Typst: copy the new release's `typst-layout` here and re-apply the
changes. Tests in `crates/biblecompose-app/tests/page_furniture.rs` fail
without them: `ragged_poetry_keeps_its_indent` without the first;
`a_ragged_line_is_priced_by_the_room_it_leaves` without the second;
`a_justified_line_does_not_leave_a_word_alone`,
`the_line_breaker_tells_a_wide_gap_from_a_wider_one`,
`a_very_wide_gap_costs_more_than_two_wide_ones` and (with the
template's closing up of letters)
`a_line_a_little_too_long_closes_up_rather_than_strand_a_word` without the
third.
