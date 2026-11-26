import CryptoKit
import Foundation

public struct LiveTasteProfileResult: Equatable, Sendable {
    public let effectiveProfile: BeanExplorerProfile
    public let baselineProfile: BeanExplorerProfile
    public let addedEntitiesCount: Int
    public let addedRatedObservationsCount: Int
    public let pairwiseAdjustedEntitiesCount: Int
    public let liveSignature: String

    public var hasLocalChanges: Bool {
        addedEntitiesCount > 0 || pairwiseAdjustedEntitiesCount > 0
    }
}

public enum LiveTasteProfileBuilder {
    private static let placeholderNotes: Set<String> = [
        "", "ok", "good", "nice", "fine", "great", "liked", "loved",
    ]

    public static func liveSignature(
        baseline: BeanExplorerProfile,
        store: CoffeeJournalStore
    ) -> String {
        effectiveProfile(baseline: baseline, store: store).liveSignature
    }

    public static func effectiveProfile(
        baseline: BeanExplorerProfile,
        store: CoffeeJournalStore
    ) -> LiveTasteProfileResult {
        guard let baselineDate = parseISO8601(baseline.datasetGeneratedAt) else {
            return LiveTasteProfileResult(
                effectiveProfile: baseline,
                baselineProfile: baseline,
                addedEntitiesCount: 0,
                addedRatedObservationsCount: 0,
                pairwiseAdjustedEntitiesCount: 0,
                liveSignature: baseline.profileId
            )
        }

        let baselineScorer = try? BeanExplorerScorer(profile: baseline)
        let entityKeysByCoffeeID: [UUID: String] = Dictionary(
            uniqueKeysWithValues: store.coffees.map { ($0.id, entityKey(for: $0)) }
        )
        let pairwiseAdjustments = PairwiseRanker.computeAdjustments(
            comparisons: store.pairwiseComparisons,
            entityIDForCoffeeID: { entityKeysByCoffeeID[$0] }
        )

        let coffeesByEntity = Dictionary(grouping: store.coffees, by: { entityKey(for: $0) })
        let logsByCoffeeID = Dictionary(grouping: store.brewLogs, by: \.coffeeID)

        struct IncrementalEntity {
            let entityID: String
            let effectiveScore: Double
            let ratingTierCounts: [String: Int]
            let ratedLogsCount: Int
            let substantiveNotesCount: Int
            let categories: [String]
            let origin: String
            let process: String
            let varieties: [String]
            let roastStyle: String?
            let signatureComponent: String
        }

        var incremental: [IncrementalEntity] = []
        for entityID in coffeesByEntity.keys.sorted() {
            guard let entityCoffees = coffeesByEntity[entityID],
                  let representative = entityCoffees.first else { continue }
            let entityLogs = entityCoffees.flatMap { logsByCoffeeID[$0.id] ?? [] }
            let ratedLogs = entityLogs.filter { $0.verdict != nil }

            let baseScore: Double
            let ratingTierCounts: [String: Int]
            let ratedObsCount: Int
            let substantiveCount: Int

            if !ratedLogs.isEmpty {
                // Only add entities with zero pre-baseline rated logs to prevent double-counting.
                guard ratedLogs.allSatisfy({ $0.date > baselineDate }) else { continue }
                var scoreWeighted = 0.0
                var weightTotal = 0.0
                var subCount = 0
                var tierCounts: [String: Int] = [:]
                for log in ratedLogs {
                    guard let verdict = log.verdict else { continue }
                    tierCounts[verdictDisplayLabel(verdict), default: 0] += 1
                    let trimmed = log.tastingNote.trimmingCharacters(in: .whitespacesAndNewlines)
                    let isSub = !placeholderNotes.contains(BeanExplorerScorer.contractNormalize(trimmed))
                    if isSub { subCount += 1 }
                    let weight = isSub ? 1.0 : 0.72
                    scoreWeighted += verdictScore(verdict) * weight
                    weightTotal += weight
                }
                guard weightTotal > 0 else { continue }
                baseScore = scoreWeighted / weightTotal
                ratingTierCounts = tierCounts
                ratedObsCount = ratedLogs.count
                substantiveCount = subCount
            } else {
                let ratedCoffees = entityCoffees.filter { $0.verdict != nil }
                guard !ratedCoffees.isEmpty,
                      ratedCoffees.allSatisfy({ ($0.addedAt ?? .distantPast) > baselineDate }) else {
                    continue
                }
                var scores: [Double] = []
                var tierCounts: [String: Int] = [:]
                for ratedCoffee in ratedCoffees {
                    guard let verdict = ratedCoffee.verdict else { continue }
                    scores.append(verdictScore(verdict))
                    tierCounts[verdictDisplayLabel(verdict), default: 0] += 1
                }
                guard !scores.isEmpty else { continue }
                baseScore = scores.reduce(0, +) / Double(scores.count)
                ratingTierCounts = tierCounts
                ratedObsCount = ratedCoffees.count
                substantiveCount = 0
            }

            let adj = pairwiseAdjustments[entityID] ?? 0.0
            let effective = max(0.0, min(3.0, baseScore + adj))

            let rawNotes = Array(Set(entityCoffees.flatMap(\.flavorNotes)))
            let categories = baselineScorer?.matchedCategoryIDs(for: rawNotes) ?? []
            let origin = entityCoffees
                .map { BeanExplorerScorer.canonicalOrigin($0.origin) }
                .first { !$0.isEmpty } ?? ""
            let process = entityCoffees
                .map { BeanExplorerScorer.canonicalProcess($0.process) }
                .first { !$0.isEmpty } ?? ""
            var varieties: [String] = []
            var seenVar: Set<String> = []
            for coffee in entityCoffees {
                for variety in BeanExplorerScorer.canonicalVarieties(coffee.variety) {
                    let key = BeanExplorerScorer.contractNormalize(variety)
                    if seenVar.insert(key).inserted {
                        varieties.append(variety)
                    }
                }
            }
            let roastTexts = entityCoffees.flatMap { $0.sellerSensoryArchive?.roastLevel.map(\.rawValue) ?? [] }
            let roastStyle = BeanExplorerScorer.canonicalRoastStyle(
                roaster: representative.roaster,
                process: process,
                roastTexts: roastTexts
            )

            let tierSummary = ratingTierCounts.keys.sorted()
                .map { "\($0):\(ratingTierCounts[$0] ?? 0)" }
                .joined(separator: ",")
            let signatureComponent = [
                "\(entityID)=\(String(format: "%.4f", effective))",
                tierSummary,
                String(substantiveCount),
                categories.sorted().joined(separator: ","),
                origin,
                process,
                varieties.sorted().joined(separator: ","),
                roastStyle ?? "",
            ].joined(separator: "|")

            incremental.append(
                IncrementalEntity(
                    entityID: entityID,
                    effectiveScore: effective,
                    ratingTierCounts: ratingTierCounts,
                    ratedLogsCount: ratedObsCount,
                    substantiveNotesCount: substantiveCount,
                    categories: categories,
                    origin: origin,
                    process: process,
                    varieties: varieties,
                    roastStyle: roastStyle,
                    signatureComponent: signatureComponent
                )
            )
        }

        let postBaselineComparisons = store.pairwiseComparisons.filter { $0.createdAt > baselineDate }
        guard !incremental.isEmpty || !postBaselineComparisons.isEmpty else {
            return LiveTasteProfileResult(
                effectiveProfile: baseline,
                baselineProfile: baseline,
                addedEntitiesCount: 0,
                addedRatedObservationsCount: 0,
                pairwiseAdjustedEntitiesCount: 0,
                liveSignature: baseline.profileId
            )
        }

        var categoryStats = baseline.statistics.categoryStats
        var originStats = baseline.statistics.originStats
        var processStats = baseline.statistics.processStats
        var varietyStats = baseline.statistics.varietyStats
        var roastStyleStats = baseline.statistics.roastStyleStats
        var distribution = baseline.evidenceBase.ratingDistribution
        var topTierMap = Dictionary(
            uniqueKeysWithValues: baseline.statistics.topTierFamilies.map { ($0.category, $0.topTierCount) }
        )
        var incrementalTopTier: [String: Int] = [:]

        for entity in incremental {
            categoryStats = mergeStats(categoryStats, features: entity.categories, score: entity.effectiveScore)
            if !entity.origin.isEmpty {
                originStats = mergeStats(originStats, features: [entity.origin], score: entity.effectiveScore)
            }
            if !entity.process.isEmpty {
                processStats = mergeStats(processStats, features: [entity.process], score: entity.effectiveScore)
            }
            if !entity.varieties.isEmpty {
                varietyStats = mergeStats(varietyStats, features: entity.varieties, score: entity.effectiveScore)
            }
            if let style = entity.roastStyle {
                roastStyleStats = mergeStats(roastStyleStats, features: [style], score: entity.effectiveScore)
            }
            for (label, count) in entity.ratingTierCounts {
                distribution[label, default: 0] += count
            }
            if entity.effectiveScore >= 2.5 {
                for cat in entity.categories {
                    incrementalTopTier[cat, default: 0] += 1
                    topTierMap[cat, default: 0] += 1
                }
            }
        }

        let updatedTopTier = topTierMap
            .filter { $0.value >= 2 || (incrementalTopTier[$0.key] ?? 0) >= 2 }
            .map { BeanExplorerProfile.TopTierFamily(category: $0.key, topTierCount: $0.value) }
            .sorted {
                if $0.topTierCount != $1.topTierCount { return $0.topTierCount > $1.topTierCount }
                return $0.category < $1.category
            }

        let baselineEntities = baseline.evidenceBase.ratedEntities ?? baseline.evidenceBase.ratedObservations
        let totalEntities = baselineEntities + incremental.count
        let sumAdded = incremental.map(\.effectiveScore).reduce(0, +)
        let rawGlobalPrior = totalEntities > 0
            ? (baseline.statistics.globalPriorRating * Double(baselineEntities) + sumAdded) / Double(totalEntities)
            : baseline.statistics.globalPriorRating
        let updatedGlobalPrior = (rawGlobalPrior * 1000.0).rounded() / 1000.0

        let addedObsCount = incremental.map(\.ratedLogsCount).reduce(0, +)
        let addedSubstantiveCount = incremental.map(\.substantiveNotesCount).reduce(0, +)
        let sigSeed = ([baseline.profileId]
            + incremental.map(\.signatureComponent)
            + postBaselineComparisons
                .map { "\($0.winnerCoffeeID.uuidString)>\($0.loserCoffeeID.uuidString):\($0.tier.rawValue)" }
                .sorted()
        ).joined(separator: ";")
        let liveID = sha256Hex(sigSeed)

        let candidateProfile = BeanExplorerProfile(
            schemaVersion: baseline.schemaVersion,
            mode: baseline.mode,
            datasetGeneratedAt: baseline.datasetGeneratedAt,
            profileId: liveID,
            scorerVersion: baseline.scorerVersion,
            lexiconVersion: baseline.lexiconVersion,
            privacy: baseline.privacy,
            evidenceBase: .init(
                ratedObservations: baseline.evidenceBase.ratedObservations + addedObsCount,
                ratingDistribution: distribution,
                substantiveFirstPersonNotes: (baseline.evidenceBase.substantiveFirstPersonNotes ?? 0) + addedSubstantiveCount,
                ratedEntities: totalEntities
            ),
            statistics: .init(
                globalPriorRating: updatedGlobalPrior,
                categoryStats: categoryStats,
                originStats: originStats,
                processStats: processStats,
                varietyStats: varietyStats,
                roastStyleStats: roastStyleStats,
                roasterStats: baseline.statistics.roasterStats,
                topTierFamilies: updatedTopTier
            ),
            lexicon: baseline.lexicon,
            scoring: baseline.scoring
        )

        let effective = BeanExplorerScorer.profileIsValid(candidateProfile) ? candidateProfile : baseline
        let pairwiseCount = Set(postBaselineComparisons.flatMap { [$0.winnerCoffeeID, $0.loserCoffeeID] }).count
        return LiveTasteProfileResult(
            effectiveProfile: effective,
            baselineProfile: baseline,
            addedEntitiesCount: incremental.count,
            addedRatedObservationsCount: addedObsCount,
            pairwiseAdjustedEntitiesCount: pairwiseCount,
            liveSignature: effective.profileId
        )
    }

    private static func mergeStats(
        _ rows: [BeanExplorerProfile.FeatureStat],
        features: [String],
        score: Double
    ) -> [BeanExplorerProfile.FeatureStat] {
        var byNorm: [String: BeanExplorerProfile.FeatureStat] = Dictionary(
            uniqueKeysWithValues: rows.map { (BeanExplorerScorer.contractNormalize($0.feature), $0) }
        )
        for feature in features {
            let key = BeanExplorerScorer.contractNormalize(feature)
            guard !key.isEmpty else { continue }
            if let existing = byNorm[key] {
                let newN = existing.n + 1
                let oldWr = existing.weightedRating ?? score
                let rawWr = ((Double(existing.n) * oldWr) + score) / Double(newN)
                let roundedWr = (rawWr * 1000.0).rounded() / 1000.0
                byNorm[key] = .init(feature: existing.feature, n: newN, weightedRating: roundedWr)
            } else {
                let roundedWr = (score * 1000.0).rounded() / 1000.0
                byNorm[key] = .init(feature: feature, n: 1, weightedRating: roundedWr)
            }
        }
        return byNorm.values.sorted {
            if $0.n != $1.n { return $0.n > $1.n }
            return $0.feature < $1.feature
        }
    }

    private static func entityKey(for coffee: Coffee) -> String {
        [
            RoasterIdentity.displayName(coffee.roaster),
            coffee.name,
            BeanExplorerScorer.canonicalOrigin(coffee.origin),
            coffee.farm,
            BeanExplorerScorer.canonicalVarieties(coffee.variety).joined(separator: " / "),
            BeanExplorerScorer.canonicalProcess(coffee.process),
        ]
        .map { BeanExplorerScorer.contractNormalize($0) }
        .joined(separator: "|")
    }

    private static func verdictScore(_ verdict: Verdict) -> Double {
        switch verdict {
        case .loved: return 3.0
        case .liked: return 2.0
        case .ok: return 1.0
        case .disliked: return 0.0
        }
    }

    private static func verdictDisplayLabel(_ verdict: Verdict) -> String {
        switch verdict {
        case .loved: return "Loved"
        case .liked: return "Liked"
        case .ok: return "Ok"
        case .disliked: return "Disliked"
        }
    }

    private static func parseISO8601(_ raw: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = withFractional.date(from: raw) {
            return parsed
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }

    private static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
