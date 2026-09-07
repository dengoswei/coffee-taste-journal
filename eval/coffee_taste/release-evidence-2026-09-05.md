# Coffee Taste release evidence — 2026-09-05

## Decision and identities

- Release gate: previous-profile archive, frozen old/new score review, automated
  tests, privacy audit, exact App/portable parity, then post-install physical
  iPhone E2E with store preservation.
- Previous profile/scorer: `0baa7bac874e6da3365bdf9778dd760e154f34bf42b2089b5b2ac291c8f9c54d`
  / `0e445b82063751dcecf40beb35d39255a7f219c6b0a00bd0bb1a67aff5a88bd4`.
- New profile/scorer: `ae53989847959cd6f6f7155f9e7901bde16b2de479e120ff0c55143b4bb4ab2d`
  / `a0879af4a31c53dcf220a69abf3be9d1d77134f05ecf28a62287f7d8bb47c0c4`.
- Dataset: 80 observations / 75 entities / 64 rated observations. The iPhone
  increment contributed 13 brew logs: Loved 1, Liked 7, Ok 5.
- The previous aggregate profile is retained under
  `eval/coffee_taste/profile-archives/`; the complete frozen shortlist review is
  `eval/coffee_taste/profile-score-diff-0baa7bac-to-ae539898.md`.

## Automated evidence

- Python: 95 passed, 0 failed.
- Swift package: 65 passed, 0 failed.
- iOS simulator: 78 passed, 0 failed on iPhone 17 / iOS 26.5.
- App versus portable: 15/15 scoreable candidates have exact Fit and Novelty
  parity; Boulder Blend is identically excluded.
- Privacy: 24 App/skill artifacts audited against 1,545 protected private
  values over 593,280 encoded checks; 7,296 sentinel cases passed; 0 private
  matches. App and skill aggregate profile SHA-256 are identical.

## Review boundary

No independent Sol review is required by this release gate, and none is claimed
for this release. Any future Sol review is optional and runs only when the user
explicitly requests it with a chosen reasoning effort.

Physical-device E2E is intentionally post-install evidence and must be recorded
after the in-place release completes.
