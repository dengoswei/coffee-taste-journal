import CoffeeJournalCore
import Foundation
import SwiftUI

enum DrinkingGuidanceCatalog {
    struct Catalog: Decodable, Sendable {
        let revision: String
        let rules: [DrinkingGuidanceRule]
    }

    static let cached: Result<Catalog, Error> = Result { try load() }

    static func load() throws -> Catalog {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "drinking-guidance", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
        guard catalog.rules.allSatisfy(\.isValid) else { throw CocoaError(.fileReadCorruptFile) }
        return catalog
    }

    static func guidance(coffee: Coffee, bag: CoffeeBag) -> DrinkingGuidance {
        .resolve(coffee: coffee, bag: bag, rules: (try? cached.get().rules) ?? [])
    }
}

/// Pale current-stage tint; the strip retains richer, time-aligned colours.
struct DrinkingCardPalette {
    let background: Color
    let stops: [Gradient.Stop]

    init(window: DrinkingWindow, scheme: ColorScheme) {
        let guidance = window.guidance
        let rest = Double(guidance.minimumRest.days)
        let start = Double(guidance.bestAfter?.days ?? guidance.minimumRest.days)
        let end = guidance.bestBefore.map { Double($0.days) }
        let unknown = window.markerFraction == nil
        let anchors: [(Double, UInt32)]
        if let end {
            anchors = [(0, 0xeaf0e1), (rest, 0xf0efd8), (start, 0xfff0d3),
                       (end, 0xfaead2), (end + 14, 0xede4d8), (end + 30, 0xe5dfd7)]
        } else {
            anchors = [(0, 0xeaf0e1), (max(rest, start), 0xf3ecd9)]
        }
        let age = Double(max(0, window.ageDays ?? 0))
        let tint: RGB
        if unknown {
            tint = RGB(0xf0eeea)
        } else if window.stage == .fading {
            tint = RGB(0xe5dfd7)
        } else if let index = anchors.indices.dropFirst().first(where: { age <= anchors[$0].0 }) {
            let a = anchors[index - 1], b = anchors[index]
            let amount = min(1, max(0, (age - a.0) / max(1, b.0 - a.0)))
            tint = RGB(a.1).blended(with: RGB(b.1), amount: amount)
        } else {
            tint = RGB(anchors.last?.1 ?? 0xf3ecd9)
        }
        background = (scheme == .dark ? tint.blended(with: RGB(0x171410), amount: 0.88) : tint).color

        let displayLimit = Double(DrinkingWindow.displayLimitDays)
        func stop(_ day: Double, _ hex: UInt32) -> Gradient.Stop {
            Gradient.Stop(color: RGB(hex).color, location: min(1, max(0, day / displayLimit)))
        }
        if unknown {
            stops = [stop(0, 0xc9c4bc), stop(displayLimit, 0xc9c4bc)]
        } else if let end {
            stops = [stop(0, 0xa3b6a2), stop(rest, 0xb0bd9c), stop(start, 0xd5bf70),
                     stop(start, 0xe4a04e), stop(end, 0xe6b36f), stop(end + 14, 0xb39d83),
                     stop(max(displayLimit, end + 14), 0xbdb1a2)]
        } else {
            stops = [stop(0, 0xa3b6a2), stop(rest, 0xa3b6a2),
                     stop(rest, 0xd9c78a), stop(displayLimit, 0xd9c78a)]
        }
    }

    private struct RGB {
        let red: Double
        let green: Double
        let blue: Double
        init(_ hex: UInt32) {
            red = Double((hex >> 16) & 255) / 255
            green = Double((hex >> 8) & 255) / 255
            blue = Double(hex & 255) / 255
        }
        init(red: Double, green: Double, blue: Double) {
            self.red = red; self.green = green; self.blue = blue
        }
        func blended(with other: Self, amount: Double) -> Self {
            Self(red: red + (other.red - red) * amount,
                 green: green + (other.green - green) * amount,
                 blue: blue + (other.blue - blue) * amount)
        }
        var color: Color { Color(red: red, green: green, blue: blue) }
    }
}

struct DrinkingAgeStrip: View {
    let window: DrinkingWindow
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            let width = max(0, geometry.size.width)
            let palette = DrinkingCardPalette(window: window, scheme: colorScheme)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(LinearGradient(stops: palette.stops, startPoint: .leading, endPoint: .trailing))
                    .frame(height: 6)
                    .offset(y: 21)
                if let fraction = window.markerFraction {
                    let x = width * fraction
                    if window.stage == .fading {
                        Text("May be fading")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: max(0, width - 62), alignment: .leading)
                    }
                    Text(window.dayLabel)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .frame(width: 62)
                        .offset(x: min(max(0, x - 31), max(0, width - 62)))
                    Capsule()
                        .fill(.primary)
                        .frame(width: 2, height: 13)
                        .offset(x: min(max(0, x - 1), max(0, width - 2)), y: 17)
                } else {
                    Text("—")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(height: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(window.dayLabel). \(window.statusText)")
    }
}

struct DrinkingGuidanceDetail: View {
    let coffee: Coffee
    let bag: CoffeeBag
    let now: Date
    var onAdjust: () -> Void

    private var guidance: DrinkingGuidance { DrinkingGuidanceCatalog.guidance(coffee: coffee, bag: bag) }
    private var window: DrinkingWindow { DrinkingWindow(roastDate: bag.roastDate, now: now, guidance: guidance) }

    var body: some View {
        Section("Drinking guidance") {
            LabeledContent("Roasted", value: bag.roastDate?.shortCoffeeDate ?? "Unknown")
            LabeledContent("Roast age", value: window.dayLabel)
            Text(window.statusText)
            LabeledContent("Minimum rest", value: dayText(guidance.minimumRest))
            if let start = guidance.bestAfter {
                LabeledContent("Suggested from", value: dayText(start))
            }
            LabeledContent("Suggested through", value: guidance.bestBefore.map(dayText) ?? "Not specified")
            if guidance.hasConflictingWindow {
                Text("The saved rest setting conflicts with the suggested window, so that window is not applied.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if guidance.minimumRest.basis == .estimate {
                Text("Minimum rest is estimated for whole-bean filter coffee at room temperature.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if guidance.bestAfter?.basis == .estimate {
                Text("The estimated peak is based on light-roast guidance. Roast level, opening and storage can shift it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let day = guidance.flavorFadeAdvisoryDay {
                LabeledContent("Flavor may fade from", value: "D\(day) · Estimated")
            }
            ForEach(guidance.sources, id: \.self) { source in
                VStack(alignment: .leading, spacing: 6) {
                    Link(source.sourceTitle, destination: source.sourceURL)
                    Text(source.scope)
                    Text(source.evidence)
                    Text("Checked \(source.checkedOn)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Text("For whole beans at room temperature. Brew a small cup to check older beans. The color strip shows up to D\(DrinkingWindow.displayLimitDays) and keeps the actual roast age visible.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Adjust rest for this bag", action: onAdjust)
        }
    }

    private func dayText(_ value: DrinkingGuidance.DayValue) -> String {
        let suffix = value.basis == .estimate ? " · Estimated" : value.basis == .savedBag ? " · Your setting" : ""
        if let roast = bag.roastDate,
           let date = Calendar.current.date(byAdding: .day, value: value.days, to: roast) {
            return "D\(value.days) · \(date.shortCoffeeDate)\(suffix)"
        }
        return "D\(value.days)\(suffix)"
    }
}

struct BagRestEditor: View {
    let store: CoffeeJournalStore
    let bag: CoffeeBag
    @Environment(\.dismiss) private var dismiss
    @State private var useSavedRest: Bool
    @State private var restDays: Int

    init(store: CoffeeJournalStore, bag: CoffeeBag) {
        self.store = store; self.bag = bag
        _useSavedRest = State(initialValue: bag.restDays != nil)
        _restDays = State(initialValue: bag.restDays ?? DrinkingGuidance.defaultRestDays)
    }

    var body: some View {
        NavigationStack {
            Form {
                Toggle("Set rest for this bag", isOn: $useSavedRest)
                if useSavedRest { Stepper("\(restDays) days", value: $restDays, in: 0...365) }
                Text("Turn off to use applicable roaster guidance or the default estimate. Other bags keep their own settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .navigationTitle("Rest setting")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        // Re-read to preserve grams and any other edits made while this sheet was open.
                        if var current = store.bag(for: bag.id) {
                            current.restDays = useSavedRest ? restDays : nil
                            store.updateBag(current)
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}
