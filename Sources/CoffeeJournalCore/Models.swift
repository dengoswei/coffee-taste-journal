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

public enum BrewRecordCompleteness: String, Codable, Sendable {
    case legacyIncomplete
    case manual
    case mavo
}

public enum BrewFieldSource: String, Codable, Sendable {
    case userEntered
    case device
    case derived
}

public struct BrewWeightSample: Codable, Equatable, Sendable {
    public var elapsedMilliseconds: Int
    public var weightGrams: Double

    public init(elapsedMilliseconds: Int, weightGrams: Double) {
        self.elapsedMilliseconds = elapsedMilliseconds
        self.weightGrams = weightGrams
    }
}

public struct BrewCapture: Codable, Equatable, Sendable {
    public var provider: String
    public var deviceIdentifier: String
    public var deviceSerial: String?
    public var firmwareVersion: String?
    public var completedAt: Date
    public var durationMilliseconds: Int
    public var samples: [BrewWeightSample]
    public var provenanceByField: [String: BrewFieldSource]

    public init(
        provider: String = "mavoLumicurve",
        deviceIdentifier: String,
        deviceSerial: String? = nil,
        firmwareVersion: String? = nil,
        completedAt: Date,
        durationMilliseconds: Int,
        samples: [BrewWeightSample],
        provenanceByField: [String: BrewFieldSource]
    ) {
        self.provider = provider
        self.deviceIdentifier = deviceIdentifier
        self.deviceSerial = deviceSerial
        self.firmwareVersion = firmwareVersion
        self.completedAt = completedAt
        self.durationMilliseconds = durationMilliseconds
        self.samples = samples
        self.provenanceByField = provenanceByField
    }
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

/// Whole-note translations onto an existing English lexicon term.
/// The stored extraction keeps the seller's spelling. Scoring and Discover display
/// use the canonical term. A longer phrase is not rewritten.
public enum FlavorNoteTranslation {
    private static let canonicalByNote: [String: String] = [
        "flor de azahar": "orange blossom",
        "fresa": "strawberry",
        "fresas": "strawberry",
        "fresa confitada": "strawberry",
        "菠萝": "pineapple", "菠蘿": "pineapple", "凤梨": "pineapple", "鳳梨": "pineapple",
        "橙肉": "orange", "橙子": "orange", "甜橙": "orange", "血橙": "blood orange",
        "橙花": "orange blossom", "柚子": "pomelo", "西柚": "grapefruit", "葡萄柚": "grapefruit",
        "柠檬": "lemon", "檸檬": "lemon", "柠檬草": "lemongrass", "檸檬草": "lemongrass",
        "白桃": "white peach", "黄桃": "yellow peach", "油桃": "nectarine", "杏": "apricot", "枇杷": "loquat",
        "梨": "pear", "蔓越莓": "cranberry", "草莓": "strawberry", "黑莓": "blackberry",
        "蓝莓": "blueberry", "藍莓": "blueberry", "树莓": "raspberry", "樹莓": "raspberry",
        "云莓": "cloudberry",
        "百香果": "passionfruit", "芒果": "mango", "番石榴": "guava", "荔枝": "lychee",
        "茉莉": "jasmine", "玫瑰": "rose", "桂花": "osmanthus",
        "红茶": "black tea", "紅茶": "black tea", "白茶": "white tea",
        "乌龙茶": "oolong", "烏龍茶": "oolong", "煎茶": "sencha",
        "太妃糖": "toffee",
    ]

    public static func canonical(_ note: String) -> String {
        let key = BeanExplorerScorer.contractNormalize(note)
        return canonicalByNote[key] ?? note
    }

    /// Existing matcher translations are versioned separately from display
    /// translations, which can change spelling without changing a family.
    static func matchingTerm(_ note: String) -> String {
        let key = BeanExplorerScorer.contractNormalize(note)
        return ["flor de azahar", "fresa", "fresas", "fresa confitada"].contains(key) ? canonical(note) : note
    }
}

/// One company printed under several names, from an explicit curated table.
/// Exact spellings only. Prefer the published English name when available.
public enum RoasterIdentity {
    private static let aliasGroups: [[String]] = [
        ["Terraform Coffee Roasters", "Terraform", "启程拓殖", "啟程拓殖"],
        ["Savage Coffees", "Savage Coffee", "Savage"],
        ["Budha's Coffee Roastery", "Budha’s Coffee Roastery", "Budhas Kafferosteri", "Budha's", "Budha’s", "Budhas", "Budha"],
        ["Small Arms Big Heart", "有容乃大", "有容乃大 Small Arms Big Heart", "Small Arms Big Heart 有容乃大"],
        ["Prodigal Coffee", "Prodigal", "PRODIGAL COFFEE"],
    ]

    /// The shared key of a curated alias, or nil for every other roaster.
    public static func canonicalKey(_ roaster: String) -> String? {
        aliasGroup(of: roaster).map { BeanExplorerScorer.contractNormalize($0[0]) }
    }

    public static func displayName(_ roaster: String) -> String {
        aliasGroup(of: roaster)?.first ?? roaster.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Every curated spelling of this roaster's company, so a search for one finds the others.
    public static func spellings(of roaster: String) -> [String] {
        aliasGroup(of: roaster) ?? []
    }

    private static func aliasGroup(of roaster: String) -> [String]? {
        let key = BeanExplorerScorer.contractNormalize(roaster)
        return aliasGroups.first { group in
            group.contains { BeanExplorerScorer.contractNormalize($0) == key }
        }
    }
}

/// Seller intensity claims that extraction may return as flavor notes. They name no flavor
/// family, so they are archived seller sensory, never scored or reported as vocabulary gaps.
/// Exact whole descriptors only; mirrors `SELLER_INTENSITY_WORDING` in the Python scorer.
public enum SellerIntensityWording {
    private static let acidity = ["中低酸度", "中等酸度", "中低酸度咖啡"]
    private static let sweetness = ["非常甜"]

    public static func contains(_ descriptor: String) -> Bool {
        let key = BeanExplorerScorer.contractNormalize(descriptor)
        return (acidity + sweetness).contains { BeanExplorerScorer.contractNormalize($0) == key }
    }

    /// The archive plus any intensity wording found in these notes, keeping the original words.
    public static func archive(
        _ existing: SellerSensoryArchive?,
        addingWordingFrom notes: [String]
    ) -> SellerSensoryArchive? {
        func matching(_ terms: [String]) -> [String] {
            notes.filter { note in
                terms.contains { BeanExplorerScorer.contractNormalize($0) == BeanExplorerScorer.contractNormalize(note) }
            }
        }
        guard let found = SellerSensoryArchive.bestEffort(
            acidity: matching(acidity),
            additionalRawText: matching(sweetness)
        ) else { return existing }
        return existing?.merging(found) ?? found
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
            if contains(value, any: ["中低"]) { return "medium-low" }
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
    public var waterGrams: Double?
    public var waterToCoffeeRatio: Double?
    public var durationMilliseconds: Int?
    public var legacyDoseWaterRatio: String?
    public var waterTemperatureCelsius: Double?
    public var grindSetting: String
    public var capture: BrewCapture?

    public var doseWaterRatio: String {
        get {
            if let ratio = waterToCoffeeRatio {
                return Self.ratioText(ratio)
            }
            return legacyDoseWaterRatio ?? ""
        }
        set {
            waterToCoffeeRatio = Self.parseRatio(newValue)
            legacyDoseWaterRatio = waterToCoffeeRatio == nil && !newValue.isEmpty ? newValue : nil
        }
    }

    public init(
        method: BrewMethod = .oreaV4,
        doseGrams: Double? = nil,
        doseWaterRatio: String = "",
        waterGrams: Double? = nil,
        waterToCoffeeRatio: Double? = nil,
        durationMilliseconds: Int? = nil,
        waterTemperatureCelsius: Double? = nil,
        grindSetting: String = "",
        capture: BrewCapture? = nil
    ) {
        self.method = method
        self.doseGrams = doseGrams
        let normalizedRatio = waterToCoffeeRatio ?? Self.parseRatio(doseWaterRatio)
        self.waterToCoffeeRatio = normalizedRatio
        if let waterGrams {
            self.waterGrams = waterGrams
        } else if let doseGrams, let normalizedRatio {
            self.waterGrams = doseGrams * normalizedRatio
        } else {
            self.waterGrams = nil
        }
        self.durationMilliseconds = durationMilliseconds
        self.legacyDoseWaterRatio = normalizedRatio == nil && !doseWaterRatio.isEmpty ? doseWaterRatio : nil
        self.waterTemperatureCelsius = waterTemperatureCelsius
        self.grindSetting = grindSetting
        self.capture = capture
    }

    enum CodingKeys: String, CodingKey {
        case method
        case doseGrams
        case doseWaterRatio
        case waterGrams
        case waterToCoffeeRatio
        case durationMilliseconds
        case legacyDoseWaterRatio
        case waterTemperatureCelsius
        case grindSetting
        case capture
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        method = try container.decodeIfPresent(BrewMethod.self, forKey: .method) ?? .oreaV4
        doseGrams = try container.decodeIfPresent(Double.self, forKey: .doseGrams)
        waterGrams = try container.decodeIfPresent(Double.self, forKey: .waterGrams)
        durationMilliseconds = try container.decodeIfPresent(Int.self, forKey: .durationMilliseconds)
        waterTemperatureCelsius = try container.decodeIfPresent(Double.self, forKey: .waterTemperatureCelsius)
        grindSetting = try container.decodeIfPresent(String.self, forKey: .grindSetting) ?? ""
        capture = try container.decodeIfPresent(BrewCapture.self, forKey: .capture)

        let legacy = try container.decodeIfPresent(String.self, forKey: .doseWaterRatio)
            ?? container.decodeIfPresent(String.self, forKey: .legacyDoseWaterRatio)
        waterToCoffeeRatio = try container.decodeIfPresent(Double.self, forKey: .waterToCoffeeRatio)
            ?? legacy.flatMap(Self.parseRatio)
        legacyDoseWaterRatio = waterToCoffeeRatio == nil ? legacy : nil
        if waterGrams == nil, let doseGrams, let waterToCoffeeRatio {
            waterGrams = doseGrams * waterToCoffeeRatio
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(method, forKey: .method)
        try container.encodeIfPresent(doseGrams, forKey: .doseGrams)
        try container.encodeIfPresent(waterGrams, forKey: .waterGrams)
        try container.encodeIfPresent(waterToCoffeeRatio, forKey: .waterToCoffeeRatio)
        try container.encodeIfPresent(durationMilliseconds, forKey: .durationMilliseconds)
        try container.encodeIfPresent(legacyDoseWaterRatio, forKey: .legacyDoseWaterRatio)
        try container.encodeIfPresent(waterTemperatureCelsius, forKey: .waterTemperatureCelsius)
        try container.encode(grindSetting, forKey: .grindSetting)
        try container.encodeIfPresent(capture, forKey: .capture)
    }

    private static func parseRatio(_ text: String) -> Double? {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let left = Double(parts[0]), left > 0,
              let right = Double(parts[1]), right > 0 else { return nil }
        return right / left
    }

    private static func ratioText(_ ratio: Double) -> String {
        ratio.rounded() == ratio ? "1:\(Int(ratio))" : "1:\(String(format: "%.1f", ratio))"
    }
}

public struct BrewLog: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var coffeeID: UUID
    public var bagID: UUID?
    public var brewedAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var recordCompleteness: BrewRecordCompleteness
    public var verdict: Verdict?
    public var tastingNote: String
    public var gramsUsed: Double?
    public var details: BrewDetails?
    public var sensoryObservation: CupSensoryObservation?

    public init(
        id: UUID = UUID(),
        coffeeID: UUID,
        bagID: UUID? = nil,
        date: Date = Date(),
        verdict: Verdict? = nil,
        tastingNote: String,
        gramsUsed: Double? = nil,
        details: BrewDetails? = nil,
        sensoryObservation: CupSensoryObservation? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        recordCompleteness: BrewRecordCompleteness? = nil
    ) {
        self.id = id
        self.coffeeID = coffeeID
        self.bagID = bagID
        self.brewedAt = date
        self.createdAt = createdAt ?? date
        self.updatedAt = updatedAt ?? createdAt ?? date
        self.recordCompleteness = recordCompleteness ?? (details?.capture == nil ? .manual : .mavo)
        self.verdict = verdict
        self.tastingNote = tastingNote
        self.gramsUsed = gramsUsed
        self.details = details
        self.sensoryObservation = sensoryObservation?.isEmpty == false ? sensoryObservation : nil
    }

    public var date: Date {
        get { brewedAt }
        set { brewedAt = newValue }
    }

    enum CodingKeys: String, CodingKey {
        case id, coffeeID, bagID, date, brewedAt, createdAt, updatedAt, recordCompleteness
        case verdict, tastingNote, gramsUsed, details, sensoryObservation
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        coffeeID = try container.decode(UUID.self, forKey: .coffeeID)
        bagID = try container.decodeIfPresent(UUID.self, forKey: .bagID)
        brewedAt = try container.decodeIfPresent(Date.self, forKey: .brewedAt)
            ?? container.decode(Date.self, forKey: .date)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? brewedAt
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        verdict = try container.decodeIfPresent(Verdict.self, forKey: .verdict)
        tastingNote = try container.decodeIfPresent(String.self, forKey: .tastingNote) ?? ""
        gramsUsed = try container.decodeIfPresent(Double.self, forKey: .gramsUsed)
        details = try container.decodeIfPresent(BrewDetails.self, forKey: .details)
        sensoryObservation = try container.decodeIfPresent(CupSensoryObservation.self, forKey: .sensoryObservation)
        recordCompleteness = try container.decodeIfPresent(BrewRecordCompleteness.self, forKey: .recordCompleteness)
            ?? Self.inferredCompleteness(details)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(coffeeID, forKey: .coffeeID)
        try container.encodeIfPresent(bagID, forKey: .bagID)
        try container.encode(brewedAt, forKey: .brewedAt)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(recordCompleteness, forKey: .recordCompleteness)
        try container.encodeIfPresent(verdict, forKey: .verdict)
        try container.encode(tastingNote, forKey: .tastingNote)
        try container.encodeIfPresent(gramsUsed, forKey: .gramsUsed)
        try container.encodeIfPresent(details, forKey: .details)
        try container.encodeIfPresent(sensoryObservation, forKey: .sensoryObservation)
    }

    private static func inferredCompleteness(_ details: BrewDetails?) -> BrewRecordCompleteness {
        guard let details,
              details.waterTemperatureCelsius != nil,
              let dose = details.doseGrams, dose > 0,
              let water = details.waterGrams, water > 0 else { return .legacyIncomplete }
        return details.capture == nil ? .manual : .mavo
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

public struct PairwiseComparison: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var winnerCoffeeID: UUID
    public var loserCoffeeID: UUID
    public var tier: Verdict
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        winnerCoffeeID: UUID,
        loserCoffeeID: UUID,
        tier: Verdict,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.winnerCoffeeID = winnerCoffeeID
        self.loserCoffeeID = loserCoffeeID
        self.tier = tier
        self.createdAt = createdAt
    }
}
