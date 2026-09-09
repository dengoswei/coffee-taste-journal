import Foundation
import CoreBluetooth
import CryptoKit
import CommonCrypto

// Reproduces PPAuthCommonCMD / AESTool in the official SDK. Applicability to
// CK850 firmware remains experimental; this is not a bypass or a brew decoder.
private func torreAuthPackets(mac: String, nonce: String) -> [Data] {
    precondition(nonce.utf8.count == 15)
    let normalized = mac.uppercased().replacingOccurrences(of: ":", with: "")
    let key = Array(Insecure.MD5.hash(data: Data(normalized.utf8)))
    let iv = Array("2222222222222222".utf8)
    let plain = Array(nonce.utf8)
    var encrypted = [UInt8](repeating: 0, count: plain.count + kCCBlockSizeAES128)
    let capacity = encrypted.count
    var length = 0
    let result = key.withUnsafeBytes { k in
        iv.withUnsafeBytes { v in
            plain.withUnsafeBytes { p in
                encrypted.withUnsafeMutableBytes { out in
                    CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding), k.baseAddress, key.count,
                            v.baseAddress, p.baseAddress, plain.count,
                            out.baseAddress, capacity, &length)
                }
            }
        }
    }
    precondition(result == kCCSuccess)
    let payload = Array(Data(encrypted.prefix(length)).base64EncodedString().utf8)
    let count = (payload.count + 14) / 15
    return (0..<count).map { index in
        var bytes: [UInt8] = [0xc0, UInt8(count), UInt8(index), UInt8(payload.count)]
        bytes += payload[(index * 15)..<min(payload.count, (index + 1) * 15)]
        bytes.append(bytes.reduce(0, ^))
        return Data(bytes)
    }
}

private let probeStarted = ProcessInfo.processInfo.systemUptime
private var traceFile: FileHandle?
private func print(_ line: String) {
    let stamped = String(format: "t=%.3f %@", ProcessInfo.processInfo.systemUptime - probeStarted, line)
    if !line.hasPrefix("RAW uuid=FFF2 bytes=244") {
        Swift.print(stamped)
        fflush(stdout)
    }
    try? traceFile?.write(contentsOf: Data((stamped + "\n").utf8))
}

private struct CoffeeFrame {
    let stage: Int
    let stageSubMode: Int
    let mode: Int
    let weightStatus: Int
    let timerStatus: Int
    let unit: Int
    let flowRate: Double
    let duration: Int
    let ratioField: Double
    let weightField: Double
    let coffeeField: Double
    let removedWeight: Double
    let cupWeight: Double

    var stageName: String {
        ["set_ratio", "place_pot", "place_filter", "add_coffee", "wait_water", "pouring", "finished", "show_ratio"]
            .indices.contains(stage) ? ["set_ratio", "place_pot", "place_filter", "add_coffee", "wait_water", "pouring", "finished", "show_ratio"][stage] : "unknown_\(stage)"
    }

    var modeName: String {
        switch mode {
        case 0: return "pour_over_1"
        case 1: return "pour_over_2_or_manual"
        case 2: return "espresso"
        default: return "unknown_\(mode)"
        }
    }

    static func decode(_ data: Data) -> CoffeeFrame? {
        let b = [UInt8](data)
        guard b.count == 19, b[0] == 0x14 else { return nil }
        func le16(_ index: Int) -> Int {
            Int(b[index]) | (Int(b[index + 1]) << 8)
        }
        let weightSign = (b[3] & 0x40) == 0 ? 1.0 : -1.0
        let coffeeSign = (b[2] & 0x10) == 0 ? 1.0 : -1.0
        let removedSign = (b[2] & 0x20) == 0 ? 1.0 : -1.0
        return CoffeeFrame(
            stage: Int(b[2] & 0x0f),
            stageSubMode: Int((b[3] >> 7) & 0x01),
            mode: Int(b[3] & 0x03),
            weightStatus: Int((b[3] >> 4) & 0x03),
            timerStatus: Int((b[3] >> 2) & 0x03),
            unit: Int(b[4]),
            flowRate: Double(le16(5)) / 10.0,
            duration: le16(7),
            ratioField: Double(le16(9)) / 10.0,
            weightField: Double(le16(11)) / 10.0 * weightSign,
            coffeeField: Double(le16(13)) / 10.0 * coffeeSign,
            removedWeight: Double(le16(15)) / 10.0 * removedSign,
            cupWeight: Double(le16(17)) / 10.0
        )
    }
}

final class MAVOMorreProbe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var central: CBCentralManager!
    private var target: CBPeripheral?
    private var fff1: CBCharacteristic?
    private var fff2: CBCharacteristic?
    private var lastTrafficAt = Date.distantPast
    private var keepAliveTimer: Timer?
    private var cachedDoseFromCoffeeField = 0.0
    private var cachedUserDoseFromAddCoffeeStage = 0.0
    private var coffeeFrameCount = 0
    private var validCoffeeFrameCount = 0
    private var curvePointCount = 0
    private var lastStage: Int?
    private var captureLines: [String] = []
    private let captureURL: URL?
    private var didSendMTUNegotiation = false
    private var didSendTimeSync = false
    private var didSendHistoryCountRequest = false
    private var didSendHistoryPayloadRequest = false
    private let shouldFetchHistory: Bool
    private let startPourRatio: Double?
    private var didSendStartPour = false
    private var sessionGeneration = 0
    private var logReceiving = false
    private var deviceLog = Data()
    private var expectedLogBytes = 0
    private var expectedLogSequence = 0
    private var logSequenceValid = true
    private var logCaptureNumber = 0
    private var heartbeatAwaitingSince: Date?
    private var healthTimer: Timer?
    private var stopping = false
    private(set) var firstConnectedAt: Date?
    private var connectAttempts = 0
    private var bindingState: UInt8?
    private var didTestBinding = false
    private var restoreBindingRequired = false
    private var didTestAuth = false
    private let authMAC: String?
    private var observationMeasureSent = false
    private var rawPacketCounts: [String: Int] = [:]

    init(
        capturePath: String? = nil,
        fetchHistory: Bool = false,
        startPourRatio: Double? = nil,
        authMAC: String? = nil
    ) {
        captureURL = capturePath.map { URL(fileURLWithPath: $0) }
        shouldFetchHistory = fetchHistory
        self.startPourRatio = startPourRatio
        self.authMAC = authMAC
        super.init()
        if let captureURL {
            FileManager.default.createFile(atPath: captureURL.path, contents: nil)
            traceFile = try? FileHandle(forWritingTo: captureURL)
        }
        healthTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let sent = self.heartbeatAwaitingSince,
                  Date().timeIntervalSince(sent) >= 5 else { return }
            print("HEARTBEAT_TIMEOUT no_reply_for_5s link_unresponsive_sleep_cause_unconfirmed")
            self.heartbeatAwaitingSince = nil
        }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    private func capture(_ line: String) {
        print(line)
        captureLines.append(line)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        print("CENTRAL_STATE=\(central.state.rawValue)")
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil)
        print("SCAN_STARTED")
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        guard name == "MAVO LUMICURVE", target?.state != .connecting,
              target?.state != .connected, connectAttempts < 3 else { return }
        connectAttempts += 1
        print("FOUND id=\(peripheral.identifier.uuidString) rssi=\(RSSI)")
        target = peripheral
        peripheral.delegate = self
        central.stopScan()
        central.connect(peripheral)
        let attempt = connectAttempts
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.connectAttempts == attempt, peripheral.state == .connecting else { return }
            print("CONNECT_TIMEOUT attempt=\(attempt)")
            self.central.cancelPeripheralConnection(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        print("CONNECTED")
        if firstConnectedAt == nil { firstConnectedAt = Date() }
        sessionGeneration += 1
        peripheral.discoverServices([CBUUID(string: "FFF0")])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        print("CONNECT_FAILED error=\(error?.localizedDescription ?? "")")
        restartScanAfterDisconnect()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        print("DISCONNECTED error=\(error?.localizedDescription ?? "")")
        restartScanAfterDisconnect()
    }

    private func restartScanAfterDisconnect() {
        guard !stopping else { return }
        sessionGeneration += 1
        observationMeasureSent = false
        fff1 = nil
        fff2 = nil
        didSendMTUNegotiation = false
        didSendTimeSync = false
        didSendHistoryCountRequest = false
        didSendHistoryPayloadRequest = false
        didSendStartPour = false
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        heartbeatAwaitingSince = nil
        logReceiving = false
        cachedDoseFromCoffeeField = 0
        cachedUserDoseFromAddCoffeeStage = 0
        lastStage = nil
        guard central.state == .poweredOn, connectAttempts < 3 else {
            print("RECONNECT_BUDGET_EXHAUSTED")
            return
        }
        central.scanForPeripherals(withServices: nil)
        print("SCAN_RESTARTED")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peripheral.services?.first else {
            print("SERVICE_ERROR=\(error?.localizedDescription ?? "missing FFF0")")
            return
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else {
            print("CHAR_ERROR=\(error!.localizedDescription)")
            return
        }
        for characteristic in service.characteristics ?? [] {
            let uuid = characteristic.uuid.uuidString
            print("CHAR uuid=\(uuid) properties=\(characteristic.properties.rawValue)")
            if uuid == "FFF1" { fff1 = characteristic }
            if uuid == "FFF2" { fff2 = characteristic }
            if characteristic.properties.contains(.read) { peripheral.readValue(for: characteristic) }
            if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        print("NOTIFY uuid=\(characteristic.uuid.uuidString) enabled=\(characteristic.isNotifying) error=\(error?.localizedDescription ?? "")")
        guard characteristic.uuid == CBUUID(string: "FFF3"), characteristic.isNotifying else { return }
        startKeepAlive()
        print("TRANSPORT_READY CK850_config=Torre coffee_protocol_unverified")
        sendMTUNegotiationIfPossible()
        let generation = sessionGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, self.sessionGeneration == generation, self.coffeeFrameCount == 0 else { return }
            print("DATA_DEADLINE no_candidate_Morre_coffee_frame_after_12s")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        print("GATT_WRITE_ACK uuid=\(characteristic.uuid.uuidString) error=\(error?.localizedDescription ?? "none")")
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else {
            print("VALUE_ERROR uuid=\(characteristic.uuid.uuidString) error=\(error?.localizedDescription ?? "")")
            return
        }
        lastTrafficAt = Date()
        let hex = data.map { String(format: "%02x", $0) }.joined()
        rawPacketCounts[characteristic.uuid.uuidString, default: 0] += 1
        capture("RAW uuid=\(characteristic.uuid.uuidString) bytes=\(data.count) hex=\(hex)")
        if data == Data([0x10, 0x01, 0x00]) { heartbeatAwaitingSince = nil }
        if characteristic.uuid == CBUUID(string: "FFF1"), data.count == 4,
           data.starts(with: [0x1c, 0x02, 0x02]) {
            bindingState = data[3]
            print("BINDING_STATE=\(data[3])")
            if restoreBindingRequired, data[3] == 0 {
                restoreBindingRequired = false
                print("BINDING_RESTORED_VERIFIED")
            }
            if CommandLine.arguments.contains("--test-binding"), !didTestBinding, data[3] == 0 {
                didTestBinding = true
                restoreBindingRequired = true
                sendControl([0x1c, 0x02, 0x01, 0x01], label: "BIND_TEST_SET_1")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.sendControl([0x1c, 0x02, 0x02, 0], label: "BIND_TEST_READBACK")
                    self?.sendControl([0x24, 0], label: "TORRE_START_MEASURE_BOUND")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                    self?.sendControl([0x1c, 0x02, 0x01, 0], label: "RESTORE_BINDING_0")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 11) { [weak self] in
                    self?.sendControl([0x1c, 0x02, 0x02, 0], label: "RESTORE_READBACK")
                }
            }
        }
        if characteristic.uuid == CBUUID(string: "FFF2"), CommandLine.arguments.contains("--fetch-log") {
            if data.starts(with: [0x01, 0x09, 0x01]), data.count == 11 {
                var ack = data
                ack[2] = 0x02
                logReceiving = true
                deviceLog.removeAll()
                expectedLogBytes = (0..<4).reduce(0) { $0 | (Int(data[3 + $1]) << ($1 * 8)) }
                expectedLogSequence = 0
                logSequenceValid = true
                logCaptureNumber += 1
                peripheral.writeValue(ack, for: characteristic, type: .withResponse)
                print("DEVICE_LOG_HEADER \(hex)")
            } else if logReceiving, data == Data([0x01, 0x01, 0x03]) {
                logReceiving = false
                peripheral.writeValue(data, for: characteristic, type: .withResponse)
                let valid = deviceLog.count == expectedLogBytes && logSequenceValid
                if let path = captureURL?.path {
                    let suffix = String(format: ".device-%03d.txt", logCaptureNumber)
                    try? deviceLog.write(to: URL(fileURLWithPath: path + suffix))
                }
                print("DEVICE_LOG_COMPLETE bytes=\(deviceLog.count) expected=\(expectedLogBytes) valid=\(valid)")
            } else if logReceiving, data.count > 2 {
                let sequence = Int(data[0]) << 8 | Int(data[1])
                if sequence != expectedLogSequence { logSequenceValid = false }
                expectedLogSequence = (sequence + 1) & 0xffff
                deviceLog.append(data.dropFirst(2))
            }
        }
        if characteristic.uuid == CBUUID(string: "FFF1"), data.starts(with: [0x02, 0x02]) {
            if CommandLine.arguments.contains("--manual-observe") {
                print("OBSERVATION_READY no_clock_write no_measure_sent await_human_baseline")
            } else {
                sendTimeSyncIfPossible()
            }
        }
        if characteristic.uuid == CBUUID(string: "FFF1"), data.starts(with: [0x04, 0x01, 0x00]) {
            if CommandLine.arguments.contains("--test-auth"), !didTestAuth {
                let generation = sessionGeneration
                DispatchQueue.main.asyncAfter(deadline: .now() + 13) { [weak self] in
                    guard let self, self.sessionGeneration == generation else { return }
                    self.testAuth()
                }
            }
            if restoreBindingRequired { sendControl([0x1c, 2, 1, 0], label: "RESTORE_AFTER_RECONNECT") }
            if CommandLine.arguments.contains("--start-measure"), let char = fff1 {
                print("TORRE_START_MEASURE_TX hex=2400")
                peripheral.writeValue(Data([0x24, 0x00]), for: char, type: .withResponse)
            }
            if CommandLine.arguments.contains("--diagnostic-reads") { scheduleDiagnosticReads() }
            if startPourRatio != nil {
                sendStartPourIfPossible()
            } else {
                sendHistoryCountRequestIfPossible()
            }
        }
        if characteristic.uuid == CBUUID(string: "FFF2"), data.starts(with: [0x02, 0x01, 0x04]) {
            sendHistoryPayloadRequestIfPossible()
        }
        guard characteristic.uuid == CBUUID(string: "FFF3"), let frame = CoffeeFrame.decode(data) else { return }

        coffeeFrameCount += 1

        if frame.stage != 7, frame.coffeeField > 0 { cachedDoseFromCoffeeField = frame.coffeeField }
        if frame.stage == 3, frame.weightField > 0 { cachedUserDoseFromAddCoffeeStage = frame.weightField }
        var dose = cachedUserDoseFromAddCoffeeStage > 0
            ? cachedUserDoseFromAddCoffeeStage
            : cachedDoseFromCoffeeField
        var doseSource = cachedUserDoseFromAddCoffeeStage > 0
            ? "cached_add_coffee_weight"
            : "live_or_cached_coffee_weight"
        let water = frame.weightField
        if frame.stage == 7, dose <= 0, frame.ratioField > 0, frame.weightField > 0 {
            dose = frame.weightField / frame.ratioField
            doseSource = "derived_total_water_div_ratio"
        }

        let plausible = (0...7).contains(frame.stage)
            && frame.unit == 5
            && (0...2).contains(frame.mode)
            && (0...3).contains(frame.timerStatus)
            && (0...2).contains(frame.weightStatus)
            && (0...7200).contains(frame.duration)
            && (0...100).contains(frame.flowRate)
            && (-200...200).contains(dose)
            && (-200...3000).contains(water)
            && (0...50).contains(frame.ratioField)
        if plausible { validCoffeeFrameCount += 1 }
        if plausible, water >= 0, frame.stage == 4 || frame.stage == 5 || frame.stage == 6 { curvePointCount += 1 }
        if lastStage != frame.stage {
            capture("STAGE_TRANSITION from=\(lastStage.map(String.init) ?? "none") to=\(frame.stage) name=\(frame.stageName)")
            lastStage = frame.stage
        }
        capture(String(format: "COFFEE valid=%@ stage=%d(%@) subMode=%d mode=%d(%@) timerState=%d weightState=%d unit=%d flow=%.1f duration=%d ratio=%.1f water=%.1f dose=%.1f doseSource=%@ rawCoffee=%.1f cachedAddCoffee=%.1f removed=%.1f cup=%.1f",
                     plausible ? "yes" : "no", frame.stage, frame.stageName, frame.stageSubMode, frame.mode, frame.modeName,
                     frame.timerStatus, frame.weightStatus, frame.unit,
                     frame.flowRate, frame.duration, frame.ratioField, water, dose,
                     doseSource, frame.coffeeField, cachedUserDoseFromAddCoffeeStage,
                     frame.removedWeight, frame.cupWeight))
    }

    private func startKeepAlive() {
        guard keepAliveTimer == nil else { return }
        sendHeartbeat()
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.sendHeartbeat()
        }
    }

    private func sendHeartbeat() {
        guard let target, let fff1, target.state == .connected else { return }
        heartbeatAwaitingSince = Date()
        target.writeValue(Data([0x10, 0x00]), for: fff1, type: .withResponse)
        print("KEEPALIVE_TX hex=1000")
    }

    private func scheduleDiagnosticReads() {
        let generation = sessionGeneration
        let commands: [(String, [UInt8])] = [
            ("READ_UNIT", [0x05, 0x02, 0x02, 0x00]),
            ("READ_BINDING", [0x1c, 0x02, 0x02, 0x00]),
            ("READ_LUMINANCE", [0x03, 0x02, 0x02, 0x00])
        ]
        for (index, entry) in commands.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index + 1)) { [weak self] in
                guard let self, self.sessionGeneration == generation,
                      let target = self.target, let char = self.fff1, target.state == .connected else { return }
                print("\(entry.0)_TX hex=\(entry.1.map { String(format: "%02x", $0) }.joined())")
                target.writeValue(Data(entry.1), for: char, type: .withResponse)
            }
        }
        if CommandLine.arguments.contains("--fetch-log") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.sessionGeneration == generation,
                      let target = self.target, let char = self.fff2, target.state == .connected else { return }
                print("READ_DEVICE_LOG_TX uuid=FFF2 hex=010101")
                target.writeValue(Data([0x01, 0x01, 0x01]), for: char, type: .withResponse)
            }
        }
    }

    func handleConsole(_ command: String) {
        if command.hasPrefix("mark ") {
            print("HUMAN_MARK \(command.dropFirst(5))")
            return
        }
        if command == "status" {
            print("OBSERVATION_STATUS link=\(target?.state.rawValue ?? -1) measureSent=\(observationMeasureSent) rawCounts=\(rawPacketCounts)")
            return
        }
        guard let target, target.state == .connected else {
            print("CONSOLE_REJECTED not_connected")
            return
        }
        switch command {
        case "auth":
            testAuth()
        case "log":
            guard let fff2, !logReceiving else { return }
            print("READ_DEVICE_LOG_TX uuid=FFF2 hex=010101")
            target.writeValue(Data([1, 1, 1]), for: fff2, type: .withResponse)
        case "measure":
            guard let fff1 else { return }
            if CommandLine.arguments.contains("--manual-observe") {
                guard !observationMeasureSent else {
                    print("MEASURE_NOT_REPEATED once_per_connection")
                    return
                }
                observationMeasureSent = true
            }
            print("TORRE_START_MEASURE_TX hex=2400")
            target.writeValue(Data([0x24, 0]), for: fff1, type: .withResponse)
        default:
            print("CONSOLE_REJECTED allowed=log,measure,status,mark <observation>,auth (--test-auth required)")
        }
    }

    private func testAuth() {
        guard CommandLine.arguments.contains("--test-auth"), !didTestAuth,
              let target, let fff2, target.state == .connected, !logReceiving else { return }
        guard let authMAC else {
            print("TORRE_AUTH_REJECTED missing_--mac")
            return
        }
        didTestAuth = true
        let nonce = String(UUID().uuidString.lowercased().prefix(15))
        let packets = torreAuthPackets(mac: authMAC, nonce: nonce)
        print("TORRE_AUTH_BEGIN candidate_only packets=\(packets.count)")
        let generation = sessionGeneration
        for (index, packet) in packets.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.2) { [weak self] in
                guard let self, self.sessionGeneration == generation,
                      target.state == .connected else { return }
                print("TORRE_AUTH_TX uuid=FFF2 hex=\(packet.map { String(format: "%02x", $0) }.joined())")
                target.writeValue(packet, for: fff2, type: .withResponse)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.sessionGeneration == generation else { return }
            print("TORRE_AUTH_CHECKPOINT inspect_RAW_response_not_GATT_ACK")
            self.handleConsole("measure")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.sessionGeneration == generation else { return }
            self.handleConsole("log")
        }
    }

    private func sendControl(_ bytes: [UInt8], label: String) {
        guard let target, let fff1, target.state == .connected else {
            print("\(label)_NOT_SENT disconnected")
            return
        }
        print("\(label)_TX hex=\(bytes.map { String(format: "%02x", $0) }.joined())")
        target.writeValue(Data(bytes), for: fff1, type: .withResponse)
    }

    private func sendMTUNegotiationIfPossible() {
        guard !didSendMTUNegotiation, let target, let fff1, target.state == .connected else { return }
        didSendMTUNegotiation = true
        target.writeValue(Data([0x02, 0x00]), for: fff1, type: .withResponse)
        print("MTU_NEGOTIATION_TX hex=0200")
    }

    private func sendTimeSyncIfPossible() {
        guard !didSendTimeSync, let target, let fff1, target.state == .connected else { return }
        didSendTimeSync = true
        let timestamp = UInt32(Date().timeIntervalSince1970).littleEndian
        let timestampBytes = withUnsafeBytes(of: timestamp) { Array($0) }
        let hoursFromGMT = TimeZone.current.secondsFromGMT() / 3600
        let zone = UInt8(abs(hoursFromGMT) & 0x7f) | (hoursFromGMT < 0 ? 0x80 : 0x00)
        let command = Data([0x04, 0x06] + timestampBytes + [zone, 0x01])
        target.writeValue(command, for: fff1, type: .withResponse)
        print("TIME_SYNC_TX hex=\(command.map { String(format: "%02x", $0) }.joined())")
    }

    private func sendHistoryCountRequestIfPossible() {
        guard shouldFetchHistory, !didSendHistoryCountRequest,
              let target, let fff2, target.state == .connected else { return }
        didSendHistoryCountRequest = true
        let command = Data([0x02, 0x01, 0x03])
        target.writeValue(command, for: fff2, type: .withResponse)
        print("HISTORY_COUNT_TX uuid=FFF2 hex=020103")
    }

    private func sendStartPourIfPossible() {
        guard !didSendStartPour, let ratio = startPourRatio,
              let target, let fff1, target.state == .connected else { return }
        didSendStartPour = true
        let scaled = UInt16(max(10, min(990, Int(ratio * 10.0)))).littleEndian
        let ratioBytes = withUnsafeBytes(of: scaled) { Array($0) }
        let command = Data([0x57, 0x02] + ratioBytes)
        target.writeValue(command, for: fff1, type: .withResponse)
        print("START_POUR_TX ratio=\(ratio) hex=\(command.map { String(format: "%02x", $0) }.joined())")
    }

    private func sendHistoryPayloadRequestIfPossible() {
        guard shouldFetchHistory, !didSendHistoryPayloadRequest,
              let target, let fff2, target.state == .connected else { return }
        didSendHistoryPayloadRequest = true
        let command = Data([0x0e, 0x01, 0x04])
        target.writeValue(command, for: fff2, type: .withResponse)
        print("HISTORY_PAYLOAD_TX uuid=FFF2 hex=0e0104")
    }

    func stop() {
        stopping = true
        if restoreBindingRequired { print("WARNING_BINDING_RESTORE_NOT_VERIFIED") }
        sessionGeneration += 1
        healthTimer?.invalidate()
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        if let target, target.state != .disconnected { central.cancelPeripheralConnection(target) }
        central.stopScan()
        let summary = "PROBE_SUMMARY coffeeFrames=\(coffeeFrameCount) validFrames=\(validCoffeeFrameCount) curvePoints=\(curvePointCount) lastStage=\(lastStage.map(String.init) ?? "none")"
        capture(summary)
        try? traceFile?.synchronize()
        print("PROBE_STOPPED")
    }
}

private func runDecoderSelfTest() {
    let auth = torreAuthPackets(mac: "AA:BB:CC:DD:EE:FF", nonce: "01234567-89ab-c")
    precondition(auth.count == 2 && auth[0].count == 20 && auth[1].count == 14)
    precondition(auth[0].prefix(4) == Data([0xc0, 2, 0, 24]))
    precondition(auth[1].prefix(4) == Data([0xc0, 2, 1, 24]))
    precondition(auth.allSatisfy { $0.reduce(0, ^) == 0 })
    let encoded = auth.reduce(into: Data()) { result, packet in
        result.append(packet.dropFirst(4).dropLast())
    }
    // Independently checked with OpenSSL AES-128-CBC, not another copy of this encoder.
    precondition(String(data: encoded, encoding: .utf8) == "N+tfRlQXWvT0ozOKakKjVg==")
    print("AUTH_SELF_TEST vector=\(auth.map { $0.map { String(format: "%02x", $0) }.joined() }.joined(separator: ","))")
    let pouring = Data([
        0x14, 0x00, 0x05, 0x15, 0x05,
        0x17, 0x00, 0xa5, 0x00, 0x96, 0x00,
        0xca, 0x08, 0x96, 0x00, 0x00, 0x00, 0x90, 0x01
    ])
    guard let frame = CoffeeFrame.decode(pouring) else { fatalError("self-test decode failed") }
    precondition(frame.stage == 5 && frame.stageName == "pouring")
    precondition(frame.mode == 1 && frame.timerStatus == 1 && frame.weightStatus == 1)
    precondition(frame.flowRate == 2.3 && frame.duration == 165)
    precondition(frame.ratioField == 15.0 && frame.weightField == 225.0)
    precondition(frame.coffeeField == 15.0 && frame.cupWeight == 40.0)
    precondition(CoffeeFrame.decode(Data(pouring.dropLast())) == nil)
    precondition(CoffeeFrame.decode(pouring + Data([0])) == nil)
    var wrongOpcode = pouring
    wrongOpcode[0] = 0x10
    precondition(CoffeeFrame.decode(wrongOpcode) == nil)
    var signed = pouring
    signed[2] |= 0x30
    signed[3] |= 0x40
    let negative = CoffeeFrame.decode(signed)!
    precondition(negative.weightField == -225 && negative.coffeeField == -15)
    var final = pouring
    final[2] = 7
    final[3] = 0x19
    let finished = CoffeeFrame.decode(final)!
    precondition(finished.stageName == "show_ratio" && finished.timerStatus == 2)
    print("SELF_TEST_OK synthetic_only tests=6 length_opcode_sign_stage_endian_fields")
}

if CommandLine.arguments.contains("--self-test") {
    runDecoderSelfTest()
} else {
    let seconds: TimeInterval = {
        guard let index = CommandLine.arguments.firstIndex(of: "--seconds"),
              CommandLine.arguments.indices.contains(index + 1),
              let value = TimeInterval(CommandLine.arguments[index + 1]), value > 0 else { return 45 }
        return value
    }()
    let capturePath: String? = {
        guard let index = CommandLine.arguments.firstIndex(of: "--output"),
              CommandLine.arguments.indices.contains(index + 1) else { return nil }
        return CommandLine.arguments[index + 1]
    }()
    let startPourRatio: Double? = {
        guard let index = CommandLine.arguments.firstIndex(of: "--start-pour-ratio"),
              CommandLine.arguments.indices.contains(index + 1) else { return nil }
        return Double(CommandLine.arguments[index + 1])
    }()
    let authMAC: String? = {
        guard let index = CommandLine.arguments.firstIndex(of: "--mac"),
              CommandLine.arguments.indices.contains(index + 1) else { return nil }
        let value = CommandLine.arguments[index + 1]
        let normalized = value.replacingOccurrences(of: ":", with: "")
        guard normalized.count == 12,
              normalized.allSatisfy({ $0.isHexDigit }) else {
            fatalError("--mac must be a 12-digit Bluetooth MAC address")
        }
        return value
    }()
    let probe = MAVOMorreProbe(
        capturePath: capturePath,
        fetchHistory: CommandLine.arguments.contains("--fetch-history"),
        startPourRatio: startPourRatio,
        authMAC: authMAC
    )
    let scanSeconds: TimeInterval = {
        guard let index = CommandLine.arguments.firstIndex(of: "--scan-seconds"),
              CommandLine.arguments.indices.contains(index + 1),
              let value = TimeInterval(CommandLine.arguments[index + 1]), value > 0 else { return 30 }
        return value
    }()
    let scanDeadline = Date().addingTimeInterval(scanSeconds)
    if CommandLine.arguments.contains("--interactive") {
        Thread.detachNewThread {
            while let line = readLine() {
                DispatchQueue.main.async { probe.handleConsole(line.trimmingCharacters(in: .whitespacesAndNewlines)) }
            }
        }
    }
    print("ARMED scan_budget_s=\(scanSeconds) capture_budget_after_connect_s=\(seconds)")
    while Date() < (probe.firstConnectedAt?.addingTimeInterval(seconds) ?? scanDeadline) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    }
    probe.stop()
    RunLoop.current.run(until: Date().addingTimeInterval(1))
}
