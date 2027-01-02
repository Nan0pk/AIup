//! Version parsing and comparison without Python, jq, or integer overflow.
//!
//! Numeric runs are kept as normalized decimal strings. Comparing their
//! lengths and then their digits gives the same ordering as arbitrary-size
//! integers, including versions with very large components.

use std::cmp::Ordering;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Version {
    pub parts: Vec<String>,
    pub pre: String,
    pub stable: bool,
}

impl Version {
    pub fn parse(text: &str) -> Self {
        let trimmed = text.trim();
        let bare = if let Some(rest) = trimmed.strip_prefix('v') {
            rest
        } else if let Some(rest) = trimmed.strip_prefix('V') {
            rest
        } else {
            trimmed
        };

        let (main, pre) = match bare.split_once('-') {
            Some((main, pre)) => (main, pre),
            None => (bare, ""),
        };
        let stable = pre.is_empty();
        Version {
            parts: digit_runs(main),
            pre: pre.to_string(),
            stable,
        }
    }
}

fn normalize_number(digits: &str) -> String {
    let normalized = digits.trim_start_matches('0');
    if normalized.is_empty() {
        "0".to_string()
    } else {
        normalized.to_string()
    }
}

fn digit_runs(text: &str) -> Vec<String> {
    let mut parts = Vec::new();
    let mut current = String::new();
    for character in text.chars() {
        if character.is_ascii_digit() {
            current.push(character);
        } else if !current.is_empty() {
            parts.push(normalize_number(&current));
            current.clear();
        }
    }
    if !current.is_empty() {
        parts.push(normalize_number(&current));
    }
    parts
}

fn part_at(parts: &[String], index: usize) -> &str {
    match parts.get(index) {
        Some(part) => part.as_str(),
        None => "0",
    }
}

/// Compare two normalized, non-negative decimal components without parsing
/// them into a fixed-width integer.
fn compare_number(left: &str, right: &str) -> Ordering {
    if left.len() < right.len() {
        Ordering::Less
    } else if left.len() > right.len() {
        Ordering::Greater
    } else {
        left.cmp(right)
    }
}

/// Compare numeric components from left to right, treating missing components
/// as zero. A stable release sorts above its prerelease; prerelease tags use
/// lexical ordering, matching AIup's existing comparator.
pub fn compare(left: &Version, right: &Version) -> Ordering {
    let width = if left.parts.len() > right.parts.len() {
        left.parts.len()
    } else {
        right.parts.len()
    };

    for index in 0..width {
        let ordering = compare_number(part_at(&left.parts, index), part_at(&right.parts, index));
        match ordering {
            Ordering::Equal => {}
            _ => return ordering,
        }
    }

    if left.stable != right.stable {
        return if left.stable { Ordering::Greater } else { Ordering::Less };
    }
    left.pre.cmp(&right.pre)
}

pub fn is_version_gt(candidate: &str, current: &str) -> bool {
    match compare(&Version::parse(candidate), &Version::parse(current)) {
        Ordering::Greater => true,
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn numeric_components_order_left_to_right() {
        assert!(is_version_gt("1.2.3", "1.2.2"));
        assert!(is_version_gt("1.3.0", "1.2.9"));
        assert!(is_version_gt("2.0.0", "1.99.99"));
        assert!(!is_version_gt("1.2.2", "1.2.3"));
        assert!(!is_version_gt("1.2.3", "1.2.3"));
    }

    #[test]
    fn missing_components_are_zero() {
        assert!(is_version_gt("1.2.3", "1.2"));
        assert!(!is_version_gt("1.2", "1.2.0"));
        assert!(!is_version_gt("1.2.0", "1.2"));
    }

    #[test]
    fn stable_sorts_above_prerelease() {
        assert!(is_version_gt("1.2.3", "1.2.3-beta"));
        assert!(is_version_gt("1.2.3", "1.2.3-rc.1"));
        assert!(!is_version_gt("1.2.3-beta", "1.2.3"));
        assert!(is_version_gt("1.2.4-beta", "1.2.3"));
    }

    #[test]
    fn prerelease_tags_compare_as_text() {
        assert!(is_version_gt("1.2.3-rc.2", "1.2.3-rc.1"));
        assert!(is_version_gt("1.2.3-beta", "1.2.3-alpha"));
        assert!(!is_version_gt("1.2.3-alpha", "1.2.3-beta"));
    }

    #[test]
    fn leading_v_and_whitespace_are_ignored_once() {
        assert!(is_version_gt("v1.2.3", "1.2.2"));
        assert!(is_version_gt(" 1.2.3 ", "V1.2.2"));
        assert!(!is_version_gt("v1.2.3", "v1.2.3"));
        assert_eq!(Version::parse("vv1.0").parts, vec!["1".to_string(), "0".to_string()]);
    }

    #[test]
    fn digit_runs_and_prerelease_are_parsed() {
        let version = Version::parse("1.2a3-beta.1");
        assert_eq!(version.parts, vec!["1".to_string(), "2".to_string(), "3".to_string()]);
        assert_eq!(version.pre, "beta.1");
        assert!(!version.stable);
        assert!(Version::parse("1.2.3").stable);
    }

    #[test]
    fn large_components_do_not_overflow() {
        assert!(is_version_gt(
            "999999999999999999999999.0",
            "999999999999999999999998.99"
        ));
        assert!(!is_version_gt("0001.2", "1.2"));
    }
}
