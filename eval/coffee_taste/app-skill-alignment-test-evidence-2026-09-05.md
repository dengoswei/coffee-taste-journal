# App / Portable Alignment Test Evidence — 2026-09-05

## Frozen release

- Base commit: `42b3f8091aabe7da47df2d6015f154ea31db8db5` (reviewed worktree changes are bound file-by-file).
- Profile ID: `691d827302165227ecdb7e7d6c299e49c80a10323cb4d2575dae1a138f8851ab`.
- Scorer version: `6015b11fbf6292176c3496b37c4ae0e5fe5c9a201e4ea43fa23ed74486a6955b`.
- Exact source, staged-skill, signed-App, profile, fixture, and CodeResources
  hashes are in `eval/coffee_taste/reviewed-release-manifest-2026-09-05.json`.
- `install_reviewed_coffee_release.py` refuses any hash mismatch, requires the
  exact Sol gate for the manifest scope, verifies the code signature, installs
  the exact signed App, launches it, proves the phone store is byte-identical
  before/after, atomically publishes the skill, and rechecks installed hashes.
- Manifest verification against the current repository, staged skill, and
  signed App returned `status=verified` before review.

## Unweighted results

- Python: 79/79 passed.
- Swift package: 65/65 passed.
- iOS simulator: Core 65/65 and App 13/13 passed.
- Signed physical-device build: BUILD SUCCEEDED.
- Development-signature verification accepts only the exact local
  `CSSMERR_TP_NOT_TRUSTED` chain diagnostic after checking the signed bundle
  identifier; all other signature failures remain fatal. The release manifest
  independently binds signed executable, dylib, CodeResources, and resources.
- Portable skill validator: valid.
- User fixture: 16 candidates; 15 scored, one excluded. App and portable scorer
  match exactly for ranking, every score, every family, every novelty dimension,
  every candidate reason, best/frontier roles, exact co-top IDs, and exclusion.

## Review condition closure

1. Exact history now requires identical normalized full seller name plus
   roaster. Adversarial numeric-lot and crop-year tests cannot receive exact
   credit; same farm is only weak farm-level evidence.
2. Both implementations use the same input contract: deterministic recognized
   descriptors win; remote-only mappings are accepted only for bundled family
   IDs; unknown IDs, unresolved fields, and missing provenance fail closed.
3. Shared fixtures cover remote-only terms, `cocoa_nut`, `fruit.pome`, explicit
   multi-origin missing origin, Unicode normalization, boundaries, rounding,
   ties, and every scored candidate explanation.
4. Phone store, dataset, private profile files, App resource tree, generated
   Swift contract, previous-store backup, and staged skill are built without
   touching live targets, fsynced, and published under one durable journal.
   Failure injection and simulated abrupt termination after every switch prove
   full-generation rollback; successful publication proves stale removal.
5. Build and installation are bound to the reviewed manifest and gate. The
   install program performs both preflight and post-install verification.
6. Python CLI and `recommend.py` require the compiled scorer version and
   recompute the profile digest. Swift requires the same compiled scorer
   constant; the App hashes the Python-canonical unsigned profile and verifies
   semantic equality with the decoded runtime profile.
7. `private_full` is now exactly the shared portable baseline plus a separately
   named direct-history adjustment. Seller-quality and private-roaster bonuses
   are zero rather than silently changing `profile_fit_score`.
8. Multi-origin missing origin adds neither novelty score nor origin novelty
   prose. Exact top ties are emitted as `top_fit_candidates` and the App renders
   each as `Provisional co-top match`.
9. The private sensitivity path consumes the exact App profile as its baseline;
   regression tests prove identical profile Fit/Novelty before the separately
   named direct-history adjustment. Roaster and seller-quality adjustments are
   zero.
10. Portable entry points no longer manufacture confirmation or field
    provenance. An end-to-end CLI fixture with missing provenance is excluded.
11. The installer rejects a same-scope Sol gate unless its preregistration
    contains the exact release-manifest digest. The manifest additionally binds
    the installer and gate verifier hashes; replay/tamper tests pass.
12. Skill and App bundles now use exhaustive regular-file manifests and reject
    extras or symlinks. Signing verification binds bundle/version, Team ID,
    exact entitlements, provisioning UUID/name/team, and post-install device
    bundle identity. The verifier dependency closure includes the gate runner,
    verifier, and immutable protocol specification.
13. Publication uses durable `switching` and `committed` states: recovery rolls
    every target back before commit and finishes every target forward after
    commit. Distinct-generation tests cover interruption after every switch and
    during cleanup. Device+skill installation has a durable resumable journal;
    an injected device-install interruption resumes from `skill_installed`.
14. `private_full` first applies the portable eligibility/provenance contract,
    then reuses its tie and familiar-bridge frontier resolver on personalized
    scores. Its persistent artifact includes mode, profile/scorer identity,
    exclusions, all exact top ties, portable baselines, and named history
    adjustments.
15. Recommendation prose now makes recurrence claims only for actual
    `familiar_bridges`, never invents a novelty dimension, and emits a reason
    for each exact co-top candidate. Remote normalization cannot overwrite
    origin/process score inputs; extraction prompt hash drift fails closed at
    both begin and commit.
16. `release-test-results-2026-09-05.json` contains unedited stdout/stderr and
    exit codes for all three regression commands. The exact-artifact privacy
    audit checked 24 App/skill files against 76 private identity/note values,
    found zero matches, and allowlisted every aggregate family/origin/process.
    Both evidence artifacts are hash-bound in the release manifest.

No raw phone data, coffee identity history, free-text tasting notes, or brew
dates are included in this evidence.
