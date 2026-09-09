# Project Working Rules

## Coffee Taste Release Gate

For a release that changes the taste profile, scorer, recommendation logic, or
their shared vocabulary:

1. Archive the previous profile and record its profile/scorer identities.
2. Run the frozen candidate test set against both old and new profiles. Report
   every rank, Fit, Novelty, eligibility, and recommendation change before
   adoption, including unchanged results and exact ties.
3. Explain material changes from concrete incremental observations or an
   intentional scorer/lexicon change. Treat unexplained changes as regressions.
4. Run Python, Swift, App/simulator, privacy, recovery, and App-versus-portable
   parity tests. After an in-place iPhone release, run physical-device E2E and
   verify that the pre-release user store is preserved.

Independent Sol review is optional and never a default release blocker. Run it
only when the user explicitly asks for it, using the reasoning effort requested
by the user. Never send raw personal records; review inputs must be audited,
aggregate, or privacy-sanitized. Treat the reviewer as a critic, not an
authority, and verify its factual claims against repository evidence.

## Taste and Discover Product Rules

- Treat the large taste-profile artwork on the Taste screen as the primary
  Discover entry point. Do not add a separate redundant Discover card unless a
  new navigation requirement justifies it.
- Keep implementation metadata such as profile IDs, scorer versions, snapshot
  dates, hashes, and cache identities out of user-facing copy. These identities
  remain available in manifests, diagnostics, and release evidence.
- Render Taste statistics from the verified bundled profile resource. Do not
  duplicate profile counts or family statistics as handwritten UI constants.
- Present uncertain preference dimensions under `Still unknown` as an aligned
  signal-and-next-evidence table. Give the user a concrete, consistent way to
  record the missing evidence. Preserve these observations as source data, but
  do not score them until the profile pipeline intentionally supports the
  dimension and has sufficient evidence.
- Extract optional roast level, body, finish, acidity, bitterness, and adjacent
  seller sensory wording on a best-effort basis. Missing or malformed optional
  sensory fields must never block bean import, candidate eligibility, or
  ranking. Preserve the source-language wording alongside any derived
  normalization so historical records can be reprocessed later.
- Keep seller claims separate from first-person cup observations. Seller claims
  may describe a bean, but only rated cup observations count toward `Still
  unknown` preference coverage; neither source affects scoring until a
  versioned profile change deliberately enables it.

## Discover Cache Compatibility

Persist the extraction-contract hash, profile ID, and scorer version with each
Discover session, then choose cache reuse by the identity that changed:

- Treat photos added together as one extraction batch. Run taste-profile
  matching and ranking once, only after every photo in that batch has reached a
  terminal success, failure, or cancellation state. Later additions or retries
  rerank only when they change the candidate-set signature.
- Bound extraction concurrency by the product's image-source limit. Do not add
  a smaller arbitrary concurrency cap without a measured API, memory, or device
  constraint.

1. If all three identities match, reuse Extract, normalization, and Rank.
2. If only the profile or scorer identity changed, preserve package photos and
   extracted candidates, invalidate normalization/profile/ranking results, and
   rerank with the current verified profile.
3. If the extraction contract changed incompatibly, discard the Extract cache
   as well and require fresh extraction. A missing extraction identity in a
   legacy snapshot is not by itself proof of incompatibility; preserve its
   extraction and rerank.

Cover every branch with regression tests. After an App update, verify on a
simulator and, when releasing to iPhone, through an in-place physical-device
E2E that the expected cache layer was reused or invalidated and the user store
was preserved.

## Skill routing

When the user's request matches an available skill, invoke it via the Skill tool. When in doubt, invoke the skill.

Key routing rules:
- New product requirements, product analysis, brainstorming, or feature iteration → invoke /office-hours before implementation
- Strategy/scope → invoke /plan-ceo-review
- Architecture → invoke /plan-eng-review
- UI/interaction design exploration → invoke /design-consultation
- Approved product/design plan review → invoke /plan-design-review for UX or /plan-eng-review for architecture
- Full review pipeline → invoke /autoplan
- Bugs/errors → invoke /investigate
- QA/testing site behavior → invoke /qa or /qa-only
- Code review/diff check → invoke /review
- Visual polish → invoke /design-review
- Ship/deploy/PR → invoke /ship or /land-and-deploy
- Save progress → invoke /context-save
- Resume context → invoke /context-restore
- Author a backlog-ready spec/issue → invoke /spec
