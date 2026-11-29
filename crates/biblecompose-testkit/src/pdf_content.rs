//! A small content-stream interpreter: where the text and the rules are.
//!
//! **Both backends, one frame.** SILE begins every page with `1 0 0 1 0 H cm`
//! and places text with `Td` in a top-down, negative frame; Typst flips each
//! run with its own `1 0 0 -1 x y cm` and writes glyph codes as literal
//! strings. Rather than read each one's habits, this follows the imaging model
//! far enough to put every glyph run and every rule in PDF user space, and then
//! reports `y − H`: the frame SILE's numbers were always in, so every test
//! written against SILE reads a Typst page the same way.
//!
//! What is followed: `q`/`Q`/`cm`; `BT`, `Tf`, `Td`, `TD`, `TL`, `T*`, `Tm`,
//! `Tj`, `TJ`, `'`, `"`; stroke and fill colour in device and ICC spaces (by
//! component count); `w`; paths of `m`, `l`, `c`, `h`, `re`; and their
//! painting. Marked content (`BDC` with a dictionary operand) is skipped
//! rather than mistaken for a hex string. Glyph advances are not tracked: a
//! run is one mark at the point where it starts.

use std::collections::BTreeMap;

use crate::pdf::{Face, Mark, Rgb, Rule};

#[derive(Debug, Clone, PartialEq)]
enum Tok {
    Num(f64),
    Name(String),
    Str(Vec<u8>),
    ArrOpen,
    ArrClose,
    DictOpen,
    DictClose,
    Op(String),
}

fn tokens(data: &[u8]) -> Vec<Tok> {
    let mut out = Vec::new();
    let mut i = 0;
    let n = data.len();
    let delim = |c: u8| b"()<>[]{}/%".contains(&c) || c.is_ascii_whitespace();
    while i < n {
        let c = data[i];
        if c.is_ascii_whitespace() {
            i += 1;
            continue;
        }
        match c {
            b'%' => {
                while i < n && data[i] != b'\n' && data[i] != b'\r' {
                    i += 1;
                }
            }
            b'[' => {
                out.push(Tok::ArrOpen);
                i += 1;
            }
            b']' => {
                out.push(Tok::ArrClose);
                i += 1;
            }
            b'<' if data.get(i + 1) == Some(&b'<') => {
                out.push(Tok::DictOpen);
                i += 2;
            }
            b'>' if data.get(i + 1) == Some(&b'>') => {
                out.push(Tok::DictClose);
                i += 2;
            }
            b'<' => {
                let start = i + 1;
                let end = data[start..]
                    .iter()
                    .position(|c| *c == b'>')
                    .map_or(n, |p| start + p);
                let hex: Vec<u8> = data[start..end]
                    .iter()
                    .copied()
                    .filter(u8::is_ascii_hexdigit)
                    .collect();
                let mut bytes = Vec::new();
                for pair in hex.chunks(2) {
                    let s = String::from_utf8_lossy(pair);
                    let s = if s.len() == 1 {
                        format!("{s}0")
                    } else {
                        s.into_owned()
                    };
                    if let Ok(b) = u8::from_str_radix(&s, 16) {
                        bytes.push(b);
                    }
                }
                out.push(Tok::Str(bytes));
                i = end + 1;
            }
            b'(' => {
                let mut depth = 1;
                let mut bytes = Vec::new();
                i += 1;
                while i < n {
                    let c = data[i];
                    if c == b'\\' {
                        i += 1;
                        let Some(&e) = data.get(i) else { break };
                        match e {
                            b'n' => bytes.push(b'\n'),
                            b'r' => bytes.push(b'\r'),
                            b't' => bytes.push(b'\t'),
                            b'b' => bytes.push(8),
                            b'f' => bytes.push(12),
                            b'(' | b')' | b'\\' => bytes.push(e),
                            b'\r' => {
                                if data.get(i + 1) == Some(&b'\n') {
                                    i += 1;
                                }
                            }
                            b'\n' => {}
                            b'0'..=b'7' => {
                                let mut v = u32::from(e - b'0');
                                for _ in 0..2 {
                                    match data.get(i + 1) {
                                        Some(d @ b'0'..=b'7') => {
                                            v = v * 8 + u32::from(d - b'0');
                                            i += 1;
                                        }
                                        _ => break,
                                    }
                                }
                                bytes.push((v & 0xff) as u8);
                            }
                            other => bytes.push(other),
                        }
                        i += 1;
                        continue;
                    }
                    if c == b'(' {
                        depth += 1;
                    } else if c == b')' {
                        depth -= 1;
                        if depth == 0 {
                            i += 1;
                            break;
                        }
                    }
                    bytes.push(c);
                    i += 1;
                }
                out.push(Tok::Str(bytes));
            }
            b'/' => {
                let start = i + 1;
                i = start;
                while i < n && !delim(data[i]) {
                    i += 1;
                }
                out.push(Tok::Name(
                    String::from_utf8_lossy(&data[start..i]).into_owned(),
                ));
            }
            _ => {
                let start = i;
                while i < n && !delim(data[i]) {
                    i += 1;
                }
                if i == start {
                    // A stray delimiter (`)`, `>`, `{`): step over it.
                    i += 1;
                    continue;
                }
                let word = String::from_utf8_lossy(&data[start..i]).into_owned();
                match word.parse::<f64>() {
                    Ok(v) => out.push(Tok::Num(v)),
                    Err(_) => out.push(Tok::Op(word)),
                }
            }
        }
    }
    out
}

/// `[a b c d e f]`, as PDF writes it: a point is `[x y 1] × M`.
#[derive(Debug, Clone, Copy, PartialEq)]
struct M([f64; 6]);

impl M {
    const ID: M = M([1.0, 0.0, 0.0, 1.0, 0.0, 0.0]);

    /// `self × other`: apply `self` first.
    fn then(self, o: M) -> M {
        let [a, b, c, d, e, f] = self.0;
        let [a2, b2, c2, d2, e2, f2] = o.0;
        M([
            a * a2 + b * c2,
            a * b2 + b * d2,
            c * a2 + d * c2,
            c * b2 + d * d2,
            e * a2 + f * c2 + e2,
            e * b2 + f * d2 + f2,
        ])
    }

    fn apply(self, x: f64, y: f64) -> (f64, f64) {
        let [a, b, c, d, e, f] = self.0;
        (x * a + y * c + e, x * b + y * d + f)
    }

    fn translate(x: f64, y: f64) -> M {
        M([1.0, 0.0, 0.0, 1.0, x, y])
    }

    /// The vertical scale: how much a unit of text height grows.
    fn scale(self) -> f64 {
        let [a, b, c, d, ..] = self.0;
        (a * d - b * c).abs().sqrt()
    }
}

#[derive(Debug, Clone, Copy)]
struct Gs {
    ctm: M,
    width: f64,
    stroke: Rgb,
    fill: Rgb,
}

fn colour(nums: &[f64]) -> Option<Rgb> {
    match nums {
        [g] => Some((*g, *g, *g)),
        [r, g, b] => Some((*r, *g, *b)),
        [c, m, y, k] => Some((
            (1.0 - c) * (1.0 - k),
            (1.0 - m) * (1.0 - k),
            (1.0 - y) * (1.0 - k),
        )),
        _ => None,
    }
}

/// Snap a value to what a writer could have meant, so `9.2 × 1.0000000001`
/// still compares equal to the 9.2 a test names.
fn tidy(v: f64) -> f64 {
    (v * 10_000.0).round() / 10_000.0
}

/// Read one page's content into marks and rules.
pub(crate) fn interpret(
    data: &[u8],
    fonts: &BTreeMap<String, Face>,
    page: usize,
    height: f64,
    marks: &mut Vec<Mark>,
    rules: &mut Vec<Rule>,
) {
    let toks = tokens(data);
    let mut gs = Gs {
        ctm: M::ID,
        width: 1.0,
        stroke: (0.0, 0.0, 0.0),
        fill: (0.0, 0.0, 0.0),
    };
    let mut saved: Vec<Gs> = Vec::new();
    let empty = Face::default();
    let mut face: &Face = &empty;
    let mut size = 0.0f64;
    let mut leading = 0.0f64;
    let mut tm = M::ID;
    let mut tlm = M::ID;
    // The current path: subpaths of device-space points, and whether each was
    // a rectangle (for a filled block read as a thick rule).
    let mut path: Vec<Vec<(f64, f64)>> = Vec::new();
    let mut rects: Vec<(f64, f64, f64, f64)> = Vec::new();
    let mut operands: Vec<Tok> = Vec::new();
    let mut in_array = 0usize;
    let mut dict_depth = 0usize;

    let nums = |ops: &[Tok]| -> Vec<f64> {
        ops.iter()
            .filter_map(|t| match t {
                Tok::Num(v) => Some(*v),
                _ => None,
            })
            .collect()
    };

    // One mark per word, as SILE writes them: a run is followed glyph by
    // glyph through its advances (and a `TJ`'s kerning), and a space ends a
    // word. A font with no widths keeps the run whole.
    let mut last_end: Option<(usize, f64, f64)> = None;
    let mut show = |items: Vec<Tok>, tm: M, gs: &Gs, face: &Face, size: f64| {
        let m = tm.then(gs.ctm);
        let scale = m.scale();
        let msize = if (scale - 1.0).abs() < 1e-6 {
            size
        } else {
            tidy(size * scale)
        };
        let can_split = !face.widths.is_empty();
        let mut tx = 0.0f64;
        let mut word = String::new();
        let mut word_x = 0.0f64;
        // A word ends at a space. One that a writer split into several runs —
        // Typst does, around some clusters of a complex script — is joined
        // again where a run starts exactly where the last one ended.
        let flush = |word: &mut String,
                     at: f64,
                     end: f64,
                     marks: &mut Vec<Mark>,
                     last_end: &mut Option<(usize, f64, f64)>| {
            if word.is_empty() {
                return;
            }
            let (x, y) = m.apply(at, 0.0);
            let (xe, _) = m.apply(end, 0.0);
            let (x, y, xe) = (tidy(x), tidy(y - height), tidy(xe));
            if let (Some((p, ly, le)), Some(prev)) = (*last_end, marks.last_mut()) {
                if p == page
                    && ly == y
                    && (le - x).abs() < 0.05
                    && prev.size == msize
                    && prev.face == face.name
                {
                    prev.text.push_str(word);
                    prev.end = xe;
                    word.clear();
                    *last_end = Some((page, y, xe));
                    return;
                }
            }
            marks.push(Mark {
                page,
                x,
                end: xe,
                y,
                size: msize,
                text: std::mem::take(word),
                face: face.name.clone(),
            });
            *last_end = Some((page, y, xe));
        };
        for item in items {
            match item {
                Tok::Num(k) => tx -= k / 1000.0 * size,
                Tok::Str(s) => {
                    let codes: Vec<u32> = if face.wide {
                        s.chunks(2)
                            .map(|c| (u32::from(c[0]) << 8) | u32::from(*c.get(1).unwrap_or(&0)))
                            .collect()
                    } else {
                        s.iter().map(|b| u32::from(*b)).collect()
                    };
                    for code in codes {
                        let t = face
                            .map
                            .get(&code)
                            .cloned()
                            .unwrap_or_else(|| '\u{fffd}'.to_string());
                        let w = face
                            .widths
                            .get(&code)
                            .copied()
                            .unwrap_or(face.default_width)
                            / 1000.0
                            * size;
                        // SILE sets no space glyphs (it moves the pen between
                        // words), and every assertion was written against that.
                        if t == " " {
                            if can_split {
                                flush(&mut word, word_x, tx, marks, &mut last_end);
                                last_end = None;
                            }
                            tx += w;
                            continue;
                        }
                        if word.is_empty() {
                            word_x = tx;
                        }
                        word.push_str(&t);
                        tx += w;
                    }
                }
                _ => {}
            }
        }
        let end = tx;
        flush(&mut word, word_x, end, marks, &mut last_end);
    };

    let paint = |path: &mut Vec<Vec<(f64, f64)>>,
                 rects: &mut Vec<(f64, f64, f64, f64)>,
                 gs: &Gs,
                 stroke: bool,
                 fill: bool,
                 rules: &mut Vec<Rule>| {
        let to_page = |(x, y): (f64, f64)| (tidy(x), tidy(y - height));
        if stroke {
            let w = tidy(gs.width * gs.ctm.scale());
            for sub in path.iter() {
                for seg in sub.windows(2) {
                    let (x1, y1) = to_page(seg[0]);
                    let (x2, y2) = to_page(seg[1]);
                    if (x1, y1) == (x2, y2) {
                        continue;
                    }
                    rules.push(Rule {
                        page,
                        x1,
                        y1,
                        x2,
                        y2,
                        thickness: w,
                        color: gs.stroke,
                    });
                }
            }
        }
        if fill {
            for &(x0, y0, x1, y1) in rects.iter() {
                let (xa, ya) = to_page((x0.min(x1), y0.min(y1)));
                let (xb, yb) = to_page((x0.max(x1), y0.max(y1)));
                let h = yb - ya;
                rules.push(Rule {
                    page,
                    x1: xa,
                    y1: tidy(ya + h / 2.0),
                    x2: xb,
                    y2: tidy(ya + h / 2.0),
                    thickness: tidy(h.abs()),
                    color: gs.fill,
                });
            }
        }
        path.clear();
        rects.clear();
    };

    // A closed four-sided axis-aligned subpath, as Typst draws a filled box.
    let as_rect = |sub: &[(f64, f64)]| -> Option<(f64, f64, f64, f64)> {
        let pts: Vec<(f64, f64)> = sub.to_vec();
        if !(pts.len() == 4 || pts.len() == 5) {
            return None;
        }
        let xs: Vec<f64> = pts.iter().map(|p| p.0).collect();
        let ys: Vec<f64> = pts.iter().map(|p| p.1).collect();
        let (x0, x1) = (
            xs.iter().cloned().fold(f64::MAX, f64::min),
            xs.iter().cloned().fold(f64::MIN, f64::max),
        );
        let (y0, y1) = (
            ys.iter().cloned().fold(f64::MAX, f64::min),
            ys.iter().cloned().fold(f64::MIN, f64::max),
        );
        let on_edge = pts.iter().all(|(x, y)| {
            ((x - x0).abs() < 0.01 || (x - x1).abs() < 0.01)
                && ((y - y0).abs() < 0.01 || (y - y1).abs() < 0.01)
        });
        on_edge.then_some((x0, y0, x1, y1))
    };

    for tok in toks {
        match tok {
            Tok::DictOpen => {
                dict_depth += 1;
                continue;
            }
            Tok::DictClose => {
                dict_depth = dict_depth.saturating_sub(1);
                continue;
            }
            _ if dict_depth > 0 => continue,
            Tok::ArrOpen => {
                in_array += 1;
                operands.push(Tok::ArrOpen);
                continue;
            }
            Tok::ArrClose => {
                in_array = in_array.saturating_sub(1);
                operands.push(Tok::ArrClose);
                continue;
            }
            Tok::Op(ref op) if in_array == 0 => {
                let ops = std::mem::take(&mut operands);
                let n = nums(&ops);
                match op.as_str() {
                    "q" => saved.push(gs),
                    "Q" => {
                        if let Some(g) = saved.pop() {
                            gs = g;
                        }
                    }
                    "cm" => {
                        if let [a, b, c, d, e, f] = n[n.len().saturating_sub(6)..] {
                            gs.ctm = M([a, b, c, d, e, f]).then(gs.ctm);
                        }
                    }
                    "w" => {
                        if let Some(v) = n.last() {
                            gs.width = *v;
                        }
                    }
                    "RG" | "G" | "K" | "SC" | "SCN" => {
                        if let Some(c) = colour(&n) {
                            gs.stroke = c;
                        }
                    }
                    "rg" | "g" | "k" | "sc" | "scn" => {
                        if let Some(c) = colour(&n) {
                            gs.fill = c;
                        }
                    }
                    "BT" => {
                        tm = M::ID;
                        tlm = M::ID;
                    }
                    "Tf" => {
                        if let (Some(Tok::Name(name)), Some(s)) =
                            (ops.iter().find(|t| matches!(t, Tok::Name(_))), n.last())
                        {
                            size = *s;
                            face = fonts.get(name.as_str()).unwrap_or(&empty);
                        }
                    }
                    "TL" => {
                        if let Some(v) = n.last() {
                            leading = *v;
                        }
                    }
                    "Td" | "TD" => {
                        if let [tx, ty] = n[n.len().saturating_sub(2)..] {
                            if op == "TD" {
                                leading = -ty;
                            }
                            tlm = M::translate(tx, ty).then(tlm);
                            tm = tlm;
                        }
                    }
                    "T*" => {
                        tlm = M::translate(0.0, -leading).then(tlm);
                        tm = tlm;
                    }
                    "Tm" => {
                        if let [a, b, c, d, e, f] = n[n.len().saturating_sub(6)..] {
                            tlm = M([a, b, c, d, e, f]);
                            tm = tlm;
                        }
                    }
                    "Tj" | "TJ" | "'" | "\"" => {
                        if op == "'" || op == "\"" {
                            tlm = M::translate(0.0, -leading).then(tlm);
                            tm = tlm;
                        }
                        // `"` carries two spacing numbers before its string.
                        let items: Vec<Tok> = ops
                            .into_iter()
                            .filter(|t| match t {
                                Tok::Str(_) => true,
                                Tok::Num(_) => op != "\"",
                                _ => false,
                            })
                            .collect();
                        show(items, tm, &gs, face, size);
                    }
                    "m" => {
                        if let [x, y] = n[n.len().saturating_sub(2)..] {
                            path.push(vec![gs.ctm.apply(x, y)]);
                        }
                    }
                    "l" => {
                        if let [x, y] = n[n.len().saturating_sub(2)..] {
                            let p = gs.ctm.apply(x, y);
                            match path.last_mut() {
                                Some(sub) => sub.push(p),
                                None => path.push(vec![p]),
                            }
                        }
                    }
                    "c" | "v" | "y" => {
                        // A curve: keep its end, so a rule drawn with one is
                        // still a line from start to end.
                        if let [x, y] = n[n.len().saturating_sub(2)..] {
                            let p = gs.ctm.apply(x, y);
                            if let Some(sub) = path.last_mut() {
                                sub.push(p);
                            }
                        }
                    }
                    "h" => {
                        if let Some(sub) = path.last_mut() {
                            if let Some(first) = sub.first().copied() {
                                sub.push(first);
                            }
                        }
                    }
                    "re" => {
                        if let [x, y, w, h] = n[n.len().saturating_sub(4)..] {
                            let a = gs.ctm.apply(x, y);
                            let b = gs.ctm.apply(x + w, y);
                            let c = gs.ctm.apply(x + w, y + h);
                            let d = gs.ctm.apply(x, y + h);
                            path.push(vec![a, b, c, d, a]);
                            rects.push((a.0.min(c.0), a.1.min(c.1), a.0.max(c.0), a.1.max(c.1)));
                        }
                    }
                    "S" | "s" => {
                        if op == "s" {
                            if let Some(sub) = path.last_mut() {
                                if let Some(first) = sub.first().copied() {
                                    sub.push(first);
                                }
                            }
                        }
                        rects.clear();
                        paint(&mut path, &mut rects, &gs, true, false, rules);
                    }
                    "f" | "F" | "f*" => {
                        if rects.is_empty() {
                            for sub in &path {
                                if let Some(r) = as_rect(sub) {
                                    rects.push(r);
                                }
                            }
                        }
                        paint(&mut path, &mut rects, &gs, false, true, rules);
                    }
                    "B" | "B*" | "b" | "b*" => {
                        if rects.is_empty() {
                            for sub in &path {
                                if let Some(r) = as_rect(sub) {
                                    rects.push(r);
                                }
                            }
                        }
                        paint(&mut path, &mut rects, &gs, true, true, rules);
                    }
                    "n" => {
                        path.clear();
                        rects.clear();
                    }
                    _ => {}
                }
                continue;
            }
            other => operands.push(other),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn face(wide: bool) -> BTreeMap<String, Face> {
        let mut map = BTreeMap::new();
        for (i, c) in "Johnab".chars().enumerate() {
            map.insert(i as u32 + 1, c.to_string());
        }
        map.insert(7, " ".to_string());
        let mut out = BTreeMap::new();
        out.insert(
            "f0".to_owned(),
            Face {
                map,
                name: "DejaVuSerif".to_owned(),
                wide,
                widths: BTreeMap::new(),
                default_width: 0.0,
            },
        );
        out
    }

    #[test]
    fn sile_and_typst_runs_land_in_the_same_frame() {
        let (mut sile, mut typst) = (Vec::new(), Vec::new());
        let mut rules = Vec::new();
        // SILE: the page translated by its height, then text by Td.
        interpret(
            b"q 1 0 0 1 0 648 cm BT /f0 9.2 Tf 72 -100 Td[<00010002>]TJ ET Q",
            &face(true),
            1,
            648.0,
            &mut sile,
            &mut rules,
        );
        // Typst: each run flipped into place, a literal string of 2-byte codes,
        // inside marked content.
        interpret(
            b"/Span<</MCID 0>>BDC q 1 0 0 -1 72 548 cm/c0 cs 0 scn BT/f0 9.2 Tf 1 0 0 -1 0 0 Tm[(\\000\\001\\000\\002)]TJ ET Q EMC",
            &face(true),
            1,
            648.0,
            &mut typst,
            &mut rules,
        );
        assert_eq!(sile.len(), 1);
        assert_eq!(typst.len(), 1);
        assert_eq!((sile[0].x, sile[0].y, sile[0].size), (72.0, -100.0, 9.2));
        assert_eq!((typst[0].x, typst[0].y, typst[0].size), (72.0, -100.0, 9.2));
        assert_eq!(typst[0].text, "Jo");
    }

    #[test]
    fn a_stroked_path_is_a_rule_per_segment_in_page_frame() {
        let mut marks = Vec::new();
        let mut rules = Vec::new();
        interpret(
            b"q 1 0 0 -1 0 648 cm 0.5 w 0 0 1 RG 10 20 m 110 20 l S Q",
            &face(true),
            1,
            648.0,
            &mut marks,
            &mut rules,
        );
        assert_eq!(rules.len(), 1);
        let r = &rules[0];
        assert_eq!((r.x1, r.y1, r.x2, r.y2), (10.0, -20.0, 110.0, -20.0));
        assert_eq!(r.thickness, 0.5);
        assert_eq!(r.color, (0.0, 0.0, 1.0));
    }
}
