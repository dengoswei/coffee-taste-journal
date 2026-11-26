# Image extraction model replacement — 2026-09-23

## Decision

Replace the retired Ark endpoint `ep-20260516191128-js45j` with
`doubao-seed-2-1-lite-260915` for Add Bean and Discover image extraction.
DeepSeek V4.1 Flash (`deepseek-flash`) remains a future fast-mode candidate.

## Method

- Add Bean: all five cases in `eval/coffee_bag_expected_labels.json`; current
  App prompts; longest image side 1800 px, JPEG quality 80, `detail=low`,
  `max_output_tokens=1500`.
- Discover: `nomad-4340-six-cards.json` labels
  `/Users/bytedance/Downloads/4340.JPG` (SHA-256
  `5b03d6798a7413afe52e1982e92e645a44b9ab5eddd4f8d9b7fe2c503bbd04b4`),
  six visible coffee cards; current `bean-explorer-extraction-v3` prompt,
  `detail=auto`, `max_output_tokens=3000`.
- Both models: Responses API, `temperature=0`, one run per image. Seed used
  `thinking.type=disabled`; DeepSeek used `reasoning.effort=none`. The initial
  DeepSeek run sent Ark's `thinking` parameter to DeepSeek Responses and was
  invalid due to output-token truncation; only the corrected run is scored.
- Scoring used the existing local Add Bean evaluator's weighted field metric
  and package assignment / critical-field metrics for the six-card fixture.
  Field comparison is strict: cosmetic differences such as `Washed Process`
  versus `Washed` receive partial credit.

| Metric | Seed 2.1 Lite | DeepSeek V4.1 Flash |
|---|---:|---:|
| Add Bean successful JSON cases | 5/5 | 5/5 |
| Add Bean weighted field accuracy | **90.74%** | 86.48% |
| Add Bean average latency | 15.25 s | **2.45 s** |
| Add Bean p95 latency | 21.99 s | **2.68 s** |
| Discover package count | 6/6 | 6/6 |
| Discover assignment F1 | 100% | 100% |
| Discover critical-field macro accuracy | **96.53%** | 93.75% |
| Discover flavor precision / recall | 100% / 100% | 100% / 100% |
| Discover latency | 24.52 s | **8.40 s** |

Add Bean field accuracy:

| Field | Seed | DeepSeek |
|---|---:|---:|
| Roaster | 100% | 90% |
| Name | 60% | 80% |
| Origin | 100% | 100% |
| Farm | 80% | 90% |
| Variety | 100% | 100% |
| Process | 70% | 80% |
| Flavor notes | 100% | 100% |
| Roast date | 80% | 80% |
| Total grams | 100% | 20% |

Seed's material misses were a wrong roast year on `IMG_1726` and a missing
carbonic-maceration process on `IMG_1937`. DeepSeek missed or misread weight on
four of five Add Bean images, emitted an excessively long paragraph for one
scalar process field, and numbered the six Discover cards out of the requested
visual reading order. Seed followed that order. Both models found all six
packages and every labeled flavor descriptor in the six-card image.

## Limits and release implications

This is a small, single-run local selection test, not calibrated production
accuracy. It has no repeated-run stability or cost comparison. Model changes
do not change the v3 extraction JSON contract; existing successful cached
drafts remain usable, while failed photos can be retried with the new model.
The App migrates only the retired endpoint value in Keychain, preserving an
intentional custom model setting. The existing App Ark key was separately
verified against Seed 2.1 Lite. With that key, the exact Discover prompt and
`4340.JPG` returned HTTP 200, completed v3 JSON, and six indexed packages.

Regression checks on the changed working tree: Python 119/119, Swift package
86/86, iPhone 17 simulator 122/122, local privacy audit passed with zero private
record matches, and App-versus-portable profile alignment passed. The previous
profile was archived and the 22-candidate old/new score comparison is in
`../coffee_taste/profile-score-diff-c7cea6a0-to-c194d7af.json` because this
working tree also contains six additional rated cup observations.
