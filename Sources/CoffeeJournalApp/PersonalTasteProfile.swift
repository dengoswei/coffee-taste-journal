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

enum PersonalTasteProfile {
    private static let bundledProfile = try? BeanExplorerProfileResource.load()
    static let ratedObservations = bundledProfile?.evidenceBase.ratedObservations ?? 0
    static let lovedObservations = bundledProfile?.evidenceBase.ratingDistribution["Loved"] ?? 0
    static let substantiveNotes = 3

    static let headline = "Citrus and stone fruit anchor your taste"
    static let narrative = "Across your highest-rated coffees, citrus and stone fruit repeat most often, followed by berries and tropical fruit. Ratings drive this profile; sparse written notes stay as clues, not preference claims."

    static let families: [TasteProfileFamily] = familyDisplay.map { item in
        let stats = bundledProfile?.statistics.categoryStats.first { $0.feature == item.id }
        let loved = bundledProfile?.statistics.topTierFamilies.first { $0.category == item.id }
        return TasteProfileFamily(
            id: item.id,
            name: item.name,
            lovedCount: loved?.topTierCount ?? 0,
            ratedCount: stats?.n ?? 0,
            weightedRating: stats?.weightedRating ?? 0,
            color: item.color
        )
    }
    static let maximumLovedFamilyCount = families.map(\.lovedCount).max() ?? 1

    static let ratingTiers: [TasteProfileRatingTier] = [
        TasteProfileRatingTier(id: "loved", name: "Loved", count: ratingCount("Loved"), color: Color(red: 0.72, green: 0.20, blue: 0.24)),
        TasteProfileRatingTier(id: "liked", name: "Liked", count: ratingCount("Liked"), color: CoffeeTheme.accent),
        TasteProfileRatingTier(id: "ok", name: "Ok", count: ratingCount("Ok"), color: CoffeeTheme.subtle),
        TasteProfileRatingTier(id: "disliked", name: "Disliked", count: ratingCount("Disliked"), color: Color.gray.opacity(0.35))
    ]

    static func unknowns(coffees: [Coffee], logs: [BrewLog]) -> [TasteProfileUnknown] {
        let coffeeByID = Dictionary(uniqueKeysWithValues: coffees.map { ($0.id, $0) })
        let roastValues = logs.compactMap { log in
            coffeeByID[log.coffeeID]?.sellerSensoryArchive?.roastLevel.compactMap(\.normalizedValue).first
        }
        let roastCounts = Dictionary(grouping: roastValues, by: { $0 }).mapValues(\.count)
        let roastCoverage = roastCounts.keys.sorted().map { "\($0) \(roastCounts[$0] ?? 0)" }.joined(separator: ", ")
        let bodyCount = logs.filter { $0.sensoryObservation?.body != nil }.count
        let finishCount = logs.filter { $0.sensoryObservation?.finish != nil }.count
        let acidityCount = logs.filter { $0.sensoryObservation?.acidity != nil }.count
        let bitternessCount = logs.filter { $0.sensoryObservation?.bitterness != nil }.count

        return [
            TasteProfileUnknown(
                id: "roast",
                title: "Roast level",
                collectionSuggestion: roastCoverage.isEmpty
                    ? "0 rated cups have a normalized roast level. Seller text is archived when visible; aim for 3 rated cups per level."
                    : "Rated-cup coverage: \(roastCoverage). Aim for 3 rated cups per level."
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

    private static let familyDisplay: [(id: String, name: String, color: Color)] = [
        ("fruit.citrus", "Citrus", Color(red: 0.96, green: 0.58, blue: 0.12)),
        ("fruit.stone", "Stone fruit", Color(red: 0.93, green: 0.42, blue: 0.31)),
        ("fruit.berry", "Berries", Color(red: 0.66, green: 0.16, blue: 0.28)),
        ("fruit.tropical", "Tropical fruit", Color(red: 0.91, green: 0.68, blue: 0.12)),
        ("floral", "Floral", Color(red: 0.67, green: 0.43, blue: 0.68)),
        ("fruit.dried", "Dried fruit", Color(red: 0.55, green: 0.33, blue: 0.24)),
        ("spice_herbal", "Spice & herbs", Color(red: 0.35, green: 0.52, blue: 0.31)),
        ("sweet.browning", "Caramel sweetness", Color(red: 0.63, green: 0.38, blue: 0.18))
    ]

    private static func ratingCount(_ tier: String) -> Int {
        bundledProfile?.evidenceBase.ratingDistribution[tier] ?? 0
    }
}
