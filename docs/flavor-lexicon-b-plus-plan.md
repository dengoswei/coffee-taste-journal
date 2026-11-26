# B+ Controlled Coffee Flavor Lexicon

Date: 2026-09-11  
Status: Released to physical iPhone; all release gates passed

## Goal

Reduce unrecognized seller flavor notes without allowing a model, remote API, or
unreviewed web term to change Fit or Novelty. The App continues to score only
against a deterministic, bundled vocabulary.

The first release focuses on concrete fruit names and bilingual aliases because
they are frequent, structurally classifiable, and map to existing scorer families.

## Decisions

- Use World Coffee Research terminology as the coffee-sensory reference frame.
- Use FAO AGROVOC concepts, labels, alternate labels, and hierarchy as the first
  machine-readable candidate source. Record its CC-BY IGO attribution.
- Use official regional sources only to fill real locale gaps, such as
  `猕猴桃 / 奇异果`.
- Treat Cup of Excellence and roaster descriptions as gap-finding corpora only.
  Their terms never enter scoring automatically.
- Keep all network access in an offline maintenance script. The iOS App remains
  fully offline and bundles only reviewed aliases.
- Map a term only when it has an explicit reviewed target among the existing
  flavor families. Do not collapse every fruit into `fruit.tropical`.
- Preserve single-character Chinese flavor notes when they are the complete
  descriptor, but do not let a one-character alias match inside a longer word.

## What Already Exists

- `scripts/build_coffee_taste_dataset.py` owns the category vocabulary used to
  derive personal profile statistics.
- `scripts/portable_coffee_rank.py` exports that vocabulary into the portable
  profile and performs deterministic local matching.
- `Sources/CoffeeJournalCore/BeanExplorerScoring.swift` independently implements
  the same matching contract for the App.
- `scripts/export_app_taste_profile.py` generates profile identities, parity
  fixtures, and the compiled Swift contract.
- The release tooling already archives the prior profile, compares frozen
  candidates, audits privacy, checks Python/Swift parity, and supports in-place
  iPhone installation with store verification.

The implementation extends these paths. It does not add a second runtime scorer.

## Data Flow

```text
FAO AGROVOC API + reviewed regional sources
                    |
                    v
      offline candidate snapshot/report
                    |
           explicit concept review
                    |
                    v
     bundled curated alias supplement
                    |
                    v
 existing CATEGORY_TERMS -> portable profile -> Swift/Python scorers
                    |
                    v
        frozen old/new release comparison
```

## Matching Contract

1. Normalize Unicode with NFKC, lowercase, and collapse whitespace.
2. Match ASCII aliases on alphanumeric token boundaries.
3. Match CJK aliases of two or more characters as phrases.
4. Match a one-character CJK alias only when it is the entire descriptor.
5. Prefer the longest non-overlapping phrase.
6. Allow the same complete phrase to map to multiple families only when that
   overlap is already explicitly curated.
7. Ignore remote or caller-provided family IDs during scoring.

## Failure Modes

| Failure | Handling | Verification |
| --- | --- | --- |
| Source API unavailable or changes shape | Offline crawl fails with no bundled vocabulary mutation | Unit test with malformed and incomplete snapshots |
| One source label is ambiguous | Concept remains deferred; it cannot affect scoring | Curation validation and explicit status report |
| One Chinese character matches inside another fruit | Single-character whole-descriptor rule | Python and Swift regression tests |
| One alias is assigned to conflicting families | Curation validation fails before profile export | Python validation test |
| Vocabulary changes a frozen candidate unexpectedly | Release comparison reports every score/rank/eligibility change | Existing old/new release gate |
| App and portable scorer disagree | Generated parity fixtures and Swift/Python parity fail | Existing parity suites |

No new failure is silent at runtime: unmatched source wording remains visible in
the existing `Unrecognized flavor notes` report and does not affect Fit.

## Test Coverage Plan

```text
OFFLINE PIPELINE                                  SCORING CONTRACT
[+] parse AGROVOC snapshot                       [+] ASCII boundaries
  +-- valid concept/labels                         +-- existing exact token tests
  +-- missing optional Chinese label               +-- plural and alias cases
  +-- malformed response fails closed            [+] CJK matching
[+] apply reviewed concept map                     +-- multi-character phrase
  +-- accepted -> one existing family              +-- one-character exact note
  +-- deferred -> no bundled term                  +-- one-character substring rejected
  +-- conflicting alias -> validation error       [+] cross-language parity
[+] emit deterministic report                      +-- Python family result
  +-- stable ordering and source metadata           +-- Swift family result
```

The full Python unit suite, Swift package tests, iOS simulator tests, privacy
audit, recovery checks, and frozen old/new comparison remain release requirements.

## Implementation Tasks

- [x] Add a reviewed flavor-concept supplement with per-entry provenance.
- [x] Add an offline AGROVOC candidate crawler and deterministic report format.
- [x] Apply the single-character CJK whole-descriptor rule in both scorers.
- [x] Add Python and Swift regression tests for accepted aliases, deferred terms,
      conflicting mappings, and CJK false positives.
- [x] Regenerate the bundled profile and parity artifacts.
- [x] Run and record the frozen old/new comparison and automated release gates.

Sequential implementation, no parallelization opportunity: the crawler,
curation data, profile generation, and parity fixtures share one vocabulary
contract and should land in that order.

## NOT in Scope

- Runtime network lookup or model-based flavor classification: either would make
  the score non-deterministic and bypass the reviewed profile identity.
- Automatic ingestion of every AGROVOC fruit: botanical taxonomies do not always
  match sensory families; dates and olives are concrete counterexamples.
- A new `fruit.other` scoring family: no rated profile statistics exist for it.
- Scraping the entire commercial coffee web: it has no completeness guarantee and
  creates licensing, robots, drift, and marketing-language quality problems.
- Reclassifying seller claims as first-person tasting evidence.

## Engineering Review

- Scope challenge: accepted as-is. The existing export and parity pipeline is
  reused; the change adds no runtime service.
- Architecture: no open issues. Network collection and shipped scoring data are
  separated by an explicit review boundary.
- Code quality: no open issues. One curated supplement avoids duplicating the
  complete legacy vocabulary while giving every new alias provenance.
- Tests: the single-character CJK false-positive path is a mandatory regression
  test; all other new branches have explicit tests above.
- Performance: no open issues. Runtime matching remains bounded by a small bundled
  vocabulary; network and ontology traversal happen only offline.
- Critical silent failure gaps: 0.

## Execution Evidence

- AGROVOC audit: 103 fruit concepts examined, 62 explicitly accepted, 41
  deferred, and no deferred concept can enter scoring automatically.
- Frozen comparison: all 22 candidates were reported. Eligibility was unchanged;
  one candidate had an intentional score change. SEY Sike Bokasso moved from
  rank 20 to 10 (Fit 65.6 to 69.0, Novelty 18.3 to 26.7) because `柠檬草` now
  maps to `spice_herbal` instead of incorrectly matching the `柠檬` citrus
  substring. Ten other candidates shifted down one rank with unchanged scores.
  The top Fit pick stayed unchanged; the frontier pick intentionally changed to
  Sike Bokasso. Existing score ties remain exact and deterministic.
- Python: 116 tests passed.
- Swift Package: 86 tests passed; `CoffeeJournalCoreChecks` passed.
- Xcode: iPhone 17 Simulator test action passed.
- Privacy and recovery paths passed through the repository's Python release
  regression suite.
- Physical iPhone 15 Pro release passed: the installed App answered the fresh
  release-identity challenge, and the pre/post store SHA-256 remained
  `c1918e33dcab30b824c7bfb678f846a1dcba3f858bfc28fffbd353b00c46fda9`.

### 2026-09-18 reviewed seller-card alias increment

- Added seven reviewed seller-note mappings without adding a runtime model:
  `蜜饯橙皮` -> `fruit.citrus`; `成熟核果` -> `fruit.stone`; `帚石楠` ->
  `floral`; `马里恩莓` and `红莓` -> `fruit.berry`; `煎茶` -> `tea`; and
  `水蜜桃莉` -> `fruit.stone`. The last term is preserved as the exact seller
  wording and is mapped only because the same package card labels it as French
  `Pêche`; no general typo-repair rule was introduced.
- Seller-card aliases have separate provenance from AGROVOC concepts. Validation
  rejects missing provenance, empty aliases, and cross-family alias conflicts.
- Profile `3b37be56...` was archived before regeneration. The new profile is
  `c7cea6a0...`; the scorer remains `c5bcb9e6...`.
- The 22-candidate frozen comparison reports every candidate. Twenty are exactly
  unchanged. `sey_raro_boda_uraga_landrace_washed` intentionally moves from
  rank 21 to 20 (Fit 63.8 to 66.8; Novelty remains 10.0) because `成熟核果` is
  now recognized. `sey_demeka_becha_landrace_washed` keeps Fit 66.7 and Novelty
  10.0 but shifts from rank 20 to 21. Eligibility, top Fit, frontier, and all
  existing ties remain unchanged.
- Verification passed: 119 Python tests, 86 Swift Package tests, 34 iPhone 17
  Simulator tests, exact App-versus-portable profile parity, privacy sentinels
  with zero private matches, and the release recovery/store-restoration tests.
  No physical-iPhone install was performed for this maintenance change.

### 2026-10-31 reviewed seller-card alias increment

- Added aliases from the Discover `Unrecognized flavor notes` card, with provenance
  `reviewed_discover_seller_cards_2026-10-31`: `ginger`, `姜`, `生姜`, `黄姜`, `甜黄姜`
  -> `spice_herbal`; `lilac`, `丁香花`, `紫丁香` -> `floral`; `杏儿` -> `fruit.stone`.
  No scoring family was added. Bare `丁香` stays unmapped because it also names clove;
  `姜` matches only as a whole descriptor; `杏仁` stays `cocoa_nut`.
- `中低酸度`, `中等酸度`, `中低酸度咖啡`, and `非常甜` are seller intensity claims, not
  missing flavors. They stay in the seller's words, are archived as seller sensory, are
  absent from the unrecognized report, and match no family, so they cannot move Fit.
  This changed scorer output, so the scorer contract moved to version 10.
- Profile `3e44143b...` was archived before regeneration. The new profile is
  `e4cf3780...`; the scorer moved from `066aabb4...` to `526fcbae...`. Statistics and
  scoring configuration are identical. The full old/new rows are in
  `eval/coffee_taste/flavor-lexicon-score-diff-2026-10-31.json`.
- All frozen sets are unchanged. Only the screenshot-derived fixture
  `eval/coffee_taste/discover-unrecognized-notes-2026-10-31.json` changes, as the aliases
  intend.
- Verified on Linux only: Python suite and the score comparison. Swift, simulator, and
  device gates remain open for this increment.

## GSTACK REVIEW REPORT

| Review | Trigger | Why | Runs | Status | Findings |
|--------|---------|-----|------|--------|----------|
| CEO Review | `/plan-ceo-review` | Scope & strategy | 0 | not run | Not required for this bounded vocabulary extension |
| Codex Review | `/codex review` | Independent 2nd opinion | 0 | not run | Optional and not requested |
| Eng Review | `/plan-eng-review` | Architecture & tests (required) | 1 | CLEAR | 0 unresolved issues, 0 critical gaps |
| Design Review | `/plan-design-review` | UI/UX gaps | 0 | not run | No new UI |
| DX Review | `/plan-devex-review` | Developer experience gaps | 0 | not run | Not required |

**VERDICT:** ENG CLEARED - implemented and automated gates passed.

NO UNRESOLVED DECISIONS
