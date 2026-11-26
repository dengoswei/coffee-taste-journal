import CryptoKit
import Foundation
import XCTest
import CoffeeJournalCore
import SwiftUI
import UIKit
@testable import Coffee_Journal

final class BeanExplorerProfileResourceTests: XCTestCase {
    @MainActor
    func testPersistedDiscoverViewRestoresPhotosAndFinishesRanking() async throws {
        guard let restored = BeanExplorerPersistence.load(),
              !restored.images.isEmpty,
              restored.session.activeSources.allSatisfy({
                  BeanExplorerWorkScheduling.isSuccessfullyReadExtractionState($0.requestState)
              }) else {
            throw XCTSkip("No settled photo session for the on-device Discover workflow check.")
        }
        let scorer = try BeanExplorerScorer(profile: BeanExplorerProfileResource.load())
        let inputs = restored.session.activeCandidates.map(BeanExplorerCandidateReview.scoreCandidate)
        guard inputs.filter({ scorer.exclusionReason($0) == nil }).count >= 2 else {
            throw XCTSkip("The cached session has fewer than two eligible candidates.")
        }
        let expected = try scorer.compare(inputs)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousWindow = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: BeanExplorerView())
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            previousWindow?.makeKeyAndVisible()
        }

        // Exercise the actual view's restore -> match -> rank -> persist path.
        // A five-second budget is ample for this entirely offline operation.
        var completed: BeanExplorerPersistence.RestoredState?
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(250))
            if let state = BeanExplorerPersistence.load(), state.rankingComplete {
                completed = state
                break
            }
        }
        let state = try XCTUnwrap(completed, "Discover did not finish offline ranking within five seconds.")
        XCTAssertEqual(state.session, restored.session)
        XCTAssertEqual(state.images.map(\.id), restored.images.map(\.id))
        XCTAssertEqual(state.comparison, expected)
        XCTAssertEqual(state.rankingSignature, BeanExplorerPersistence.rankingSignature(for: restored.session))
    }

    func testPersistedDiscoverExtractionCanBeRerankedWithoutChangingItsSources() throws {
        guard let restored = BeanExplorerPersistence.load() else {
            throw XCTSkip("No persisted Discover session on this test device.")
        }
        let scorer = try BeanExplorerScorer(profile: BeanExplorerProfileResource.load())
        let inputs = restored.session.activeCandidates.map(BeanExplorerCandidateReview.scoreCandidate)
        guard inputs.filter({ scorer.exclusionReason($0) == nil }).count >= 2 else {
            throw XCTSkip("The cached session has fewer than two eligible candidates.")
        }
        let sources = restored.session.sources
        let candidates = restored.session.candidates
        let result = try scorer.compare(inputs)
        XCTAssertGreaterThanOrEqual(result.ranking.count, 2)
        XCTAssertEqual(restored.session.sources, sources)
        XCTAssertEqual(restored.session.candidates, candidates)
        XCTAssertEqual(Set(restored.images.map(\.id)), Set(restored.session.activeSources.filter { $0.kind == .image }.map(\.id)))
        let missingOriginIDs = Set(inputs.filter {
            $0.origin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !$0.isMultiOriginBlend && scorer.exclusionReason($0) == nil
        }.map(\.id))
        XCTAssertEqual(Set(result.ranking.filter { $0.missingInputs == ["origin"] }.map(\.id)), missingOriginIDs)
    }

    func testDiscoverScoresAnExplicitPourOverBlendWithoutAskingForASingleOrigin() throws {
        let scorer = try BeanExplorerScorer(profile: BeanExplorerProfileResource.load())
        let blend = BeanExplorerCandidate(
            id: "alpenglow", rankOrdinal: 1, sourceID: UUID(),
            draft: .init(
                roaster: "Prodigal Coffee", name: "秋季限定拼配 Alpenglow", process: "水洗",
                flavorNotes: ["菠萝", "橙肉", "蔓越莓"], uncertainFields: ["origin"]
            ),
            fieldProvenance: ["process": .extracted, "flavor_notes": .extracted]
        )
        let result = try scorer.compare([BeanExplorerCandidateReview.scoreCandidate(blend)])
        let score = try XCTUnwrap(result.ranking.first)
        XCTAssertEqual(score.fit, 68.3)
        XCTAssertEqual(score.novelty, 0.0)
        XCTAssertTrue((score.unmatchedDescriptors ?? []).isEmpty)
        XCTAssertNil(score.missingInputs)
        XCTAssertFalse(score.recommendationReason(frontier: false).contains("Origin is missing"))
        XCTAssertTrue(BeanExplorerCandidateReview.items(for: [blend], scorer: scorer).isEmpty)
        XCTAssertEqual(blend.draft.origin, "")
    }

    func testValidatedFlavorSuggestionAutomaticallyAffectsRankingAndSurvivesRestore() throws {
        let profile = try BeanExplorerProfileResource.load()
        let scorer = try BeanExplorerScorer(profile: profile)
        let normalizer = CoffeeDescriptorNormalizer(profile: profile)
        var session = BeanExplorerSession()
        let candidate = try session.addManualCandidate(.init(
            name: "Fixture", process: "Washed", flavorNotes: ["pineapple", "紫罗兰"]
        ))
        func score() throws -> BeanExplorerScore {
            let inputs = session.activeCandidates.map(BeanExplorerCandidateReview.scoreCandidate)
            return try scorer.compare(inputs).bestSupportedMatch
        }
        let baseline = try score()
        let signature = BeanExplorerPersistence.rankingSignature(for: session)
        let notes = ["紫罗兰", "非常甜", "柠檬草", "未知词", "歧义", "重复"]
        let response = """
        {"items":[{"index":0,"canonical":"floral"},{"index":1,"canonical":"orange"},
        {"index":2,"canonical":"lemon"},{"index":3,"canonical":"distant orange"},
        {"index":4,"canonical":null},{"index":5,"canonical":"orange"},
        {"index":5,"canonical":"floral"},{"index":9,"canonical":"orange"}]}
        """
        let suggestions = try normalizer.validatedFlavorAliases(from: response, notes: notes)
        XCTAssertEqual(suggestions, ["紫罗兰": "floral", "非常甜": "", "柠檬草": "", "未知词": "", "歧义": ""])
        session.adoptFlavorSuggestions(suggestions)
        let accepted = try score()
        XCTAssertNotEqual(accepted.fit, baseline.fit)
        XCTAssertTrue((accepted.unmatchedDescriptors ?? []).isEmpty)
        XCTAssertNotEqual(BeanExplorerPersistence.rankingSignature(for: session), signature)

        session = try JSONDecoder().decode(BeanExplorerSession.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(try score(), accepted)
        XCTAssertEqual(session.activeCandidates.first?.draft.flavorNotes, ["pineapple", "紫罗兰"])
        XCTAssertEqual(session.suggestedFlavorAliases, ["紫罗兰": "floral"])
        XCTAssertEqual(session.activeCandidates.first?.modelFlavorAliases, ["紫罗兰": "floral"])
        XCTAssertNil(session.activeCandidates.first?.confirmedFlavorAliases)
        XCTAssertEqual(FlavorNoteTranslation.canonical("橙肉"), "orange")
        XCTAssertEqual(scorer.suggestedFlavorFamily(for: "柠檬草", canonical: "lemongrass"), "Spice & herbs")
        XCTAssertNil(scorer.suggestedFlavorFamily(for: "柠檬草", canonical: "lemon"))

        var invalidated = session
        invalidated.discardFlavorSuggestions()
        XCTAssertNil(invalidated.activeCandidates.first?.modelFlavorAliases)
        XCTAssertEqual(invalidated.activeCandidates.first?.draft, candidate.draft)

        var revised = candidate.draft
        revised.flavorNotes = ["pineapple"]
        try session.updateCandidate(id: candidate.id, draft: revised)
        XCTAssertTrue(session.activeCandidates.first?.appliedFlavorAliases.isEmpty == true)
    }

    func testDiscoverRanksAllFourMissingOriginsAndKeepsTheInformationWarning() throws {
        let scorer = try BeanExplorerScorer(profile: BeanExplorerProfileResource.load())
        var session = BeanExplorerSession()
        for process in ["暗房干燥水洗", "暗房冷发酵日晒", "暗房冷发酵水洗", "传统日晒"] {
            let source = try session.addImageSource()
            let request = try session.beginExtraction(
                sourceID: source.id, promptContractHash: BeanExplorerExtractionContract.approvedPromptSHA256
            )
            try session.commitExtraction(request: request, drafts: [.init(
                name: "Gesha set",
                process: process,
                flavorNotes: ["白桃", "柠檬"],
                evidence: ["name": "Gesha set", "process": process, "flavor_note_1": "白桃", "flavor_note_2": "柠檬"],
                uncertainFields: ["origin"]
            )], rejectedCount: 0)
        }

        // Restore the failed session as on a later Discover visit.
        session = try JSONDecoder().decode(BeanExplorerSession.self, from: JSONEncoder().encode(session))

        let candidates = session.activeCandidates.map(BeanExplorerCandidateReview.scoreCandidate)
        let incompleteRanking = try scorer.compare(candidates)
        XCTAssertEqual(incompleteRanking.ranking.count, 4)
        XCTAssertTrue(incompleteRanking.excluded.isEmpty)
        XCTAssertTrue(incompleteRanking.ranking.allSatisfy { $0.missingInputs == ["origin"] })
        let issues = BeanExplorerCandidateReview.items(for: session.activeCandidates, scorer: scorer)
        XCTAssertEqual(issues.count, 4)
        XCTAssertTrue(issues.allSatisfy { $0.issue.contains("Origin is missing; its contribution to Fit and Novelty is 0.") })
        XCTAssertEqual(session.activeCandidates.map(\.draft.origin), ["", "", "", ""])

        let sourcesBefore = session.sources
        let signatureBefore = BeanExplorerPersistence.rankingSignature(for: session)
        for candidate in session.activeCandidates {
            var reviewed = candidate.draft
            // A user-provided value for the test, never an inferred estate origin.
            reviewed.origin = "Panama"
            try session.updateCandidate(id: candidate.id, draft: reviewed, reviewedFields: ["origin", "process", "flavor_notes"])
        }

        XCTAssertEqual(session.sources, sourcesBefore)
        XCTAssertNotEqual(BeanExplorerPersistence.rankingSignature(for: session), signatureBefore)
        XCTAssertTrue(BeanExplorerCandidateReview.items(for: session.activeCandidates, scorer: scorer).isEmpty)
        let result = try scorer.compare(session.activeCandidates.map(BeanExplorerCandidateReview.scoreCandidate))
        XCTAssertEqual(result.ranking.count, 4)
        XCTAssertTrue(result.excluded.isEmpty)
        XCTAssertTrue(session.activeCandidates.allSatisfy { $0.fieldProvenance["origin"] == .userEntered })
    }

    func testDiscoverReviewUsesTheSameProvisionalEligibilityAsRanking() throws {
        let scorer = try BeanExplorerScorer(profile: BeanExplorerProfileResource.load())
        let candidate = BeanExplorerCandidate(
            id: "extracted", rankOrdinal: 1, sourceID: UUID(),
            draft: .init(origin: "Ethiopia", process: "Washed", flavorNotes: ["lemon"], uncertainFields: ["roaster"]),
            fieldProvenance: ["origin": .extracted, "process": .extracted, "flavor_notes": .extracted]
        )
        XCTAssertTrue(BeanExplorerCandidateReview.items(for: [candidate], scorer: scorer).isEmpty)
        XCTAssertEqual(try scorer.compare([BeanExplorerCandidateReview.scoreCandidate(candidate)]).ranking.count, 1)
    }

    func testDiscoverReviewCanConfirmUnchangedUncertainFieldsWithoutClearingEmptyOnes() throws {
        var session = BeanExplorerSession()
        let candidate = try session.addManualCandidate(.init(
            origin: "Ethiopia", process: "Washed", flavorNotes: ["lemon"],
            uncertainFields: ["origin", "process", "farm"]
        ))
        try session.updateCandidate(
            id: candidate.id, draft: candidate.draft,
            reviewedFields: ["origin", "process", "farm", "unsupported"]
        )
        let reviewed = try XCTUnwrap(session.activeCandidates.first)
        XCTAssertEqual(reviewed.draft.uncertainFields, ["farm"])
        XCTAssertEqual(reviewed.fieldProvenance["origin"], .userEntered)
        XCTAssertNil(reviewed.fieldProvenance["farm"])
        XCTAssertNil(reviewed.fieldProvenance["unsupported"])
    }

    func testTasteMemoryLedgerGroupsNewestMonthFirstAndKeepsRowsNewestFirst() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let coffeeID = UUID()
        let septemberEarlier = BrewLog(
            coffeeID: coffeeID,
            date: Date(timeIntervalSince1970: 1_788_739_200),
            tastingNote: "Earlier"
        )
        let septemberLater = BrewLog(
            coffeeID: coffeeID,
            date: Date(timeIntervalSince1970: 1_788_825_600),
            tastingNote: "Later"
        )
        let august = BrewLog(
            coffeeID: coffeeID,
            date: Date(timeIntervalSince1970: 1_786_060_800),
            tastingNote: "August"
        )

        let groups = TasteMemoryLedgerPresentation.monthGroups(
            for: [septemberEarlier, august, septemberLater],
            calendar: calendar
        )

        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].monthName, "September")
        XCTAssertEqual(groups[0].logs.map(\.id), [septemberLater.id, septemberEarlier.id])
        XCTAssertEqual(groups[1].monthName, "August")
    }

    func testTasteMemoryLedgerPresentsOptionalTasteAndBrewMetadata() {
        let coffeeID = UUID()
        let untasted = BrewLog(
            coffeeID: coffeeID,
            tastingNote: "",
            gramsUsed: 15,
            details: BrewDetails(
                method: .oreaV4,
                doseGrams: 15,
                waterToCoffeeRatio: 15
            )
        )
        let tasted = BrewLog(
            coffeeID: coffeeID,
            verdict: .loved,
            tastingNote: "Blackberry brightness"
        )

        XCTAssertEqual(TasteMemoryLedgerPresentation.noteText(for: untasted), "Add tasting note")
        XCTAssertEqual(TasteMemoryLedgerPresentation.metadataText(for: untasted), "15g · OREA V4 · 1:15")
        XCTAssertEqual(TasteMemoryLedgerPresentation.noteText(for: tasted), "Blackberry brightness")
    }

    func testEditingLogNeverFallsBackToABagForADifferentCoffee() {
        let loggedCoffeeID = UUID()
        let unrelatedCoffeeID = UUID()
        let staleBagID = UUID()
        let matchingBagID = UUID()
        let log = BrewLog(
            coffeeID: loggedCoffeeID,
            bagID: staleBagID,
            tastingNote: ""
        )
        let staleBag = CoffeeBag(
            id: staleBagID,
            coffeeID: unrelatedCoffeeID,
            totalGrams: 250,
            remainingGrams: 200
        )
        let matchingBag = CoffeeBag(
            id: matchingBagID,
            coffeeID: loggedCoffeeID,
            totalGrams: 250,
            remainingGrams: 150
        )

        XCTAssertEqual(
            LogCupEditingSelection.matchingBagID(for: log, in: [staleBag, matchingBag]),
            matchingBagID
        )
        XCTAssertNil(LogCupEditingSelection.matchingBagID(for: log, in: [staleBag]))
    }

    func testQuickLogLaunchKeepsTheTappedBagAsSheetIdentity() {
        let previouslySelectedBagID = UUID()
        let tappedBagID = UUID()

        let launch = QuickLogLaunch(bagID: tappedBagID)

        XCTAssertEqual(launch.id, tappedBagID)
        XCTAssertEqual(launch.bagID, tappedBagID)
        XCTAssertNotEqual(launch.bagID, previouslySelectedBagID)
    }

    func testLogCupUsesManualControlsOnlyWithoutConnectedOrCompletedMavo() {
        XCTAssertEqual(
            LogCupBrewInputPresentation.resolve(
                isMavoConnected: false,
                hasCompletedMavoCapture: false
            ),
            .manual
        )
        XCTAssertEqual(
            LogCupBrewInputPresentation.resolve(
                isMavoConnected: true,
                hasCompletedMavoCapture: false
            ),
            .mavoWaiting
        )
        XCTAssertEqual(
            LogCupBrewInputPresentation.resolve(
                isMavoConnected: false,
                hasCompletedMavoCapture: true
            ),
            .mavoCompleted
        )
        XCTAssertEqual(
            LogCupBrewInputPresentation.resolve(
                isMavoConnected: false,
                hasCompletedMavoCapture: false,
                hasCompletedLiveMavoCapture: true
            ),
            .mavoCompleted
        )
    }

    @MainActor
    func testMavoDiscoveryAcceptsExactNameWhenAdvertisementHasNoServices() {
        XCTAssertTrue(
            MavoBluetoothManager.isCandidate(
                advertisedName: "MAVO LUMICURVE",
                advertisedServiceUUIDs: []
            )
        )
        XCTAssertFalse(
            MavoBluetoothManager.isCandidate(
                advertisedName: "Other Scale",
                advertisedServiceUUIDs: ["FFF0"]
            )
        )
    }

    @MainActor
    func testMavoStatusStaysRedUntilValidatedBrewDataIsReady() {
        XCTAssertEqual(
            MavoStatusTone.resolve(
                phase: .connected,
                hasCompletedCapture: false,
                hasValidatedLiveBrew: false
            ),
            .red
        )
        XCTAssertEqual(
            MavoStatusTone.resolve(
                phase: .connected,
                hasCompletedCapture: false,
                hasValidatedLiveBrew: true
            ),
            .green
        )
        XCTAssertEqual(
            MavoStatusTone.resolve(
                phase: .connecting,
                hasCompletedCapture: false,
                hasValidatedLiveBrew: false
            ),
            .red
        )

        let redPhases: [MavoBluetoothManager.Phase] = [
            .idle,
            .bluetoothUnavailable,
            .permissionDenied,
            .searching,
            .connecting,
            .multipleDevices,
            .unavailable,
            .failed("test")
        ]
        for phase in redPhases {
            XCTAssertEqual(
                MavoStatusTone.resolve(
                    phase: phase,
                    hasCompletedCapture: false,
                    hasValidatedLiveBrew: false
                ),
                .red
            )
        }
    }

    func testMavoConnectionGenerationAllowsExactlyThreeAttempts() {
        var budget = MavoConnectionAttemptBudget()

        budget.startFreshGeneration()

        XCTAssertEqual(budget.beginAttempt(), 1)
        XCTAssertEqual(budget.beginAttempt(), 2)
        XCTAssertEqual(budget.beginAttempt(), 3)
        XCTAssertNil(budget.beginAttempt())
        XCTAssertEqual(budget.remainingAttempts, 0)
    }

    func testMavoRedTapStartsFreshBudgetOnlyAfterCurrentGenerationStops() {
        var budget = MavoConnectionAttemptBudget()
        budget.startFreshGeneration()
        XCTAssertEqual(budget.beginAttempt(), 1)

        budget.startFreshGenerationIfIdle()
        XCTAssertEqual(budget.beginAttempt(), 2)

        budget.finishGeneration()
        budget.startFreshGenerationIfIdle()
        XCTAssertEqual(budget.beginAttempt(), 1)
        XCTAssertEqual(budget.remainingAttempts, 2)
    }

    func testMavoCompletedSnapshotValidationRejectsNegativeAndRegressingSamples() {
        let negative = MavoLiveBrewSnapshot(
            activity: .completed,
            methodName: "Pour Over",
            doseGrams: 15,
            waterGrams: -1,
            elapsedMilliseconds: 120_000,
            samples: [
                BrewWeightSample(elapsedMilliseconds: 0, weightGrams: 0),
                BrewWeightSample(elapsedMilliseconds: 1_000, weightGrams: 10)
            ]
        )
        XCTAssertThrowsError(try MavoBrewSnapshotValidator.validate(negative, requiresCompletion: true))

        let regressing = MavoLiveBrewSnapshot(
            activity: .completed,
            methodName: "Pour Over",
            doseGrams: 15,
            waterGrams: 225,
            elapsedMilliseconds: 120_000,
            samples: [
                BrewWeightSample(elapsedMilliseconds: 2_000, weightGrams: 20),
                BrewWeightSample(elapsedMilliseconds: 1_000, weightGrams: 30)
            ]
        )
        XCTAssertThrowsError(try MavoBrewSnapshotValidator.validate(regressing, requiresCompletion: true))
    }

    func testMavoSnapshotValidationRejectsNonFiniteExcessiveAndIncompleteValues() {
        let samples = [
            BrewWeightSample(elapsedMilliseconds: 0, weightGrams: 0),
            BrewWeightSample(elapsedMilliseconds: 1_000, weightGrams: 10)
        ]

        XCTAssertThrowsError(
            try MavoBrewSnapshotValidator.validate(
                MavoLiveBrewSnapshot(
                    activity: .brewing,
                    doseGrams: .nan,
                    waterGrams: 10,
                    elapsedMilliseconds: 1_000,
                    samples: samples
                ),
                requiresCompletion: false
            )
        )
        XCTAssertThrowsError(
            try MavoBrewSnapshotValidator.validate(
                MavoLiveBrewSnapshot(
                    activity: .brewing,
                    doseGrams: 15,
                    waterGrams: 3_001,
                    elapsedMilliseconds: 1_000,
                    samples: samples
                ),
                requiresCompletion: false
            )
        )
        XCTAssertThrowsError(
            try MavoBrewSnapshotValidator.validate(
                MavoLiveBrewSnapshot(
                    activity: .completed,
                    doseGrams: 15,
                    waterGrams: 225,
                    elapsedMilliseconds: 0,
                    samples: samples
                ),
                requiresCompletion: true
            )
        )
    }

    func testMavoUnusualButStructurallyValidSnapshotProducesWarnings() throws {
        let snapshot = MavoLiveBrewSnapshot(
            activity: .completed,
            doseGrams: 75,
            waterGrams: 1_200,
            elapsedMilliseconds: 1_900_000,
            samples: [
                BrewWeightSample(elapsedMilliseconds: 0, weightGrams: 0),
                BrewWeightSample(elapsedMilliseconds: 1_900_000, weightGrams: 1_200)
            ]
        )

        let validated = try MavoBrewSnapshotValidator.validate(snapshot, requiresCompletion: true)

        XCTAssertTrue(validated.warnings.contains("Dose is unusually high"))
        XCTAssertTrue(validated.warnings.contains("Water is unusually high"))
        XCTAssertTrue(validated.warnings.contains("Duration is unusually long"))
    }

    func testMavoCompletedSnapshotBuildsImmutableCapture() throws {
        let snapshot = MavoLiveBrewSnapshot(
            activity: .completed,
            methodName: "Pour Over",
            doseGrams: 15,
            waterGrams: 225,
            elapsedMilliseconds: 120_000,
            samples: [
                BrewWeightSample(elapsedMilliseconds: 0, weightGrams: 0),
                BrewWeightSample(elapsedMilliseconds: 120_000, weightGrams: 225)
            ]
        )

        let validated = try MavoBrewSnapshotValidator.validate(snapshot, requiresCompletion: true)
        let capture = validated.capture(
            deviceIdentifier: "device-1",
            completedAt: Date(timeIntervalSince1970: 1_000)
        )

        XCTAssertEqual(capture.provider, "mavoLumicurve")
        XCTAssertEqual(capture.deviceIdentifier, "device-1")
        XCTAssertEqual(capture.durationMilliseconds, 120_000)
        XCTAssertEqual(capture.samples, snapshot.samples)
        XCTAssertEqual(capture.provenanceByField["doseGrams"], .device)
        XCTAssertEqual(capture.provenanceByField["waterToCoffeeRatio"], .derived)
    }

    func testDiscoverExtractionUsesTheFullBoundedImageConcurrency() {
        XCTAssertEqual(
            BeanExplorerWorkScheduling.maximumConcurrentScans,
            BeanExplorerSession.maximumImageSources
        )
        XCTAssertEqual(BeanExplorerWorkScheduling.maximumConcurrentScans, 10)
    }

    func testDiscoverComparisonWaitsForTheEntireExtractionBatch() {
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canRefreshComparison(
                isLoadingPhotoItems: true,
                queuedScanCount: 0,
                activeScanCount: 0
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canRefreshComparison(
                isLoadingPhotoItems: false,
                queuedScanCount: 1,
                activeScanCount: 0
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canRefreshComparison(
                isLoadingPhotoItems: false,
                queuedScanCount: 0,
                activeScanCount: 1
            )
        )
        XCTAssertTrue(
            BeanExplorerWorkScheduling.canRefreshComparison(
                isLoadingPhotoItems: false,
                queuedScanCount: 0,
                activeScanCount: 0
            )
        )
    }

    func testDiscoverReusesRankingWhenRetryProducesNoCandidateChange() {
        XCTAssertTrue(
            BeanExplorerWorkScheduling.canReuseComparison(
                hasComparison: true,
                previousSignature: "same-candidates",
                currentSignature: "same-candidates"
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canReuseComparison(
                hasComparison: true,
                previousSignature: "before-retry",
                currentSignature: "after-successful-retry"
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canReuseComparison(
                hasComparison: false,
                previousSignature: "same-candidates",
                currentSignature: "same-candidates"
            )
        )
    }

    func testDiscoverTreatsCancelledAndEmptyExtractionsAsRetryableNotRead() {
        let states: [BeanExplorerSource.RequestState] = [
            .cancelled,
            .failed,
            .succeeded(validCount: 0),
            .partialSuccess(validCount: 0, rejectedCount: 1),
            .succeeded(validCount: 2),
            .partialSuccess(validCount: 1, rejectedCount: 1),
        ]

        XCTAssertEqual(
            states.filter(BeanExplorerWorkScheduling.isRetryableExtractionState).count,
            4
        )
        XCTAssertEqual(
            states.filter(BeanExplorerWorkScheduling.isSuccessfullyReadExtractionState).count,
            2
        )
    }

    func testDiscoverRetriesThroughTheFailedWorkflowStep() {
        XCTAssertTrue(
            BeanExplorerWorkScheduling.canRetryExtraction(
                retryableSourceCount: 1,
                isScanning: false
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canRetryExtraction(
                retryableSourceCount: 1,
                isScanning: true
            )
        )
        XCTAssertTrue(
            BeanExplorerWorkScheduling.canRetryTasteProfile(
                retryableSourceCount: 0,
                scorableCandidateCount: 2,
                isScanning: false,
                pipelineIsActiveOrComplete: false
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canRetryTasteProfile(
                retryableSourceCount: 1,
                scorableCandidateCount: 2,
                isScanning: false,
                pipelineIsActiveOrComplete: false
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canRetryTasteProfile(
                retryableSourceCount: 0,
                scorableCandidateCount: 1,
                isScanning: false,
                pipelineIsActiveOrComplete: false
            )
        )
        XCTAssertFalse(
            BeanExplorerWorkScheduling.canRetryTasteProfile(
                retryableSourceCount: 0,
                scorableCandidateCount: 2,
                isScanning: false,
                pipelineIsActiveOrComplete: true
            )
        )
    }

    func testBundledTasteProfilePassesManifestIntegrityCheck() throws {
        let profile = try BeanExplorerProfileResource.load()

        XCTAssertEqual(profile.profileId, BeanExplorerGeneratedContract.profileID)
        XCTAssertEqual(profile.evidenceBase.ratedObservations, 70)
        XCTAssertTrue(profile.statistics.roasterStats.isEmpty)
    }

    func testEveryManifestArtifactFailsClosedAfterTampering() throws {
        let manifest = try BeanExplorerProfileResource.data(named: "manifest")
        let profile = try BeanExplorerProfileResource.data(named: "profile-prior")
        let canonicalProfile = try BeanExplorerProfileResource.data(named: "profile-canonical")
        let fixtures = try BeanExplorerProfileResource.data(named: "profile-parity-fixtures")

        for target in 0..<4 {
            var values = [manifest, profile, canonicalProfile, fixtures]
            values[target].append(0)
            XCTAssertThrowsError(
                try BeanExplorerProfileResource.validate(
                    manifestData: values[0],
                    profileData: values[1],
                    canonicalProfileData: values[2],
                    fixtureData: values[3]
                )
            )
        }
    }

    func testGeneratedContractBindsBothScorerImplementations() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let swiftURL = repository.appendingPathComponent("Sources/CoffeeJournalCore/BeanExplorerScoring.swift")
        let pythonURL = repository.appendingPathComponent("scripts/portable_coffee_rank.py")
        let lexiconURL = repository.appendingPathComponent("scripts/coffee_flavor_lexicon.py")
        guard FileManager.default.fileExists(atPath: swiftURL.path),
              FileManager.default.fileExists(atPath: pythonURL.path),
              FileManager.default.fileExists(atPath: lexiconURL.path) else {
            throw XCTSkip("Source hash binding requires host workspace file access.")
        }
        let swift = try Data(contentsOf: swiftURL)
        let python = try Data(contentsOf: pythonURL)
        let lexicon = try Data(contentsOf: lexiconURL)

        XCTAssertEqual(digest(swift), BeanExplorerGeneratedContract.swiftScorerSourceSHA256)
        XCTAssertEqual(digest(python), BeanExplorerGeneratedContract.pythonScorerSourceSHA256)
        XCTAssertEqual(digest(lexicon), BeanExplorerGeneratedContract.flavorLexiconSourceSHA256)
    }

    func testTasteScreenUsesTheBundledProfileInsteadOfStaleHandwrittenCounts() throws {
        let profile = try BeanExplorerProfileResource.load()

        XCTAssertEqual(PersonalTasteProfile.ratedObservations, profile.evidenceBase.ratedObservations)
        XCTAssertEqual(PersonalTasteProfile.lovedObservations, profile.evidenceBase.ratingDistribution["Loved"])
        XCTAssertEqual(
            PersonalTasteProfile.families.first { $0.id == "fruit.citrus" }?.lovedCount,
            profile.statistics.topTierFamilies.first { $0.category == "fruit.citrus" }?.topTierCount
        )
        XCTAssertEqual(
            PersonalTasteProfile.families.first { $0.id == "fruit.citrus" }?.ratedCount,
            profile.statistics.categoryStats.first { $0.feature == "fruit.citrus" }?.n
        )
    }

    func testDiscoverCacheInvalidationKeepsExtractionUnlessItsContractChanges() {
        XCTAssertEqual(
            BeanExplorerPersistence.cacheReusePolicy(
                extractionContractHash: BeanExplorerExtractionContract.approvedPromptSHA256,
                profileID: BeanExplorerGeneratedContract.profileID,
                scorerVersion: BeanExplorerGeneratedContract.scorerVersion
            ),
            .reuseAll
        )
        XCTAssertEqual(
            BeanExplorerPersistence.cacheReusePolicy(
                extractionContractHash: BeanExplorerExtractionContract.approvedPromptSHA256,
                profileID: "old-profile",
                scorerVersion: BeanExplorerGeneratedContract.scorerVersion
            ),
            .rerank
        )
        XCTAssertEqual(
            BeanExplorerPersistence.cacheReusePolicy(
                extractionContractHash: nil,
                profileID: nil,
                scorerVersion: nil
            ),
            .rerank
        )
        XCTAssertEqual(
            BeanExplorerPersistence.cacheReusePolicy(
                extractionContractHash: "old-extraction-contract",
                profileID: BeanExplorerGeneratedContract.profileID,
                scorerVersion: BeanExplorerGeneratedContract.scorerVersion
            ),
            .discardExtraction
        )
    }

    func testUnknownsFilterToRatedCupsAndSeparateSellerArchive() throws {
        var coffee = Coffee(
            roaster: "SEY",
            name: "Test Lot",
            origin: "Ethiopia",
            variety: "Gesha",
            process: "Washed",
            flavorNotes: ["Jasmine"]
        )
        coffee.sellerSensoryArchive = SellerSensoryArchive.bestEffort(roastLevel: "Light roast")
        let unratedLog = BrewLog(
            coffeeID: coffee.id,
            tastingNote: "Silky unrated",
            sensoryObservation: CupSensoryObservation(body: "silky", finish: "clean", acidity: "bright", bitterness: "low")
        )
        let ratedLog = BrewLog(
            coffeeID: coffee.id,
            verdict: .loved,
            tastingNote: "Bright rated cup"
        )
        let unknowns = PersonalTasteProfile.unknowns(coffees: [coffee], logs: [unratedLog, ratedLog])
        let body = try XCTUnwrap(unknowns.first { $0.id == "body" })
        let finish = try XCTUnwrap(unknowns.first { $0.id == "finish" })
        let roast = try XCTUnwrap(unknowns.first { $0.id == "roast" })
        let limits = try XCTUnwrap(unknowns.first { $0.id == "limits" })

        XCTAssertTrue(body.collectionSuggestion.hasPrefix("0 rated cups recorded."))
        XCTAssertTrue(finish.collectionSuggestion.hasPrefix("0 rated cups recorded."))
        XCTAssertTrue(limits.collectionSuggestion.hasPrefix("Acidity 0, bitterness 0 rated cups."))
        XCTAssertTrue(roast.collectionSuggestion.contains("0 rated cups record direct cup-level roast notes"))
        XCTAssertTrue(roast.collectionSuggestion.contains("seller archive notes stored separately"))
    }

    func testLiveSnapshotReflectsStoreIncrementWithoutModifyingBundledProfile() throws {
        let baseline = try BeanExplorerProfileResource.load()
        let baseSnapshot = PersonalTasteProfileSnapshot.from(profile: baseline)
        let store = CoffeeJournalStore()
        let postBaselineDate = Date().addingTimeInterval(3600 * 24 * 365)
        var coffee = Coffee(
            addedAt: postBaselineDate,
            roaster: "Heart Roasters",
            name: "Fresh Lot",
            origin: "Kenya",
            variety: "Batian",
            process: "Washed",
            flavorNotes: ["Peach", "Jasmine"]
        )
        coffee.verdict = .loved
        let loadedStore = CoffeeJournalStore(coffees: [coffee])
        let liveSnapshot = PersonalTasteProfile.liveSnapshot(store: loadedStore)
        XCTAssertEqual(liveSnapshot.ratedObservations, baseSnapshot.ratedObservations + 1)
        XCTAssertEqual(liveSnapshot.lovedObservations, baseSnapshot.lovedObservations + 1)
        XCTAssertEqual(store.coffees.count, 0)
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
