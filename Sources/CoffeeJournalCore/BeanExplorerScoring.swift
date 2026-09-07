import Foundation

public enum BeanExplorerScoringError: Error, Equatable, Sendable {
    case invalidProfile
    case insufficientCandidates
}

public struct BeanExplorerScoreCandidate: Equatable, Sendable {
    public let id: String
    public let roaster: String
    public let name: String
    public let farm: String
    public let variety: String
    public let origin: String
    public let process: String
    public let descriptors: [String]
    public let isConfirmed: Bool
    public let isProvisional: Bool
    public let isMultiOriginBlend: Bool
    public let confirmedFields: Set<String>
    public let fieldProvenance: [String: BeanExplorerFieldProvenance]
    public let unresolvedFields: Set<String>
    
    /// Pre-matched flavor family IDs from normalize step.
    /// If provided, these are used directly instead of matching descriptors against lexicon.
    public let preMatchedFamilies: [String]?

    public init(
        id: String,
        roaster: String,
        name: String,
        farm: String = "",
        variety: String = "",
        origin: String,
        process: String,
        descriptors: [String],
        isConfirmed: Bool,
        isProvisional: Bool = false,
        isMultiOriginBlend: Bool = false,
        confirmedFields: Set<String> = [],
        fieldProvenance: [String: BeanExplorerFieldProvenance] = [:],
        unresolvedFields: Set<String> = [],
        preMatchedFamilies: [String]? = nil
    ) {
        self.id = id
        self.roaster = roaster
        self.name = name
        self.farm = farm
        self.variety = variety
        self.origin = origin
        self.process = process
        self.descriptors = descriptors
        self.isConfirmed = isConfirmed
        self.isProvisional = isProvisional
        self.isMultiOriginBlend = isMultiOriginBlend
        self.confirmedFields = confirmedFields
        self.fieldProvenance = fieldProvenance
        self.unresolvedFields = unresolvedFields
        self.preMatchedFamilies = preMatchedFamilies
    }
}

public struct BeanExplorerProfile: Decodable, Equatable, Sendable {
    public let schemaVersion: Int
    public let mode: String
    public let datasetGeneratedAt: String
    public let profileId: String
    public let scorerVersion: String
    public let lexiconVersion: String
    public let privacy: Privacy
    public let evidenceBase: EvidenceBase
    public let statistics: Statistics
    public let lexicon: Lexicon
    public let scoring: Scoring

    public struct Privacy: Decodable, Equatable, Sendable {
        public let containsRawObservations: Bool
        public let containsCoffeeIdentities: Bool
        public let containsNotesDatesOrBrewDetails: Bool
        public let historyAdjustmentAvailable: Bool
        public let roasterAffinityAvailable: Bool
    }

    public struct EvidenceBase: Decodable, Equatable, Sendable {
        public let ratedObservations: Int
        public let ratingDistribution: [String: Int]
    }

    public struct Statistics: Decodable, Equatable, Sendable {
        public let categoryStats: [FeatureStat]
        public let originStats: [FeatureStat]
        public let processStats: [FeatureStat]
        public let roasterStats: [FeatureStat]
        public let topTierFamilies: [TopTierFamily]
    }

    public struct FeatureStat: Decodable, Equatable, Sendable {
        public let feature: String
        public let n: Int
        public let weightedRating: Double?
    }

    public struct TopTierFamily: Decodable, Equatable, Sendable {
        public let category: String
        public let topTierCount: Int
    }

    public struct Lexicon: Decodable, Equatable, Sendable {
        public let categoryTerms: [String: [String]]
        public let qualityTerms: [String: [String]]
    }

    public struct Scoring: Decodable, Equatable, Sendable {
        public let ratingScale: RangeConfig
        public let fitWeights: FitWeights
        public let unknownFit: Double
        public let qualityBonus: QualityBonus
        public let topTierBonus: TopTierBonus
        public let estateSignatureBonus: EstateSignatureBonus
        public let roasterBonus: RoasterBonus
        public let novelty: Novelty
        public let frontier: Frontier
        public let nearTieFitDelta: Double
        public let history: History
    }

    public struct RangeConfig: Decodable, Equatable, Sendable {
        public let min: Double
        public let max: Double
    }

    public struct FitWeights: Decodable, Equatable, Sendable {
        public let sensory: Double
        public let origin: Double
        public let process: Double
    }

    public struct QualityBonus: Decodable, Equatable, Sendable {
        public let cap: Double
        public let signals: [String: Double]
    }

    public struct TopTierBonus: Decodable, Equatable, Sendable {
        public let perFamily: Double
        public let cap: Double
    }

    public struct EstateSignatureBonus: Decodable, Equatable, Sendable {
        public let cap: Double
        public let rules: [EstateSignatureRule]
    }

    public struct EstateSignatureRule: Decodable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let origins: [String]
        public let estateAliases: [String]
        public let varietyAliases: [String]
        public let bonus: Double
    }

    public struct RoasterBonus: Decodable, Equatable, Sendable {
        public let scale: Double
        public let cap: Double
    }

    public struct Novelty: Decodable, Equatable, Sendable {
        public let weights: NoveltyWeights
        public let categoryFullFamiliarityObservations: Double
        public let originFamiliarity: Familiarity
        public let processFamiliarity: Familiarity
    }

    public struct NoveltyWeights: Decodable, Equatable, Sendable {
        public let category: Double
        public let origin: Double
        public let process: Double
    }

    public struct Familiarity: Decodable, Equatable, Sendable {
        public let known: Double
        public let unknown: Double
    }

    public struct Frontier: Decodable, Equatable, Sendable {
        public let minFit: Double
        public let noveltyWeight: Double
        public let fitWeight: Double
        public let minTopTierCount: Int
        public let minCategoryObservations: Int
    }

    public struct History: Decodable, Equatable, Sendable {
        public let mode: String
    }

    public static func decode(_ data: Data) throws -> BeanExplorerProfile {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Self.self, from: data)
    }
}

public struct BeanExplorerExclusion: Equatable, Sendable, Codable {
    public let candidateID: String
    public let reason: String
}

public struct BeanExplorerFamiliarBridge: Equatable, Sendable, Codable {
    public let familyID: String
    public let familyName: String
    public let lovedCount: Int
    public let observations: Int
}

public struct BeanExplorerScore: Identifiable, Equatable, Sendable, Codable {
    public var id: String { candidateID }
    public let candidateID: String
    public let roaster: String
    public let name: String
    public let fit: Double
    public let novelty: Double
    public let matchedFamilies: [String]
    public let unmatchedDescriptors: [String]?
    public let estateSignatureLabel: String?
    public let estateSignatureBonus: Double?
    public let familiarBridges: [BeanExplorerFamiliarBridge]
    public let noveltyDimensions: [String]

    public init(
        candidateID: String,
        roaster: String,
        name: String,
        fit: Double,
        novelty: Double,
        matchedFamilies: [String],
        unmatchedDescriptors: [String]? = nil,
        estateSignatureLabel: String? = nil,
        estateSignatureBonus: Double? = nil,
        familiarBridges: [BeanExplorerFamiliarBridge],
        noveltyDimensions: [String]
    ) {
        self.candidateID = candidateID
        self.roaster = roaster
        self.name = name
        self.fit = fit
        self.novelty = novelty
        self.matchedFamilies = matchedFamilies
        self.unmatchedDescriptors = unmatchedDescriptors
        self.estateSignatureLabel = estateSignatureLabel
        self.estateSignatureBonus = estateSignatureBonus
        self.familiarBridges = familiarBridges
        self.noveltyDimensions = noveltyDimensions
    }

    public func recommendationReason(frontier: Bool) -> String {
        let labels = familiarBridges.map(\.familyName).prefix(3).joined(separator: ", ")
        let evidence = labels.isEmpty
            ? "its seller notes have no computed familiar bridge in the current profile"
            : "its seller notes connect to \(labels), which recur in your higher-rated coffees"
        let bonusText = String(format: "%.1f", estateSignatureBonus ?? 0)
        let provenance = estateSignatureLabel.map {
            " Its verified estate/variety combination matches the curated signature \($0) (+\(bonusText) Fit)."
        } ?? ""
        let gap = (unmatchedDescriptors ?? []).isEmpty
            ? ""
            : " Unrecognized original seller terms did not affect Fit: \((unmatchedDescriptors ?? []).joined(separator: ", "))."
        if frontier {
            let exploration = noveltyDimensions.first.map { ", while adding \($0) for exploration" }
                ?? "; no computed novelty dimension was identified"
            return "Why this pick: \(evidence)\(exploration).\(provenance)\(gap) Seller notes are claims, not guaranteed cup results."
        }
        return "Why this pick: \(evidence).\(provenance)\(gap) Seller notes are claims, not guaranteed cup results."
    }
}

public struct BeanExplorerFitBand: Identifiable, Equatable, Sendable, Codable {
    public let id: Int
    public let scores: [BeanExplorerScore]
    public var isSimilarFit: Bool { scores.count > 1 }
}

public struct BeanExplorerComparison: Equatable, Sendable, Codable {
    public let profileID: String
    public let scorerVersion: String
    public let datasetGeneratedAt: String
    public let ratedObservations: Int
    public let ranking: [BeanExplorerScore]
    public let fitBands: [BeanExplorerFitBand]
    public let bestSupportedMatch: BeanExplorerScore
    public let frontierPick: BeanExplorerScore?
    public let excluded: [BeanExplorerExclusion]
}

struct BeanExplorerResolvedScores: Equatable, Sendable {
    let ranking: [BeanExplorerScore]
    let fitBands: [BeanExplorerFitBand]
    let bestSupportedMatch: BeanExplorerScore
    let frontierPick: BeanExplorerScore?
}

public struct BeanExplorerScorer: Sendable {
    public static let compiledScorerVersion = "d0974369c4a488e8931dd498588f342cb73e3e755dcd4d5f38889544d3c6e7b4"
    public let profile: BeanExplorerProfile

    public init(profile: BeanExplorerProfile) throws {
        guard Self.profileIsValid(profile) else {
            throw BeanExplorerScoringError.invalidProfile
        }
        self.profile = profile
    }

    public func compare(_ candidates: [BeanExplorerScoreCandidate]) throws -> BeanExplorerComparison {
        var rows: [BeanExplorerScore] = []
        var excluded: [BeanExplorerExclusion] = []

        for rawCandidate in candidates {
            let candidate = normalizedCandidate(rawCandidate)
            if let reason = exclusionReason(candidate) {
                excluded.append(.init(candidateID: candidate.id, reason: reason))
            } else {
                rows.append(score(candidate))
            }
        }

        guard !rows.isEmpty else {
            throw BeanExplorerScoringError.insufficientCandidates
        }

        let resolved = Self.resolveScoredRows(rows, profile: profile)

        return BeanExplorerComparison(
            profileID: profile.profileId,
            scorerVersion: profile.scorerVersion,
            datasetGeneratedAt: profile.datasetGeneratedAt,
            ratedObservations: profile.evidenceBase.ratedObservations,
            ranking: resolved.ranking,
            fitBands: resolved.fitBands,
            bestSupportedMatch: resolved.bestSupportedMatch,
            frontierPick: resolved.frontierPick,
            excluded: excluded
        )
    }

    /// Apply only the deterministic bundled vocabulary and canonical aliases.
    /// Caller-supplied or remote family mappings never affect scoring.
    public func normalizedCandidate(_ candidate: BeanExplorerScoreCandidate) -> BeanExplorerScoreCandidate {
        let deterministicFamilies = matchedKeys(parts: candidate.descriptors, vocabulary: profile.lexicon.categoryTerms)
        return BeanExplorerScoreCandidate(
            id: candidate.id,
            roaster: candidate.roaster,
            name: candidate.name,
            farm: candidate.farm,
            variety: candidate.variety,
            origin: canonicalOrigin(candidate.origin),
            process: canonicalProcess(candidate.process),
            descriptors: candidate.descriptors,
            isConfirmed: candidate.isConfirmed,
            isProvisional: candidate.isProvisional,
            isMultiOriginBlend: candidate.isMultiOriginBlend,
            confirmedFields: candidate.confirmedFields,
            fieldProvenance: candidate.fieldProvenance,
            unresolvedFields: candidate.unresolvedFields,
            preMatchedFamilies: deterministicFamilies
        )
    }

    static func resolveScoredRows(
        _ rows: [BeanExplorerScore],
        profile: BeanExplorerProfile
    ) -> BeanExplorerResolvedScores {
        let ranked = rows.sorted {
            if $0.fit != $1.fit { return $0.fit > $1.fit }
            if $0.novelty != $1.novelty { return $0.novelty > $1.novelty }
            return $0.candidateID < $1.candidateID
        }
        precondition(!ranked.isEmpty)
        let best = ranked[0]
        let frontierConfig = profile.scoring.frontier
        let frontier = ranked
            .filter {
                $0.candidateID != best.candidateID &&
                $0.fit >= frontierConfig.minFit &&
                !$0.familiarBridges.isEmpty
            }
            .max {
                let lhsBlend = $0.novelty * frontierConfig.noveltyWeight + $0.fit * frontierConfig.fitWeight
                let rhsBlend = $1.novelty * frontierConfig.noveltyWeight + $1.fit * frontierConfig.fitWeight
                if lhsBlend != rhsBlend { return lhsBlend < rhsBlend }
                if $0.fit != $1.fit { return $0.fit < $1.fit }
                return $0.candidateID > $1.candidateID
            }

        let fitBands = Self.makeFitBands(ranked, threshold: profile.scoring.nearTieFitDelta)
        return BeanExplorerResolvedScores(
            ranking: ranked,
            fitBands: fitBands,
            bestSupportedMatch: best,
            frontierPick: frontier
        )
    }

    public func exclusionReason(_ candidate: BeanExplorerScoreCandidate) -> String? {
        let scoreFields: Set<String> = ["roaster", "name", "origin", "process", "flavor_notes"]
        let requiredScoreFields = candidate.isMultiOriginBlend
            ? scoreFields.subtracting(["origin"])
            : scoreFields
        guard candidate.isConfirmed || candidate.isProvisional else {
            return "Confirm this candidate after reviewing the extracted fields."
        }
        guard candidate.unresolvedFields.isDisjoint(with: requiredScoreFields) else {
            return "Resolve uncertain score inputs before comparison."
        }
        guard !normalized(candidate.roaster).isEmpty else { return "Roaster is required." }
        guard !normalized(candidate.name).isEmpty else { return "Full coffee name is required." }
        if !candidate.isMultiOriginBlend {
            guard !normalized(candidate.origin).isEmpty else { return "Origin is required." }
        }
        guard !normalized(candidate.process).isEmpty else { return "Process is required." }
        
        let hasMatchedFamilies = !matchedKeys(
            parts: candidate.descriptors,
            vocabulary: profile.lexicon.categoryTerms
        ).isEmpty
        guard hasMatchedFamilies else {
            return "Add at least one seller flavor note recognized by the profile."
        }
        
        guard requiredScoreFields.isSubset(of: candidate.confirmedFields) else {
            return "Confirm every field used by the scorer."
        }
        guard requiredScoreFields.allSatisfy({ candidate.fieldProvenance[$0] != nil }) else {
            return "Every score input needs visible or user-entered provenance."
        }
        return nil
    }

    private func score(_ candidate: BeanExplorerScoreCandidate) -> BeanExplorerScore {
        let config = profile.scoring
        
        let categories = matchedKeys(parts: candidate.descriptors, vocabulary: profile.lexicon.categoryTerms)
        
        let qualitySignals = matchedKeys(parts: candidate.descriptors, vocabulary: profile.lexicon.qualityTerms)
        let categoryStats = statMap(profile.statistics.categoryStats)
        let originStats = statMap(profile.statistics.originStats)
        let processStats = statMap(profile.statistics.processStats)
        let roasterStats = statMap(profile.statistics.roasterStats)

        let familyScores = categories.compactMap { category -> Double? in
            guard let rating = categoryStats[normalized(category)]?.weightedRating else { return nil }
            return normalizedRating(rating)
        }
        let sensoryFit = familyScores.isEmpty ? config.unknownFit : familyScores.reduce(0, +) / Double(familyScores.count)
        let originRow = originStats[normalized(candidate.origin)]
        let processRow = processStats[normalized(candidate.process)]
        let originFit = originRow?.weightedRating.map(normalizedRating) ?? config.unknownFit
        let processFit = processRow?.weightedRating.map(normalizedRating) ?? config.unknownFit
        let baseFit = sensoryFit * config.fitWeights.sensory + originFit * config.fitWeights.origin + processFit * config.fitWeights.process

        let qualityBonus = min(config.qualityBonus.cap, qualitySignals.reduce(0) { $0 + (config.qualityBonus.signals[$1] ?? 0) })
        let topTier = Set(profile.statistics.topTierFamilies.map(\.category))
        let topTierHits = topTier.intersection(categories)
        let topTierBonus = min(config.topTierBonus.cap, config.topTierBonus.perFamily * Double(topTierHits.count))
        let estateSignature = matchedEstateSignature(candidate)
        let estateSignatureBonus = min(config.estateSignatureBonus.cap, estateSignature?.bonus ?? 0)
        var roasterBonus = 0.0
        if let rating = roasterStats[normalized(candidate.roaster)]?.weightedRating {
            let scaled = normalizedRating(rating)
            roasterBonus = max(-config.roasterBonus.cap, min(config.roasterBonus.cap, (scaled - 50) * config.roasterBonus.scale))
        }
        let fit = min(100, baseFit + qualityBonus + topTierBonus + estateSignatureBonus + roasterBonus)

        let familyFamiliarity = categories.compactMap { category -> Double? in
            guard let row = categoryStats[normalized(category)] else { return nil }
            return min(1, Double(row.n) / config.novelty.categoryFullFamiliarityObservations) * 100
        }
        let categoryFamiliarity = familyFamiliarity.isEmpty ? 0 : familyFamiliarity.reduce(0, +) / Double(familyFamiliarity.count)
        let originFamiliarity = originRow == nil && !candidate.isMultiOriginBlend
            ? config.novelty.originFamiliarity.unknown
            : config.novelty.originFamiliarity.known
        let processFamiliarity = processRow == nil ? config.novelty.processFamiliarity.unknown : config.novelty.processFamiliarity.known
        let novelty = max(0, min(100, 100 - (
            categoryFamiliarity * config.novelty.weights.category +
            originFamiliarity * config.novelty.weights.origin +
            processFamiliarity * config.novelty.weights.process
        )))

        let bridges = categories.compactMap { category -> BeanExplorerFamiliarBridge? in
            guard let tier = profile.statistics.topTierFamilies.first(where: { $0.category == category }),
                  let observations = categoryStats[normalized(category)]?.n,
                  Self.bridgeQualifies(
                    topTierCount: tier.topTierCount,
                    observations: observations,
                    profile: profile
                  ) else { return nil }
            return .init(
                familyID: category,
                familyName: Self.familyName(category),
                lovedCount: tier.topTierCount,
                observations: observations
            )
        }
        let noveltyDimensions = [
            originRow == nil && !candidate.isMultiOriginBlend
                ? "an origin absent from this profile snapshot" : nil,
            processRow == nil ? "a process absent from this profile snapshot" : nil,
            categoryFamiliarity < 100 ? "flavor families with sparse snapshot coverage" : nil,
        ].compactMap { $0 }

        return BeanExplorerScore(
            candidateID: candidate.id,
            roaster: candidate.roaster,
            name: candidate.name,
            fit: rounded(fit),
            novelty: rounded(novelty),
            matchedFamilies: categories.map(Self.familyName),
            unmatchedDescriptors: unmatchedDescriptors(candidate.descriptors),
            estateSignatureLabel: estateSignature?.label,
            estateSignatureBonus: rounded(estateSignatureBonus),
            familiarBridges: bridges,
            noveltyDimensions: noveltyDimensions
        )
    }

    private func matchedEstateSignature(
        _ candidate: BeanExplorerScoreCandidate
    ) -> BeanExplorerProfile.EstateSignatureRule? {
        let origin = canonicalOrigin(candidate.origin)
        let estateSources = [candidate.farm, candidate.name].filter { !normalized($0).isEmpty }
        let varietySources = [candidate.variety, candidate.name].filter { !normalized($0).isEmpty }
        return profile.scoring.estateSignatureBonus.rules
            .filter { rule in
                rule.origins.contains(origin) &&
                    estateSources.contains { source in
                        rule.estateAliases.contains { termMatches(haystack: normalized(source), term: $0) }
                    } &&
                    varietySources.contains { source in
                        rule.varietyAliases.contains { termMatches(haystack: normalized(source), term: $0) }
                    }
            }
            .max {
                if $0.bonus != $1.bonus { return $0.bonus < $1.bonus }
                return $0.id < $1.id
            }
    }

    private func normalizedRating(_ value: Double) -> Double {
        let range = profile.scoring.ratingScale
        return max(0, min(100, ((value - range.min) / (range.max - range.min)) * 100))
    }

    private func statMap(_ rows: [BeanExplorerProfile.FeatureStat]) -> [String: BeanExplorerProfile.FeatureStat] {
        Dictionary(uniqueKeysWithValues: rows.map { (normalized($0.feature), $0) })
    }

    private func matchedKeys(parts: [String], vocabulary: [String: [String]]) -> [String] {
        var matched = Set<String>()
        for rawPart in parts {
            let part = normalized(rawPart)
            var hits: [(range: Range<String.Index>, key: String)] = []
            for (key, terms) in vocabulary {
                for term in terms {
                    hits.append(contentsOf: termMatchRanges(haystack: part, term: term).map { ($0, key) })
                }
            }
            hits.sort {
                let lhsLength = part.distance(from: $0.range.lowerBound, to: $0.range.upperBound)
                let rhsLength = part.distance(from: $1.range.lowerBound, to: $1.range.upperBound)
                if lhsLength != rhsLength { return lhsLength > rhsLength }
                if $0.range.lowerBound != $1.range.lowerBound { return $0.range.lowerBound < $1.range.lowerBound }
                return $0.key < $1.key
            }
            var selected: [Range<String.Index>] = []
            for hit in hits where !selected.contains(where: { $0.overlaps(hit.range) && $0 != hit.range }) {
                if !selected.contains(hit.range) { selected.append(hit.range) }
                matched.insert(hit.key)
            }
        }
        return matched.sorted()
    }

    public func unmatchedDescriptors(_ descriptors: [String]) -> [String] {
        descriptors.filter {
            matchedKeys(parts: [$0], vocabulary: profile.lexicon.categoryTerms).isEmpty &&
                matchedKeys(parts: [$0], vocabulary: profile.lexicon.qualityTerms).isEmpty
        }
    }

    private func termMatches(haystack: String, term: String) -> Bool {
        !termMatchRanges(haystack: haystack, term: term).isEmpty
    }

    private func termMatchRanges(haystack: String, term: String) -> [Range<String.Index>] {
        let needle = normalized(term)
        guard !needle.isEmpty else { return [] }
        let requiresBoundary = needle.unicodeScalars.contains { scalar in
            (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 97 && scalar.value <= 122)
        }
        var matches: [Range<String.Index>] = []
        var searchStart = haystack.startIndex
        while searchStart < haystack.endIndex,
              let range = haystack.range(of: needle, range: searchStart..<haystack.endIndex) {
            let beforeOK = !requiresBoundary || range.lowerBound == haystack.startIndex || !isASCIIAlphanumeric(haystack[haystack.index(before: range.lowerBound)])
            let afterOK = !requiresBoundary || range.upperBound == haystack.endIndex || !isASCIIAlphanumeric(haystack[range.upperBound])
            if beforeOK && afterOK { matches.append(range) }
            searchStart = range.upperBound
        }
        return matches
    }

    private func canonicalOrigin(_ value: String) -> String {
        let key = normalized(value)
        let aliases = [
            "玻利维亚": "Bolivia", "bolivia": "Bolivia",
            "哥伦比亚": "Colombia", "colombia": "Colombia",
            "埃塞俄比亚": "Ethiopia", "ethiopia": "Ethiopia",
            "肯尼亚": "Kenya", "kenya": "Kenya",
            "巴拿马": "Panama", "panama": "Panama",
            "秘鲁": "Peru", "peru": "Peru",
        ]
        return aliases[key] ?? value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func canonicalProcess(_ value: String) -> String {
        let key = normalized(value)
        let rules: [([String], String)] = [
            (["carbonic", "maceration", "二氧化碳浸渍", "cm果皮", "cm co-ferment"], "Carbonic Maceration"),
            (["anaerobic washed", "厌氧水洗"], "Anaerobic Washed"),
            (["anaerobic", "anoxic", "厌氧"], "Anaerobic Natural"),
            (["semi-washed", "semi washed", "半水洗"], "Semi-washed"),
            (["honey", "蜜处理"], "Honey"),
            (["washed", "水洗"], "Washed"),
            (["natural", "日晒"], "Natural"),
            (["blend", "拼配", "配方豆"], "Blend"),
        ]
        return rules.first(where: { needles, _ in needles.contains(where: key.contains) })?.1
            ?? value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalized(_ value: String) -> String {
        Self.contractNormalize(value)
    }

    private func isASCIIAlphanumeric(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 97 && scalar.value <= 122)
        }
    }

    private func rounded(_ value: Double) -> Double {
        Self.contractRoundTenth(value)
    }

    private static func familyName(_ id: String) -> String {
        [
            "fruit.citrus": "Citrus",
            "fruit.stone": "Stone fruit",
            "fruit.berry": "Berries",
            "fruit.tropical": "Tropical fruit",
            "fruit.dried": "Dried fruit",
            "fruit.melon": "Melon",
            "fruit.grape": "Grape & wine",
            "fruit.pome": "Apple & pear",
            "floral": "Floral",
            "spice_herbal": "Spice & herbs",
            "tea": "Tea",
            "sweet.browning": "Caramel sweetness",
            "cocoa_nut": "Cocoa & nuts",
            "fermented_alcoholic": "Fermented & alcoholic",
        ][id] ?? id
    }

    private static func profileIsValid(_ profile: BeanExplorerProfile) -> Bool {
        let fitTotal = profile.scoring.fitWeights.sensory + profile.scoring.fitWeights.origin + profile.scoring.fitWeights.process
        let noveltyTotal = profile.scoring.novelty.weights.category + profile.scoring.novelty.weights.origin + profile.scoring.novelty.weights.process
        let frontierTotal = profile.scoring.frontier.noveltyWeight + profile.scoring.frontier.fitWeight
        let allStats = profile.statistics.categoryStats + profile.statistics.originStats + profile.statistics.processStats
        let normalizedFeatures = allStats.map { contractNormalized($0.feature) }
        let estateRules = profile.scoring.estateSignatureBonus.rules
        let estateRulesAreValid = profile.scoring.estateSignatureBonus.cap == 4.0 &&
            !estateRules.isEmpty &&
            estateRules.allSatisfy {
                !$0.id.isEmpty && !$0.label.isEmpty && !$0.origins.isEmpty &&
                    !$0.estateAliases.isEmpty && !$0.varietyAliases.isEmpty &&
                    $0.bonus > 0 && $0.bonus <= profile.scoring.estateSignatureBonus.cap
            }
        return profile.schemaVersion == 1 &&
            profile.mode == "portable_profile" &&
            profile.profileId.count == 64 &&
            profile.scorerVersion == compiledScorerVersion &&
            profile.lexiconVersion.count == 64 &&
            abs(fitTotal - 1) < 0.000_001 &&
            abs(noveltyTotal - 1) < 0.000_001 &&
            abs(frontierTotal - 1) < 0.000_001 &&
            profile.scoring.fitWeights.sensory == 0.75 &&
            profile.scoring.fitWeights.origin == 0.15 &&
            profile.scoring.fitWeights.process == 0.10 &&
            profile.scoring.novelty.weights.category == 0.50 &&
            profile.scoring.novelty.weights.origin == 0.25 &&
            profile.scoring.novelty.weights.process == 0.25 &&
            profile.scoring.frontier.minFit == 60.0 &&
            profile.scoring.frontier.noveltyWeight == 0.55 &&
            profile.scoring.frontier.fitWeight == 0.45 &&
            profile.scoring.ratingScale.max > profile.scoring.ratingScale.min &&
            profile.scoring.nearTieFitDelta == 1.5 &&
            profile.scoring.frontier.minTopTierCount == 3 &&
            profile.scoring.frontier.minCategoryObservations == 6 &&
            profile.scoring.history.mode == "unavailable_without_private" &&
            !profile.privacy.containsRawObservations &&
            !profile.privacy.containsCoffeeIdentities &&
            !profile.privacy.containsNotesDatesOrBrewDetails &&
            !profile.privacy.historyAdjustmentAvailable &&
            !profile.privacy.roasterAffinityAvailable &&
            profile.statistics.roasterStats.isEmpty &&
            estateRulesAreValid &&
            Set(normalizedFeatures).count == normalizedFeatures.count &&
            !profile.lexicon.categoryTerms.isEmpty
    }

    static func makeFitBands(
        _ rows: [BeanExplorerScore],
        threshold: Double
    ) -> [BeanExplorerFitBand] {
        var grouped: [[BeanExplorerScore]] = []
        var anchorFit: Double?
        for row in rows {
            if anchorFit == nil || (anchorFit! - row.fit) > threshold {
                grouped.append([])
                anchorFit = row.fit
            }
            grouped[grouped.count - 1].append(row)
        }
        return grouped.enumerated().map { .init(id: $0.offset, scores: $0.element) }
    }

    static func bridgeQualifies(
        topTierCount: Int,
        observations: Int,
        profile: BeanExplorerProfile
    ) -> Bool {
        topTierCount >= profile.scoring.frontier.minTopTierCount &&
            observations >= profile.scoring.frontier.minCategoryObservations
    }

    private static func contractNormalized(_ value: String) -> String {
        contractNormalize(value)
    }

    public static func contractNormalize(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping
            .lowercased(with: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    public static func explicitlyLabelsMultiOriginBlend(_ name: String) -> Bool {
        let normalized = contractNormalize(name)
        if normalized.contains("拼配") || normalized.contains("配方豆") {
            return true
        }
        return normalized
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .contains("blend")
    }

    public static func contractRoundTenth(_ value: Double) -> Double {
        (value * 10).rounded(.toNearestOrAwayFromZero) / 10
    }
}
