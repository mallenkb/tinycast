use std::collections::{HashMap, HashSet};

/// Most terms one capture adds.
pub const MAX_TERMS: usize = 24;
/// Shortest non-acronym token and the longest token, in characters.
const MIN_CHARS: usize = 3;
const MAX_CHARS: usize = 32;
/// Shortest and longest all-caps acronym kept: AI, UI, API, GPT, NVIDIA.
const MIN_ACRONYM_CHARS: usize = 2;
const MAX_ACRONYM_CHARS: usize = 6;
/// Common window words and log levels that are capitalized only because they
/// are labels.
const STOPLIST: [&str; 25] = [
    "Recent", "Sidebar", "Settings", "Search", "Home", "File", "Edit", "View", "Window", "Help",
    "New", "Open", "Save", "Close", "Share", "More", "Today", "INFO", "DEBUG", "ERROR", "WARN",
    "TODO", "FIXME", "NOTE", "TRACE",
];
/// Unit suffixes that make a digit token a measurement, not a name: 100ms,
/// 1080p, 30x.
const UNIT_SUFFIXES: [&str; 32] = [
    "fps", "khz", "mhz", "ghz", "px", "kb", "mb", "gb", "tb", "ms", "hz", "db", "kw", "cm", "mm",
    "km", "kg", "mg", "ml", "ns", "us", "ps", "s", "x", "p", "m", "g", "h", "w", "v", "k", "b",
];

/// Terms in `text` that look like names or technical terms, most frequent
/// first and then by tier and first appearance, each once, and never one in
/// `known` (case-insensitive).
#[cfg_attr(not(any(target_os = "macos", test)), allow(dead_code))]
pub(crate) fn extract(text: &str, known: &[String]) -> Vec<String> {
    use crate::dictation::short_terms::{is_known_short_tech_term, is_short_english_stopword};
    let known: HashSet<String> = known.iter().map(|term| term.to_lowercase()).collect();
    let mut candidates: Vec<Candidate> = Vec::new();
    let mut slots: HashMap<String, usize> = HashMap::new();
    for (index, token) in tokens(text).into_iter().enumerate() {
        let char_count = token.text.chars().count();
        let minimum = if acronym(token.text) {
            MIN_ACRONYM_CHARS
        } else {
            MIN_CHARS
        };
        if !(minimum..=MAX_CHARS).contains(&char_count)
            || is_stopword(token.text)
            || (char_count <= 4 && is_short_english_stopword(token.text))
        {
            continue;
        }
        let tier = if looks_like_a_term(&token) {
            0
        } else if is_known_short_tech_term(token.text) {
            1
        } else {
            continue;
        };
        let key = token.text.to_lowercase();
        if known.contains(&key) {
            continue;
        }
        match slots.get(&key) {
            Some(&slot) => {
                candidates[slot].count += 1;
                candidates[slot].tier = candidates[slot].tier.min(tier);
            }
            None => {
                slots.insert(key, candidates.len());
                candidates.push(Candidate {
                    term: token.text.into(),
                    count: 1,
                    tier,
                    first: index,
                });
            }
        }
    }
    candidates.sort_by(|left, right| {
        right
            .count
            .cmp(&left.count)
            .then(left.tier.cmp(&right.tier))
            .then(left.first.cmp(&right.first))
    });
    candidates
        .into_iter()
        .take(MAX_TERMS)
        .map(|candidate| candidate.term)
        .collect()
}

/// Strips schemes, queries, and directory paths from an `AXDocument` or
/// `AXFilename` attribute so only the final file basename remains.
#[cfg_attr(not(any(target_os = "macos", test)), allow(dead_code))]
pub(crate) fn document_basename(raw: &str) -> Option<String> {
    let without_tail = raw.split(['?', '#']).next().unwrap_or(raw).trim();
    if without_tail.is_empty() {
        return None;
    }
    let path_part = if without_tail
        .get(..7)
        .is_some_and(|pre| pre.eq_ignore_ascii_case("file://"))
    {
        let rest = &without_tail[7..];
        rest.find('/').map_or(rest, |slash| &rest[slash..])
    } else {
        without_tail
    };
    let segment = path_part
        .trim_end_matches(['/', '\\'])
        .rsplit(['/', '\\'])
        .next()?
        .trim();
    let decoded = percent_decode(segment)?;
    let cleaned = decoded.trim();
    if cleaned.is_empty()
        || matches!(cleaned, "." | "..")
        || cleaned.chars().count() > 128
        || !cleaned.chars().any(char::is_alphabetic)
    {
        return None;
    }
    Some(cleaned.to_owned())
}

#[cfg_attr(not(any(target_os = "macos", test)), allow(dead_code))]
fn percent_decode(input: &str) -> Option<String> {
    if !input.contains('%') {
        return Some(input.to_owned());
    }
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && i + 2 < bytes.len()
            && let Ok(hex_str) = std::str::from_utf8(&bytes[i + 1..i + 3])
            && let Ok(val) = u8::from_str_radix(hex_str, 16)
        {
            out.push(val);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

/// Extracts screen terms for a capture from sanitized active document names
/// and window text, promoting active document terms first and keeping
/// `MAX_TERMS` priority slots even when saved vocabulary overflows.

pub(crate) fn extract_with_documents(
    documents: &[String],
    text: &str,
    entries: &[String],
) -> Vec<String> {
    use crate::dictation::short_terms::{is_known_short_tech_term, is_short_english_stopword};
    let mut known = Vec::new();
    let mut short_saved: HashMap<String, String> = HashMap::new();
    for entry in entries {
        let letters = entry.chars().filter(|ch| ch.is_alphabetic()).count();
        if (3..=4).contains(&letters) {
            if !is_short_english_stopword(&entry) {
                short_saved
                    .entry(entry.to_lowercase())
                    .or_insert_with(|| entry.clone());
            }
        } else {
            known.push(entry.clone());
        }
    }

    let known_lower: HashSet<String> = known.iter().map(|term| term.to_lowercase()).collect();
    let mut out = Vec::with_capacity(MAX_TERMS);
    let push_unique = |out: &mut Vec<String>, candidate: &str| {
        if out.len() < MAX_TERMS
            && !known_lower.contains(&candidate.to_lowercase())
            && !out.iter().any(|kept| kept.eq_ignore_ascii_case(candidate))
        {
            out.push(candidate.to_owned());
        }
    };

    for doc in documents {
        for term in document_terms(doc) {
            push_unique(&mut out, &term);
        }
    }
    for term in extract(text, &known) {
        push_unique(&mut out, &term);
    }

    if !short_saved.is_empty() {
        let doc_joined = documents.join(" ");
        for token in tokens(&doc_joined).into_iter().chain(tokens(text)) {
            let key = token.text.to_lowercase();
            if let Some(canonical) = short_saved.remove(&key) {
                if let Some(slot) = out
                    .iter_mut()
                    .find(|existing| existing.eq_ignore_ascii_case(&canonical))
                {
                    *slot = canonical;
                } else if out.len() < MAX_TERMS {
                    out.push(canonical);
                } else if let Some(last) = out.last_mut() {
                    *last = canonical;
                }
            }
            if is_known_short_tech_term(token.text) && short_saved.is_empty() {
                break;
            }
        }
    }
    out
}

#[cfg_attr(not(any(target_os = "macos", test)), allow(dead_code))]
fn document_terms(basename: &str) -> Vec<String> {
    use crate::dictation::short_terms::{is_known_short_tech_term, is_short_english_stopword};
    const DOC_STOPLIST: &[&str] = &["untitled", "document", "index", "readme"];
    let mut found = Vec::new();
    let parts: Vec<&str> = basename
        .split('.')
        .filter(|part| !part.is_empty())
        .collect();
    if let Some(&stem) = parts.first() {
        let char_count = stem.chars().count();
        let blocked_doc = DOC_STOPLIST
            .iter()
            .any(|word| stem.eq_ignore_ascii_case(word));
        let token = Token {
            text: stem,
            sentence_start: false,
        };
        if (MIN_CHARS..=MAX_CHARS).contains(&char_count)
            && !blocked_doc
            && !is_stopword(stem)
            && !(char_count <= 4 && is_short_english_stopword(stem))
            && (looks_like_a_term(&token) || is_known_short_tech_term(stem))
        {
            found.push(stem.to_owned());
        }
    }
    for &ext in parts.iter().skip(1) {
        if is_known_short_tech_term(ext) && !found.iter().any(|kept| kept.eq_ignore_ascii_case(ext))
        {
            found.push(ext.to_owned());
        }
    }
    found
}

struct Candidate {
    term: String,
    count: usize,
    tier: u8,
    first: usize,
}

struct Token<'a> {
    text: &'a str,
    /// Whether only whitespace separates it from the start of its line or a
    /// sentence-ending mark, where a capitalized word is usually just the
    /// first word.
    sentence_start: bool,
}

/// The words in `text`, keeping `.`, `-`, and `_` inside a Latin/digit word
/// such as `Node.js`, `gpt-4o`, or `my_variable`, trimming them at its edges,
/// and splitting on transitions between East Asian (CJK) and Latin scripts so
/// technical identifiers inside Chinese UI text are extracted cleanly.
fn tokens(text: &str) -> Vec<Token<'_>> {
    use crate::transcription::cjk_spacing::is_cjk_script;
    let mut tokens = Vec::new();
    let mut begin = None;
    let mut in_cjk = None;
    for (index, character) in text.char_indices() {
        if character.is_alphanumeric() {
            let curr_cjk = is_cjk_script(character);
            if let (Some(start), Some(was_cjk)) = (begin, in_cjk)
                && was_cjk != curr_cjk
            {
                push_token(&mut tokens, text, start, index);
                begin = Some(index);
            } else {
                begin.get_or_insert(index);
            }
            in_cjk = Some(curr_cjk);
            continue;
        }
        if matches!(character, '.' | '-' | '_') {
            if in_cjk == Some(true) {
                if let Some(start) = begin.take() {
                    push_token(&mut tokens, text, start, index);
                }
                in_cjk = None;
            } else {
                begin.get_or_insert(index);
            }
            continue;
        }
        if let Some(start) = begin.take() {
            push_token(&mut tokens, text, start, index);
        }
        in_cjk = None;
    }
    if let Some(start) = begin {
        push_token(&mut tokens, text, start, text.len());
    }
    tokens
}

fn push_token<'a>(tokens: &mut Vec<Token<'a>>, text: &'a str, start: usize, end: usize) {
    let raw = &text[start..end];
    let trimmed = raw.trim_matches(|character: char| matches!(character, '.' | '-' | '_'));
    if trimmed.is_empty() {
        return;
    }
    let start = start + (trimmed.as_ptr() as usize - raw.as_ptr() as usize);
    tokens.push(Token {
        text: trimmed,
        sentence_start: at_a_sentence_start(text, start),
    });
}

fn at_a_sentence_start(text: &str, start: usize) -> bool {
    for character in text[..start].chars().rev() {
        if matches!(character, '\n' | '\r') {
            return true;
        }
        if character.is_whitespace() {
            continue;
        }
        return matches!(character, '.' | '!' | '?' | '。' | '！' | '？');
    }
    true
}

/// Whether a word is an all-caps acronym: AI, UI, API, GPT, NVIDIA.
fn acronym(text: &str) -> bool {
    let mut letters = 0;
    for character in text.chars() {
        if !character.is_alphabetic() || !character.is_uppercase() {
            return false;
        }
        letters += 1;
    }
    (MIN_ACRONYM_CHARS..=MAX_ACRONYM_CHARS).contains(&letters)
}

/// Whether a token is a common window label rather than a name.
fn is_stopword(text: &str) -> bool {
    STOPLIST.iter().any(|word| text.eq_ignore_ascii_case(word))
}

/// Whether a word is more than an ordinary lowercase word or a capitalized
/// one at the start of a sentence: an acronym, a mixed-case name, a letter
/// with digits, or a capitalized word away from a sentence's start.
fn looks_like_a_term(token: &Token<'_>) -> bool {
    let characters: Vec<char> = token.text.chars().collect();
    let letters = characters
        .iter()
        .filter(|character| character.is_alphabetic())
        .count();
    if letters == 0 {
        return false;
    }
    // gpt4o, Qwen3, gpt-4o, ES2015. Hashes, ordinals, times, units, and random
    // tokens are not names.
    if characters
        .iter()
        .any(|character| character.is_ascii_digit())
    {
        return plausible_digits(&characters);
    }
    if acronym(token.text) {
        return true;
    }
    let uppercase = characters
        .iter()
        .filter(|character| character.is_uppercase())
        .count();
    // WARNING, DEPRECATED, CHANGELOG: all caps, but not an allowed acronym.
    if uppercase == letters {
        return false;
    }
    // PostgreSQL, OpenCode, iPhone.
    if characters
        .iter()
        .skip(1)
        .any(|character| character.is_uppercase())
    {
        return true;
    }
    // react-query, date-fns, tree-sitter, cargo-nextest.
    if is_technical_kebab(token.text) {
        return true;
    }
    // Qdrant, away from the start of a sentence.
    characters[0].is_uppercase() && !token.sentence_start
}

const KEBAB_PREFIX_STOPLIST: &[&str] = &[
    "re", "pre", "post", "non", "sub", "co", "de", "un", "anti", "auto", "bi", "inter", "intra",
    "macro", "micro", "mid", "mini", "multi", "over", "under", "out", "self", "cross", "semi",
    "super", "ultra", "hyper", "meta", "pseudo", "quasi", "vice", "ex", "pro", "all", "well",
    "ill", "high", "low", "long", "short", "full", "part", "real", "end", "one", "two", "three",
    "four", "five", "six", "seven", "eight", "nine", "ten", "twenty", "thirty", "forty", "fifty",
    "sixty", "seventy", "eighty", "ninety", "first", "second", "third", "next", "last", "old",
    "new", "good", "bad", "hard", "soft", "fast", "slow", "open", "closed", "free", "read",
    "write", "opt", "log", "sign", "check", "set", "follow", "stand", "start", "break", "roll",
    "drop", "pick", "pop", "pull", "push", "put", "cut", "run", "hand", "hands", "side", "step",
    "day", "year", "time", "user", "client", "server", "fine", "top", "bottom", "left", "right",
    "front", "back", "in", "on", "up", "off", "by", "to", "for", "of", "at", "no", "so", "as",
];

const KEBAB_SUFFIX_STOPLIST: &[&str] = &[
    "in", "out", "up", "down", "on", "off", "by", "to", "for", "of", "at", "into", "onto", "over",
    "under", "away", "back", "through", "around", "along", "apart", "aside", "ahead", "only",
    "free", "safe", "wise", "like", "wide", "based", "driven", "oriented", "aware", "friendly",
    "ready", "specific", "related", "bound", "first", "last", "most", "less", "more", "known",
    "made", "built", "born", "grown", "held", "kept", "left", "sent", "seen", "done", "gone",
    "run", "set", "cut", "put", "led", "fed", "paid", "said", "read", "time", "term", "scale",
    "level", "grade", "style", "type", "kind", "side", "hand", "way", "day", "days", "week",
    "weeks", "month", "months", "year", "years", "hour", "hours", "minute", "minutes", "second",
    "seconds", "old", "new", "offs", "ups", "ins", "outs", "ons",
];

const KEBAB_NUMBER_WORDS: &[&str] = &[
    "zero",
    "one",
    "two",
    "three",
    "four",
    "five",
    "six",
    "seven",
    "eight",
    "nine",
    "ten",
    "eleven",
    "twelve",
    "thirteen",
    "fourteen",
    "fifteen",
    "sixteen",
    "seventeen",
    "eighteen",
    "nineteen",
    "twenty",
    "thirty",
    "forty",
    "fifty",
    "sixty",
    "seventy",
    "eighty",
    "ninety",
    "hundred",
    "thousand",
    "half",
    "quarter",
    "first",
    "second",
    "third",
    "fourth",
    "fifth",
];

/// Whether text is a lowercase kebab-case technical identifier (react-query,
/// date-fns, cargo-nextest, tree-sitter) rather than an ordinary English
/// hyphenated modifier (well-known, up-to-date, real-time, set-up).
pub(crate) fn is_technical_kebab(text: &str) -> bool {
    if !(5..=MAX_CHARS).contains(&text.len()) || !text.contains('-') {
        return false;
    }
    let parts: Vec<&str> = text.split('-').collect();
    if !(2..=3).contains(&parts.len()) {
        return false;
    }
    if !parts
        .iter()
        .all(|part| part.len() >= 2 && part.bytes().all(|b| b.is_ascii_lowercase()))
    {
        return false;
    }
    if !parts.iter().any(|part| part.len() >= 3) {
        return false;
    }
    if parts.iter().any(|part| KEBAB_NUMBER_WORDS.contains(part)) {
        return false;
    }
    if KEBAB_PREFIX_STOPLIST.contains(&parts[0])
        || KEBAB_SUFFIX_STOPLIST.contains(parts.last().expect("2..=3 parts"))
    {
        return false;
    }
    if parts.len() == 3
        && matches!(
            parts[1],
            "to" | "by"
                | "of"
                | "in"
                | "on"
                | "or"
                | "and"
                | "for"
                | "the"
                | "a"
                | "an"
                | "as"
                | "at"
        )
    {
        return false;
    }
    true
}

/// Whether a token's digits look like part of a name rather than a hash,
/// ordinal, clock time, measurement, or random id.
fn plausible_digits(characters: &[char]) -> bool {
    let length = characters.len();
    let digits = characters
        .iter()
        .filter(|character| character.is_ascii_digit())
        .count();
    let letters = characters
        .iter()
        .filter(|character| character.is_alphabetic())
        .count();
    if digits == 0 || letters == 0 {
        return false;
    }
    // A hexadecimal id or git short SHA: 353ad51d, cafe2, deadbeef2.
    if characters
        .iter()
        .all(|character| character.is_ascii_hexdigit())
    {
        return false;
    }
    let lower: String = characters.iter().flat_map(|c| c.to_lowercase()).collect();
    // 2nd, 10am, 5pm, 10.30am, 100ms, 1080p, 30x.
    if ordinal(&lower) || time_of_day(&lower) || unit(&lower) {
        return false;
    }
    // More than about two-thirds digits: 1080p, 1000000.
    if digits * 3 > length * 2 {
        return false;
    }
    let uppercase = characters.iter().any(|character| character.is_uppercase());
    // All lowercase (or caseless) with at least half digits: v10, x9y9z9,
    // abc123.
    if !uppercase && digits * 2 >= length {
        return false;
    }
    // A long random token mixing case and digits: aB3xY9zQ7wE1rT5.
    if length > 12 && uppercase && characters.iter().any(|character| character.is_lowercase()) {
        return false;
    }
    true
}

/// Whether `lower` is an ordinal such as 2nd or 10th.
fn ordinal(lower: &str) -> bool {
    ["st", "nd", "rd", "th"].iter().any(|suffix| {
        lower.strip_suffix(suffix).is_some_and(|prefix| {
            !prefix.is_empty() && prefix.chars().all(|character| character.is_ascii_digit())
        })
    })
}

/// Whether `lower` is a clock time such as 10am, 5pm, or 10.30am.
fn time_of_day(lower: &str) -> bool {
    ["am", "pm"].iter().any(|suffix| {
        lower.strip_suffix(suffix).is_some_and(|prefix| {
            !prefix.is_empty()
                && prefix
                    .chars()
                    .all(|character| character.is_ascii_digit() || matches!(character, '.' | ':'))
                && prefix.chars().any(|character| character.is_ascii_digit())
        })
    })
}

/// Whether `lower` is a measurement such as 100ms, 1080p, or 30x.
fn unit(lower: &str) -> bool {
    UNIT_SUFFIXES.iter().any(|suffix| {
        lower.strip_suffix(suffix).is_some_and(|prefix| {
            !prefix.is_empty()
                && prefix
                    .chars()
                    .all(|character| character.is_ascii_digit() || matches!(character, '.' | '-'))
                && prefix.chars().any(|character| character.is_ascii_digit())
        })
    })
}
