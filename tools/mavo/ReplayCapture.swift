import Foundation

// Independently validate the TSPP diagnostic-log transfer. This is not a brew decoder.
struct Transfer: Codable {
    var expectedBytes: Int
    var bytes = 0
    var packets = 0
    var sequenceValid = true
    var complete = false
    var shaNote = "Raw capture remains the source of truth"
    var weightEvidence: [String] = []
}

struct Report: Codable {
    let capture: String
    let transportPacketCount: Int
    let fff3PacketCount: Int
    let heartbeatReplies: Int
    let measureStartSuccesses: Int
    let transfers: [Transfer]
    let conclusion: String
}

func decodeHex(_ value: String) -> [UInt8]? {
    guard value.count.isMultiple(of: 2) else { return nil }
    let chars = Array(value)
    var result: [UInt8] = []
    for i in stride(from: 0, to: chars.count, by: 2) {
        guard let byte = UInt8(String(chars[i...i+1]), radix: 16) else { return nil }
        result.append(byte)
    }
    return result
}

func replay(_ path: String) throws -> Report {
    let body = try String(contentsOfFile: path, encoding: .utf8)
    let pattern = try NSRegularExpression(pattern: "RAW uuid=(FFF[123]) bytes=([0-9]+) hex=([0-9a-f]+)")
    var packets = 0, fff3 = 0, heartbeats = 0, starts = 0
    var transfers: [Transfer] = []
    var active: Transfer?
    var textBytes = Data()
    var nextSequence = 0
    for line in body.split(separator: "\n") {
        let string = String(line)
        let full = NSRange(string.startIndex..., in: string)
        guard let match = pattern.firstMatch(in: string, range: full) else { continue }
        func field(_ i: Int) -> String { String(string[Range(match.range(at: i), in: string)!]) }
        guard let data = decodeHex(field(3)), data.count == Int(field(2)) else {
            throw NSError(domain: "MavoCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid raw packet"])
        }
        packets += 1
        let uuid = field(1)
        if uuid == "FFF3" { fff3 += 1 }
        if uuid == "FFF1", data == [0x10, 1, 0] { heartbeats += 1 }
        if uuid == "FFF1", data == [0x24, 1, 0] { starts += 1 }
        guard uuid == "FFF2" else { continue }
        if data.count == 11, Array(data.prefix(3)) == [1, 9, 1] {
            if let active { transfers.append(active) }
            let count = (0..<4).reduce(0) { $0 | (Int(data[3 + $1]) << ($1 * 8)) }
            active = Transfer(expectedBytes: count)
            textBytes = Data()
            nextSequence = 0
        } else if data == [1, 1, 3], var transfer = active {
            transfer.complete = transfer.sequenceValid && transfer.bytes == transfer.expectedBytes
            let log = String(decoding: textBytes, as: UTF8.self)
            transfer.weightEvidence = log.components(separatedBy: "\n").filter {
                $0.contains("[SW] lock=") || $0.contains("weight num") || $0.contains("[SYS] power off")
            }
            transfers.append(transfer)
            active = nil
        } else if data.count > 2, active != nil {
            let sequence = Int(data[0]) << 8 | Int(data[1])
            active!.sequenceValid = active!.sequenceValid && sequence == nextSequence
            active!.bytes += data.count - 2
            active!.packets += 1
            nextSequence = (sequence + 1) & 0xffff
            textBytes.append(contentsOf: data.dropFirst(2))
        }
    }
    if let active { transfers.append(active) }
    return Report(capture: path, transportPacketCount: packets, fff3PacketCount: fff3,
                  heartbeatReplies: heartbeats, measureStartSuccesses: starts, transfers: transfers,
                  conclusion: "Diagnostic log transfer only. No completed brew is validated by this report.")
}

let paths = Array(CommandLine.arguments.dropFirst())
guard !paths.isEmpty else { fatalError("Usage: ReplayCapture <capture.log> ...") }
let reports = try paths.map(replay)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
print(String(decoding: try encoder.encode(reports), as: UTF8.self))
if reports.contains(where: { $0.transfers.contains(where: { !$0.complete }) }) { exit(2) }
