# Product Development TODO

Last reconciled: 2026-09-09

This is the persistent follow-up list for the MAVO, Log Cup, Taste Memory, and README work discussed during the current product-iteration session. It separates implemented work from visual or physical-device verification and from work blocked on the private MAVO protocol.

## Status legend

- `DONE`: implemented and covered by the current automated test suite.
- `VERIFY`: implemented, but still needs the listed visual or physical-device check.
- `TODO`: not implemented yet.
- `BLOCKED`: cannot be completed without new protocol evidence or vendor support.

## Next execution order

| Priority | Status | Work | Completion evidence |
| --- | --- | --- | --- |
| P0 | VERIFY | Implement the approved Taste Memory **Quiet Ledger** list | Implemented to match [`taste-memory-quiet-ledger.png`](design-assets/taste-memory-quiet-ledger.png): month/cup context, lightweight dividers instead of stacked cards, verdict color rail, note or `Add tasting note`, date/chevron, and dose/method/ratio metadata. Tap-to-edit, swipe-to-delete, Dynamic Type, and VoiceOver semantics are preserved; physical-iPhone visual verification is pending. |
| P0 | VERIFY | Finish the README refresh | The three product pillars and command extraction are drafted in [`README.md`](../README.md) and [`development.md`](development.md). Re-capture the Log Cup screenshot after the Dose/Ratio/Grind UI and Taste Memory redesign land, verify GitHub rendering/links, then treat the README update as complete. |
| P0 | BLOCKED | Decode real MAVO brew data | A connection and GATT subscription are implemented, but no verified business payload has been received for dose, ratio, duration, completion, or curve samples. Resume only from a vendor reply, a raw official-App trace, or another reproducible protocol artifact; do not infer field offsets. Track evidence in [`mavo-log-cup-engineering-plan.md`](mavo-log-cup-engineering-plan.md). |
| P0 | DONE | Make MAVO green mean data-ready, not transport-only | GATT discovery/subscription alone now stays red with the manual form available. Only a structurally validated live snapshot or finalized capture turns the badge green and exposes the read-only MAVO presentation. Real payload decoding remains separately blocked. |
| P0 | VERIFY | Run physical-iPhone E2E for the current Log Cup build | Install in place without deleting the app, confirm stored coffee/bag/brew counts are preserved, then verify: Water is absent, Ratio and Grind are editable, manual save derives the correct water amount, Taste may stay empty, and editing taste does not deduct dose twice. |
| P1 | VERIFY | Close the selected-bean / hero-crop regression | `QuickLogLaunch` now carries the tapped bag identity and the Log Cup hero uses a full-width crop. Re-test by tapping MONOGRAM from Quick Log and confirm the same bean, text, and artwork appear without horizontal clipping. |
| P1 | TODO | Complete the bounded-BLE energy check | Record a five-minute no-device Instruments trace. Confirm the automatic three-attempt generation stops and produces no recurring scan or Bluetooth wakeup loop. |
| P1 | TODO | Add recoverable pending MAVO brew drafts | Persist a validated completed capture before disconnecting, restore it after app interruption, deduplicate finalized sessions, and clear it only after the BrewLog save succeeds. This stays gated behind a verified decoder. |
| P1 | BLOCKED | Run the MAVO physical trace matrix | Validate normal completion, reset/tare without brew, interrupted brew, duplicate terminal frames, reconnect, refresh/history behavior, and at least two recipes. Requires protocol payloads first. |

## Completed in this session

- `DONE` — Taste Memory now uses the approved Quiet Ledger hierarchy with month/cup context, verdict rails, tasting-note prompts, dividers, dates, and brew metadata instead of stacked cards.
- `DONE` — Editing a Taste Memory record now rejects stale or mismatched bag identities and always presents the coffee recorded on that BrewLog.
- `DONE` — Manual Log Cup now edits Dose, Ratio, and Grind; Water is removed from the UI and derived as `Dose × Ratio` for storage compatibility.
- `DONE` — Brew can be saved without a Taste verdict or note; the same BrewLog can be edited later.
- `DONE` — Taste is collapsed into one dashed `+ Add taste` surface and expands in place.
- `DONE` — Editing Taste does not deduct the bag dose again; editing dose reconciles only the delta.
- `DONE` — Log Cup preserves the tapped Quick Log bag identity in code and has a regression test.
- `DONE` — MAVO presentation uses red/green only, starts manual, limits each search generation to three attempts, and lets the user tap red to retry or green to refresh.
- `DONE` — A transport-only GATT connection stays red and never blocks manual Save; green is gated on structurally validated brew data.
- `DONE` — MAVO connection, capture lifecycle, command inventory, Mac validation, and interface evidence were written to repository docs.
- `DONE` — The Lefu SDK issue was filed at <https://github.com/LefuHengqi/pp_bluetooth_kit_flutter/issues/1>, and a concise Chinese protocol-support email was sent to MAVO.
- `DONE` — Product/design routing in [`AGENTS.md`](../AGENTS.md) now sends new product requirements and feature iteration through `/office-hours` before implementation.

## Scope decisions to preserve

- Temperature is manual and appears before scale-derived fields.
- Manual Log Cup shows Dose, Ratio, and editable Grind; Water is derived and stored for compatibility, not shown as an input.
- A connected MAVO presentation shows final/read-only Dose, Ratio, Duration, and the brew curve; Water is not a separate visible metric.
- Red and all connection-attempt phases keep the manual form visible. Green requires an actually ready connection, not merely an active scan.
- Never label data as MAVO-sourced until it passes structural validation and physical correlation against the scale display.
