# Live dictation preview plan

Status: built on 30 December 2026, not yet tried with a live microphone. Delete this file once the
work ships. [dictation.md](features/dictation.md) describes the result.

Replaying the two test clips through the finished code gave these results:

| | Before | After |
| --- | --- | --- |
| Settled words changed, clear | 178 | 6 |
| Settled words changed, noisy | 134 | 3 |
| Ultra busy while speaking, clear | 11% | 18% |

The build differs from the design in two ways. Ultra looks for the first word every 100 ms from
500 ms, and a cut without a pause uses the quietest moment after the first 10 seconds. The numbers
further down come from the earlier simulation.

## Goal

Words appear almost as you say them. Once a word turns white, it almost never changes.

This is only a preview. It shows that Tinycast is hearing you, and the pasted text is worked out
separately. That sets the priorities:

1. **Fast.** A quick guess beats a late, perfect word.
2. **Calm.** Movement stays at the end of the line.
3. **Light.** The preview never delays the pasted text. When you stop, final recognition goes first.

## How it should feel

Say "Let's meet Rachel at noon":

| Moment | Blue (best guess) | White (settled) |
| --- | --- | --- |
| 1 | Let's meet | |
| 2 | racial | Let's meet |
| 3 | Rachel at | Let's meet |
| 4 | noon | Let's meet Rachel at |
| You pause | | Let's meet Rachel at noon |

- **Blue means "still listening".** A guess can change, and nobody is surprised when it does.
- **White means "settled".** The eye can rest on it.
- Blue words are always the newest ones, so nearly all movement stays at the end of the line.
- On the light card, settled words use the normal dark text color instead of white.

Today blue only means "new". A word turns white after 0.7 seconds even if it is about to change.

## Why it jumps around today

Every 350 ms Tinycast sends Ultra the last five seconds of audio. That window slides, so its start
keeps cutting words in half. Ultra then hears a different beginning each time, and Tinycast has to
guess how the new text overlaps the old text.

Ultra pads every request to 15 seconds anyway, so the short window saves very little:

| Audio sent | Time to recognize |
| --- | --- |
| 5 seconds | 40 ms |
| 11 seconds | 55 ms |
| 14.9 seconds | 64 ms |
| 16 seconds | 93 ms, because it needs a second pass |

## The design

### 1. Keep the start of the audio still

Send everything since a fixed starting point, up to 14 seconds. Every update then begins with the
same words, and no overlap guessing is needed.

When the audio passes 10 seconds, move the starting point to the next pause of at least 600 ms. If
there is no pause by 14 seconds, use the quietest moment of the last three seconds. Recognize the
finished part once and keep its text.

The preview keeps its own starting point. The existing 10 to 30 second segments feed the final text,
so they stay exactly as they are.

### 2. Show the first word sooner

Check for the first word once there is about 500 ms of speech, and show it in blue even if it is a
single word. Today Tinycast first checks at 700 ms, and a lone word can wait until 1.15 seconds.

In 10 audiobook clips, Ultra got the first word right this often:

| Speech heard | First word right |
| --- | --- |
| 400 ms | 7 of 10 |
| 500 ms | 10 of 10 |
| 700 ms | 10 of 10 |

### 3. Show guesses at once, settle them on agreement

A new pure type, `DictationPreviewStabilizer`, splits each result into settled words and a guess:

- **Show** new words immediately, in blue.
- **Settle** a word when two updates in a row agree on it and on every word before it.
- **Correct** a settled word only when three updates in a row agree on a different one.
- **Settle everything** when speech stops. Otherwise the last words would stay blue, because
  Tinycast stops sending requests during silence.
- Ignore capitals and punctuation when comparing. A comma added later appears without animation.

```swift
struct DictationPreviewStabilizer {
    struct Preview: Equatable {
        var settled: [String]
        var guess: [String]
    }

    mutating func receive(_ text: String) -> Preview
    mutating func settle() -> Preview
}
```

### 4. Update every 250 ms

Update every 250 ms while someone is speaking, down from 350 ms. Keep the current rules that skip
silence, slow down when the text stops changing and allow one request at a time.

A finished word then waits about 125 ms on average for the next update, plus about 55 ms for
recognition.

### 5. Quiet motion

| Event | Today | Proposed |
| --- | --- | --- |
| New word appears | Fades from faint blue to white over 700 ms | Fades in as blue over 120 ms |
| Several words arrive together | 50 ms apart, 150 ms at most | 30 ms apart, 90 ms at most |
| Word settles | No such state | Blue to white over 250 ms |
| Guess changes | 160 ms crossfade | 100 ms crossfade |
| Settled word is corrected | 160 ms crossfade | Unchanged |
| You stop talking for a while | Card fades out after 4 seconds | Card stays until recording ends |

Nothing bounces, slides or changes size. The card still never gets narrower during a recording.
With Reduce Motion on, the colors stay and the fades go.

These times are starting points. Tune them by eye in the running app.

## What the tests showed

I replayed two recordings through the installed Ultra model. "Clear" is 48 seconds of audiobook
speech. "Noisy" is 40 seconds of TV dialogue with overlapping voices.

| Design | Shown words changed, clear | Shown words changed, noisy |
| --- | --- | --- |
| Today | 159 | 133 |
| Longer audio only | 26 | 36 |
| **This plan, white words** | **3** | **3** |
| This plan, blue and white words | 28 | 32 |

| Timing in this plan | Clear | Noisy |
| --- | --- | --- |
| Word appears, typical | 0.05 s | 0.05 s |
| Word appears, slowest tenth | 0.20 s or more | 0.30 s or more |
| Word turns white, typical | 0.30 s | 0.30 s |
| Word turns white, slowest tenth | 0.60 s or more | 0.80 s or more |

Times count from the first moment any tested long-window design showed the word, not from the moment
it was spoken.

What I tried and rejected:

- **Update every 200 ms.** Words appeared only 0.05 seconds sooner, with 25% more requests. On the
  noisy clip, the final preview had 6 wrong words instead of 1.
- **Never correct a settled word.** Mistakes stayed on screen: 5 on the clear clip at 200 ms.
- **Hide words until they settle.** This is steady, but the text arrives later. Blue guesses give
  the same calm without the wait.

Limits of these tests: the main one is a simulation on two clips, with one model on one Mac. It
skipped the silence and startup rules. "Wrong" means different from Ultra's own longer-audio result.

## Build order

Each step works on its own and can be checked before the next.

1. **Fix the audio window.** This removes most of the jumping.
   - `Service/DictationCapture.swift`: read samples from a given starting point.
   - `Service/DictationCoordinator.swift`: track the preview's starting point and finished text in
     `startRecognition`.
   - Ultra only. Other models keep the five-second window and `DictationPreviewSequence.merge`
     until each one is measured.
2. **Add the stabilizer.**
   - New `Model/DictationPreviewStabilizer.swift`, with no AppKit or SwiftUI.
   - New harness `Tests/dictation-preview-test.swift`, added to `Scripts/run-tests.sh`.
   - Run `xcodegen generate` and commit the project file.
3. **Show the two states and keep the card visible.**
   - `UI/DictationPanel.swift`: pass settled and guessed words to `DictationTranscriptView`, and
     color each word by its state instead of its age. Remove the four-second fade.
   - `DesignSystem/Theme.swift`: add the new durations. Reuse the existing blue and white.
4. **Speed it up.** Move to the 500 ms first check, then to 250 ms updates. Do this last, so any
   effect on battery and finish speed is easy to see. If either suffers, keep 350 ms. The other
   steps still work.
   - `Model/DictationPreviewPacing.swift`: change the Ultra startup times.
5. **Update `docs/features/dictation.md`** in the same changes.

Apple Dictation already sends a growing transcript, so it can use the stabilizer later without the
window change.

## What must not break

- **The pasted text.** Final recognition and cleanup never read the stabilizer's output.
- **The fast finish.** Tinycast can reuse the last preview when the final audio is identical, and
  can start cleanup early during a pause in recordings under five seconds. Both keep working as they
  do today, using Ultra's raw text rather than the stabilizer's.
- **Cancel, stop and model changes.** The starting point and stabilizer belong to one recording and
  reset with it. A late result from an old recording is dropped.

## Costs

- **More work while speaking.** On continuous speech, Ultra would be busy about 21% of the time, up
  from about 11%. Silence still costs nothing.
- **One extra request** of about 60 ms each time the starting point moves, roughly every 10 to 14
  seconds.
- **No new model, download or setting.**

## Done when

- [ ] On both test clips, no more than 5 settled words change.
- [ ] Half of all words appear within 0.1 seconds of the earliest possible moment, and turn white
      within 0.4 seconds.
- [ ] The first word appears within about 0.6 seconds of speech starting, once Ultra is loaded.
- [ ] The final text is identical before and after on the same recordings.
- [ ] Time from stopping to pasted text is no slower, with the preview on and off.
- [ ] The last words turn white after a pause, including a one-word dictation, and stay visible.
- [ ] Blue text is readable on the light and dark cards, in one-line and two-line previews.
- [ ] Reduce Motion, cancel, app switching and recordings longer than 30 seconds work in the
      running app.
- [ ] The full test suite, lint and Debug build pass with no new failures or warnings.
