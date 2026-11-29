# typst-layout 0.15.1, patched

A copy of `typst-layout` 0.15.1 from crates.io (Apache-2.0, see `Cargo.toml`),
used through `[patch.crates-io]` in the workspace's `Cargo.toml`.

One change, in `src/inline/linebreak.rs` (`raw_ratio`, marked
`BibleCompose`): in justified text, a line that has to stretch but has no
space to stretch — a lone word, set flush left — is charged a ratio of 13
instead of being clamped to 10 like every loosely spaced line: about five
times the cost of the loosest line, and about a twentieth of an overfull one.

Why: with the clamp, a lone word and a two-word line spaced very wide cost
the same, and the optimiser often took the lone word. In a narrow column of
long, unhyphenated Tamil words that left a word alone every few lines
(Matthew 1:17 in a 6×9in two-column page). SILE, which BibleCompose used
before, preferred the wide line. Overfull lines still cost more than either;
at a ratio of 20 they did not cost enough more, and Tamil words wider than a
column began hanging into the margin (`corpus_build` measures that).

To update Typst: copy the new release's `typst-layout` here and re-apply the
change; `a_justified_line_does_not_leave_a_word_alone` in
`crates/biblecompose-app/tests/page_furniture.rs` fails without it.
