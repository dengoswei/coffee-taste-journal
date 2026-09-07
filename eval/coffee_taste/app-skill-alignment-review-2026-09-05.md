# App / Portable Coffee Scoring Alignment Review — 2026-09-05

## Proposed decision

Adopt one deterministic `portable_profile` contract as the comparison baseline
for both iOS Discover and the installed `gos-coffee-taste` skill. Keep the
private direct-history and roaster adjustments as an explicitly labeled
`private_full` sensitivity view; they must not silently replace the shared App
ranking.

## Acceptance criteria (written before independent review)

1. Given the same 16-candidate fixture and aggregate profile, Swift and Python
   produce the same ranked IDs, exclusions, best pick, frontier pick, Fit,
   Novelty, and matched flavor-family IDs for every scored candidate.
2. The App resource and exported portable skill carry identical profile JSON,
   profile ID, and scorer version.
3. Compound descriptors prefer the longest semantic phrase: `杏仁` does not
   add stone fruit; `Apple Blossom` / `苹果花` does not add pome fruit. Non-
   overlapping terms such as rose + tea remain independently matchable.
4. Same farm/roaster/variety but a different named lot is never treated as an
   exact rebuy. It may receive only the configured farm-only weak adjustment.
5. Recommendation explanations mention only matched families, familiar
   bridges, and computed novelty dimensions, and state that seller notes are
   claims rather than guaranteed cup results.
6. Phone sync is recoverable and private: read-only device copy, private backup,
   atomic snapshot replacement, no uninstall/reset, and only aggregate profile
   data enters App/portable skill resources.
7. Relevant Python and Swift regression suites pass.

## Unweighted evidence

- Candidate contract: 16 candidates; 15 scored and Boulder Blend excluded on
  both implementations for lacking a recognized flavor family.
- Exact parity test: 15/15 scored candidates have zero Fit delta, zero Novelty
  delta, and identical family sets; full ranking, best, frontier, and the one
  exclusion are identical.
- Shared choices: Don Eduardo Estate Washed Catuai and Savage Washed Caturra
  are exact co-top matches; Takesi Java is the distinct exploration pick.
- App and staged portable skill `profile-prior.json` SHA-256:
  `57bd7dae66e2a3aa36cff1362086a33128f896acbf999bc6bf9f4c0bb41db32e`.
- Canonical unsigned profile SHA-256 / profile ID:
  `691d827302165227ecdb7e7d6c299e49c80a10323cb4d2575dae1a138f8851ab`.
- Aggregate evidence: 64 rated observations after the new iPhone snapshot and
  cross-source deduplication.

## Evaluator and implementation sources

- `scripts/portable_coffee_rank.py`: Python reference contract.
- `Sources/CoffeeJournalCore/BeanExplorerScoring.swift`: Swift implementation.
- `scripts/evaluate_discover_portable_alignment.py`: freezes Python expected
  results for the 16-candidate fixture.
- `Tests/CoffeeJournalCoreTests/BeanExplorerScoringTests.swift`: exact Swift
  parity gate.
- `.claude/skills/coffee-taste/scripts/refresh_from_iphone.py`: phone-to-profile
  refresh workflow.
- `eval/coffee_taste/app-skill-alignment-test-evidence-2026-09-05.md`: exact
  artifact hashes, test results, and closure of the first review's conditions.

## Alternatives considered

- Continue using Ark text normalization for every candidate: rejected because
  identical raw candidates produced materially different family mappings over
  repeated runs.
- Embed private coffee identities/history in the App: rejected because it
  expands privacy exposure and makes a portable profile non-portable.
- Keep separate App and skill exporters: rejected because they previously used
  different scorer-version meanings and different roaster statistics.

## Constraints and leakage boundaries

- Seller descriptors are unverified claims, not tasting outcomes.
- Raw observations, coffee identities, notes, dates, and brew details remain
  under gitignored `private/`; review inputs contain aggregate counts only.
- The current dataset is self-selected and has no Disliked ratings, so Fit is an
  ordering signal, not a calibrated probability.
- Provenance, accolades, and price do not move Fit.

## Known unknowns

- OCR/extraction errors can still alter the candidate text before scoring.
- The deterministic lexicon is intentionally finite; wholly unknown terms may
  still require remote fallback and explicit review.
- CoreDevice availability can transiently fail; the refresh script retries but
  cannot repair an unplugged/untrusted phone.
- Prospective drinking outcomes are still required to validate recommendation
  quality; this review concerns reproducibility and semantic correctness.
