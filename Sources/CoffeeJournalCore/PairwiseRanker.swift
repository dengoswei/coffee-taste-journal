import Foundation

public enum PairwiseRanker {
    /// Regularized Hunter-MM Bradley-Terry log-strengths (anchors around 0).
    /// Matches Python `build_coffee_taste_dataset.solve_bradley_terry`.
    public static func solveBradleyTerry(
        comparisons: [(winnerID: String, loserID: String)],
        alpha: Double = 0.5,
        maxIterations: Int = 100,
        tolerance: Double = 1e-8
    ) -> [String: Double] {
        let filtered = comparisons.filter {
            !$0.winnerID.isEmpty && !$0.loserID.isEmpty && $0.winnerID != $0.loserID
        }
        guard !filtered.isEmpty else { return [:] }

        var itemSet = Set<String>()
        var wins: [String: Double] = [:]
        var neighbors: [String: [String: Double]] = [:]
        for (winner, loser) in filtered {
            itemSet.insert(winner)
            itemSet.insert(loser)
            wins[winner, default: 0] += 1.0
            neighbors[winner, default: [:]][loser, default: 0] += 1.0
            neighbors[loser, default: [:]][winner, default: 0] += 1.0
        }

        let items = itemSet.sorted()
        var strengths = Dictionary(uniqueKeysWithValues: items.map { ($0, 1.0) })

        for _ in 0..<maxIterations {
            var maxDelta = 0.0
            for item in items {
                let current = strengths[item] ?? 1.0
                var denom = (2.0 * alpha) / (current + 1.0)
                if let opps = neighbors[item] {
                    for (opp, count) in opps {
                        denom += count / (current + (strengths[opp] ?? 1.0))
                    }
                }
                let updated = ((wins[item] ?? 0.0) + alpha) / denom
                let delta = abs(log(updated) - log(current))
                if delta > maxDelta {
                    maxDelta = delta
                }
                strengths[item] = updated
            }
            if maxDelta < tolerance {
                break
            }
        }

        return strengths.mapValues { log($0) }
    }

    public static func withinTierAdjustment(theta: Double, maxDelta: Double = 0.25) -> Double {
        let raw = maxDelta * tanh(theta / 2.0)
        return (raw * 10000.0).rounded(.toNearestOrAwayFromZero) / 10000.0
    }

    public static func computeAdjustments(
        comparisons: [PairwiseComparison],
        entityIDForCoffeeID: (UUID) -> String?
    ) -> [String: Double] {
        let pairs: [(String, String)] = comparisons.compactMap { row in
            guard let winner = entityIDForCoffeeID(row.winnerCoffeeID),
                  let loser = entityIDForCoffeeID(row.loserCoffeeID),
                  winner != loser else {
                return nil
            }
            return (winner, loser)
        }
        return solveBradleyTerry(comparisons: pairs).mapValues { withinTierAdjustment(theta: $0) }
    }

    public static func nextOpponents(
        for coffeeID: UUID,
        in tier: Verdict,
        coffees: [Coffee],
        comparisons: [PairwiseComparison],
        limit: Int = 2
    ) -> [Coffee] {
        guard limit > 0 else { return [] }
        let peers = coffees.filter { $0.id != coffeeID && $0.verdict == tier }
        guard !peers.isEmpty else { return [] }

        var directCounts: [UUID: Int] = [:]
        var totalCounts: [UUID: Int] = [:]
        for pair in comparisons where pair.tier == tier {
            totalCounts[pair.winnerCoffeeID, default: 0] += 1
            totalCounts[pair.loserCoffeeID, default: 0] += 1
            if pair.winnerCoffeeID == coffeeID {
                directCounts[pair.loserCoffeeID, default: 0] += 1
            } else if pair.loserCoffeeID == coffeeID {
                directCounts[pair.winnerCoffeeID, default: 0] += 1
            }
        }

        return Array(
            peers.sorted { lhs, rhs in
                let ld = directCounts[lhs.id, default: 0]
                let rd = directCounts[rhs.id, default: 0]
                if ld != rd { return ld < rd }
                let lt = totalCounts[lhs.id, default: 0]
                let rt = totalCounts[rhs.id, default: 0]
                if lt != rt { return lt < rt }
                let lDate = lhs.addedAt ?? .distantPast
                let rDate = rhs.addedAt ?? .distantPast
                if lDate != rDate { return lDate > rDate }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .prefix(limit)
        )
    }

    public static func rankedCoffeeIDs(
        in tier: Verdict,
        coffees: [Coffee],
        comparisons: [PairwiseComparison]
    ) -> [UUID] {
        let peers = coffees.filter { $0.verdict == tier }
        let tierPairs = comparisons
            .filter { $0.tier == tier }
            .map { ($0.winnerCoffeeID.uuidString, $0.loserCoffeeID.uuidString) }
        let scores = solveBradleyTerry(comparisons: tierPairs)
        return peers.sorted { lhs, rhs in
            let ls = scores[lhs.id.uuidString] ?? 0.0
            let rs = scores[rhs.id.uuidString] ?? 0.0
            if ls != rs { return ls > rs }
            let ld = lhs.addedAt ?? .distantPast
            let rd = rhs.addedAt ?? .distantPast
            if ld != rd { return ld > rd }
            return lhs.id.uuidString < rhs.id.uuidString
        }.map(\.id)
    }
}
