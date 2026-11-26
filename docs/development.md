# Development Guide

This document contains local build, test, installation, configuration, evaluation, and backup commands for Coffee Taste Journal.

## Requirements

- macOS with Xcode and an iOS 17+ SDK
- Swift 6
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) when regenerating the Xcode project
- Python 3 for evaluation and maintenance scripts

## Build and test

Run from the repository root:

```bash
swift test
swift run CoffeeJournalCoreChecks
swift build
```

Regenerate and build the iOS project:

```bash
xcodegen generate
xcodebuild -project CoffeeTasteJournal.xcodeproj \
  -scheme CoffeeJournalApp \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  build
```

The generated project contains:

- `CoffeeJournalApp`: the SwiftUI iPhone app.
- `CoffeeJournalCore`: the journal model and taste-analysis framework.
- `CoffeeJournalCoreTests`: model and workflow tests.
- `CoffeeJournalAppTests`: app integration and resource-contract tests.

## Install on an iPhone

Connect and unlock the iPhone, then run:

```bash
scripts/install-iphone.sh
```

The script installs over the existing bundle so the app data container is preserved. It reuses a compiled device app when possible and builds one when necessary.

```bash
scripts/install-iphone.sh --rebuild
scripts/install-iphone.sh --app '/path/to/Coffee Journal.app'
scripts/install-iphone.sh <device-id>
```

For a release that changes taste-profile or recommendation behavior, also follow the repository release gate in [`AGENTS.md`](../AGENTS.md): compare the frozen candidate set, run parity and regression coverage, install in place, and verify that the existing iPhone store remains intact.

## API configuration

The app stores provider credentials and scene settings in the iOS Keychain. Keep credentials in local files or the development environment.

The current local seeding helper reads an ignored `config.json` and launches the installed app once so the app can copy the values into Keychain:

```bash
cp config.example.json config.json
python3 scripts/seed_ark_keychain.py
```

Keep `config.json` local and ignored. Prefer entering its secret interactively on the development machine rather than copying it into shell history or project documentation.

The `add_bean`, `discover`, `normalization`, and `artwork` scenes can each
choose an `ark` or `openai` provider, model, HTTPS base URL, and API key.
Provide only the scenes and settings to configure. For example, a local
scenario file for artwork has this structure:

```json
{"artwork":{"provider":"openai","model":"gpt-image-2.6-sunburst","api_key":"<local key>"}}
```

```bash
python3 scripts/seed_ark_keychain.py --scenario-config /path/to/local-scenarios.json --refresh-current-artwork
```

The optional refresh flag queues artwork for in-drinking coffees that need the
configured model and resumes by skipping already-generated images. The launch
helper transfers the configuration through the debug environment to Keychain.

## Taste-profile evaluation

Personal history and generated profiles stay under ignored `private/`; iPhone exports stay under ignored `backups/`.

```bash
python3 scripts/build_coffee_taste_dataset.py
python3 scripts/evaluate_coffee_taste_prompts.py \
  --versions v1 \
  --max-cases 5 \
  --thinking disabled
python3 -m unittest discover -s Tests -p 'test_*.py'
```

See [Coffee Taste Profile and Recommendation](coffee-taste-profile-and-recommendation.md) for the data contract, leakage boundaries, metrics, prompt versions, and app-integration guidance.

### Optional independent review

Independent Sol review is optional and is run only when explicitly requested. Review inputs must be audited, aggregated, or privacy-sanitized; never submit raw personal coffee records.

Prepare a scoped review packet:

```bash
python3 scripts/consult_sol_max.py \
  --prepare \
  --topic prompt-and-judge-design \
  --scope 'adopt prompt v1 as the internal regression baseline' \
  --question 'Should coffee profile and recommendation v1 remain the baseline?' \
  --acceptance-criteria 'Approve only as an internal regression baseline if contract gains are real and predictive claims remain explicitly unvalidated.' \
  --input prompts/coffee_profile_v1.md \
  --input prompts/coffee_recommend_v1.md \
  --input docs/coffee-taste-profile-and-recommendation.md
```

Run and verify the prepared review:

```bash
python3 scripts/consult_sol_max.py \
  --preregistration .generated/sol-max-preregistrations/<review>.json \
  --preregistration-sha256 <sha-from-prepare>

python3 scripts/verify_sol_max_gate.py \
  .generated/sol-max-reviews/<review>.gate.json \
  --scope 'adopt prompt v1 as the internal regression baseline'
```

Review reports and prompt snapshots remain under ignored `.generated/sol-max-reviews/`.

## Flomo backup

Create a complete local backup before refreshing curated observations:

```bash
python3 scripts/backup_flomo.py
cd backups/flomo/$(jq -r .backup backups/flomo/latest.json)
shasum -a 256 -c SHA256SUMS
```

The raw memo corpus, media, manifest, and checksums are stored under ignored `backups/flomo/`. Authorization is read from the local Flomo configuration and is not copied into the backup.

## MAVO development status

The app currently verifies BLE discovery and connection to `MAVO LUMICURVE`, service `FFF0`, and characteristics `FFF1`/`FFF2`/`FFF3`. Raw business frames remain opaque until the private protocol has been correlated against controlled physical brews.

Do not label dose, water, duration, completion, or curve data as MAVO-sourced until the protocol gate in [MAVO Log Cup Engineering Plan](mavo-log-cup-engineering-plan.md) passes. The hardware and GATT evidence is recorded in [MAVO Lumicurve Device Interface Notes](mavo-lumicurve-device-interface-notes.md).
