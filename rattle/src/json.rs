//! Small JSON string encoder for the report renderer.
//!
//! Rattle currently has no JSON standard-library module and no package
//! manager. Keeping this encoder here avoids adding a foreign dependency to
//! the experimental crate.

pub fn push_string(output: &mut String, value: &str) {
    output.push('"');
    for character in value.chars() {
        match character {
            '"' => output.push_str("\\\""),
            '\\' => output.push_str("\\\\"),
            '\n' => output.push_str("\\n"),
            '\r' => output.push_str("\\r"),
            '\t' => output.push_str("\\t"),
            '\u{08}' => output.push_str("\\b"),
            '\u{0c}' => output.push_str("\\f"),
            c if (c as u32) < 0x20 => {
                output.push_str(&format!("\\u{:04x}", c as u32));
            }
            c => output.push(c),
        }
    }
    output.push('"');
}

pub fn string(value: &str) -> String {
    let mut output = String::new();
    push_string(&mut output, value);
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn escapes_json_control_characters() {
        assert_eq!(string("plain"), "\"plain\"");
        assert_eq!(string("a\"b\\c\n"), "\"a\\\"b\\\\c\\n\"");
        assert_eq!(string("\u{01}"), "\"\\u0001\"");
    }

    #[test]
    fn leaves_unicode_text_intact() {
        assert_eq!(string("Rawalpindi ✓"), "\"Rawalpindi ✓\"");
    }
}
