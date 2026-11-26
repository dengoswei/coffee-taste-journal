import CoffeeJournalCore
import Foundation

public struct LearnedFlavorMapping: Codable, Equatable, Sendable {
    public let families: [String]
    public let kind: String
    public let source: String
    public let updatedAt: Date

    public init(
        families: [String],
        kind: String,
        source: String = "llm",
        updatedAt: Date = Date()
    ) {
        self.families = families
        self.kind = kind
        self.source = source
        self.updatedAt = updatedAt
    }

    public func isValid(allowedFamilies: Set<String>) -> Bool {
        guard ["flavor", "intensity", "other"].contains(kind),
              ["llm", "user"].contains(source) else {
            return false
        }
        if kind == "flavor" {
            guard !families.isEmpty, families.count <= 2 else { return false }
            return families.allSatisfy { allowedFamilies.contains($0) }
        }
        return families.isEmpty
    }
}

public final class LearnedFlavorCache: @unchecked Sendable {
    public static let shared = LearnedFlavorCache()

    private let fileURLOverride: URL?
    private let lock = NSLock()

    public init(fileURL: URL? = nil) {
        self.fileURLOverride = fileURL
    }

    public func load(allowedFamilies: Set<String>) -> [String: LearnedFlavorMapping] {
        lock.lock()
        defer { lock.unlock() }
        guard let url = try? resolveFileURL(),
              let data = try? Data(contentsOf: url) else {
            return [:]
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let raw = try? decoder.decode([String: LearnedFlavorMapping].self, from: data) else {
            return [:]
        }
        return raw.reduce(into: [:]) { result, entry in
            let key = BeanExplorerScorer.contractNormalize(entry.key)
            guard !key.isEmpty, entry.value.isValid(allowedFamilies: allowedFamilies) else { return }
            result[key] = entry.value
        }
    }

    public func save(_ entries: [String: LearnedFlavorMapping], allowedFamilies: Set<String>) {
        guard !entries.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        guard let url = try? resolveFileURL() else { return }

        var merged = loadUnlocked(from: url, allowedFamilies: allowedFamilies)
        for (rawKey, mapping) in entries {
            let key = BeanExplorerScorer.contractNormalize(rawKey)
            guard !key.isEmpty, mapping.isValid(allowedFamilies: allowedFamilies) else { continue }
            if let existing = merged[key], existing.source == "user", mapping.source != "user" {
                continue
            }
            merged[key] = mapping
        }

        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(merged)
            try data.write(to: url, options: [.atomic])
        } catch {
            return
        }
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        guard let url = try? resolveFileURL() else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func loadUnlocked(from url: URL, allowedFamilies: Set<String>) -> [String: LearnedFlavorMapping] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let raw = try? decoder.decode([String: LearnedFlavorMapping].self, from: data) else {
            return [:]
        }
        return raw.reduce(into: [:]) { result, entry in
            let key = BeanExplorerScorer.contractNormalize(entry.key)
            guard !key.isEmpty, entry.value.isValid(allowedFamilies: allowedFamilies) else { return }
            result[key] = entry.value
        }
    }

    private func resolveFileURL() throws -> URL {
        if let fileURLOverride {
            return fileURLOverride
        }
        guard let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return appSupport
            .appendingPathComponent("CoffeeJournal", isDirectory: true)
            .appendingPathComponent("learned-flavor-map.json", isDirectory: false)
    }
}
