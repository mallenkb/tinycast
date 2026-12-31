# Parakeet Ultra live preview on Apple M5 Pro

[Per-recording results](dictation-preview-m5-pro.csv) compare the working tree saved before the
changes (Claude) with the revised local preview. Both used the same installed, warmed Ultra model,
16 kHz mono audio and an empty personal dictionary. The model ran locally at lower scheduling priority.

| Real-time replay, 11 recordings | Claude | Revised |
| --- | ---: | ---: |
| Median time from estimated speech onset to first preview | 405 ms | 300 ms |
| Preview and segment requests | 498 | 457 |
| Time spent in the recognizer during 153.79 s of audio | 23.73 s | 21.70 s |
| Settled prefix edits | 20 | 14 |
| All prefix edits, including tentative words | 106 | 130 |

## Measurement

The headless replay compiled each version's recognition loop, pause and preview policies, and
Parakeet recognizer with Swift optimization enabled. A timed audio buffer supplied the samples.
The harness called Core ML in process and recorded the handoff to the preview panel. It excluded
physical microphone capture, helper IPC, display rendering, cleanup, and insertion. Busy time sums
recognizer call durations and excludes the final recognition request. It measures neither CPU
utilization nor energy use.

Speech onset was estimated from the first 20 ms frame with RMS above both 0.008 and three times
the recording's tenth-percentile frame RMS. Background sounds can trigger that threshold early.
The real-time run used eight short LibriSpeech test-clean utterances, six more joined with one-second
pauses, 40 seconds of continuous audiobook speech and 40 seconds of mixed dialogue. Only the
short utterances had exact reference text. No audio or transcripts are included in these results.

For each consecutive preview, prefix edits count the fewest word edits needed to match the preceding
text to a prefix of the next text. This excludes simple appends. The calculation ignores case and
punctuation and allows for older words scrolling out at the history limit. A higher count means the
reader saw more revisions. It does not say which wording was right.

## Accuracy and repeatability

A separate set of 25 short recordings used the same recognizer with a simulated audio clock.
That replay skipped idle waits between requests and charged measured recognition time to the clock.
The median first correct word arrived at 408 ms versus 290 ms after estimated speech onset.
The first displayed word matched the reference on 22 versus 21 clips. Both versions made five
errors across 339 reference words at the last preview and at the final pass.

Across all 39 reference utterances (531 normalized words), the last preview had six errors
with Claude's version and five with the revision. Both final passes had six errors (1.13% WER).
Scoring used Whisper English normalization and word-level Levenshtein distance. All 36 distinct
replays produced identical final text between versions. The one-word preview difference is too
small to establish a general accuracy improvement.

In the main replay, the median time from scheduled audio end to final recognition rose from 73 to
108 ms. The background stop timer could fire late. A separate repeat on the same eight short clips
alternated version order in blocks, set a 1 ms timer tolerance and recorded timer delay. Median
end-to-result times were 51 and 48 ms, including median timer delays of 2 and 4 ms respectively.
The repeat did not include long clips. These timings do not measure shortcut release to paste.
