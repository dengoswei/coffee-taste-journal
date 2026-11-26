import Foundation
import OSLog
import CoffeeJournalCore

enum DiscoverScanLog {
    static let log = Logger(subsystem: "com.dengos.CoffeeJournal", category: "DiscoverScan")

    static func hashPrefix(_ hash: String) -> String {
        String(hash.prefix(8))
    }

    static func logBegin(
        sourceID: UUID,
        requestRevision: Int,
        liveHash: String,
        approvedHash: String
    ) {
        #if DEBUG
        let match = liveHash == approvedHash
        log.info(
            "begin source=\(sourceID.uuidString, privacy: .public) rev=\(requestRevision) live=\(hashPrefix(liveHash), privacy: .public) approved=\(hashPrefix(approvedHash), privacy: .public) match=\(match)"
        )
        if !match {
            logPromptHashWarning(sourceID: sourceID, liveHash: liveHash, approvedHash: approvedHash)
        }
        #endif
    }

    static func logPromptHashWarning(sourceID: UUID, liveHash: String, approvedHash: String) {
        #if DEBUG
        log.warning(
            "prompt_hash_mismatch source=\(sourceID.uuidString, privacy: .public) live=\(hashPrefix(liveHash), privacy: .public) approved=\(hashPrefix(approvedHash), privacy: .public) — continuing scan (warning only)"
        )
        #endif
    }

    static func logExtractStart(sourceID: UUID) {
        #if DEBUG
        log.info("ark start source=\(sourceID.uuidString, privacy: .public)")
        #endif
    }

    static func logExtractSuccess(sourceID: UUID, status: Int, bytes: Int, durationMs: Int) {
        #if DEBUG
        log.info(
            "ark ok source=\(sourceID.uuidString, privacy: .public) status=\(status) bytes=\(bytes) ms=\(durationMs)"
        )
        #endif
    }

    static func logExtractFailure(sourceID: UUID, reason: String, status: Int? = nil, durationMs: Int? = nil) {
        #if DEBUG
        let reason = allowlistedReason(reason)
        if let status, let durationMs {
            log.error(
                "ark fail source=\(sourceID.uuidString, privacy: .public) reason=\(reason, privacy: .public) status=\(status) ms=\(durationMs)"
            )
        } else if let durationMs {
            log.error(
                "ark fail source=\(sourceID.uuidString, privacy: .public) reason=\(reason, privacy: .public) ms=\(durationMs)"
            )
        } else {
            log.error(
                "ark fail source=\(sourceID.uuidString, privacy: .public) reason=\(reason, privacy: .public)"
            )
        }
        #endif
    }

    static func logScoreFailure(reason: String) {
        #if DEBUG
        let safeReason = allowlistedScoreReason(reason)
        log.info("score_fail reason=\(safeReason, privacy: .public)")
        print("[DiscoverScan] score_fail reason=\(safeReason)")
        #endif
    }

    static func logNormalizationFallback(reason: String) {
        #if DEBUG
        let safeReason = allowlistedNormalizationReason(reason)
        log.info(
            "normalize_fallback reason=\(safeReason, privacy: .public)"
        )
        print("[DiscoverScan] normalize_fallback reason=\(safeReason)")
        #endif
    }

    static func logNormalizationBatch(
        candidates: Int,
        requests: Int,
        succeeded: Int,
        failed: Int
    ) {
        #if DEBUG
        log.info(
            "normalize_batch candidates=\(candidates) requests=\(requests) succeeded=\(succeeded) failed=\(failed)"
        )
        print(
            "[DiscoverScan] normalize_batch candidates=\(candidates) requests=\(requests) succeeded=\(succeeded) failed=\(failed)"
        )
        #endif
    }

    static func logUnmatchedDescriptors(candidateID: String, descriptors: [String]) {
        #if DEBUG
        guard !descriptors.isEmpty else { return }
        log.warning(
            "unmatched_descriptors candidate=\(candidateID, privacy: .public) count=\(descriptors.count) terms=\(descriptors.joined(separator: " | "), privacy: .private)"
        )
        #endif
    }

    @MainActor
    static func logFlavorNormalization(candidate: BeanExplorerCandidate, original: String, canonical: String, family: String) {
        let event = [
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "candidateID": candidate.id,
            "sourceID": candidate.sourceID.uuidString,
            "original": original,
            "canonical": canonical,
            "family": family,
        ]
        do {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            let directory = support.appending(path: "CoffeeJournal/Diagnostics", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: "discover-flavor-normalization.jsonl")
            var line = try JSONSerialization.data(withJSONObject: event, options: [.sortedKeys])
            line.append(0x0A)
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
            } else {
                try line.write(to: url, options: .atomic)
            }
        } catch {
            log.error("Failed to write Discover flavor normalization audit")
        }
    }

    static func logCommit(sourceID: UUID, reason: String, candidateCount: Int) {
        #if DEBUG
        log.info(
            "commit source=\(sourceID.uuidString, privacy: .public) reason=\(reason, privacy: .public) candidates=\(candidateCount)"
        )
        #endif
    }

    static func logStateTransition(sourceID: UUID, from: String, to: String) {
        #if DEBUG
        log.info(
            "state source=\(sourceID.uuidString, privacy: .public) \(from, privacy: .public)->\(to, privacy: .public)"
        )
        #endif
    }

    static func logStage(sourceID: UUID?, stage: String, durationMs: Int? = nil, bytes: Int? = nil) {
        #if DEBUG
        let id = sourceID?.uuidString ?? "-"
        let ms = durationMs.map(String.init) ?? "-"
        let byteCount = bytes.map(String.init) ?? "-"
        log.info(
            "stage source=\(id, privacy: .public) name=\(stage, privacy: .public) ms=\(ms, privacy: .public) bytes=\(byteCount, privacy: .public)"
        )
        #endif
    }

    static func logExtractionBreakdown(
        sourceID: UUID,
        imageBytes: Int,
        result: BeanExplorerExtractionResult
    ) {
        #if DEBUG
        log.info(
            "extract_summary source=\(sourceID.uuidString, privacy: .public) imageBytes=\(imageBytes) kept=\(result.candidates.count) rejected=\(result.rejectedCount)"
        )
        for detail in result.rejectDetails {
            let idx = detail.packageIndex.map(String.init) ?? "-"
            let reason = allowlistedRejectReason(detail)
            log.info(
                "extract_reject source=\(sourceID.uuidString, privacy: .public) kind=\(detail.kind.rawValue, privacy: .public) reason=\(reason, privacy: .public) package=\(idx, privacy: .public)"
            )
        }
        #endif
    }

    static func allowlistedReason(_ reason: String) -> String {
        if reason == "timeout" { return reason }
        if reason == "cancel" { return reason }
        if reason == "http" { return reason }
        if reason == "missing_api_key" { return reason }
        if reason == "candidate_limit" { return reason }
        if reason == "output_limit" { return reason }
        if reason.hasPrefix("http_") { return "http" }
        return "error"
    }

    static func allowlistedScoreReason(_ reason: String) -> String {
        switch reason {
        case "cancelled", "scoring", "normalization", "profile":
            return reason
        default:
            return "error"
        }
    }

    static func allowlistedNormalizationReason(_ reason: String) -> String {
        switch reason {
        case "timeout", "network", "rate_limit", "server", "invalid_response", "missing_api_key":
            return reason
        default:
            return "error"
        }
    }

    static func allowlistedRejectReason(_ detail: BeanExplorerExtractionRejectDetail) -> String {
        switch detail.kind {
        case .modelRejectedRegion:
            switch detail.reason {
            case "not_coffee_package", "duplicate_in_image", "too_unclear":
                return detail.reason
            default:
                return "invalid_rejected_region"
            }
        case .invalidRejectedRegion:
            return "invalid_rejected_region"
        case .invalidPackage:
            switch detail.reason {
            case "package_index_invalid", "uncertain_fields_unsupported", "evidence_keys_unsupported",
                 "uncertain_flavor_notes_nonempty", "flavor_notes_unreadable", "flavor_notes_too_many",
                 "bounding_box_arity", "bounding_box_range", "no_readable_coffee_fields":
                return detail.reason
            default:
                if detail.reason.hasPrefix("uncertain_field_has_value:") {
                    return "uncertain_field_has_value"
                }
                return "invalid_package"
            }
        case .capacityDropped:
            return "remaining_capacity"
        case .duplicatePackageIndex:
            return "duplicate_package_index"
        }
    }
}
