# Compact Current Drinking timing cue

Implemented the approved compact card: thumbnail, existing bean identity, grams remaining, a saturated roast-age strip and a D-number marker. The whole native list row receives a pale stage tint. Status explanations, roast date, suggested dates, sources and adjustments live in Bean Detail. Existing navigation, swipe actions and oldest-roast-first ordering are preserved.

## Confirmed implementation

- D0 is the local roast calendar day. D60 caps the position only; D89 remains labelled D89 with a continuation arrow. Missing/future dates have no misleading ready marker.
- Minimum rest, suggested start and suggested end are independent. An explicit suggested end is inclusive. Beyond it the colour softens, without an expiry warning.
- A reviewed local JSON catalog is decoded once; opening Beans makes no search request. The initial entries cover La Cabra, Elm, explicitly confirmed Sample omni roasts and April. Unknown or inapplicable guidance uses an estimated D14 start with no invented end or ageing boundary.
- Existing bag-specific restDays takes precedence. A dedicated rest-setting sheet updates only that bag's existing restDays field and re-reads the latest bag before saving. Reading the list/detail requires no schema migration or store writes.
- Fit, Novelty, scoring, profile identity and Discover extraction contracts were not changed by this feature.

The initial catalog is an offline reviewed snapshot. Runtime refresh, automatic negative caching, cold/frozen rules, opening-date timers and per-bag catalog-version pinning are not part of this release. Later material catalog updates require the version-pinning path described in the interaction proposal. No complete verified rule was found for the additional roasters in the bounded follow-up search; irrelevant processing/fermentation durations were not imported as rest advice.

## Verification

- Swift: 96 tests passed, including eight new calendar/precedence/scope/data-preservation tests.
- Simulator: 140 passed, zero failed, one skipped because the simulator had no existing active bags for the read-only on-device-store rendering check. Bundled guidance, compact rendering, capped day markers, legacy decoding, Discover recovery and scoring parity checks passed.
- Inspected actual SwiftUI card image attachments at D24 and D89. Both preserve the compact layout; D89 remains visible at the capped right edge.
- Built and verified the current-source iPhone App and bundled taste-profile resources. Development profile expires 2026-10-27T15:14:38Z.
- Installed in place over com.dengos.CoffeeJournal. No uninstall or container reset.
- Exported the iPhone store before and after installation: files are byte-identical. All 43 coffees, 44 bags and 37 brew logs are preserved.
- Physical-device launch and interactive/list/detail E2E remain pending: iOS explicitly rejected launch because the phone was locked. The waiting test process was stopped after the unlock checkpoint; no pass is claimed for those checks. Resume only after unlocking the device.

An initial build registration mistake placed new source references in the wrong project sections. It was corrected before installation; the corrected simulator build and iPhone build passed. No failed build was installed.

Evidence, logs, private store backups and test attachments are kept under ignored `.generated/drinking-window-implementation/`. No personal records or search credentials were added to distributable resources. No commit or push was performed.
