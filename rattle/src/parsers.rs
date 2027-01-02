//! Pure text parsers shared by detection and reporting.
//!
//! These functions never inspect the host. They are kept separate from the
//! process adapter so their behavior can be tested on every Rattle target.

pub fn first_line(text: &str) -> String {
    let line = match text.split_once('\n') {
        Some((line, _)) => line,
        None => text,
    };
    line.trim_end_matches('\r').to_string()
}

pub fn last_meaningful_line(text: &str) -> String {
    let mut result = String::new();
    for line in text.lines() {
        let clean = line.trim();
        if !clean.is_empty() {
            result = clean.to_string();
        }
    }
    result
}

fn is_digit(byte: u8) -> bool {
    byte >= b'0' && byte <= b'9'
}

/// Return the first dotted numeric token, with at most three numeric
/// components. This is the native equivalent of AIup's version grep, but it
/// does not include trailing dots or a trailing `.windows` component.
pub fn find_version(text: &str) -> Option<String> {
    let bytes = text.as_bytes();
    let mut index = 0;
    while index < bytes.len() {
        if !is_digit(bytes[index]) {
            index += 1;
            continue;
        }

        let start = index;
        while index < bytes.len() && is_digit(bytes[index]) {
            index += 1;
        }
        if index + 1 >= bytes.len()
            || bytes[index] != b'.'
            || !is_digit(bytes[index + 1])
        {
            continue;
        }

        index += 1;
        while index < bytes.len() && is_digit(bytes[index]) {
            index += 1;
        }
        let mut end = index;
        if index + 1 < bytes.len()
            && bytes[index] == b'.'
            && is_digit(bytes[index + 1])
        {
            index += 1;
            while index < bytes.len() && is_digit(bytes[index]) {
                index += 1;
            }
            end = index;
        }
        return Some(text[start..end].to_string());
    }
    None
}

pub fn contains_ci(text: &str, needle: &str) -> bool {
    let folded_needle = needle.to_ascii_lowercase();
    text.to_ascii_lowercase().contains(folded_needle.as_str())
}

pub fn split_debian_revision(text: &str) -> String {
    match text.split_once('-') {
        Some((main, _)) => main.to_string(),
        None => text.to_string(),
    }
}

/// Summarize a package-manager list without changing the meaning of empty or
/// missing output. Scoped npm names are handled correctly: the last `@` is a
/// version separator only when it is not the first character.
pub fn summarize_list_items(raw: &str, noun: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return "none".to_string();
    }
    if trimmed == "none" || trimmed == "not installed" {
        return trimmed.to_string();
    }
    let items: Vec<&str> = trimmed.split_whitespace().collect();
    if items.len() == 1 && noun == "tool" {
        if let Some(at) = items[0].rfind('@') {
            if at > 0 {
                return items[0][..at].to_string();
            }
        }
        return items[0].to_string();
    }
    format!("{} {}(s)", items.len(), noun)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn line_helpers_handle_crlf_and_blank_lines() {
        assert_eq!(first_line("hello\r\nsecond"), "hello");
        assert_eq!(first_line("single"), "single");
        assert_eq!(last_meaningful_line("first\nsecond\n\n  \n"), "second");
        assert_eq!(last_meaningful_line("only"), "only");
    }

    #[test]
    fn version_scan_stops_before_non_version_suffixes() {
        assert_eq!(find_version("git version 2.43.0.windows.1"), Some("2.43.0".to_string()));
        assert_eq!(find_version("v1.2.3"), Some("1.2.3".to_string()));
        assert_eq!(find_version("version 410"), None);
        assert_eq!(find_version(""), None);
        assert_eq!(find_version("1..2"), None);
    }

    #[test]
    fn ascii_case_and_debian_revision_helpers_work() {
        assert!(contains_ci("OpenCode Desktop", "DESKTOP"));
        assert!(!contains_ci("OpenCode Desktop", "zed"));
        assert_eq!(split_debian_revision("1.2.3-1ubuntu1"), "1.2.3");
        assert_eq!(split_debian_revision("2.0+dfsg-1"), "2.0+dfsg");
    }

    #[test]
    fn list_summaries_keep_missing_values_and_handle_scoped_names() {
        assert_eq!(summarize_list_items("", "package"), "none");
        assert_eq!(summarize_list_items("not installed", "package"), "not installed");
        assert_eq!(summarize_list_items("a b c", "package"), "3 package(s)");
        assert_eq!(summarize_list_items("graphifyy@3.4.1", "tool"), "graphifyy");
        assert_eq!(summarize_list_items("@scope/pkg@1.2.3", "tool"), "@scope/pkg");
        assert_eq!(summarize_list_items("@scope/pkg", "tool"), "@scope/pkg");
    }
}
