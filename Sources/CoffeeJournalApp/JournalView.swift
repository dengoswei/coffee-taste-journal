import CoffeeJournalCore
import Charts
import SwiftUI

struct QuickLogLaunch: Identifiable, Equatable {
    let bagID: UUID

    var id: UUID { bagID }
}

struct JournalView: View {
    let store: CoffeeJournalStore
    @ScaledMetric(relativeTo: .body) private var quickLogCardHeight: CGFloat = 192
    @State private var quickLogLaunch: QuickLogLaunch?
    @State private var selectedQuickLogBagID: UUID?
    @State private var editingLog: BrewLog?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                quickLogCard
                timeline
            }
            .padding(20)
        }
        .background(CoffeeTheme.background.ignoresSafeArea())
        .navigationTitle("Journal")
        .sheet(item: $quickLogLaunch) { launch in
            QuickLogSheet(store: store, initialBagID: launch.bagID)
                .id(launch.id)
        }
        .sheet(item: $editingLog) { log in
            QuickLogSheet(store: store, editingLog: log)
        }
        .onAppear {
            ensureQuickLogSelection()
        }
        .onChange(of: store.activeBags.map(\.id)) { _, _ in
            ensureQuickLogSelection()
        }
    }

    private var quickLogCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Quick Log")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(CoffeeTheme.subtle)
                    .textCase(.uppercase)

                Spacer()

                if store.activeBags.count > 1 {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.caption)
                        .foregroundStyle(CoffeeTheme.subtle)
                }
            }

            if !store.activeBags.isEmpty {
                PeekBeanCarousel(
                    items: store.activeBags,
                    selectedID: $selectedQuickLogBagID,
                    height: quickLogCardHeight,
                    cardWidthRatio: 0.80
                ) { bag in
                    QuickLogBeanCard(store: store, bag: bag)
                        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .onTapGesture {
                            selectedQuickLogBagID = bag.id
                            quickLogLaunch = QuickLogLaunch(bagID: bag.id)
                        }
                }

                Text("\(quickLogSelectionIndex + 1) of \(store.activeBags.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "cup.and.saucer")
                        .font(.title2)
                        .foregroundStyle(CoffeeTheme.accent)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(CoffeeTheme.background))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("No active beans")
                            .font(.headline)
                        Text("Add or reactivate a bean before logging a cup.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .coffeeCard()
            }
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Taste Memory")
                .font(.title2.weight(.bold))

            if store.recentLogs.isEmpty {
                Text("Logged cups will appear here, newest first.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .coffeeCard()
                    .padding(.top, 14)
            } else {
                ForEach(TasteMemoryLedgerPresentation.monthGroups(for: store.recentLogs)) { group in
                    TasteMemoryMonthHeader(group: group)
                        .padding(.top, 6)

                    Divider()
                        .overlay(CoffeeTheme.divider)

                    ForEach(Array(group.logs.enumerated()), id: \.element.id) { index, log in
                        SwipeToDeleteLogRow(store: store, log: log, onOpen: {
                            editingLog = log
                        }) {
                            withAnimation(.snappy) {
                                store.deleteBrewLog(log.id)
                            }
                        }

                        if index < group.logs.count - 1 {
                            Divider()
                                .overlay(CoffeeTheme.divider)
                        }
                    }
                }
            }
        }
    }

    private var selectedQuickLogBag: CoffeeBag? {
        store.activeBags.first { $0.id == selectedQuickLogBagID } ?? store.activeBags.first
    }

    private var quickLogSelectionIndex: Int {
        guard let selectedQuickLogBag else { return 0 }
        return store.activeBags.firstIndex(where: { $0.id == selectedQuickLogBag.id }) ?? 0
    }

    private func ensureQuickLogSelection() {
        guard !store.activeBags.isEmpty else {
            selectedQuickLogBagID = nil
            return
        }
        if selectedQuickLogBagID == nil || !store.activeBags.contains(where: { $0.id == selectedQuickLogBagID }) {
            selectedQuickLogBagID = store.activeBags.first?.id
        }
    }

}

private struct QuickLogBeanCard: View {
    let store: CoffeeJournalStore
    let bag: CoffeeBag

    var body: some View {
        let coffee = store.coffee(for: bag.coffeeID)
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay {
                FlavorArtworkImage(filename: coffee?.flavorArtwork?.cardFilename, cornerRadius: 20)
            }

            LinearGradient(
                colors: [.black.opacity(0.06), .black.opacity(0.66)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 9) {
                Text(coffee?.roaster.nonEmpty ?? "Unknown roaster")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(beanSubtitle(for: coffee))
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)

                if let notes = flavorNotes(for: coffee) {
                    Text(notes)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                }

                HStack(spacing: 10) {
                    ProgressView(value: bag.remainingRatio)
                        .tint(.white)
                    Text(bag.remainingGrams.gramsText + " left")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                }
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.13), radius: 14, x: 0, y: 8)
        .padding(.vertical, 4)
    }

    private func beanSubtitle(for coffee: Coffee?) -> String {
        guard let coffee else { return "Ready to log" }
        let details = [coffee.origin, coffee.process]
            .compactMap(\.nonEmpty)
            .joined(separator: " · ")
        return details.isEmpty ? "Ready to log" : details
    }

    private func flavorNotes(for coffee: Coffee?) -> String? {
        guard let coffee else { return nil }
        let notes = coffee.flavorNotes.prefix(4).joined(separator: ", ")
        return notes.isEmpty ? nil : notes
    }
}

private struct PeekBeanCarousel<Item: Identifiable, Card: View>: View where Item.ID == UUID {
    let items: [Item]
    @Binding var selectedID: UUID?
    var height: CGFloat
    var cardWidthRatio: CGFloat
    var spacing: CGFloat = 12
    var showsEdgeHints = true
    @ViewBuilder var card: (Item) -> Card

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let cardWidth = min(width * cardWidthRatio, width - 34)
            let sideInset = max(CGFloat.zero, (width - cardWidth) / 2)

            ScrollView(.horizontal) {
                LazyHStack(spacing: spacing) {
                    ForEach(items) { item in
                        card(item)
                            .frame(width: cardWidth, height: height)
                            .id(item.id)
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                    .opacity(phase.isIdentity ? 1 : 0.58)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, sideInset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selectedID)
            .overlay(alignment: .leading) {
                CarouselEdgeHint(edge: .leading, isVisible: showsEdgeHints && canScrollPrevious)
            }
            .overlay(alignment: .trailing) {
                CarouselEdgeHint(edge: .trailing, isVisible: showsEdgeHints && canScrollNext)
            }
            .animation(.snappy, value: selectedID)
        }
        .frame(height: height)
    }

    private var selectedIndex: Int {
        guard let selectedID, let index = items.firstIndex(where: { $0.id == selectedID }) else { return 0 }
        return index
    }

    private var canScrollPrevious: Bool {
        items.count > 1 && selectedIndex > 0
    }

    private var canScrollNext: Bool {
        items.count > 1 && selectedIndex + 1 < items.count
    }
}

private struct CarouselEdgeHint: View {
    var edge: HorizontalEdge
    var isVisible: Bool

    var body: some View {
        ZStack(alignment: edge == .leading ? .leading : .trailing) {
            LinearGradient(
                colors: edge == .leading
                    ? [CoffeeTheme.background.opacity(0.82), CoffeeTheme.background.opacity(0)]
                    : [CoffeeTheme.background.opacity(0), CoffeeTheme.background.opacity(0.82)],
                startPoint: .leading,
                endPoint: .trailing
            )

            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(CoffeeTheme.accent.opacity(0.32))
                .frame(width: 4, height: 74)
                .padding(edge == .leading ? .leading : .trailing, 3)
        }
        .frame(width: 34)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(false)
    }
}

private struct SwipeToDeleteLogRow: View {
    let store: CoffeeJournalStore
    let log: BrewLog
    let onOpen: () -> Void
    let onDelete: () -> Void
    @State private var offsetX: CGFloat = 0
    private let revealWidth: CGFloat = 88

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 0) {
                Spacer()
                Button {
                    withAnimation(.snappy) {
                        offsetX = 0
                    }
                    onDelete()
                } label: {
                    Image(systemName: "trash")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .background(Circle().fill(Color.red.opacity(0.86)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete taste memory")
            }
            .padding(.trailing, 16)

            TasteMemoryLedgerRow(store: store, log: log)
                .padding(.vertical, 16)
                .background(CoffeeTheme.background)
                .contentShape(Rectangle())
                .offset(x: offsetX)
                .onTapGesture {
                    if offsetX < 0 {
                        withAnimation(.snappy) {
                            offsetX = 0
                        }
                    } else {
                        onOpen()
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            offsetX = min(0, max(-revealWidth, value.translation.width))
                        }
                        .onEnded { value in
                            if value.translation.width < -44 {
                                withAnimation(.snappy) {
                                    offsetX = -revealWidth
                                }
                            } else {
                                withAnimation(.snappy) {
                                    offsetX = 0
                                }
                            }
                        }
                )
        }
    }
}

struct TasteMemoryMonthGroup: Identifiable, Equatable {
    let id: Date
    let monthName: String
    let logs: [BrewLog]
}

enum TasteMemoryLedgerPresentation {
    static func monthGroups(
        for logs: [BrewLog],
        calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "en_US_POSIX")
    ) -> [TasteMemoryMonthGroup] {
        let grouped = Dictionary(grouping: logs) { log in
            let components = calendar.dateComponents([.year, .month], from: log.date)
            return calendar.date(from: components) ?? calendar.startOfDay(for: log.date)
        }

        return grouped
            .map { monthStart, monthLogs in
                TasteMemoryMonthGroup(
                    id: monthStart,
                    monthName: monthStart.formatted(
                        .dateTime.month(.wide).locale(locale)
                    ),
                    logs: monthLogs.sorted { $0.date > $1.date }
                )
            }
            .sorted { $0.id > $1.id }
    }

    static func noteText(for log: BrewLog) -> String {
        let note = log.tastingNote.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? "Add tasting note" : note
    }

    static func metadataText(for log: BrewLog) -> String {
        var values: [String] = []
        if let grams = log.details?.doseGrams ?? log.gramsUsed, grams.isFinite, grams >= 0 {
            values.append(grams.gramsText)
        }
        if let details = log.details {
            values.append(details.method.rawValue)
            if !details.doseWaterRatio.isEmpty {
                values.append(details.doseWaterRatio)
            }
        }
        return values.joined(separator: " · ")
    }
}

private struct TasteMemoryMonthHeader: View {
    let group: TasteMemoryMonthGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(group.logs.count) \(group.logs.count == 1 ? "cup" : "cups") · \(group.monthName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack {
                Text("Coffee")
                Spacer()
                Text("Date")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(CoffeeTheme.subtle)
            .textCase(.uppercase)
        }
        .padding(.top, 2)
        .padding(.bottom, 8)
    }
}

private struct TasteMemoryLedgerRow: View {
    let store: CoffeeJournalStore
    let log: BrewLog

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Capsule(style: .continuous)
                .fill(verdictColor)
                .frame(width: 4, height: 44)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(displayName)
                        .font(.headline.weight(.semibold))
                        .lineLimit(2)

                    Spacer(minLength: 8)

                    Text(log.date.shortCoffeeDate)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(log.verdict?.rawValue ?? "Brew saved")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(verdictColor)

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle()
                        .fill(verdictColor)
                        .frame(width: 5, height: 5)

                    Text(TasteMemoryLedgerPresentation.noteText(for: log))
                        .font(.subheadline)
                        .foregroundStyle(hasTastingNote ? Color.primary : CoffeeTheme.accent)
                        .lineLimit(3)
                }

                let metadata = TasteMemoryLedgerPresentation.metadataText(for: log)
                if !metadata.isEmpty {
                    Text(metadata)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
    }

    private var displayName: String {
        guard let coffee = store.coffee(for: log.coffeeID) else { return "Unknown coffee" }
        return coffee.name.nonEmpty ?? coffee.roaster.nonEmpty ?? "Unknown coffee"
    }

    private var hasTastingNote: Bool {
        !log.tastingNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var verdictColor: Color {
        switch log.verdict {
        case .loved:
            Color(red: 0.61, green: 0.05, blue: 0.16)
        case .liked:
            Color(red: 0.86, green: 0.50, blue: 0.02)
        case .ok:
            CoffeeTheme.subtle
        case .disliked:
            Color(red: 0.68, green: 0.20, blue: 0.16)
        case nil:
            CoffeeTheme.subtle.opacity(0.72)
        }
    }

    private var accessibilityLabel: String {
        [
            displayName,
            log.date.shortCoffeeDate,
            log.verdict?.rawValue ?? "Brew saved",
            TasteMemoryLedgerPresentation.noteText(for: log),
            TasteMemoryLedgerPresentation.metadataText(for: log)
        ]
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
    }
}

struct BrewLogRow: View {
    let store: CoffeeJournalStore
    let log: BrewLog

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName)
                .foregroundStyle(CoffeeTheme.accent)
                .frame(width: 34, height: 34)
                .background(Circle().fill(CoffeeTheme.background))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(displayName)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text(log.date.shortCoffeeDate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(tasteSummary)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if let grams = log.gramsUsed {
                        Label(grams.gramsText, systemImage: "scalemass")
                    }
                    if let details = log.details {
                        Label(details.method.rawValue, systemImage: "slider.horizontal.3")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var displayName: String {
        guard let coffee = store.coffee(for: log.coffeeID) else { return "Unknown coffee" }
        return coffee.name.nonEmpty ?? coffee.roaster.nonEmpty ?? "Unknown coffee"
    }

    private var tasteSummary: String {
        let note = log.tastingNote.trimmingCharacters(in: .whitespacesAndNewlines)
        return switch (log.verdict, note.isEmpty) {
        case let (verdict?, false): "\(verdict.rawValue) · \(note)"
        case let (verdict?, true): verdict.rawValue
        case (nil, false): note
        case (nil, true): "Brew saved · Add tasting"
        }
    }

    private var iconName: String {
        switch log.details?.method {
        case .e1Prima: "cup.and.saucer.fill"
        case .aeropress: "circle.hexagongrid"
        case .oreaV4, .none: "triangle"
        }
    }
}

enum LogCupBrewInputPresentation: Equatable {
    case manual
    case mavoWaiting
    case mavoCompleted

    static func resolve(
        isMavoConnected: Bool,
        hasCompletedMavoCapture: Bool,
        hasCompletedLiveMavoCapture: Bool = false
    ) -> Self {
        if hasCompletedMavoCapture || hasCompletedLiveMavoCapture { return .mavoCompleted }
        return isMavoConnected ? .mavoWaiting : .manual
    }
}

enum MavoStatusTone: Equatable {
    case red
    case green

    static func resolve(
        phase: MavoBluetoothManager.Phase,
        hasCompletedCapture: Bool,
        hasValidatedLiveBrew: Bool
    ) -> Self {
        if hasCompletedCapture || hasValidatedLiveBrew { return .green }
        switch phase {
        case .idle, .bluetoothUnavailable, .permissionDenied, .searching, .connecting, .connected,
             .multipleDevices, .unavailable, .failed:
            return .red
        }
    }
}

enum LogCupEditingSelection {
    static func matchingBagID(for log: BrewLog, in bags: [CoffeeBag]) -> UUID? {
        if let recordedBagID = log.bagID,
           let recordedBag = bags.first(where: { $0.id == recordedBagID }),
           recordedBag.coffeeID == log.coffeeID {
            return recordedBag.id
        }

        return bags.first(where: { $0.coffeeID == log.coffeeID })?.id
    }
}

struct QuickLogSheet: View {
    let store: CoffeeJournalStore
    let editingLog: BrewLog?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedBagID: UUID?
    @State private var verdict: Verdict?
    @State private var tastingNote = ""
    @State private var bodyObservation = ""
    @State private var finishObservation = ""
    @State private var acidityObservation = ""
    @State private var bitternessObservation = ""
    @State private var showSensoryDetails = false
    @State private var method: BrewMethod = .oreaV4
    @State private var doseGrams = 15
    @State private var ratioTenths = 150
    @State private var waterTemperature = 90
    @State private var grindSetting = ""
    @State private var durationSeconds = 0
    @State private var showTaste = false
    @StateObject private var mavo = MavoBluetoothManager()

    init(store: CoffeeJournalStore, initialBagID: UUID? = nil, editingLog: BrewLog? = nil) {
        self.store = store
        self.editingLog = editingLog
        let details = editingLog?.details
        let sensory = editingLog?.sensoryObservation
        _selectedBagID = State(initialValue: editingLog?.bagID ?? initialBagID)
        _verdict = State(initialValue: editingLog?.verdict)
        _tastingNote = State(initialValue: editingLog?.tastingNote ?? "")
        _bodyObservation = State(initialValue: sensory?.body ?? "")
        _finishObservation = State(initialValue: sensory?.finish ?? "")
        _acidityObservation = State(initialValue: sensory?.acidity ?? "")
        _bitternessObservation = State(initialValue: sensory?.bitterness ?? "")
        _method = State(initialValue: details?.method ?? .oreaV4)
        let initialDose = details?.doseGrams ?? editingLog?.gramsUsed ?? 15
        let initialRatio = details?.waterToCoffeeRatio
            ?? details?.waterGrams.map { initialDose > 0 ? $0 / initialDose : 0 }
            ?? 15
        _doseGrams = State(initialValue: Int(initialDose.rounded()))
        _ratioTenths = State(initialValue: max(10, min(300, Int((initialRatio * 10).rounded()))))
        _waterTemperature = State(initialValue: Int((details?.waterTemperatureCelsius ?? 90).rounded()))
        _grindSetting = State(initialValue: details?.grindSetting ?? "")
        _durationSeconds = State(initialValue: (details?.durationMilliseconds ?? 0) / 1_000)
        let hasTaste = editingLog?.verdict != nil || editingLog?.tastingNote.isEmpty == false || sensory?.isEmpty == false
        _showTaste = State(initialValue: hasTaste)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CoffeeTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        beanSelector
                        brewDetailsSection
                        tasteSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle(editingLog == nil ? "Log Cup" : "Edit Brew")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(selectedBagID == nil || (mavo.isGreen && mavo.finalizedCapture == nil))
                }
            }
            .onAppear {
                configureInitialSelection()
                if editingLog == nil {
                    applyDefaults(for: method)
                    mavo.start()
                }
            }
            .onDisappear { mavo.stop() }
            .onChange(of: store.activeBags.map(\.id)) { _, _ in
                configureInitialSelection()
            }
            .onChange(of: method) { _, newMethod in
                if editingLog == nil {
                    applyDefaults(for: newMethod)
                }
            }
            .onChange(of: mavo.liveBrew) { _, snapshot in
                guard snapshot.activity == .completed else { return }
                doseGrams = Int(snapshot.doseGrams.rounded())
                if snapshot.ratio > 0 {
                    ratioTenths = Int((snapshot.ratio * 10).rounded())
                }
                durationSeconds = snapshot.elapsedMilliseconds / 1_000
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase != .active else { return }
                mavo.suspendForInactivity()
            }
        }
    }

    private var beanSelector: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Bean")

            if let editingLog {
                if let selectedBag {
                    LogCupBeanCard(store: store, bag: selectedBag)
                        .frame(height: 150)
                } else {
                    LogCupBeanCard(store: store, coffeeID: editingLog.coffeeID)
                        .frame(height: 150)
                }
            } else if store.activeBags.isEmpty {
                Text("Add an active bean before logging a cup.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .coffeeCard()
            } else if let selectedBag {
                LogCupBeanCard(store: store, bag: selectedBag)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
            }
        }
    }

    private var tasteSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Taste · Optional")

            if !showTaste {
                Button {
                    withAnimation(.snappy) {
                        showTaste = true
                    }
                } label: {
                    VStack(spacing: 7) {
                        Image(systemName: "plus")
                            .font(.headline)
                        Text("Add taste")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(CoffeeTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(CoffeeTheme.card)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(CoffeeTheme.subtle.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add optional tasting")
            } else {
                VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(Verdict.allCases) { option in
                        Button {
                            verdict = option
                        } label: {
                            Text(option.rawValue)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(verdict == option ? CoffeeTheme.accent : CoffeeTheme.background)
                                .foregroundStyle(verdict == option ? .white : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Taste Memory")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $tastingNote)
                        .frame(minHeight: 112)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(CoffeeTheme.background.opacity(0.72))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if tastingNote.isEmpty {
                                Text("What did you notice?")
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 18)
                                    .allowsHitTesting(false)
                            }
                        }
                }

                DisclosureGroup("Sensory details (optional)", isExpanded: $showSensoryDetails) {
                    VStack(alignment: .leading, spacing: 14) {
                        sensoryChoiceRow(
                            title: "Body",
                            choices: ["tea-like", "silky", "creamy", "heavy"],
                            selection: $bodyObservation
                        )
                        sensoryChoiceRow(
                            title: "Finish",
                            choices: ["short", "clean", "sweet", "lingering"],
                            selection: $finishObservation
                        )
                        sensoryChoiceRow(
                            title: "Acidity",
                            choices: ["low", "medium", "high"],
                            selection: $acidityObservation
                        )
                        sensoryChoiceRow(
                            title: "Bitterness",
                            choices: ["low", "medium", "high"],
                            selection: $bitternessObservation
                        )
                    }
                    .padding(.top, 10)
                }
                .font(.subheadline.weight(.semibold))
                }
                .coffeeCard()
            }
        }
    }

    private func sensoryChoiceRow(title: String, choices: [String], selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 7) {
                ForEach(choices, id: \.self) { choice in
                    Button {
                        selection.wrappedValue = selection.wrappedValue == choice ? "" : choice
                    } label: {
                        Text(choice)
                            .font(.caption)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                selection.wrappedValue == choice ? CoffeeTheme.accent : CoffeeTheme.background,
                                in: Capsule()
                            )
                            .foregroundStyle(selection.wrappedValue == choice ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var brewDetailsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("Brew Details")
                Spacer()
                if editingLog == nil || brewInputPresentation == .mavoCompleted {
                    mavoStatusIndicator
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                wheelPicker(title: "Temperature", value: $waterTemperature, choices: Array(60...100), suffix: "C")

                switch brewInputPresentation {
                case .manual:
                    manualBrewControls
                case .mavoWaiting:
                    mavoLiveBrewDetails
                case .mavoCompleted:
                    mavoCompletedBrewDetails
                }

                grindControl
            }
            .coffeeCard()
        }
    }

    @ViewBuilder
    private var mavoStatusIndicator: some View {
        let badge = HStack(spacing: 5) {
            Text("MAVO")
                .font(.caption.weight(.semibold))
                .foregroundStyle(CoffeeTheme.subtle)
            Circle()
                .fill(mavoStatusColor)
                .frame(width: 9, height: 9)
                .overlay {
                    Circle().stroke(.white.opacity(0.75), lineWidth: 1)
                }
        }
        .frame(minHeight: 44)

        if editingLog == nil {
            Button {
                if mavo.isGreen {
                    mavo.refresh()
                } else {
                    mavo.retry()
                }
            } label: { badge }
                .buttonStyle(.plain)
                .disabled(!mavo.isGreen && !mavo.canRetry)
                .accessibilityLabel(mavo.isGreen ? "MAVO connected. Refresh data" : "MAVO not connected. Try again")
        } else {
            badge
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("MAVO \(mavo.title)")
        }
    }

    private var manualBrewControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Method")
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Method", selection: $method) {
                    ForEach(BrewMethod.allCases) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack(alignment: .top, spacing: 12) {
                wheelPicker(title: "Dose", value: $doseGrams, choices: Array(10...25), suffix: "g")
                ratioPicker
            }

        }
    }

    private var grindControl: some View {
        HStack(spacing: 12) {
            Text("Grind")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("e.g. 6.5 or 24 clicks", text: $grindSetting)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.plain)
                .submitLabel(.done)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(CoffeeTheme.background.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var ratioPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Ratio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(ratioText)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(CoffeeTheme.accent)
            }
#if os(iOS)
            Picker("Ratio", selection: $ratioTenths) {
                ForEach(Array(10...300), id: \.self) { value in
                    Text(ratioText(Double(value) / 10)).tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 64)
            .clipped()
#else
            Picker("Ratio", selection: $ratioTenths) {
                ForEach(Array(10...300), id: \.self) { value in
                    Text(ratioText(Double(value) / 10)).tag(value)
                }
            }
            .pickerStyle(.menu)
#endif
        }
    }

    private var mavoLiveBrewDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Method")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(mavo.liveBrew.methodName ?? "—")
                    .fontWeight(.semibold)
            }

            HStack(spacing: 8) {
                mavoMetric(title: "Dose", value: weightText(mavo.liveBrew.doseGrams))
                mavoMetric(title: "Ratio", value: ratioText(mavo.liveBrew.ratio))
            }

            HStack {
                Text("Duration")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(durationText(mavo.liveBrew.elapsedMilliseconds))
                    .fontWeight(.semibold)
            }

            BrewCurveChart(samples: displaySamples(for: mavo.liveBrew.samples))
        }
    }

    @ViewBuilder
    private var mavoCompletedBrewDetails: some View {
        if let capture = editingLog?.details?.capture ?? mavo.finalizedCapture {
            HStack {
                Text("Method")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(method.rawValue)
                    .fontWeight(.semibold)
            }

            HStack(spacing: 8) {
                mavoMetric(title: "Dose", value: weightText(mavoDisplayDose))
                mavoMetric(title: "Ratio", value: ratioText(mavoDisplayRatio))
            }

            HStack {
                Text("Duration")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(durationText(capture.durationMilliseconds))
                    .fontWeight(.semibold)
            }

            if capture.samples.count >= 2 {
                BrewCurveChart(samples: capture.samples)
            }
        }
    }

    private func mavoMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(CoffeeTheme.background.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(CoffeeTheme.subtle)
            .textCase(.uppercase)
    }

    private func wheelPicker(title: String, value: Binding<Int>, choices: [Int], suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(value.wrappedValue)\(suffix)")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(CoffeeTheme.accent)
            }
#if os(iOS)
            Picker(title, selection: value) {
                ForEach(choices, id: \.self) { choice in
                    Text("\(choice)\(suffix)").tag(choice)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 64)
            .clipped()
#else
            Picker(title, selection: value) {
                ForEach(choices, id: \.self) { choice in
                    Text("\(choice)\(suffix)").tag(choice)
                }
            }
            .pickerStyle(.menu)
#endif
        }
    }

    private var selectedBag: CoffeeBag? {
        if editingLog != nil {
            return store.bag(for: selectedBagID)
        }
        return store.bag(for: selectedBagID) ?? store.activeBags.first
    }

    private var selectedCoffee: Coffee? {
        selectedBag.flatMap { store.coffee(for: $0.coffeeID) }
    }

    private var ratioText: String {
        ratioText(Double(ratioTenths) / 10)
    }

    private func ratioText(_ ratio: Double) -> String {
        guard ratio > 0 else { return "1:0" }
        return ratio.rounded() == ratio
            ? "1:\(Int(ratio))"
            : "1:\(String(format: "%.1f", ratio))"
    }

    private func weightText(_ grams: Double) -> String {
        grams == 0 ? "0g" : String(format: "%.1fg", grams)
    }

    private func displaySamples(for samples: [BrewWeightSample]) -> [BrewWeightSample] {
        guard samples.count < 2 else { return samples }
        return [
            BrewWeightSample(elapsedMilliseconds: 0, weightGrams: 0),
            BrewWeightSample(elapsedMilliseconds: 1_000, weightGrams: 0)
        ]
    }

    private var mavoStatusColor: Color {
        switch MavoStatusTone.resolve(
            phase: mavo.phase,
            hasCompletedCapture: editingLog?.details?.capture != nil,
            hasValidatedLiveBrew: mavo.hasValidatedBrewData
        ) {
        case .red: .red
        case .green: .green
        }
    }

    private var brewInputPresentation: LogCupBrewInputPresentation {
        LogCupBrewInputPresentation.resolve(
            isMavoConnected: mavo.isGreen,
            hasCompletedMavoCapture: editingLog?.details?.capture != nil,
            hasCompletedLiveMavoCapture: mavo.finalizedCapture != nil
        )
    }

    private var mavoDisplayDose: Double {
        mavo.finalizedCapture == nil
            ? Double(doseGrams)
            : mavo.liveBrew.doseGrams
    }

    private var mavoDisplayRatio: Double {
        mavo.finalizedCapture == nil
            ? Double(ratioTenths) / 10
            : mavo.liveBrew.ratio
    }

    private func durationText(_ milliseconds: Int) -> String {
        let totalSeconds = max(milliseconds, 0) / 1_000
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func configureInitialSelection() {
        if let editingLog {
            selectedBagID = LogCupEditingSelection.matchingBagID(for: editingLog, in: store.bags)
            return
        }
        guard !store.activeBags.isEmpty else {
            selectedBagID = nil
            return
        }
        if selectedBagID == nil || !store.activeBags.contains(where: { $0.id == selectedBagID }) {
            selectedBagID = store.activeBags.first?.id
        }
    }

    private func applyDefaults(for method: BrewMethod) {
        switch method {
        case .oreaV4:
            doseGrams = 15
            ratioTenths = 150
            waterTemperature = 90
        case .e1Prima:
            doseGrams = 18
            ratioTenths = 20
            waterTemperature = 90
        case .aeropress:
            doseGrams = 15
            ratioTenths = 140
            waterTemperature = 90
        }
        grindSetting = ""
    }

    private func save() {
        let capture = editingLog?.details?.capture ?? mavo.finalizedCapture
        let capturedSnapshot = mavo.finalizedCapture == nil ? nil : mavo.liveBrew
        let savedDose = capturedSnapshot?.doseGrams ?? Double(doseGrams)
        let savedRatio = capturedSnapshot?.ratio ?? Double(ratioTenths) / 10
        let savedWater = capturedSnapshot?.waterGrams ?? savedDose * savedRatio
        let savedDuration = capturedSnapshot?.elapsedMilliseconds
            ?? (durationSeconds > 0 ? durationSeconds * 1_000 : nil)
        let details = BrewDetails(
            method: method,
            doseGrams: savedDose,
            doseWaterRatio: ratioText(savedRatio),
            waterGrams: savedWater,
            waterToCoffeeRatio: savedRatio,
            durationMilliseconds: savedDuration,
            waterTemperatureCelsius: Double(waterTemperature),
            grindSetting: grindSetting,
            capture: capture
        )
        let sensory = CupSensoryObservation(
            body: bodyObservation.isEmpty ? nil : bodyObservation,
            finish: finishObservation.isEmpty ? nil : finishObservation,
            acidity: acidityObservation.isEmpty ? nil : acidityObservation,
            bitterness: bitternessObservation.isEmpty ? nil : bitternessObservation
        )

        if var editingLog {
            editingLog.verdict = verdict
            editingLog.tastingNote = tastingNote.trimmedForLog
            editingLog.gramsUsed = savedDose
            editingLog.details = details
            editingLog.sensoryObservation = sensory.isEmpty ? nil : sensory
            editingLog.recordCompleteness = capture == nil ? .manual : .mavo
            _ = store.updateBrewLog(editingLog)
        } else {
            guard let selectedBag else { return }
            store.logCup(
                coffeeID: selectedBag.coffeeID,
                bagID: selectedBag.id,
                verdict: showTaste ? verdict : nil,
                tastingNote: showTaste ? tastingNote.trimmedForLog : "",
                gramsUsed: savedDose,
                details: details,
                sensoryObservation: showTaste && !sensory.isEmpty ? sensory : nil
            )
        }
        dismiss()
    }
}

private struct BrewCurveChart: View {
    let samples: [BrewWeightSample]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Brew Curve")
                .font(.subheadline.weight(.semibold))
            Chart(samples, id: \.elapsedMilliseconds) { sample in
                LineMark(
                    x: .value("Time", Double(sample.elapsedMilliseconds) / 1_000),
                    y: .value("Weight", sample.weightGrams)
                )
                .foregroundStyle(CoffeeTheme.accent)
                .interpolationMethod(.monotone)
            }
            .chartXAxisLabel("seconds")
            .chartYAxisLabel("grams")
            .frame(height: 180)
            .accessibilityLabel(curveAccessibilityLabel)
        }
    }

    private var curveAccessibilityLabel: String {
        let finalWeight = samples.last?.weightGrams ?? 0
        let duration = Double(samples.last?.elapsedMilliseconds ?? 0) / 1_000
        return String(
            format: "Final brew curve, %.1f grams over %.0f seconds, %d samples",
            finalWeight,
            duration,
            samples.count
        )
    }
}

private struct LogCupBeanCard: View {
    let store: CoffeeJournalStore
    let coffeeID: UUID
    let bag: CoffeeBag?

    init(store: CoffeeJournalStore, bag: CoffeeBag) {
        self.store = store
        coffeeID = bag.coffeeID
        self.bag = bag
    }

    init(store: CoffeeJournalStore, coffeeID: UUID) {
        self.store = store
        self.coffeeID = coffeeID
        bag = nil
    }

    var body: some View {
        let coffee = store.coffee(for: coffeeID)
        GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                FlavorArtworkImage(filename: coffee?.flavorArtwork?.cardFilename, cornerRadius: 20)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()

                LinearGradient(
                    colors: [.black.opacity(0.08), .black.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(coffee?.roaster.nonEmpty ?? "Unknown roaster")
                            .font(.title3)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Spacer(minLength: 8)

                        if let bag {
                            Text(bag.remainingGrams.gramsText + " left")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }

                    Text(beanSubtitle(for: coffee))
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)

                    if let notes = flavorNotes(for: coffee) {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(2)
                    }

                    if let bag {
                        ProgressView(value: bag.remainingRatio)
                            .tint(.white)
                            .padding(.top, 2)
                    }
                }
                .padding(16)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 5)
        }
    }

    private func beanSubtitle(for coffee: Coffee?) -> String {
        guard let coffee else { return "Ready to log" }
        let details = [coffee.origin, coffee.process]
            .compactMap(\.nonEmpty)
            .joined(separator: " · ")
        return details.isEmpty ? "Ready to log" : details
    }

    private func flavorNotes(for coffee: Coffee?) -> String? {
        guard let coffee else { return nil }
        let notes = coffee.flavorNotes.prefix(4).joined(separator: ", ")
        return notes.isEmpty ? nil : notes
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var trimmedForLog: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
