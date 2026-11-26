import Foundation
import CoffeeJournalCore
import SwiftUI

struct TasteProfileFamily: Identifiable {
    let id: String
    let name: String
    let lovedCount: Int
    let ratedCount: Int
    let weightedRating: Double
    let color: Color

    var isStable: Bool { lovedCount > 2 }
}

struct TasteProfileRatingTier: Identifiable {
    let id: String
    let name: String
    let count: Int
    let color: Color
}

struct TasteProfileUnknown: Identifiable {
    let id: String
    let title: String
    let collectionSuggestion: String
}

struct PersonalTasteProfileSnapshot {
    let ratedObservations: Int
    let ratedEntities: Int
    let lovedObservations: Int
    let dislikedObservations: Int
    let substantiveNotes: Int
    let headline: String
    let narrative: String
    let families: [TasteProfileFamily]
    let ratingTiers: [TasteProfileRatingTier]

    var maximumLovedFamilyCount: Int {
        families.map(\.lovedCount).max() ?? 1
    }

    static func from(profile: BeanExplorerProfile?) -> PersonalTasteProfileSnapshot {
        let ratedObs = profile?.evidenceBase.ratedObservations ?? 0
        let ratedEntities = profile?.evidenceBase.ratedEntities ?? ratedObs
        let lovedObs = profile?.evidenceBase.ratingDistribution["Loved"] ?? 0
        let likedObs = profile?.evidenceBase.ratingDistribution["Liked"] ?? 0
        let okObs = profile?.evidenceBase.ratingDistribution["Ok"] ?? 0
        let dislikedObs = profile?.evidenceBase.ratingDistribution["Disliked"] ?? 0
        let substantive = profile?.evidenceBase.substantiveFirstPersonNotes ?? 0

        let builtFamilies: [TasteProfileFamily] = familyPalette.compactMap { item in
            let stats = profile?.statistics.categoryStats.first { $0.feature == item.id }
            let loved = profile?.statistics.topTierFamilies.first { $0.category == item.id }
            let lovedCount = loved?.topTierCount ?? 0
            let ratedCount = stats?.n ?? 0
            guard lovedCount > 0 || ratedCount > 0 else { return nil }
            return TasteProfileFamily(
                id: item.id,
                name: BeanExplorerScorer.familyDisplayName(item.id),
                lovedCount: lovedCount,
                ratedCount: ratedCount,
                weightedRating: stats?.weightedRating ?? 0,
                color: item.color
            )
        }
        .sorted { lhs, rhs in
            if lhs.lovedCount != rhs.lovedCount { return lhs.lovedCount > rhs.lovedCount }
            if lhs.ratedCount != rhs.ratedCount { return lhs.ratedCount > rhs.ratedCount }
            if lhs.weightedRating != rhs.weightedRating { return lhs.weightedRating > rhs.weightedRating }
            return lhs.id < rhs.id
        }

        let topNames = builtFamilies.prefix(2).map(\.name)
        let headline: String
        if topNames.count == 2 {
            headline = "\(topNames[0]) and \(topNames[1].lowercased()) anchor your taste"
        } else if let first = topNames.first {
            headline = "\(first) anchors your taste"
        } else {
            headline = "Building your coffee taste profile"
        }

        let topList = builtFamilies.prefix(4).map { $0.name.lowercased() }.joined(separator: ", ")
        let narrative: String
        if topList.isEmpty {
            narrative = "Log rated coffees to build your taste fingerprint. Written notes stay clues rather than preference claims."
        } else {
            narrative = "Across \(ratedEntities) rated coffees (\(ratedObs) observations), \(topList) stand out most consistently. Ratings drive this profile; written notes stay as clues, not preference claims."
        }

        let tiers: [TasteProfileRatingTier] = [
            TasteProfileRatingTier(id: "loved", name: "Loved", count: lovedObs, color: Color(red: 0.72, green: 0.20, blue: 0.24)),
            TasteProfileRatingTier(id: "liked", name: "Liked", count: likedObs, color: CoffeeTheme.accent),
            TasteProfileRatingTier(id: "ok", name: "Ok", count: okObs, color: CoffeeTheme.subtle),
            TasteProfileRatingTier(id: "disliked", name: "Disliked", count: dislikedObs, color: Color.gray.opacity(0.35)),
        ]

        return PersonalTasteProfileSnapshot(
            ratedObservations: ratedObs,
            ratedEntities: ratedEntities,
            lovedObservations: lovedObs,
            dislikedObservations: dislikedObs,
            substantiveNotes: substantive,
            headline: headline,
            narrative: narrative,
            families: builtFamilies,
            ratingTiers: tiers
        )
    }

    private static let familyPalette: [(id: String, color: Color)] = [
        ("fruit.citrus", Color(red: 0.96, green: 0.58, blue: 0.12)),
        ("fruit.stone", Color(red: 0.93, green: 0.42, blue: 0.31)),
        ("fruit.berry", Color(red: 0.66, green: 0.16, blue: 0.28)),
        ("fruit.tropical", Color(red: 0.91, green: 0.68, blue: 0.12)),
        ("floral", Color(red: 0.67, green: 0.43, blue: 0.68)),
        ("tea", Color(red: 0.42, green: 0.56, blue: 0.34)),
        ("fruit.dried", Color(red: 0.55, green: 0.33, blue: 0.24)),
        ("spice_herbal", Color(red: 0.35, green: 0.52, blue: 0.31)),
        ("sweet.browning", Color(red: 0.63, green: 0.38, blue: 0.18)),
        ("fruit.grape", Color(red: 0.52, green: 0.24, blue: 0.48)),
        ("fruit.pome", Color(red: 0.60, green: 0.70, blue: 0.30)),
        ("fruit.melon", Color(red: 0.85, green: 0.52, blue: 0.36)),
        ("cocoa_nut", Color(red: 0.45, green: 0.29, blue: 0.20)),
        ("fermented_alcoholic", Color(red: 0.58, green: 0.22, blue: 0.32)),
    ]
}

enum PersonalTasteProfile {
    private static let bundledProfile = try? BeanExplorerProfileResource.load()
    private static var bundledSnapshot: PersonalTasteProfileSnapshot {
        PersonalTasteProfileSnapshot.from(profile: bundledProfile)
    }

    static var ratedObservations: Int { bundledSnapshot.ratedObservations }
    static var lovedObservations: Int { bundledSnapshot.lovedObservations }
    static var substantiveNotes: Int { bundledSnapshot.substantiveNotes }
    static var headline: String { bundledSnapshot.headline }
    static var narrative: String { bundledSnapshot.narrative }
    static var families: [TasteProfileFamily] { bundledSnapshot.families }
    static var maximumLovedFamilyCount: Int { bundledSnapshot.maximumLovedFamilyCount }
    static var ratingTiers: [TasteProfileRatingTier] { bundledSnapshot.ratingTiers }

    static func liveSnapshot(store: CoffeeJournalStore) -> PersonalTasteProfileSnapshot {
        guard let bundledProfile else {
            return PersonalTasteProfileSnapshot.from(profile: nil)
        }
        let result = LiveTasteProfileBuilder.effectiveProfile(baseline: bundledProfile, store: store)
        return PersonalTasteProfileSnapshot.from(profile: result.effectiveProfile)
    }

    static func unknowns(coffees: [Coffee], logs: [BrewLog]) -> [TasteProfileUnknown] {
        let ratedLogs = logs.filter { $0.verdict != nil }
        let sellerRoastValues = coffees.compactMap {
            $0.sellerSensoryArchive?.roastLevel.compactMap(\.normalizedValue).first
        }
        let sellerRoastCounts = Dictionary(grouping: sellerRoastValues, by: { $0 }).mapValues(\.count)
        let sellerRoastSummary = sellerRoastCounts.keys.sorted()
            .map { "\($0) \(sellerRoastCounts[$0] ?? 0)" }
            .joined(separator: ", ")
        let bodyCount = ratedLogs.filter { $0.sensoryObservation?.body != nil }.count
        let finishCount = ratedLogs.filter { $0.sensoryObservation?.finish != nil }.count
        let acidityCount = ratedLogs.filter { $0.sensoryObservation?.acidity != nil }.count
        let bitternessCount = ratedLogs.filter { $0.sensoryObservation?.bitterness != nil }.count

        let roastSuggestion: String
        if sellerRoastSummary.isEmpty {
            roastSuggestion = "0 rated cups record direct cup-level roast notes. Seller roast text is archived separately when visible; aim for 3 rated cups per level."
        } else {
            roastSuggestion = "0 rated cups record direct cup-level roast notes (seller archive notes stored separately: \(sellerRoastSummary)). Aim for 3 rated cups per level."
        }

        return [
            TasteProfileUnknown(
                id: "roast",
                title: "Roast level",
                collectionSuggestion: roastSuggestion
            ),
            TasteProfileUnknown(
                id: "body",
                title: "Body & mouthfeel",
                collectionSuggestion: "\(bodyCount) rated cups recorded. Choose tea-like / silky / creamy / heavy after a cup."
            ),
            TasteProfileUnknown(
                id: "finish",
                title: "Finish",
                collectionSuggestion: "\(finishCount) rated cups recorded. Choose short / clean / sweet / lingering after a cup."
            ),
            TasteProfileUnknown(
                id: "limits",
                title: "Acidity & bitterness",
                collectionSuggestion: "Acidity \(acidityCount), bitterness \(bitternessCount) rated cups. Prioritize Ok or Disliked cups."
            )
        ]
    }
}
