# Coffee alignment release review packet v7 — 2026-09-05

## Proposed decision

Approve the exact release manifest for an in-place installation on the connected
iPhone and replacement of the installed `gos-coffee-taste` skill. App and skill
use one deterministic aggregate-profile baseline. Private direct-history effects
remain a separately labeled sensitivity view and are not App scores.

## Acceptance criteria, frozen before this review

1. All source, App, skill, evidence, profile, scorer, signing, release identity,
   and private-dataset commitments are exact and mutually hash-bound.
2. A missing, unreadable, or changed phone store is restored only from an
   authenticated pre-install JSON snapshot, then copied back and hash-verified
   while the App remains terminated.
3. The protected-field matrix is derived from the real dataset extractor, and
   its artifact taxonomy is derived from every exact file in the App and skill
   release manifests. No hand-maintained subset is accepted.
4. Every Python candidate scoring or recommendation-evaluation boundary derives
   flavor families locally from descriptors and ignores caller-supplied
   `pre_matched_families` and `descriptor_categories`.
5. The 16-candidate fixture has identical eligibility, families, Fit, Novelty,
   ranking, co-top set, frontier pick, and deterministic reasons on both sides.
6. Python, Swift package, iOS Simulator, privacy, signature, interruption, and
   recovery regressions pass against the same frozen subject.

## Unweighted results

- Python: 92 tests passed.
- Swift package: 65 tests passed, zero failures.
- iOS Simulator: 78 tests passed, zero failures, on iPhone 17 / iOS 26.5.
- Portable parity: 15 scored candidates and one identical exclusion; App and
  portable expected values are the same exact fixture, with zero score delta.
- Privacy: 24 release artifacts, 1,545 protected values, 593,280 exact encoded
  comparisons, 4,252 individually retained/adjudicated collision rows, and zero
  unapproved matches.
- Sentinel matrix: 19 field classes derived from `protected_values`, including
  `entities[].observation_ids`, times all 24 manifest artifacts, times all 16
  normalization/encoding forms = 7,296 passing cases.
- Private dataset commitment: schema 1, 80 observations, 75 entities, SHA-256
  `7250dc3c51926def6c4feb68298a0e75e2a8d0d5509ebb388b7228658e5df407`.
- Nested signature checks pass for the App, executable, two dylibs, framework
  directory, and framework binary.

## Prior blocking conditions and remediation

- Store restoration now validates the local snapshot hash and JSON shape before
  any write. It terminates the App first, treats missing/unreadable/current-hash
  failures as restoration conditions, and validates the copied-back store before
  returning. Tests cover missing, unreadable, changed, corrupted-snapshot, every
  durable phase, and every external-effect interruption boundary.
- The privacy sentinel axes come from the live extractor and exact subject
  `skill_files`/`app_files`. The audit includes its complete collision inventory
  in an interned lossless representation and is 109,653 bytes, so the exact audit
  is supplied to this review rather than summarized away.
- The frozen subject and audit carry the exact private dataset commitment. The
  installer rechecks the dataset hash before any mutation, preventing review of
  one profile history followed by installation against another.
- `portable_coffee_rank.score_candidate`, private `candidate_prior`, the shipped
  skill entry point, analog enrichment, and recommendation grounding all derive
  families locally. Adversarial tests inject both forbidden family fields and
  verify citrus descriptors cannot be changed into berry-family evidence.
- All sources and all evidence were regenerated and rebound after remediation.

## Product and evidence boundaries

- Candidate descriptors are seller claims, not tasted cup outcomes. Reasons say
  this explicitly and only cite computed familiar bridges or novelty dimensions.
- Exact score ties are preserved. Don Eduardo Washed Catuai and Savage Washed
  Caturra are co-top; Takesi Java is the frontier pick.
- Portable/App scoring contains no coffee identity, note, date, brew detail,
  direct-history adjustment, or roaster affinity. `private_full` is a separate
  Mac-only sensitivity and begins from the exact portable baseline.
- The data are self-selected and contain no Disliked records. Fit is a relative
  ordering signal, not a probability or expected cup score. Prospective blind
  cups are still required to validate recommendation quality.

## Release mechanics

The subject manifest freezes all code and trees. Tests and privacy audit verify
that subject before and after execution. The final release manifest binds the
subject and evidence. Installation requires an approval gate bound to that exact
release manifest, exact tree verification, exact nested signing results, and a
fresh random challenge/receipt proving the installed App contains the reviewed
release-source identity. Installation is in-place; it never uninstalls or resets
the App, and every boundary revalidates the phone store.
