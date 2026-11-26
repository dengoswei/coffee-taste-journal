import CoffeeJournalCore
import SwiftUI
import UIKit
import XCTest
@testable import Coffee_Journal

@MainActor
final class DrinkingWindowAppTests: XCTestCase {
    func testCatalogIsBundledAndSourceScoped() throws {
        let catalog = try DrinkingGuidanceCatalog.load()
        XCTAssertFalse(catalog.rules.isEmpty)
        XCTAssertTrue(catalog.rules.allSatisfy(\.isValid))
        let coffee = bean(roaster: "La Cabra")
        let bag = CoffeeBag(coffeeID: coffee.id, totalGrams: 250, remainingGrams: 100)
        let guidance = DrinkingGuidanceCatalog.guidance(coffee: coffee, bag: bag)
        XCTAssertEqual(guidance.minimumRest.days, 10)
        XCTAssertEqual(guidance.bestBefore?.basis, .estimate)
        XCTAssertNil(guidance.bestBefore?.rule, "Cafe usage at 3–6 weeks supplies no official end.")
        let sample = bean(roaster: "Sample")
        XCTAssertEqual(DrinkingGuidanceCatalog.guidance(coffee: sample, bag: bag).minimumRest.basis, .estimate)
    }

    func testCompactCardsRenderAllStagesAndKeepDayMarkers() throws {
        let now = Date()
        let coffee = bean(roaster: "Elm")
        let days = [3, 10, 24, 50, 89, 90]
        let bags = days.map { day in
            CoffeeBag(coffeeID: coffee.id, roastDate: Calendar.current.date(byAdding: .day, value: -day, to: now),
                      totalGrams: 250, remainingGrams: 142)
        }
        let store = CoffeeJournalStore(coffees: [coffee], bags: bags)
        let before = store.snapshot
        for bag in bags {
            let window = DrinkingWindow(roastDate: bag.roastDate, now: now,
                                       guidance: DrinkingGuidanceCatalog.guidance(coffee: coffee, bag: bag))
            let renderer = ImageRenderer(content: ActiveBeanRow(store: store, bag: bag, now: now)
                .padding(12).frame(width: 350)
                .background(DrinkingCardPalette(window: window, scheme: .light).background))
            let image = try XCTUnwrap(renderer.uiImage)
            XCTAssertLessThan(image.size.height, 135, "The card should remain compact at the normal text size.")
            XCTAssertEqual(image.size.width, 350)
            let attachment = XCTAttachment(image: image)
            attachment.name = "Compact bean card \(window.dayLabel)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertEqual(store.snapshot, before)
    }

    func testBeansListAndDetailsReadExistingStoreWithoutWriting() throws {
        let store = CoffeeJournalPersistence.loadStore()
        guard !store.activeBags.isEmpty else { throw XCTSkip("No existing active bags in this test container.") }
        let before = store.snapshot
        var writes = 0
        let previous = store.onChange
        store.onChange = { _ in writes += 1 }
        defer { store.onChange = previous }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousWindow = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: NavigationStack { BeansView(store: store) })
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer { window.isHidden = true; previousWindow?.makeKeyAndVisible() }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Current Drinking native list"
        attachment.lifetime = .keepAlways
        add(attachment)
        for bag in store.activeBags {
            let coffee = try XCTUnwrap(store.coffee(for: bag.coffeeID))
            _ = DrinkingGuidanceCatalog.guidance(coffee: coffee, bag: bag)
            let detail = UIHostingController(rootView: NavigationStack {
                BeanDetailView(store: store, coffeeID: coffee.id, bagID: bag.id)
            })
            detail.loadViewIfNeeded()
            detail.view.frame = window.bounds
            detail.view.layoutIfNeeded()
        }
        XCTAssertEqual(writes, 0)
        XCTAssertEqual(store.snapshot, before)
    }

    func testUnknownAndLongAgeColourStopsStayWithinDisplay() {
        let coffee = bean(roaster: "Unlisted Roaster")
        let bag = CoffeeBag(coffeeID: coffee.id, totalGrams: 250, remainingGrams: 100)
        let guidance = DrinkingGuidanceCatalog.guidance(coffee: coffee, bag: bag)
        let now = Date()
        for age in [nil, 0, 14, 60, 89, 90, 400] {
            let roast = age.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }
            let window = DrinkingWindow(roastDate: roast, now: now, guidance: guidance)
            XCTAssertEqual(window.stage == .fading, (age ?? 0) >= 90)
            for scheme in [ColorScheme.light, .dark] {
                let stops = DrinkingCardPalette(window: window, scheme: scheme).stops.map(\.location)
                XCTAssertEqual(stops, stops.sorted())
                XCTAssertTrue(stops.allSatisfy { (0...1).contains($0) })
            }
        }
    }

    func testDefaultVerdictIsDisplayOnlyAndRequiresNoTasteMemory() {
        var coffee = bean(roaster: "Example")
        let store = CoffeeJournalStore(coffees: [coffee])
        let before = store.snapshot
        XCTAssertEqual(beanVerdictLabel(for: coffee, in: store.brewLogs), "OK (default)")
        XCTAssertEqual(store.snapshot, before)
        XCTAssertNil(store.coffee(for: coffee.id)?.verdict)

        var log = BrewLog(coffeeID: coffee.id, tastingNote: "")
        XCTAssertEqual(beanVerdictLabel(for: coffee, in: [log]), "OK (default)")
        log.tastingNote = "Floral"
        XCTAssertNil(beanVerdictLabel(for: coffee, in: [log]))

        coffee.verdict = .disliked
        XCTAssertEqual(beanVerdictLabel(for: coffee, in: [log]), Verdict.disliked.rawValue)
        XCTAssertEqual(beanVerdictLabel(for: coffee, in: []), Verdict.disliked.rawValue)
    }

    private func bean(roaster: String) -> Coffee {
        Coffee(roaster: roaster, name: "Example", origin: "Ethiopia", variety: "Gesha", process: "Washed", flavorNotes: [])
    }
}
