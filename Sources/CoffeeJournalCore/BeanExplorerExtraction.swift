import Foundation

public struct BeanExplorerBoundingBox: Equatable, Sendable, Codable {
    public let top: Double
    public let left: Double
    public let bottom: Double
    public let right: Double

    public init(top: Double, left: Double, bottom: Double, right: Double) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }
}

public struct BeanExplorerExtractionResult: Equatable, Sendable {
    public let candidates: [BeanExplorerCandidateDraft]
    /// User-relevant rejected packages. Model-declared background regions stay in rejectDetails.
    public let rejectedCount: Int
    public let rejectDetails: [BeanExplorerExtractionRejectDetail]

    public init(
        candidates: [BeanExplorerCandidateDraft],
        rejectedCount: Int,
        rejectDetails: [BeanExplorerExtractionRejectDetail] = []
    ) {
        self.candidates = candidates
        self.rejectedCount = rejectedCount
        self.rejectDetails = rejectDetails
    }
}

public enum BeanExplorerExtractionError: Error, Equatable, Sendable {
    case invalidEnvelope
    case unsupportedSchema
    case invalidPackage(reason: String)
}

public struct BeanExplorerExtractionRejectDetail: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case modelRejectedRegion
        case invalidRejectedRegion
        case invalidPackage
        case capacityDropped
        case duplicatePackageIndex
    }

    public let kind: Kind
    public let reason: String
    public let packageIndex: Int?

    public init(kind: Kind, reason: String, packageIndex: Int? = nil) {
        self.kind = kind
        self.reason = reason
        self.packageIndex = packageIndex
    }
}

public struct BeanExplorerExtractionParser: Sendable {
    public init() {}

    public func parse(
        _ json: String,
        remainingCapacity: Int
    ) throws -> BeanExplorerExtractionResult {
        let jsonText = extractJSONObjectText(from: json)
        guard let data = jsonText.data(using: .utf8) else {
            throw BeanExplorerExtractionError.invalidEnvelope
        }
        guard (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) != nil else {
            throw BeanExplorerExtractionError.invalidEnvelope
        }
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw BeanExplorerExtractionError.invalidEnvelope
        }
        guard ["bean-explorer-extraction-v2", BeanExplorerExtractionContract.contractID].contains(envelope.schemaVersion) else {
            throw BeanExplorerExtractionError.unsupportedSchema
        }
        guard envelope.packages.count <= 100, envelope.rejectedRegions.count <= 100 else {
            throw BeanExplorerExtractionError.invalidEnvelope
        }

        let capacity = max(0, remainingCapacity)
        var candidates: [BeanExplorerCandidateDraft] = []
        var rejectDetails: [BeanExplorerExtractionRejectDetail] = envelope.rejectedRegions.map { region in
            if region.isValid {
                return BeanExplorerExtractionRejectDetail(
                    kind: .modelRejectedRegion,
                    reason: region.reason ?? "unknown",
                    packageIndex: nil
                )
            }
            return BeanExplorerExtractionRejectDetail(
                kind: .invalidRejectedRegion,
                reason: region.reason ?? "invalid_rejected_region",
                packageIndex: nil
            )
        }
        var rejectedCount = 0
        var seenPackageIndexes: Set<Int> = []
        for package in envelope.packages {
            guard seenPackageIndexes.insert(package.packageIndex).inserted else {
                rejectedCount += 1
                rejectDetails.append(
                    .init(kind: .duplicatePackageIndex, reason: "duplicate_package_index", packageIndex: package.packageIndex)
                )
                continue
            }
            guard candidates.count < capacity else {
                rejectedCount += 1
                rejectDetails.append(
                    .init(kind: .capacityDropped, reason: "remaining_capacity", packageIndex: package.packageIndex)
                )
                continue
            }
            do {
                candidates.append(try package.candidateDraft())
            } catch BeanExplorerExtractionError.invalidPackage(let reason) {
                rejectedCount += 1
                rejectDetails.append(
                    .init(kind: .invalidPackage, reason: reason, packageIndex: package.packageIndex)
                )
            }
        }
        return BeanExplorerExtractionResult(
            candidates: candidates,
            rejectedCount: rejectedCount,
            rejectDetails: rejectDetails
        )
    }
}

private struct Envelope: Decodable {
    let schemaVersion: String
    let packages: [Package]
    let rejectedRegions: [RejectedRegion]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case packages
        case rejectedRegions = "rejected_regions"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(String.self, forKey: .schemaVersion)
        packages = try container.decodeIfPresent([Package].self, forKey: .packages) ?? []
        rejectedRegions = try container.decodeIfPresent([RejectedRegion].self, forKey: .rejectedRegions) ?? []
    }
}

private struct Package: Decodable {
    let packageIndex: Int
    let boundingBox: [Double]?
    let coffee: CoffeeFields
    let evidence: [String: String?]
    let uncertainFields: [String]

    enum CodingKeys: String, CodingKey {
        case packageIndex = "package_index"
        case boundingBox = "bounding_box"
        case coffee
        case evidence
        case uncertainFields = "uncertain_fields"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        packageIndex = try container.decodeIfPresent(Int.self, forKey: .packageIndex) ?? 0
        boundingBox = try container.decodeIfPresent([Double].self, forKey: .boundingBox)
        coffee = try container.decodeIfPresent(CoffeeFields.self, forKey: .coffee) ?? CoffeeFields()
        evidence = try container.decodeIfPresent([String: String?].self, forKey: .evidence) ?? [:]
        uncertainFields = try container.decodeIfPresent([String].self, forKey: .uncertainFields) ?? []
    }

    func candidateDraft() throws -> BeanExplorerCandidateDraft {
        guard packageIndex > 0 else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "package_index_invalid")
        }
        let box = try validatedBoundingBox()
        var normalizedEvidence = evidence.compactMapValues(clean)
        let allowedFields: Set<String> = [
            "roaster", "name", "origin", "farm", "variety", "process", "flavor_notes"
        ]
        let uncertainty = Set(uncertainFields)
        guard uncertainty.isSubset(of: allowedFields) else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "uncertain_fields_unsupported")
        }
        guard Set(evidence.keys).isSubset(of: allowedFields.subtracting(["flavor_notes"])) else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "evidence_keys_unsupported")
        }
        let extractedFarm = clean(coffee.farm)
        let farm = explicitlyLabeledFarm(
            value: extractedFarm,
            evidence: normalizedEvidence["farm"]
        )
        if extractedFarm != nil, farm == nil {
            normalizedEvidence.removeValue(forKey: "farm")
        }
        let scalarValues: [(field: String, value: String?)] = [
            ("roaster", clean(coffee.roaster)),
            ("name", clean(coffee.name)),
            ("origin", clean(coffee.origin)),
            ("farm", farm),
            ("variety", clean(coffee.variety)),
            ("process", clean(coffee.process)),
        ]
        for (field, value) in scalarValues {
            if uncertainty.contains(field), value != nil {
                throw BeanExplorerExtractionError.invalidPackage(reason: "uncertain_field_has_value:\(field)")
            }
            // Align with Add Bean: readable scalar values do not require separate evidence spans.
            if let value, normalizedEvidence[field] == nil {
                normalizedEvidence[field] = value
            }
        }
        let valueByField = Dictionary(uniqueKeysWithValues: scalarValues.compactMap { item in
            item.value.map { (item.field, $0) }
        })
        guard !uncertainty.contains("flavor_notes") || coffee.flavorNotes.isEmpty else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "uncertain_flavor_notes_nonempty")
        }
        let notes = coffee.flavorNotes.compactMap(clean)
        guard notes.count == coffee.flavorNotes.count else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "flavor_notes_unreadable")
        }
        guard notes.count <= 12 else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "flavor_notes_too_many")
        }
        var noteEvidence = normalizedEvidence
        for (offset, note) in notes.enumerated() {
            noteEvidence["flavor_note_\(offset + 1)"] = note
        }
        let draft = BeanExplorerCandidateDraft(
            roaster: valueByField["roaster"] ?? "",
            name: valueByField["name"] ?? "",
            origin: valueByField["origin"] ?? "",
            farm: valueByField["farm"] ?? "",
            variety: valueByField["variety"] ?? "",
            process: valueByField["process"] ?? "",
            flavorNotes: notes,
            sellerSensoryArchive: coffee.sellerSensory?.archive,
            evidence: noteEvidence,
            uncertainFields: uncertainty,
            boundingBox: box
        )
        guard !draft.roaster.isEmpty || !draft.name.isEmpty || !draft.origin.isEmpty ||
                !draft.farm.isEmpty || !draft.variety.isEmpty || !draft.process.isEmpty ||
                !draft.flavorNotes.isEmpty else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "no_readable_coffee_fields")
        }
        return draft
    }

    private func explicitlyLabeledFarm(value: String?, evidence: String?) -> String? {
        guard let value else { return nil }
        if containsFarmRoleMarker(value) {
            return value
        }
        guard let evidence, containsFarmRoleMarker(evidence) else {
            return nil
        }
        let normalizedValue = normalizedRoleText(value)
        let normalizedEvidence = normalizedRoleText(evidence)
        guard !normalizedValue.isEmpty, normalizedEvidence.contains(normalizedValue) else {
            return nil
        }
        return value
    }

    private func containsFarmRoleMarker(_ text: String) -> Bool {
        let chineseMarkers = ["庄园", "莊園", "农场", "農場"]
        if chineseMarkers.contains(where: text.contains) {
            return true
        }
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let englishRolePattern = #"(?i)(^|[^a-z])(farm|finca|estate|hacienda|fazenda|sitio|granja)([^a-z]|$)"#
        return folded.range(of: englishRolePattern, options: .regularExpression) != nil
    }

    private func normalizedRoleText(_ text: String) -> String {
        text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        .components(separatedBy: CharacterSet.alphanumerics.inverted)
        .joined()
    }

    private func validatedBoundingBox() throws -> BeanExplorerBoundingBox? {
        guard let boundingBox else { return nil }
        guard boundingBox.count == 4 else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "bounding_box_arity")
        }
        let box = BeanExplorerBoundingBox(
            top: boundingBox[0],
            left: boundingBox[1],
            bottom: boundingBox[2],
            right: boundingBox[3]
        )
        guard (0...1).contains(box.top), (0...1).contains(box.left),
              (0...1).contains(box.bottom), (0...1).contains(box.right),
              box.top < box.bottom, box.left < box.right else {
            throw BeanExplorerExtractionError.invalidPackage(reason: "bounding_box_range")
        }
        return box
    }
}

private struct CoffeeFields: Decodable {
    let roaster: String?
    let name: String?
    let origin: String?
    let farm: String?
    let variety: String?
    let process: String?
    let flavorNotes: [String]
    let sellerSensory: SellerSensoryFields?

    enum CodingKeys: String, CodingKey {
        case roaster
        case name
        case origin
        case farm
        case variety
        case process
        case flavorNotes = "flavor_notes"
        case sellerSensory = "seller_sensory"
    }

    init(
        roaster: String? = nil,
        name: String? = nil,
        origin: String? = nil,
        farm: String? = nil,
        variety: String? = nil,
        process: String? = nil,
        flavorNotes: [String] = [],
        sellerSensory: SellerSensoryFields? = nil
    ) {
        self.roaster = roaster
        self.name = name
        self.origin = origin
        self.farm = farm
        self.variety = variety
        self.process = process
        self.flavorNotes = flavorNotes
        self.sellerSensory = sellerSensory
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        roaster = try container.decodeIfPresent(String.self, forKey: .roaster)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        origin = try container.decodeIfPresent(String.self, forKey: .origin)
        farm = try container.decodeIfPresent(String.self, forKey: .farm)
        variety = try container.decodeIfPresent(String.self, forKey: .variety)
        process = try container.decodeIfPresent(String.self, forKey: .process)
        flavorNotes = try container.decodeIfPresent([String].self, forKey: .flavorNotes) ?? []
        sellerSensory = try? container.decodeIfPresent(SellerSensoryFields.self, forKey: .sellerSensory)
    }
}

private struct SellerSensoryFields: Decodable {
    let roastLevel: String?
    let body: [String]
    let finish: [String]
    let acidity: [String]
    let bitterness: [String]
    let additionalRawText: [String]

    enum CodingKeys: String, CodingKey {
        case roastLevel = "roast_level"
        case body
        case finish
        case acidity
        case bitterness
        case additionalRawText = "additional_raw_text"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        roastLevel = try? container.decodeIfPresent(String.self, forKey: .roastLevel)
        body = (try? container.decodeIfPresent([String].self, forKey: .body)) ?? []
        finish = (try? container.decodeIfPresent([String].self, forKey: .finish)) ?? []
        acidity = (try? container.decodeIfPresent([String].self, forKey: .acidity)) ?? []
        bitterness = (try? container.decodeIfPresent([String].self, forKey: .bitterness)) ?? []
        additionalRawText = (try? container.decodeIfPresent([String].self, forKey: .additionalRawText)) ?? []
    }

    var archive: SellerSensoryArchive? {
        SellerSensoryArchive.bestEffort(
            roastLevel: roastLevel,
            body: body,
            finish: finish,
            acidity: acidity,
            bitterness: bitterness,
            additionalRawText: additionalRawText
        )
    }
}

private struct RejectedRegion: Decodable {
    let boundingBox: [Double]?
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case boundingBox = "bounding_box"
        case reason
    }

    var isValid: Bool {
        guard let reason, ["not_coffee_package", "duplicate_in_image", "too_unclear"].contains(reason) else {
            return false
        }
        guard let boundingBox else { return true }
        guard boundingBox.count == 4 else { return false }
        return boundingBox.allSatisfy { (0...1).contains($0) } &&
            boundingBox[0] < boundingBox[2] && boundingBox[1] < boundingBox[3]
    }
}

private func extractJSONObjectText(from content: String) -> String {
    var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("```") {
        text = text.replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```JSON", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end else {
        return text
    }
    return String(text[start...end])
}

private func clean(_ value: String?) -> String? {
    guard let value else { return nil }
    let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty, cleaned.lowercased() != "null" else { return nil }
    return String(cleaned.unicodeScalars.prefix(160))
}
