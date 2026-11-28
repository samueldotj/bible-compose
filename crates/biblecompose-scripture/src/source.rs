//! Reading a Scripture file's bytes as text.
//!
//! USFM files arrive in whatever encoding the translation team's tools wrote.
//! Paratext writes UTF-8; Windows Notepad and Word's "Unicode text" write
//! UTF-16 LE with a byte-order mark; many tools add a UTF-8 BOM. Line endings
//! are CRLF from Windows, LF from everything else, and occasionally lone CR
//! from old Mac tooling. A file in any of these is the same text, and the
//! build has to see the same text whichever it was.
//!
//! Every place that reads a USFM file goes through [`read`], so discovery,
//! parsing and the second read that locates a stray character for a
//! diagnostic all agree on what line N column M is. Line numbers are
//! unaffected by the newline normalization (CRLF and CR each become one LF,
//! which is one line break in any editor), and the BOM is not a character an
//! editor shows, so columns on line 1 still match what the translator sees.

use std::io;

use camino::Utf8Path;

/// Read `path` and decode it with [`decode`].
pub fn read(path: &Utf8Path) -> io::Result<String> {
    let bytes = std::fs::read(path.as_std_path())?;
    decode(&bytes).map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))
}

/// Decode a Scripture file's bytes.
///
/// * UTF-16 LE or BE, detected from its byte-order mark.
/// * UTF-8, with or without a byte-order mark. The mark is removed.
/// * CRLF and lone CR line endings become LF.
///
/// Anything else is an error that says what was wrong, rather than a lossy
/// decode: a U+FFFD typeset into a Bible is worse than a refusal to build.
pub fn decode(bytes: &[u8]) -> Result<String, String> {
    let text = if let Some(rest) = bytes.strip_prefix(&[0xFF, 0xFE]) {
        utf16(rest, u16::from_le_bytes, "UTF-16 LE")?
    } else if let Some(rest) = bytes.strip_prefix(&[0xFE, 0xFF]) {
        utf16(rest, u16::from_be_bytes, "UTF-16 BE")?
    } else {
        let rest = bytes.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(bytes);
        match std::str::from_utf8(rest) {
            Ok(s) => s.to_owned(),
            Err(e) => {
                let at = e.valid_up_to();
                let line = rest[..at].iter().filter(|&&b| b == b'\n').count() + 1;
                return Err(format!(
                    "not valid UTF-8 at byte {at} (line {line}); save the file as UTF-8, \
                     or as UTF-16 with a byte-order mark"
                ));
            }
        }
    };
    Ok(normalize_newlines(text))
}

fn utf16(bytes: &[u8], unit: fn([u8; 2]) -> u16, name: &str) -> Result<String, String> {
    if bytes.len() % 2 != 0 {
        return Err(format!(
            "{name} file has an odd number of bytes, so it is cut short"
        ));
    }
    let units: Vec<u16> = bytes.chunks_exact(2).map(|c| unit([c[0], c[1]])).collect();
    String::from_utf16(&units).map_err(|_| format!("{name} file contains an unpaired surrogate"))
}

/// CRLF and lone CR to LF, without copying when there is nothing to change.
fn normalize_newlines(text: String) -> String {
    if !text.contains('\r') {
        return text;
    }
    let mut out = String::with_capacity(text.len());
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\r' {
            if chars.peek() == Some(&'\n') {
                chars.next();
            }
            out.push('\n');
        } else {
            out.push(c);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::decode;

    fn utf16le(s: &str) -> Vec<u8> {
        let mut out = vec![0xFF, 0xFE];
        out.extend(s.encode_utf16().flat_map(u16::to_le_bytes));
        out
    }

    fn utf16be(s: &str) -> Vec<u8> {
        let mut out = vec![0xFE, 0xFF];
        out.extend(s.encode_utf16().flat_map(u16::to_be_bytes));
        out
    }

    const WANT: &str = "\\id 1JN\n\\c 1\n\\v 1 જો શુરૂવાતુમ\n";

    #[test]
    fn utf16_le_with_crlf() {
        let bytes = utf16le("\\id 1JN\r\n\\c 1\r\n\\v 1 જો શુરૂવાતુમ\r\n");
        assert_eq!(decode(&bytes).unwrap(), WANT);
    }

    #[test]
    fn utf16_be_with_crlf() {
        let bytes = utf16be("\\id 1JN\r\n\\c 1\r\n\\v 1 જો શુરૂવાતુમ\r\n");
        assert_eq!(decode(&bytes).unwrap(), WANT);
    }

    #[test]
    fn utf8_with_bom_and_crlf() {
        let mut bytes = vec![0xEF, 0xBB, 0xBF];
        bytes.extend_from_slice("\\id 1JN\r\n\\c 1\r\n\\v 1 જો શુરૂવાતુમ\r\n".as_bytes());
        assert_eq!(decode(&bytes).unwrap(), WANT);
    }

    #[test]
    fn plain_utf8_is_unchanged() {
        assert_eq!(decode(WANT.as_bytes()).unwrap(), WANT);
    }

    #[test]
    fn lone_cr_is_a_line_break() {
        assert_eq!(
            decode(b"\\id MAT\r\\c 1\r\r\\p").unwrap(),
            "\\id MAT\n\\c 1\n\n\\p"
        );
    }

    #[test]
    fn line_count_is_the_same_as_an_editor_sees() {
        let crlf = "a\r\nb\r\n\r\nc";
        assert_eq!(decode(&utf16le(crlf)).unwrap().lines().count(), 4);
    }

    #[test]
    fn bad_bytes_are_refused_not_guessed() {
        assert!(decode(b"\\id MAT\n\xFF\xFF")
            .unwrap_err()
            .contains("line 2"));
        assert!(decode(&[0xFF, 0xFE, 0x5C]).is_err());
    }
}
