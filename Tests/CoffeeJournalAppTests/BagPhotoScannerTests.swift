import Foundation
import UIKit
import XCTest
import CoffeeJournalCore
@testable import Coffee_Journal

@MainActor
final class BagPhotoScannerTests: XCTestCase {
    func testArtworkConfigurationDoesNotChangeOtherScenes() throws {
        let values = [
            "ARK_API_KEY": "fixture-ark",
            "ARK_MODEL": "fixture-seed",
            "COFFEE_NORMALIZATION_ARK_MODEL": "fixture-normalizer",
            "COFFEE_ARTWORK_PROVIDER": "OpenAI",
            "COFFEE_ARTWORK_OPENAI_API_KEY": "fixture-openai",
            "COFFEE_ARTWORK_ARK_MODEL": "previous-seedream",
            "COFFEE_ARTWORK_ARK_BASE_URL": "https://ark-artwork.example/v1",
        ]
        let artwork = try CoffeeAPIConfiguration.load(.artwork) { values[$0] }
        XCTAssertEqual(artwork.provider, .openai)
        XCTAssertEqual(artwork.model, "gpt-image-2.6-sunburst")
        XCTAssertEqual(artwork.baseURL.host, "api.openai.com")
        for scene in [CoffeeAPIScenario.addBean, .discoverExtraction] {
            let config = try CoffeeAPIConfiguration.load(scene) { values[$0] }
            XCTAssertEqual(config.provider, .ark)
            XCTAssertEqual(config.model, "fixture-seed")
            XCTAssertEqual(config.apiKey, "fixture-ark")
        }
        XCTAssertEqual(try CoffeeAPIConfiguration.load(.normalization) { values[$0] }.model, "fixture-normalizer")
    }

    func testArtworkEndpointUsesProviderSpecificRequest() throws {
        let openAI = try CoffeeAPIConfiguration.load(.artwork) {
            ["COFFEE_ARTWORK_PROVIDER": "openai", "OPENAI_API_KEY": "fixture-openai"][$0]
        }
        let ark = try CoffeeAPIConfiguration.load(.artwork) { ["ARK_API_KEY": "fixture-ark"][$0] }
        for config in [openAI, ark] {
            let request = try FlavorArtworkGenerator.imageRequest(prompt: "fixture prompt", credentials: config)
            let body = try XCTUnwrap(request.httpBody)
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(payload["model"] as? String, config.model)
            XCTAssertEqual(payload["prompt"] as? String, "fixture prompt")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(config.apiKey)")
            if config.provider == .openai {
                XCTAssertEqual(request.url?.path, "/v1/images/generations")
                XCTAssertEqual(payload["size"] as? String, "2048x2048")
                XCTAssertEqual(payload["output_format"] as? String, "png")
                XCTAssertNil(payload["response_format"])
            } else {
                XCTAssertEqual(request.url?.path, "/api/v3/images/generations")
                XCTAssertEqual(payload["response_format"] as? String, "url")
            }
        }
    }

    func testCustomArtworkHostDoesNotInheritOpenAIKey() {
        XCTAssertThrowsError(try CoffeeAPIConfiguration.load(.artwork) {
            [
                "COFFEE_ARTWORK_PROVIDER": "openai",
                "COFFEE_ARTWORK_OPENAI_BASE_URL": "https://artwork.example/v1",
                "OPENAI_API_KEY": "fixture-openai",
            ][$0]
        })
    }

    func testRetiredArkEndpointMigratesToSeed21LiteWithoutOverridingOtherModels() {
        XCTAssertEqual(ArkCredentials.resolvedModel(storedModel: nil), ArkCredentials.defaultModel)
        XCTAssertEqual(
            ArkCredentials.resolvedModel(storedModel: "ep-20260516191128-js45j"),
            "doubao-seed-2-1-lite-260915"
        )
        XCTAssertEqual(
            ArkCredentials.resolvedModel(storedModel: "custom-model"),
            "custom-model"
        )
    }

    func testExplorerPromptMatchesIndependentlyApprovedContractHash() {
        XCTAssertEqual(
            BeanExplorerPhotoScanner.promptContractHash,
            BeanExplorerExtractionContract.approvedPromptSHA256
        )
    }

    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    func testAddBeanScannerUsesSharedSystemRequestAndParsesLegacyDraft() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v3/responses")
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)

            let body = try requestBody(request)
            let root = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let input = try XCTUnwrap(root["input"] as? [[String: Any]])
            XCTAssertEqual(input.count, 2)
            XCTAssertEqual(input[0]["role"] as? String, "system")
            XCTAssertEqual(input[1]["role"] as? String, "user")
            let userText = try requestUserText(request)
            XCTAssertTrue(userText.contains("\"YYYY-MM-DD\"|\"MM-DD\"|null"))
            XCTAssertTrue(userText.contains("region"))

            let extraction: [String: Any] = [
                "coffee": [
                    "roaster": "April",
                    "name": "Volcan Azul",
                    "origin": "Costa Rica",
                    "farm": NSNull(),
                    "variety": "SL28",
                    "process": "Washed",
                    "flavor_notes": ["Nectarine"],
                    "seller_sensory": [
                        "roast_level": "Light roast",
                        "body": ["Silky"],
                        "finish": ["Long finish"],
                        "acidity": ["Bright acidity"],
                        "bitterness": [],
                        "additional_raw_text": ["Delicate texture"],
                    ],
                ],
                "bag": ["roast_date": NSNull(), "total_grams": 250],
            ]
            let extractionData = try JSONSerialization.data(withJSONObject: extraction)
            let extractionText = try XCTUnwrap(String(data: extractionData, encoding: .utf8))
            let responseData = try JSONSerialization.data(withJSONObject: ["output_text": extractionText])
            return (HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!, responseData)
        }

        let result = try await makeScanner().scan(imageData: makeJPEG())

        XCTAssertEqual(result.draft.coffee.roaster, "April")
        XCTAssertEqual(result.draft.coffee.name, "Volcan Azul")
        XCTAssertEqual(result.draft.coffee.flavorNotes, ["Nectarine"])
        XCTAssertEqual(result.draft.coffee.sellerSensoryArchive?.roastLevel.first?.rawValue, "Light roast")
        XCTAssertEqual(result.draft.coffee.sellerSensoryArchive?.roastLevel.first?.normalizedValue, "light")
        XCTAssertEqual(result.draft.coffee.sellerSensoryArchive?.body.first?.normalizedValue, "silky")
        XCTAssertEqual(result.draft.coffee.sellerSensoryArchive?.additionalRawText, ["Delicate texture"])
        XCTAssertEqual(result.draft.totalGrams, 250)
    }

    func testMonthDayRoastDateUsesMostRecentNonfutureYear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let reference = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 9,
            day: 10
        )))

        XCTAssertEqual(
            parseRoastDate("08-31", relativeTo: reference, calendar: calendar),
            calendar.date(from: DateComponents(year: 2026, month: 8, day: 31))
        )
        XCTAssertEqual(
            parseRoastDate("12-31", relativeTo: reference, calendar: calendar),
            calendar.date(from: DateComponents(year: 2025, month: 12, day: 31))
        )
        XCTAssertEqual(
            parseRoastDate("2024-08-31", relativeTo: reference, calendar: calendar),
            calendar.date(from: DateComponents(year: 2024, month: 8, day: 31))
        )
    }

    func testAddBeanScannerDoesNotExposeArkResponseBodyInHTTPError() async throws {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 500,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data("private-response-body".utf8))
        }

        do {
            _ = try await makeScanner().scan(imageData: makeJPEG())
            XCTFail("Expected an HTTP error")
        } catch let error as BagPhotoScannerError {
            XCTAssertEqual(error.errorDescription, "Ark request failed with HTTP 500.")
            XCTAssertFalse(error.localizedDescription.contains("private-response-body"))
        }
    }

    func testExplorerScannerUsesAutoDetailAndParsesFencedJSON() async throws {
        let capturedBody = LockedData()
        MockURLProtocol.handler = { request in
            let body = try requestBody(request)
            capturedBody.set(body)

            let extraction = """
            ```json
            {
              "schema_version": "bean-explorer-extraction-v2",
              "packages": [{
                "package_index": 1,
                "bounding_box": null,
                "coffee": {
                  "roaster": "SEY",
                  "name": "Mate Matiwos Keramo",
                  "origin": "Ethiopia",
                  "farm": null,
                  "variety": "74158",
                  "process": "Honey",
                  "flavor_notes": ["Berries", "Bergamot"]
                },
                "evidence": {
                  "roaster": "SEY",
                  "name": "Mate Matiwos Keramo",
                  "origin": "Ethiopia",
                  "farm": null,
                  "variety": "74158",
                  "process": "Honey"
                },
                "uncertain_fields": []
              }],
              "rejected_regions": [{"bounding_box": null, "reason": "too_unclear"}]
            }
            ```
            """
            let responseData = try JSONSerialization.data(withJSONObject: ["output_text": extraction])
            return (HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!, responseData)
        }

        let result = try await makeExplorerScanner().scan(
            imageData: makeJPEG(),
            remainingCapacity: 8,
            sourceID: UUID()
        )

        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertEqual(result.candidates[0].name, "Mate Matiwos Keramo")
        XCTAssertEqual(result.rejectedCount, 0)
        XCTAssertEqual(result.rejectDetails.first?.kind, .modelRejectedRegion)

        let body = try XCTUnwrap(capturedBody.get())
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let thinking = try XCTUnwrap(root["thinking"] as? [String: Any])
        XCTAssertEqual(thinking["type"] as? String, "disabled")
        let input = try XCTUnwrap(root["input"] as? [[String: Any]])
        let user = try XCTUnwrap(input.last)
        let content = try XCTUnwrap(user["content"] as? [[String: Any]])
        let imagePart = try XCTUnwrap(content.first { $0["type"] as? String == "input_image" })
        XCTAssertEqual(imagePart["detail"] as? String, "auto")
        let userText = try XCTUnwrap(content.first { $0["type"] as? String == "input_text" }?["text"] as? String)
        XCTAssertTrue(userText.contains("Return at most 8 packages, and at most 8 rejected regions."))
    }

    func testExplorerScannerTreatsLengthIncompleteAsSafeNonRetryableFailure() async throws {
        let attempts = LockedCounter()
        MockURLProtocol.handler = { request in
            _ = attempts.increment()
            let responseData = try JSONSerialization.data(withJSONObject: [
                "status": "incomplete",
                "incomplete_details": ["reason": "length"],
                "output_text": #"{"schema_version":"truncated""#,
            ])
            return (
                HTTPURLResponse(
                    url: try XCTUnwrap(request.url),
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!,
                responseData
            )
        }

        do {
            _ = try await makeExplorerScanner().scan(
                imageData: makeJPEG(),
                remainingCapacity: 8,
                sourceID: UUID()
            )
            XCTFail("Expected output-limit failure")
        } catch let error as ArkResponseError {
            XCTAssertEqual(error, .outputLimitExceeded)
            XCTAssertFalse(error.isRetryableExtractionFailure)
            XCTAssertEqual(
                error.errorDescription,
                "Ark reached its output limit before returning coffee data. Try fewer coffee cards in one photo."
            )
        }

        XCTAssertEqual(attempts.get(), 1)
        XCTAssertEqual(DiscoverScanLog.allowlistedReason("output_limit"), "output_limit")
    }

    func testDiscoverLogSanitizesDynamicReasons() {
        XCTAssertEqual(DiscoverScanLog.allowlistedReason("http_500_private-body"), "http")
        XCTAssertEqual(DiscoverScanLog.allowlistedReason("SensitiveModelError(roaster=SEY)"), "error")
        XCTAssertEqual(DiscoverScanLog.allowlistedScoreReason("normalization"), "normalization")
        XCTAssertEqual(DiscoverScanLog.allowlistedScoreReason("profile decoded private text"), "error")
        XCTAssertEqual(DiscoverScanLog.allowlistedNormalizationReason("rate_limit"), "rate_limit")
        XCTAssertEqual(DiscoverScanLog.allowlistedNormalizationReason("SEY timeout"), "error")

        let adversarialDetail = BeanExplorerExtractionRejectDetail(
            kind: .invalidPackage,
            reason: "uncertain_field_has_value:roaster=private",
            packageIndex: 1
        )
        XCTAssertEqual(
            DiscoverScanLog.allowlistedRejectReason(adversarialDetail),
            "uncertain_field_has_value"
        )
        XCTAssertEqual(
            DiscoverScanLog.allowlistedRejectReason(
                .init(kind: .modelRejectedRegion, reason: "buy_this_one", packageIndex: nil)
            ),
            "invalid_rejected_region"
        )
    }

    func testClassifierMapsTransportFailureAndRetriesTransientErrors() async throws {
        let attempts = LockedCounter()
        MockURLProtocol.handler = { request in
            if attempts.increment() == 1 {
                throw URLError(.networkConnectionLost)
            }
            let payload: [String: Any] = [
                "items": [
                    ["index": 0, "families": ["fruit.berry", "floral"], "kind": "flavor"],
                    ["index": 1, "families": [], "kind": "intensity"],
                    ["index": 2, "families": ["bogus.family"], "kind": "flavor"],
                ]
            ]
            return try arkTextResponse(request: request, object: payload)
        }
        let profile = try BeanExplorerProfileResource.load()
        let result = try await CoffeeDescriptorNormalizer(
            client: makeOwnedClient(),
            profile: profile,
            maxRetries: 2
        ).classifyUnmatchedNotes(["elderberry blossom", "silky body", "unknown"])

        XCTAssertEqual(attempts.get(), 2)
        XCTAssertEqual(result["elderberry blossom"]?.families, ["fruit.berry", "floral"])
        XCTAssertEqual(result["elderberry blossom"]?.kind, "flavor")
        XCTAssertEqual(result["silky body"]?.kind, "intensity")
        XCTAssertNil(result["unknown"])

        MockURLProtocol.handler = { _ in throw URLError(.timedOut) }
        do {
            _ = try await CoffeeDescriptorNormalizer(
                client: makeClient(),
                profile: profile,
                maxRetries: 1
            ).classifyUnmatchedNotes(["test"])
            XCTFail("Expected classification to fail on timeout")
        } catch {
            XCTAssertTrue(error is CoffeeDescriptorNormalizerError)
        }
    }

    func testLearnedFlavorCachePersistsAndRejectsInvalidOrLowerPrecedenceWrites() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("learned-flavor-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let cache = LearnedFlavorCache(fileURL: tempURL)
        let allowed: Set<String> = ["fruit.berry", "floral", "tea"]
        cache.save([
            "Elderflower": LearnedFlavorMapping(families: ["floral"], kind: "flavor", source: "user"),
            "Creamy": LearnedFlavorMapping(families: [], kind: "intensity", source: "llm"),
            "Invalid": LearnedFlavorMapping(families: ["not.a.family"], kind: "flavor", source: "llm"),
            "TooMany": LearnedFlavorMapping(families: ["floral", "tea", "fruit.berry"], kind: "flavor", source: "llm"),
        ], allowedFamilies: allowed)

        cache.save([
            "elderflower": LearnedFlavorMapping(families: ["tea"], kind: "flavor", source: "llm"),
        ], allowedFamilies: allowed)

        let loaded = cache.load(allowedFamilies: allowed)
        XCTAssertEqual(loaded["elderflower"]?.families, ["floral"])
        XCTAssertEqual(loaded["elderflower"]?.source, "user")
        XCTAssertEqual(loaded["creamy"]?.kind, "intensity")
        XCTAssertNil(loaded["invalid"])
        XCTAssertNil(loaded["toomany"])
    }

    func testPrecedenceKeepsBundledLexiconAboveConfirmedAliasSuppressedAndClassifier() throws {
        let profile = try BeanExplorerProfileResource.load()
        let scorer = try BeanExplorerScorer(profile: profile)
        let candidate = BeanExplorerScoreCandidate(
            id: "precedence-check",
            roaster: "Heart Roasters",
            name: "Precedence Lot",
            origin: "Ethiopia",
            process: "Washed",
            descriptors: ["蓝莓", "silky texture", "elderberry note", "truly unknown"],
            confirmedFlavorAliases: ["蓝莓": "floral"],
            classifiedFlavorFamilies: [
                "蓝莓": ["tea"],
                "elderberry note": ["fruit.berry"],
                "bogus": ["nonexistent.family"],
            ],
            suppressedIntensityNotes: ["silky texture"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ]
        )

        let result = try scorer.compare([candidate])
        let row = try XCTUnwrap(result.ranking.first)
        XCTAssertEqual(row.matchedFamilies, ["Berries"])
        XCTAssertEqual(row.unmatchedDescriptors, ["truly unknown"])
    }

    private func makeScanner() -> BagPhotoScanner {
        BagPhotoScanner(client: makeClient())
    }

    private func makeExplorerScanner() -> BeanExplorerPhotoScanner {
        BeanExplorerPhotoScanner(client: makeClient())
    }

    private func makeClient() -> ArkResponsesClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return ArkResponsesClient(
            session: session,
            credentialsLoader: {
                ArkCredentials(
                    apiKey: "test-key",
                    model: "test-model",
                    baseURL: URL(string: "https://example.test/api/v3")!
                )
            }
        )
    }

    private func makeOwnedClient() -> ArkResponsesClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return ArkResponsesClient(
            configuration: configuration,
            credentialsLoader: {
                ArkCredentials(
                    apiKey: "test-key",
                    model: "test-model",
                    baseURL: URL(string: "https://example.test/api/v3")!
                )
            }
        )
    }

    private func makeJPEG() throws -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 1))
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Data?

    func set(_ newValue: Data) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }

    func get() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class LockedStrings: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []

    func append(_ value: String) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func get() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

private func requestUserText(_ request: URLRequest) throws -> String {
    let body = try requestBody(request)
    let root = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    let input = try XCTUnwrap(root["input"] as? [[String: Any]])
    let user = try XCTUnwrap(input.last)
    let content = try XCTUnwrap(user["content"] as? [[String: Any]])
    let textPart = try XCTUnwrap(content.first { $0["type"] as? String == "input_text" })
    return try XCTUnwrap(textPart["text"] as? String)
}

private func arkTextResponse(
    request: URLRequest,
    object: [String: Any]
) throws -> (HTTPURLResponse, Data) {
    let normalizedData = try JSONSerialization.data(withJSONObject: object)
    let normalizedText = try XCTUnwrap(String(data: normalizedData, encoding: .utf8))
    let responseData = try JSONSerialization.data(
        withJSONObject: ["output_text": normalizedText]
    )
    return (
        HTTPURLResponse(
            url: try XCTUnwrap(request.url),
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!,
        responseData
    )
}

private func requestBody(_ request: URLRequest) throws -> Data {
    if let body = request.httpBody { return body }
    let stream = try XCTUnwrap(request.httpBodyStream)
    stream.open()
    defer { stream.close() }
    var body = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count < 0 { throw try XCTUnwrap(stream.streamError) }
        if count == 0 { break }
        body.append(buffer, count: count)
    }
    return body
}
