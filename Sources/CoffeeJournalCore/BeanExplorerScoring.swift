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
    public let roastLevel: String
    public let descriptors: [String]
    public let confirmedFlavorAliases: [String: String]
    public let classifiedFlavorFamilies: [String: [String]]
    public let suppressedIntensityNotes: Set<String>
    public let isConfirmed: Bool
    public let isProvisional: Bool
    public let isMultiOriginBlend: Bool
    public let confirmedFields: Set<String>
    public let fieldProvenance: [String: BeanExplorerFieldProvenance]
    public let unresolvedFields: Set<String>

    public var isMissingSingleOrigin: Bool {
        !isMultiOriginBlend && BeanExplorerScorer.contractNormalize(origin).isEmpty
    }
    
    /// Diagnostic output from normalization. The scorer always recomputes this
    /// value from descriptors and the bundled lexicon before using it.
    public let preMatchedFamilies: [String]?

    public init(
        id: String,
        roaster: String,
        name: String,
        farm: String = "",
        variety: String = "",
        origin: String,
        process: String,
        roastLevel: String = "",
        descriptors: [String],
        confirmedFlavorAliases: [String: String] = [:],
        classifiedFlavorFamilies: [String: [String]] = [:],
        suppressedIntensityNotes: Set<String> = [],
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
        self.roastLevel = roastLevel
        self.descriptors = descriptors
        self.confirmedFlavorAliases = confirmedFlavorAliases
        self.classifiedFlavorFamilies = classifiedFlavorFamilies
        self.suppressedIntensityNotes = suppressedIntensityNotes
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

    public init(
        schemaVersion: Int,
        mode: String,
        datasetGeneratedAt: String,
        profileId: String,
        scorerVersion: String,
        lexiconVersion: String,
        privacy: Privacy,
        evidenceBase: EvidenceBase,
        statistics: Statistics,
        lexicon: Lexicon,
        scoring: Scoring
    ) {
        self.schemaVersion = schemaVersion
        self.mode = mode
        self.datasetGeneratedAt = datasetGeneratedAt
        self.profileId = profileId
        self.scorerVersion = scorerVersion
        self.lexiconVersion = lexiconVersion
        self.privacy = privacy
        self.evidenceBase = evidenceBase
        self.statistics = statistics
        self.lexicon = lexicon
        self.scoring = scoring
    }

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
        public let substantiveFirstPersonNotes: Int?
        public let ratedEntities: Int?

        public init(
            ratedObservations: Int,
            ratingDistribution: [String: Int],
            substantiveFirstPersonNotes: Int? = nil,
            ratedEntities: Int? = nil
        ) {
            self.ratedObservations = ratedObservations
            self.ratingDistribution = ratingDistribution
            self.substantiveFirstPersonNotes = substantiveFirstPersonNotes
            self.ratedEntities = ratedEntities
        }
    }

    public struct Statistics: Decodable, Equatable, Sendable {
        public let globalPriorRating: Double
        public let categoryStats: [FeatureStat]
        public let originStats: [FeatureStat]
        public let processStats: [FeatureStat]
        public let varietyStats: [FeatureStat]
        public let roastStyleStats: [FeatureStat]
        public let roasterStats: [FeatureStat]
        public let topTierFamilies: [TopTierFamily]

        public init(
            globalPriorRating: Double,
            categoryStats: [FeatureStat],
            originStats: [FeatureStat],
            processStats: [FeatureStat],
            varietyStats: [FeatureStat],
            roastStyleStats: [FeatureStat],
            roasterStats: [FeatureStat],
            topTierFamilies: [TopTierFamily]
        ) {
            self.globalPriorRating = globalPriorRating
            self.categoryStats = categoryStats
            self.originStats = originStats
            self.processStats = processStats
            self.varietyStats = varietyStats
            self.roastStyleStats = roastStyleStats
            self.roasterStats = roasterStats
            self.topTierFamilies = topTierFamilies
        }
    }

    public struct FeatureStat: Decodable, Equatable, Sendable {
        public let feature: String
        public let n: Int
        public let weightedRating: Double?

        public init(feature: String, n: Int, weightedRating: Double?) {
            self.feature = feature
            self.n = n
            self.weightedRating = weightedRating
        }
    }

    public struct TopTierFamily: Decodable, Equatable, Sendable {
        public let category: String
        public let topTierCount: Int

        public init(category: String, topTierCount: Int) {
            self.category = category
            self.topTierCount = topTierCount
        }
    }

    public struct Lexicon: Decodable, Equatable, Sendable {
        public let categoryTerms: [String: [String]]
        public let qualityTerms: [String: [String]]
    }

    public struct Scoring: Decodable, Equatable, Sendable {
        public let ratingScale: RangeConfig
        public let fitWeights: FitWeights
        public let unknownFit: Double
        public let empiricalBayes: EmpiricalBayes
        public let sensoryTopK: SensoryTopK
        public let qualityBonus: QualityBonus
        public let topTierBonus: TopTierBonus
        public let estateSignatureBonus: EstateSignatureBonus
        public let roasterBonus: RoasterBonus
        public let roastStyleBonus: RoastStyleBonus
        public let novelty: Novelty
        public let rarityRules: RarityRules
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

    public struct EmpiricalBayes: Decodable, Equatable, Sendable {
        public let priorStrength: Double
    }

    public struct SensoryTopK: Decodable, Equatable, Sendable {
        public let k: Int
        public let topWeight: Double
    }

    public struct QualityBonus: Decodable, Equatable, Sendable {
        public let cap: Double
        public let signals: [String: Double]
    }

    public struct TopTierBonus: Decodable, Equatable, Sendable {
        public let firmMinCount: Int
        public let firmPerFamily: Double
        public let thinPerFamily: Double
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

    public struct RoastStyleBonus: Decodable, Equatable, Sendable {
        public let scale: Double
        public let cap: Double
    }

    public struct Novelty: Decodable, Equatable, Sendable {
        public let weights: NoveltyWeights
        public let categoryFullFamiliarityObservations: Double
        public let originFullFamiliarityObservations: Double
        public let processFullFamiliarityObservations: Double
        public let varietyFullFamiliarityObservations: Double
    }

    public struct NoveltyWeights: Decodable, Equatable, Sendable {
        public let category: Double
        public let origin: Double
        public let process: Double
        public let variety: Double
    }

    public struct RareCultivarRule: Decodable, Equatable, Sendable {
        public let canonical: String
        public let aliases: [String]
        public let badge: String
    }

    public struct NotableTerroirRule: Decodable, Equatable, Sendable {
        public let origins: [String]
        public let aliases: [String]
        public let badge: String
    }

    public struct RarityRules: Decodable, Equatable, Sendable {
        public let rareCultivars: [RareCultivarRule]
        public let notableTerroirs: [NotableTerroirRule]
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
    public let missingInputs: [String]?
    public let roastStyle: String?
    public let rarityHighlights: [String]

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
        noveltyDimensions: [String],
        missingInputs: [String]? = nil,
        roastStyle: String? = nil,
        rarityHighlights: [String] = []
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
        self.missingInputs = missingInputs
        self.roastStyle = roastStyle
        self.rarityHighlights = rarityHighlights
    }

    private enum CodingKeys: String, CodingKey {
        case candidateID, roaster, name, fit, novelty, matchedFamilies, unmatchedDescriptors
        case estateSignatureLabel, estateSignatureBonus, familiarBridges, noveltyDimensions
        case missingInputs, roastStyle, rarityHighlights
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.candidateID = try container.decode(String.self, forKey: .candidateID)
        self.roaster = try container.decode(String.self, forKey: .roaster)
        self.name = try container.decode(String.self, forKey: .name)
        self.fit = try container.decode(Double.self, forKey: .fit)
        self.novelty = try container.decode(Double.self, forKey: .novelty)
        self.matchedFamilies = try container.decode([String].self, forKey: .matchedFamilies)
        self.unmatchedDescriptors = try container.decodeIfPresent([String].self, forKey: .unmatchedDescriptors)
        self.estateSignatureLabel = try container.decodeIfPresent(String.self, forKey: .estateSignatureLabel)
        self.estateSignatureBonus = try container.decodeIfPresent(Double.self, forKey: .estateSignatureBonus)
        self.familiarBridges = try container.decode([BeanExplorerFamiliarBridge].self, forKey: .familiarBridges)
        self.noveltyDimensions = try container.decode([String].self, forKey: .noveltyDimensions)
        self.missingInputs = try container.decodeIfPresent([String].self, forKey: .missingInputs)
        self.roastStyle = try container.decodeIfPresent(String.self, forKey: .roastStyle)
        self.rarityHighlights = try container.decodeIfPresent([String].self, forKey: .rarityHighlights) ?? []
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
        var gap = (unmatchedDescriptors ?? []).isEmpty
            ? ""
            : " Unrecognized original seller terms did not affect Fit: \((unmatchedDescriptors ?? []).joined(separator: ", "))."
        if (missingInputs ?? []).contains("origin") {
            gap += " Information incomplete: Origin is missing; its contribution to Fit and Novelty is 0."
        }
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
    public static let compiledScorerVersion = "331f2424c1dd2b4b43590db272a0df506df4ec9f5a1bcd0e0cd8c930427bde44"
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

    /// Use the bundled vocabulary and explicitly reviewed canonical terms.
    /// Caller-supplied or remote family IDs never affect scoring.
    public func normalizedCandidate(_ candidate: BeanExplorerScoreCandidate) -> BeanExplorerScoreCandidate {
        let resolution = resolveFlavorClassification(candidate)
        return BeanExplorerScoreCandidate(
            id: candidate.id,
            roaster: RoasterIdentity.displayName(candidate.roaster),
            name: candidate.name,
            farm: candidate.farm,
            variety: Self.canonicalVarieties(candidate.variety).joined(separator: " / "),
            origin: Self.canonicalOrigin(candidate.origin),
            process: canonicalProcess(candidate.process),
            roastLevel: candidate.roastLevel,
            descriptors: resolution.descriptors,
            confirmedFlavorAliases: candidate.confirmedFlavorAliases,
            classifiedFlavorFamilies: candidate.classifiedFlavorFamilies,
            suppressedIntensityNotes: candidate.suppressedIntensityNotes,
            isConfirmed: candidate.isConfirmed,
            isProvisional: candidate.isProvisional,
            isMultiOriginBlend: candidate.isMultiOriginBlend,
            confirmedFields: candidate.confirmedFields,
            fieldProvenance: candidate.fieldProvenance,
            unresolvedFields: candidate.unresolvedFields,
            preMatchedFamilies: resolution.matchedFamilies
        )
    }

    public func matchedCategoryIDs(for descriptors: [String]) -> [String] {
        matchedKeys(parts: descriptors, vocabulary: profile.lexicon.categoryTerms)
    }

    public func suggestedFlavorFamily(for note: String, canonical: String) -> String? {
        let key = normalized(canonical)
        guard !key.isEmpty, canonical.unicodeScalars.allSatisfy(\.isASCII),
              !SellerIntensityWording.contains(note),
              matchedKeys(parts: [note], vocabulary: profile.lexicon.qualityTerms).isEmpty else { return nil }
        let sourceFamilies = matchedKeys(parts: [note], vocabulary: profile.lexicon.categoryTerms)
        let families = matchedKeys(parts: [canonical], vocabulary: profile.lexicon.categoryTerms)
        guard families.count == 1, let family = families.first,
              sourceFamilies.isEmpty || sourceFamilies == families,
              profile.lexicon.categoryTerms[family]?.contains(where: { normalized($0) == key }) == true,
              matchedKeys(parts: [canonical], vocabulary: profile.lexicon.qualityTerms).isEmpty,
              !SellerIntensityWording.contains(canonical) else { return nil }
        return Self.familyName(family)
    }

    private func resolveFlavorClassification(
        _ candidate: BeanExplorerScoreCandidate
    ) -> (descriptors: [String], matchedFamilies: [String], unmatchedDescriptors: [String]) {
        let suppressedNorms = Set(
            candidate.suppressedIntensityNotes.map { normalized($0) }.filter { !$0.isEmpty }
        )
        let classifiedByNorm: [String: [String]] = Dictionary(
            uniqueKeysWithValues: candidate.classifiedFlavorFamilies.compactMap { key, value in
                let norm = normalized(key)
                guard !norm.isEmpty else { return nil }
                return (norm, value)
            }
        )
        var outDescriptors: [String] = []
        var families = Set<String>()
        var unmatched: [String] = []
        for note in candidate.descriptors {
            let catHits = matchedKeys(parts: [note], vocabulary: profile.lexicon.categoryTerms)
            let qualHits = matchedKeys(parts: [note], vocabulary: profile.lexicon.qualityTerms)
            let isIntensity = SellerIntensityWording.contains(note)
            if !catHits.isEmpty || !qualHits.isEmpty || isIntensity {
                families.formUnion(catHits)
                outDescriptors.append(note)
                continue
            }
            if let canonical = candidate.confirmedFlavorAliases[note],
               suggestedFlavorFamily(for: note, canonical: canonical) != nil {
                families.formUnion(matchedKeys(parts: [canonical], vocabulary: profile.lexicon.categoryTerms))
                outDescriptors.append(canonical)
                continue
            }
            let noteNorm = normalized(note)
            if suppressedNorms.contains(noteNorm) {
                outDescriptors.append(note)
                continue
            }
            if let rawClassified = candidate.classifiedFlavorFamilies[note] ?? classifiedByNorm[noteNorm],
               (1...2).contains(rawClassified.count),
               rawClassified.allSatisfy({ profile.lexicon.categoryTerms[$0] != nil }) {
                families.formUnion(rawClassified)
                outDescriptors.append(note)
                continue
            }
            outDescriptors.append(note)
            unmatched.append(note)
        }
        return (outDescriptors, families.sorted(), unmatched)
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
        let minNovelty = ranked.map(\.novelty).min() ?? 0
        let maxNovelty = ranked.map(\.novelty).max() ?? 0
        var frontier: BeanExplorerScore?
        if ranked.count >= 2 && (maxNovelty - minNovelty) > 0.05 {
            frontier = ranked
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
        // Name and roaster identify the listing but do not contribute to the
        // portable profile's base Fit/Novelty calculation. Optional estate and
        // roaster bonuses fail closed when their identifying inputs are absent.
        let scoreFields: Set<String> = ["origin", "process", "flavor_notes"]
        let hasOrigin = !normalized(candidate.origin).isEmpty
        let requiredScoreFields = candidate.isMultiOriginBlend || !hasOrigin
            ? scoreFields.subtracting(["origin"])
            : scoreFields
        guard candidate.isConfirmed || candidate.isProvisional else {
            return "Confirm this candidate after reviewing the extracted fields."
        }
        guard candidate.unresolvedFields.isDisjoint(with: requiredScoreFields) else {
            return "Resolve uncertain score inputs before comparison."
        }
        guard !normalized(candidate.process).isEmpty else { return "Process is required." }

        let resolved = resolveFlavorClassification(candidate)
        guard !resolved.matchedFamilies.isEmpty else {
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

    private func ebRating(
        _ row: BeanExplorerProfile.FeatureStat?,
        mu0: Double,
        priorStrength: Double
    ) -> Double {
        guard let row, let wr = row.weightedRating else {
            return normalizedRating(mu0)
        }
        let smoothed = (Double(row.n) * wr + priorStrength * mu0) / (Double(row.n) + priorStrength)
        return normalizedRating(smoothed)
    }

    private func score(_ candidate: BeanExplorerScoreCandidate) -> BeanExplorerScore {
        let config = profile.scoring
        let resolution = resolveFlavorClassification(candidate)
        let categories = resolution.matchedFamilies
        let qualitySignals = matchedKeys(parts: resolution.descriptors, vocabulary: profile.lexicon.qualityTerms)
        let categoryStats = statMap(profile.statistics.categoryStats)
        let originStats = statMap(profile.statistics.originStats)
        let processStats = statMap(profile.statistics.processStats)
        let varietyStats = statMap(profile.statistics.varietyStats)
        let roastStyleStats = statMap(profile.statistics.roastStyleStats)
        let roasterKey = normalized(RoasterIdentity.displayName(candidate.roaster))

        let mu0 = profile.statistics.globalPriorRating
        let priorStrength = config.empiricalBayes.priorStrength
        let priorFit = normalizedRating(mu0)

        let familyScores = categories.compactMap { category -> Double? in
            guard let row = categoryStats[normalized(category)], row.weightedRating != nil else { return nil }
            return ebRating(row, mu0: mu0, priorStrength: priorStrength)
        }
        let sensoryFit: Double
        if familyScores.isEmpty {
            sensoryFit = priorFit
        } else {
            let sorted = familyScores.sorted(by: >)
            let k = config.sensoryTopK.k
            let topWeight = config.sensoryTopK.topWeight
            if sorted.count <= k {
                sensoryFit = sorted.reduce(0, +) / Double(sorted.count)
            } else {
                let topMean = sorted.prefix(k).reduce(0, +) / Double(k)
                let restSlice = sorted.dropFirst(k)
                let restMean = restSlice.reduce(0, +) / Double(restSlice.count)
                sensoryFit = topWeight * topMean + (1.0 - topWeight) * restMean
            }
        }

        let originRow = originStats[normalized(candidate.origin)]
        let processRow = processStats[normalized(candidate.process)]
        let hasOrigin = !normalized(candidate.origin).isEmpty
        let originFit: Double
        if let originRow, originRow.weightedRating != nil {
            originFit = ebRating(originRow, mu0: mu0, priorStrength: priorStrength)
        } else if candidate.isMissingSingleOrigin {
            originFit = 0.0
        } else {
            originFit = priorFit
        }
        let processFit: Double
        if let processRow, processRow.weightedRating != nil {
            processFit = ebRating(processRow, mu0: mu0, priorStrength: priorStrength)
        } else {
            processFit = priorFit
        }
        let baseFit = sensoryFit * config.fitWeights.sensory + originFit * config.fitWeights.origin + processFit * config.fitWeights.process

        let qualityBonus = min(config.qualityBonus.cap, qualitySignals.reduce(0) { $0 + (config.qualityBonus.signals[$1] ?? 0) })
        let topTierByCategory = Dictionary(
            uniqueKeysWithValues: profile.statistics.topTierFamilies.map { ($0.category, $0.topTierCount) }
        )
        let topTierHits = Set(topTierByCategory.keys).intersection(categories)
        let rawTopTier = topTierHits.reduce(0.0) { partial, cat in
            let count = topTierByCategory[cat] ?? 0
            return partial + (count >= config.topTierBonus.firmMinCount ? config.topTierBonus.firmPerFamily : config.topTierBonus.thinPerFamily)
        }
        let topTierBonus = min(config.topTierBonus.cap, rawTopTier)
        let estateSignature = matchedEstateSignature(candidate)
        let estateSignatureBonus = min(config.estateSignatureBonus.cap, estateSignature?.bonus ?? 0)
        var roasterBonus = 0.0
        if let roasterRow = profile.statistics.roasterStats.first(where: {
            normalized(RoasterIdentity.displayName($0.feature)) == roasterKey
        }), roasterRow.weightedRating != nil {
            let scaled = ebRating(roasterRow, mu0: mu0, priorStrength: priorStrength)
            roasterBonus = max(-config.roasterBonus.cap, min(config.roasterBonus.cap, (scaled - priorFit) * config.roasterBonus.scale))
        }
        let roastStyle = Self.canonicalRoastStyle(
            roaster: candidate.roaster,
            process: candidate.process,
            roastTexts: [candidate.roastLevel]
        )
        var roastStyleBonus = 0.0
        if let roastStyle,
           let styleRow = roastStyleStats[normalized(roastStyle)],
           styleRow.weightedRating != nil {
            let styleScaled = ebRating(styleRow, mu0: mu0, priorStrength: priorStrength)
            roastStyleBonus = max(
                -config.roastStyleBonus.cap,
                min(config.roastStyleBonus.cap, (styleScaled - priorFit) * config.roastStyleBonus.scale)
            )
        }
        let fit = max(0, min(100, baseFit + qualityBonus + topTierBonus + estateSignatureBonus + roasterBonus + roastStyleBonus))

        let familyFamiliarity = categories.map { category -> Double in
            let n = Double(categoryStats[normalized(category)]?.n ?? 0)
            return min(1, n / config.novelty.categoryFullFamiliarityObservations) * 100
        }
        let categoryFamiliarity = familyFamiliarity.isEmpty ? 0 : familyFamiliarity.reduce(0, +) / Double(familyFamiliarity.count)
        let originN = Double(originRow?.n ?? 0)
        let originFamiliarity = candidate.isMultiOriginBlend
            ? 100.0
            : min(1.0, originN / config.novelty.originFullFamiliarityObservations) * 100.0
        let processN = Double(processRow?.n ?? 0)
        let processFamiliarity = min(1.0, processN / config.novelty.processFullFamiliarityObservations) * 100.0
        let varieties = Self.canonicalVarieties(candidate.variety)
        let varietyFamiliarity: Double
        if varieties.isEmpty {
            varietyFamiliarity = 100.0
        } else {
            let scores = varieties.map { variety -> Double in
                let vn = Double(varietyStats[normalized(variety)]?.n ?? 0)
                return min(1.0, vn / config.novelty.varietyFullFamiliarityObservations) * 100.0
            }
            varietyFamiliarity = scores.reduce(0, +) / Double(scores.count)
        }
        var rawNovelty = 100 - (
            categoryFamiliarity * config.novelty.weights.category +
            originFamiliarity * config.novelty.weights.origin +
            processFamiliarity * config.novelty.weights.process +
            varietyFamiliarity * config.novelty.weights.variety
        )
        if !hasOrigin {
            // Missing information contributes zero; do not redistribute weights.
            rawNovelty -= (100 - originFamiliarity) * config.novelty.weights.origin
        }
        let novelty = max(0, min(100, rawNovelty))

        let bridges = categories.compactMap { category -> BeanExplorerFamiliarBridge? in
            guard let count = topTierByCategory[category],
                  let observations = categoryStats[normalized(category)]?.n,
                  Self.bridgeQualifies(
                    topTierCount: count,
                    observations: observations,
                    profile: profile
                  ) else { return nil }
            return .init(
                familyID: category,
                familyName: Self.familyName(category),
                lovedCount: count,
                observations: observations
            )
        }
        let noveltyDimensions = [
            hasOrigin && originRow == nil && !candidate.isMultiOriginBlend
                ? "an origin absent from this profile snapshot" : nil,
            processRow == nil ? "a process absent from this profile snapshot" : nil,
            !varieties.isEmpty && varieties.contains(where: { varietyStats[normalized($0)] == nil })
                ? "a variety absent from this profile snapshot" : nil,
            categoryFamiliarity < 100 ? "flavor families with sparse snapshot coverage" : nil,
        ].compactMap { $0 }
        let rarityHighlights = computeRarityHighlights(candidate)

        return BeanExplorerScore(
            candidateID: candidate.id,
            roaster: candidate.roaster,
            name: candidate.name,
            fit: rounded(fit),
            novelty: rounded(novelty),
            matchedFamilies: categories.map(Self.familyName),
            unmatchedDescriptors: resolution.unmatchedDescriptors,
            estateSignatureLabel: estateSignature?.label,
            estateSignatureBonus: rounded(estateSignatureBonus),
            familiarBridges: bridges,
            noveltyDimensions: noveltyDimensions,
            missingInputs: candidate.isMissingSingleOrigin ? ["origin"] : nil,
            roastStyle: roastStyle,
            rarityHighlights: rarityHighlights
        )
    }

    private func matchedEstateSignature(
        _ candidate: BeanExplorerScoreCandidate
    ) -> BeanExplorerProfile.EstateSignatureRule? {
        let origin = Self.canonicalOrigin(candidate.origin)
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
            let part = normalized(FlavorNoteTranslation.matchingTerm(rawPart))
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
                matchedKeys(parts: [$0], vocabulary: profile.lexicon.qualityTerms).isEmpty &&
                !SellerIntensityWording.contains($0)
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
        if !requiresBoundary && needle.count == 1 {
            return haystack == needle ? [haystack.startIndex..<haystack.endIndex] : []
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

    private static let originAliases: [String: String] = {
        let groups = [
            ["Bolivia", "玻利维亚", "玻利維亞"], ["Brazil", "巴西"],
            ["Burundi", "布隆迪"], ["China", "中国", "中國"],
            ["Colombia", "哥伦比亚", "哥倫比亞", "Columbia"], ["Costa Rica", "哥斯达黎加", "哥斯大黎加"],
            ["Ecuador", "厄瓜多尔", "厄瓜多爾"], ["El Salvador", "萨尔瓦多", "薩爾瓦多"],
            ["Ethiopia", "埃塞俄比亚", "埃塞俄比亞", "衣索比亞", "埃塞", "Éthiopie", "Ethiopie"],
            ["Guatemala", "危地马拉", "瓜地馬拉"], ["Honduras", "洪都拉斯", "宏都拉斯"],
            ["India", "印度"], ["Indonesia", "印度尼西亚", "印度尼西亞", "印尼"],
            ["Kenya", "肯尼亚", "肯尼亞", "肯亞"], ["Mexico", "墨西哥"],
            ["Nicaragua", "尼加拉瓜"], ["Panama", "巴拿马", "巴拿馬"],
            ["Papua New Guinea", "巴布亚新几内亚", "巴布亞紐幾內亞"],
            ["Peru", "秘鲁", "秘魯"], ["Rwanda", "卢旺达", "盧旺達", "盧安達"],
            ["Tanzania", "坦桑尼亚", "坦桑尼亞", "坦尚尼亞"], ["Thailand", "泰国", "泰國"],
            ["Uganda", "乌干达", "烏干達"], ["United States", "美国", "美國", "USA"],
            ["Vietnam", "越南"], ["Yemen", "也门", "葉門"],
        ]
        return Dictionary(
            groups.flatMap { group in group.map { (contractNormalize($0), group[0]) } },
            uniquingKeysWith: { first, _ in first }
        )
    }()

    public static func canonicalOrigin(_ value: String) -> String {
        value.split(separator: "/").map { segment in
            let raw = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            return originAliases[contractNormalize(raw)] ?? raw
        }.filter { !$0.isEmpty }.joined(separator: " / ")
    }

    public static func canonicalProcess(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let key = contractNormalize(trimmed)
        let rules: [([String], String)] = [
            (["carbonic", "maceration", "二氧化碳浸渍", "cm果皮", "cm co-ferment"], "Carbonic Maceration"),
            (["anaerobic washed", "厌氧水洗", "水洗厌氧"], "Anaerobic Washed"),
            (["anaerobic honey", "厌氧蜜处理", "蜜处理厌氧"], "Anaerobic Honey"),
            (["anaerobic", "anoxic", "厌氧"], "Anaerobic Natural"),
            (["semi-washed", "semi washed", "半水洗"], "Semi-washed"),
            (["honey", "蜜处理"], "Honey"),
            (["washed", "水洗", "lavé", "lave"], "Washed"),
            (["natural", "naturelle", "日晒"], "Natural"),
            (["blend", "拼配", "配方豆"], "Blend"),
        ]
        return rules.first(where: { needles, _ in needles.contains(where: key.contains) })?.1 ?? trimmed
    }

    private func canonicalProcess(_ value: String) -> String {
        Self.canonicalProcess(value)
    }

    private static let varietyAliases: [String: String] = {
        let groups: [[String]] = [
            ["Gesha", "geisha", "gesha", "gesha 瑰夏", "瑰夏", "green tip geisha", "gesha 1931", "gesha peaberry", "african gesha", "inca gesha", "gesha inca"],
            ["Heirloom", "原生种", "原生种 heirloom", "heirloom", "ethiopian landrace", "ethiopia landrace", "landrace"],
            ["SL9", "sl9*", "sl9"],
            ["SL28", "sl28", "sl 28"],
            ["SL34", "sl34", "sl 34"],
            ["Ruiru 11", "ru11", "ru", "ruiru 11", "ruiru11"],
            ["Batian", "batian", "巴蒂安"],
            ["Sudan Rume", "sudan rume", "rume sudan", "苏丹汝梅", "苏丹鲁梅"],
            ["Java", "java", "java peaberry"],
            ["Sidra", "sidra"],
            ["Pink Bourbon", "pink bourbon", "粉红波旁"],
            ["Bourbon", "bourbon", "波旁"],
            ["Papayo", "yellow papayo", "papayo"],
            ["Tabi", "tabi"],
            ["Yemenia", "yemania", "yemenia"],
            ["Kurume", "kurume"],
            ["Dega", "dega"],
            ["Pacamara", "pacamara", "帕卡马拉"],
            ["Laurina", "laurina", "尖身波旁"],
            ["Eugenioides", "eugenioides"],
            ["Wush Wush", "wush wush"],
            ["Caturra", "caturra", "卡杜拉"],
            ["Catuai", "catuai", "catuaí", "catuai peaberry", "卡杜艾"],
            ["Typica", "typica", "铁皮卡"],
            ["Maragogype", "maragogype", "maragogipe", "象豆"],
            ["Chiroso", "chiroso"],
            ["74158", "74158"],
            ["74110", "74110"],
            ["74112", "74112"],
        ]
        return Dictionary(
            groups.flatMap { group in group.map { (contractNormalize($0), group[0]) } },
            uniquingKeysWith: { first, _ in first }
        )
    }()

    private static let nonVarietyTokens: Set<String> = Set(
        ["", "unknown", "blend", "拼配", "未知", "n/a", "none", "null"] + originAliases.keys
    )

    public static func canonicalVarieties(_ value: String) -> [String] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let separators = CharacterSet(charactersIn: "/&,、+")
        var result: [String] = []
        var seen: Set<String> = []
        for part in trimmed.components(separatedBy: separators) {
            let withoutParens = part.replacingOccurrences(
                of: #"\([^)]*\)|（[^）]*）"#,
                with: " ",
                options: .regularExpression
            )
            let collapsed = withoutParens.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let key = contractNormalize(collapsed)
            guard !nonVarietyTokens.contains(key) else { continue }
            let canonical = varietyAliases[key] ?? collapsed
            let canonicalKey = contractNormalize(canonical)
            guard !nonVarietyTokens.contains(canonicalKey), seen.insert(canonicalKey).inserted else { continue }
            result.append(canonical)
        }
        return result
    }

    private static let fermentProcessNeedles = [
        "anaerobic", "anoxic", "carbonic", "thermal shock", "co-ferment", "co ferment",
        "koji", "yeast", "infus", "experimental", "厌氧", "二氧化碳", "热冲击", "酵母", "酒桶",
    ]
    private static let roastStyleTextRules: [([String], String)] = [
        (["ultra-light", "ultra light", "ultralight", "nordic", "极浅", "超浅"], "ultra_light"),
        ([
            "light-medium", "light medium", "medium-light", "medium light",
            "omni", "中浅", "浅中", "中烘", "medium-dark", "medium dark",
            "中深", "深烘", "dark", "medium",
        ], "omni_light_medium"),
        (["light roast", "浅烘", "浅度烘焙", "light"], "light_filter"),
    ]
    private static let roastStyleByRoaster: [String: String] = {
        var map: [String: String] = [:]
        for name in ["SEY", "April", "La Cabra", "Tim Wendelboe", "Prodigal Coffee", "Coffee Collective", "Drop Coffee", "Subtext", "Morgan Coffee Roasters"] {
            map[contractNormalize(RoasterIdentity.displayName(name))] = "ultra_light"
        }
        for name in ["DAK", "Manhattan", "Black & White", "Friedhats"] {
            map[contractNormalize(RoasterIdentity.displayName(name))] = "expressive_ferment"
        }
        for name in ["Heart Roasters", "Small Arms Big Heart", "Onyx", "Kurasu", "Leaves", "Glitch", "Ilse", "Shokunin", "Passenger", "Regalia", "Luna"] {
            map[contractNormalize(RoasterIdentity.displayName(name))] = "light_filter"
        }
        return map
    }()

    public static func canonicalRoastStyle(
        roaster: String,
        process: String,
        roastTexts: [String] = []
    ) -> String? {
        let proc = canonicalProcess(process)
        let procKey = contractNormalize(process)
        if ["Anaerobic Natural", "Anaerobic Honey", "Anaerobic Washed", "Carbonic Maceration"].contains(proc) ||
            fermentProcessNeedles.contains(where: procKey.contains) {
            return "expressive_ferment"
        }
        let combined = contractNormalize(roastTexts.joined(separator: " "))
        if !combined.isEmpty {
            for (needles, style) in roastStyleTextRules where needles.contains(where: combined.contains) {
                return style
            }
        }
        let roasterKey = contractNormalize(RoasterIdentity.displayName(roaster))
        if let style = roastStyleByRoaster[roasterKey] {
            return style
        }
        return proc.isEmpty ? nil : "light_filter"
    }

    public static func roastStyleDisplayName(_ style: String) -> String {
        switch style {
        case "ultra_light": return "Ultra-Light (Nordic)"
        case "light_filter": return "Light Filter"
        case "omni_light_medium": return "Light-Medium / Omni"
        case "expressive_ferment": return "Expressive Ferment"
        default: return style
        }
    }

    private func computeRarityHighlights(_ candidate: BeanExplorerScoreCandidate) -> [String] {
        var highlights: [String] = []
        var seen: Set<String> = []
        let varietyText = normalized([candidate.variety, candidate.name].joined(separator: " "))
        let canonicalVars = Set(Self.canonicalVarieties(candidate.variety).map(normalized))
        for rule in profile.scoring.rarityRules.rareCultivars {
            let canonical = normalized(rule.canonical)
            let aliases = rule.aliases.isEmpty ? [rule.canonical] : rule.aliases
            let matches = canonicalVars.contains(canonical) ||
                (!varietyText.isEmpty && aliases.contains(where: { termMatches(haystack: varietyText, term: $0) }))
            if matches, seen.insert(rule.badge).inserted {
                highlights.append(rule.badge)
            }
        }
        let origin = Self.canonicalOrigin(candidate.origin)
        let terroirText = normalized([candidate.farm, candidate.name].joined(separator: " "))
        for rule in profile.scoring.rarityRules.notableTerroirs {
            if !rule.origins.isEmpty && !rule.origins.contains(origin) { continue }
            if !terroirText.isEmpty,
               rule.aliases.contains(where: { termMatches(haystack: terroirText, term: $0) }),
               seen.insert(rule.badge).inserted {
                highlights.append(rule.badge)
            }
        }
        return Array(highlights.prefix(3))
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

    public static func familyDisplayName(_ id: String) -> String {
        familyName(id)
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

    private static func hasUniqueNormalizedFeatures(_ rows: [BeanExplorerProfile.FeatureStat]) -> Bool {
        let normalized = rows.map { contractNormalized($0.feature) }
        return Set(normalized).count == normalized.count
    }

    public static func profileIsValid(_ profile: BeanExplorerProfile) -> Bool {
        let fitTotal = profile.scoring.fitWeights.sensory + profile.scoring.fitWeights.origin + profile.scoring.fitWeights.process
        let noveltyTotal = profile.scoring.novelty.weights.category + profile.scoring.novelty.weights.origin + profile.scoring.novelty.weights.process + profile.scoring.novelty.weights.variety
        let frontierTotal = profile.scoring.frontier.noveltyWeight + profile.scoring.frontier.fitWeight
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
            profile.scoring.empiricalBayes.priorStrength == 5.0 &&
            profile.scoring.sensoryTopK.k == 2 &&
            profile.scoring.sensoryTopK.topWeight == 0.70 &&
            profile.scoring.roastStyleBonus.scale > 0 &&
            profile.scoring.roastStyleBonus.cap > 0 &&
            profile.scoring.novelty.weights.category == 0.40 &&
            profile.scoring.novelty.weights.origin == 0.20 &&
            profile.scoring.novelty.weights.process == 0.20 &&
            profile.scoring.novelty.weights.variety == 0.20 &&
            profile.scoring.novelty.originFullFamiliarityObservations > 0 &&
            profile.scoring.novelty.processFullFamiliarityObservations > 0 &&
            profile.scoring.novelty.varietyFullFamiliarityObservations > 0 &&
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
            hasUniqueNormalizedFeatures(profile.statistics.categoryStats) &&
            hasUniqueNormalizedFeatures(profile.statistics.originStats) &&
            hasUniqueNormalizedFeatures(profile.statistics.processStats) &&
            hasUniqueNormalizedFeatures(profile.statistics.varietyStats) &&
            hasUniqueNormalizedFeatures(profile.statistics.roastStyleStats) &&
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
