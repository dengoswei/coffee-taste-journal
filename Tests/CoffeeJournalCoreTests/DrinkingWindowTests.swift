import CoffeeJournalCore
import XCTest

final class DrinkingWindowTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return value
    }
    private let roast = ISO8601DateFormatter().date(from: "2026-09-01T00:00:00+08:00")!
    private func coffee(_ roaster: String = "Example") -> Coffee {
        Coffee(roaster: roaster, name: "Lot A", origin: "Ethiopia", variety: "Gesha", process: "Washed", flavorNotes: [])
    }
    private func rule(min: Int? = 14, start: Int? = 21, end: Int? = 42) -> DrinkingGuidanceRule {
        DrinkingGuidanceRule(roasterAliases: ["Example"], minimumRestDays: min,
            bestAfterDays: start, bestBeforeDays: end,
            sourceURL: URL(string: "https://example.com/rest")!, sourceTitle: "Test source",
            checkedOn: "2026-10-21", scope: "Filter", evidence: "Synthetic test guidance")
    }
    private func window(day: Int, bag: CoffeeBag? = nil, rules: [DrinkingGuidanceRule]? = nil) -> DrinkingWindow {
        let coffee = coffee()
        let bag = bag ?? CoffeeBag(coffeeID: coffee.id, roastDate: roast, totalGrams: 250, remainingGrams: 120)
        let now = calendar.date(byAdding: .day, value: day, to: roast)!
        return DrinkingWindow(roastDate: bag.roastDate, now: now, calendar: calendar,
            guidance: .resolve(coffee: coffee, bag: bag, rules: rules ?? [rule()]))
    }

    func testGuidanceForOneCuratedRoasterSpellingAppliesToTheOthersOnly() {
        let guidance = DrinkingGuidanceRule(roasterAliases: ["TERRAFORM"], minimumRestDays: 9,
            sourceURL: URL(string: "https://example.com/rest")!, sourceTitle: "Test source",
            checkedOn: "2026-10-31", scope: "Filter", evidence: "Synthetic test guidance")
        func rest(_ roaster: String) -> Int {
            let coffee = coffee(roaster)
            let bag = CoffeeBag(coffeeID: coffee.id, roastDate: roast, totalGrams: 250, remainingGrams: 120)
            return DrinkingGuidance.resolve(coffee: coffee, bag: bag, rules: [guidance]).minimumRest.days
        }
        for spelling in ["启程拓殖", "啟程拓殖", "TERRAFORM", "TERRAFORM COFFEE ROASTERS"] {
            XCTAssertEqual(rest(spelling), 9, spelling)
        }
        XCTAssertEqual(rest("Terra Coffee"), 14)
    }

    func testRestAndInclusiveWindowBoundaries() {
        XCTAssertEqual(window(day: 0).stage, .resting)
        XCTAssertEqual(window(day: 13).statusText, "Resting · 1d to go")
        XCTAssertEqual(window(day: 14).stage, .developing)
        XCTAssertEqual(window(day: 20).stage, .developing)
        XCTAssertEqual(window(day: 21).stage, .suggested)
        XCTAssertEqual(window(day: 42).stage, .suggested)
        XCTAssertEqual(window(day: 43).stage, .beyond)
    }

    func testDisplayCapsPositionButKeepsActualAgeAndGuidance() {
        XCTAssertEqual(window(day: 30).markerFraction, 0.5)
        XCTAssertEqual(window(day: 60).dayLabel, "D60")
        XCTAssertEqual(window(day: 89).markerFraction, 1)
        XCTAssertEqual(window(day: 89).dayLabel, "D89 →")
        XCTAssertEqual(window(day: 120).markerFraction, 1)
        let extended = window(day: 89, rules: [rule(end: 100)])
        XCTAssertEqual(extended.stage, .suggested)
        XCTAssertEqual(extended.guidance.bestBefore?.days, 100)
    }

    func testDefaultPeakAndFadeAdvisoryBoundaries() {
        let fallback = window(day: 14, rules: [])
        XCTAssertEqual(fallback.guidance.minimumRest.days, 14)
        XCTAssertEqual(fallback.guidance.minimumRest.basis, .estimate)
        XCTAssertEqual(fallback.guidance.bestAfter?.basis, .estimate)
        XCTAssertEqual(fallback.guidance.bestBefore?.basis, .estimate)
        for (day, stage) in [(13, .resting), (14, .developing), (20, .developing), (21, .suggested),
                             (42, .suggested), (43, .beyond), (89, .beyond), (90, .fading), (120, .fading)]
            as [(Int, DrinkingWindow.Stage)] {
            XCTAssertEqual(window(day: day, rules: []).stage, stage, "D\(day)")
        }

        let minimumOnly = window(day: 21, rules: [rule(min: 10, start: nil, end: nil)])
        XCTAssertEqual(minimumOnly.stage, .suggested)
        XCTAssertEqual(minimumOnly.guidance.minimumRest.basis, .official)
        XCTAssertEqual(minimumOnly.guidance.bestBefore?.basis, .estimate)
    }

    func testEstimateRespectsOfficialBoundariesAndSavedRest() {
        let official = [rule(min: 7, start: 14, end: 100)]
        XCTAssertEqual(window(day: 100, rules: official).stage, .suggested)
        XCTAssertEqual(window(day: 101, rules: official).stage, .fading)
        let startOnly = [rule(min: 14, start: 35, end: nil)]
        XCTAssertNil(window(day: 42, rules: startOnly).guidance.bestBefore)
        XCTAssertEqual(window(day: 42, rules: startOnly).stage, .ready)
        let endOnly = [rule(min: 14, start: nil, end: 35)]
        XCTAssertNil(window(day: 21, rules: endOnly).guidance.bestAfter)
        XCTAssertEqual(window(day: 36, rules: endOnly).stage, .beyond)

        var bag = CoffeeBag(coffeeID: UUID(), roastDate: roast, totalGrams: 250, remainingGrams: 100, restDays: 28)
        let saved = window(day: 28, bag: bag, rules: [])
        XCTAssertEqual(saved.guidance.bestAfter?.days, 28)
        XCTAssertEqual(saved.stage, .suggested)
        bag.restDays = 45
        let afterPeak = window(day: 45, bag: bag, rules: [])
        XCTAssertNil(afterPeak.guidance.bestBefore)
        XCTAssertEqual(afterPeak.stage, .ready)
    }

    func testExplicitDarkRoastDoesNotInheritLightRoastPeak() {
        var coffee = coffee()
        coffee.sellerSensoryArchive = .bestEffort(roastLevel: "Dark roast")
        let bag = CoffeeBag(coffeeID: coffee.id, totalGrams: 250, remainingGrams: 100)
        let guidance = DrinkingGuidance.resolve(coffee: coffee, bag: bag, rules: [])
        XCTAssertNil(guidance.bestAfter)
        XCTAssertNil(guidance.bestBefore)
        XCTAssertEqual(guidance.flavorFadeAdvisoryDay, 90)
    }

    func testMissingAndFutureDatesDoNotShowReadyMarkers() {
        let bag = CoffeeBag(coffeeID: UUID(), totalGrams: 250, remainingGrams: 100)
        XCTAssertEqual(window(day: 24, bag: bag).stage, .unknownDate)
        XCTAssertNil(window(day: 24, bag: bag).markerFraction)
        XCTAssertEqual(window(day: -1).stage, .futureDate)
        XCTAssertNil(window(day: -1).markerFraction)
    }

    func testCalendarDaysRespectMidnightAndDaylightSaving() {
        var local = calendar
        local.timeZone = TimeZone(identifier: "America/New_York")!
        let formatter = ISO8601DateFormatter()
        let bag = CoffeeBag(coffeeID: UUID(), totalGrams: 250, remainingGrams: 100)
        let guidance = DrinkingGuidance.resolve(coffee: coffee(), bag: bag, rules: [])
        // Only 23 hours pass across this local calendar day.
        let value = DrinkingWindow(roastDate: formatter.date(from: "2026-03-08T00:00:00-05:00"),
            now: formatter.date(from: "2026-03-09T00:00:00-04:00")!, calendar: local, guidance: guidance)
        XCTAssertEqual(value.ageDays, 1)
        let midnight = DrinkingWindow(roastDate: formatter.date(from: "2026-09-01T23:59:00+08:00"),
            now: formatter.date(from: "2026-09-02T00:01:00+08:00")!, calendar: calendar, guidance: guidance)
        XCTAssertEqual(midnight.ageDays, 1)
    }

    func testSpecificProductPrecedesBrandAndScopeRequiresExplicitEvidence() {
        let bean = coffee()
        let bag = CoffeeBag(coffeeID: bean.id, totalGrams: 250, remainingGrams: 100)
        var specific = rule(min: 7, start: nil, end: nil)
        specific.productNames = ["Lot A"]
        let result = DrinkingGuidance.resolve(coffee: bean, bag: bag, rules: [rule(), specific])
        XCTAssertEqual(result.minimumRest.days, 7)
        XCTAssertEqual(result.bestBefore?.days, 42)
        specific.roastLevels = ["light"]
        XCTAssertEqual(DrinkingGuidance.resolve(coffee: bean, bag: bag, rules: [specific]).minimumRest.basis, .estimate)
        var explicit = bean
        explicit.sellerSensoryArchive = .bestEffort(roastLevel: "Light roast")
        XCTAssertEqual(DrinkingGuidance.resolve(coffee: explicit, bag: bag, rules: [specific]).minimumRest.days, 7)
        XCTAssertEqual(DrinkingGuidance.resolve(coffee: coffee("Other Example"), bag: bag, rules: [rule()]).minimumRest.basis, .estimate)
    }

    func testSavedRestWinsAndConflictingRangesAreNotClamped() {
        let bean = coffee()
        var bag = CoffeeBag(coffeeID: bean.id, totalGrams: 250, remainingGrams: 100, restDays: 50)
        let result = DrinkingGuidance.resolve(coffee: bean, bag: bag, rules: [rule()])
        XCTAssertEqual(result.minimumRest.basis, .savedBag)
        XCTAssertEqual(result.minimumRest.days, 50)
        XCTAssertTrue(result.hasConflictingWindow)
        XCTAssertNil(result.bestBefore)
        bag.restDays = 0
        XCTAssertEqual(DrinkingGuidance.resolve(coffee: bean, bag: bag, rules: [rule()]).minimumRest.days, 0)
        bag.restDays = -1
        XCTAssertEqual(DrinkingGuidance.resolve(coffee: bean, bag: bag, rules: [rule()]).minimumRest.days, 14)
        XCTAssertFalse(rule(min: 50).isValid)
    }

    func testReadingGuidancePreservesSnapshotAndLegacyBagSettings() throws {
        let bean = coffee()
        let bag = CoffeeBag(coffeeID: bean.id, roastDate: roast, totalGrams: 250, remainingGrams: 100, restDays: 9)
        let store = CoffeeJournalStore(coffees: [bean], bags: [bag])
        let before = store.snapshot
        _ = DrinkingGuidance.resolve(coffee: bean, bag: bag, rules: [rule()])
        XCTAssertEqual(store.snapshot, before)
        let encoded = try JSONEncoder().encode(bag)
        XCTAssertEqual(try JSONDecoder().decode(CoffeeBag.self, from: encoded).restDays, 9)
    }
}
