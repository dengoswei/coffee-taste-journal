@preconcurrency import CoreBluetooth
import Combine
import CoffeeJournalCore
import Foundation

struct MavoLiveBrewSnapshot: Equatable {
    enum Activity: Equatable {
        case waiting
        case brewing
        case completed
    }

    var activity: Activity = .waiting
    var methodName: String?
    var doseGrams: Double = 0
    var waterGrams: Double = 0
    var elapsedMilliseconds: Int = 0
    var samples: [BrewWeightSample] = []

    var ratio: Double {
        guard doseGrams > 0 else { return 0 }
        return waterGrams / doseGrams
    }
}

struct MavoConnectionAttemptBudget: Equatable {
    static let maximumAttempts = 3

    private(set) var attemptsStarted = 0
    private(set) var isActive = false

    var remainingAttempts: Int {
        max(Self.maximumAttempts - attemptsStarted, 0)
    }

    mutating func startFreshGeneration() {
        attemptsStarted = 0
        isActive = true
    }

    mutating func startFreshGenerationIfIdle() {
        guard !isActive else { return }
        startFreshGeneration()
    }

    mutating func beginAttempt() -> Int? {
        guard isActive, attemptsStarted < Self.maximumAttempts else { return nil }
        attemptsStarted += 1
        return attemptsStarted
    }

    mutating func finishGeneration() {
        isActive = false
    }
}

enum MavoBrewValidationError: Error, Equatable, LocalizedError {
    case nonFiniteValue
    case negativeValue
    case valueOutOfRange
    case timestampRegression
    case incompleteCompletedBrew

    var errorDescription: String? {
        switch self {
        case .nonFiniteValue: "MAVO returned a non-finite value."
        case .negativeValue: "MAVO returned a negative value."
        case .valueOutOfRange: "MAVO returned a value outside the supported range."
        case .timestampRegression: "MAVO sample timestamps moved backwards."
        case .incompleteCompletedBrew: "MAVO marked an incomplete brew as completed."
        }
    }
}

struct MavoValidatedBrewSnapshot: Equatable {
    let snapshot: MavoLiveBrewSnapshot
    let warnings: [String]

    func capture(
        deviceIdentifier: String,
        deviceSerial: String? = nil,
        firmwareVersion: String? = nil,
        completedAt: Date = Date()
    ) -> BrewCapture {
        BrewCapture(
            deviceIdentifier: deviceIdentifier,
            deviceSerial: deviceSerial,
            firmwareVersion: firmwareVersion,
            completedAt: completedAt,
            durationMilliseconds: snapshot.elapsedMilliseconds,
            samples: snapshot.samples,
            provenanceByField: [
                "doseGrams": .device,
                "waterGrams": .device,
                "durationMilliseconds": .device,
                "samples": .device,
                "waterToCoffeeRatio": .derived
            ]
        )
    }
}

enum MavoBrewSnapshotValidator {
    static func validate(
        _ snapshot: MavoLiveBrewSnapshot,
        requiresCompletion: Bool
    ) throws -> MavoValidatedBrewSnapshot {
        let numericValues = [snapshot.doseGrams, snapshot.waterGrams]
            + snapshot.samples.map(\.weightGrams)
        guard numericValues.allSatisfy(\.isFinite) else {
            throw MavoBrewValidationError.nonFiniteValue
        }
        guard numericValues.allSatisfy({ $0 >= 0 }), snapshot.elapsedMilliseconds >= 0 else {
            throw MavoBrewValidationError.negativeValue
        }
        guard snapshot.doseGrams <= 200,
              snapshot.waterGrams <= 3_000,
              snapshot.elapsedMilliseconds <= 7_200_000,
              snapshot.samples.count <= 20_000,
              snapshot.samples.allSatisfy({ $0.weightGrams <= 3_000 && $0.elapsedMilliseconds <= 7_200_000 }) else {
            throw MavoBrewValidationError.valueOutOfRange
        }

        var previousTimestamp = -1
        for sample in snapshot.samples {
            guard sample.elapsedMilliseconds >= 0 else {
                throw MavoBrewValidationError.negativeValue
            }
            guard sample.elapsedMilliseconds >= previousTimestamp else {
                throw MavoBrewValidationError.timestampRegression
            }
            previousTimestamp = sample.elapsedMilliseconds
        }

        if requiresCompletion || snapshot.activity == .completed {
            guard snapshot.activity == .completed,
                  snapshot.doseGrams > 0,
                  snapshot.waterGrams > 0,
                  snapshot.elapsedMilliseconds > 0,
                  snapshot.samples.count >= 2,
                  (snapshot.samples.last?.elapsedMilliseconds ?? 0) <= snapshot.elapsedMilliseconds else {
                throw MavoBrewValidationError.incompleteCompletedBrew
            }
        }

        var warnings: [String] = []
        if snapshot.doseGrams > 60 { warnings.append("Dose is unusually high") }
        if snapshot.waterGrams > 1_000 { warnings.append("Water is unusually high") }
        if snapshot.ratio > 0, !(5...30).contains(snapshot.ratio) {
            warnings.append("Ratio is unusual")
        }
        if snapshot.elapsedMilliseconds > 1_800_000 {
            warnings.append("Duration is unusually long")
        }
        return MavoValidatedBrewSnapshot(snapshot: snapshot, warnings: warnings)
    }
}

@MainActor
final class MavoBluetoothManager: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle
        case bluetoothUnavailable
        case permissionDenied
        case searching
        case connecting
        case connected
        case multipleDevices
        case unavailable
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var deviceName = "MAVO LUMICURVE"
    @Published private(set) var receivedFrameCount = 0
    @Published private(set) var liveBrew = MavoLiveBrewSnapshot()
    @Published private(set) var finalizedCapture: BrewCapture?
    @Published private(set) var attemptsStarted = 0
    @Published private(set) var isRefreshing = false
    @Published private(set) var validationMessage: String?
    @Published private(set) var lastFrameHex: String?

    var title: String {
        if finalizedCapture != nil { return "MAVO brew captured" }
        return switch phase {
        case .idle: "MAVO not connected"
        case .bluetoothUnavailable: "Bluetooth is off"
        case .permissionDenied: "Bluetooth permission needed"
        case .searching, .connecting: "Connecting to MAVO"
        case .connected: "MAVO connected"
        case .multipleDevices: "Multiple MAVO scales found"
        case .unavailable: "MAVO not found"
        case .failed: "MAVO connection failed"
        }
    }

    var isConnected: Bool { phase == .connected }
    var hasValidatedBrewData: Bool {
        finalizedCapture != nil
            || liveBrew.activity != .waiting
                && (liveBrew.doseGrams > 0
                    || liveBrew.waterGrams > 0
                    || liveBrew.elapsedMilliseconds > 0
                    || !liveBrew.samples.isEmpty)
    }
    var isGreen: Bool { hasValidatedBrewData }
    var isConnectionGenerationActive: Bool { attemptBudget.isActive }
    var canRetry: Bool {
        isSessionActive
            && finalizedCapture == nil
            && (isConnected || (!attemptBudget.isActive && !isConnected))
    }
    var canRefresh: Bool { isConnected || finalizedCapture != nil }

    private static let serviceUUIDString = "FFF0"
    private static let characteristicUUIDs = Set(["FFF1", "FFF2", "FFF3"])
    private static let rememberedPeripheralKey = "coffeeJournal.mavo.peripheralIdentifier"
    private static let attemptTimeout: TimeInterval = 8
    private static let retryDelay: TimeInterval = 1
    private static let refreshTimeout: TimeInterval = 3

    private lazy var central = CBCentralManager(delegate: self, queue: .main)
    private var connectedPeripheral: CBPeripheral?
    private var pendingNotificationUUIDs: Set<String> = []
    private var readableCharacteristics: [String: CBCharacteristic] = [:]
    private var attemptBudget = MavoConnectionAttemptBudget()
    private var attemptTimeoutWorkItem: DispatchWorkItem?
    private var retryWorkItem: DispatchWorkItem?
    private var refreshTimeoutWorkItem: DispatchWorkItem?
    private var isSessionActive = false
    private var initialCentralStateResolved = false
    private var generationToken = 0
    private var connectedGenerationToken: Int?
    private var pendingRefreshAfterConnection = false

    func start() {
        guard !isSessionActive else { return }
        isSessionActive = true
        initialCentralStateResolved = false
        phase = .idle
        validationMessage = nil
        liveBrew = MavoLiveBrewSnapshot()
        finalizedCapture = nil
        receivedFrameCount = 0
        lastFrameHex = nil

        let currentState = central.state
        if currentState != .unknown && currentState != .resetting {
            initialCentralStateResolved = true
            if currentState == .poweredOn {
                beginConnectionGeneration(preserveCapture: false)
            } else {
                updateUnavailableState(for: currentState)
            }
        }
    }

    func retry() {
        guard isSessionActive, canRetry else { return }
        guard central.state == .poweredOn else {
            updateUnavailableState(for: central.state)
            return
        }
        beginConnectionGeneration(preserveCapture: false)
    }

    func refresh() {
        guard isSessionActive, canRefresh, !isRefreshing else { return }
        if isConnected {
            performConnectedRefresh()
            return
        }
        guard !attemptBudget.isActive, central.state == .poweredOn else { return }
        pendingRefreshAfterConnection = true
        beginConnectionGeneration(preserveCapture: true)
    }

    func stop() {
        isSessionActive = false
        terminateActiveBluetoothWork(preserveFinalizedCapture: false)
    }

    func suspendForInactivity() {
        guard isSessionActive else { return }
        terminateActiveBluetoothWork(preserveFinalizedCapture: true)
    }

    private func terminateActiveBluetoothWork(preserveFinalizedCapture: Bool) {
        generationToken += 1
        attemptBudget.finishGeneration()
        attemptsStarted = attemptBudget.attemptsStarted
        pendingRefreshAfterConnection = false
        cancelScheduledWork()
        disconnectTransport()
        if finalizedCapture == nil {
            liveBrew = MavoLiveBrewSnapshot()
        }
        if !preserveFinalizedCapture {
            finalizedCapture = nil
        }
        phase = .idle
    }

    func acceptDecodedSnapshot(
        _ snapshot: MavoLiveBrewSnapshot,
        deviceIdentifier: String? = nil,
        completedAt: Date = Date()
    ) {
        guard finalizedCapture == nil else { return }
        do {
            let validated = try MavoBrewSnapshotValidator.validate(
                snapshot,
                requiresCompletion: snapshot.activity == .completed
            )
            validationMessage = validated.warnings.isEmpty ? nil : validated.warnings.joined(separator: ". ")
            liveBrew = validated.snapshot
            guard snapshot.activity == .completed else { return }

            let identifier = deviceIdentifier
                ?? connectedPeripheral?.identifier.uuidString
                ?? UserDefaults.standard.string(forKey: Self.rememberedPeripheralKey)
                ?? "unknown-mavo"
            finalizedCapture = validated.capture(
                deviceIdentifier: identifier,
                completedAt: completedAt
            )
            attemptBudget.finishGeneration()
            attemptsStarted = attemptBudget.attemptsStarted
            cancelScheduledWork()
            disconnectTransport()
            phase = .idle
        } catch {
            validationMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    static func isCandidate(advertisedName: String, advertisedServiceUUIDs: [String]) -> Bool {
        _ = advertisedServiceUUIDs
        return advertisedName == "MAVO LUMICURVE"
    }

    private func beginConnectionGeneration(preserveCapture: Bool) {
        guard isSessionActive, central.state == .poweredOn else { return }
        generationToken += 1
        attemptBudget.startFreshGeneration()
        attemptsStarted = 0
        validationMessage = nil
        receivedFrameCount = 0
        lastFrameHex = nil
        if !preserveCapture {
            liveBrew = MavoLiveBrewSnapshot()
            finalizedCapture = nil
        }
        beginNextAttempt(generation: generationToken)
    }

    private func beginNextAttempt(generation: Int) {
        guard isSessionActive,
              generation == generationToken,
              central.state == .poweredOn,
              let attempt = attemptBudget.beginAttempt() else {
            exhaustGeneration(message: "MAVO was not ready after three attempts.")
            return
        }
        attemptsStarted = attempt
        cancelAttemptWork()
        disconnectTransport()
        connectedGenerationToken = generation

        if attempt == 1,
           let rawIdentifier = UserDefaults.standard.string(forKey: Self.rememberedPeripheralKey),
           let identifier = UUID(uuidString: rawIdentifier),
           let remembered = central.retrievePeripherals(withIdentifiers: [identifier]).first {
            connect(remembered, generation: generation)
        } else {
            phase = .searching
            central.scanForPeripherals(
                withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
            )
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  self.isSessionActive,
                  generation == self.generationToken,
                  self.attemptBudget.isActive,
                  self.phase != .connected else { return }
            self.failCurrentAttempt(
                generation: generation,
                message: "MAVO did not become ready within eight seconds."
            )
        }
        attemptTimeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.attemptTimeout, execute: workItem)
    }

    private func connect(_ peripheral: CBPeripheral, generation: Int) {
        guard isSessionActive, generation == generationToken, attemptBudget.isActive else { return }
        central.stopScan()
        connectedPeripheral = peripheral
        connectedGenerationToken = generation
        pendingNotificationUUIDs.removeAll()
        readableCharacteristics.removeAll()
        peripheral.delegate = self
        phase = .connecting
        central.connect(peripheral)
    }

    private func markProtocolReady(_ peripheral: CBPeripheral) {
        guard callbackIsCurrent(peripheral) else { return }
        attemptTimeoutWorkItem?.cancel()
        attemptTimeoutWorkItem = nil
        phase = .connected
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.rememberedPeripheralKey)
        if pendingRefreshAfterConnection {
            pendingRefreshAfterConnection = false
            performConnectedRefresh()
        }
    }

    private func failCurrentAttempt(generation: Int, message: String) {
        guard generation == generationToken, attemptBudget.isActive else { return }
        cancelAttemptWork()
        disconnectTransport()
        phase = .failed(message)

        guard attemptBudget.remainingAttempts > 0,
              isSessionActive,
              central.state == .poweredOn else {
            exhaustGeneration(message: message)
            return
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  self.isSessionActive,
                  generation == self.generationToken,
                  self.attemptBudget.isActive else { return }
            self.beginNextAttempt(generation: generation)
        }
        retryWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryDelay, execute: workItem)
    }

    private func exhaustGeneration(message: String) {
        cancelAttemptWork()
        disconnectTransport()
        attemptBudget.finishGeneration()
        attemptsStarted = attemptBudget.attemptsStarted
        pendingRefreshAfterConnection = false
        phase = message.contains("ready") ? .unavailable : .failed(message)
    }

    private func performConnectedRefresh() {
        guard isConnected, !isRefreshing else { return }
        isRefreshing = true
        for characteristic in readableCharacteristics.values {
            connectedPeripheral?.readValue(for: characteristic)
        }
        let workItem = DispatchWorkItem { [weak self] in
            self?.isRefreshing = false
        }
        refreshTimeoutWorkItem?.cancel()
        refreshTimeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.refreshTimeout, execute: workItem)
    }

    private func callbackIsCurrent(_ peripheral: CBPeripheral) -> Bool {
        isSessionActive
            && connectedGenerationToken == generationToken
            && connectedPeripheral?.identifier == peripheral.identifier
    }

    private func cancelAttemptWork() {
        attemptTimeoutWorkItem?.cancel()
        attemptTimeoutWorkItem = nil
        retryWorkItem?.cancel()
        retryWorkItem = nil
    }

    private func cancelScheduledWork() {
        cancelAttemptWork()
        refreshTimeoutWorkItem?.cancel()
        refreshTimeoutWorkItem = nil
        isRefreshing = false
    }

    private func disconnectTransport() {
        central.stopScan()
        let peripheral = connectedPeripheral
        connectedPeripheral = nil
        connectedGenerationToken = nil
        pendingNotificationUUIDs.removeAll()
        readableCharacteristics.removeAll()
        if let peripheral, peripheral.state != .disconnected {
            central.cancelPeripheralConnection(peripheral)
        }
    }

    private func updateUnavailableState(for state: CBManagerState) {
        switch state {
        case .unauthorized: phase = .permissionDenied
        case .poweredOff, .unsupported: phase = .bluetoothUnavailable
        case .unknown, .resetting: phase = .idle
        case .poweredOn: break
        @unknown default: phase = .bluetoothUnavailable
        }
    }
}

extension MavoBluetoothManager: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard isSessionActive else { return }

        if !initialCentralStateResolved {
            guard central.state != .unknown && central.state != .resetting else { return }
            initialCentralStateResolved = true
            if central.state == .poweredOn {
                beginConnectionGeneration(preserveCapture: false)
            } else {
                updateUnavailableState(for: central.state)
            }
            return
        }

        guard central.state != .poweredOn else { return }
        generationToken += 1
        attemptBudget.finishGeneration()
        attemptsStarted = attemptBudget.attemptsStarted
        pendingRefreshAfterConnection = false
        cancelScheduledWork()
        disconnectTransport()
        if finalizedCapture == nil {
            updateUnavailableState(for: central.state)
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard isSessionActive, attemptBudget.isActive, phase == .searching else { return }
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
            ?? ""
        let advertisedServices = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?
            .map(\.uuidString) ?? []
        guard Self.isCandidate(
            advertisedName: advertisedName,
            advertisedServiceUUIDs: advertisedServices
        ) else { return }
        deviceName = advertisedName
        connect(peripheral, generation: generationToken)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard callbackIsCurrent(peripheral) else { return }
        peripheral.discoverServices([CBUUID(string: Self.serviceUUIDString)])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard callbackIsCurrent(peripheral) else { return }
        failCurrentAttempt(
            generation: generationToken,
            message: error?.localizedDescription ?? "The scale could not be reached."
        )
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard callbackIsCurrent(peripheral) else { return }
        connectedPeripheral = nil
        connectedGenerationToken = nil
        pendingNotificationUUIDs.removeAll()
        readableCharacteristics.removeAll()
        guard finalizedCapture == nil else { return }
        failCurrentAttempt(
            generation: generationToken,
            message: error?.localizedDescription ?? "MAVO disconnected before the brew completed."
        )
    }
}

extension MavoBluetoothManager: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard callbackIsCurrent(peripheral) else { return }
        if let error {
            failCurrentAttempt(generation: generationToken, message: error.localizedDescription)
            return
        }
        guard let service = peripheral.services?.first(where: {
            $0.uuid == CBUUID(string: Self.serviceUUIDString)
        }) else {
            failCurrentAttempt(generation: generationToken, message: "MAVO service FFF0 was not exposed.")
            return
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard callbackIsCurrent(peripheral) else { return }
        if let error {
            failCurrentAttempt(generation: generationToken, message: error.localizedDescription)
            return
        }
        let supported = (service.characteristics ?? []).filter {
            Self.characteristicUUIDs.contains($0.uuid.uuidString)
        }
        let notificationCharacteristics = supported.filter {
            $0.properties.contains(.notify) || $0.properties.contains(.indicate)
        }
        guard !supported.isEmpty, !notificationCharacteristics.isEmpty else {
            failCurrentAttempt(
                generation: generationToken,
                message: "MAVO data notification channels were not exposed."
            )
            return
        }

        pendingNotificationUUIDs = Set(notificationCharacteristics.map(\.uuid.uuidString))
        readableCharacteristics = Dictionary(
            uniqueKeysWithValues: supported.compactMap { characteristic in
                characteristic.properties.contains(.read)
                    ? (characteristic.uuid.uuidString, characteristic)
                    : nil
            }
        )
        for characteristic in supported {
            if characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
            if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard callbackIsCurrent(peripheral),
              pendingNotificationUUIDs.contains(characteristic.uuid.uuidString) else { return }
        if let error {
            failCurrentAttempt(generation: generationToken, message: error.localizedDescription)
            return
        }
        guard characteristic.isNotifying else {
            failCurrentAttempt(
                generation: generationToken,
                message: "MAVO notification subscription was rejected."
            )
            return
        }
        pendingNotificationUUIDs.remove(characteristic.uuid.uuidString)
        if pendingNotificationUUIDs.isEmpty {
            markProtocolReady(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard callbackIsCurrent(peripheral), error == nil, let data = characteristic.value, !data.isEmpty else { return }
        receivedFrameCount += 1
        lastFrameHex = data.map { String(format: "%02x", $0) }.joined()
        if isRefreshing {
            refreshTimeoutWorkItem?.cancel()
            refreshTimeoutWorkItem = nil
            isRefreshing = false
        }
        // FFF1/FFF2 static reads currently return protocol-version strings.
        // Business decoding remains fail-closed until a screen-correlated
        // request/response trace proves field boundaries and completion opcodes.
    }
}
