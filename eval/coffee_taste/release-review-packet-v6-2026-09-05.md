# Coffee alignment release review packet v6 — 2026-09-05

## Proposed decision

Approve the exact release manifest for installation on the connected iPhone and
for replacement of the installed `gos-coffee-taste` skill. The App and portable
skill use one deterministic aggregate-profile baseline. Private direct-history
effects remain a separately labeled sensitivity view and are not App scores.

## Acceptance criteria, frozen before this review

1. The release manifest, subject manifest, test evidence, privacy audit, App
   bundle, and skill tree are mutually hash-bound; every nested code object has
   an exact successful signature result.
2. Device snapshot preparation and every durable install phase resume safely;
   final recovery rechecks installed identity, exact skill tree, and unchanged
   phone-store hash.
3. Only the exact portable profile schema and allowlisted aggregate feature
   domains may carry profile data. Every private identity composite, ID,
   provenance reference, date, note, and context value is checked across UTF-8,
   UTF-16LE, UTF-16BE, and JSON-escaped UTF-8.
4. Tests and privacy audit verify the same predeclared subject hashes before and
   after execution.
5. Extraction prompt lineage, remote mapping provenance, exact-name and
   farm-only history, exclusions, exact ties, and co-top reasons are explicit
   and covered by named adversarial tests.
6. The previously established 16-candidate parity remains exact: same ranking,
   co-top set, frontier, exclusion, Fit, Novelty, and family IDs.

## Unweighted results

- Python: 90 tests passed.
- Swift package: 65 tests passed.
- iOS Simulator: CoffeeJournalCoreTests 65 and CoffeeJournalAppTests 13 passed.
- Portable parity: 15/15 scored candidates have zero Fit and Novelty delta and
  identical family sets; Boulder Blend is identically excluded.
- Privacy: 24 release files, 1,545 protected scalar/component/composite values,
  593,280 raw/normalized encoding checks, 4,252 individually adjudicated
  collisions with a complete inventory, a 1,152-case end-to-end sentinel
  matrix, and zero unapproved private matches.
- Nested signature verification: App, main executable, two dylibs, framework,
  and framework binary each exit 0 with their exact raw result bound.

## Design and implementation boundaries

- `BeanExplorerExtractionContract.swift` defines the approved extraction prompt
  hash. `BagPhotoScanner.swift` records that hash as extraction lineage.
  `BeanExplorerSession.swift` fails closed at both begin and commit if lineage is
  absent or differs from the approved hash.
- Only local deterministic descriptor mapping is accepted. Remote and
  caller-supplied family mappings are ignored even if the family ID is valid;
  an unknown seller term is excluded pending a reviewed lexicon update.
- Origin/process normalization is local at the scoring boundary. Remote
  normalized origin/process text cannot replace the visible extracted inputs.
- Portable and App scores contain no private history adjustment. The
  `private_full` entry point begins with the same portable baseline and exposes
  a separately named history adjustment. Exact history requires full normalized
  seller name plus roaster compatibility; same-farm different lots get only the
  one-third farm-only weight.
- Exact Fit+Novelty ties are retained as co-top candidates, and every co-top gets
  a deterministic reason. Reasons refer only to computed familiar bridges and
  novelty dimensions, and disclose that seller notes are claims.
- The refresh workflow copies iPhone data read-only, stages all derived outputs,
  and atomically publishes the store, dataset, private profile, App resources,
  generated Swift contract, and staged portable skill. It retains private data
  only under `private/` and emits aggregates to App/skill resources.

## Release evidence and limitations

The exact subject and release manifests are separate to avoid circular evidence:
tests and audit bind to the subject; the final release manifest binds that subject
plus the raw test and audit artifacts. The installer verifies both manifests,
all source/tree hashes, evidence hashes, the independent approval gate, exact
signing metadata, and exact nested signature results before mutation.
After launch, the App writes its embedded release-source identity to an
ephemeral device-container receipt only after reading a fresh random installer
challenge; it clears the old receipt first and echoes the nonce. Every normal
and recovered installation rejects stale receipts and verifies that
release-unique identity in addition to bundle ID/version. At every durable and
recovery boundary, a mismatched phone store is restored from the exact
pre-install snapshot and copied back again for hash verification before the
workflow may terminate.

The data are self-selected and contain no Disliked ratings. Fit is a relative
ordering signal, not a probability. Seller descriptors are not tasted outcomes.
OCR can still be wrong before user confirmation, and prospective cups are needed
to validate real-world recommendation quality.
