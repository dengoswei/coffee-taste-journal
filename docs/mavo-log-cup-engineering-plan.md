# MAVO Log Cup Engineering Plan

Status: IMPLEMENTED LIFECYCLE AND UI; BUSINESS DECODER BLOCKED ON TRACE EVIDENCE

## What already exists

- `BrewLog`, `BrewDetails`, local JSON snapshots, inventory deduction, and Taste Profile analysis.
- A single SwiftUI `QuickLogSheet` for creating cup records.
- Verified MAVO GATT discovery: private service `FFF0`, characteristics `FFF1`/`FFF2`/`FFF3`.
- No verified MAVO business-frame decoder or official third-party SDK.

## Safety boundary

- Sending unverified device commands or controlling tare/mode/timer.
- Claiming that connection alone produces dose, ratio, duration, or curve data.
- Claiming the zero-state curve is live MAVO data before a verified frame decoder publishes samples.
- Background capture.

## Architecture

```text
Log Cup sheet
  |-- user fields: temperature and method
  |-- optional taste expander
  |-- MavoBluetoothManager
        |-- one generation with at most 3 x 8 s attempts
        |-- remembered peripheral first, then exact-name discovery
        |-- connect + discover FFF0 + subscribe FFF1/2/3
        |-- red/manual for every non-ready phase; green/MAVO presentation when ready
        |-- red tap starts a fresh generation; green tap performs one refresh
        |-- stop all Bluetooth work when the sheet disappears or scene becomes inactive
        `-- raw frames remain opaque until protocol validation

BrewLog schema v3
  |-- optional verdict and empty note
  |-- normalized dose/water/ratio/duration
  |-- source-preserving BrewCapture + samples
  `-- created/updated/brewed timestamps
```

```text
Create brew -> deduct dose once -> persist
Open Journal row -> edit same BrewLog -> reconcile only dose delta -> persist
                                      `-> Taste Profile sees explicit verdicts only
```

## Test map

| Risk | Coverage |
| --- | --- |
| Existing v2 ratio cannot reopen | Legacy ratio decode derives numeric ratio and water |
| Empty Taste becomes fake evidence | Unrated brew round trip keeps `verdict == nil` and empty note |
| Editing Taste consumes beans again | Same-dose edit preserves remaining inventory |
| Editing dose corrupts inventory | Only old/new dose delta is reconciled |
| Brew-only records distort profile | Four unrated brews do not unlock rated-pattern insight |
| Device absent or Bluetooth unavailable blocks save | Manual values remain enabled in every BLE phase |
| BLE selection connects to arbitrary strongest device | Remembered identifier or exactly-one exact-name/service match only |

## Remaining protocol gate

Completed MAVO import stays unavailable until at least one official-App request/response trace is captured and its values are correlated with the scale screen. The adapter must then validate dose, water, duration, completion, and ordered weight samples before constructing `BrewCapture`.

The supplied scale log proves that the official app performs TSPP control-point work after notification subscription (MTU negotiation and UTC synchronization), but it does not contain the raw bytes required to reproduce that handshake or decode brew records. The current implementation therefore records incoming frame counts/hex for diagnostics and exposes a validated snapshot ingestion boundary without inventing field offsets or sending unverified commands.

## GSTACK REVIEW REPORT

- Scope: Implements the two-stage record, schema compatibility, same-record editing, final-curve storage/rendering, bounded three-attempt BLE lifecycle, red/green presentation, explicit retry/refresh, foreground cancellation, and fail-closed capture validation.
- Correctness boundary: no unverified bytes are parsed and no device control writes are issued.
- Operational boundary: installation is in-place under the existing bundle identifier; app removal or data reset is forbidden.
- Deferred: raw MAVO protocol decoding, completed-capture import, pending-draft crash recovery, and physical brew correlation fixtures.
