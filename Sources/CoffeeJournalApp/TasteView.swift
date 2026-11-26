import CoffeeJournalCore
import SwiftUI

struct TasteView: View {
    private struct TasteDuelPrompt: Identifiable {
        let id = UUID()
        let coffee: Coffee
        let tier: Verdict
    }

    let store: CoffeeJournalStore
    @State private var isShowingBeanExplorer = false
    @State private var quickComparePrompt: TasteDuelPrompt?

    private var summary: TasteSummary {
        TasteAnalyzer.summarize(coffees: store.coffees, logs: store.brewLogs)
    }

    private var liveSnapshot: PersonalTasteProfileSnapshot {
        PersonalTasteProfile.liveSnapshot(store: store)
    }

    private var unknownSignals: [TasteProfileUnknown] {
        PersonalTasteProfile.unknowns(coffees: store.coffees, logs: store.brewLogs)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                profileHero
                flavorFingerprint
                evidenceBase
                topRankedSection
                mostLoved
                unknowns
            }
            .padding(20)
        }
        .background(CoffeeTheme.background.ignoresSafeArea())
        .navigationTitle("Taste")
        .beanExplorerPresentation(isPresented: $isShowingBeanExplorer, store: store)
        .sheet(item: $quickComparePrompt) { prompt in
            PairwiseDuelSheet(
                store: store,
                anchorCoffee: prompt.coffee,
                tier: prompt.tier
            )
        }
    }

    private var profileHero: some View {
        Button {
            isShowingBeanExplorer = true
        } label: {
            ZStack(alignment: .bottomLeading) {
                Image("TasteProfileHero")
                    .resizable()
                    .scaledToFill()
                    .frame(height: 260)
                    .clipped()

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.68)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text("YOUR FLAVOR FINGERPRINT")
                        .font(.caption2)
                        .fontWeight(.bold)
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.82))
                    Text(liveSnapshot.headline)
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)

                VStack {
                    HStack {
                        Spacer()
                        Label("Discover", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(.black.opacity(0.42), in: Capsule())
                    }
                    Spacer()
                }
                .padding(14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Discover coffees for your taste profile")
        .accessibilityHint("Opens a temporary coffee comparison")
    }

    private var flavorFingerprint: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Loved-tier concentration", subtitle: "The strongest ordering signal in your rated history")

            ForEach(liveSnapshot.families) { family in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle()
                            .fill(family.color)
                            .frame(width: 9, height: 9)
                        Text(family.name)
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Spacer()
                        Text("\(family.lovedCount) of \(liveSnapshot.lovedObservations) Loved")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(family.color.opacity(0.14))
                            Capsule()
                                .fill(family.color)
                                .frame(
                                    width: geometry.size.width * CGFloat(family.lovedCount) /
                                        CGFloat(max(liveSnapshot.maximumLovedFamilyCount, 1))
                                )
                        }
                    }
                    .frame(height: 8)

                    HStack {
                        Text(family.isStable ? "Reliable signal" : "Thin signal")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle(family.isStable ? CoffeeTheme.accent : .secondary)
                        Spacer()
                        if family.ratedCount > 0 {
                            Text("n=\(family.ratedCount) · weighted \(family.weightedRating, format: .number.precision(.fractionLength(3)))/3")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .coffeeCard()
    }

    private var evidenceBase: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Evidence base", subtitle: "Ratings are evidence; written notes are context only")

            ratingDistribution

            HStack(spacing: 10) {
                evidenceMetric(value: "\(liveSnapshot.ratedObservations)", label: "ratings")
                evidenceMetric(value: "\(liveSnapshot.substantiveNotes)", label: "first-person notes")
                evidenceMetric(value: "\(store.brewLogs.count)", label: "cups in app")
            }

            let dislikedNote = liveSnapshot.dislikedObservations == 0
                ? "Self-selected sample: 0 Disliked ratings. Strong for comparing beans you would buy, weak at locating your lower bound."
                : "Includes \(liveSnapshot.dislikedObservations) Disliked rating(s) alongside \(liveSnapshot.ratedObservations) rated entries."
            Label(dislikedNote, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .coffeeCard()
    }

    private var ratingDistribution: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    let denominator = CGFloat(max(liveSnapshot.ratedObservations, 1))
                    ForEach(liveSnapshot.ratingTiers.filter { $0.count > 0 }) { tier in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(tier.color)
                            .frame(width: geometry.size.width * CGFloat(tier.count) / denominator)
                    }
                }
            }
            .frame(height: 14)

            HStack(spacing: 14) {
                ForEach(liveSnapshot.ratingTiers) { tier in
                    HStack(spacing: 4) {
                        Circle().fill(tier.color).frame(width: 7, height: 7)
                        Text("\(tier.name) \(tier.count)")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var quickCompareCandidate: (coffee: Coffee, tier: Verdict)? {
        for tier in [Verdict.loved, Verdict.liked, Verdict.ok] {
            let tierCoffees = store.coffees.filter { $0.verdict == tier }
            guard tierCoffees.count >= 2 else { continue }
            for coffee in tierCoffees {
                if !PairwiseRanker.nextOpponents(
                    for: coffee.id,
                    in: tier,
                    coffees: store.coffees,
                    comparisons: store.pairwiseComparisons,
                    limit: 1
                ).isEmpty {
                    return (coffee, tier)
                }
            }
        }
        return nil
    }

    @ViewBuilder
    private var topRankedSection: some View {
        if !store.pairwiseComparisons.isEmpty || quickCompareCandidate != nil {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    sectionTitle("Top Ranked", subtitle: "Head-to-head preferences within rating tiers")
                    Spacer()
                    if let target = quickCompareCandidate {
                        Button("Quick Compare") {
                            quickComparePrompt = TasteDuelPrompt(coffee: target.coffee, tier: target.tier)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CoffeeTheme.accent)
                    }
                }

                if store.pairwiseComparisons.isEmpty {
                    emptyText("Compare two coffees from the same tier to break ties between favorites.")
                } else {
                    ForEach([Verdict.loved, Verdict.liked, Verdict.ok], id: \.self) { tier in
                        let ids = PairwiseRanker.rankedCoffeeIDs(
                            in: tier,
                            coffees: store.coffees,
                            comparisons: store.pairwiseComparisons
                        )
                        if ids.count >= 2,
                           store.pairwiseComparisons.contains(where: { $0.tier == tier }) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(tier.rawValue)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(CoffeeTheme.accent)
                                ForEach(Array(ids.prefix(3).enumerated()), id: \.element) { idx, coffeeID in
                                    if let coffee = store.coffee(for: coffeeID) {
                                        HStack(spacing: 8) {
                                            Text("#\(idx + 1)")
                                                .font(.caption.monospacedDigit().weight(.bold))
                                                .foregroundStyle(CoffeeTheme.subtle)
                                            Text(coffeeDisplayTitle(coffee))
                                                .font(.subheadline)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Spacer()
                                        }
                                    }
                                }
                            }
                            .coffeeCard()
                        }
                    }
                }
            }
        }
    }

    private func coffeeDisplayTitle(_ coffee: Coffee) -> String {
        let name = coffee.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.isEmpty ? [coffee.origin, coffee.variety].filter { !$0.isEmpty }.joined(separator: " ") : name
        if coffee.roaster.isEmpty {
            return title.isEmpty ? "Coffee" : title
        }
        return "\(coffee.roaster) — \(title)"
    }

    private var mostLoved: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Most Loved in this app", subtitle: "Live journal entries, separate from the frozen profile")

            if summary.mostLovedCoffeeIDs.isEmpty {
                emptyText("Loved coffees will appear after you log enough cups.")
            } else {
                ForEach(summary.mostLovedCoffeeIDs, id: \.self) { coffeeID in
                    if let coffee = store.coffee(for: coffeeID) {
                        BeanSummaryRow(store: store, coffee: coffee)
                            .coffeeCard()
                    }
                }
            }
        }
    }

    private var unknowns: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(
                "Still unknown",
                subtitle: "Seller claims are archived separately. Only your cup observations build preference evidence, and they are not scored yet."
            )

            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 0) {
                GridRow {
                    Text("SIGNAL")
                        .frame(width: 108, alignment: .leading)
                    Text("COLLECT NEXT")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

                Divider()
                    .gridCellColumns(2)

                ForEach(Array(unknownSignals.enumerated()), id: \.element.id) { index, unknown in
                    GridRow {
                        Text(unknown.title)
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 108, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(unknown.collectionSuggestion)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 10)

                    if index < unknownSignals.count - 1 {
                        Divider()
                            .gridCellColumns(2)
                    }
                }
            }
        }
        .coffeeCard()
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.title3)
                .fontWeight(.semibold)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func evidenceMetric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title3)
                .fontWeight(.bold)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(CoffeeTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .coffeeCard()
    }
}

private extension View {
    @ViewBuilder
    func beanExplorerPresentation(isPresented: Binding<Bool>, store: CoffeeJournalStore) -> some View {
#if canImport(UIKit)
        fullScreenCover(isPresented: isPresented) {
            BeanExplorerView(store: store)
        }
#else
        sheet(isPresented: isPresented) {
            BeanExplorerView(store: store)
        }
#endif
    }
}
