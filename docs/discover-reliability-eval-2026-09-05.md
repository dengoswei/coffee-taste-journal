# Discover Reliability Evaluation — 2026-09-05

## Scope

This evaluation separates the already-tested Add Bean single-package path from
the Discover-specific multi-package path.

- Model endpoint: `ep-20260516191128-js45j`
- Discover prompt SHA-256:
  `725214124603eb6c8a0a5ecae3fea7f3bacb043d4089e2d01640f1dafe5f1143`
- Image preparation: longest side 1800 px, JPEG quality 80
- Discover output budget: 3000 tokens
- Detail variants: `low`, `auto`, `high`
- Multi-package retry policy: at most 3 attempts, matching the app's retryable
  response behavior
- Raw images and responses remain local and untracked

The multi-package set contains three user-supplied 2×2 product-card images,
with 12 expected coffee packages in total. Each detail variant was run three
times, producing nine image-level cases per variant.

The audited label policy treats the explicit `风味` / flavor line as the
primary sensory gold. Sensory descriptions embedded in body copy are reported
separately as best-effort recall and do not gate adoption.

## Existing Add Bean Single-Package Evidence

The five existing Add Bean gold images were run three times per detail with a
3000-token output budget.

- `low`: 15/15 valid JSON, mean weighted accuracy 0.9454, p50 14.7 s,
  p95 51.5 s
- `auto`: 15/15 valid JSON, mean weighted accuracy 0.9370, p50 15.9 s,
  p95 35.1 s
- `high`: 15/15 valid JSON, mean weighted accuracy 0.9361, p50 15.9 s,
  p95 29.5 s

The earlier 1500-token probe had one `low` response consume its full output
budget in reasoning and return no JSON. Raising the budget to the current
Discover value removed this failure in the three-round single-package run.

Conclusion: the existing Add Bean `low` choice remains supported. These results
do not justify changing Add Bean to `auto`.

## Discover Multi-Package Results

### Low

- Final valid JSON: 9/9
- First-attempt success: 8/9
- Exact package count: 9/9
- Package assignment F1: 1.0000
- Critical-field macro accuracy: 0.8970
- Explicit flavor precision / recall: 1.0000 / 1.0000
- Raw-model / app-visible null-field false-positive rate: 0.7556 / 0.0741
- Latency p50 / p95: 48.7 s / 110.0 s

### Auto

- Final valid JSON: 9/9
- First-attempt success: 8/9
- Exact package count: 9/9
- Package assignment F1: 1.0000
- Critical-field macro accuracy: 0.9155
- Explicit flavor precision / recall: 0.9815 / 0.9815
- Raw-model / app-visible null-field false-positive rate: 0.6667 / 0
- Latency p50 / p95: 45.2 s / 90.8 s

### High

- Final valid JSON: 9/9
- First-attempt success: 8/9
- Exact package count: 9/9
- Package assignment F1: 1.0000
- Critical-field macro accuracy: 0.9294
- Explicit flavor precision / recall: 0.9676 / 0.9722
- Raw-model / app-visible null-field false-positive rate: 0.6667 / 0
- Latency p50 / p95: 53.0 s / 124.6 s

## False-Failure Finding

Under `low`, two of nine successful scans returned 16 total
`rejected_regions` while still extracting all four expected packages correctly.
The previous UI denominator would have shown both scans as partial failures.

The refactored parser and session state keep these regions diagnostic-only, so
the same responses are now successful four-package extractions.

The label audit also found that the model frequently assigns unlabeled product,
producer, factory, or sourcing-project names to `farm`. Farm is not an
eligibility, Fit, Novelty, or ranking input. A deterministic parser gate now
keeps farm only when value/evidence contains an explicit `farm`, `finca`,
`estate`, `hacienda`, `fazenda`, `sítio`, `sitio`, `granja`, `庄园`, `莊園`,
`农场`, or `農場` role marker. Marker matching uses whole English words and
label-shaped evidence, so `Farmhouse` and `Farmers Cooperative` do not pass.
The evaluator reports both raw-model and post-parser false-positive rates.

Farm and variety uncertainty no longer blocks comparison eligibility. Only
uncertainty in actual score inputs (`roaster`, `name`, `origin`, `process`, and
`flavor_notes`) blocks provisional scoring.

## Post-Extraction Diagnosis

The field report on 2026-09-05 recovered 11 packages from five images and then
showed `The taste profile could not be verified.` The message did not establish
that the bundled profile was corrupt:

- source resources, generated contract constants, and the installed Debug
  build's three profile artifacts had identical SHA-256 values;
- an injected timeout reproduced the actual classification defect:
  `CoffeeDescriptorNormalizer` propagated `NSURLError` unchanged, and
  `BeanExplorerView` categorized every unknown comparison error as `profile`;
- all uncached candidates were normalized concurrently, so this 11-candidate
  session could start 11 text requests at once.

The corrected path classifies transport failures as normalization failures,
retries only retryable failures, limits text normalization to two concurrent
requests, and omits individually unnormalized candidates from a partial
ranking instead of scoring them through a known-incomplete local mapping. If
fewer than two reliably normalized candidates remain, the extracted coffees
stay on screen and the UI offers a retry without showing an unreliable ranking.
The Discover UI now presents three explicit stages:
`Extract` → `Taste profile` → `Rank`.

The exact transport failure in the reported device run remains unconfirmed
because the first console relaunch was rejected while the iPhone was locked.
The code-level misclassification is confirmed by a failing-then-passing
injected-network regression test; timeout/rate-limit/server categories are now
logged separately for the next device reproduction.

## Normalization Model And Ranking Evidence

The bundled taste profile and Fit/Novelty scorer do not call a model. They are
local deterministic artifacts. The preceding descriptor-normalization step
uses the same configured `ARK_MODEL` as image extraction, defaulting to Ark
deployment endpoint `ep-20260516191128-js45j`. The repository records the
deployment ID, not the underlying foundation-model family, and there is no
independent normalization-model setting.

The SEY alignment fixture demonstrates that normalization is currently
material:

- Chinese-only descriptors without canonical normalization failed all semantic
  alignment gates: Top-1 changed from Keramo to Susan, 0/3 family sets matched
  gold exactly, and the near-tie band structure changed.
- The frozen canonical-normalization path passed Top-1, per-candidate Novelty
  tolerance, exact family-set, and near-tie ranking gates.

This validates deterministic scorer behavior and the need for normalization;
it does not validate personal recommendation accuracy. The SEY gold ranking is
an engineering alignment fixture derived from the same scoring contract, not a
blind purchase/outcome label. Historical prompt-v1 pairwise results also test a
different recommendation pipeline. A model change should therefore wait for a
normalization A/B reporting exact family mapping, canonical origin/process
accuracy, valid-response rate, p50/p95 latency, and bounded-concurrency failure
rate. Recommendation validity still requires sealed pairwise labels or
prospective blind ratings.

A cost-bounded local request-shape A/B then held the configured endpoint,
11 candidate inputs, `thinking=disabled`, validation contract, and 45-second
timeout constant. One full Batch request completed in 14.820 seconds using
1,588 tokens. Eleven single requests at concurrency two completed in 15.313
seconds using 7,098 tokens; 10/11 single outputs passed canonical validation.
Batch therefore used 11x fewer requests and 4.47x fewer total tokens with no
meaningful wall-time difference in this one run. This supports keeping Batch
for request and token efficiency; it does not support calling the model
unsuitable for normalization.

The initial evaluator discarded the Batch item mapping after a semantic
validation short-circuit. The script is fixed and locally regression-tested,
but the paid request was not repeated, so Batch valid-item rate and cross-shape
field agreement remain unavailable. No human-labeled normalization gold or
repository-visible endpoint price was available.

## Explicit Multi-Origin Blends

The 2026-09-05 iPhone session contained 11 active candidates, but only 10 were
sent to normalization. The omitted candidate was `Prodigal Coffee — Boulder
Blend`: extraction correctly kept `origin` empty, retained the visible mixed
processes, and captured flavor notes. An older extraction had incorrectly used
the roaster location (`United States`) as the coffee origin.

The eligibility rule now allows a missing origin only when the visible coffee
name explicitly contains `Blend`, `拼配`, or `配方豆`. Ordinary coffees still
fail closed when origin is missing. For an eligible multi-origin blend, origin
Fit uses the configured neutral `unknown_fit` value, and absent origin data
receives no Novelty credit. This avoids both inventing a single origin and
artificially promoting the blend as novel because data is unavailable.

## Decision

Keep `low` for Add Bean and keep `auto` for Discover.

For the multi-package set, `auto` preserved the same package count and package
assignment as `low`, improved critical-field macro accuracy by 0.0185, and
reduced app-visible annotated-null false positives to zero. It reduced p50
latency by 7.3% and p95 latency by 17.5%. Explicit flavor precision and recall
were 0.0185 lower, within the 0.03 critical-quality non-regression tolerance.

`high` gained 0.0139 critical-field macro accuracy over `auto`, but had lower
flavor precision/recall and 37.3% worse p95 latency. It is not the preferred
default.

The retry policy changed final user-visible extraction success from 8/9 on the
first attempt to 9/9 after bounded retry for every detail variant. This is a
small local sample, so it supports the prototype configuration but not a broad
production reliability claim.

An alternative prompt that forced exhaustive body-copy sensory extraction was
rejected. It improved body recall and raw farm-role behavior but reduced
first-attempt success from 8/9 to 7/9 and increased p95 latency from 90.8 s to
120.3 s. Explicit flavor lines already provide the primary sensory input; body
descriptors remain best effort.

## Remaining Limits

- Only three multi-package image layouts were evaluated.
- All multi-package samples are Chinese commercial product-card grids; physical
  shelf photos, glare, occlusion, and arbitrary package arrangements remain
  untested.
- Package labels received a second independent visible-only audit. Flavor-note
  phrase granularity and farm/producer roles remain explicitly documented
  annotation risks.
- Blend detection currently depends on an explicit product-name label; an
  unlabeled blend still requires user correction.
- The evaluation measures extraction completion, package assignment, fields,
  flavor notes, annotated-null hallucination, and latency. It does not measure
  downstream normalization latency or recommendation validity.
- The normalization prompt has no frozen contract hash, and its Ark endpoint is
  an opaque alias shared with extraction. A model or prompt change needs a
  normalization-specific labeled A/B rather than scorer-parity evidence.
