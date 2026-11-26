import CoffeeJournalCore
import XCTest

final class CoffeeJournalCoreTests: XCTestCase {
    func testActiveBagsOrderOldestRoastFirstAndUnknownLast() {
        let coffeeID = UUID()
        let oldest = CoffeeBag(
            coffeeID: coffeeID,
            roastDate: Date(timeIntervalSince1970: 100),
            totalGrams: 250,
            remainingGrams: 250
        )
        let middle = CoffeeBag(
            coffeeID: coffeeID,
            roastDate: Date(timeIntervalSince1970: 200),
            totalGrams: 250,
            remainingGrams: 250
        )
        let newest = CoffeeBag(
            coffeeID: coffeeID,
            roastDate: Date(timeIntervalSince1970: 300),
            totalGrams: 250,
            remainingGrams: 250
        )
        let unknown = CoffeeBag(
            coffeeID: coffeeID,
            totalGrams: 250,
            remainingGrams: 250
        )
        let store = CoffeeJournalStore(bags: [newest, unknown, oldest, middle])

        XCTAssertEqual(store.activeBags.map(\.id), [oldest.id, middle.id, newest.id, unknown.id])
    }

    func testAddNewCoffeeFromScanDraftCreatesActiveBag() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()

        let bag = store.addCoffee(from: draft)

        XCTAssertEqual(store.coffees.count, 1)
        XCTAssertEqual(store.activeBags.map(\.id), [bag.id])
        XCTAssertEqual(store.coffee(for: bag.coffeeID)?.roaster, "La Cabra")
        XCTAssertNotNil(store.coffee(for: bag.coffeeID)?.addedAt)
        XCTAssertEqual(store.coffee(for: bag.coffeeID)?.artworkJob?.status, .queued)
        XCTAssertEqual(bag.remainingGrams, draft.totalGrams)
    }

    func testKnownCoffeeReactivatesWithNewBagRatherThanDuplicateCoffee() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()
        let firstBag = store.addCoffee(from: draft)
        store.finishBag(firstBag.id)

        let secondBag = store.addCoffee(from: draft)

        XCTAssertEqual(store.coffees.count, 1)
        XCTAssertEqual(store.activeBags.map(\.id), [secondBag.id])
        XCTAssertEqual(store.finishedBags.map(\.id), [firstBag.id])
    }

    func testCoffeeMatchingDoesNotMergeConflictingExplicitNames() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()
        let firstBag = store.addCoffee(from: draft)
        var renamedDraft = draft
        renamedDraft.coffee = copyCoffee(draft.coffee, name: "Different bag label")

        let secondBag = store.addCoffee(from: renamedDraft)

        XCTAssertEqual(store.coffees.count, 2)
        XCTAssertNotEqual(secondBag.coffeeID, firstBag.coffeeID)
        XCTAssertEqual(store.coffee(for: secondBag.coffeeID)?.name, "Different bag label")
    }

    func testCoffeeMatchingDoesNotMergeWhenOnlyOneNameIsPresent() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()
        let firstBag = store.addCoffee(from: draft)
        var missingNameDraft = draft
        missingNameDraft.coffee = copyCoffee(draft.coffee, name: "")

        let secondBag = store.addCoffee(from: missingNameDraft)

        XCTAssertEqual(store.coffees.count, 2)
        XCTAssertNotEqual(secondBag.coffeeID, firstBag.coffeeID)
    }

    func testCoffeeMatchingDoesNotMergeWhenFarmDiffersDespiteMatchingName() {
        let store = CoffeeJournalStore()
        var draft = MockBagScanner().scanSampleBag()
        draft.coffee = copyCoffee(draft.coffee, farm: "Alo")
        let firstBag = store.addCoffee(from: draft)
        var differentFarmDraft = draft
        differentFarmDraft.coffee = copyCoffee(draft.coffee, farm: "Guji")

        let secondBag = store.addCoffee(from: differentFarmDraft)

        XCTAssertEqual(store.coffees.count, 2)
        XCTAssertNotEqual(secondBag.coffeeID, firstBag.coffeeID)
    }

    func testCoffeeMatchingDoesNotMergeWhenFlavorNotesDiffer() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()
        let firstBag = store.addCoffee(from: draft)
        var differentFlavorsDraft = draft
        differentFlavorsDraft.coffee = copyCoffee(
            draft.coffee,
            flavorNotes: ["watermelon", "peach", "lemongrass"]
        )

        let secondBag = store.addCoffee(from: differentFlavorsDraft)

        XCTAssertEqual(store.coffees.count, 2)
        XCTAssertNotEqual(secondBag.coffeeID, firstBag.coffeeID)
    }

    func testCoffeeMatchingTreatsFieldsMissingOnBothSidesAsEqual() {
        let store = CoffeeJournalStore()
        var draft = MockBagScanner().scanSampleBag()
        draft.coffee = copyCoffee(draft.coffee, name: "", farm: "", flavorNotes: [])
        let firstBag = store.addCoffee(from: draft)

        let secondBag = store.addCoffee(from: draft)

        XCTAssertEqual(store.coffees.count, 1)
        XCTAssertEqual(secondBag.coffeeID, firstBag.coffeeID)
    }

    func testDeleteBagRemovesItsLogsButPreservesOtherBagsAndCoffee() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()
        let firstBag = store.addCoffee(from: draft)
        let secondBag = store.addCoffee(from: draft)
        _ = store.logCup(
            coffeeID: firstBag.coffeeID,
            bagID: firstBag.id,
            verdict: .liked,
            tastingNote: "Wrong bag"
        )
        let retainedLog = store.logCup(
            coffeeID: secondBag.coffeeID,
            bagID: secondBag.id,
            verdict: .loved,
            tastingNote: "Keep this bag"
        )

        XCTAssertTrue(store.deleteBag(firstBag.id))

        XCTAssertEqual(store.bags.map(\.id), [secondBag.id])
        XCTAssertEqual(store.brewLogs.map(\.id), [retainedLog.id])
        XCTAssertEqual(store.coffees.map(\.id), [secondBag.coffeeID])
        XCTAssertEqual(store.coffee(for: secondBag.coffeeID)?.verdict, .loved)
    }

    func testDeleteLastBagRemovesOrphanedCoffee() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())

        XCTAssertTrue(store.deleteBag(bag.id))

        XCTAssertTrue(store.bags.isEmpty)
        XCTAssertTrue(store.coffees.isEmpty)
        XCTAssertTrue(store.brewLogs.isEmpty)
    }

    func testDeleteCoffeeRemovesAllBagsAndTasteMemory() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()
        let firstBag = store.addCoffee(from: draft)
        _ = store.addCoffee(from: draft)
        _ = store.logCup(
            coffeeID: firstBag.coffeeID,
            bagID: firstBag.id,
            verdict: .liked,
            tastingNote: "Delete with coffee"
        )

        XCTAssertTrue(store.deleteCoffee(firstBag.coffeeID))

        XCTAssertTrue(store.coffees.isEmpty)
        XCTAssertTrue(store.bags.isEmpty)
        XCTAssertTrue(store.brewLogs.isEmpty)
    }

    func testCoffeeMatchingSeparatesDifferentVariety() {
        let store = CoffeeJournalStore()
        let draft = MockBagScanner().scanSampleBag()
        let firstBag = store.addCoffee(from: draft)
        var differentVarietyDraft = draft
        differentVarietyDraft.coffee = copyCoffee(draft.coffee, variety: "Gesha")

        let secondBag = store.addCoffee(from: differentVarietyDraft)

        XCTAssertEqual(store.coffees.count, 2)
        XCTAssertNotEqual(secondBag.coffeeID, firstBag.coffeeID)
    }

    func testLogCupConsumesBagAndKeepsQuickPathSmall() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())

        let log = store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            verdict: .liked,
            tastingNote: "Sweet and clean.",
            gramsUsed: 18
        )

        XCTAssertEqual(store.brewLogs.map(\.id), [log.id])
        XCTAssertEqual(store.bag(for: bag.id)?.remainingGrams, 232)
        XCTAssertNil(log.details)
    }

    func testFinishBagMovesItOutOfActiveWithoutDeletingHistory() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())

        store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            verdict: .loved,
            tastingNote: "Great after rest."
        )
        store.finishBag(bag.id)

        XCTAssertTrue(store.activeBags.isEmpty)
        XCTAssertEqual(store.finishedBags.map(\.id), [bag.id])
        XCTAssertEqual(store.logs(for: bag.coffeeID).count, 1)
        XCTAssertEqual(store.coffees.count, 1)
    }

    func testDeleteBrewLogRemovesTasteMemoryEntry() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())
        let log = store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            verdict: .liked,
            tastingNote: "Clean cup.",
            gramsUsed: 15
        )

        store.deleteBrewLog(log.id)

        XCTAssertTrue(store.brewLogs.isEmpty)
        XCTAssertTrue(store.logs(for: bag.coffeeID).isEmpty)
        XCTAssertNil(store.coffee(for: bag.coffeeID)?.verdict)
    }

    func testDeletingUnratedBrewDoesNotClearLegacyVerdict() {
        var coffee = MockBagScanner().scanSampleBag().coffee
        coffee.verdict = .liked
        let log = BrewLog(coffeeID: coffee.id, tastingNote: "")
        let store = CoffeeJournalStore(coffees: [coffee], brewLogs: [log])

        store.deleteBrewLog(log.id)

        XCTAssertEqual(store.coffee(for: coffee.id)?.verdict, .liked)
    }

    func testTasteInsightsBecomeExplainableAfterEnoughLogs() {
        let store = CoffeeJournalSampleData.store()

        let summary = TasteAnalyzer.summarize(coffees: store.coffees, logs: store.brewLogs)

        XCTAssertTrue(summary.likedTokens.contains("Washed"))
        XCTAssertFalse(summary.mostLovedCoffeeIDs.isEmpty)
        XCTAssertGreaterThanOrEqual(summary.insights.count, 2)
    }

    func testMostLovedRequiresLovedVerdict() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())
        store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            verdict: .ok,
            tastingNote: "Fine but not loved.",
            gramsUsed: 15
        )

        let summary = TasteAnalyzer.summarize(coffees: store.coffees, logs: store.brewLogs)

        XCTAssertTrue(summary.mostLovedCoffeeIDs.isEmpty)
    }

    func testManualFallbackDraftKeepsAppUsefulWhenScanFails() {
        let draft = MockBagScanner().manualFallbackDraft()

        XCTAssertEqual(draft.coffee.roaster, "")
        XCTAssertEqual(draft.totalGrams, 250)
        XCTAssertTrue(draft.brewAdvice.isEmpty)
    }

    func testSnapshotRestoresStoreData() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())
        let log = store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            verdict: .liked,
            tastingNote: "Saved cup.",
            gramsUsed: 15
        )

        let restored = CoffeeJournalStore(snapshot: store.snapshot)

        XCTAssertEqual(restored.coffees, store.coffees)
        XCTAssertEqual(restored.bags, store.bags)
        XCTAssertEqual(restored.brewLogs, store.brewLogs)
        XCTAssertEqual(restored.brewLogs.first?.id, log.id)
    }

    func testMutationsPublishPersistableSnapshots() {
        let store = CoffeeJournalStore()
        var snapshots: [CoffeeJournalSnapshot] = []
        store.onChange = { snapshots.append($0) }

        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())
        store.finishBag(bag.id)

        XCTAssertEqual(snapshots.count, 2)
        XCTAssertEqual(snapshots.last?.bags.first?.status, .finished)
    }

    func testLegacyCoffeeJSONDecodesWithoutLifecycleFields() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "roaster": "Legacy",
          "name": "Coffee",
          "origin": "Colombia",
          "farm": "",
          "variety": "Gesha",
          "process": "Washed",
          "flavorNotes": ["Citrus"],
          "notes": ""
        }
        """

        let coffee = try JSONDecoder().decode(Coffee.self, from: Data(json.utf8))

        XCTAssertNil(coffee.addedAt)
        XCTAssertNil(coffee.artworkJob)
        XCTAssertNil(coffee.flavorArtwork)
    }

    func testArtworkLifecyclePersistsFailureAndSuccess() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())
        let failure = ArtworkJobState(
            status: .failed,
            attemptCount: 3,
            lastAttemptAt: Date(),
            nextRetryAt: Date().addingTimeInterval(300),
            lastError: "Network unavailable"
        )
        store.updateArtworkJob(coffeeID: bag.coffeeID, state: failure)

        XCTAssertEqual(store.coffee(for: bag.coffeeID)?.artworkJob, failure)

        let artwork = FlavorArtwork(
            model: "test-model",
            promptHash: "hash",
            sourcePrompt: "prompt",
            heroFilename: "hero.jpg",
            cardFilename: "card.jpg",
            thumbnailFilename: "thumb.jpg"
        )
        store.updateFlavorArtwork(coffeeID: bag.coffeeID, artwork: artwork)

        XCTAssertEqual(store.coffee(for: bag.coffeeID)?.artworkJob?.status, .succeeded)
        XCTAssertEqual(store.coffee(for: bag.coffeeID)?.artworkJob?.attemptCount, 3)
        XCTAssertEqual(store.coffee(for: bag.coffeeID)?.flavorArtwork?.generationVersion, 3)
    }

    func testArtworkQueueOnlyReturnsMissingWorkWhoseRetryIsDue() {
        let now = Date(timeIntervalSince1970: 1_000)
        let due = Coffee(
            roaster: "Due",
            name: "Queued",
            origin: "Colombia",
            farm: "",
            variety: "Gesha",
            process: "Washed",
            flavorNotes: ["Jasmine"],
            artworkJob: ArtworkJobState(status: .queued)
        )
        let delayed = Coffee(
            roaster: "Delayed",
            name: "Retry later",
            origin: "Ethiopia",
            farm: "",
            variety: "Landrace",
            process: "Natural",
            flavorNotes: ["Blueberry"],
            artworkJob: ArtworkJobState(
                status: .failed,
                nextRetryAt: now.addingTimeInterval(60)
            )
        )
        let existing = Coffee(
            roaster: "Ready",
            name: "Has artwork",
            origin: "Panama",
            farm: "",
            variety: "Gesha",
            process: "Washed",
            flavorNotes: ["Peach"],
            flavorArtwork: FlavorArtwork(
                model: "test-model",
                promptHash: "hash",
                sourcePrompt: "prompt",
                heroFilename: "hero.jpg",
                cardFilename: "card.jpg",
                thumbnailFilename: "thumb.jpg"
            ),
            artworkJob: ArtworkJobState(status: .succeeded)
        )
        let noFlavorNotes = Coffee(
            roaster: "No notes",
            name: "Not eligible",
            origin: "Kenya",
            farm: "",
            variety: "SL28",
            process: "Washed",
            flavorNotes: []
        )
        let store = CoffeeJournalStore(coffees: [due, delayed, existing, noFlavorNotes])

        XCTAssertEqual(
            store.coffeesNeedingArtworkGeneration(at: now).map(\.id),
            [due.id]
        )
    }

    func testLegacyBagAndArtworkJobDecodeWithoutNewLifecycleFields() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000010",
          "coffeeID": "00000000-0000-0000-0000-000000000011",
          "totalGrams": 250,
          "remainingGrams": 0,
          "status": "finished",
          "brewAdvice": "",
          "artworkJob": null
        }
        """
        let bag = try JSONDecoder().decode(CoffeeBag.self, from: Data(json.utf8))

        XCTAssertNil(bag.finishedAt)

        let jobJSON = """
        {"status":"queued","attemptCount":2}
        """
        let job = try JSONDecoder().decode(ArtworkJobState.self, from: Data(jobJSON.utf8))
        XCTAssertNil(job.requestID)
        XCTAssertEqual(job.deferredFailureCount, 0)
        XCTAssertFalse(job.forceGeneration)
    }

    func testFinishTimestampIsRecordedOnceAndReactivationStartsANewCycle() {
        let coffee = makeCoffee(roaster: "Test", name: "Cycle")
        let bag = CoffeeBag(coffeeID: coffee.id, totalGrams: 250, remainingGrams: 250)
        let store = CoffeeJournalStore(coffees: [coffee], bags: [bag])
        let firstFinish = Date(timeIntervalSince1970: 100)
        let repeatedFinish = Date(timeIntervalSince1970: 200)

        store.finishBag(bag.id, at: firstFinish)
        store.finishBag(bag.id, at: repeatedFinish)
        XCTAssertEqual(store.bag(for: bag.id)?.finishedAt, firstFinish)

        var reopened = try! XCTUnwrap(store.bag(for: bag.id))
        reopened.status = .active
        reopened.remainingGrams = 100
        store.updateBag(reopened, at: Date(timeIntervalSince1970: 300))
        XCTAssertNil(store.bag(for: bag.id)?.finishedAt)

        store.finishBag(bag.id, at: repeatedFinish)
        XCTAssertEqual(store.bag(for: bag.id)?.finishedAt, repeatedFinish)
    }

    func testAutomaticZeroGramCompletionUsesBrewDate() {
        let coffee = makeCoffee(roaster: "Test", name: "Last cup")
        let bag = CoffeeBag(coffeeID: coffee.id, totalGrams: 18, remainingGrams: 18)
        let store = CoffeeJournalStore(coffees: [coffee], bags: [bag])
        let brewDate = Date(timeIntervalSince1970: 500)

        store.logCup(
            coffeeID: coffee.id,
            bagID: bag.id,
            verdict: .loved,
            tastingNote: "Finished",
            gramsUsed: 18,
            date: brewDate
        )

        XCTAssertEqual(store.bag(for: bag.id)?.status, .finished)
        XCTAssertEqual(store.bag(for: bag.id)?.finishedAt, brewDate)
    }

    func testNonpositiveReactivationGetsTruthfulCompletionTime() {
        let coffee = makeCoffee(roaster: "Test", name: "Zero bag")
        let store = CoffeeJournalStore(coffees: [coffee])

        let bag = store.reactivateCoffee(
            coffeeID: coffee.id,
            roastDate: Date(timeIntervalSince1970: 1),
            totalGrams: 0
        )

        XCTAssertEqual(bag.status, .finished)
        XCTAssertEqual(bag.remainingGrams, 0)
        XCTAssertNotNil(bag.finishedAt)
    }

    func testCuratedRoasterSpellingsGroupAsOneCompanyAndKeepPrintedNames() {
        let spellings = ["启程拓殖", "啟程拓殖", "TERRAFORM", "TERRAFORM COFFEE ROASTERS"]
        let coffees = spellings.enumerated().map { index, roaster in
            Coffee(roaster: roaster, name: "Lot \(index)", origin: "", variety: "", process: "", flavorNotes: [])
        } + [Coffee(roaster: "Terra Coffee", name: "Other", origin: "", variety: "", process: "", flavorNotes: [])]
        let finishedAt = Date(timeIntervalSince1970: 1_000)
        let bags = coffees.map {
            CoffeeBag(coffeeID: $0.id, totalGrams: 250, remainingGrams: 0, status: .finished, finishedAt: finishedAt)
        }
        let store = CoffeeJournalStore(coffees: coffees, bags: bags)

        let groups = store.pastRoasterGroups()
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.first?.coffeeCount, 4)
        let records = store.pastCoffees(roasterKey: groups.first?.key)
        XCTAssertEqual(Set(records.map(\.displayRoaster)), ["Terraform Coffee Roasters"])
        XCTAssertEqual(Set(records.map { $0.coffee.roaster }), Set(spellings))
        for spelling in spellings {
            XCTAssertEqual(store.pastRoasterGroups(matching: spelling).first?.coffeeCount, 4, spelling)
            XCTAssertEqual(store.pastCoffees(matching: spelling).count, 4, spelling)
        }
    }

    func testCuratedRoasterSpellingsAreOneDuplicateIdentityOnlyForTheSameCoffee() {
        func draft(_ roaster: String, name: String = "Lot A") -> BagScanDraft {
            BagScanDraft(
                coffee: Coffee(roaster: roaster, name: name, origin: "Kenya", variety: "SL28", process: "Washed", flavorNotes: ["blackcurrant"]),
                totalGrams: 250
            )
        }
        let store = CoffeeJournalStore()
        store.addCoffee(from: draft("启程拓殖"))
        store.addCoffee(from: draft("TERRAFORM COFFEE ROASTERS"))
        XCTAssertEqual(store.coffees.count, 1)
        XCTAssertEqual(store.coffees.first?.roaster, "启程拓殖")
        XCTAssertEqual(store.bags.count, 2)

        store.addCoffee(from: draft("TERRAFORM", name: "Lot B"))
        store.addCoffee(from: draft("Terra Coffee"))
        XCTAssertEqual(store.coffees.count, 3)
    }

    func testPastBeansPutTimestampedCompletionsBeforeLegacyWriteOrder() {
        let oldLegacy = makeCoffee(roaster: "A", name: "Old legacy")
        let timestamped = makeCoffee(roaster: "B", name: "Timestamped")
        let newLegacy = makeCoffee(roaster: "C", name: "New legacy")
        let bags = [
            CoffeeBag(coffeeID: oldLegacy.id, totalGrams: 250, remainingGrams: 0, status: .finished),
            CoffeeBag(
                coffeeID: timestamped.id,
                totalGrams: 250,
                remainingGrams: 0,
                status: .finished,
                finishedAt: Date(timeIntervalSince1970: 1)
            ),
            CoffeeBag(coffeeID: newLegacy.id, totalGrams: 250, remainingGrams: 0, status: .finished)
        ]
        let store = CoffeeJournalStore(coffees: [oldLegacy, timestamped, newLegacy], bags: bags)

        XCTAssertEqual(
            store.pastCoffees().map { $0.coffee.name },
            ["Timestamped", "New legacy", "Old legacy"]
        )
    }

    func testPastBeansFilterBeforeApplyingFiftyItemLimit() {
        var coffees: [Coffee] = []
        var bags: [CoffeeBag] = []
        for index in 0..<51 {
            let name = index == 50 ? "Needle" : "Coffee \(index)"
            let coffee = makeCoffee(roaster: "R", name: name)
            coffees.append(coffee)
            bags.append(CoffeeBag(
                coffeeID: coffee.id,
                totalGrams: 250,
                remainingGrams: 0,
                status: .finished,
                finishedAt: Date(timeIntervalSince1970: TimeInterval(100 - index))
            ))
        }
        let store = CoffeeJournalStore(coffees: coffees, bags: bags)

        XCTAssertEqual(store.pastCoffees().count, 50)
        XCTAssertEqual(store.pastCoffees(matching: "Needle").map { $0.coffee.name }, ["Needle"])
    }

    func testRoasterGroupsNormalizeWhitespaceCaseWidthAndDiacritics() {
        let older = makeCoffee(roaster: "cafe x", name: "Older")
        let newer = makeCoffee(roaster: "  CAFÉ   Ｘ  ", name: "Newer")
        let store = CoffeeJournalStore(
            coffees: [older, newer],
            bags: [
                CoffeeBag(
                    coffeeID: older.id,
                    totalGrams: 250,
                    remainingGrams: 0,
                    status: .finished,
                    finishedAt: Date(timeIntervalSince1970: 10)
                ),
                CoffeeBag(
                    coffeeID: newer.id,
                    totalGrams: 250,
                    remainingGrams: 0,
                    status: .finished,
                    finishedAt: Date(timeIntervalSince1970: 20)
                )
            ]
        )

        let group = try! XCTUnwrap(store.pastRoasterGroups().first)
        XCTAssertEqual(store.pastRoasterGroups().count, 1)
        XCTAssertEqual(group.displayName, "CAFÉ Ｘ")
        XCTAssertEqual(group.coffeeCount, 2)
        XCTAssertEqual(group.latestCoffeeName, "Newer")
    }

    func testRoasterGroupsSortByCoffeeCountThenLatestCompletion() {
        let popularOne = makeCoffee(roaster: "Popular", name: "Popular one")
        let popularTwo = makeCoffee(roaster: "Popular", name: "Popular two")
        let recentOne = makeCoffee(roaster: "Recent", name: "Recent one")
        let recentTwo = makeCoffee(roaster: "Recent", name: "Recent two")
        let singleNewest = makeCoffee(roaster: "Single", name: "Single newest")
        let store = CoffeeJournalStore(
            coffees: [popularOne, popularTwo, recentOne, recentTwo, singleNewest],
            bags: [
                finishedBag(for: popularOne, at: 10),
                finishedBag(for: popularTwo, at: 20),
                finishedBag(for: recentOne, at: 30),
                finishedBag(for: recentTwo, at: 40),
                finishedBag(for: singleNewest, at: 100)
            ]
        )

        XCTAssertEqual(
            store.pastRoasterGroups().map(\.displayName),
            ["Recent", "Popular", "Single"]
        )
    }

    func testQueuedReplacementIsEligibleAndStaleResultCannotCommit() {
        var coffee = makeCoffee(roaster: "Test", name: "Replacement")
        coffee.flavorArtwork = FlavorArtwork(
            model: "old",
            promptHash: "old",
            sourcePrompt: "old",
            heroFilename: "old-hero.jpg",
            cardFilename: "old-card.jpg",
            thumbnailFilename: "old-thumb.jpg"
        )
        let currentRequest = UUID()
        coffee.artworkJob = ArtworkJobState(status: .queued, requestID: currentRequest)
        let store = CoffeeJournalStore(coffees: [coffee])

        XCTAssertEqual(store.coffeesNeedingArtworkGeneration().map(\.id), [coffee.id])

        let staleArtwork = FlavorArtwork(
            model: "new",
            promptHash: "new",
            sourcePrompt: "new",
            heroFilename: "new-hero.jpg",
            cardFilename: "new-card.jpg",
            thumbnailFilename: "new-thumb.jpg"
        )
        XCTAssertFalse(store.updateFlavorArtwork(
            coffeeID: coffee.id,
            artwork: staleArtwork,
            matching: UUID()
        ))
        XCTAssertEqual(store.coffee(for: coffee.id)?.flavorArtwork?.promptHash, "old")
    }

    func testReplacementRaceCleansFilesAndSkipsPublication() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("coffee-artwork-race-\(UUID().uuidString).tmp")
        var requestIsCurrent = true
        var didCommit = false

        let result = try ArtworkPublicationCoordinator.publishIfCurrent(
            isCurrent: { requestIsCurrent },
            makeArtifacts: {
                try Data("stale".utf8).write(to: fileURL, options: .atomic)
                requestIsCurrent = false
                return fileURL
            },
            commit: { _ in
                didCommit = true
                return true
            },
            cleanup: { url in
                try? FileManager.default.removeItem(at: url)
            }
        )

        XCTAssertNil(result)
        XCTAssertFalse(didCommit)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testDeferredArtworkRetryBackoff() {
        XCTAssertEqual(CoffeeJournalStore.artworkRetryDelay(for: 1), 5 * 60)
        XCTAssertEqual(CoffeeJournalStore.artworkRetryDelay(for: 2), 30 * 60)
        XCTAssertEqual(CoffeeJournalStore.artworkRetryDelay(for: 3), 2 * 60 * 60)
        XCTAssertEqual(CoffeeJournalStore.artworkRetryDelay(for: 4), 12 * 60 * 60)
        XCTAssertEqual(CoffeeJournalStore.artworkRetryDelay(for: 20), 12 * 60 * 60)
    }

    func testSensoryArchiveAndCupObservationSurviveSnapshotRoundTrip() throws {
        let archive = try XCTUnwrap(SellerSensoryArchive.bestEffort(
            roastLevel: "中浅烘",
            body: ["Silky"],
            finish: ["Long finish"],
            acidity: ["明亮酸质"],
            additionalRawText: ["Original seller phrase"]
        ))
        var coffee = makeCoffee(roaster: "Archive", name: "Future evidence")
        coffee.sellerSensoryArchive = archive
        let store = CoffeeJournalStore(coffees: [coffee])
        _ = store.logCup(
            coffeeID: coffee.id,
            bagID: nil,
            verdict: .liked,
            tastingNote: "Clean cup",
            sensoryObservation: CupSensoryObservation(
                body: "silky",
                finish: "lingering",
                acidity: "high",
                bitterness: "low"
            )
        )

        let data = try JSONEncoder().encode(store.snapshot)
        let decoded = try JSONDecoder().decode(CoffeeJournalSnapshot.self, from: data)

        XCTAssertEqual(decoded.schemaVersion, 3)
        XCTAssertEqual(decoded.coffees[0].sellerSensoryArchive, archive)
        XCTAssertEqual(decoded.brewLogs[0].sensoryObservation?.finish, "lingering")
        XCTAssertEqual(decoded.brewLogs[0].sensoryObservation?.bitterness, "low")
    }

    func testUnratedBrewPersistsWithoutPlaceholderTaste() throws {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())

        let log = store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            tastingNote: "",
            gramsUsed: 15,
            details: BrewDetails(
                doseGrams: 15,
                waterGrams: 225,
                waterToCoffeeRatio: 15,
                waterTemperatureCelsius: 90
            )
        )
        let data = try JSONEncoder().encode(store.snapshot)
        let decoded = try JSONDecoder().decode(CoffeeJournalSnapshot.self, from: data)

        XCTAssertNil(log.verdict)
        XCTAssertEqual(log.tastingNote, "")
        XCTAssertNil(decoded.brewLogs[0].verdict)
        XCTAssertEqual(decoded.brewLogs[0].recordCompleteness, .manual)
    }

    func testUpdatingTasteDoesNotDeductDoseTwice() throws {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())
        var log = store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            tastingNote: "",
            gramsUsed: 15
        )
        XCTAssertEqual(store.bag(for: bag.id)?.remainingGrams, 235)

        log.verdict = .loved
        log.tastingNote = "Sweet after cooling."
        XCTAssertTrue(store.updateBrewLog(log, at: Date(timeIntervalSince1970: 500)))

        XCTAssertEqual(store.bag(for: bag.id)?.remainingGrams, 235)
        XCTAssertEqual(store.brewLogs[0].verdict, .loved)
        XCTAssertEqual(store.brewLogs[0].updatedAt, Date(timeIntervalSince1970: 500))
    }

    func testUpdatingDoseReconcilesOnlyTheDelta() {
        let store = CoffeeJournalStore()
        let bag = store.addCoffee(from: MockBagScanner().scanSampleBag())
        var log = store.logCup(
            coffeeID: bag.coffeeID,
            bagID: bag.id,
            tastingNote: "",
            gramsUsed: 15
        )

        log.gramsUsed = 18
        _ = store.updateBrewLog(log)

        XCTAssertEqual(store.bag(for: bag.id)?.remainingGrams, 232)
    }

    func testLegacyBrewDetailsNormalizesRatioAndDerivesWater() throws {
        let json = """
        {
          "method": "OREA V4",
          "doseGrams": 15,
          "doseWaterRatio": "1:15",
          "waterTemperatureCelsius": 90,
          "grindSetting": "6.5"
        }
        """

        let details = try JSONDecoder().decode(BrewDetails.self, from: Data(json.utf8))

        XCTAssertEqual(details.waterToCoffeeRatio, 15)
        XCTAssertEqual(details.waterGrams, 225)
        XCTAssertNil(details.legacyDoseWaterRatio)
    }

    func testManualBrewDetailsDerivesWaterFromEditableRatio() {
        let details = BrewDetails(
            method: .oreaV4,
            doseGrams: 16,
            waterToCoffeeRatio: 14.5,
            waterTemperatureCelsius: 91,
            grindSetting: "24 clicks"
        )

        XCTAssertEqual(details.doseWaterRatio, "1:14.5")
        XCTAssertEqual(details.waterGrams, 232)
        XCTAssertEqual(details.grindSetting, "24 clicks")
    }

    func testUnratedBrewsDoNotUnlockTastePatternInsight() {
        let coffee = makeCoffee(roaster: "Test", name: "Bean")
        let logs = (0..<4).map { offset in
            BrewLog(
                coffeeID: coffee.id,
                date: Date(timeIntervalSince1970: TimeInterval(offset)),
                tastingNote: ""
            )
        }

        let summary = TasteAnalyzer.summarize(coffees: [coffee], logs: logs)

        XCTAssertFalse(summary.insights.contains { $0.title == "Enough logs for lightweight patterns" })
    }

    func testSensoryNormalizationDoesNotMatchEnglishSubstrings() throws {
        let archive = try XCTUnwrap(SellerSensoryArchive.bestEffort(
            acidity: ["Flower-like acidity"],
            bitterness: ["Highlighted bitterness"]
        ))

        XCTAssertNil(archive.acidity.first?.normalizedValue)
        XCTAssertNil(archive.bitterness.first?.normalizedValue)
    }

    func testRepeatBagMergesSellerSensoryArchiveWithoutReplacingRawHistory() throws {
        var first = MockBagScanner().scanSampleBag()
        first.coffee.sellerSensoryArchive = SellerSensoryArchive.bestEffort(
            roastLevel: "Light roast",
            body: ["Silky"]
        )
        let store = CoffeeJournalStore()
        _ = store.addCoffee(from: first)

        var second = first
        second.coffee.sellerSensoryArchive = SellerSensoryArchive.bestEffort(
            roastLevel: "浅烘",
            finish: ["Lingering"]
        )
        _ = store.addCoffee(from: second)

        let archive = try XCTUnwrap(store.coffees.first?.sellerSensoryArchive)
        XCTAssertEqual(archive.roastLevel.map(\.rawValue), ["Light roast", "浅烘"])
        XCTAssertEqual(archive.body.map(\.rawValue), ["Silky"])
        XCTAssertEqual(archive.finish.map(\.rawValue), ["Lingering"])
    }

    func testLegacySnapshotWithoutPairwiseComparisonsDecodesCleanly() throws {
        let legacyJSON = """
        {
          "schemaVersion": 3,
          "coffees": [],
          "bags": [],
          "brewLogs": []
        }
        """
        let snapshot = try JSONDecoder().decode(CoffeeJournalSnapshot.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(snapshot.schemaVersion, 3)
        XCTAssertTrue(snapshot.pairwiseComparisons.isEmpty)
    }

    func testPairwiseRankerAndStoreDeleteCleanupAndNextOpponents() {
        let c1 = Coffee(addedAt: Date(timeIntervalSince1970: 100), roaster: "R", name: "Lot 1", origin: "Ethiopia", variety: "Gesha", process: "Washed", flavorNotes: ["Peach"], verdict: .loved)
        let c2 = Coffee(addedAt: Date(timeIntervalSince1970: 200), roaster: "R", name: "Lot 2", origin: "Kenya", variety: "SL28", process: "Washed", flavorNotes: ["Peach"], verdict: .loved)
        let c3 = Coffee(addedAt: Date(timeIntervalSince1970: 300), roaster: "R", name: "Lot 3", origin: "Colombia", variety: "Pink Bourbon", process: "Washed", flavorNotes: ["Peach"], verdict: .loved)
        let store = CoffeeJournalStore(coffees: [c1, c2, c3])

        XCTAssertNotNil(store.recordPairwiseComparison(winnerCoffeeID: c1.id, loserCoffeeID: c2.id, tier: .loved))
        XCTAssertNotNil(store.recordPairwiseComparison(winnerCoffeeID: c1.id, loserCoffeeID: c3.id, tier: .loved))
        XCTAssertNotNil(store.recordPairwiseComparison(winnerCoffeeID: c2.id, loserCoffeeID: c3.id, tier: .loved))

        let ranked = PairwiseRanker.rankedCoffeeIDs(in: .loved, coffees: store.coffees, comparisons: store.pairwiseComparisons)
        XCTAssertEqual(ranked, [c1.id, c2.id, c3.id])

        let scores = PairwiseRanker.solveBradleyTerry(comparisons: [
            (c1.id.uuidString, c2.id.uuidString),
            (c1.id.uuidString, c3.id.uuidString),
            (c2.id.uuidString, c3.id.uuidString),
        ])
        XCTAssertEqual((scores[c1.id.uuidString] ?? 0) + (scores[c3.id.uuidString] ?? 0), 0.0, accuracy: 1e-5)
        XCTAssertLessThanOrEqual(abs(PairwiseRanker.withinTierAdjustment(theta: 10.0)), 0.25)

        let next = PairwiseRanker.nextOpponents(for: c3.id, in: .loved, coffees: store.coffees, comparisons: store.pairwiseComparisons, limit: 2)
        XCTAssertEqual(next.count, 2)

        XCTAssertTrue(store.deleteCoffee(c2.id))
        XCTAssertEqual(store.pairwiseComparisons.count, 1)
    }

    func testLiveTasteProfileBuilderMergesPostBaselineWithoutDoubleCountingPreBaseline() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json")
        let baseline = try BeanExplorerProfile.decode(Data(contentsOf: url))

        let preDate = Date(timeIntervalSince1970: 1_000_000)
        let postDate = Date().addingTimeInterval(3600 * 24 * 365)
        let preCoffee = Coffee(
            addedAt: preDate,
            roaster: "R", name: "Old Bean", origin: "Ethiopia", variety: "Heirloom",
            process: "Washed", flavorNotes: ["Jasmine"], verdict: .liked
        )
        let preLog = BrewLog(coffeeID: preCoffee.id, date: preDate, verdict: .liked, tastingNote: "")
        let postCoffee1 = Coffee(
            addedAt: postDate,
            roaster: "Heart Roasters", name: "New Batian", origin: "Kenya", variety: "Batian",
            process: "Washed", flavorNotes: ["Cloudberry", "Peach"], verdict: .loved
        )
        let postLog1 = BrewLog(coffeeID: postCoffee1.id, date: postDate, verdict: .loved, tastingNote: "Juicy berries")
        let postLog2 = BrewLog(coffeeID: postCoffee1.id, date: postDate.addingTimeInterval(60), verdict: .loved, tastingNote: "Clean cup")

        let store = CoffeeJournalStore(
            coffees: [preCoffee, postCoffee1],
            brewLogs: [preLog, postLog1, postLog2]
        )
        let result = LiveTasteProfileBuilder.effectiveProfile(baseline: baseline, store: store)
        XCTAssertEqual(result.addedEntitiesCount, 1)
        XCTAssertEqual(result.addedRatedObservationsCount, 2)
        XCTAssertEqual(
            result.effectiveProfile.evidenceBase.ratedEntities,
            (baseline.evidenceBase.ratedEntities ?? 0) + 1
        )
        XCTAssertEqual(
            result.effectiveProfile.statistics.varietyStats.first { $0.feature == "Batian" }?.n,
            (baseline.statistics.varietyStats.first { $0.feature == "Batian" }?.n ?? 0) + 1
        )
        XCTAssertNotEqual(result.liveSignature, baseline.profileId)
        XCTAssertNoThrow(try BeanExplorerScorer(profile: result.effectiveProfile))
    }

    func testDeletingBagWithoutRatedLogPreservesCoffeeVerdict() {
        let coffee = Coffee(
            roaster: "R",
            name: "Two-Bag Lot",
            origin: "Ethiopia",
            variety: "Gesha",
            process: "Washed",
            flavorNotes: ["Peach"],
            verdict: .loved
        )
        let bagWithRatedLog = CoffeeBag(coffeeID: coffee.id, totalGrams: 250, remainingGrams: 100)
        let bagWithUnratedLog = CoffeeBag(coffeeID: coffee.id, totalGrams: 250, remainingGrams: 250)
        let ratedLog = BrewLog(coffeeID: coffee.id, bagID: bagWithRatedLog.id, verdict: .loved, tastingNote: "Floral")
        let unratedLog = BrewLog(coffeeID: coffee.id, bagID: bagWithUnratedLog.id, verdict: nil, tastingNote: "Dial in")
        let store = CoffeeJournalStore(
            coffees: [coffee],
            bags: [bagWithRatedLog, bagWithUnratedLog],
            brewLogs: [ratedLog, unratedLog]
        )

        XCTAssertTrue(store.deleteBag(bagWithUnratedLog.id))
        XCTAssertEqual(store.coffees.first(where: { $0.id == coffee.id })?.verdict, .loved)

        // When no rated log ever existed on a legacy rated coffee, deleting an empty bag preserves verdict.
        let legacyCoffee = Coffee(
            roaster: "R",
            name: "Legacy Rated Lot",
            origin: "Kenya",
            variety: "SL28",
            process: "Washed",
            flavorNotes: ["Berry"],
            verdict: .loved
        )
        let emptyBag1 = CoffeeBag(coffeeID: legacyCoffee.id, totalGrams: 250, remainingGrams: 100)
        let emptyBag2 = CoffeeBag(coffeeID: legacyCoffee.id, totalGrams: 250, remainingGrams: 250)
        let legacyStore = CoffeeJournalStore(coffees: [legacyCoffee], bags: [emptyBag1, emptyBag2])
        XCTAssertTrue(legacyStore.deleteBag(emptyBag2.id))
        XCTAssertEqual(legacyStore.coffees.first(where: { $0.id == legacyCoffee.id })?.verdict, .loved)

        // Deleting the bag that owns the only rated log still recomputes verdict cleanly.
        XCTAssertTrue(store.deleteBag(bagWithRatedLog.id))
        XCTAssertTrue(store.coffees.contains(where: { $0.id == coffee.id }) == false)
    }

    func testLiveTasteProfileBuilderSignatureTracksFlavorChangesAndTalliesLogVerdicts() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json")
        let baseline = try BeanExplorerProfile.decode(Data(contentsOf: url))

        let postDate = Date().addingTimeInterval(3600 * 24 * 365)
        let peachCoffee = Coffee(
            addedAt: postDate,
            roaster: "Custom Roaster",
            name: "Split Verdict Lot",
            origin: "Colombia",
            variety: "Caturra",
            process: "Washed",
            flavorNotes: ["Peach"],
            verdict: .loved
        )
        let lovedLog = BrewLog(coffeeID: peachCoffee.id, date: postDate, verdict: .loved, tastingNote: "Juicy peach")
        let dislikedLog = BrewLog(coffeeID: peachCoffee.id, date: postDate.addingTimeInterval(60), verdict: .disliked, tastingNote: "Astringent")

        let storePeach = CoffeeJournalStore(
            coffees: [peachCoffee],
            brewLogs: [lovedLog, dislikedLog]
        )
        let resultPeach = LiveTasteProfileBuilder.effectiveProfile(baseline: baseline, store: storePeach)
        XCTAssertEqual(
            resultPeach.effectiveProfile.evidenceBase.ratingDistribution["Loved"],
            (baseline.evidenceBase.ratingDistribution["Loved"] ?? 0) + 1
        )
        XCTAssertEqual(
            resultPeach.effectiveProfile.evidenceBase.ratingDistribution["Disliked"],
            (baseline.evidenceBase.ratingDistribution["Disliked"] ?? 0) + 1
        )

        var jasmineCoffee = peachCoffee
        jasmineCoffee.flavorNotes = ["Jasmine"]
        let storeJasmine = CoffeeJournalStore(
            coffees: [jasmineCoffee],
            brewLogs: [lovedLog, dislikedLog]
        )
        let resultJasmine = LiveTasteProfileBuilder.effectiveProfile(baseline: baseline, store: storeJasmine)
        XCTAssertNotEqual(resultJasmine.liveSignature, resultPeach.liveSignature)

        let peachCandidate = BeanExplorerScoreCandidate(
            id: "peach_probe",
            roaster: "Other Roaster",
            name: "Peach Probe",
            origin: "Ethiopia",
            process: "Washed",
            descriptors: ["Peach"],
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
        let scorePeach = try XCTUnwrap(BeanExplorerScorer(profile: resultPeach.effectiveProfile).compare([peachCandidate]).ranking.first)
        let scoreJasmine = try XCTUnwrap(BeanExplorerScorer(profile: resultJasmine.effectiveProfile).compare([peachCandidate]).ranking.first)
        XCTAssertNotEqual(scorePeach.fit, scoreJasmine.fit)
    }

    private func makeCoffee(roaster: String, name: String) -> Coffee {
        Coffee(
            roaster: roaster,
            name: name,
            origin: "Origin",
            variety: "Variety",
            process: "Process",
            flavorNotes: ["Peach"]
        )
    }

    private func finishedBag(for coffee: Coffee, at timestamp: TimeInterval) -> CoffeeBag {
        CoffeeBag(
            coffeeID: coffee.id,
            totalGrams: 250,
            remainingGrams: 0,
            status: .finished,
            finishedAt: Date(timeIntervalSince1970: timestamp)
        )
    }

    private func copyCoffee(
        _ coffee: Coffee,
        name: String? = nil,
        farm: String? = nil,
        variety: String? = nil,
        flavorNotes: [String]? = nil
    ) -> Coffee {
        Coffee(
            roaster: coffee.roaster,
            name: name ?? coffee.name,
            origin: coffee.origin,
            farm: farm ?? coffee.farm,
            variety: variety ?? coffee.variety,
            process: coffee.process,
            flavorNotes: flavorNotes ?? coffee.flavorNotes,
            verdict: coffee.verdict,
            notes: coffee.notes,
            flavorArtwork: coffee.flavorArtwork
        )
    }
}
