import CoffeeJournalCore
import SwiftUI

struct PairwiseDuelSheet: View {
    let store: CoffeeJournalStore
    let anchorCoffee: Coffee
    let tier: Verdict

    @Environment(\.dismiss) private var dismiss
    @State private var opponents: [Coffee] = []
    @State private var roundIndex = 0
    @State private var initialized = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                if roundIndex < opponents.count {
                    let opponent = opponents[roundIndex]
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Round \(roundIndex + 1) of \(opponents.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.accent)
                        Text("Within \(tier.rawValue), which would you rebuy first?")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("A quick choice sharpens ranking within your \(tier.rawValue) coffees.")
                            .font(.footnote)
                            .foregroundStyle(CoffeeTheme.subtle)
                    }

                    VStack(spacing: 12) {
                        duelCard(coffee: anchorCoffee, badge: "This coffee") {
                            recordWinner(anchorCoffee, loser: opponent)
                        }

                        HStack {
                            Rectangle()
                                .fill(CoffeeTheme.subtle.opacity(0.25))
                                .frame(height: 1)
                            Text("vs")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CoffeeTheme.subtle)
                                .padding(.horizontal, 8)
                            Rectangle()
                                .fill(CoffeeTheme.subtle.opacity(0.25))
                                .frame(height: 1)
                        }

                        duelCard(coffee: opponent, badge: "Past \(tier.rawValue)") {
                            recordWinner(opponent, loser: anchorCoffee)
                        }
                    }

                    Spacer(minLength: 0)

                    HStack {
                        Button("Skip") {
                            advanceOrDismiss()
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CoffeeTheme.subtle)

                        Spacer()

                        Button("Done") {
                            dismiss()
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CoffeeTheme.accent)
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(CoffeeTheme.accent)
                        Text("Preference recorded")
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(20)
            .background(CoffeeTheme.background.ignoresSafeArea())
            .navigationTitle("Quick Compare")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                opponents = PairwiseRanker.nextOpponents(
                    for: anchorCoffee.id,
                    in: tier,
                    coffees: store.coffees,
                    comparisons: store.pairwiseComparisons,
                    limit: 2
                )
                if opponents.isEmpty {
                    dismiss()
                }
            }
        }
    }

    private func duelCard(coffee: Coffee, badge: String, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(CoffeeTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CoffeeTheme.accent.opacity(0.12), in: Capsule())
                    Spacer()
                    Image(systemName: "hand.tap")
                        .font(.caption)
                        .foregroundStyle(CoffeeTheme.subtle)
                }

                if !coffee.roaster.isEmpty {
                    Text(coffee.roaster)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(CoffeeTheme.subtle)
                }

                Text(displayTitle(for: coffee))
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)

                let metadata = [
                    BeanExplorerScorer.canonicalOrigin(coffee.origin),
                    BeanExplorerScorer.canonicalProcess(coffee.process),
                    coffee.variety,
                ]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                if !metadata.isEmpty {
                    Text(metadata.joined(separator: " • "))
                        .font(.caption)
                        .foregroundStyle(CoffeeTheme.subtle)
                }

                if !coffee.flavorNotes.isEmpty {
                    Text(coffee.flavorNotes.prefix(4).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.primary.opacity(0.85))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(CoffeeTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(CoffeeTheme.subtle.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func displayTitle(for coffee: Coffee) -> String {
        if !coffee.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return coffee.name
        }
        let fallback = [coffee.origin, coffee.variety, coffee.process]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return fallback.isEmpty ? "Unnamed Coffee" : fallback
    }

    private func recordWinner(_ winner: Coffee, loser: Coffee) {
        store.recordPairwiseComparison(winnerCoffeeID: winner.id, loserCoffeeID: loser.id, tier: tier)
        advanceOrDismiss()
    }

    private func advanceOrDismiss() {
        if roundIndex + 1 < opponents.count {
            roundIndex += 1
        } else {
            dismiss()
        }
    }
}
