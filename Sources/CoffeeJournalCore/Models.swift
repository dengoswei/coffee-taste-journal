import Foundation

public enum Verdict: String, CaseIterable, Codable, Identifiable, Sendable {
    case loved = "Loved"
    case liked = "Liked"
    case ok = "Ok"
    case disliked = "Disliked"

    public var id: String { rawValue }
}

public enum BagStatus: String, Codable, Sendable {
    case active
    case finished
}

public enum BrewMethod: String, CaseIterable, Codable, Identifiable, Sendable {
    case oreaV4 = "OREA V4"
    case e1Prima = "E1 Prima"
    case aeropress = "AeroPress"

    public var id: String { rawValue }
}

public struct Coffee: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var addedAt: Date?
    public var roaster: String
    public var name: String
    public var origin: String
    public var farm: String
    public var variety: String
    public var process: String
    public var flavorNotes: [String]
    public var verdict: Verdict?
    public var notes: String
    public var sellerSensoryArchive: SellerSensoryArchive?
    public var flavorArtwork: FlavorArtwork?
    public var artworkJob: ArtworkJobState?

    public init(
        id: UUID = UUID(),
        addedAt: Date? = Date(),
        roaster: String,
        name: String,
        origin: String,
        farm: String = "",
        variety: String,
        process: String,
        flavorNotes: [String],
        verdict: Verdict? = nil,
        notes: String = "",
        sellerSensoryArchive: SellerSensoryArchive? = nil,
        flavorArtwork: FlavorArtwork? = nil,
        artworkJob: ArtworkJobState? = nil
    ) {
        self.id = id
        self.addedAt = addedAt
        self.roaster = roaster
        self.name = name
        self.origin = origin
        self.farm = farm
        self.variety = variety
        self.process = process
        self.flavorNotes = flavorNotes
        self.verdict = verdict
        self.notes = notes
        self.sellerSensoryArchive = sellerSensoryArchive
        self.flavorArtwork = flavorArtwork
        self.artworkJob = artworkJob
    }

    enum CodingKeys: String, CodingKey {
        case id
        case addedAt
        case roaster
        case name
        case origin
        case farm
        case variety
        case process
        case flavorNotes
        case verdict
        case notes
        case sellerSensoryArchive
        case flavorArtwork
        case artworkJob
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        addedAt = try container.decodeIfPresent(Date.self, forKey: .addedAt)
        roaster = try container.decode(String.self, forKey: .roaster)
        name = try container.decode(String.self, forKey: .name)
        origin = try container.decode(String.self, forKey: .origin)
        farm = try container.decodeIfPresent(String.self, forKey: .farm) ?? ""
        variety = try container.decode(String.self, forKey: .variety)
        process = try container.decode(String.self, forKey: .process)
        flavorNotes = try container.decode([String].self, forKey: .flavorNotes)
        verdict = try container.decodeIfPresent(Verdict.self, forKey: .verdict)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        sellerSensoryArchive = try container.decodeIfPresent(SellerSensoryArchive.self, forKey: .sellerSensoryArchive)
        flavorArtwork = try container.decodeIfPresent(FlavorArtwork.self, forKey: .flavorArtwork)
        artworkJob = try container.decodeIfPresent(ArtworkJobState.self, forKey: .artworkJob)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(addedAt, forKey: .addedAt)
        try container.encode(roaster, forKey: .roaster)
        try container.encode(name, forKey: .name)
        try container.encode(origin, forKey: .origin)
        try container.encode(farm, forKey: .farm)
        try container.encode(variety, forKey: .variety)
        try container.encode(process, forKey: .process)
        try container.encode(flavorNotes, forKey: .flavorNotes)
        try container.encodeIfPresent(verdict, forKey: .verdict)
        try container.encode(notes, forKey: .notes)
        try container.encodeIfPresent(sellerSensoryArchive, forKey: .sellerSensoryArchive)
        try container.encodeIfPresent(flavorArtwork, forKey: .flavorArtwork)
        try container.encodeIfPresent(artworkJob, forKey: .artworkJob)
    }
}

public enum SensoryEvidenceSource: String, Codable, Equatable, Sendable {
    case sellerClaim
    case cupObservation
}

public enum SensoryDimension: String, Codable, Equatable, Sendable {
    case roastLevel
    case body
    case finish
    case acidity
    case bitterness
}

public struct SensoryEvidence: Codable, Equatable, Sendable {
    public var rawValue: String
    public var normalizedValue: String?
    public var source: SensoryEvidenceSource
    public var confidence: Double?

    public init(
        rawValue: String,
        normalizedValue: String? = nil,
        source: SensoryEvidenceSource,
        confidence: Double? = nil
    ) {
        self.rawValue = rawValue
        self.normalizedValue = normalizedValue
        self.source = source
        self.confidence = confidence
    }

    public static func bestEffort(
        rawValue: String,
        dimension: SensoryDimension,
        source: SensoryEvidenceSource,
        confidence: Double? = nil
    ) -> SensoryEvidence? {
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return SensoryEvidence(
            rawValue: raw,
            normalizedValue: SensoryValueNormalizer.normalized(raw, for: dimension),
            source: source,
            confidence: confidence.map { max(0, min(1, $0)) }
        )
    }
}

public struct SellerSensoryArchive: Codable, Equatable, Sendable {
    public var roastLevel: [SensoryEvidence]
    public var body: [SensoryEvidence]
    public var finish: [SensoryEvidence]
    public var acidity: [SensoryEvidence]
    public var bitterness: [SensoryEvidence]
    public var additionalRawText: [String]

    public init(
        roastLevel: [SensoryEvidence] = [],
        body: [SensoryEvidence] = [],
        finish: [SensoryEvidence] = [],
        acidity: [SensoryEvidence] = [],
        bitterness: [SensoryEvidence] = [],
        additionalRawText: [String] = []
    ) {
        self.roastLevel = roastLevel
        self.body = body
        self.finish = finish
        self.acidity = acidity
        self.bitterness = bitterness
        self.additionalRawText = additionalRawText
    }

    public var isEmpty: Bool {
        roastLevel.isEmpty && body.isEmpty && finish.isEmpty && acidity.isEmpty &&
            bitterness.isEmpty && additionalRawText.isEmpty
    }

    public static func bestEffort(
        roastLevel: String? = nil,
        body: [String] = [],
        finish: [String] = [],
        acidity: [String] = [],
        bitterness: [String] = [],
        additionalRawText: [String] = [],
        confidence: [String: Double] = [:]
    ) -> SellerSensoryArchive? {
        func evidence(_ values: [String], dimension: SensoryDimension) -> [SensoryEvidence] {
            values.compactMap {
                SensoryEvidence.bestEffort(
                    rawValue: $0,
                    dimension: dimension,
                    source: .sellerClaim,
                    confidence: confidence[dimension.rawValue]
                )
            }
        }

        let archive = SellerSensoryArchive(
            roastLevel: roastLevel.flatMap {
                SensoryEvidence.bestEffort(
                    rawValue: $0,
                    dimension: .roastLevel,
                    source: .sellerClaim,
                    confidence: confidence[SensoryDimension.roastLevel.rawValue]
                )
            }.map { [$0] } ?? [],
            body: evidence(body, dimension: .body),
            finish: evidence(finish, dimension: .finish),
            acidity: evidence(acidity, dimension: .acidity),
            bitterness: evidence(bitterness, dimension: .bitterness),
            additionalRawText: additionalRawText
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        return archive.isEmpty ? nil : archive
    }

    public func merging(_ other: SellerSensoryArchive) -> SellerSensoryArchive {
        func merged(_ left: [SensoryEvidence], _ right: [SensoryEvidence]) -> [SensoryEvidence] {
            var seen = Set<String>()
            return (left + right).filter { item in
                seen.insert("\(item.source.rawValue)|\(item.rawValue)|\(item.normalizedValue ?? "")").inserted
            }
        }
        var rawSeen = Set<String>()
        return SellerSensoryArchive(
            roastLevel: merged(roastLevel, other.roastLevel),
            body: merged(body, other.body),
            finish: merged(finish, other.finish),
            acidity: merged(acidity, other.acidity),
            bitterness: merged(bitterness, other.bitterness),
            additionalRawText: (additionalRawText + other.additionalRawText).filter { rawSeen.insert($0).inserted }
        )
    }
}

public struct CupSensoryObservation: Codable, Equatable, Sendable {
    public var body: String?
    public var finish: String?
    public var acidity: String?
    public var bitterness: String?

    public init(body: String? = nil, finish: String? = nil, acidity: String? = nil, bitterness: String? = nil) {
        self.body = body
        self.finish = finish
        self.acidity = acidity
        self.bitterness = bitterness
    }

    public var isEmpty: Bool {
        body == nil && finish == nil && acidity == nil && bitterness == nil
    }
}

private enum SensoryValueNormalizer {
    static func normalized(_ rawValue: String, for dimension: SensoryDimension) -> String? {
        let value = rawValue.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )

        switch dimension {
        case .roastLevel:
            if contains(value, any: ["medium-dark", "medium dark", "中深烘"]) { return "medium-dark" }
            if contains(value, any: ["medium-light", "medium light", "中浅烘", "中淺烘"]) { return "medium-light" }
            if contains(value, any: ["light", "浅烘", "淺烘", "浅度", "淺度"]) { return "light" }
            if contains(value, any: ["dark", "深烘", "深度"]) { return "dark" }
            if contains(value, any: ["medium", "中烘", "中度"]) { return "medium" }
        case .body:
            if contains(value, any: ["tea-like", "tea like", "茶感", "茶般"]) { return "tea-like" }
            if contains(value, any: ["silky", "丝滑", "絲滑"]) { return "silky" }
            if contains(value, any: ["creamy", "cream", "奶油"]) { return "creamy" }
            if contains(value, any: ["heavy", "full-bodied", "full bodied", "厚重", "醇厚"]) { return "heavy" }
        case .finish:
            if contains(value, any: ["lingering", "long finish", "悠长", "悠長", "持久"]) { return "lingering" }
            if contains(value, any: ["clean", "干净", "乾淨", "清爽"]) { return "clean" }
            if contains(value, any: ["sweet", "回甘", "甜感"]) { return "sweet" }
            if contains(value, any: ["short", "短促", "短暂", "短暫"]) { return "short" }
        case .acidity, .bitterness:
            if contains(value, any: ["high", "强", "強", "高"]) { return "high" }
            if contains(value, any: ["medium", "moderate", "中等", "适中", "適中"]) { return "medium" }
            if contains(value, any: ["low", "soft", "gentle", "低", "柔和"]) { return "low" }
        }
        return nil
    }

    private static func contains(_ value: String, any terms: [String]) -> Bool {
        terms.contains { term in
            let isASCII = term.unicodeScalars.allSatisfy(\.isASCII)
            guard isASCII else { return value.contains(term) }
            let escaped = NSRegularExpression.escapedPattern(for: term)
            return value.range(
                of: "(^|[^a-z0-9])\(escaped)([^a-z0-9]|$)",
                options: .regularExpression
            ) != nil
        }
    }
}

public enum ArtworkJobStatus: String, Codable, Sendable {
    case queued
    case generating
    case failed
    case succeeded
}

public struct ArtworkJobState: Codable, Equatable, Sendable {
    public var status: ArtworkJobStatus
    public var requestID: UUID?
    public var forceGeneration: Bool
    public var attemptCount: Int
    public var deferredFailureCount: Int
    public var lastAttemptAt: Date?
    public var nextRetryAt: Date?
    public var lastError: String?

    public init(
        status: ArtworkJobStatus,
        requestID: UUID? = nil,
        forceGeneration: Bool = false,
        attemptCount: Int = 0,
        deferredFailureCount: Int = 0,
        lastAttemptAt: Date? = nil,
        nextRetryAt: Date? = nil,
        lastError: String? = nil
    ) {
        self.status = status
        self.requestID = requestID
        self.forceGeneration = forceGeneration
        self.attemptCount = attemptCount
        self.deferredFailureCount = deferredFailureCount
        self.lastAttemptAt = lastAttemptAt
        self.nextRetryAt = nextRetryAt
        self.lastError = lastError
    }

    enum CodingKeys: String, CodingKey {
        case status
        case requestID
        case forceGeneration
        case attemptCount
        case deferredFailureCount
        case lastAttemptAt
        case nextRetryAt
        case lastError
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(ArtworkJobStatus.self, forKey: .status)
        requestID = try container.decodeIfPresent(UUID.self, forKey: .requestID)
        forceGeneration = try container.decodeIfPresent(Bool.self, forKey: .forceGeneration) ?? false
        attemptCount = try container.decodeIfPresent(Int.self, forKey: .attemptCount) ?? 0
        deferredFailureCount = try container.decodeIfPresent(Int.self, forKey: .deferredFailureCount) ?? 0
        lastAttemptAt = try container.decodeIfPresent(Date.self, forKey: .lastAttemptAt)
        nextRetryAt = try container.decodeIfPresent(Date.self, forKey: .nextRetryAt)
        lastError = try container.decodeIfPresent(String.self, forKey: .lastError)
    }
}

public struct FlavorArtwork: Codable, Equatable, Sendable {
    public var model: String
    public var generationVersion: Int?
    public var promptHash: String
    public var sourcePrompt: String
    public var createdAt: Date
    public var heroFilename: String
    public var cardFilename: String
    public var thumbnailFilename: String

    public init(
        model: String,
        generationVersion: Int? = 3,
        promptHash: String,
        sourcePrompt: String,
        createdAt: Date = Date(),
        heroFilename: String,
        cardFilename: String,
        thumbnailFilename: String
    ) {
        self.model = model
        self.generationVersion = generationVersion
        self.promptHash = promptHash
        self.sourcePrompt = sourcePrompt
        self.createdAt = createdAt
        self.heroFilename = heroFilename
        self.cardFilename = cardFilename
        self.thumbnailFilename = thumbnailFilename
    }
}

public struct CoffeeBag: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var coffeeID: UUID
    public var roastDate: Date?
    public var totalGrams: Double
    public var remainingGrams: Double
    public var status: BagStatus
    public var finishedAt: Date?
    public var restDays: Int?
    public var brewAdvice: String
    public var photoAssetIdentifier: String?

    public init(
        id: UUID = UUID(),
        coffeeID: UUID,
        roastDate: Date? = nil,
        totalGrams: Double,
        remainingGrams: Double,
        status: BagStatus = .active,
        finishedAt: Date? = nil,
        restDays: Int? = nil,
        brewAdvice: String = "",
        photoAssetIdentifier: String? = nil
    ) {
        self.id = id
        self.coffeeID = coffeeID
        self.roastDate = roastDate
        self.totalGrams = totalGrams
        self.remainingGrams = remainingGrams
        self.status = status
        self.finishedAt = finishedAt
        self.restDays = restDays
        self.brewAdvice = brewAdvice
        self.photoAssetIdentifier = photoAssetIdentifier
    }

    public var consumedGrams: Double {
        max(0, totalGrams - remainingGrams)
    }

    public var remainingRatio: Double {
        guard totalGrams > 0 else { return 0 }
        return max(0, min(1, remainingGrams / totalGrams))
    }

    public var isFinished: Bool {
        status == .finished || remainingGrams <= 0
    }
}

public struct ArtworkInputSignature: Equatable, Sendable {
    public var roaster: String
    public var origin: String
    public var variety: String
    public var process: String
    public var flavorNotes: [String]

    public init(
        roaster: String,
        origin: String,
        variety: String,
        process: String,
        flavorNotes: [String]
    ) {
        self.roaster = roaster
        self.origin = origin
        self.variety = variety
        self.process = process
        self.flavorNotes = flavorNotes
    }
}

public extension Coffee {
    var artworkInputSignature: ArtworkInputSignature? {
        let normalizedRoaster = roaster.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNotes = flavorNotes
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(5)

        guard !normalizedRoaster.isEmpty, !normalizedNotes.isEmpty else { return nil }
        return ArtworkInputSignature(
            roaster: normalizedRoaster,
            origin: origin.trimmingCharacters(in: .whitespacesAndNewlines),
            variety: variety.trimmingCharacters(in: .whitespacesAndNewlines),
            process: process.trimmingCharacters(in: .whitespacesAndNewlines),
            flavorNotes: Array(normalizedNotes)
        )
    }
}

public enum ArtworkPublicationCoordinator {
    public static func publishIfCurrent<Artifact>(
        isCurrent: () -> Bool,
        makeArtifacts: () throws -> Artifact,
        commit: (Artifact) -> Bool,
        cleanup: (Artifact) -> Void
    ) rethrows -> Artifact? {
        guard isCurrent() else { return nil }
        let artifact = try makeArtifacts()
        guard isCurrent(), commit(artifact) else {
            cleanup(artifact)
            return nil
        }
        return artifact
    }
}

public struct BrewDetails: Codable, Equatable, Sendable {
    public var method: BrewMethod
    public var doseGrams: Double?
    public var doseWaterRatio: String
    public var waterTemperatureCelsius: Double?
    public var grindSetting: String

    public init(
        method: BrewMethod = .oreaV4,
        doseGrams: Double? = nil,
        doseWaterRatio: String = "",
        waterTemperatureCelsius: Double? = nil,
        grindSetting: String = ""
    ) {
        self.method = method
        self.doseGrams = doseGrams
        self.doseWaterRatio = doseWaterRatio
        self.waterTemperatureCelsius = waterTemperatureCelsius
        self.grindSetting = grindSetting
    }
}

public struct BrewLog: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var coffeeID: UUID
    public var bagID: UUID?
    public var date: Date
    public var verdict: Verdict
    public var tastingNote: String
    public var gramsUsed: Double?
    public var details: BrewDetails?
    public var sensoryObservation: CupSensoryObservation?

    public init(
        id: UUID = UUID(),
        coffeeID: UUID,
        bagID: UUID? = nil,
        date: Date = Date(),
        verdict: Verdict,
        tastingNote: String,
        gramsUsed: Double? = nil,
        details: BrewDetails? = nil,
        sensoryObservation: CupSensoryObservation? = nil
    ) {
        self.id = id
        self.coffeeID = coffeeID
        self.bagID = bagID
        self.date = date
        self.verdict = verdict
        self.tastingNote = tastingNote
        self.gramsUsed = gramsUsed
        self.details = details
        self.sensoryObservation = sensoryObservation?.isEmpty == false ? sensoryObservation : nil
    }
}

public struct BagScanDraft: Equatable, Sendable {
    public var coffee: Coffee
    public var roastDate: Date?
    public var totalGrams: Double?
    public var restDays: Int?
    public var brewAdvice: String
    public var photoAssetIdentifier: String?

    public init(
        coffee: Coffee,
        roastDate: Date? = nil,
        totalGrams: Double? = nil,
        restDays: Int? = nil,
        brewAdvice: String = "",
        photoAssetIdentifier: String? = nil
    ) {
        self.coffee = coffee
        self.roastDate = roastDate
        self.totalGrams = totalGrams
        self.restDays = restDays
        self.brewAdvice = brewAdvice
        self.photoAssetIdentifier = photoAssetIdentifier
    }
}
