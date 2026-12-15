//! Permanent safety shared by v2 ablations and v3. No correction cue lexicon,
//! seam repair, paired-filler guesses or punctuation rescue belongs here.
//! Only vetoes belong here: a word the model would delete stays when its
//! immediate context makes it the clause's own words, never a filler (the
//! quotative "like", and "I mean" right after a subordinator).
use super::super::guard::ProtectedTerms;
use super::decode::Action;
use super::itn::norm;

/// Structured tokens must not be repunctuated. Plain integers may change
/// trailing clause punctuation, but remain deletion-protected and case-locked.
pub(super) fn surface_locked(word: &str) -> bool {
    word.chars().any(super::atoms::cjk)
        || word.contains(['。', '、', '，', '！', '？', '：', '；'])
        || word.contains(['@', '/', '\\', '_', '`', '-'])
        || word.starts_with("--")
        || word.chars().any(char::is_numeric) && !norm(word).chars().all(|c| c.is_ascii_digit())
        || word
            .chars()
            .zip(word.chars().skip(1))
            .any(|(a, b)| a.is_lowercase() && b.is_uppercase())
        || word.contains('.')
            && word
                .split('.')
                .filter(|p| p.chars().any(char::is_alphanumeric))
                .count()
                > 1
}

pub(super) fn case_locked(word: &str) -> bool {
    surface_locked(word) || word.chars().any(char::is_numeric)
}

fn protected(word: &str, terms: &ProtectedTerms) -> bool {
    let bare = norm(word).replace('’', "'");
    terms.contains(word)
        || case_locked(word)
        || word.chars().any(super::atoms::cjk)
        || word.contains('-')
        || matches!(
            bare.as_str(),
            "no" | "not"
                | "never"
                | "none"
                | "nothing"
                | "nobody"
                | "cannot"
                | "neither"
                | "nor"
                | "without"
        )
        || bare.ends_with("n't")
}

/// I6: only the right-context quotative subset, never "was like super flaky".
fn quotative(words: &[&str], i: usize) -> bool {
    if i == 0 || i + 1 == words.len() || norm(words[i]) != "like" {
        return false;
    }
    let left = norm(words[i - 1]).replace('’', "'");
    let right = norm(words[i + 1]).replace('’', "'");
    matches!(
        left.as_str(),
        "am" | "is"
            | "are"
            | "was"
            | "were"
            | "be"
            | "been"
            | "i'm"
            | "he's"
            | "she's"
            | "it's"
            | "we're"
            | "they're"
            | "you're"
            | "say"
            | "says"
            | "said"
            | "go"
            | "goes"
            | "went"
    ) && (words[i + 1].starts_with(['"', '“', '‘'])
        || matches!(
            right.as_str(),
            "i" | "we"
                | "you"
                | "he"
                | "she"
                | "they"
                | "it"
                | "let's"
                | "wait"
                | "stop"
                | "hey"
                | "wow"
                | "oh"
                | "what"
                | "why"
                | "how"
        ))
}

/// The start of a filler-tagged "I mean" that is the subject and verb of a
/// subordinate clause ("when I mean best flight", "what I mean is"), never a
/// discourse filler. Any punctuation after the subordinator ("when, I mean,")
/// leaves it a filler.
fn subordinate_i_mean(words: &[&str], actions: &[Action], i: usize) -> bool {
    i > 0
        && i + 1 < words.len()
        && actions[i] == Action::DeleteFiller
        && actions[i + 1] == Action::DeleteFiller
        && norm(words[i]) == "i"
        && norm(words[i + 1]) == "mean"
        && words[i - 1].ends_with(char::is_alphanumeric)
        && matches!(
            norm(words[i - 1]).as_str(),
            "when" | "whenever" | "what" | "whatever" | "if"
        )
}

/// Revert a whole proposed gap if any protected atom would be lost.
/// `paired` is true only for a structurally valid reparandum+cue run, never
/// merely because the independent v2 head named DELETE_CORRECTION.
pub(super) fn enforce(
    words: &[&str],
    actions: &mut [Action],
    paired: &[bool],
    terms: &ProtectedTerms,
) -> usize {
    let mut restored = 0;
    let mut start = 0;
    while start < actions.len() {
        if !actions[start].is_delete() {
            start += 1;
            continue;
        }
        let end = (start..actions.len())
            .find(|&i| !actions[i].is_delete())
            .unwrap_or(actions.len());
        let len = end - start;
        // The deleted run may end in a model-tagged filler bridge, as in
        // "can't we [uh] can't we". Only the repeated prefix is exempt.
        let repeat_end = (start + 1..=end).rev().find(|&split| {
            let n = split - start;
            end + n <= words.len()
                && actions[split..end]
                    .iter()
                    .all(|a| *a == Action::DeleteFiller)
                && actions[end..end + n].iter().all(|a| !a.is_delete())
                && words[start..split]
                    .iter()
                    .zip(&words[end..end + n])
                    .all(|(a, b)| !norm(a).is_empty() && norm(a) == norm(b))
                && !(n == 1 && matches!(norm(words[start]).as_str(), "no" | "not" | "never"))
        });
        let veto = (start..end).any(|i| {
            quotative(words, i) && actions[i] == Action::DeleteFiller
                || !paired[i]
                    && !repeat_end.is_some_and(|end| i < end)
                    && protected(words[i], terms)
        });
        if veto {
            actions[start..end].fill(Action::Keep);
            restored += len;
        } else {
            // Only the two words return; other fillers in the run still go.
            for i in start..end {
                if subordinate_i_mean(words, actions, i) {
                    actions[i..i + 2].fill(Action::Keep);
                    restored += 2;
                }
            }
        }
        start = end;
    }
    if actions.iter().all(|a| a.is_delete()) {
        restored += actions.len();
        actions.fill(Action::Keep);
    }
    restored
}
