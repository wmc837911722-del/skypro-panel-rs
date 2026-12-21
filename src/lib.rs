//! Presentation-only decisions shared by desktop preferences and the Swift UI.
//! No process, device, application-control or network APIs.
use std::cmp::Ordering;
use unicode_segmentation::UnicodeSegmentation;

fn language_prefix(tag: &[u8]) -> Option<&'static str> {
    let head = tag.get(..2)?;
    if head.eq_ignore_ascii_case(b"zh") {
        Some("zh")
    } else if head.eq_ignore_ascii_case(b"en") {
        Some("en")
    } else {
        None
    }
}

pub fn resolve_language(setting: &str, preferred: &[&str]) -> &'static str {
    match setting {
        "zh" => "zh",
        "en" => "en",
        _ => preferred
            .iter()
            .find_map(|s| language_prefix(s.as_bytes()))
            .unwrap_or("en"),
    }
}

pub fn trim_version(input: &str) -> &str {
    input.trim_matches(|c: char| c.is_whitespace() || c == '\u{200b}')
}

// The Swift bridge accepts ASCII only and retains the host grapheme parser.
// Keep Unicode tables out of this call graph so the linker can discard them.
fn ascii_normalized(input: &str) -> &str {
    let text = input.trim_matches(|c: char| matches!(c, '\t'..='\r' | ' '));
    let text = text.strip_prefix(['v', 'V']).unwrap_or(text);
    text.split_once('-').map_or(text, |(base, _)| base)
}

fn ascii_parts(version: &str) -> impl Iterator<Item = i64> + '_ {
    ascii_normalized(version)
        .split('.')
        .filter(|s| !s.is_empty())
        .map(|s| s.parse::<i64>().unwrap_or_default())
}

// Skip empty parts and count invalid or oversized numbers as zero.
pub fn normalized(input: &str) -> &str {
    let text = trim_version(input);
    if text.is_ascii() {
        return ascii_normalized(text);
    }
    // Match Character boundaries used by Swift, including combining marks.
    let text = match text.graphemes(true).next() {
        Some("v" | "V") => &text[1..],
        _ => text,
    };
    text.grapheme_indices(true)
        .find(|(_, g)| *g == "-")
        .map_or(text, |(i, _)| &text[..i])
}

fn parts(version: &str) -> impl Iterator<Item = i64> + '_ {
    let mut tail = normalized(version);
    let ascii = tail.is_ascii();
    std::iter::from_fn(move || {
        while !tail.is_empty() {
            let end = if ascii {
                tail.find('.')
            } else {
                tail.grapheme_indices(true)
                    .find(|(_, g)| *g == ".")
                    .map(|(i, _)| i)
            };
            let part = if let Some(at) = end {
                let prefix = &tail[..at];
                tail = &tail[at + 1..];
                prefix
            } else {
                std::mem::take(&mut tail)
            };
            if !part.is_empty() {
                return Some(part.parse::<i64>().unwrap_or_default());
            }
        }
        None
    })
}

pub fn is_newer(remote: &str, local: &str) -> bool {
    if remote.is_ascii() && local.is_ascii() {
        return newer_parts(ascii_parts(remote), ascii_parts(local));
    }
    newer_parts(parts(remote), parts(local))
}

fn newer_parts(mut a: impl Iterator<Item = i64>, mut b: impl Iterator<Item = i64>) -> bool {
    loop {
        let (x, y) = (a.next(), b.next());
        if x.is_none() && y.is_none() {
            return false;
        }
        match x.unwrap_or_default().cmp(&y.unwrap_or_default()) {
            Ordering::Less => return false,
            Ordering::Greater => return true,
            Ordering::Equal => {}
        }
    }
}

#[cfg(target_os = "macos")]
mod swift;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preferred_order_and_user_choice() {
        assert_eq!(resolve_language("auto", &["fr", "EN-GB", "zh"]), "en");
        assert_eq!(resolve_language("auto", &["fr", "ZH-Hant", "en"]), "zh");
        assert_eq!(resolve_language("zh", &["en-US"]), "zh");
        assert_eq!(resolve_language("unknown", &[]), "en");
    }

    #[test]
    fn unicode_separators_follow_swift_characters() {
        assert_eq!(trim_version(" \u{200b}\t"), "");
        let mark = "\u{301}";
        let tag = format!("v0.7-{mark}rc");
        assert_eq!(normalized(&tag), &tag[1..]);
        assert!(is_newer("0.0.4", &tag));
        assert!(!is_newer(&format!("1.{mark}2.1"), "1.0.0"));
        assert_eq!(
            normalized(&format!("v{mark}1.5-测试")),
            format!("v{mark}1.5")
        );
        assert_eq!(normalized("  V1.0-测试 "), "1.0");
    }

    #[test]
    fn numeric_versions_match_app_rules() {
        assert!(is_newer(" \tV0.10-beta2\r", "v0.2.4"));
        assert!(is_newer(".1..2.", "1.1.100"));
        assert!(!is_newer("0.0.4.0.0", "V0.0.4"));
        assert!(!is_newer("1.X.2", "1.0.2"));
        assert!(is_newer("+1.9", "1.00002"));
        assert!(!is_newer("9223372036854775808.4", "1"));
        assert_eq!(normalized("  V1.0-rc1  "), "1.0");
        assert!(!is_newer("", ""));
    }
}
