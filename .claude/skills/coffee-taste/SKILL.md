---
name: coffee-taste
description: Update the user's personal coffee taste profile from new tasting data and recommend beans from candidate lists, with reasons split into emotive (感性) and rational (理性) parts. Use this whenever the user mentions drinking, rating, or buying coffee — a new bean they tasted (喝了/评价/打分), bean info or a candidate/shortlist table (候选/清单/豆子/推荐), asking what to buy next, or asking about their 风味画像/taste profile — even if they don't say "profile" or "recommend" explicitly.
---

# Coffee taste profile & recommendations

This repo contains a deterministic pipeline that turns the user's tasting
history into (a) a flavor profile with a guardrail-validated emotive
narrative and (b) safe/frontier bean recommendations. Your job is to feed it
correct data, run it, and translate its output into an answer — never to
invent taste claims the pipeline can't back.

Core principle: **every number and preference statement comes from the
deterministic code; you author only the emotive language, and only within
the guardrails.**

Data lives under `private/coffee_taste/` (gitignored — never commit anything
from there). Read `references/data-schemas.md` before writing observation or
candidate JSON.

## Ratings are the evidence. Notes are not.

The preference signal is the **rating distribution over what the user
actually drank** — which flavor families concentrate in the Loved tier, how
families correlate with score across all observations. Never derive a stated
preference from the user's written notes.

This is a decision the user made on 2026-07-20, and the reasoning generalizes:
extracting "you prefer X" from someone's own words assumes they can articulate
coffee evaluation in the vocabulary the model expects. That holds for a trained
taster. It does not hold for most people, including this user, who writes notes
rarely and casually. Here it had produced three high-confidence "known
preferences" resting on three notes, one of which was a single cup of SAVAGE
COFFEES RADIANCE that scored Ok the next day on the same recipe — an
in-the-moment reaction to one brew, promoted to a stable trait.

So: `known_preferences_allowed` is always empty by design. Notes survive as
`note_observations` (topic + evidence ids, no statement, no confidence) and are
worth mentioning as *hypotheses about why*, explicitly marked as n=1 or n=2 —
never above the rating evidence.

**But the ratings are not a neutral sample, and you must say so.** The user
buys what they expect to like, so the distribution is self-selected. Read the
current tier counts from the coverage report rather than embedding a snapshot
in these instructions. The evidence reliably answers
"among beans you'd buy, which suit you better"; it cannot answer "where is
your lower bound". That is an argument for logging negatives, not for going
back to notes. When a bean disappoints, getting it recorded is worth more
than ten more Liked entries.

## Never paper over an integrity error

`refresh_profile.py` exits **3** and writes nothing when the contract's
diagnostics contain an error. That is deliberate: this pipeline's recurring
failure mode is a section going quietly blank because a threshold was
calibrated against an older rating scale, which is indistinguishable from a
section that is blank because the data is thin. The diagnostics separate the
two — an error only fires when the evidence to fill the section demonstrably
exists.

When you hit one: read the `detail` payload, which names the actual counts and
the threshold, and fix the cause. Do not reach for `--ignore-integrity-errors`
to get a report out, and never hand the user a profile produced with it
without saying so. Warnings (thin roasters, no negative samples, unmapped
descriptors) do not block; surface them alongside the report.

## Always state the evidence base

Every profile or recommendation you deliver must carry a short **证据基础**
block, because the user is deliberately growing this dataset over time and
needs to see what the current answer rests on — and which cells are still too
thin to trust. Get the numbers from
`python3 .claude/skills/coffee-taste/scripts/coverage_report.py` (add
`--json` to consume it programmatically); never estimate them from memory.

Report at minimum:

- 观察总数 / 有评分数 / 第一人称实饮描述数
- 喜好档位分布: Disliked / Ok / Liked-Good / Loved-Great, with percentages
- 覆盖的烘焙商 (and which have only 1 record)
- 明确的缺口 — the report's 缺口 section names them

These counts describe the available sample, not independently validated
preference effects or ranking stability. Keep close score differences in
perspective and point at the specific evidence gap the user could fill next.
Without a sensitivity analysis, do not claim that any part of the ranking is
stable or that one new rating will necessarily reorder it.

## Workflow A — user tasted a coffee (update the profile)

1. Collect: roaster, bean name, origin/farm/variety/process, rating tier,
   any descriptors, any first-person note. Ask only for what's missing and
   material (rating tier is essential; altitude is not).
2. Append the observation to `private/coffee_taste/flomo_observations.json`
   per `references/data-schemas.md`. Range ratings ("good~great") anchor low.
3. Run `python3 .claude/skills/coffee-taste/scripts/refresh_profile.py`
   (add `--store <app store.json>` if an app export exists on this machine).
   It rebuilds the dataset, runs the unit-test gate, and prints the top-tier
   families and stats.
4. If the profile's emotive narrative is stale (new top-tier entries, or the
   narrative names tiers/counts that changed), author a new summary JSON
   (`headline`, `narrative`, `confidence`, `confidence_reasons`) in the
   scratchpad and re-run with `--narrative <file>`. The script keeps it only
   if it passes the deterministic guardrails (90–180 Chinese chars, headline
   ≤30, no absolute claims, undersampled dimensions only with hedging, only
   flavor families present in the contract). If it prints violations, fix
   the text — do not weaken the guardrails.
5. Show the user what changed: new rating, which flavor families moved,
   whether the top-tier (Great/Loved) set changed, narrative source
   (model/fallback), plus the 证据基础 block.

Before adopting or publishing a refreshed profile/scorer, retain the previous
aggregate profile and run the repository's frozen candidate set against both
versions. Report every Fit, Novelty, rank, eligibility, recommendation, and
exact-tie change, and explain material movement from concrete new observations
or an intentional scorer/lexicon change. Unexplained movement is a regression.
Run Python, Swift, App/simulator, privacy, recovery, and App-versus-portable
parity tests before release. After an in-place iPhone install, run
physical-device E2E and verify store preservation. Independent Sol review is
optional and runs only when the user explicitly requests it.

### Importing an app export

The iPhone app writes exactly the format the parser reads — no hand
conversion. Run
`python3 .claude/skills/coffee-taste/scripts/inspect_app_export.py <store.json>`
first: it is read-only and reports usable verdicts, substantive notes,
bean-level verdicts, unmatched flavor terms, and the expected net gain.
Resolve what it flags (usually lexicon gaps) before merging, then pass
`--store <store.json>` to `refresh_profile.py`.

For a direct iPhone sync, run
`python3 .claude/skills/coffee-taste/scripts/refresh_from_iphone.py --repo <journal-repo>`.
The workflow copies the store read-only, reports the increment, keeps a private
backup, rebuilds the private dataset/profile, exports the aggregate-only App
profile, archives the aggregate profile being replaced under
`private/coffee_taste/profile_archives/<profile-id>/`, and refreshes the
installed portable skill. It never uninstalls the App or resets its container.

Two things the app data makes visible that flomo cannot:

- **Same coffee, different cups.** One bean can carry several brew logs with
  different verdicts (the user hit this with SAVAGE COFFEES RADIANCE: Loved
  then Ok on the same recipe). Brewing variance is part of the signal, not
  noise to be averaged away silently — surface it.
- **Bean-level vs brew-level verdicts.** `Coffee.verdict` is the user's
  settled view of the bean; `brewLogs[].verdict` is one cup. Both are
  imported; a bean-level verdict with no brew log gets weight 0.6 and a
  limitation noting no specific cup stands behind it.

## Workflow B — user provides candidate beans (recommend)

1. Parse the candidates into `private/coffee_taste/live_candidates.json` per
   `references/data-schemas.md`. When the input is several tables/screenshots,
   confirm the table→roaster mapping with the user if it's at all ambiguous —
   a mis-attributed roaster silently shifts scores.
2. Run `python3 .claude/skills/coffee-taste/scripts/recommend.py`
   (`--candidates <file>` for a one-off list; `--narrative <file>` to carry
   the current emotive summary into the report). The default
   `portable_profile` mode is the App-aligned persistent baseline. It prints
   best/frontier, exclusions, Fit/Novelty, matched families, bridges, novelty
   dimensions, and constrained recommendation reasons.
   Preserve the original seller descriptors. Scoring uses canonical family IDs,
   never a display-language string. Report every unmatched raw descriptor so a
   missing Chinese/English alias cannot be hidden by its translated duplicate.
3. Only when a private sensitivity view is useful, run the same command with
   `--mode private_full`. Label it separately and show its direct-history and
   private-roaster adjustments; never let it replace the portable baseline.
4. Compose the answer using the output format below. Ground every claim in
   the breakdown: descriptor categories, top_tier_hits, history_match, and
   the bonus numbers. Seller descriptors are claims, not facts — say so.

### Recommendation output format

For **best_supported_match**(稳妥之选) and **frontier_pick**(拓展之选), each:

```
### [Roaster - full bean name]

**推荐理由** — quote or faithfully translate the scorer-provided reason. It
may use only matched families, familiar bridges, and computed novelty
dimensions, and must retain: "Seller notes are claims, not guaranteed cup
results." If the top row belongs to a similar-fit band, call it one of the
top-fit options rather than a unique winner.

**私有敏感性（可选）** — only for an explicitly requested `private_full`
view: show the exact direct-history/roaster adjustment and label it as a
separate sensitivity, not the App score.
```

Always show one complete table covering every candidate: full roaster and bean
name, eligibility, Fit /100, Novelty /100, and any exclusion reason. Copy the
scorer's native precision and preserve exact ties. Do not omit the recommended
rows from the table merely because they are explained above it.

## Ground rules

- Full identifiers always: full bean names, full file paths, full commit
  SHAs. Never "the trial"/"那支豆子" when a specific name exists.
- Exact rebuy requires the same normalized full seller coffee name and roaster.
  Same farm, producer tokens, numeric-lot stem, or variety alone is never exact.
  Farm-only history overlap is a hint (1/3 weight),
  not a rating of this candidate. Don't oversell it in the 感性 part.
- Roasters are treated equally unless rated history exists (then a capped
  ±3 bonus applies). Never impose cross-roaster constraints.
- Fit/novelty are uncalibrated heuristics for ordering, not probabilities —
  present them as 排序信号, not 预言.
- Privacy: `private/`, `backups/`, `.generated/` stay out of git. Bean facts
  and like-level ratings are user-approved as non-sensitive (2026-07-19) and
  may be committed to `eval/coffee_taste/` when the user asks; the raw
  tasting history and generated reports stay private by default.
- If the pipeline and the user disagree (e.g. they loved a bean the prior
  scored low), the user is right — record the observation, then check
  whether a lexicon gap or a mis-parse explains the miss before touching any
  weights.
