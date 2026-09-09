import CryptoKit
import Foundation
import XCTest
import CoffeeJournalCore
@testable import Coffee_Journal

final class BeanExplorerProfileResourceTests: XCTestCase {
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
        XCTAssertEqual(profile.evidenceBase.ratedObservations, 64)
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
        guard FileManager.default.fileExists(atPath: swiftURL.path),
              FileManager.default.fileExists(atPath: pythonURL.path) else {
            throw XCTSkip("Source hash binding requires host workspace file access.")
        }
        let swift = try Data(contentsOf: swiftURL)
        let python = try Data(contentsOf: pythonURL)

        XCTAssertEqual(digest(swift), BeanExplorerGeneratedContract.swiftScorerSourceSHA256)
        XCTAssertEqual(digest(python), BeanExplorerGeneratedContract.pythonScorerSourceSHA256)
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

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
