//! Print what the test kit reads off a PDF: one line per baseline, then the
//! rules. A debugging aid for the PDF assertions.
//!
//!   cargo run -p biblecompose-testkit --example pdflines -- <file.pdf> [page]

use biblecompose_testkit::pdf::Pdf;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let raw = std::fs::read(&args[1]).expect("read the PDF");
    let only: Option<usize> = args.get(2).and_then(|p| p.parse().ok());
    for l in Pdf::lines(&raw) {
        if only.is_some_and(|p| p != l.page) {
            continue;
        }
        let xs: Vec<String> = l.marks.iter().map(|m| format!("{:.1}", m.x)).collect();
        println!(
            "p{} y={:.2} x0={:.2} sizes={:?} faces={:?} {:?}  [{}]",
            l.page,
            l.y,
            l.left(),
            l.sizes(),
            l.faces(),
            l.text(),
            xs.join(",")
        );
    }
    for r in Pdf::rules(&raw) {
        if only.is_some_and(|p| p != r.page) {
            continue;
        }
        println!(
            "rule p{} ({:.2},{:.2})-({:.2},{:.2}) w={:.2} {:?}",
            r.page, r.x1, r.y1, r.x2, r.y2, r.thickness, r.color
        );
    }
}
