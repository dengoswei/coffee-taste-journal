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

<p align="center">
  <img src="docs/assets/bean-monogram-takesi-java.jpg" alt="Flavor artwork for MONOGRAM Takesi Java" width="31%">
  <img src="docs/assets/bean-tanat-cgle-potosi.jpg" alt="Flavor artwork for TANAT CGLE Potosi" width="31%">
  <img src="docs/assets/bean-shokunin-cultivares.jpg" alt="Flavor artwork for SHOKUNIN Cultivares" width="31%">
</p>

<p align="center"><sub>Artwork generated in the app for three coffees in the current on-device library: MONOGRAM Takesi Java, TANAT CGLE Potosi, and SHOKUNIN Cultivares.</sub></p>

## Log the brew first, taste it later

Log Cup is designed around the moment of brewing. Temperature, method, dose, ratio, and grind stay together with the cup, while rating and Taste Memory remain optional and editable after drinking.

<p align="center">
  <img src="docs/assets/app-log-cup.png" alt="Log Cup with a real bean, manual brew details, optional tasting, and MAVO status" width="360">
</p>

### MAVO Lumicurve

The Log Cup screen can discover and connect to a MAVO Lumicurve scale over Bluetooth. When MAVO is unavailable, the same brew can still be recorded manually; Bluetooth never blocks the journal.

Device discovery, connection, and the relevant GATT characteristics are verified. Importing dose, ratio, duration, completion state, and the weight curve remains disabled until the private payload protocol is validated against real brews. See the [engineering plan](docs/mavo-log-cup-engineering-plan.md) and [device interface notes](docs/mavo-lumicurve-device-interface-notes.md).

## Turn cups into a taste profile

Ratings and first-person Taste Memory build a profile from what you drank—not from seller claims alone. The app keeps weak evidence visible, highlights reliable flavor-family signals, and uses **Discover** to compare new beans by expected fit and useful novelty.

<p align="center">
  <img src="docs/assets/app-taste.png" alt="Taste profile generated from the current on-device drinking history" width="360">
</p>

The profile, scoring contract, privacy boundary, and recommendation workflow are documented in [Coffee Taste Profile and Recommendation](docs/coffee-taste-profile-and-recommendation.md).

## Local-first by design

Coffee, bag, brew, and tasting history stays in the app's local store. Personal imports, backups, and generated evaluation artifacts live in ignored local directories and are not part of this repository.

The app is built with SwiftUI for iOS 17+. Its durable model keeps a stable `Coffee` identity, individual purchased `CoffeeBag` records, and one `BrewLog` per cup.

## Development

Build, test, iPhone installation, local configuration, evaluation, and backup commands are collected in the [Development Guide](docs/development.md).
