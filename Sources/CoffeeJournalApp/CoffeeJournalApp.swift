import CoffeeJournalCore
import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

@main
struct CoffeeJournalApp: App {
    @State private var store: CoffeeJournalStore

    init() {
        #if canImport(UIKit)
        ArkKeychain.seedFromDebugEnvironment()
        #endif
        ReleaseIdentityReceipt.refresh()
        let loadedStore = CoffeeJournalPersistence.loadStore()
        loadedStore.onChange = { snapshot in
            CoffeeJournalPersistence.save(snapshot)
        }
        loadedStore.recoverArtworkJobs()
#if os(iOS)
        FlavorArtworkBackgroundCoordinator.shared.register(store: loadedStore)
#endif
        _store = State(initialValue: loadedStore)
    }

    var body: some Scene {
        WindowGroup {
            CoffeeJournalRootView(store: store)
        }
    }
}

struct CoffeeJournalRootView: View {
    let store: CoffeeJournalStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var isRequestingFlavorArtwork = false
    @State private var didRequestActiveArtworkRefresh = false

    var body: some View {
        TabView {
            NavigationStack {
                JournalView(store: store)
            }
            .tabItem {
                Label("Journal", systemImage: "book.pages")
            }

            NavigationStack {
                BeansView(store: store)
            }
            .tabItem {
                Label("Beans", systemImage: "leaf")
            }

            NavigationStack {
                TasteView(store: store)
            }
            .tabItem {
                Label("Taste", systemImage: "chart.xyaxis.line")
            }
        }
        .tint(CoffeeTheme.accent)
        .task {
            ReleaseIdentityReceipt.refresh()
            #if DEBUG && canImport(UIKit)
            if ProcessInfo.processInfo.arguments.contains("--refresh-current-artwork") {
                await refreshCurrentArtwork()
                return
            }
            #endif
            await requestMissingFlavorArtwork()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            ReleaseIdentityReceipt.refresh()
            #if DEBUG && canImport(UIKit)
            if ProcessInfo.processInfo.arguments.contains("--refresh-current-artwork") { return }
            #endif
            Task {
                await requestMissingFlavorArtwork()
            }
        }
    }

    #if DEBUG && canImport(UIKit)
    @MainActor
    private func refreshCurrentArtwork() async {
        guard !didRequestActiveArtworkRefresh else { return }
        didRequestActiveArtworkRefresh = true
        guard let config = try? CoffeeAPIConfiguration.load(.artwork) else { return }
        var seen = Set<UUID>()
        let coffees = store.activeBags.compactMap { bag -> Coffee? in
            guard seen.insert(bag.coffeeID).inserted,
                  let coffee = store.coffee(for: bag.coffeeID),
                  coffee.artworkInputSignature != nil,
                  coffee.flavorArtwork?.model != config.model || coffee.flavorArtwork.map({
                      !FlavorArtworkGenerator.filesExist(for: $0)
                  }) == true else { return nil }
            return coffee
        }
        guard let first = coffees.first else { return }
        // Verify that the phone can reach the selected provider before fanning out.
        await refreshArtwork(for: first)
        guard store.coffee(for: first.id)?.flavorArtwork?.model == config.model else { return }
        let remaining = Array(coffees.dropFirst())
        for start in stride(from: 0, to: remaining.count, by: 3) {
            guard !Task.isCancelled else { return }
            let batch = remaining[start..<min(start + 3, remaining.count)]
            let workers = batch.map { coffee in
                Task { @MainActor in await refreshArtwork(for: coffee) }
            }
            for worker in workers {
                await worker.value
            }
        }
    }

    @MainActor
    private func refreshArtwork(for coffee: Coffee) async {
        guard let requestID = store.queueArtworkGeneration(
            coffeeID: coffee.id, replacingCurrentRequest: true, resetDeferredFailures: true, forceGeneration: true
        ) else { return }
        await generateFlavorArtwork(
            for: coffee.id, requestID: requestID, in: store, source: "refresh-current-artwork", force: true
        )
    }
    #endif

    @MainActor
    private func requestMissingFlavorArtwork() async {
        guard !isRequestingFlavorArtwork else { return }
        isRequestingFlavorArtwork = true
        defer { isRequestingFlavorArtwork = false }

#if canImport(UIKit)
        let missingFiles = store.coffees.filter { coffee in
            guard !coffee.flavorNotes.isEmpty, let artwork = coffee.flavorArtwork else {
                return false
            }
            return !FlavorArtworkGenerator.filesExist(for: artwork)
        }
#else
        let missingFiles: [Coffee] = []
#endif

        for coffee in missingFiles {
            _ = store.queueArtworkGeneration(
                coffeeID: coffee.id,
                replacingCurrentRequest: true
            )
        }

#if os(iOS)
        FlavorArtworkBackgroundCoordinator.shared.startDueForegroundWork(
            store: store,
            source: "app-start-scan"
        )
#else
        for coffee in store.coffeesNeedingArtworkGeneration() {
            enqueueFlavorArtworkGeneration(
                for: coffee.id,
                in: store,
                source: "app-start-scan"
            )
        }
#endif
    }
}

enum ReleaseIdentityReceipt {
    static func refresh() {
        let temporary = FileManager.default.temporaryDirectory
        let challengeURL = temporary.appendingPathComponent("release-challenge.json")
        let receiptURL = temporary.appendingPathComponent("release-identity.json")
        try? FileManager.default.removeItem(at: receiptURL)
        guard
            let challengeData = try? Data(contentsOf: challengeURL),
            let challenge = try? JSONSerialization.jsonObject(with: challengeData) as? [String: String],
            let nonce = challenge["nonce"],
            !nonce.isEmpty
        else { return }
        let payload = [
            "nonce": nonce,
            "release_source_identity": BeanExplorerGeneratedContract.releaseSourceIdentity,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            return
        }
        try? data.write(to: receiptURL, options: [.atomic])
    }
}

enum CoffeeJournalPersistence {
    private static let folderName = "CoffeeJournal"
    private static let fileName = "store.json"

    static func loadStore() -> CoffeeJournalStore {
        do {
            let data = try Data(contentsOf: storeURL())
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let snapshot = try decoder.decode(CoffeeJournalSnapshot.self, from: data)
            return CoffeeJournalStore(snapshot: snapshot)
        } catch {
            debugLog("Starting with an empty store: \(error.localizedDescription)")
            return CoffeeJournalStore()
        }
    }

    static func save(_ snapshot: CoffeeJournalSnapshot) {
        do {
            let url = try storeURL()
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: [.atomic])
        } catch {
            debugLog("Failed to save store: \(error.localizedDescription)")
        }
    }

    private static func storeURL() throws -> URL {
        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return applicationSupport
            .appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    private static func debugLog(_ message: String) {
        #if DEBUG
        print("[CoffeeJournalPersistence] \(message)")
        #endif
    }
}

enum CoffeeTheme {
    #if canImport(UIKit)
    static let background = adaptive(
        light: UIColor(red: 0.98, green: 0.96, blue: 0.92, alpha: 1),
        dark: UIColor(red: 0.07, green: 0.06, blue: 0.05, alpha: 1)
    )
    static let card = adaptive(
        light: UIColor(red: 1.0, green: 0.99, blue: 0.96, alpha: 1),
        dark: UIColor(red: 0.12, green: 0.10, blue: 0.08, alpha: 1)
    )
    static let accent = adaptive(
        light: UIColor(red: 0.47, green: 0.24, blue: 0.10, alpha: 1),
        dark: UIColor(red: 0.91, green: 0.62, blue: 0.39, alpha: 1)
    )
    static let subtle = adaptive(
        light: UIColor(red: 0.57, green: 0.50, blue: 0.43, alpha: 1),
        dark: UIColor(red: 0.68, green: 0.62, blue: 0.56, alpha: 1)
    )
    static let divider = adaptive(
        light: UIColor(red: 0.87, green: 0.82, blue: 0.75, alpha: 1),
        dark: UIColor(red: 0.27, green: 0.23, blue: 0.19, alpha: 1)
    )

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
    #else
    static let background = Color(red: 0.98, green: 0.96, blue: 0.92)
    static let card = Color(red: 1.0, green: 0.99, blue: 0.96)
    static let accent = Color(red: 0.47, green: 0.24, blue: 0.10)
    static let subtle = Color(red: 0.57, green: 0.50, blue: 0.43)
    static let divider = Color(red: 0.87, green: 0.82, blue: 0.75)
    #endif
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(CoffeeTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(CoffeeTheme.divider, lineWidth: 1)
            )
    }
}

extension View {
    func coffeeCard() -> some View {
        modifier(CardBackground())
    }
}

extension Date {
    var shortCoffeeDate: String {
        formatted(.dateTime.month(.abbreviated).day())
    }
}

extension Double {
    var gramsText: String {
        "\(Int(self.rounded()))g"
    }
}
