# Live dictation on Apple M5 Pro

All three versions used the same warmed Parakeet Ultra model. Claude is the saved baseline. Previous includes the faster startup and adaptive preview timing. Current adds the one-update hold for an isolated change to the last blue word.

## Real-time replay

The 11 recordings lasted 153.79 seconds per version. The order rotated across four batches.

| Measure | Claude | Previous | Current |
| --- | ---: | ---: | ---: |
| Blue words replaced or removed | 87 | 105 | 85 |
| Replaced | 71 | 91 | 73 |
| Removed | 16 | 14 | 12 |
| Updates changing at least one blue word | 63 | 84 | 65 |
| Settled words changed | 24 | 14 | 15 |
| Median first preview from estimated speech onset | 404 ms | 302 ms | 293 ms |
| Median first correct word on 9 labeled recordings | 404 ms | 303 ms | 304 ms |
| Median scheduled stop to transcript | 49 ms | 50 ms | 53 ms |
| Preview and segment calls | 496 | 463 | 456 |
| Audio processed across overlapping windows | 2,868 s | 2,566 s | 2,520 s |
| Time in the recognizer during recording | 24.20 s | 22.22 s | 21.77 s |
| Recognizer time as a share of audio duration | 15.74% | 14.45% | 14.16% |
| Process CPU time across four launches | 25.21 s | 21.49 s | 21.36 s |
| Peak process footprint | 106 MB | 92 MB | 90 MB |
| Peak resident set | 677 MB | 676 MB | 676 MB |

| Blue words changed by audio type | Claude | Previous | Current |
| --- | ---: | ---: | ---: |
| Eight short utterances | 39 | 39 | 33 |
| Continuous speech, 40 seconds | 29 | 22 | 17 |
| Mixed dialogue, 40 seconds | 10 | 29 | 21 |
| Six utterances joined with pauses | 9 | 15 | 14 |

A change counts an already blue word replaced or removed at the next preview handoff. The scorer used Tinycast’s word boundaries, settled boundary and word edits. It ignored new words, unchanged words that settled, case-only changes, standalone punctuation and leading words leaving the 100-token window. Several words can change in one update.

## What the new filter changed

To isolate the effect of holding an uncertain last word, I replayed the same recognition updates through both the previous and current filters. Each pass used the same 36 recordings. These are two runs of the same material.

| Matched input | Previous changes | Current changes | Reduction | Updates held | Mean hold |
| --- | ---: | ---: | ---: | ---: | ---: |
| Previous run, 858 updates | 238 | 222 | 6.7% | 45 | 276 ms |
| Current run, 859 updates | 246 | 230 | 6.5% | 46 | 276 ms |

In both runs, 11 recordings had fewer changes and 25 tied. The first and last previews matched in every recording. The filter left the inputs that control recognition timing unchanged. The 19% reduction in the independent real-time runs includes variation in when audio was sampled. The matched runs give a better estimate of the filter’s effect.

Holding a word can delay a useful correction. On labeled recordings, I compared the text during each hold with the closest prefix of the normalized reference by word edit distance. The held preview was farther from the reference on 24 of 35 holds in the first run and 23 of 34 in the second. The rest tied. This measures transient text quality, with no reference timestamps for individual words.

## Accuracy

| Measure | Claude | Previous | Current |
| --- | ---: | ---: | ---: |
| First word correct immediately | 29/34 | 28/34 | 28/34 |
| Last preview errors | 6/531 | 5/531 | 5/531 |
| Last preview word error rate | 1.13% | 0.94% | 0.94% |
| Final word error rate | 1.13% | 1.13% | 1.13% |

The final transcripts matched across all 36 recordings. The 34 labeled recordings contain 39 LibriSpeech test-clean utterances, including the six joined with one-second pauses. The two 40-second recordings lacked exact references and were excluded from accuracy scoring. The first eight short clips and the joined recording used real-time replay. Another 25 short clips used the same local recognizer with a simulated audio clock. Those 25 clips produced 135, 117 and 110 blue-word changes respectively. They contributed no latency measurements to the real-time table.

Word error rate uses normalized English words and Levenshtein distance. A one-word difference is too small to establish a general accuracy advantage. The first-word comparison checks the first word of the first preview against the reference.

## Measurement limits

The headless Swift harness ran optimized recognition and preview code locally with 16 kHz mono audio, basic cleanup mode and an empty dictionary. It measured the handoff to the panel. It excluded hardware capture, helper IPC, screen rendering, Smart cleanup and text insertion. Speech onset was estimated from the first 20 ms frame whose RMS exceeded both 0.008 and three times the recording’s tenth-percentile RMS. Background noise can trigger this estimate early.

Recognizer time sums live call durations and excludes final recognition. Process CPU time includes launch, warmup and finalization. Peak footprint and resident set are distinct macOS process measurements. Neither isolates model weights. Energy use was not measured. Each version ran once in real time. Small timing and memory differences can reflect scheduling variation.

[Per-recording results](dictation-preview-three-way-m5-pro.csv) · [Matched filter results](dictation-preview-three-way-m5-pro-matched.csv)
