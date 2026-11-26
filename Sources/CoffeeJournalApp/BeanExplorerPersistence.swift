import Foundation
import CoffeeJournalCore
#if canImport(UIKit)
import UIKit
#endif

enum BeanExplorerCacheReusePolicy: Equatable {
    case reuseAll
    case rerank
    case discardExtraction
}

enum BeanExplorerPersistence {
    private static let folderName = "CoffeeJournal"
    private static let cacheFolderName = "bean-explorer-cache"
    private static let snapshotFileName = "session.json"

    struct Snapshot: Codable, Equatable {
        var session: BeanExplorerSession
        var imageFiles: [ImageFile]
        var updatedAt: Date
        var comparison: BeanExplorerComparison?
        var normalizationCache: [String: CoffeeDescriptorNormalized]?
        var rankingSignature: String?
        var rankingComplete: Bool
        var extractionContractHash: String?
        var profileID: String?
        var scorerVersion: String?

        struct ImageFile: Codable, Equatable, Identifiable {
            var id: UUID
            var fileName: String
        }

        enum CodingKeys: String, CodingKey {
            case session
            case imageFiles
            case updatedAt
            case comparison
            case normalizationCache
            case rankingSignature
            case rankingComplete
            case extractionContractHash
            case profileID
            case scorerVersion
        }

        init(
            session: BeanExplorerSession,
            imageFiles: [ImageFile],
            updatedAt: Date,
            comparison: BeanExplorerComparison? = nil,
            normalizationCache: [String: CoffeeDescriptorNormalized]? = nil,
            rankingSignature: String? = nil,
            rankingComplete: Bool = false,
            extractionContractHash: String? = BeanExplorerExtractionContract.approvedPromptSHA256,
            profileID: String? = BeanExplorerGeneratedContract.profileID,
            scorerVersion: String? = BeanExplorerGeneratedContract.scorerVersion
        ) {
            self.session = session
            self.imageFiles = imageFiles
            self.updatedAt = updatedAt
            self.comparison = comparison
            self.normalizationCache = normalizationCache
            self.rankingSignature = rankingSignature
            self.rankingComplete = rankingComplete
            self.extractionContractHash = extractionContractHash
            self.profileID = profileID
            self.scorerVersion = scorerVersion
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            session = try container.decode(BeanExplorerSession.self, forKey: .session)
            imageFiles = try container.decode([ImageFile].self, forKey: .imageFiles)
            updatedAt = try container.decode(Date.self, forKey: .updatedAt)
            comparison = try container.decodeIfPresent(BeanExplorerComparison.self, forKey: .comparison)
            normalizationCache = try container.decodeIfPresent(
                [String: CoffeeDescriptorNormalized].self,
                forKey: .normalizationCache
            )
            rankingSignature = try container.decodeIfPresent(String.self, forKey: .rankingSignature)
            rankingComplete = try container.decodeIfPresent(Bool.self, forKey: .rankingComplete) ?? false
            extractionContractHash = try container.decodeIfPresent(String.self, forKey: .extractionContractHash)
            profileID = try container.decodeIfPresent(String.self, forKey: .profileID)
            scorerVersion = try container.decodeIfPresent(String.self, forKey: .scorerVersion)
        }
    }

    #if canImport(UIKit)
    struct RestoredState {
        var session: BeanExplorerSession
        var images: [(id: UUID, image: UIImage, data: Data)]
        var comparison: BeanExplorerComparison?
        var rankingSignature: String?
        var rankingComplete: Bool
    }

    static func load() -> RestoredState? {
        do {
            let data = try Data(contentsOf: snapshotURL())
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let snapshot = try decoder.decode(Snapshot.self, from: data)
            let reusePolicy = cacheReusePolicy(
                extractionContractHash: snapshot.extractionContractHash,
                profileID: snapshot.profileID,
                scorerVersion: snapshot.scorerVersion
            )
            if reusePolicy == .discardExtraction {
                debugLog("Discarding Discover cache after extraction contract change")
                clear()
                return nil
            }
            guard !snapshot.session.activeSources.isEmpty || !snapshot.session.activeCandidates.isEmpty else {
                return nil
            }

            var images: [(id: UUID, image: UIImage, data: Data)] = []
            for file in snapshot.imageFiles {
                let url = try imagesDirectory().appendingPathComponent(file.fileName)
                let imageData = try Data(contentsOf: url)
                guard let image = UIImage(data: imageData) else { continue }
                images.append((file.id, image, imageData))
            }
            let keepRanking = reusePolicy == .reuseAll
            var session = snapshot.session
            if !keepRanking {
                debugLog("Keeping Discover extraction and invalidating profile/rank cache")
                session.discardFlavorSuggestions()
            }
            return RestoredState(
                session: session,
                images: images,
                comparison: keepRanking ? snapshot.comparison : nil,
                rankingSignature: keepRanking ? snapshot.rankingSignature : nil,
                rankingComplete: keepRanking && snapshot.rankingComplete
            )
        } catch {
            debugLog("No bean explorer cache: \(error.localizedDescription)")
            return nil
        }
    }

    static func save(
        session: BeanExplorerSession,
        images: [(id: UUID, data: Data)],
        comparison: BeanExplorerComparison?,
        rankingSignature: String?,
        rankingComplete: Bool
    ) {
        do {
            let dir = try imagesDirectory()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            // Replace image files atomically for the active set.
            let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            var imageFiles: [Snapshot.ImageFile] = []
            var keepNames = Set<String>()
            for item in images {
                let name = "\(item.id.uuidString).jpg"
                keepNames.insert(name)
                let url = dir.appendingPathComponent(name)
                try item.data.write(to: url, options: [.atomic])
                imageFiles.append(.init(id: item.id, fileName: name))
            }
            for name in existing where !keepNames.contains(name) && name.hasSuffix(".jpg") {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
            }

            let snapshot = Snapshot(
                session: session,
                imageFiles: imageFiles,
                updatedAt: Date(),
                comparison: comparison,
                normalizationCache: nil,
                rankingSignature: rankingSignature,
                rankingComplete: rankingComplete
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(snapshot)
            try data.write(to: snapshotURL(), options: [.atomic])
        } catch {
            debugLog("Failed to save bean explorer cache: \(error.localizedDescription)")
        }
    }
    #endif

    static func cacheReusePolicy(
        extractionContractHash: String?,
        profileID: String?,
        scorerVersion: String?
    ) -> BeanExplorerCacheReusePolicy {
        if let extractionContractHash,
           extractionContractHash != BeanExplorerExtractionContract.approvedPromptSHA256 {
            return .discardExtraction
        }
        guard profileID == BeanExplorerGeneratedContract.profileID,
              scorerVersion == BeanExplorerGeneratedContract.scorerVersion else {
            return .rerank
        }
        return .reuseAll
    }

    static func rankingSignature(
        for session: BeanExplorerSession,
        extraProfileSignature: String = ""
    ) -> String {
        let parts = session.activeCandidates
            .sorted { $0.id < $1.id }
            .map { candidate -> String in
                let draft = candidate.draft
                let notes = draft.flavorNotes.joined(separator: "\u{1f}")
                let aliases = candidate.appliedFlavorAliases.sorted { $0.key < $1.key }
                    .map { "\($0.key)\u{1f}\($0.value)" }.joined(separator: "\u{1c}")
                let classified = (candidate.classifiedFlavorFamilies ?? [:]).sorted { $0.key < $1.key }
                    .map { "\($0.key)\u{1f}\($0.value.joined(separator: ","))" }.joined(separator: "\u{1c}")
                let suppressed = (candidate.suppressedIntensityNotes ?? []).sorted().joined(separator: "\u{1c}")
                return [
                    candidate.id,
                    draft.roaster,
                    draft.name,
                    draft.farm,
                    draft.variety,
                    draft.origin,
                    draft.process,
                    notes,
                    draft.uncertainFields.sorted().joined(separator: ","),
                    aliases,
                    classified,
                    suppressed,
                ].joined(separator: "\u{1e}")
            }
        if extraProfileSignature.isEmpty {
            return parts.joined(separator: "\u{1d}")
        }
        return ([extraProfileSignature] + parts).joined(separator: "\u{1d}")
    }

    static func clear() {
        do {
            let dir = try cacheDirectory()
            if FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.removeItem(at: dir)
            }
        } catch {
            debugLog("Failed to clear bean explorer cache: \(error.localizedDescription)")
        }
    }

    private static func snapshotURL() throws -> URL {
        try cacheDirectory().appendingPathComponent(snapshotFileName)
    }

    private static func imagesDirectory() throws -> URL {
        try cacheDirectory().appendingPathComponent("images", isDirectory: true)
    }

    private static func cacheDirectory() throws -> URL {
        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return applicationSupport
            .appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent(cacheFolderName, isDirectory: true)
    }

    private static func debugLog(_ message: String) {
        #if DEBUG
        print("[BeanExplorerPersistence] \(message)")
        #endif
    }
}
