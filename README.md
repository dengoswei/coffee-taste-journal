# Coffee Taste Journal

**A private, local-first iPhone journal for remembering beans, brews, and what you actually enjoy.**

Coffee Taste Journal connects the full coffee loop: add a bag, record the brew, refine your taste memory, and use that history to choose what to drink next.

<p align="center">
  <img src="docs/assets/product-loop.png" alt="Coffee Taste Journal product loop: Add Beans, Log Cup, Taste, and Discover" width="960">
</p>

## Add beans without retyping the bag

Photograph a coffee bag and turn its label into an editable bean record. The app keeps the original package photos, generates flavor artwork from the tasting notes, and separates what you are drinking now from your history.

- Track remaining coffee for every active bag.
- Move finished bags into **Past Beans** without losing their cups.
- Use **Drink Again** to start a new bag of a coffee you already know.

<p align="center">
  <img src="docs/assets/app-beans.png" alt="Beans library populated from the current on-device coffee collection" width="360">
</p>

## Log the brew first, taste it later

Log Cup is designed around the moment of brewing. Temperature, method, dose, ratio, and grind stay together with the cup, while rating and Taste Memory remain optional and editable after drinking.

<p align="center">
  <img src="docs/assets/app-log-cup.png" alt="Log Cup with a real bean, manual brew details, optional tasting, and MAVO status" width="360">
</p>

After saving, the cup appears in **Journal**. Brew records are grouped by month and keep their rating, Taste Memory, dose, method, and ratio together. Tap any row to add or revise tasting notes later.

<p align="center">
  <img src="docs/design-assets/taste-memory-quiet-ledger-implementation.png" alt="Journal showing the monthly Taste Memory ledger after logging a cup" width="360">
</p>

### MAVO Lumicurve — WIP

The Log Cup screen can discover and establish a Bluetooth connection to a MAVO Lumicurve scale. **Brew data cannot yet be read from the scale**, so MAVO-assisted dose, ratio, duration, completion state, and curve import remain work in progress. Manual brew logging stays available and Bluetooth never blocks the journal.

Device discovery, GATT connection, and the relevant characteristics are verified. Data import remains disabled until the private payload protocol is validated against real brews. See the [engineering plan](docs/mavo-log-cup-engineering-plan.md) and [device interface notes](docs/mavo-lumicurve-device-interface-notes.md).

## Turn cups into a taste profile

Ratings and first-person Taste Memory build a profile from what you drank—not from seller claims alone. The app keeps weak evidence visible, highlights reliable flavor-family signals, and uses **Discover** to compare new beans by expected fit and useful novelty.

The profile, scoring contract, privacy boundary, and recommendation workflow are documented in [Coffee Taste Profile and Recommendation](docs/coffee-taste-profile-and-recommendation.md).

## Local-first by design

Coffee, bag, brew, and tasting history stays in the app's local store. Personal imports, backups, and generated evaluation artifacts live in ignored local directories and are not part of this repository.

The app is built with SwiftUI for iOS 17+. Its durable model keeps a stable `Coffee` identity, individual purchased `CoffeeBag` records, and one `BrewLog` per cup.

## Development

Build, test, iPhone installation, local configuration, evaluation, and backup commands are collected in the [Development Guide](docs/development.md).
