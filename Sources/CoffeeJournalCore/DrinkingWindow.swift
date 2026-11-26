import Foundation

/// Public, reviewed guidance. All offsets are calendar days since roasting (D0).
public struct DrinkingGuidanceRule: Codable, Hashable, Sendable {
    public var roasterAliases: [String]
    public var productNames: [String]?
    public var roastLevels: [String]?
    public var minimumRestDays: Int?
    public var bestAfterDays: Int?
    public var bestBeforeDays: Int?
    public var sourceURL: URL
    public var sourceTitle: String
    public var checkedOn: String
    public var scope: String
    public var evidence: String

    public init(roasterAliases: [String], productNames: [String]? = nil, roastLevels: [String]? = nil,
                minimumRestDays: Int? = nil, bestAfterDays: Int? = nil, bestBeforeDays: Int? = nil,
                sourceURL: URL, sourceTitle: String, checkedOn: String, scope: String, evidence: String) {
        self.roasterAliases = roasterAliases
        self.productNames = productNames
        self.roastLevels = roastLevels
        self.minimumRestDays = minimumRestDays
        self.bestAfterDays = bestAfterDays
        self.bestBeforeDays = bestBeforeDays
        self.sourceURL = sourceURL
        self.sourceTitle = sourceTitle
        self.checkedOn = checkedOn
        self.scope = scope
        self.evidence = evidence
    }

    public var isValid: Bool {
        let values = [minimumRestDays, bestAfterDays, bestBeforeDays].compactMap { $0 }
        guard !roasterAliases.isEmpty, !values.isEmpty,
              values.allSatisfy({ (0...365).contains($0) }), sourceURL.scheme == "https" else { return false }
        if let minimumRestDays, let bestAfterDays, minimumRestDays > bestAfterDays { return false }
        if let bestAfterDays, let bestBeforeDays, bestAfterDays > bestBeforeDays { return false }
        if let minimumRestDays, let bestBeforeDays, minimumRestDays > bestBeforeDays { return false }
        return true
    }

    fileprivate func matches(_ coffee: Coffee) -> Bool {
        let sameRoaster = roasterAliases.map(Self.identity).contains(Self.identity(coffee.roaster))
            || RoasterIdentity.canonicalKey(coffee.roaster).map { key in
                roasterAliases.contains { RoasterIdentity.canonicalKey($0) == key }
            } == true
        guard isValid, sameRoaster else { return false }
        if let names = productNames, !names.isEmpty,
           !names.map(Self.identity).contains(Self.identity(coffee.name)) { return false }
        if let levels = roastLevels, !levels.isEmpty {
            let claims = coffee.sellerSensoryArchive?.roastLevel ?? []
            let known = claims.compactMap(\.normalizedValue) + claims.map {
                $0.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
            guard known.contains(where: { levels.contains($0) }) else { return false }
        }
        return true
    }

    private static func identity(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
}

public struct DrinkingGuidance: Equatable, Sendable {
    public static let defaultRestDays = 14
    public static let estimatedPeak = 21...42
    public static let flavorFadeDays = 90

    public enum Basis: Equatable, Sendable { case estimate, savedBag, official }
    public struct DayValue: Equatable, Sendable {
        public let days: Int
        public let basis: Basis
        public let rule: DrinkingGuidanceRule?
    }
    public let minimumRest: DayValue
    public let bestAfter: DayValue?
    public let bestBefore: DayValue?
    public let hasConflictingWindow: Bool

    public var flavorFadeAdvisoryDay: Int? {
        if let bestBefore { return max(Self.flavorFadeDays, bestBefore.days + 1) }
        let earliestBrewDay = max(minimumRest.days, bestAfter?.days ?? 0)
        return earliestBrewDay < Self.flavorFadeDays ? Self.flavorFadeDays : nil
    }

    public var sources: [DrinkingGuidanceRule] {
        [minimumRest, bestAfter, bestBefore].compactMap { $0?.rule }.reduce(into: []) { list, rule in
            if !list.contains(rule) { list.append(rule) }
        }
    }

    public static func resolve(coffee: Coffee, bag: CoffeeBag, rules: [DrinkingGuidanceRule]) -> Self {
        let matching = rules.enumerated().filter { $0.element.matches(coffee) }.sorted {
            let lhs = !($0.element.productNames ?? []).isEmpty
            let rhs = !($1.element.productNames ?? []).isEmpty
            return lhs == rhs ? $0.offset < $1.offset : lhs
        }.map(\.element)
        func official(_ field: KeyPath<DrinkingGuidanceRule, Int?>) -> DayValue? {
            for rule in matching {
                if let days = rule[keyPath: field] { return DayValue(days: days, basis: .official, rule: rule) }
            }
            return nil
        }
        let rest: DayValue
        if let days = bag.restDays, (0...365).contains(days) {
            rest = DayValue(days: days, basis: .savedBag, rule: nil)
        } else if let value = official(\.minimumRestDays) {
            rest = value
        } else if let start = official(\.bestAfterDays) {
            // A documented start is a useful start threshold, never an invented earlier rest period.
            rest = start
        } else {
            rest = DayValue(days: defaultRestDays, basis: .estimate, rule: nil)
        }
        let start = official(\.bestAfterDays)
        let end = official(\.bestBeforeDays)
        let hasDarkerRoast = coffee.sellerSensoryArchive?.roastLevel.contains {
            ["medium", "medium-dark", "dark"].contains($0.normalizedValue ?? "")
        } == true
        if start == nil, end == nil, !hasDarkerRoast, rest.days <= estimatedPeak.upperBound {
            let estimatedStart = max(rest.days, estimatedPeak.lowerBound)
            return Self(minimumRest: rest,
                        bestAfter: DayValue(days: estimatedStart, basis: .estimate, rule: nil),
                        bestBefore: DayValue(days: estimatedPeak.upperBound, basis: .estimate, rule: nil),
                        hasConflictingWindow: false)
        }
        let conflicting = (start.map { $0.days < rest.days } ?? false)
            || (end.map { $0.days < max(rest.days, start?.days ?? rest.days) } ?? false)
        return Self(minimumRest: rest, bestAfter: conflicting ? nil : start,
                    bestBefore: conflicting ? nil : end, hasConflictingWindow: conflicting)
    }
}

public struct DrinkingWindow: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        case unknownDate, futureDate, resting, developing, ready, suggested, beyond, fading
    }
    public static let displayLimitDays = 60
    public let ageDays: Int?
    public let stage: Stage
    public let guidance: DrinkingGuidance

    public init(roastDate: Date?, now: Date = Date(), calendar: Calendar = .current, guidance: DrinkingGuidance) {
        self.guidance = guidance
        guard let roastDate else { ageDays = nil; stage = .unknownDate; return }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: roastDate),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        ageDays = days
        if days < 0 { stage = .futureDate }
        else if days < guidance.minimumRest.days { stage = .resting }
        else if let advisoryDay = guidance.flavorFadeAdvisoryDay, days >= advisoryDay { stage = .fading }
        else if let end = guidance.bestBefore, days > end.days { stage = .beyond }
        else if let start = guidance.bestAfter, days < start.days { stage = .developing }
        else if guidance.bestAfter != nil, guidance.bestBefore != nil { stage = .suggested }
        else { stage = .ready }
    }

    public var markerFraction: Double? {
        guard let ageDays, ageDays >= 0 else { return nil }
        return Double(min(ageDays, Self.displayLimitDays)) / Double(Self.displayLimitDays)
    }

    public var dayLabel: String {
        guard let ageDays, ageDays >= 0 else { return "—" }
        return "D\(ageDays)" + (ageDays > Self.displayLimitDays ? " →" : "")
    }

    public var statusText: String {
        switch stage {
        case .unknownDate: "Add roast date"
        case .futureDate: "Check roast date"
        case .resting: "Resting · \(guidance.minimumRest.days - (ageDays ?? 0))d to go"
        case .developing: "Ready · still developing"
        case .ready: "Ready to brew"
        case .suggested: guidance.bestAfter?.basis == .estimate ? "In estimated peak" : "In suggested window"
        case .beyond: guidance.bestBefore?.basis == .estimate
            ? "Past estimated peak · taste and decide" : "Beyond guidance · taste and decide"
        case .fading: "Flavor may be fading · brew a small cup to check"
        }
    }
}
