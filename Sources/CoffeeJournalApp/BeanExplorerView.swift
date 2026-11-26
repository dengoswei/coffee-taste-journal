import CoffeeJournalCore
import Observation
import SwiftUI

#if canImport(UIKit)
import PhotosUI
import UIKit

enum BeanExplorerWorkScheduling {
    static let maximumConcurrentScans = BeanExplorerSession.maximumImageSources

    static func isRetryableExtractionState(_ state: BeanExplorerSource.RequestState) -> Bool {
        switch state {
        case .idle, .failed, .cancelled:
            return true
        case .succeeded(let validCount):
            return validCount == 0
        case .partialSuccess(let validCount, _):
            return validCount == 0
        case .uploading:
            return false
        }
    }

    static func isSuccessfullyReadExtractionState(_ state: BeanExplorerSource.RequestState) -> Bool {
        switch state {
        case .succeeded(let validCount):
            return validCount > 0
        case .partialSuccess(let validCount, _):
            return validCount > 0
        case .idle, .uploading, .cancelled, .failed:
            return false
        }
    }

    static func canRetryExtraction(retryableSourceCount: Int, isScanning: Bool) -> Bool {
        retryableSourceCount > 0 && !isScanning
    }

    static func canRetryTasteProfile(
        retryableSourceCount: Int,
        scorableCandidateCount: Int,
        isScanning: Bool,
        pipelineIsActiveOrComplete: Bool
    ) -> Bool {
        retryableSourceCount == 0 &&
            scorableCandidateCount >= 2 &&
            !isScanning &&
            !pipelineIsActiveOrComplete
    }

    static func canRefreshComparison(
        isLoadingPhotoItems: Bool,
        queuedScanCount: Int,
        activeScanCount: Int
    ) -> Bool {
        !isLoadingPhotoItems && queuedScanCount == 0 && activeScanCount == 0
    }

    static func canReuseComparison(
        hasComparison: Bool,
        previousSignature: String?,
        currentSignature: String
    ) -> Bool {
        hasComparison && previousSignature == currentSignature
    }
}

enum BeanExplorerCandidateReview {
    struct Item: Identifiable {
        let candidate: BeanExplorerCandidate
        let issue: String
        var id: String { candidate.id }
    }

    static func scoreCandidate(_ candidate: BeanExplorerCandidate) -> BeanExplorerScoreCandidate {
        BeanExplorerScoreCandidate(
            id: candidate.id,
            roaster: candidate.draft.roaster,
            name: candidate.draft.name,
            farm: candidate.draft.farm,
            variety: candidate.draft.variety,
            origin: candidate.draft.origin,
            process: candidate.draft.process,
            descriptors: candidate.draft.flavorNotes,
            confirmedFlavorAliases: candidate.appliedFlavorAliases,
            classifiedFlavorFamilies: candidate.classifiedFlavorFamilies ?? [:],
            suppressedIntensityNotes: Set(candidate.suppressedIntensityNotes ?? []),
            isConfirmed: false,
            isProvisional: true,
            isMultiOriginBlend: BeanExplorerScorer.explicitlyLabelsMultiOriginBlend(candidate.draft.name),
            confirmedFields: Set(candidate.fieldProvenance.keys),
            fieldProvenance: candidate.fieldProvenance,
            unresolvedFields: candidate.draft.uncertainFields
        )
    }

    static func items(for candidates: [BeanExplorerCandidate], scorer: BeanExplorerScorer) -> [Item] {
        candidates.compactMap { candidate in
            let input = scoreCandidate(candidate)
            let reason = scorer.exclusionReason(input)
            let originMissing = input.origin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let warning = "Information incomplete: Origin is missing; its contribution to Fit and Novelty is 0."
            guard let reason else {
                return input.isMissingSingleOrigin ? Item(candidate: candidate, issue: warning) : nil
            }
            let fields: [(String, String, Bool)] = [
                ("origin", "Origin", !originMissing),
                ("process", "Process", !input.process.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
                ("flavor_notes", "Flavor notes", !input.descriptors.isEmpty),
            ]
            let missing = fields.compactMap { field, label, populated -> String? in
                if field == "origin", input.isMultiOriginBlend || originMissing { return nil }
                return !populated || input.unresolvedFields.contains(field) || input.fieldProvenance[field] == nil
                    ? "\(label) is missing or needs review." : nil
            }
            let issue = missing.isEmpty ? reason : missing.joined(separator: " ")
            return Item(candidate: candidate, issue: input.isMissingSingleOrigin ? "\(issue) \(warning)" : issue)
        }
    }
}

private struct BeanExplorerCandidateEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BeanExplorerCandidateDraft
    @State private var flavorNotes: String
    let onSave: (BeanExplorerCandidateDraft) -> Void

    init(candidate: BeanExplorerCandidate, onSave: @escaping (BeanExplorerCandidateDraft) -> Void) {
        _draft = State(initialValue: candidate.draft)
        _flavorNotes = State(initialValue: candidate.draft.flavorNotes.joined(separator: "\n"))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Coffee") {
                    TextField("Coffee name", text: $draft.name)
                    TextField("Roaster", text: $draft.roaster)
                    LabeledContent("Farm / Estate") {
                        TextField("Optional", text: $draft.farm)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Farm or estate")
                    }
                    LabeledContent("Variety") {
                        TextField("Optional", text: $draft.variety)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Variety")
                    }
                }
                Section {
                    LabeledContent("Origin") {
                        TextField("Country or region", text: $draft.origin)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Origin")
                    }
                    LabeledContent("Process") {
                        TextField("Processing method", text: $draft.process)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Process")
                    }
                    TextField("Flavor notes, one per line", text: $flavorNotes, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityLabel("Flavor notes")
                } header: {
                    Text("Review score inputs")
                } footer: {
                    Text("Use the package or seller listing to check these fields. Leave unknown values blank. Saving confirms the nonempty score inputs; photos will not be scanned again.")
                }
            }
            .navigationTitle("Review coffee")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        draft.farm = draft.farm.trimmingCharacters(in: .whitespacesAndNewlines)
                        draft.variety = draft.variety.trimmingCharacters(in: .whitespacesAndNewlines)
                        draft.origin = draft.origin.trimmingCharacters(in: .whitespacesAndNewlines)
                        draft.process = draft.process.trimmingCharacters(in: .whitespacesAndNewlines)
                        draft.flavorNotes = flavorNotes.components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        onSave(draft)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct CollectedImage: Identifiable {
    let id: UUID
    let image: UIImage
    let data: Data
}

private enum WorkflowStep: String, Equatable {
    case extract = "Extract"
    case profile = "Taste profile"
    case rank = "Rank"
}

private enum ComparisonPipelineState: Equatable {
    case idle
    case matching(total: Int)
    case ranking
    case complete
    case failed(WorkflowStep)
}

/// Outlives any one presentation of Discover, so leaving the screen cannot discard a read of a
/// photo still in the session and the next presentation sees that read's result.
@MainActor
@Observable
private final class BeanExplorerWorkState {
    static let shared = BeanExplorerWorkState()

    var session = BeanExplorerSession()
    var images: [CollectedImage] = []
    var didRestoreCache = false
    var isLoadingPhotoItems = false
    var scanTasks: [UUID: Task<Void, Never>] = [:]
    var scanQueue: [UUID] = []
    var comparisonTask: Task<Void, Never>?
    var comparisonRevision = 0
    var comparisonPipelineState: ComparisonPipelineState = .idle
    var rankingSignature: String?
    var errorMessage: String?
    var comparison: BeanExplorerComparison?
}

struct BeanExplorerView: View {
    var store: CoffeeJournalStore? = nil

    private enum WorkflowStepState: Equatable {
        case pending
        case active
        case complete
        case warning
        case failed
    }

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var isShowingCamera = false
    @State private var cameraCaptureTrigger = 0
    private let maxConcurrentScans = BeanExplorerWorkScheduling.maximumConcurrentScans
    private let scanTimeoutSeconds: TimeInterval = 170
    @State private var editingCandidate: BeanExplorerCandidate?

    private var work: BeanExplorerWorkState { .shared }
    private var session: BeanExplorerSession {
        get { work.session }
        nonmutating set { work.session = newValue }
    }
    private var images: [CollectedImage] {
        get { work.images }
        nonmutating set { work.images = newValue }
    }
    private var didRestoreCache: Bool {
        get { work.didRestoreCache }
        nonmutating set { work.didRestoreCache = newValue }
    }
    private var isLoadingPhotoItems: Bool {
        get { work.isLoadingPhotoItems }
        nonmutating set { work.isLoadingPhotoItems = newValue }
    }
    private var scanTasks: [UUID: Task<Void, Never>] {
        get { work.scanTasks }
        nonmutating set { work.scanTasks = newValue }
    }
    private var scanQueue: [UUID] {
        get { work.scanQueue }
        nonmutating set { work.scanQueue = newValue }
    }
    private var comparisonTask: Task<Void, Never>? {
        get { work.comparisonTask }
        nonmutating set { work.comparisonTask = newValue }
    }
    private var comparisonRevision: Int {
        get { work.comparisonRevision }
        nonmutating set { work.comparisonRevision = newValue }
    }
    private var comparisonPipelineState: ComparisonPipelineState {
        get { work.comparisonPipelineState }
        nonmutating set { work.comparisonPipelineState = newValue }
    }
    private var rankingSignature: String? {
        get { work.rankingSignature }
        nonmutating set { work.rankingSignature = newValue }
    }
    private var errorMessage: String? {
        get { work.errorMessage }
        nonmutating set { work.errorMessage = newValue }
    }
    private var comparison: BeanExplorerComparison? {
        get { work.comparison }
        nonmutating set { work.comparison = newValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    sourceContent
                    if !images.isEmpty {
                        workflowContent
                    }
                    if comparison != nil, !isScanning {
                        exploreContent
                    }
                    if !isScanning {
                        candidateReviewContent
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(CoffeeTheme.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        persistCache()
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.backward")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Back")
                }
                ToolbarItem(placement: .principal) {
                    Text("Discover")
                        .font(.headline.weight(.semibold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        PhotosPicker(
                            selection: $selectedPhotoItems,
                            maxSelectionCount: max(0, BeanExplorerSession.maximumImageSources - images.count),
                            matching: .images
                        ) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.body.weight(.semibold))
                        }
                        .disabled(images.count >= BeanExplorerSession.maximumImageSources)
                        .accessibilityLabel(images.isEmpty ? "Choose photos" : "Add photos")

                        Button {
                            isShowingCamera = true
                        } label: {
                            Image(systemName: "camera")
                                .font(.body.weight(.semibold))
                        }
                        .disabled(
                            !UIImagePickerController.isSourceTypeAvailable(.camera) ||
                            session.activeImageSourceCount >= BeanExplorerSession.maximumImageSources
                        )
                        .accessibilityLabel("Take a photo")
                    }
                }
            }
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Unknown error")
        }
        .onAppear {
            restoreCacheIfNeeded()
            resumeIncompleteScans()
        }
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            selectedPhotoItems = []
            Task { await loadPhotoItems(items) }
        }
        .fullScreenCover(isPresented: $isShowingCamera) {
            cameraCapture
        }
        .sheet(item: $editingCandidate) { candidate in
            BeanExplorerCandidateEditor(candidate: candidate) { draft in
                do {
                    try session.updateCandidate(
                        id: candidate.id, draft: draft,
                        reviewedFields: ["origin", "process", "flavor_notes"]
                    )
                    invalidateComparison(keepExisting: false)
                    persistCache()
                    refreshComparison(allowFlavorLookup: true)
                } catch {
                    errorMessage = message(for: error)
                }
            }
        }
        .onDisappear {
            persistCache()
        }
    }


    private var photoGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 104, maximum: 140), spacing: 12)]
    }

    private var sourceContent: some View {
        Group {
            if images.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Start with package photos")
                            .font(.headline)
                        Text("Add one bag or a shelf photo. Discover will extract coffees first, then show a provisional ranking. Retrying a photo sends it to Ark again.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            emptyStatePhotoButton
                            emptyStateCameraButton
                        }
                        VStack(spacing: 10) {
                            emptyStatePhotoButton
                            emptyStateCameraButton
                        }
                    }
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .coffeeCard()
            } else {
                LazyVGrid(columns: photoGridColumns, spacing: 12) {
                    ForEach(Array(images.enumerated()), id: \.element.id) { index, image in
                        imageThumbnail(image, index: index)
                    }
                }
            }
        }
    }

    private var emptyStatePhotoButton: some View {
        PhotosPicker(
            selection: $selectedPhotoItems,
            maxSelectionCount: BeanExplorerSession.maximumImageSources,
            matching: .images
        ) {
            Label("Photos", systemImage: "photo.on.rectangle.angled")
                .frame(maxWidth: .infinity)
                .lineLimit(1)
        }
        .buttonStyle(.borderedProminent)
    }

    private var emptyStateCameraButton: some View {
        Button {
            isShowingCamera = true
        } label: {
            Label("Camera", systemImage: "camera")
                .frame(maxWidth: .infinity)
                .lineLimit(1)
        }
        .buttonStyle(.bordered)
        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
    }

    private var workflowContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(workflowTitle)
                    .font(.headline)
                Text(workflowSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    workflowStep(
                        .extract,
                        state: extractStepState,
                        compact: true,
                        retryEnabled: canRetryExtraction,
                        retryAction: { retryUnreadPhotos() },
                        retryHint: "Retry unread photos"
                    )
                    workflowConnector(completed: extractStepState == .complete)
                    workflowStep(
                        .profile,
                        state: profileStepState,
                        compact: true,
                        retryEnabled: canRetryTasteProfile,
                        retryAction: { refreshComparison(force: true) },
                        retryHint: "Retry taste matching and ranking"
                    )
                    workflowConnector(completed: profileStepState == .complete || profileStepState == .warning)
                    workflowStep(.rank, state: rankStepState, compact: true)
                }
                VStack(alignment: .leading, spacing: 12) {
                    workflowStep(
                        .extract,
                        state: extractStepState,
                        compact: false,
                        retryEnabled: canRetryExtraction,
                        retryAction: { retryUnreadPhotos() },
                        retryHint: "Retry unread photos"
                    )
                    workflowStep(
                        .profile,
                        state: profileStepState,
                        compact: false,
                        retryEnabled: canRetryTasteProfile,
                        retryAction: { refreshComparison(force: true) },
                        retryHint: "Retry taste matching and ranking"
                    )
                    workflowStep(.rank, state: rankStepState, compact: false)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .coffeeCard()
    }

    private func workflowStep(
        _ step: WorkflowStep,
        state: WorkflowStepState,
        compact: Bool,
        retryEnabled: Bool = false,
        retryAction: @escaping () -> Void = {},
        retryHint: String? = nil
    ) -> some View {
        Group {
            if retryEnabled {
                Button(action: retryAction) {
                    workflowStepContent(step, state: state, compact: compact)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(retryHint ?? "Retry this step")
            } else {
                workflowStepContent(step, state: state, compact: compact)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(step.rawValue), \(workflowAccessibilityState(state))")
    }

    @ViewBuilder
    private func workflowStepContent(
        _ step: WorkflowStep,
        state: WorkflowStepState,
        compact: Bool
    ) -> some View {
        if compact {
            VStack(spacing: 6) {
                workflowStepIcon(state)
                Text(step.rawValue)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 10) {
                workflowStepIcon(state)
                Text(step.rawValue)
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    @ViewBuilder
    private func workflowStepIcon(_ state: WorkflowStepState) -> some View {
        switch state {
        case .pending:
            Image(systemName: "circle")
                .foregroundStyle(.tertiary)
        case .active:
            ProgressView()
                .controlSize(.small)
        case .complete:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .warning:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }

    private func workflowConnector(completed: Bool) -> some View {
        Capsule()
            .fill(completed ? Color.green.opacity(0.65) : Color.secondary.opacity(0.2))
            .frame(width: 22, height: 2)
            .accessibilityHidden(true)
    }

    private var extractStepState: WorkflowStepState {
        if isScanning { return .active }
        if !retryableSourceIDs.isEmpty {
            return .warning
        }
        return successfullyReadSourceCount > 0 ? .complete : .pending
    }

    private var profileStepState: WorkflowStepState {
        switch comparisonPipelineState {
        case .matching:
            return .active
        case .ranking, .complete, .failed(.rank):
            return .complete
        case .failed(.profile):
            return .failed
        case .failed, .idle:
            return .pending
        }
    }

    private var rankStepState: WorkflowStepState {
        switch comparisonPipelineState {
        case .ranking:
            return .active
        case .complete:
            return .complete
        case .failed(.rank):
            return .failed
        case .failed, .idle, .matching:
            return .pending
        }
    }

    private var workflowTitle: String {
        if isScanning { return "Extracting coffee packages" }
        switch comparisonPipelineState {
        case .matching:
            return "Matching taste profile"
        case .ranking:
            return "Ranking your matches"
        case .complete:
            return "Provisional ranking ready"
        case .failed(.profile):
            return "Taste matching needs attention"
        case .failed(.rank):
            return "Ranking needs attention"
        case .failed(.extract):
            return "Extraction needs attention"
        case .idle:
            if !retryableSourceIDs.isEmpty { return "Extraction needs attention" }
            return scorableCandidateCount < 2 ? "Add more coffees to compare" : "Ready to match"
        }
    }

    private var workflowSubtitle: String {
        let summary = "\(successfullyReadSourceCount)/\(images.count) photos read"
        if isScanning {
            return "\(summary). Taste matching and ranking start after all photos finish."
        }
        if !retryableSourceIDs.isEmpty {
            let count = retryableSourceIDs.count
            let noun = count == 1 ? "photo" : "photos"
            if comparison != nil {
                return "\(summary). \(count) unread \(noun) not ranked yet. Tap a photo with the retry badge to read it."
            }
            let verb = count == 1 ? "needs" : "need"
            return "\(summary). \(count) \(noun) \(verb) extraction before taste matching can continue."
        }
        if case .matching(let total) = comparisonPipelineState {
            return "\(summary). Matching \(total) coffees together."
        }
        if case .failed(.profile) = comparisonPipelineState {
            return "\(summary). Extracted coffees are safe. Taste matching stopped before an unreliable ranking was shown."
        }
        if case .failed(.rank) = comparisonPipelineState {
            return "\(summary). At least two coffees need complete score inputs. Review the coffees below to continue."
        }
        if let comparison {
            let missingOrigins = comparison.ranking.filter { ($0.missingInputs ?? []).contains("origin") }.count
            let warning = missingOrigins > 0
                ? " Information incomplete: \(missingOrigins) coffees have no origin; its contribution to Fit and Novelty is 0."
                : ""
            return "\(summary). \(comparison.ranking.count) coffees ranked provisionally.\(warning)"
        }
        return "\(summary). Add another scorable coffee to rank them."
    }

    private func workflowAccessibilityState(_ state: WorkflowStepState) -> String {
        switch state {
        case .pending: return "pending"
        case .active: return "in progress"
        case .complete: return "complete"
        case .warning: return "complete with warning"
        case .failed: return "failed"
        }
    }

    @ViewBuilder
    private var candidateReviewContent: some View {
        if let profile = try? BeanExplorerProfileResource.load(),
           let scorer = try? BeanExplorerScorer(profile: profile) {
            let items = BeanExplorerCandidateReview.items(for: session.activeCandidates, scorer: scorer)
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Incomplete information")
                        .font(.headline)
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(candidateName(item.id))
                                .font(.subheadline.weight(.semibold))
                            Text(item.candidate.draft.process)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.issue)
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Button("Review coffee") { editingCandidate = item.candidate }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .coffeeCard()
            }
        }
    }

    @ViewBuilder
    private var exploreContent: some View {
        if let comparison {
            VStack(alignment: .leading, spacing: 20) {
                let exactTop = comparison.ranking.filter {
                    $0.fit == comparison.bestSupportedMatch.fit &&
                    $0.novelty == comparison.bestSupportedMatch.novelty
                }
                ForEach(exactTop) { score in
                    recommendationCard(
                        title: exactTop.count > 1 ? "Provisional co-top match" : "Provisional best match",
                        symbol: "checkmark.seal.fill",
                        score: score,
                        explanation: score.recommendationReason(frontier: false),
                        prominent: true
                    )
                }

                if shouldShowFrontierPick(comparison) {
                    if let frontier = comparison.frontierPick {
                        recommendationCard(
                            title: "Worth exploring",
                            symbol: "sparkles",
                            score: frontier,
                            explanation: frontier.recommendationReason(frontier: true),
                            prominent: false
                        )
                    }
                }

                let ranking = rankingEntries(from: comparison)
                if !ranking.isEmpty || !comparison.excluded.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Ranking")
                                .font(.headline)
                            Spacer(minLength: 8)
                            Text("FIT")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                            Text("NOVELTY")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 58, alignment: .trailing)
                        }

                        ForEach(Array(ranking.enumerated()), id: \.element.score.id) { index, entry in
                            if index > 0 {
                                Divider()
                            }
                            rankingRow(rank: entry.rank, score: entry.score, showSimilarFit: entry.showSimilarFit)
                        }

                        if !ranking.isEmpty && !comparison.excluded.isEmpty {
                            Divider()
                        }
                        if !comparison.excluded.isEmpty {
                            Text("Not ranked")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(comparison.excluded, id: \.candidateID) { item in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.orange)
                                    .frame(width: 28, alignment: .leading)
                                
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(candidateName(item.candidateID))
                                        .font(.subheadline.weight(.semibold))
                                    Text("缺信息 · \(item.reason)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                
                                Spacer(minLength: 8)
                            }
                        }
                    }
                    .coffeeCard()
                }

                let unmatched = comparison.ranking.filter { !($0.unmatchedDescriptors ?? []).isEmpty }
                if !unmatched.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Unrecognized flavor notes", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text("These seller terms are shown as written because no supported match was found.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(unmatched) { score in
                            Text("\(score.name): \((score.unmatchedDescriptors ?? []).joined(separator: " · "))")
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .coffeeCard()
                }

            }
        } else {
            ProgressView()
        }
    }

    private func recommendationCard(
        title: String,
        symbol: String,
        score: BeanExplorerScore,
        explanation: String?,
        prominent: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(prominent ? CoffeeTheme.accent : .primary)
            Text(score.roaster)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(score.name)
                .font(.title3.bold())
            if let notes = displayNotes(for: score), !notes.isEmpty {
                Text(notes.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            metadataBadges(for: score)
            HStack(spacing: 18) {
                scoreMetric("Fit", value: score.fit)
                scoreMetric("Novelty", value: score.novelty)
            }
            if let explanation, !explanation.isEmpty {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .coffeeCard()
    }

    private func scoreMetric(_ label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value, format: .number.precision(.fractionLength(1)))
                .font(.title3.monospacedDigit().bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct RankingEntry: Identifiable {
        var id: String { score.id }
        let rank: Int
        let score: BeanExplorerScore
        let showSimilarFit: Bool
    }

    private func rankingEntries(from comparison: BeanExplorerComparison) -> [RankingEntry] {
        var entries: [RankingEntry] = []
        var rank = 1
        for band in comparison.fitBands {
            var isFirstInBand = true
            for score in band.scores {
                defer { rank += 1 }
                entries.append(
                    RankingEntry(
                        rank: rank,
                        score: score,
                        showSimilarFit: band.isSimilarFit && isFirstInBand
                    )
                )
                isFirstInBand = false
            }
        }
        return entries
    }

    private func rankingRow(rank: Int, score: BeanExplorerScore, showSimilarFit: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if showSimilarFit {
                Text("Similar Fit")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(CoffeeTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(CoffeeTheme.accent.opacity(0.12), in: Capsule())
            }

            HStack(alignment: .top, spacing: 12) {
                Text("#\(rank)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(CoffeeTheme.accent)
                    .frame(width: 28, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text(score.roaster)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(score.name)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    let notes = displayNotes(for: score) ?? []
                    if !notes.isEmpty {
                        Text(notes.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if !score.matchedFamilies.isEmpty {
                        Text(score.matchedFamilies.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    metadataBadges(for: score)
                }

                Spacer(minLength: 8)

                rankingScoreValue(score.fit, width: 44)
                rankingScoreValue(score.novelty, width: 58)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Rank \(rank), \(score.roaster), \(score.name), Fit \(score.fit, format: .number.precision(.fractionLength(1))), Novelty \(score.novelty, format: .number.precision(.fractionLength(1)))"
        )
    }

    @ViewBuilder
    private func metadataBadges(for score: BeanExplorerScore) -> some View {
        let styleLabel = score.roastStyle.map(BeanExplorerScorer.roastStyleDisplayName)
        let badges = (styleLabel.map { [$0] } ?? []) + score.rarityHighlights
        if !badges.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let styleLabel {
                        Text(styleLabel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                    ForEach(score.rarityHighlights, id: \.self) { badge in
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(CoffeeTheme.accent.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
    }

    private func rankingScoreValue(_ value: Double, width: CGFloat) -> some View {
        Text(value, format: .number.precision(.fractionLength(1)))
            .font(.subheadline.monospacedDigit().weight(.semibold))
            .frame(width: width, alignment: .trailing)
    }

    private func imageThumbnail(_ item: CollectedImage, index: Int) -> some View {
        ZStack(alignment: .top) {
            Image(uiImage: item.image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel("Photo \(index + 1) of \(images.count), \(sourceStateDescription(item.id))")

            HStack(alignment: .top) {
                Button {
                    removeImage(item)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white, Color.secondary.opacity(0.9))
                }
                .frame(width: 44, height: 44)
                .accessibilityLabel("Remove photo \(index + 1)")

                Spacer()

                sourceStatus(item.id)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(3)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            // No extra button: tap a failed/cancelled/idle photo to resume extraction.
            guard sourceCanScan(item.id) else { return }
            startScan(sourceID: item.id)
        }
        .contextMenu {
            if sourceCanScan(item.id) {
                Button {
                    startScan(sourceID: item.id)
                } label: {
                    Label("Retry scan and resend to Ark", systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) {
                removeImage(item)
            } label: {
                Label("Remove photo", systemImage: "trash")
            }
        }
    }

    private var cameraCapture: some View {
        ZStack {
            BagCameraView(
                onCancel: { isShowingCamera = false },
                onCapture: { image in
                    isShowingCamera = false
                    addImage(image)
                },
                captureTrigger: cameraCaptureTrigger
            )
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        isShowingCamera = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.title2.weight(.semibold))
                            .frame(width: 50, height: 50)
                            .foregroundStyle(.white)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .accessibilityLabel("Close camera")
                    Spacer()
                }
                .padding()

                Spacer()

                Button {
                    cameraCaptureTrigger += 1
                } label: {
                    Circle()
                        .fill(.white)
                        .frame(width: 76, height: 76)
                        .overlay {
                            Circle().stroke(.white.opacity(0.45), lineWidth: 8)
                        }
                }
                .accessibilityLabel("Take photo")
                .padding(.bottom, 38)
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    @MainActor
    private func loadPhotoItems(_ items: [PhotosPickerItem]) async {
        isLoadingPhotoItems = true
        defer {
            isLoadingPhotoItems = false
            refreshComparisonAfterExtractionIfSettled()
            persistCache()
        }
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    errorMessage = "The selected photo could not be read."
                    continue
                }
                addImage(image)
            } catch {
                errorMessage = "Could not load a selected photo: \(error.localizedDescription)"
            }
        }
    }

    @MainActor
    private func addImage(_ image: UIImage) {
        do {
            let prepared = try preparedImage(image)
            let source = try session.addImageSource()
            images.append(.init(id: source.id, image: prepared.image, data: prepared.data))
            invalidateComparison(keepExisting: false)
            persistCache()
            startScan(sourceID: source.id)
        } catch {
            errorMessage = message(for: error)
        }
    }

    private func preparedImage(_ image: UIImage) throws -> (image: UIImage, data: Data) {
        let maxSide: CGFloat = 1800
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { throw BeanExplorerImageError.invalidImage }
        let ratio = min(1, maxSide / longest)
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = resized.jpegData(compressionQuality: 0.8), data.count <= 4_000_000 else {
            throw BeanExplorerImageError.imageTooLarge
        }
        return (resized, data)
    }

    private func removeImage(_ image: CollectedImage) {
        scanTasks[image.id]?.cancel()
        scanTasks[image.id] = nil
        invalidateComparison(keepExisting: false)
        try? session.cancelRequest(sourceID: image.id)
        try? session.removeSource(sourceID: image.id)
        images.removeAll { $0.id == image.id }
        refreshComparison()
        persistCache()
    }

    @MainActor
    private func startScan(sourceID: UUID) {
        guard images.contains(where: { $0.id == sourceID }) else { return }
        guard scanTasks[sourceID] == nil else { return }
        invalidateComparison(keepExisting: comparison != nil)
        if !scanQueue.contains(sourceID) {
            scanQueue.append(sourceID)
        }
        pumpScanQueue()
    }

    @MainActor
    private func pumpScanQueue() {
        while scanTasks.count < maxConcurrentScans, let sourceID = scanQueue.first {
            scanQueue.removeFirst()
            guard let image = images.first(where: { $0.id == sourceID }) else { continue }
            guard scanTasks[sourceID] == nil else { continue }

            let liveHash = BeanExplorerPhotoScanner.promptContractHash
            let approvedHash = BeanExplorerExtractionContract.approvedPromptSHA256

            let remainingCapacity = BeanExplorerSession.maximumCandidates - session.activeCandidates.count
            guard remainingCapacity > 0 else {
                errorMessage = "This comparison already has \(BeanExplorerSession.maximumCandidates) coffees."
                try? session.cancelRequest(sourceID: sourceID)
                continue
            }

            let request: BeanExplorerExtractionRequest
            do {
                request = try session.beginExtraction(
                    sourceID: sourceID,
                    promptContractHash: liveHash
                )
                DiscoverScanLog.logBegin(
                    sourceID: sourceID,
                    requestRevision: request.requestRevision,
                    liveHash: liveHash,
                    approvedHash: approvedHash
                )
                DiscoverScanLog.logStateTransition(sourceID: sourceID, from: "idle", to: "uploading")
            } catch {
                errorMessage = message(for: error)
                continue
            }

            scanTasks[sourceID] = Task { @MainActor in
                defer {
                    scanTasks[sourceID] = nil
                    pumpScanQueue()
                }
                do {
                    let result = try await scanWithRetry(
                        imageData: image.data,
                        remainingCapacity: remainingCapacity,
                        sourceID: sourceID
                    )
                    try Task.checkCancellation()
                    let availableCapacity = max(0, BeanExplorerSession.maximumCandidates - session.activeCandidates.count)
                    let acceptedDrafts = Array(result.candidates.prefix(availableCapacity))
                    let capacityDroppedCount = result.candidates.count - acceptedDrafts.count
                    let commitRejectedCount = result.rejectedCount + capacityDroppedCount
                    try session.commitExtraction(
                        request: request,
                        drafts: acceptedDrafts,
                        rejectedCount: commitRejectedCount
                    )
                    DiscoverScanLog.logCommit(
                        sourceID: sourceID,
                        reason: "ok",
                        candidateCount: acceptedDrafts.count
                    )
                    let endState = commitRejectedCount > 0 ? "partialSuccess" : "succeeded"
                    DiscoverScanLog.logStateTransition(sourceID: sourceID, from: "uploading", to: endState)
                    persistCache()
                } catch is CancellationError {
                    try? session.cancelRequest(sourceID: sourceID)
                    DiscoverScanLog.logStateTransition(sourceID: sourceID, from: "uploading", to: "cancelled")
                    persistCache()
                } catch is TimeoutError {
                    _ = session.failExtraction(request: request)
                    DiscoverScanLog.logStateTransition(sourceID: sourceID, from: "uploading", to: "failed")
                    // Per-photo failed badge only — avoid blocking alert spam on batch scans.
                    persistCache()
                } catch BeanExplorerSessionError.staleExtractionRequest {
                    DiscoverScanLog.logCommit(sourceID: sourceID, reason: "stale_request", candidateCount: 0)
                    persistCache()
                } catch {
                    _ = session.failExtraction(request: request)
                    let reason: String
                    if case BagPhotoScannerError.requestFailed(let status) = error {
                        reason = "http_\(status)"
                    } else if case ArkResponseError.outputLimitExceeded = error {
                        reason = "output_limit"
                    } else if case BagPhotoScannerError.missingAPIKey = error {
                        reason = "missing_api_key"
                    } else if case BeanExplorerSessionError.candidateLimitReached = error {
                        reason = "candidate_limit"
                    } else {
                        reason = String(describing: type(of: error))
                    }
                    DiscoverScanLog.logExtractFailure(sourceID: sourceID, reason: reason)
                    DiscoverScanLog.logStateTransition(sourceID: sourceID, from: "uploading", to: "failed")
                    // Only hard-alert for config problems the user must fix outside retry.
                    if case BagPhotoScannerError.missingAPIKey = error {
                        errorMessage = error.localizedDescription
                    } else if case ArkResponseError.outputLimitExceeded = error {
                        errorMessage = error.localizedDescription
                    } else if case BeanExplorerSessionError.candidateLimitReached = error {
                        errorMessage = "This comparison already has \(BeanExplorerSession.maximumCandidates) coffees."
                    }
                    persistCache()
                }
            }
        }
        refreshComparisonAfterExtractionIfSettled()
    }

    private func refreshComparisonAfterExtractionIfSettled() {
        guard BeanExplorerWorkScheduling.canRefreshComparison(
            isLoadingPhotoItems: isLoadingPhotoItems,
            queuedScanCount: scanQueue.count,
            activeScanCount: scanTasks.count
        ) else { return }
        refreshComparison(allowFlavorLookup: true)
    }

    private func normalizeFlavorNotes(profile: BeanExplorerProfile, scorer: BeanExplorerScorer, revision: Int) async {
        let allowedFamilies = Set(profile.lexicon.categoryTerms.keys)
        var learned = LearnedFlavorCache.shared.load(allowedFamilies: allowedFamilies)

        func applyMappings(_ mappings: [String: LearnedFlavorMapping]) {
            var familiesByKey: [String: [String]] = [:]
            var suppressedKeys: Set<String> = []
            for (rawKey, mapping) in mappings {
                let key = BeanExplorerScorer.contractNormalize(rawKey)
                guard !key.isEmpty, mapping.isValid(allowedFamilies: allowedFamilies) else { continue }
                if mapping.kind == "flavor" {
                    familiesByKey[key] = mapping.families
                } else if mapping.kind == "intensity" {
                    suppressedKeys.insert(key)
                }
            }
            if !familiesByKey.isEmpty || !suppressedKeys.isEmpty {
                session.adoptFlavorClassifications(familiesByKey, suppressedIntensityKeys: suppressedKeys)
            }
        }

        applyMappings(learned)

        let pending = Array(Set(session.activeCandidates.flatMap { candidate in
            candidate.draft.flavorNotes.filter { note in
                guard candidate.appliedFlavorAliases[note] == nil,
                      !SellerIntensityWording.contains(note),
                      !scorer.unmatchedDescriptors([note]).isEmpty else {
                    return false
                }
                let key = BeanExplorerScorer.contractNormalize(note)
                return !key.isEmpty && learned[key] == nil
            }
        })).sorted()

        guard !pending.isEmpty else {
            persistCache()
            return
        }

        let normalizer = CoffeeDescriptorNormalizer(profile: profile)
        for start in stride(from: 0, to: pending.count, by: 60) {
            guard !Task.isCancelled else { return }
            do {
                let batch = Array(pending[start..<min(start + 60, pending.count)])
                let classified = try await normalizer.classifyUnmatchedNotes(batch)
                if !classified.isEmpty {
                    LearnedFlavorCache.shared.save(classified, allowedFamilies: allowedFamilies)
                    for (rawKey, mapping) in classified {
                        let key = BeanExplorerScorer.contractNormalize(rawKey)
                        if !key.isEmpty {
                            learned[key] = mapping
                        }
                    }
                }
            } catch {
                let reason = (error as? CoffeeDescriptorNormalizerError).map(Self.normalizationFailureReason) ?? "error"
                DiscoverScanLog.logNormalizationFallback(reason: reason)
                break
            }
        }
        guard !Task.isCancelled, comparisonRevision == revision else { return }
        applyMappings(learned)
        persistCache()
    }

    private func scanWithRetry(
        imageData: Data,
        remainingCapacity: Int,
        sourceID: UUID,
        attempt: Int = 1
    ) async throws -> BeanExplorerExtractionResult {
        do {
            let result = try await withTimeout(seconds: scanTimeoutSeconds) {
                try await BeanExplorerPhotoScanner().scan(
                    imageData: imageData,
                    remainingCapacity: remainingCapacity,
                    sourceID: sourceID
                )
            }
            if result.candidates.isEmpty, attempt < 3 {
                try await retryDelay(for: attempt)
                return try await scanWithRetry(
                    imageData: imageData,
                    remainingCapacity: remainingCapacity,
                    sourceID: sourceID,
                    attempt: attempt + 1
                )
            }
            return result
        } catch {
            guard attempt < 3, isRetryableScanError(error) else { throw error }
            try await retryDelay(for: attempt)
            return try await scanWithRetry(
                imageData: imageData,
                remainingCapacity: remainingCapacity,
                sourceID: sourceID,
                attempt: attempt + 1
            )
        }
    }

    private func retryDelay(for attempt: Int) async throws {
        let nanoseconds = 400_000_000 * UInt64(attempt)
        try await Task.sleep(nanoseconds: nanoseconds)
    }

    private func withTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw TimeoutError()
            }
            guard let value = try await group.next() else {
                throw TimeoutError()
            }
            return value
        }
    }

    @ViewBuilder
    private func sourceStatus(_ sourceID: UUID) -> some View {
        switch session.activeSource(id: sourceID)?.requestState {
        case .uploading:
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("Scanning packages")
        case .succeeded(let count):
            if count == 0 {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("No coffees found; tap to retry")
            } else {
                Label("\(count)", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .accessibilityLabel("Found \(count) candidates")
            }
        case .partialSuccess(let validCount, let rejectedCount):
            Label("\(validCount)/\(validCount + rejectedCount)", systemImage: "exclamationmark.circle")
                .font(.caption)
                .foregroundStyle(.orange)
                .accessibilityLabel("Found \(validCount) candidates; skipped \(rejectedCount) packages")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityLabel("Scan failed")
        case .cancelled:
            Image(systemName: "arrow.clockwise.circle")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Read interrupted; tap to resume")
        case .idle, .none:
            EmptyView()
        }
    }

    private func sourceCanScan(_ sourceID: UUID) -> Bool {
        guard let state = session.activeSource(id: sourceID)?.requestState else { return false }
        return BeanExplorerWorkScheduling.isRetryableExtractionState(state)
    }

    private func sourceStateDescription(_ sourceID: UUID) -> String {
        switch session.activeSource(id: sourceID)?.requestState {
        case .uploading:
            return "scanning"
        case .succeeded(let count):
            return count == 0 ? "found no coffees; tap to retry and resend to Ark" : "found \(count) coffees"
        case .partialSuccess(let validCount, let rejectedCount):
            if validCount == 0 {
                return "found no coffees, skipped \(rejectedCount); tap to retry and resend to Ark"
            }
            return "found \(validCount) coffees, skipped \(rejectedCount)"
        case .failed:
            return "scan failed; tap to retry and resend to Ark"
        case .cancelled:
            return "read interrupted; tap to resume and resend to Ark"
        case .idle, .none:
            return "waiting"
        }
    }

    private var scoreCandidates: [BeanExplorerScoreCandidate] {
        session.activeCandidates.map(BeanExplorerCandidateReview.scoreCandidate)
    }

    private func currentProfileAndSignature() throws -> (profile: BeanExplorerProfile, liveSignature: String) {
        let bundled = try BeanExplorerProfileResource.load()
        guard let store else {
            return (bundled, "")
        }
        let result = LiveTasteProfileBuilder.effectiveProfile(baseline: bundled, store: store)
        return (result.effectiveProfile, result.hasLocalChanges ? result.liveSignature : "")
    }

    private var scorableCandidateCount: Int {
        guard let resolved = try? currentProfileAndSignature(),
              let scorer = try? BeanExplorerScorer(profile: resolved.profile) else { return 0 }
        return scoreCandidates.filter { scorer.exclusionReason($0) == nil }.count
    }

    private var isScanning: Bool {
        isLoadingPhotoItems || !scanQueue.isEmpty || !scanTasks.isEmpty || session.activeSources.contains { source in
            if case .uploading = source.requestState { return true }
            return false
        }
    }

    private var canRetryExtraction: Bool {
        BeanExplorerWorkScheduling.canRetryExtraction(
            retryableSourceCount: retryableSourceIDs.count,
            isScanning: isScanning
        )
    }

    private var canRetryTasteProfile: Bool {
        let pipelineIsActiveOrComplete: Bool
        switch comparisonPipelineState {
        case .matching, .ranking, .complete:
            pipelineIsActiveOrComplete = true
        case .idle, .failed:
            pipelineIsActiveOrComplete = false
        }
        return BeanExplorerWorkScheduling.canRetryTasteProfile(
            retryableSourceCount: retryableSourceIDs.count,
            scorableCandidateCount: scorableCandidateCount,
            isScanning: isScanning,
            pipelineIsActiveOrComplete: pipelineIsActiveOrComplete
        )
    }

    private var successfullyReadSourceCount: Int {
        session.activeSources.filter {
            BeanExplorerWorkScheduling.isSuccessfullyReadExtractionState($0.requestState)
        }.count
    }

    private var retryableSourceIDs: [UUID] {
        session.activeSources.compactMap { source in
            guard source.kind == .image,
                  BeanExplorerWorkScheduling.isRetryableExtractionState(source.requestState),
                  images.contains(where: { $0.id == source.id }) else { return nil }
            return source.id
        }
    }

    @MainActor
    private func retryUnreadPhotos() {
        for sourceID in retryableSourceIDs {
            startScan(sourceID: sourceID)
        }
    }

    private func invalidateComparison(keepExisting: Bool) {
        comparisonRevision += 1
        comparisonTask?.cancel()
        comparisonTask = nil
        if keepExisting {
            comparisonPipelineState = .idle
        } else {
            comparison = nil
            comparisonPipelineState = .idle
            rankingSignature = nil
        }
    }

    private func refreshComparison(force: Bool = false, allowFlavorLookup: Bool = false) {
        guard BeanExplorerWorkScheduling.canRefreshComparison(
            isLoadingPhotoItems: isLoadingPhotoItems,
            queuedScanCount: scanQueue.count,
            activeScanCount: scanTasks.count
        ) else { return }
        guard force || comparisonTask == nil else { return }

        let precheckSig = (try? currentProfileAndSignature().liveSignature) ?? ""
        let signature = BeanExplorerPersistence.rankingSignature(for: session, extraProfileSignature: precheckSig)
        if !force,
           BeanExplorerWorkScheduling.canReuseComparison(
               hasComparison: comparison != nil,
               previousSignature: rankingSignature,
               currentSignature: signature
           ) {
            comparisonPipelineState = .complete
            persistCache()
            return
        }

        comparisonRevision += 1
        comparisonTask?.cancel()
        let revision = comparisonRevision
        guard session.activeCandidates.count >= 2 || ((force || allowFlavorLookup) && !session.activeCandidates.isEmpty) else {
            if comparison == nil {
                comparisonPipelineState = .idle
                rankingSignature = nil
                persistCache()
            }
            return
        }
        comparisonPipelineState = .matching(total: scoreCandidates.count)

        comparisonTask = Task {
            do {
                let resolved = try currentProfileAndSignature()
                let profile = resolved.profile
                let liveSig = resolved.liveSignature
                let scorer = try BeanExplorerScorer(profile: profile)
                if force || allowFlavorLookup {
                    await normalizeFlavorNotes(profile: profile, scorer: scorer, revision: revision)
                }
                try Task.checkCancellation()
                guard comparisonRevision == revision else { return }
                guard scoreCandidates.count >= 2 else {
                    comparisonTask = nil
                    comparisonPipelineState = .idle
                    persistCache()
                    return
                }

                comparisonPipelineState = .ranking
                let result = try scorer.compare(scoreCandidates)
                guard result.ranking.count >= 2 else {
                    throw BeanExplorerScoringError.insufficientCandidates
                }

                await MainActor.run {
                    guard comparisonRevision == revision else { return }
                    comparison = result
                    for score in result.ranking {
                        DiscoverScanLog.logUnmatchedDescriptors(
                            candidateID: score.candidateID,
                            descriptors: score.unmatchedDescriptors ?? []
                        )
                    }
                    rankingSignature = BeanExplorerPersistence.rankingSignature(for: session, extraProfileSignature: liveSig)
                    comparisonTask = nil
                    comparisonPipelineState = .complete
                    persistCache()
                }
            } catch {
                await MainActor.run {
                    guard comparisonRevision == revision else { return }
                    comparisonTask = nil
                    if comparison == nil {
                        comparison = nil
                    }
                    DiscoverScanLog.logScoreFailure(reason: scoreFailureReason(error))
                    if let normError = error as? CoffeeDescriptorNormalizerError {
                        comparisonPipelineState = .failed(.profile)
                        errorMessage = "Flavor note normalization failed: \(normError.localizedDescription)"
                    } else if error is BeanExplorerScoringError {
                        comparisonPipelineState = .failed(.rank)
                        DiscoverScanLog.log.info("score_skip insufficient_or_scoring_error")
                    } else if !(error is CancellationError) {
                        comparisonPipelineState = .failed(.profile)
                        errorMessage = "The taste profile could not be verified."
                    }
                    persistCache()
                }
            }
        }
    }

    private static func normalizationFailureReason(
        _ error: CoffeeDescriptorNormalizerError
    ) -> String {
        switch error {
        case .requestTimedOut:
            return "timeout"
        case .networkUnavailable:
            return "network"
        case .requestFailed(let statusCode) where statusCode == 429:
            return "rate_limit"
        case .requestFailed(let statusCode) where (500..<600).contains(statusCode):
            return "server"
        case .invalidResponse, .invalidJSON, .unknownFamily, .invalidOriginOrProcess:
            return "invalid_response"
        case .missingAPIKey:
            return "missing_api_key"
        case .transportFailed, .retryLimitExceeded, .requestFailed:
            return "error"
        }
    }

    private func displayNotes(for score: BeanExplorerScore) -> [String]? {
        guard let candidate = session.activeCandidates.first(where: { $0.id == score.id }) else { return nil }
        return candidate.draft.flavorNotes.map { note in
            candidate.appliedFlavorAliases[note] ?? FlavorNoteTranslation.canonical(note)
        }
    }

    private func isRetryableScanError(_ error: Error) -> Bool {
        if error is TimeoutError { return true }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost:
                return true
            default:
                return false
            }
        }

        if let scannerError = error as? BagPhotoScannerError {
            return scannerError.isRetryableExtractionFailure
        }
        if let responseError = error as? ArkResponseError {
            return responseError.isRetryableExtractionFailure
        }
        return false
    }

    private func scoreFailureReason(_ error: Error) -> String {
        if error is CancellationError { return "cancelled" }
        if error is BeanExplorerScoringError { return "scoring" }
        if error is CoffeeDescriptorNormalizerError { return "normalization" }
        return "profile"
    }

    private func restoreCacheIfNeeded() {
        guard !didRestoreCache else { return }
        didRestoreCache = true
        guard let restored = BeanExplorerPersistence.load() else { return }
        session = restored.session
        images = restored.images.map { CollectedImage(id: $0.id, image: $0.image, data: $0.data) }
        let imageIDs = Set(images.map(\.id))
        for source in session.activeSources where source.kind == .image && !imageIDs.contains(source.id) {
            try? session.removeSource(sourceID: source.id)
        }
        session.archiveSellerIntensityWording()
        // In-flight work from a prior process cannot continue; resumeIncompleteScans restarts it.
        for source in session.activeSources {
            if case .uploading = source.requestState {
                try? session.cancelRequest(sourceID: source.id)
            }
        }

        let liveSig = (try? currentProfileAndSignature().liveSignature) ?? ""
        let signature = BeanExplorerPersistence.rankingSignature(for: session, extraProfileSignature: liveSig)
        if restored.rankingComplete,
           let comparison = restored.comparison,
           comparison.ranking.count >= 2,
           restored.rankingSignature == signature {
            self.comparison = comparison
            rankingSignature = signature
            comparisonPipelineState = .complete
            return
        }

        // Keep the photo-loaded session on screen; scoring runs after resumes finish (or now if ready).
        refreshComparison()
    }

    /// Clear orphaned work, then restart each interrupted photo once without waiting for a tap.
    @MainActor
    private func resumeIncompleteScans() {
        // Orphan .uploading rows (no live Task) can pin the UI on "Reading…" forever.
        for source in session.activeSources where source.kind == .image {
            if case .uploading = source.requestState, scanTasks[source.id] == nil {
                try? session.cancelRequest(sourceID: source.id)
            }
        }
        let resumable = session.sourcesToResumeAutomatically(
            liveSourceIDs: Set(scanTasks.keys).union(scanQueue)
        ).filter { sourceID in images.contains { $0.id == sourceID } }
        guard !resumable.isEmpty else { return }
        for sourceID in resumable {
            try? session.markAutomaticResumeAttempted(sourceID: sourceID)
        }
        // Persist first: the once-per-photo mark must survive a crash during the read.
        persistCache()
        for sourceID in resumable {
            startScan(sourceID: sourceID)
        }
    }

    private func persistCache() {
        BeanExplorerPersistence.save(
            session: session,
            images: images.map { ($0.id, $0.data) },
            comparison: comparison,
            rankingSignature: rankingSignature,
            rankingComplete: comparisonPipelineState == .complete && comparison != nil
        )
    }

    private func clearComparison(persist: Bool) {
        scanTasks.values.forEach { $0.cancel() }
        scanTasks.removeAll()
        scanQueue.removeAll()
        invalidateComparison(keepExisting: false)
        rankingSignature = nil
        session.clear()
        images = []
        if persist {
            BeanExplorerPersistence.clear()
        }
    }

    private func frontierExplanation(_ score: BeanExplorerScore) -> String {
        let bridge = score.familiarBridges.first.map {
            "Familiar bridge: \($0.familyName), seen in \($0.lovedCount) Loved coffees across \($0.observations) rated examples."
        } ?? ""
        let novelty = score.noveltyDimensions.isEmpty
            ? "Its exploration value comes from the balance of this shortlist."
            : "It adds \(score.noveltyDimensions.joined(separator: ", "))."
        return "\(bridge) \(novelty) Risk: these are seller claims, and direct-history adjustment is unavailable."
    }

    private func shouldShowFrontierPick(_ comparison: BeanExplorerComparison) -> Bool {
        guard comparison.frontierPick != nil else { return false }
        
        // Check if novelty scores are meaningfully different
        let allNovelties = comparison.ranking.map { $0.novelty }
        guard !allNovelties.isEmpty else { return false }
        
        let maxNovelty = allNovelties.max() ?? 0
        let minNovelty = allNovelties.min() ?? 0
        
        // Show only if there's meaningful novelty differentiation (> 0.05 spread)
        return maxNovelty - minNovelty > 0.05
    }
    
    private func candidateName(_ candidateID: String) -> String {
        guard let candidate = session.activeCandidates.first(where: { $0.id == candidateID }) else {
            return candidateID
        }
        
        let roaster = candidate.draft.roaster.isEmpty ? "Unknown roaster" : RoasterIdentity.displayName(candidate.draft.roaster)
        let name = candidate.draft.name.isEmpty ? "Unknown coffee" : candidate.draft.name
        return "\(roaster) — \(name)"
    }

    private func message(for error: Error) -> String {
        switch error {
        case BeanExplorerSessionError.imageSourceLimitReached:
            return "This comparison already has \(BeanExplorerSession.maximumImageSources) photos."
        case BeanExplorerSessionError.candidateLimitReached:
            return "This comparison already has \(BeanExplorerSession.maximumCandidates) coffees."
        case BeanExplorerSessionError.candidateNotFound:
            return "The candidate is no longer available."
        case BeanExplorerSessionError.promptContractMismatch:
            // Kept for API compatibility; runtime no longer hard-blocks on hash drift.
            return "The image could not be read. Touch and hold the photo to try again."
        case BeanExplorerImageError.imageTooLarge:
            return "The photo could not be reduced below the 4 MB session limit."
        default:
            return "The source could not be added."
        }
    }
}

private enum BeanExplorerImageError: Error {
    case invalidImage
    case imageTooLarge
}

private struct TimeoutError: Error {}

private extension String {
    var explorerFlavorNotes: [String] {
        components(separatedBy: CharacterSet(charactersIn: ",，、;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

#else

struct BeanExplorerView: View {
    var store: CoffeeJournalStore? = nil

    var body: some View {
        Text("Bean comparison is available on iPhone.")
    }
}

#endif
