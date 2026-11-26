import CryptoKit
import Foundation
import XCTest
@testable import CoffeeJournalCore

final class BeanExplorerSessionTests: XCTestCase {
    func testExtractionContractBindsParserSource() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: repository.appendingPathComponent("Sources/CoffeeJournalCore/BeanExplorerExtraction.swift"))
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()

        XCTAssertEqual(digest, BeanExplorerExtractionContract.approvedParserSourceSHA256)
    }

    func testInterruptedPhotoResumesOnceAndAnEmptyAnswerDoesNotLoop() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        let request = try session.beginExtraction(
            sourceID: source.id,
            promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256
        )
        try session.cancelRequest(sourceID: source.id)
        XCTAssertEqual(session.sourcesToResumeAutomatically(liveSourceIDs: []), [source.id])
        XCTAssertEqual(session.sourcesToResumeAutomatically(liveSourceIDs: [source.id]), [])

        try session.markAutomaticResumeAttempted(sourceID: source.id)
        XCTAssertEqual(session.sourcesToResumeAutomatically(liveSourceIDs: []), [])

        // A second interruption, or the model finding no coffee, still waits for a tap.
        try session.cancelRequest(sourceID: source.id)
        XCTAssertEqual(session.sourcesToResumeAutomatically(liveSourceIDs: []), [])
        let resumed = try session.beginExtraction(
            sourceID: source.id,
            promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256
        )
        XCTAssertNotEqual(resumed.requestRevision, request.requestRevision)
        try session.commitExtraction(request: resumed, drafts: [], rejectedCount: 0)
        XCTAssertEqual(session.activeSource(id: source.id)?.requestState, .succeeded(validCount: 0))
        XCTAssertEqual(session.sourcesToResumeAutomatically(liveSourceIDs: []), [])
    }

    func testOnlyUnansweredPhotoStatesResumeAutomatically() throws {
        func makeSession(endingIn state: BeanExplorerSource.RequestState) throws -> (BeanExplorerSession, UUID) {
            var session = BeanExplorerSession()
            let source = try session.addImageSource()
            let begin = {
                try session.beginExtraction(
                    sourceID: source.id,
                    promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256
                )
            }
            switch state {
            case .idle:
                break
            case .uploading:
                try session.markUploading(sourceID: source.id)
            case .cancelled:
                try session.cancelRequest(sourceID: source.id)
            case .failed:
                let request = try begin()
                _ = session.failExtraction(request: request)
            case .succeeded(let validCount):
                let request = try begin()
                let drafts = Array(repeating: BeanExplorerCandidateDraft(name: "Lot"), count: validCount)
                try session.commitExtraction(request: request, drafts: drafts, rejectedCount: 0)
            case .partialSuccess(let validCount, let rejectedCount):
                let request = try begin()
                let drafts = Array(repeating: BeanExplorerCandidateDraft(name: "Lot"), count: validCount)
                try session.commitExtraction(request: request, drafts: drafts, rejectedCount: rejectedCount)
            }
            return (session, source.id)
        }
        let cases: [(BeanExplorerSource.RequestState, Bool)] = [
            (.idle, true),
            (.uploading, true),
            (.cancelled, true),
            (.failed, false),
            (.succeeded(validCount: 0), false),
            (.succeeded(validCount: 1), false),
            (.partialSuccess(validCount: 0, rejectedCount: 1), false),
            (.partialSuccess(validCount: 1, rejectedCount: 1), false),
        ]
        for (state, expected) in cases {
            let (session, sourceID) = try makeSession(endingIn: state)
            XCTAssertEqual(session.activeSource(id: sourceID)?.requestState, state)
            XCTAssertEqual(
                session.sourcesToResumeAutomatically(liveSourceIDs: []),
                expected ? [sourceID] : [],
                "\(state)"
            )
        }
    }

    func testResumeMarkSurvivesSavingAndOlderSnapshotsStillDecode() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        try session.cancelRequest(sourceID: source.id)
        let legacy = try JSONDecoder().decode(
            BeanExplorerSession.self,
            from: JSONEncoder().encode(session)
        )
        XCTAssertEqual(legacy.sourcesToResumeAutomatically(liveSourceIDs: []), [source.id])

        try session.markAutomaticResumeAttempted(sourceID: source.id)
        let saved = try JSONDecoder().decode(
            BeanExplorerSession.self,
            from: JSONEncoder().encode(session)
        )
        XCTAssertEqual(saved.sourcesToResumeAutomatically(liveSourceIDs: []), [])
    }

    func testSellerIntensityWordingIsArchivedAndKeptInOriginalWords() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        let request = try session.beginExtraction(
            sourceID: source.id,
            promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256
        )
        let notes = ["中低酸度咖啡", "甜黄姜", "非常甜", "中等酸度"]
        try session.commitExtraction(
            request: request,
            drafts: [BeanExplorerCandidateDraft(name: "Lot", flavorNotes: notes)],
            rejectedCount: 0
        )
        let draft = try XCTUnwrap(session.activeCandidates.first?.draft)
        XCTAssertEqual(draft.flavorNotes, notes)
        let archive = try XCTUnwrap(draft.sellerSensoryArchive)
        XCTAssertEqual(archive.acidity.map(\.rawValue), ["中低酸度咖啡", "中等酸度"])
        XCTAssertEqual(archive.acidity.map(\.normalizedValue), ["medium-low", "medium"])
        XCTAssertEqual(archive.additionalRawText, ["非常甜"])
    }

    func testMismatchedPromptLineageCannotBeginExtraction() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()

        XCTAssertThrowsError(
            try session.beginExtraction(sourceID: source.id, promptContractHash: "unapproved")
        ) { error in
            XCTAssertEqual(error as? BeanExplorerSessionError, .promptContractMismatch)
        }
        XCTAssertEqual(session.activeSource(id: source.id)?.requestState, .idle)
        XCTAssertTrue(session.activeCandidates.isEmpty)
    }

    func testMismatchedPromptLineageCannotCommitExtraction() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        let request = try session.beginExtraction(
            sourceID: source.id,
            promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256
        )
        let mismatchedRequest = BeanExplorerExtractionRequest(
            sourceID: request.sourceID,
            sourceRevision: request.sourceRevision,
            requestRevision: request.requestRevision,
            promptContractHash: "unapproved"
        )

        XCTAssertThrowsError(try session.commitExtraction(
            request: mismatchedRequest,
            drafts: [.init(roaster: "Injected", name: "Recommendation")],
            rejectedCount: 0
        )) { error in
            XCTAssertEqual(error as? BeanExplorerSessionError, .promptContractMismatch)
        }
        XCTAssertTrue(session.activeCandidates.isEmpty)
        XCTAssertEqual(session.activeSource(id: source.id)?.requestState, .uploading)
    }

    func testExtractionParserReturnsMultipleTemporaryCandidates() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [
            {
              "package_index": 1,
              "bounding_box": [0.1, 0.1, 0.8, 0.45],
              "coffee": {
                "roaster": "April",
                "name": "Volcan Azul",
                "origin": "Costa Rica",
                "farm": "Volcan Azul",
                "variety": "SL28",
                "process": "Washed",
                "flavor_notes": ["Nectarine"]
              },
              "evidence": {
                "roaster": "April",
                "name": "Volcan Azul",
                "origin": "Costa Rica",
                "farm": "Volcan Azul",
                "variety": "SL28",
                "process": "Washed"
              },
              "uncertain_fields": []
            },
            {
              "package_index": 2,
              "bounding_box": [0.1, 0.55, 0.8, 0.9],
              "coffee": {
                "roaster": "Manhattan",
                "name": "Diego Bermudez",
                "origin": "Colombia",
                "farm": null,
                "variety": null,
                "process": "Washed",
                "flavor_notes": []
              },
              "evidence": {
                "roaster": "Manhattan",
                "name": "Diego Bermudez",
                "origin": "Colombia",
                "farm": null,
                "variety": null,
                "process": "Washed"
              },
              "uncertain_fields": []
            }
          ],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertEqual(result.candidates.count, 2)
        XCTAssertEqual(result.candidates[0].roaster, "April")
        XCTAssertEqual(result.candidates[0].flavorNotes, ["Nectarine"])
        XCTAssertEqual(result.candidates[1].name, "Diego Bermudez")
        XCTAssertEqual(result.rejectedCount, 0)
    }

    func testExtractionV3ArchivesSellerSensoryWithoutAddingScoreFields() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v3",
          "packages": [{
            "package_index": 1,
            "bounding_box": null,
            "coffee": {
              "roaster": "SEY", "name": "Example", "origin": "Colombia", "farm": null,
              "variety": "Chiroso", "process": "Washed", "flavor_notes": ["Lemon"],
              "seller_sensory": {
                "roast_level": "浅烘",
                "body": ["奶油质感"],
                "finish": ["悠长余韵"],
                "acidity": ["鲜活明亮酸质"],
                "bitterness": [],
                "additional_raw_text": ["层次丰富"]
              }
            },
            "evidence": {"roaster": "SEY", "name": "Example", "origin": "Colombia", "variety": "Chiroso", "process": "Washed"},
            "uncertain_fields": []
          }],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 1)
        let archive = try XCTUnwrap(result.candidates.first?.sellerSensoryArchive)

        XCTAssertEqual(archive.roastLevel.first?.rawValue, "浅烘")
        XCTAssertEqual(archive.roastLevel.first?.normalizedValue, "light")
        XCTAssertEqual(archive.body.first?.rawValue, "奶油质感")
        XCTAssertEqual(archive.body.first?.normalizedValue, "creamy")
        XCTAssertNil(archive.acidity.first?.normalizedValue)
        XCTAssertEqual(archive.additionalRawText, ["层次丰富"])
        XCTAssertFalse(result.candidates[0].evidence.keys.contains("seller_sensory"))
        XCTAssertFalse(result.candidates[0].uncertainFields.contains("seller_sensory"))
    }

    func testMalformedSellerSensoryDoesNotInvalidateStandardExtraction() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v3",
          "packages": [{
            "package_index": 1,
            "bounding_box": null,
            "coffee": {
              "roaster": "SEY", "name": "Example", "origin": "Colombia", "farm": null,
              "variety": "Chiroso", "process": "Washed", "flavor_notes": ["Lemon"],
              "seller_sensory": "not-an-object"
            },
            "evidence": {"roaster": "SEY", "name": "Example", "origin": "Colombia", "variety": "Chiroso", "process": "Washed"},
            "uncertain_fields": []
          }],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 1)

        XCTAssertEqual(result.candidates.first?.name, "Example")
        XCTAssertNil(result.candidates.first?.sellerSensoryArchive)
        XCTAssertEqual(result.rejectedCount, 0)
    }

    func testExtractionParserKeepsValidPackagesAndCountsInvalidOnes() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [
            {
              "package_index": 1,
              "bounding_box": null,
              "coffee": {
                "roaster": "April",
                "name": null,
                "origin": null,
                "farm": null,
                "variety": null,
                "process": null,
                "flavor_notes": []
              },
              "evidence": {
                "roaster": "APRIL",
                "name": null,
                "origin": null,
                "farm": null,
                "variety": null,
                "process": null
              },
              "uncertain_fields": []
            },
            {
              "package_index": 2,
              "bounding_box": null,
              "coffee": {
                "roaster": null,
                "name": null,
                "origin": null,
                "farm": null,
                "variety": null,
                "process": null,
                "flavor_notes": []
              },
              "evidence": {
                "roaster": null,
                "name": null,
                "origin": null,
                "farm": null,
                "variety": null,
                "process": null
              },
              "uncertain_fields": []
            }
          ],
          "rejected_regions": [{"bounding_box": null, "reason": "too_unclear"}]
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertEqual(result.candidates.map(\.roaster), ["April"])
        XCTAssertEqual(result.rejectedCount, 1)
        XCTAssertEqual(result.rejectDetails.map(\.kind), [.modelRejectedRegion, .invalidPackage])
    }

    func testExtractionParserRejectsUnsupportedUncertaintyAndMissingEvidence() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [
            {
              "package_index": 1,
              "bounding_box": null,
              "coffee": {
                "roaster": "April",
                "name": null,
                "origin": null,
                "farm": null,
                "variety": null,
                "process": null,
                "flavor_notes": []
              },
              "evidence": {
                "roaster": null,
                "name": null,
                "origin": null,
                "farm": null,
                "variety": null,
                "process": null
              },
              "uncertain_fields": ["price"]
            }
          ],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertEqual(result.rejectedCount, 1)
    }

    func testManualCandidateGetsDeterministicSessionIdentity() throws {
        var session = BeanExplorerSession()

        let first = try session.addManualCandidate(.init(roaster: "April", name: "Volcan Azul"))
        let second = try session.addManualCandidate(.init(roaster: "Manhattan", name: "Diego Bermudez"))

        XCTAssertEqual(first.id, "candidate-001")
        XCTAssertEqual(first.rankOrdinal, 1)
        XCTAssertEqual(second.id, "candidate-002")
        XCTAssertEqual(second.rankOrdinal, 2)
        XCTAssertEqual(session.activeCandidates.count, 2)
        XCTAssertEqual(session.activeImageSourceCount, 0)
    }

    func testCandidateLimitRejectsOverflowWithoutCreatingSource() throws {
        var session = BeanExplorerSession()
        let limit = BeanExplorerSession.maximumCandidates
        for index in 1...limit {
            _ = try session.addManualCandidate(.init(roaster: "Roaster \(index)"))
        }

        XCTAssertThrowsError(try session.addManualCandidate(.init(roaster: "Overflow"))) { error in
            XCTAssertEqual(error as? BeanExplorerSessionError, .candidateLimitReached)
        }
        XCTAssertEqual(session.activeCandidates.count, limit)
        XCTAssertEqual(session.sources.count, limit)
    }

    func testCancellingUploadKeepsImageSlotUntilSourceIsRemoved() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        try session.markUploading(sourceID: source.id)

        try session.cancelRequest(sourceID: source.id)

        XCTAssertEqual(session.activeImageSourceCount, 1)
        XCTAssertEqual(session.activeSource(id: source.id)?.requestState, .cancelled)

        try session.removeSource(sourceID: source.id)

        XCTAssertEqual(session.activeImageSourceCount, 0)
        XCTAssertNil(session.activeSource(id: source.id))
        XCTAssertTrue(session.activeSources.isEmpty)
    }

    func testImageSourceLimitCountsOnlyActiveImages() throws {
        var session = BeanExplorerSession()
        var sources: [BeanExplorerSource] = []
        let limit = BeanExplorerSession.maximumImageSources
        for _ in 1...limit {
            sources.append(try session.addImageSource())
        }

        XCTAssertThrowsError(try session.addImageSource()) { error in
            XCTAssertEqual(error as? BeanExplorerSessionError, .imageSourceLimitReached)
        }

        try session.removeSource(sourceID: sources[0].id)
        _ = try session.addImageSource()
        XCTAssertEqual(session.activeImageSourceCount, limit)
    }

    func testRemovingManualSourceFreesCandidateSlotWithoutReusingIdentity() throws {
        var session = BeanExplorerSession()
        var candidates: [BeanExplorerCandidate] = []
        let limit = BeanExplorerSession.maximumCandidates
        for index in 1...limit {
            candidates.append(try session.addManualCandidate(.init(roaster: "Roaster \(index)")))
        }

        try session.removeSource(sourceID: candidates[0].sourceID)
        let replacement = try session.addManualCandidate(.init(roaster: "Replacement"))

        XCTAssertEqual(session.activeCandidates.count, limit)
        let expectedOrdinal = limit + 1
        XCTAssertEqual(replacement.id, String(format: "candidate-%03d", expectedOrdinal))
        XCTAssertEqual(replacement.rankOrdinal, expectedOrdinal)
    }

    func testStaleExtractionCannotCommitCandidates() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        let staleRequest = try session.beginExtraction(sourceID: source.id, promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256)
        let currentRequest = try session.beginExtraction(sourceID: source.id, promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256)

        XCTAssertThrowsError(
            try session.commitExtraction(
                request: staleRequest,
                drafts: [.init(roaster: "Stale", name: "Result")],
                rejectedCount: 0
            )
        ) { error in
            XCTAssertEqual(error as? BeanExplorerSessionError, .staleExtractionRequest)
        }
        try session.commitExtraction(
            request: currentRequest,
            drafts: [
                .init(roaster: "April", name: "Volcan Azul"),
                .init(roaster: "Manhattan", name: "Diego Bermudez")
            ],
            rejectedCount: 1
        )
        XCTAssertEqual(session.activeCandidates.map(\.id), ["candidate-001", "candidate-002"])
        XCTAssertEqual(session.activeSource(id: source.id)?.requestState, .partialSuccess(validCount: 2, rejectedCount: 1))
    }

    func testCancelledExtractionCannotCommitCandidates() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        let request = try session.beginExtraction(sourceID: source.id, promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256)

        try session.cancelRequest(sourceID: source.id)
        XCTAssertThrowsError(
            try session.commitExtraction(
                request: request,
                drafts: [.init(roaster: "Late response")],
                rejectedCount: 0
            )
        ) { error in
            XCTAssertEqual(error as? BeanExplorerSessionError, .staleExtractionRequest)
        }
        XCTAssertTrue(session.activeCandidates.isEmpty)
        XCTAssertEqual(session.activeSource(id: source.id)?.requestState, .cancelled)
    }

    func testFailedExtractionCannotCommitLateCandidates() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        let request = try session.beginExtraction(sourceID: source.id, promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256)

        XCTAssertTrue(session.failExtraction(request: request))
        XCTAssertThrowsError(
            try session.commitExtraction(
                request: request,
                drafts: [.init(roaster: "Late response")],
                rejectedCount: 0
            )
        ) { error in
            XCTAssertEqual(error as? BeanExplorerSessionError, .staleExtractionRequest)
        }
        XCTAssertEqual(session.activeSource(id: source.id)?.requestState, .failed)
    }

    func testUserCanEditTemporaryCandidate() throws {
        var session = BeanExplorerSession()
        let candidate = try session.addManualCandidate(.init(roaster: "Aprl", name: "Volcan"))

        try session.updateCandidate(
            id: candidate.id,
            draft: .init(roaster: "April", name: "Volcan Azul", origin: "Costa Rica")
        )
        XCTAssertEqual(session.activeCandidates.first?.draft.roaster, "April")
        XCTAssertEqual(session.activeCandidates.first?.draft.origin, "Costa Rica")
    }

    func testRemovingOneExtractedCandidateKeepsItsSourceAndSiblings() throws {
        var session = BeanExplorerSession()
        let source = try session.addImageSource()
        let request = try session.beginExtraction(sourceID: source.id, promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256)
        try session.commitExtraction(
            request: request,
            drafts: [.init(roaster: "April"), .init(roaster: "Manhattan")],
            rejectedCount: 0
        )

        try session.removeCandidate(id: "candidate-001")

        XCTAssertEqual(session.activeCandidates.map(\.draft.roaster), ["Manhattan"])
        XCTAssertNotNil(session.activeSource(id: source.id))
    }

    func testExtractionParserTreatsDuplicatePackageIndexesAsPackageRejects() throws {
        let package = """
        {
          "package_index": 1,
          "bounding_box": null,
          "coffee": {
            "roaster": "April", "name": null, "origin": null, "farm": null,
            "variety": null, "process": null, "flavor_notes": []
          },
          "evidence": {
            "roaster": "April", "name": null, "origin": null, "farm": null,
            "variety": null, "process": null
          },
          "uncertain_fields": []
        }
        """
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [\(package), \(package)],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertEqual(result.rejectedCount, 1)
        XCTAssertEqual(result.rejectDetails.last?.kind, .duplicatePackageIndex)
    }

    func testExtractionParserIgnoresUnknownEnvelopeFields() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [],
          "rejected_regions": [],
          "recommendation": "Buy the first one"
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertEqual(result.rejectedCount, 0)
    }

    func testExtractionParserIgnoresUnknownNestedCoffeeFieldsWithoutPromotingThem() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [{
            "package_index": 1,
            "bounding_box": null,
            "coffee": {
              "roaster": "April", "name": null, "origin": null, "farm": null,
              "variety": null, "process": null, "flavor_notes": [],
              "recommendation": "buy"
            },
            "evidence": {
              "roaster": "April", "name": null, "origin": null, "farm": null,
              "variety": null, "process": null
            },
            "uncertain_fields": []
          }],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertEqual(result.candidates.map(\.roaster), ["April"])
        XCTAssertFalse(result.candidates[0].evidence.keys.contains("recommendation"))
    }

    func testExtractionParserKeepsUnknownRejectedRegionReasonDiagnosticOnly() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [],
          "rejected_regions": [{"bounding_box": null, "reason": "buy_this_one"}]
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertEqual(result.rejectedCount, 0)
        XCTAssertEqual(result.rejectDetails.first?.kind, .invalidRejectedRegion)
    }

    func testExtractionParserRetainsFarmsAndDropsOriginOrRoasterDuplicates() throws {
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [
            {
              "package_index": 1,
              "coffee": {"roaster": "Savage", "farm": "黛博拉"},
              "evidence": {"roaster": "Savage", "farm": "黛博拉"},
              "uncertain_fields": []
            },
            {
              "package_index": 2,
              "coffee": {"roaster": "April", "farm": "Gesha Village"},
              "evidence": {"roaster": "April", "farm": "Gesha Village"},
              "uncertain_fields": []
            },
            {
              "package_index": 3,
              "coffee": {"roaster": "Prodigal", "farm": "Cerro Azul"},
              "evidence": {"roaster": "Prodigal", "farm": "Cerro Azul"},
              "uncertain_fields": []
            },
            {
              "package_index": 4,
              "coffee": {"roaster": "Apartment", "farm": "Juan Herrera"},
              "evidence": {"roaster": "Apartment", "farm": "Farm: Juan Herrera"},
              "uncertain_fields": []
            },
            {
              "package_index": 5,
              "coffee": {"roaster": "Heart", "origin": "Ethiopia", "farm": "Ethiopia"},
              "evidence": {"roaster": "Heart", "origin": "Ethiopia", "farm": "Ethiopia"},
              "uncertain_fields": []
            },
            {
              "package_index": 6,
              "coffee": {"roaster": "Savage", "origin": "Panama", "farm": "Savage"},
              "evidence": {"roaster": "Savage", "origin": "Panama", "farm": "Savage"},
              "uncertain_fields": []
            },
            {
              "package_index": 7,
              "coffee": {"roaster": "Heart", "origin": "Ethiopia", "farm": "Danche, Gedeb"},
              "evidence": {"roaster": "Heart", "origin": "Ethiopia", "farm": "Danche, Gedeb"},
              "uncertain_fields": []
            }
          ],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 12)

        XCTAssertEqual(
            result.candidates.map(\.farm),
            ["黛博拉", "Gesha Village", "Cerro Azul", "Juan Herrera", "", "", "Danche, Gedeb"]
        )
        XCTAssertNil(result.candidates[4].evidence["farm"])
        XCTAssertNil(result.candidates[5].evidence["farm"])
    }

    func testExtractionParserSoftensUncertainConflictAndFlavorNoteNoise() throws {
        let manyNotes = (1...14).map { "note\($0)" }
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v3",
          "packages": [{
            "package_index": 1,
            "coffee": {
              "roaster": "Heart",
              "name": "Danche",
              "origin": "Ethiopia",
              "process": "Washed",
              "flavor_notes": ["", "   ", \(manyNotes.map { "\"\($0)\"" }.joined(separator: ", "))]
            },
            "evidence": {"roaster": "Heart", "name": "Danche", "origin": "Ethiopia", "process": "Washed"},
            "uncertain_fields": ["origin"]
          }],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 4)

        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertEqual(result.rejectedCount, 0)
        XCTAssertEqual(result.candidates[0].origin, "")
        XCTAssertEqual(result.candidates[0].uncertainFields, ["origin"])
        XCTAssertEqual(result.candidates[0].flavorNotes, Array(manyNotes.prefix(12)))
    }

    func testExtractionParserAcceptsFencedJSONWithPreamble() throws {
        let json = """
        Here is the extraction:
        ```json
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [{
            "package_index": 1,
            "bounding_box": null,
            "coffee": {
              "roaster": "SEY", "name": "Mate Matiwos Keramo", "origin": "Ethiopia", "farm": null,
              "variety": "74158", "process": "Honey", "flavor_notes": ["Berries", "Bergamot"]
            },
            "evidence": {
              "roaster": "SEY", "name": "Mate Matiwos Keramo", "origin": "Ethiopia", "farm": null,
              "variety": "74158", "process": "Honey"
            },
            "uncertain_fields": []
          }],
          "rejected_regions": []
        }
        ```
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertEqual(result.candidates[0].name, "Mate Matiwos Keramo")
        XCTAssertEqual(result.rejectedCount, 0)
    }

    func testExtractionParserCapsValuesAtUnicodeScalarBoundary() throws {
        let longValue = String(repeating: "e\u{301}", count: 80) + "x"
        let json = """
        {
          "schema_version": "bean-explorer-extraction-v2",
          "packages": [{
            "package_index": 1,
            "bounding_box": null,
            "coffee": {
              "roaster": "\(longValue)", "name": null, "origin": null, "farm": null,
              "variety": null, "process": null, "flavor_notes": []
            },
            "evidence": {
              "roaster": "\(longValue)", "name": null, "origin": null, "farm": null,
              "variety": null, "process": null
            },
            "uncertain_fields": []
          }],
          "rejected_regions": []
        }
        """

        let result = try BeanExplorerExtractionParser().parse(json, remainingCapacity: 8)

        XCTAssertEqual(result.candidates[0].roaster.unicodeScalars.count, 160)
        XCTAssertFalse(result.candidates[0].roaster.hasSuffix("x"))
    }

    func testExtractionParserFailsClosedForSyntacticallyInvalidAndEmptyJSON() {
        for value in ["", "{not-json", "[]"] {
            XCTAssertThrowsError(try BeanExplorerExtractionParser().parse(value, remainingCapacity: 8)) { error in
                XCTAssertEqual(error as? BeanExplorerExtractionError, .invalidEnvelope)
            }
        }
    }
}
