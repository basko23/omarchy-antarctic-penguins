//! Antarctic Penguins news helper.
//!
//! Fetches a fixed Google News RSS feed with `curl` and prints the first three
//! headlines as a JSON array of `{ "title", "source" }` objects. The feed text
//! is untrusted input: it is decoded, sanitized, length-capped, and emitted as
//! JSON so the QML side can render it with `Text.PlainText`.

use std::env;
use std::io::Read;
use std::process::{Command, Stdio};

const NEWS_URL_PREFIX: &str = "https://news.google.com/rss/search?";
const MAX_URL_LEN: usize = 512;
const MAX_XML_BYTES: usize = 300_000;
const MAX_ITEMS: usize = 3;
const MAX_TITLE_CHARS: usize = 120;
const MAX_SOURCE_CHARS: usize = 40;

#[derive(Debug, Clone, PartialEq, Eq)]
struct NewsItem {
    title: String,
    source: String,
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 2 {
        eprintln!("usage: antarctic-penguins-helper <https://news.google.com/rss/search?...>");
        std::process::exit(2);
    }
    let url = &args[1];
    if !url.starts_with(NEWS_URL_PREFIX) || url.len() > MAX_URL_LEN {
        eprintln!("unsupported feed URL");
        std::process::exit(2);
    }
    match run(url) {
        Ok(json) => {
            println!("{}", json);
        }
        Err(message) => {
            eprintln!("{}", message);
            std::process::exit(1);
        }
    }
}

fn run(url: &str) -> Result<String, String> {
    let xml = fetch_xml(url)?;
    let items = parse_news(&xml, MAX_ITEMS);
    Ok(render_json(&items))
}

fn fetch_xml(url: &str) -> Result<String, String> {
    let mut child = Command::new("curl")
        .args([
            "-fs",
            "--compressed",
            "--max-time",
            "12",
            "--max-filesize",
            "300000",
            url,
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("failed to start curl: {}", e))?;

    let mut buf = Vec::new();
    if let Some(stdout) = child.stdout.take() {
        let mut limited = stdout.take((MAX_XML_BYTES as u64) + 1);
        limited
            .read_to_end(&mut buf)
            .map_err(|e| format!("failed to read curl output: {}", e))?;
    }
    if buf.len() > MAX_XML_BYTES {
        let _ = child.kill();
        let _ = child.wait();
        return Err("feed response is too large".into());
    }
    let status = child
        .wait()
        .map_err(|e| format!("failed to wait for curl: {}", e))?;
    if !status.success() {
        return Err(format!("curl failed with {}", status));
    }
    Ok(String::from_utf8_lossy(&buf).into_owned())
}

/// Parse an RSS document into at most `limit` (clamped to 1..=10) entries.
fn parse_news(xml: &str, limit: usize) -> Vec<NewsItem> {
    let max = limit.clamp(1, 10);
    let mut items = Vec::new();
    if xml.is_empty() || xml.len() > MAX_XML_BYTES {
        return items;
    }
    let mut rest = xml;
    while items.len() < max {
        let Some(open) = rest.find("<item>") else {
            break;
        };
        let after_open = &rest[open + "<item>".len()..];
        let Some(close) = after_open.find("</item>") else {
            break;
        };
        let body = &after_open[..close];
        rest = &after_open[close + "</item>".len()..];

        let Some(raw_title) = extract_tag(body, "title") else {
            continue;
        };
        let decoded = decode_xml(&raw_title);
        if decoded.is_empty() {
            continue;
        }
        let (raw_title, raw_source) = split_source(decoded);
        let title = truncate_chars(&raw_title, MAX_TITLE_CHARS);
        if title.is_empty() {
            continue;
        }
        let source = truncate_chars(&raw_source, MAX_SOURCE_CHARS);
        items.push(NewsItem { title, source });
    }
    items
}

fn extract_tag(body: &str, tag: &str) -> Option<String> {
    let open = format!("<{}>", tag);
    let close = format!("</{}>", tag);
    let start = body.find(&open)? + open.len();
    let rest = &body[start..];
    let end = rest.find(&close)?;
    Some(rest[..end].to_string())
}

/// Split "Headline - Source" the way the widget displays it: the separator is
/// the last " - ", and only when the headline part is longer than 12 chars.
fn split_source(title: String) -> (String, String) {
    if let Some(index) = title.rfind(" - ") {
        let headline = &title[..index];
        if headline.chars().count() > 12 {
            let source = title[index + 3..].trim().to_string();
            let headline = headline.trim().to_string();
            return (headline, source);
        }
    }
    (title.trim().to_string(), String::new())
}

fn truncate_chars(value: &str, max_chars: usize) -> String {
    value.chars().take(max_chars).collect()
}

fn decode_xml(raw: &str) -> String {
    let source = raw.replace("<![CDATA[", "").replace("]]>", "");
    let mut out = String::with_capacity(source.len());
    let bytes = source.as_bytes();
    let mut i = 0;
    while i < source.len() {
        if bytes[i] == b'&' {
            if let Some(rel) = source[i..].find(';') {
                if rel > 1 && rel <= 12 {
                    let entity = &source[i + 1..i + rel];
                    if let Some(decoded) = decode_entity(entity) {
                        if let Some(ch) = decoded {
                            out.push(ch);
                        }
                        i += rel + 1;
                        continue;
                    }
                }
            }
        }
        let ch = source[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    let sanitized: String = out
        .chars()
        .map(|ch| {
            let code = ch as u32;
            if code < 0x20 || code == 0x7f {
                ' '
            } else {
                ch
            }
        })
        .collect();
    sanitized.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// `Some(Some(ch))` for a valid named or numeric entity, `Some(None)` for a
/// numeric entity with an invalid code point (consumed, emits nothing), and
/// `None` for an unknown entity (kept literally).
fn decode_entity(entity: &str) -> Option<Option<char>> {
    match entity {
        "quot" => Some(Some('"')),
        "apos" => Some(Some('\'')),
        "lt" => Some(Some('<')),
        "gt" => Some(Some('>')),
        "amp" => Some(Some('&')),
        _ => {
            if let Some(hex) = entity.strip_prefix("#x").or_else(|| entity.strip_prefix("#X")) {
                return Some(u32::from_str_radix(hex, 16).ok().and_then(char::from_u32));
            }
            if let Some(dec) = entity.strip_prefix('#') {
                return Some(dec.parse::<u32>().ok().and_then(char::from_u32));
            }
            None
        }
    }
}

fn render_json(items: &[NewsItem]) -> String {
    let mut out = String::from("[");
    for (index, item) in items.iter().enumerate() {
        if index > 0 {
            out.push(',');
        }
        out.push_str("{\"title\":");
        push_json_string(&mut out, &item.title);
        out.push_str(",\"source\":");
        push_json_string(&mut out, &item.source);
        out.push('}');
    }
    out.push(']');
    out
}

fn push_json_string(out: &mut String, value: &str) {
    out.push('"');
    for ch in value.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            '\u{08}' => out.push_str("\\b"),
            '\u{0c}' => out.push_str("\\f"),
            ch if (ch as u32) < 0x20 => {
                out.push_str(&format!("\\u{:04x}", ch as u32));
            }
            ch => out.push(ch),
        }
    }
    out.push('"');
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_real_feed_shape_and_limits_to_three() {
        let xml = "<rss><channel>\
            <item><title>First headline here - Source One</title></item>\
            <item><title>Second headline here - Source Two</title></item>\
            <item><title>Third headline here - Source Three</title></item>\
            <item><title>Fourth headline here - Skipped</title></item>\
            </channel></rss>";
        let items = parse_news(xml, 3);
        assert_eq!(items.len(), 3);
        assert_eq!(items[0].title, "First headline here");
        assert_eq!(items[0].source, "Source One");
        assert_eq!(items[2].source, "Source Three");
    }

    #[test]
    fn keeps_markup_shaped_titles_literal_and_escapes_json() {
        let xml = "<item><title>&lt;img src=x onerror=alert(1)&gt; &amp; &quot;quote&quot; &#39;apos&#39; - &lt;b&gt;Evil&lt;/b&gt;</title></item>";
        let items = parse_news(xml, 3);
        assert_eq!(items.len(), 1);
        assert_eq!(
            items[0].title,
            "<img src=x onerror=alert(1)> & \"quote\" 'apos'"
        );
        assert_eq!(items[0].source, "<b>Evil</b>");
        let json = render_json(&items);
        assert_eq!(
            json,
            "[{\"title\":\"<img src=x onerror=alert(1)> & \\\"quote\\\" 'apos'\",\"source\":\"<b>Evil</b>\"}]"
        );
        let escaped = NewsItem {
            title: "a\\b\"c\nd\te\u{1}".into(),
            source: "src".into(),
        };
        assert_eq!(
            render_json(&[escaped]),
            "[{\"title\":\"a\\\\b\\\"c\\nd\\te\\u0001\",\"source\":\"src\"}]"
        );
    }

    #[test]
    fn supports_cdata_and_unknown_entities() {
        let xml = "<item><title><![CDATA[CDATA headline &amp; more - Source]]></title></item>\
                   <item><title>Fish &amp; chips &unknown; - Pub</title></item>";
        let items = parse_news(xml, 3);
        assert_eq!(items[0].title, "CDATA headline & more");
        assert_eq!(items[0].source, "Source");
        assert_eq!(items[1].title, "Fish & chips &unknown;");
        assert_eq!(items[1].source, "Pub");
    }

    #[test]
    fn handles_no_source_and_short_separator() {
        let xml = "<item><title>No source here</title></item>\
                   <item><title>Short - Src</title></item>";
        let items = parse_news(xml, 3);
        assert_eq!(items[0].title, "No source here");
        assert_eq!(items[0].source, "");
        // "Short" is not longer than 12 chars, so it stays one headline.
        assert_eq!(items[1].title, "Short - Src");
        assert_eq!(items[1].source, "");
    }

    #[test]
    fn sanitizes_controls_and_numeric_entities() {
        assert_eq!(decode_xml("&#0;&#x110000;ok\u{1}\u{7f}   fine"), "ok fine");
        assert_eq!(decode_xml("A&#10;B&#x9;C"), "A B C");
        assert_eq!(decode_xml("&quot;x&quot; &#39;y&#39;"), "\"x\" 'y'");
    }

    #[test]
    fn rejects_empty_malformed_and_oversized_input() {
        assert!(parse_news("", 3).is_empty());
        assert!(parse_news("<item></item>", 3).is_empty());
        assert!(parse_news("<item><title>   </title></item>", 3).is_empty());
        let mut huge = "x".repeat(MAX_XML_BYTES + 1);
        huge.push_str("<item><title>Late - Src</title></item>");
        assert!(parse_news(&huge, 3).is_empty());
    }

    #[test]
    fn caps_title_and_source_by_characters() {
        let long_title = "я".repeat(150);
        let long_source = "и".repeat(60);
        let xml = format!(
            "<item><title>{} - {}</title></item>",
            long_title, long_source
        );
        let items = parse_news(&xml, 3);
        assert_eq!(items[0].title.chars().count(), MAX_TITLE_CHARS);
        assert_eq!(items[0].source.chars().count(), MAX_SOURCE_CHARS);
        assert!(items[0].title.chars().all(|c| c == 'я'));
    }

    #[test]
    fn clamps_limit() {
        let xml = "<item><title>One headline here - A</title></item>\
                   <item><title>Two headline here - B</title></item>";
        assert_eq!(parse_news(xml, 0).len(), 1);
        assert_eq!(parse_news(xml, 100).len(), 2);
    }
}
