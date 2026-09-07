import Foundation
import UIKit
import XCTest
import CoffeeJournalCore
@testable import Coffee_Journal

@MainActor
final class BagPhotoScannerTests: XCTestCase {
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
        XCTAssertNil(root["thinking"])
        let input = try XCTUnwrap(root["input"] as? [[String: Any]])
        let user = try XCTUnwrap(input.last)
        let content = try XCTUnwrap(user["content"] as? [[String: Any]])
        let imagePart = try XCTUnwrap(content.first { $0["type"] as? String == "input_image" })
        XCTAssertEqual(imagePart["detail"] as? String, "auto")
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

    func testNormalizerClassifiesTransportFailureAsNormalizationError() async throws {
        MockURLProtocol.handler = { _ in
            throw URLError(.timedOut)
        }
        let profile = try BeanExplorerProfileResource.load()
        let normalizer = CoffeeDescriptorNormalizer(
            client: makeClient(),
            profile: profile,
            maxRetries: 1
        )

        do {
            _ = try await normalizer.normalize(
                descriptors: ["Berries"],
                origin: "Ethiopia",
                process: "Washed"
            )
            XCTFail("Expected normalization to fail")
        } catch {
            XCTAssertTrue(
                error is CoffeeDescriptorNormalizerError,
                "Transport errors must stay attributed to normalization, got \(type(of: error))"
            )
        }
    }

    func testNormalizerRetriesTransientTransportFailure() async throws {
        let attempts = LockedCounter()
        MockURLProtocol.handler = { request in
            if attempts.increment() == 1 {
                throw URLError(.networkConnectionLost)
            }
            let normalized = """
            {
              "flavor_families": ["fruit.berry"],
              "origin": "Ethiopia",
              "process": "Washed",
              "descriptor_terms_kept_for_display": ["Berries"]
            }
            """
            let responseData = try JSONSerialization.data(
                withJSONObject: ["output_text": normalized]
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
        let profile = try BeanExplorerProfileResource.load()
        let result = try await CoffeeDescriptorNormalizer(
            client: makeOwnedClient(),
            profile: profile,
            maxRetries: 2
        ).normalize(
            descriptors: ["Berries"],
            origin: "Ethiopia",
            process: "Washed"
        )

        XCTAssertEqual(attempts.get(), 2)
        XCTAssertEqual(result.flavorFamilies, ["fruit.berry"])
    }

    func testNormalizerBatchesElevenCandidatesIntoOneRequest() async throws {
        let attempts = LockedCounter()
        let prompts = LockedStrings()
        let capturedBody = LockedData()
        let items: [[String: Any]] = (0..<11).map { index in
            [
                "candidate_index": index,
                "flavor_families": ["fruit.berry"],
                "origin": "Ethiopia",
                "process": "Washed",
                "descriptor_terms_kept_for_display": ["Berries"],
            ]
        }
        let batchJSON = try JSONSerialization.data(withJSONObject: ["items": items])
        let batchText = try XCTUnwrap(String(data: batchJSON, encoding: .utf8))
        let responseData = try JSONSerialization.data(
            withJSONObject: ["output_text": batchText]
        )
        MockURLProtocol.handler = { request in
            _ = attempts.increment()
            capturedBody.set(try requestBody(request))
            prompts.append(try requestUserText(request))
            guard let url = request.url else { throw URLError(.badURL) }
            return (
                HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!,
                responseData
            )
        }
        let profile = try BeanExplorerProfileResource.load()
        let inputs = (0..<11).map {
            CoffeeDescriptorNormalizationInput(
                candidateIndex: $0,
                descriptors: ["Berries"],
                origin: "Ethiopia",
                process: "Washed"
            )
        }

        let result = try await CoffeeDescriptorNormalizer(
            client: makeOwnedClient(),
            profile: profile,
            maxRetries: 2
        ).normalizeBatch(inputs)

        XCTAssertEqual(attempts.get(), 1)
        XCTAssertEqual(result.requestCount, 1)
        XCTAssertEqual(result.valuesByCandidateIndex.count, 11)
        XCTAssertTrue(result.failedCandidateIndexes.isEmpty)
        let capturedPrompts = prompts.get()
        XCTAssertEqual(capturedPrompts.count, 1)
        let userText = try XCTUnwrap(capturedPrompts.first)
        for index in 0..<11 {
            XCTAssertTrue(userText.contains(#""candidate_index":\#(index)"#))
        }
        let body = try XCTUnwrap(capturedBody.get())
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let thinking = try XCTUnwrap(root["thinking"] as? [String: Any])
        XCTAssertEqual(thinking["type"] as? String, "disabled")
    }

    func testNormalizerRetriesOnlyInvalidBatchItems() async throws {
        let attempts = LockedCounter()
        let prompts = LockedStrings()
        MockURLProtocol.handler = { request in
            let attempt = attempts.increment()
            let userText = try requestUserText(request)
            prompts.append(userText)
            if attempt == 1 {
                let items: [[String: Any]] = [
                    [
                        "candidate_index": 0,
                        "flavor_families": ["fruit.berry"],
                        "origin": "Ethiopia",
                        "process": "Washed",
                        "descriptor_terms_kept_for_display": ["Berries"],
                    ],
                    [
                        "candidate_index": 1,
                        "flavor_families": ["invented.family"],
                        "origin": "Peru",
                        "process": "Washed",
                        "descriptor_terms_kept_for_display": ["Tropical fruit"],
                    ],
                ]
                return try arkTextResponse(request: request, object: ["items": items])
            }
            let corrected: [[String: Any]] = [[
                "candidate_index": 1,
                "flavor_families": ["fruit.tropical"],
                "origin": "Peru",
                "process": "Washed",
                "descriptor_terms_kept_for_display": ["Tropical fruit"],
            ]]
            return try arkTextResponse(request: request, object: ["items": corrected])
        }
        let profile = try BeanExplorerProfileResource.load()
        let inputs = [
            CoffeeDescriptorNormalizationInput(
                candidateIndex: 0,
                descriptors: ["Berries"],
                origin: "Ethiopia",
                process: "Washed"
            ),
            CoffeeDescriptorNormalizationInput(
                candidateIndex: 1,
                descriptors: ["Tropical fruit"],
                origin: "Peru",
                process: "Washed"
            ),
        ]

        let result = try await CoffeeDescriptorNormalizer(
            client: makeOwnedClient(),
            profile: profile,
            maxRetries: 2
        ).normalizeBatch(inputs)

        XCTAssertEqual(attempts.get(), 2)
        XCTAssertEqual(result.requestCount, 2)
        XCTAssertEqual(result.valuesByCandidateIndex.count, 2)
        XCTAssertTrue(result.failedCandidateIndexes.isEmpty)
        let capturedPrompts = prompts.get()
        XCTAssertEqual(capturedPrompts.count, 2)
        XCTAssertFalse(capturedPrompts[1].contains(#""candidate_index":0"#))
        XCTAssertTrue(capturedPrompts[1].contains(#""candidate_index":1"#))
    }

    func testNormalizerRejectsDuplicateAndMissingBatchIndexes() async throws {
        MockURLProtocol.handler = { request in
            let duplicate: [String: Any] = [
                "candidate_index": 0,
                "flavor_families": ["fruit.berry"],
                "origin": "Ethiopia",
                "process": "Washed",
                "descriptor_terms_kept_for_display": ["Berries"],
            ]
            return try arkTextResponse(
                request: request,
                object: ["items": [duplicate, duplicate]]
            )
        }
        let profile = try BeanExplorerProfileResource.load()
        let result = try await CoffeeDescriptorNormalizer(
            client: makeClient(),
            profile: profile,
            maxRetries: 1
        ).normalizeBatch([
            .init(
                candidateIndex: 0,
                descriptors: ["Berries"],
                origin: "Ethiopia",
                process: "Washed"
            ),
            .init(
                candidateIndex: 1,
                descriptors: ["Citrus"],
                origin: "Colombia",
                process: "Washed"
            ),
        ])

        XCTAssertTrue(result.valuesByCandidateIndex.isEmpty)
        XCTAssertEqual(result.failedCandidateIndexes, [0, 1])
        XCTAssertEqual(result.requestCount, 1)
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
