import Foundation
import Observation

public struct CoffeeJournalSnapshot: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var coffees: [Coffee]
    public var bags: [CoffeeBag]
    public var brewLogs: [BrewLog]
    public var pairwiseComparisons: [PairwiseComparison]

    public init(
        schemaVersion: Int = 3,
        coffees: [Coffee],
        bags: [CoffeeBag],
        brewLogs: [BrewLog],
        pairwiseComparisons: [PairwiseComparison] = []
    ) {
        self.schemaVersion = schemaVersion
        self.coffees = coffees
        self.bags = bags
        self.brewLogs = brewLogs
        self.pairwiseComparisons = pairwiseComparisons
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, coffees, bags, brewLogs, pairwiseComparisons
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 3
        self.coffees = try container.decode([Coffee].self, forKey: .coffees)
        self.bags = try container.decode([CoffeeBag].self, forKey: .bags)
        self.brewLogs = try container.decode([BrewLog].self, forKey: .brewLogs)
        self.pairwiseComparisons = try container.decodeIfPresent([PairwiseComparison].self, forKey: .pairwiseComparisons) ?? []
    }
}

public struct PastCoffeeRecord: Identifiable, Equatable, Sendable {
    public var id: UUID { coffee.id }
    public let coffee: Coffee
    public let latestFinishedAt: Date?
    public let legacyOrder: Int
    public let coffeeOrder: Int
    public let roasterKey: String
    public let displayRoaster: String
    public let finishedBagCount: Int
}

public struct PastRoasterGroup: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let displayName: String
    public let coffeeCount: Int
    public let latestCoffeeName: String
    public let latestFinishedAt: Date?
}

@Observable
public final class CoffeeJournalStore {
    public private(set) var coffees: [Coffee]
    public private(set) var bags: [CoffeeBag]
    public private(set) var brewLogs: [BrewLog]
    public private(set) var pairwiseComparisons: [PairwiseComparison]
    @ObservationIgnored public var onChange: ((CoffeeJournalSnapshot) -> Void)?

    public init(
        coffees: [Coffee] = [],
        bags: [CoffeeBag] = [],
        brewLogs: [BrewLog] = [],
        pairwiseComparisons: [PairwiseComparison] = []
    ) {
        self.coffees = coffees
        self.bags = bags
        self.brewLogs = brewLogs
        self.pairwiseComparisons = pairwiseComparisons
    }

    public convenience init(snapshot: CoffeeJournalSnapshot) {
        self.init(
            coffees: snapshot.coffees,
            bags: snapshot.bags,
            brewLogs: snapshot.brewLogs,
            pairwiseComparisons: snapshot.pairwiseComparisons
        )
    }

    public var snapshot: CoffeeJournalSnapshot {
        CoffeeJournalSnapshot(
            coffees: coffees,
            bags: bags,
            brewLogs: brewLogs,
            pairwiseComparisons: pairwiseComparisons
        )
    }

    public var activeBags: [CoffeeBag] {
        bags
            .enumerated()
            .filter { $0.element.status == .active && $0.element.remainingGrams > 0 }
            .sorted { lhs, rhs in
                switch (lhs.element.roastDate, rhs.element.roastDate) {
                case let (leftDate?, rightDate?):
                    return leftDate == rightDate ? lhs.offset < rhs.offset : leftDate < rightDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.offset < rhs.offset
                }
            }
            .map(\.element)
    }

    public var finishedBags: [CoffeeBag] {
        bags
            .enumerated()
            .filter { $0.element.isFinished }
            .sorted { lhs, rhs in
                switch (lhs.element.finishedAt, rhs.element.finishedAt) {
                case let (left?, right?):
                    return left == right ? lhs.offset > rhs.offset : left > right
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.offset > rhs.offset
                }
            }
            .map(\.element)
    }

    public var recentLogs: [BrewLog] {
        brewLogs.sorted { $0.date > $1.date }
    }

    public func coffeesNeedingArtworkGeneration(at date: Date = Date()) -> [Coffee] {
        coffees.filter { coffee in
            guard coffee.artworkInputSignature != nil,
                  coffee.artworkJob?.status == .queued else {
                return false
            }
            guard let nextRetryAt = coffee.artworkJob?.nextRetryAt else {
                return true
            }
            return nextRetryAt <= date
        }
    }

    @discardableResult
    public func addCoffee(from draft: BagScanDraft) -> CoffeeBag {
        let matchedCoffee = matchingCoffee(for: draft.coffee)
        let coffeeID = matchedCoffee?.id ?? draft.coffee.id
        if let matchedCoffee,
           let incomingArchive = draft.coffee.sellerSensoryArchive,
           let index = coffees.firstIndex(where: { $0.id == matchedCoffee.id }) {
            coffees[index].sellerSensoryArchive = coffees[index].sellerSensoryArchive?
                .merging(incomingArchive) ?? incomingArchive
        } else if matchedCoffee == nil {
            var newCoffee = draft.coffee
            if newCoffee.addedAt == nil {
                newCoffee.addedAt = Date()
            }
            if newCoffee.artworkInputSignature != nil, newCoffee.flavorArtwork == nil {
                newCoffee.artworkJob = ArtworkJobState(status: .queued, requestID: UUID())
            }
            coffees.append(newCoffee)
        }
        let totalGrams = draft.totalGrams ?? 0
        let isInitiallyFinished = totalGrams <= 0

        let bag = CoffeeBag(
            coffeeID: coffeeID,
            roastDate: draft.roastDate,
            totalGrams: totalGrams,
            remainingGrams: totalGrams,
            status: isInitiallyFinished ? .finished : .active,
            finishedAt: isInitiallyFinished ? Date() : nil,
            restDays: draft.restDays,
            brewAdvice: draft.brewAdvice,
            photoAssetIdentifier: draft.photoAssetIdentifier
        )
        bags.append(bag)
        persist()
        return bag
    }

    @discardableResult
    public func reactivateCoffee(
        coffeeID: UUID,
        roastDate: Date,
        totalGrams: Double,
        restDays: Int? = nil,
        brewAdvice: String = "",
        photoAssetIdentifier: String? = nil
    ) -> CoffeeBag {
        let normalizedTotalGrams = max(0, totalGrams)
        let isInitiallyFinished = normalizedTotalGrams <= 0
        let bag = CoffeeBag(
            coffeeID: coffeeID,
            roastDate: roastDate,
            totalGrams: normalizedTotalGrams,
            remainingGrams: normalizedTotalGrams,
            status: isInitiallyFinished ? .finished : .active,
            finishedAt: isInitiallyFinished ? Date() : nil,
            restDays: restDays,
            brewAdvice: brewAdvice,
            photoAssetIdentifier: photoAssetIdentifier
        )
        bags.append(bag)
        persist()
        return bag
    }

    @discardableResult
    public func logCup(
        coffeeID: UUID,
        bagID: UUID?,
        verdict: Verdict? = nil,
        tastingNote: String,
        gramsUsed: Double? = nil,
        details: BrewDetails? = nil,
        sensoryObservation: CupSensoryObservation? = nil,
        date: Date = Date()
    ) -> BrewLog {
        let log = BrewLog(
            coffeeID: coffeeID,
            bagID: bagID,
            date: date,
            verdict: verdict,
            tastingNote: tastingNote,
            gramsUsed: gramsUsed,
            details: details,
            sensoryObservation: sensoryObservation
        )
        brewLogs.append(log)

        if let bagID, let gramsUsed {
            reduceRemainingGrams(on: bagID, by: gramsUsed, at: date)
        }

        if let verdict, let coffeeIndex = coffees.firstIndex(where: { $0.id == coffeeID }) {
            coffees[coffeeIndex].verdict = mergedVerdict(existing: coffees[coffeeIndex].verdict, new: verdict)
        }

        persist()
        return log
    }

    public func finishBag(_ bagID: UUID, at date: Date = Date()) {
        guard let index = bags.firstIndex(where: { $0.id == bagID }) else { return }
        let wasFinished = bags[index].isFinished
        bags[index].remainingGrams = 0
        bags[index].status = .finished
        if !wasFinished, bags[index].finishedAt == nil {
            bags[index].finishedAt = date
        }
        persist()
    }

    public func updateCoffee(_ coffee: Coffee) {
        guard let index = coffees.firstIndex(where: { $0.id == coffee.id }) else { return }
        let previous = coffees[index]
        var updated = coffee
        if previous.artworkInputSignature != updated.artworkInputSignature {
            if updated.artworkInputSignature != nil {
                updated.artworkJob = ArtworkJobState(
                    status: .queued,
                    requestID: UUID(),
                    attemptCount: previous.artworkJob?.attemptCount ?? 0,
                    deferredFailureCount: previous.artworkJob?.deferredFailureCount ?? 0
                )
            } else {
                updated.artworkJob = nil
            }
        }
        coffees[index] = updated
        persist()
    }

    @discardableResult
    public func updateFlavorArtwork(
        coffeeID: UUID,
        artwork: FlavorArtwork,
        matching requestID: UUID? = nil
    ) -> Bool {
        guard let index = coffees.firstIndex(where: { $0.id == coffeeID }) else { return false }
        if let requestID, coffees[index].artworkJob?.requestID != requestID {
            return false
        }
        coffees[index].flavorArtwork = artwork
        let attempts = coffees[index].artworkJob?.attemptCount ?? 1
        coffees[index].artworkJob = ArtworkJobState(
            status: .succeeded,
            requestID: requestID ?? coffees[index].artworkJob?.requestID,
            attemptCount: attempts,
            deferredFailureCount: 0,
            lastAttemptAt: Date()
        )
        persist()
        return true
    }

    @discardableResult
    public func updateArtworkJob(
        coffeeID: UUID,
        state: ArtworkJobState,
        matching requestID: UUID? = nil
    ) -> Bool {
        guard let index = coffees.firstIndex(where: { $0.id == coffeeID }) else { return false }
        if let requestID, coffees[index].artworkJob?.requestID != requestID {
            return false
        }
        coffees[index].artworkJob = state
        persist()
        return true
    }

    @discardableResult
    public func queueArtworkGeneration(
        coffeeID: UUID,
        replacingCurrentRequest: Bool = false,
        resetDeferredFailures: Bool = false,
        forceGeneration: Bool = false
    ) -> UUID? {
        guard let index = coffees.firstIndex(where: { $0.id == coffeeID }) else { return nil }
        guard coffees[index].artworkInputSignature != nil else {
            coffees[index].artworkJob = nil
            persist()
            return nil
        }
        if !replacingCurrentRequest,
           coffees[index].flavorArtwork != nil,
           coffees[index].artworkJob?.status == .succeeded {
            return nil
        }
        if !replacingCurrentRequest,
           let state = coffees[index].artworkJob,
           (state.status == .queued || state.status == .generating),
           let requestID = state.requestID {
            return requestID
        }
        let previous = coffees[index].artworkJob
        let requestID = UUID()
        coffees[index].artworkJob = ArtworkJobState(
            status: .queued,
            requestID: requestID,
            forceGeneration: forceGeneration,
            attemptCount: previous?.attemptCount ?? 0,
            deferredFailureCount: resetDeferredFailures ? 0 : previous?.deferredFailureCount ?? 0
        )
        persist()
        return requestID
    }

    @discardableResult
    public func requeueArtworkRequest(
        coffeeID: UUID,
        requestID: UUID,
        reason: String,
        at date: Date = Date()
    ) -> Bool {
        guard let index = coffees.firstIndex(where: { $0.id == coffeeID }),
              var state = coffees[index].artworkJob,
              state.requestID == requestID else {
            return false
        }
        state.status = .queued
        state.deferredFailureCount += 1
        state.nextRetryAt = date.addingTimeInterval(Self.artworkRetryDelay(for: state.deferredFailureCount))
        state.lastError = reason
        coffees[index].artworkJob = state
        persist()
        return true
    }

    public func earliestArtworkWakeDate(at date: Date = Date()) -> Date? {
        coffees.compactMap { coffee -> Date? in
            guard coffee.artworkInputSignature != nil,
                  coffee.artworkJob?.status == .queued else { return nil }
            return coffee.artworkJob?.nextRetryAt ?? date
        }.min()
    }

    public static func artworkRetryDelay(for deferredFailureCount: Int) -> TimeInterval {
        switch deferredFailureCount {
        case ...1: 5 * 60
        case 2: 30 * 60
        case 3: 2 * 60 * 60
        default: 12 * 60 * 60
        }
    }

    public func recoverArtworkJobs() {
        var changed = false
        for index in coffees.indices {
            guard coffees[index].artworkInputSignature != nil else {
                if coffees[index].artworkJob?.status == .queued || coffees[index].artworkJob?.status == .generating {
                    coffees[index].artworkJob = nil
                    changed = true
                }
                continue
            }

            if coffees[index].artworkJob?.status == .generating {
                var state = coffees[index].artworkJob ?? ArtworkJobState(status: .queued)
                state.status = .queued
                state.requestID = state.requestID ?? UUID()
                state.nextRetryAt = nil
                state.lastError = "Artwork generation was interrupted."
                coffees[index].artworkJob = state
                changed = true
            } else if coffees[index].artworkJob?.status == .queued,
                      coffees[index].artworkJob?.requestID == nil {
                coffees[index].artworkJob?.requestID = UUID()
                changed = true
            } else if coffees[index].flavorArtwork == nil,
                      coffees[index].artworkJob == nil {
                coffees[index].artworkJob = ArtworkJobState(status: .queued, requestID: UUID())
                changed = true
            }
        }
        if changed { persist() }
    }

    public func deleteBrewLog(_ logID: UUID) {
        guard let index = brewLogs.firstIndex(where: { $0.id == logID }) else { return }
        let removed = brewLogs.remove(at: index)
        if removed.verdict != nil {
            recomputeCoffeeVerdict(for: removed.coffeeID)
        }
        persist()
    }

    @discardableResult
    public func deleteBag(_ bagID: UUID) -> Bool {
        guard let bagIndex = bags.firstIndex(where: { $0.id == bagID }) else { return false }
        let coffeeID = bags[bagIndex].coffeeID
        bags.remove(at: bagIndex)
        let removedRatedLog = brewLogs.contains { $0.bagID == bagID && $0.verdict != nil }
        brewLogs.removeAll { $0.bagID == bagID }

        let hasRemainingBags = bags.contains { $0.coffeeID == coffeeID }
        let hasRemainingLogs = brewLogs.contains { $0.coffeeID == coffeeID }
        if !hasRemainingBags, !hasRemainingLogs {
            coffees.removeAll { $0.id == coffeeID }
            pairwiseComparisons.removeAll { $0.winnerCoffeeID == coffeeID || $0.loserCoffeeID == coffeeID }
        } else if removedRatedLog {
            recomputeCoffeeVerdict(for: coffeeID)
        }
        persist()
        return true
    }

    @discardableResult
    public func deleteCoffee(_ coffeeID: UUID) -> Bool {
        guard coffees.contains(where: { $0.id == coffeeID }) else { return false }
        coffees.removeAll { $0.id == coffeeID }
        bags.removeAll { $0.coffeeID == coffeeID }
        brewLogs.removeAll { $0.coffeeID == coffeeID }
        pairwiseComparisons.removeAll { $0.winnerCoffeeID == coffeeID || $0.loserCoffeeID == coffeeID }
        persist()
        return true
    }

    @discardableResult
    public func recordPairwiseComparison(
        winnerCoffeeID: UUID,
        loserCoffeeID: UUID,
        tier: Verdict,
        at date: Date = Date()
    ) -> PairwiseComparison? {
        guard winnerCoffeeID != loserCoffeeID,
              coffees.contains(where: { $0.id == winnerCoffeeID }),
              coffees.contains(where: { $0.id == loserCoffeeID }) else {
            return nil
        }
        let comparison = PairwiseComparison(
            winnerCoffeeID: winnerCoffeeID,
            loserCoffeeID: loserCoffeeID,
            tier: tier,
            createdAt: date
        )
        pairwiseComparisons.append(comparison)
        persist()
        return comparison
    }

    @discardableResult
    public func updateBrewLog(_ updatedLog: BrewLog, at date: Date = Date()) -> Bool {
        guard let index = brewLogs.firstIndex(where: { $0.id == updatedLog.id }) else { return false }
        let previous = brewLogs[index]
        reconcileInventory(from: previous, to: updatedLog, at: date)

        var saved = updatedLog
        saved.createdAt = previous.createdAt
        saved.updatedAt = date
        brewLogs[index] = saved

        recomputeCoffeeVerdict(for: previous.coffeeID)
        if previous.coffeeID != saved.coffeeID {
            recomputeCoffeeVerdict(for: saved.coffeeID)
        }
        persist()
        return true
    }

    public func updateBag(_ bag: CoffeeBag, at date: Date = Date()) {
        guard let index = bags.firstIndex(where: { $0.id == bag.id }) else { return }
        let wasFinished = bags[index].isFinished
        var updatedBag = bag
        updatedBag.remainingGrams = max(0, min(updatedBag.remainingGrams, updatedBag.totalGrams))
        if updatedBag.remainingGrams <= 0 {
            updatedBag.status = .finished
        }
        let isFinished = updatedBag.isFinished
        if !wasFinished, isFinished, updatedBag.finishedAt == nil {
            updatedBag.finishedAt = date
        } else if wasFinished, !isFinished {
            updatedBag.finishedAt = nil
        }
        bags[index] = updatedBag
        persist()
    }

    public func pastCoffees(
        matching query: String = "",
        roasterKey: String? = nil,
        limit: Int = 50
    ) -> [PastCoffeeRecord] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return allPastCoffeeRecords()
            .filter { record in
                if let roasterKey, record.roasterKey != roasterKey { return false }
                guard !normalizedQuery.isEmpty else { return true }
                return searchableText(for: record.coffee)
                    .localizedCaseInsensitiveContains(normalizedQuery)
            }
            .prefix(max(0, limit))
            .map { $0 }
    }

    public func pastRoasterGroups(matching query: String = "") -> [PastRoasterGroup] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let groups = Dictionary(grouping: allPastCoffeeRecords(), by: \.roasterKey)
        return groups.compactMap { key, records -> (PastRoasterGroup, PastCoffeeRecord)? in
            guard let latest = records.first else { return nil }
            let group = PastRoasterGroup(
                key: key,
                displayName: latest.displayRoaster,
                coffeeCount: records.count,
                latestCoffeeName: latest.coffee.name,
                latestFinishedAt: latest.latestFinishedAt
            )
            let names = records.map(\.displayRoaster) + RoasterIdentity.spellings(of: latest.coffee.roaster)
            guard normalizedQuery.isEmpty || names.contains(where: { $0.localizedCaseInsensitiveContains(normalizedQuery) }) else {
                return nil
            }
            return (group, latest)
        }
        .sorted { lhs, rhs in
            if lhs.0.coffeeCount != rhs.0.coffeeCount {
                return lhs.0.coffeeCount > rhs.0.coffeeCount
            }
            if isPastRecord(lhs.1, newerThan: rhs.1) { return true }
            if isPastRecord(rhs.1, newerThan: lhs.1) { return false }
            return lhs.0.displayName.localizedStandardCompare(rhs.0.displayName) == .orderedAscending
        }
        .map(\.0)
    }

    public func coffee(for id: UUID) -> Coffee? {
        coffees.first { $0.id == id }
    }

    public func bag(for id: UUID?) -> CoffeeBag? {
        guard let id else { return nil }
        return bags.first { $0.id == id }
    }

    public func logs(for coffeeID: UUID) -> [BrewLog] {
        brewLogs
            .filter { $0.coffeeID == coffeeID }
            .sorted { $0.date > $1.date }
    }

    public func activeBag(for coffeeID: UUID) -> CoffeeBag? {
        activeBags.first { $0.coffeeID == coffeeID }
    }

    private func reduceRemainingGrams(on bagID: UUID, by gramsUsed: Double, at date: Date) {
        guard let index = bags.firstIndex(where: { $0.id == bagID }) else { return }
        let wasFinished = bags[index].isFinished
        bags[index].remainingGrams = max(0, bags[index].remainingGrams - gramsUsed)
        if bags[index].remainingGrams == 0 {
            bags[index].status = .finished
            if !wasFinished, bags[index].finishedAt == nil {
                bags[index].finishedAt = date
            }
        }
    }

    private func reconcileInventory(from previous: BrewLog, to updated: BrewLog, at date: Date) {
        if let previousBagID = previous.bagID, let previousDose = previous.gramsUsed {
            adjustRemainingGrams(on: previousBagID, by: previousDose, at: date)
        }
        if let newBagID = updated.bagID, let newDose = updated.gramsUsed {
            adjustRemainingGrams(on: newBagID, by: -newDose, at: date)
        }
    }

    private func adjustRemainingGrams(on bagID: UUID, by delta: Double, at date: Date) {
        guard let index = bags.firstIndex(where: { $0.id == bagID }) else { return }
        let remaining = max(0, min(bags[index].totalGrams, bags[index].remainingGrams + delta))
        bags[index].remainingGrams = remaining
        if remaining > 0 {
            bags[index].status = .active
            bags[index].finishedAt = nil
        } else {
            bags[index].status = .finished
            bags[index].finishedAt = bags[index].finishedAt ?? date
        }
    }

    private func recomputeCoffeeVerdict(for coffeeID: UUID) {
        guard let coffeeIndex = coffees.firstIndex(where: { $0.id == coffeeID }) else { return }
        coffees[coffeeIndex].verdict = brewLogs
            .filter { $0.coffeeID == coffeeID }
            .compactMap(\.verdict)
            .reduce(nil) { mergedVerdict(existing: $0, new: $1) }
    }

    private func allPastCoffeeRecords() -> [PastCoffeeRecord] {
        let bagIndicesByCoffee = Dictionary(grouping: bags.enumerated(), by: { $0.element.coffeeID })
        let activeCoffeeIDs = Set(activeBags.map(\.coffeeID))
        return coffees.enumerated().compactMap { coffeeOrder, coffee in
            guard !activeCoffeeIDs.contains(coffee.id) else { return nil }
            let finished = (bagIndicesByCoffee[coffee.id] ?? []).filter { $0.element.isFinished }
            guard !finished.isEmpty else { return nil }
            let latestFinishedAt = finished.compactMap { $0.element.finishedAt }.max()
            let legacyOrder = finished.map(\.offset).max() ?? -1
            return PastCoffeeRecord(
                coffee: coffee,
                latestFinishedAt: latestFinishedAt,
                legacyOrder: legacyOrder,
                coffeeOrder: coffeeOrder,
                roasterKey: Self.normalizedRoasterKey(coffee.roaster),
                displayRoaster: Self.displayRoaster(coffee.roaster),
                finishedBagCount: finished.count
            )
        }
        .sorted { isPastRecord($0, newerThan: $1) }
    }

    private func isPastRecord(_ lhs: PastCoffeeRecord, newerThan rhs: PastCoffeeRecord) -> Bool {
        switch (lhs.latestFinishedAt, rhs.latestFinishedAt) {
        case let (left?, right?):
            if left != right { return left > right }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            if lhs.legacyOrder != rhs.legacyOrder { return lhs.legacyOrder > rhs.legacyOrder }
        }
        return lhs.coffeeOrder > rhs.coffeeOrder
    }

    private func searchableText(for coffee: Coffee) -> String {
        ([
            coffee.roaster,
            coffee.name,
            coffee.origin,
            BeanExplorerScorer.canonicalOrigin(coffee.origin),
            coffee.farm,
            coffee.variety,
            coffee.process,
            coffee.notes
        ] + coffee.flavorNotes + RoasterIdentity.spellings(of: coffee.roaster)).joined(separator: " ")
    }

    private static func normalizedRoasterKey(_ value: String) -> String {
        if let curatedKey = RoasterIdentity.canonicalKey(value) { return curatedKey }
        let collapsed = value
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return "__unknown__" }
        let locale = Locale(identifier: "en_US_POSIX")
        return collapsed
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            .lowercased(with: locale)
    }

    private static func displayRoaster(_ value: String) -> String {
        let collapsed = RoasterIdentity.displayName(value)
        return collapsed.isEmpty ? "Unknown Roaster" : collapsed
    }

    private func matchingCoffee(for candidate: Coffee) -> Coffee? {
        coffees.first {
            roasterMatchComponent($0.roaster) == roasterMatchComponent(candidate.roaster) &&
            coffeeMatchComponent($0.name) == coffeeMatchComponent(candidate.name) &&
            coffeeMatchComponent(BeanExplorerScorer.canonicalOrigin($0.origin)) ==
                coffeeMatchComponent(BeanExplorerScorer.canonicalOrigin(candidate.origin)) &&
            coffeeMatchComponent($0.farm) == coffeeMatchComponent(candidate.farm) &&
            coffeeMatchComponent($0.variety) == coffeeMatchComponent(candidate.variety) &&
            coffeeMatchComponent($0.process) == coffeeMatchComponent(candidate.process) &&
            coffeeFlavorSignature($0.flavorNotes) == coffeeFlavorSignature(candidate.flavorNotes)
        }
    }

    private func roasterMatchComponent(_ value: String) -> String {
        RoasterIdentity.canonicalKey(value) ?? coffeeMatchComponent(value)
    }

    private func coffeeMatchComponent(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func coffeeFlavorSignature(_ values: [String]) -> [String] {
        Array(Set(values.map(coffeeMatchComponent).filter { !$0.isEmpty })).sorted()
    }

    private func mergedVerdict(existing: Verdict?, new: Verdict) -> Verdict {
        guard let existing else { return new }
        let rank: [Verdict: Int] = [.disliked: 0, .ok: 1, .liked: 2, .loved: 3]
        return (rank[new, default: 0] >= rank[existing, default: 0]) ? new : existing
    }

    private func persist() {
        onChange?(snapshot)
    }
}

public struct MockBagScanner: Sendable {
    public init() {}

    public func scanSampleBag() -> BagScanDraft {
        BagScanDraft(
            coffee: Coffee(
                roaster: "La Cabra",
                name: "Colombia Huila",
                origin: "Huila, Colombia",
                variety: "Caturra",
                process: "Washed",
                flavorNotes: ["red apple", "brown sugar", "jasmine"],
                verdict: nil,
                notes: "Prefilled from bag photo. Please review before saving."
            ),
            roastDate: Calendar.current.date(byAdding: .day, value: -8, to: Date()),
            totalGrams: 250,
            restDays: 10,
            brewAdvice: "Start around 1:16, medium-fine grind, and revisit after day 10."
        )
    }

    public func manualFallbackDraft() -> BagScanDraft {
        BagScanDraft(
            coffee: Coffee(
                roaster: "",
                name: "",
                origin: "",
                variety: "",
                process: "",
                flavorNotes: [],
                verdict: nil,
                notes: ""
            ),
            totalGrams: 250
        )
    }
}
