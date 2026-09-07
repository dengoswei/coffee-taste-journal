import CoffeeJournalCore
import Foundation

/// Normalized coffee descriptor output from text-only Ark normalization.
/// Maps free-text flavor notes, origin, and process to canonical profile keys.
public struct CoffeeDescriptorNormalized: Codable, Equatable, Sendable {
    /// Matched flavor family IDs from the profile lexicon.
    /// Must be subset of profile category keys (e.g. "fruit.berry", "fruit.citrus", etc.)
    public let flavorFamilies: [String]
    
    /// Canonical origin matching profile origin_stats keys.
    /// Must match case-normalized keys like "Ethiopia", "Colombia", "Peru".
    public let origin: String?
    
    /// Canonical process matching profile process_stats keys.
    /// Must match case-normalized keys like "Washed", "Honey", "Natural".
    public let process: String?
    
    /// Original descriptor terms kept for display purposes.
    /// These are the raw seller notes, preserved for UI rendering.
    public let descriptorTermsKeptForDisplay: [String]
    
    enum CodingKeys: String, CodingKey {
        case flavorFamilies = "flavor_families"
        case origin
        case process
        case descriptorTermsKeptForDisplay = "descriptor_terms_kept_for_display"
    }
    
    public init(
        flavorFamilies: [String],
        origin: String?,
        process: String?,
        descriptorTermsKeptForDisplay: [String]
    ) {
        self.flavorFamilies = flavorFamilies
        self.origin = origin
        self.process = process
        self.descriptorTermsKeptForDisplay = descriptorTermsKeptForDisplay
    }
}

#if canImport(UIKit)

struct CoffeeDescriptorNormalizationInput: Equatable, Sendable {
    let candidateIndex: Int
    let descriptors: [String]
    let origin: String
    let process: String
}

struct CoffeeDescriptorBatchResult: Equatable, Sendable {
    let valuesByCandidateIndex: [Int: CoffeeDescriptorNormalized]
    let failedCandidateIndexes: Set<Int>
    let requestCount: Int
}

enum CoffeeDescriptorNormalizerError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case invalidJSON(String)
    case unknownFamily([String])
    case invalidOriginOrProcess(origin: String?, process: String?)
    case requestTimedOut
    case networkUnavailable
    case transportFailed
    case retryLimitExceeded
    case requestFailed(statusCode: Int)
    
    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Ark API key is not configured."
        case .invalidResponse:
            return "Ark returned an unreadable response."
        case .invalidJSON(let detail):
            return "Normalize JSON could not be parsed: \(detail)"
        case .unknownFamily(let families):
            return "Unknown flavor families returned: \(families.joined(separator: ", "))"
        case .invalidOriginOrProcess(let origin, let process):
            return "Origin or process not in allowed set: origin=\(origin ?? "nil"), process=\(process ?? "nil")"
        case .requestTimedOut:
            return "Taste matching timed out."
        case .networkUnavailable:
            return "Taste matching could not reach the network."
        case .transportFailed:
            return "Taste matching request failed."
        case .retryLimitExceeded:
            return "Normalize retry limit exceeded after multiple invalid responses."
        case .requestFailed(let statusCode):
            return "Ark request failed with HTTP \(statusCode)."
        }
    }
}

struct CoffeeDescriptorNormalizer: Sendable {
    private let client: ArkResponsesClient
    private let profile: BeanExplorerProfile
    private let maxRetries: Int
    
    init(
        client: ArkResponsesClient = ArkResponsesClient(),
        profile: BeanExplorerProfile,
        maxRetries: Int = 3
    ) {
        self.client = client
        self.profile = profile
        self.maxRetries = maxRetries
    }
    
    /// Normalize raw coffee descriptors to canonical profile keys.
    func normalize(
        descriptors: [String],
        origin: String,
        process: String
    ) async throws -> CoffeeDescriptorNormalized {
        var attempt = 0
        var lastError: Error?
        
        while attempt < maxRetries {
            do {
                let result = try await attemptNormalize(
                    descriptors: descriptors,
                    origin: origin,
                    process: process,
                    retryContext: attempt > 0 ? buildRetryContext(lastError: lastError) : nil
                )
                try validate(result)
                return result
            } catch {
                if Task.isCancelled {
                    throw CancellationError()
                }
                let classifiedError = classify(error)
                if classifiedError is CancellationError {
                    throw classifiedError
                }
                lastError = classifiedError
                attempt += 1
                
                if !shouldRetry(error: classifiedError) {
                    throw classifiedError
                }
            }
        }
        
        throw lastError ?? CoffeeDescriptorNormalizerError.retryLimitExceeded
    }

    func normalizeBatch(
        _ inputs: [CoffeeDescriptorNormalizationInput]
    ) async throws -> CoffeeDescriptorBatchResult {
        guard !inputs.isEmpty else {
            return .init(
                valuesByCandidateIndex: [:],
                failedCandidateIndexes: [],
                requestCount: 0
            )
        }

        let uniqueInputs = Dictionary(
            inputs.map { ($0.candidateIndex, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var pending = uniqueInputs
        var values: [Int: CoffeeDescriptorNormalized] = [:]
        var attempt = 0

        while attempt < maxRetries, !pending.isEmpty {
            do {
                let items = try await attemptNormalizeBatch(
                    Array(pending.values).sorted { $0.candidateIndex < $1.candidateIndex },
                    retryContext: attempt > 0
                        ? "Return exactly one valid item for each requested candidate_index. Missing or invalid indexes from the previous response must be corrected."
                        : nil
                )
                let grouped = Dictionary(grouping: items, by: \.candidateIndex)
                var resolvedIndexes = Set<Int>()
                for (index, input) in pending {
                    guard let matches = grouped[index], matches.count == 1,
                          let item = matches.first else {
                        continue
                    }
                    let normalized = item.normalized
                    do {
                        try validate(normalized)
                        values[index] = normalized
                        resolvedIndexes.insert(input.candidateIndex)
                    } catch {
                        continue
                    }
                }
                for index in resolvedIndexes {
                    pending[index] = nil
                }
                attempt += 1
            } catch {
                if Task.isCancelled {
                    throw CancellationError()
                }
                let classifiedError = classify(error)
                if classifiedError is CancellationError {
                    throw classifiedError
                }
                attempt += 1
                if !shouldRetry(error: classifiedError) || attempt >= maxRetries {
                    throw classifiedError
                }
            }
        }

        return .init(
            valuesByCandidateIndex: values,
            failedCandidateIndexes: Set(pending.keys),
            requestCount: attempt
        )
    }

    private func attemptNormalizeBatch(
        _ inputs: [CoffeeDescriptorNormalizationInput],
        retryContext: String?
    ) async throws -> [BatchResponseItem] {
        let promptItems = inputs.map {
            BatchPromptItem(
                candidateIndex: $0.candidateIndex,
                descriptors: $0.descriptors,
                origin: $0.origin,
                process: $0.process
            )
        }
        let encoded = try JSONEncoder().encode(promptItems)
        guard let inputJSON = String(data: encoded, encoding: .utf8) else {
            throw CoffeeDescriptorNormalizerError.invalidJSON("Could not encode batch input")
        }
        var userPrompt = """
        Normalize every candidate in this JSON array:
        \(inputJSON)

        Return ONLY this JSON shape:
        {
          "items": [{
            "candidate_index": <integer copied from input>,
            "flavor_families": [<family_id>, ...],
            "origin": "<canonical_origin>" | null,
            "process": "<canonical_process>" | null,
            "descriptor_terms_kept_for_display": [<original_term>, ...]
          }]
        }
        Return exactly one item per input candidate_index. Do not merge candidates.
        """
        if let retryContext {
            userPrompt += "\n\nCORRECTION REQUIRED: \(retryContext)"
        }

        let content = try await extractTextWithDeadline(
            systemPrompt: Self.systemPrompt(profile: profile),
            userPrompt: userPrompt,
            maxOutputTokens: min(3_000, max(800, inputs.count * 220))
        )
        return try decodeBatch(from: content).items
    }

    private func decodeBatch(from content: String) throws -> BatchResponseEnvelope {
        let jsonText = strippedJSON(content)
        guard let data = jsonText.data(using: .utf8) else {
            throw CoffeeDescriptorNormalizerError.invalidJSON("Could not encode as UTF-8")
        }
        do {
            return try JSONDecoder().decode(BatchResponseEnvelope.self, from: data)
        } catch {
            throw CoffeeDescriptorNormalizerError.invalidJSON(error.localizedDescription)
        }
    }
    
    private func attemptNormalize(
        descriptors: [String],
        origin: String,
        process: String,
        retryContext: String?
    ) async throws -> CoffeeDescriptorNormalized {
        let userPrompt = buildUserPrompt(
            descriptors: descriptors,
            origin: origin,
            process: process,
            retryContext: retryContext
        )
        
        let content = try await extractTextWithDeadline(
            systemPrompt: Self.systemPrompt(profile: profile),
            userPrompt: userPrompt,
            maxOutputTokens: 800
        )
        
        return try decodeNormalized(from: content)
    }

    private func extractTextWithDeadline(
        systemPrompt: String,
        userPrompt: String,
        maxOutputTokens: Int
    ) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try await client.extractTextOnly(
                    systemPrompt: systemPrompt,
                    userPrompt: userPrompt,
                    maxOutputTokens: maxOutputTokens,
                    timeout: 45
                )
            }
            group.addTask {
                try await Task.sleep(for: .seconds(45))
                throw CoffeeDescriptorNormalizerError.requestTimedOut
            }
            guard let result = try await group.next() else {
                throw CoffeeDescriptorNormalizerError.requestTimedOut
            }
            return result
        }
    }
    
    private func buildUserPrompt(
        descriptors: [String],
        origin: String,
        process: String,
        retryContext: String?
    ) -> String {
        var prompt = """
        Normalize these coffee descriptors to canonical profile keys:
        
        Flavor notes: \(descriptors.joined(separator: ", "))
        Origin: \(origin)
        Process: \(process)
        
        Return ONLY this JSON shape (no markdown, no explanation):
        {
          "flavor_families": [<family_id>, ...],
          "origin": "<canonical_origin>" | null,
          "process": "<canonical_process>" | null,
          "descriptor_terms_kept_for_display": [<original_term>, ...]
        }
        """
        
        if let retryContext {
            prompt += "\n\n" + retryContext
        }
        
        return prompt
    }
    
    private func buildRetryContext(lastError: Error?) -> String {
        guard let error = lastError else {
            return "Previous attempt failed. Please ensure output is valid JSON with only allowed family IDs and canonical origin/process keys."
        }
        
        if case CoffeeDescriptorNormalizerError.unknownFamily(let families) = error {
            return "CORRECTION REQUIRED: These family IDs are not allowed: \(families.joined(separator: ", ")). Use only the family IDs from the allowed list in the system prompt."
        }
        
        if case CoffeeDescriptorNormalizerError.invalidOriginOrProcess(let origin, let process) = error {
            return "CORRECTION REQUIRED: Origin '\(origin ?? "")' or process '\(process ?? "")' not in allowed set. Use only the exact canonical keys from the system prompt lists."
        }
        
        if case CoffeeDescriptorNormalizerError.invalidJSON(let detail) = error {
            return "CORRECTION REQUIRED: JSON was invalid (\(detail)). Return valid JSON matching the exact shape specified."
        }
        
        return "Previous attempt failed. Please ensure output is valid JSON with only allowed keys."
    }

    private struct BatchPromptItem: Encodable {
        let candidateIndex: Int
        let descriptors: [String]
        let origin: String
        let process: String

        enum CodingKeys: String, CodingKey {
            case candidateIndex = "candidate_index"
            case descriptors
            case origin
            case process
        }
    }

    private struct BatchResponseEnvelope: Decodable {
        let items: [BatchResponseItem]
    }

    private struct BatchResponseItem: Decodable {
        let candidateIndex: Int
        let flavorFamilies: [String]
        let origin: String?
        let process: String?
        let descriptorTermsKeptForDisplay: [String]

        var normalized: CoffeeDescriptorNormalized {
            .init(
                flavorFamilies: flavorFamilies,
                origin: origin,
                process: process,
                descriptorTermsKeptForDisplay: descriptorTermsKeptForDisplay
            )
        }

        enum CodingKeys: String, CodingKey {
            case candidateIndex = "candidate_index"
            case flavorFamilies = "flavor_families"
            case origin
            case process
            case descriptorTermsKeptForDisplay = "descriptor_terms_kept_for_display"
        }
    }
    
    private func decodeNormalized(from content: String) throws -> CoffeeDescriptorNormalized {
        let jsonText = strippedJSON(content)
        
        guard let data = jsonText.data(using: .utf8) else {
            throw CoffeeDescriptorNormalizerError.invalidJSON("Could not encode as UTF-8")
        }
        
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(CoffeeDescriptorNormalized.self, from: data)
        } catch {
            throw CoffeeDescriptorNormalizerError.invalidJSON(error.localizedDescription)
        }
    }

    private func strippedJSON(_ content: String) -> String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        let lines = trimmed.components(separatedBy: .newlines)
        let codeLines = lines.dropFirst().drop(while: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
        let endIndex = codeLines.lastIndex(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines) == "```"
        }) ?? codeLines.endIndex
        return codeLines.prefix(upTo: endIndex).joined(separator: "\n")
    }
    
    private func validate(_ result: CoffeeDescriptorNormalized) throws {
        // Check families are in allowed set
        let allowedFamilies = Set(profile.lexicon.categoryTerms.keys)
        let unknownFamilies = result.flavorFamilies.filter { !allowedFamilies.contains($0) }
        guard unknownFamilies.isEmpty else {
            throw CoffeeDescriptorNormalizerError.unknownFamily(unknownFamilies)
        }
        
        // Check origin and process are in allowed sets
        let allowedOrigins = Set(profile.statistics.originStats.map { BeanExplorerScorer.contractNormalize($0.feature) })
        let allowedProcesses = Set(profile.statistics.processStats.map { BeanExplorerScorer.contractNormalize($0.feature) })
        
        if let origin = result.origin {
            let normalized = BeanExplorerScorer.contractNormalize(origin)
            guard allowedOrigins.contains(normalized) else {
                throw CoffeeDescriptorNormalizerError.invalidOriginOrProcess(origin: origin, process: result.process)
            }
        }
        
        if let process = result.process {
            let normalized = BeanExplorerScorer.contractNormalize(process)
            guard allowedProcesses.contains(normalized) else {
                throw CoffeeDescriptorNormalizerError.invalidOriginOrProcess(origin: result.origin, process: process)
            }
        }
    }
    
    private func shouldRetry(error: Error) -> Bool {
        switch error {
        case CoffeeDescriptorNormalizerError.invalidJSON,
             CoffeeDescriptorNormalizerError.unknownFamily,
             CoffeeDescriptorNormalizerError.invalidOriginOrProcess,
             CoffeeDescriptorNormalizerError.invalidResponse,
             CoffeeDescriptorNormalizerError.requestTimedOut,
             CoffeeDescriptorNormalizerError.networkUnavailable,
             CoffeeDescriptorNormalizerError.transportFailed:
            return true
        case CoffeeDescriptorNormalizerError.requestFailed(let statusCode):
            return statusCode == 408 || statusCode == 429 || (500..<600).contains(statusCode)
        default:
            return false
        }
    }

    private func classify(_ error: Error) -> Error {
        if error is CancellationError || error is CoffeeDescriptorNormalizerError {
            return error
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return CoffeeDescriptorNormalizerError.requestTimedOut
            case .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost:
                return CoffeeDescriptorNormalizerError.networkUnavailable
            default:
                return CoffeeDescriptorNormalizerError.transportFailed
            }
        }
        if let scannerError = error as? BagPhotoScannerError {
            switch scannerError {
            case .missingAPIKey:
                return CoffeeDescriptorNormalizerError.missingAPIKey
            case .requestFailed(let statusCode):
                return CoffeeDescriptorNormalizerError.requestFailed(statusCode: statusCode)
            case .invalidResponse, .invalidJSON:
                return CoffeeDescriptorNormalizerError.invalidResponse
            case .invalidImage:
                return CoffeeDescriptorNormalizerError.transportFailed
            }
        }
        return CoffeeDescriptorNormalizerError.transportFailed
    }
    
    private static func systemPrompt(profile: BeanExplorerProfile) -> String {
        let familyList = profile.lexicon.categoryTerms.keys.sorted().joined(separator: "\n  - ")
        let originList = profile.statistics.originStats.map(\.feature).sorted().joined(separator: "\n  - ")
        let processList = profile.statistics.processStats.map(\.feature).sorted().joined(separator: "\n  - ")
        
        return """
        You normalize coffee flavor descriptors to canonical profile keys.
        
        Map free-text flavor notes, origin, and process to canonical schema.
        NEVER invent flavor families outside the allowed list.
        NEVER output Fit or Novelty scores - you only normalize descriptors.
        
        Allowed flavor family IDs (use these EXACT IDs only):
          - \(familyList)
        
        Allowed origin keys (use these EXACT values only):
          - \(originList)
        
        Allowed process keys (use these EXACT values only):
          - \(processList)
        
        Semantic mapping rules:
        - Map Chinese terms to their English equivalents: 浆果→berry, 热带水果→tropical fruit, 柑橘→citrus, etc.
        - Map synonyms: stone fruit=核果, berries=浆果, caramel=焦糖, honey=蜂蜜, apple=苹果, black tea=红茶, etc.
        - For flavor_families, return the family ID from the allowed list (e.g. "fruit.berry", "fruit.citrus")
        - For origin and process, return the EXACT canonical key from the allowed list (case matters)
        - If origin or process cannot be mapped to an allowed key, use null
        - descriptor_terms_kept_for_display should contain the original raw terms for UI display
        
        Return ONLY valid JSON. Do not use markdown code fences. Do not add explanations.
        """
    }
}

#endif
