# MAVO Mac validation: transport works; complete brew capture remains unproven

Date: 2026-09-08. Device: MAVO LUMICURVE / CK850, firmware previously read as 048.21.

## Current result

The Mac can connect, enable all three private notification channels, exchange
control commands, and fetch complete device diagnostic logs. A user-observed
40.7 g object corresponds to a `407` counter in the returned device log.
**No standard FFF3 weight/coffee notification, complete brew result, dose/ratio
payload, or full original curve has been captured.** Do not ship a functioning
brew-import claim based on these tests.

Nine diagnostic-log transfers across three archived traces passed independent
packet-sequence and byte-count validation. These are diagnostic-log transfers,
not nine successful brews. The archive contains 374 received packets and zero
FFF3 packets at the recorded checkpoint. The subsequent binding/authentication
traces add six validated diagnostic-log transfers (four plus two), still zero
FFF3 packets. See `work_notes/mavo-2026-09-08/binding-auth-verification.json`.

## Protocol selection correction

The installed official application's `PPBluetoothKit.framework/Device.json`
configures CK850 with `deviceProtocolType: 3`, `deviceType: 4`, and
`deviceFuncType: 257`. The SDK enum and the public Flutter enum map protocol 3
to **Torre**, not Morre. Morre is 11; device type 4 is kitchen scale, whereas
coffee scale is 6. The installed MAVO executable imports
`PPBluetoothPeripheralTorre`, not `PPBluetoothPeripheralMorre`.

Consequently, the previous Morre 19-byte `0x14` layout is a candidate from a
different protocol implementation, **not a verified CK850 interface**. Shared
FFF0 UUIDs, MTU, time synchronization, heartbeats, and diagnostic-log commands
do not establish business-protocol compatibility. The failed Morre `57029600`
mode command is not evidence of a damaged radio.

Source locations used:

- `/Applications/MAVO COFFEE.app/Wrapper/Mavo.app/Frameworks/PPBluetoothKit.framework/Device.json`
- `/Applications/MAVO COFFEE.app/Wrapper/Mavo.app/Mavo` (undefined class imports)
- `/private/tmp/pp_bluetooth_kit_flutter/lib/enums/pp_scale_enums.dart`
- `/private/tmp/pp_bluetooth_kit_flutter/ios/Frameworks/PPBluetoothKit.xcframework/ios-arm64/PPBluetoothKit.framework/Headers/PPBluetoothDefine.h`
- The same Headers directory's `PPBluetoothPeripheralTorre.h`.

The public SDK repository is <https://github.com/LefuHengqi/pp_bluetooth_kit_flutter>.
The local installed app is the evidence for what this MAVO app actually uses;
generic SDK capability does not prove firmware support.

## Commands observed live

| Purpose | Characteristic / request | Observed response | Meaning established |
|---|---|---|---|
| Heartbeat | FFF1 / `1000` | `100100` | Firmware handles connection-timeout refresh |
| Application MTU | FFF1 / `0200` | `0202f400` | 244-byte negotiated application MTU |
| Clock | FFF1 / `0406` + UTC seconds LE + `0801` | `040100` | Firmware log confirms UTC+8 and 24-hour format |
| Enable measurement reporting | FFF1 / `2400` | `240100` | Firmware logs `measure start`; no weight notification followed |
| Read unit | FFF1 / `05020200` | `05020200` | Raw internal unit value 0; do not apply Morre's gram enum blindly |
| Read binding | FFF1 / `1c020200` | `1c020200` | Current binding status 0 |
| Read brightness | FFF1 / `03020200` | `03020246` | Brightness 70 |
| Start diagnostic-log transfer | FFF2 / `010101` | `010901` + size LE32 + metadata | Complete diagnostic text can be retrieved |

The old probe incorrectly used `88 00` for the clock's last two bytes. New
firmware logs explicitly showed `zone=136,format=12`. The corrected `08 01`
was verified in the device log as `zone=8,format=24` and independently matches
the official Mac app's own command log. An ACK alone did not detect this bug.

## Reproducible diagnostic-log transfer

1. Subscribe FFF1, FFF2, FFF3; wait for subscription callbacks.
2. Send MTU and clock initialization; require their replies.
3. Send `010101` on FFF2.
4. Receive an 11-byte header beginning `01 09 01`; bytes 3–6 are the payload
   byte count, little endian. Preserve the remaining metadata.
5. Echo that header with byte 2 changed from `01` to `02`.
6. Each payload packet begins with a two-byte big-endian sequence number;
   append the remaining bytes. Validate contiguous sequence and total length.
7. Receive `010103`; acknowledge with `010103` and preserve the text.

The 50,505-byte transfer used 209 payload packets and took approximately
7.4 seconds from header receipt to completion. Later incremental transfers
were shorter. Subsequent syncs returned newly accumulated diagnostic logs;
preserve every transfer, not just the latest text file. A complete original
raw trace can reconstruct earlier transfers even if a derived text file was
overwritten by an older probe.

## Weight and brew evidence limits

The user independently reported 40.7 g in the hand-pour page, then repeated
the empty-scale/add-object experiment and switched to ordinary weighing.
Returned logs include:

```text
[15:27:20]D [SW] lock=814-407-0,814-407-0,ad:529649[526258],cw:0
[15:27:45]D [SW] lock=814-407-0,814-407-0,ad:529650[526259],cw:0
```

The `407 / 10 = 40.7` correspondence is confirmed for this control object.
Other tare states produced `814-407-0,0-0-0`, so the two tuples must not be
treated interchangeably. A complete sign/tare/dose/total-water mapping remains
unverified. Sparse diagnostic changes are not the original fixed-rate curve.

The earlier 67 `weight num N time N` entries count diagnostic events indicating
sample-array lengths. They do not prove 67 accessible persistent BLE records.
The latest log also contains a `weight num 280 time 280` event, but no 280-point
payload. The previous generic history request logged `request history data`
and `send member done`; it did not return coffee history. Do not invent missing
curve points, interpret counts as duration, or import debug events as cups.

## Sleep and test efficiency

There are two independent lifecycles: BLE connection timeout and whole-device
idle shutdown. In trace 07 a heartbeat reply arrived at t=52.046 s; the device
disconnected at t=56.789 s. The next fetched firmware log confirms `power off`
and local termination `0x16`. Heartbeats were working shortly before shutdown.
Another disconnect occurred at t=398.732 s after a reply at t=389.668 s.

The current runner:

- Is compiled before the user turns on the scale. Capture time starts after
  connection, separately from the scan budget.
- Sends an immediate heartbeat and another every 10 seconds independently of
  agent reasoning; reports missing heartbeat replies after five seconds.
- Logs subscription state, write ACKs, raw payloads, disconnects, and monotonic
  timestamps incrementally, rather than writing only at process exit.
- Reconnects automatically with at most three connection attempts. Cannot
  wake a powered-off device or distinguish sleep from radio loss by itself.
- Supports interactive `log` and `measure` commands without recompilation.
- Uses `caffeinate -i` to prevent the Mac from sleeping. This does not keep the
  physical MAVO awake. No verified disable-auto-off command has been found.

## Reproduce on this Mac

Shell CLI; run from the repository root:

```sh
xcrun swiftc -module-cache-path /private/tmp/mavo-clang-cache tools/mavo/MavoDiagnostic.swift -o /private/tmp/mavo-diagnostic
/private/tmp/mavo-diagnostic --self-test
caffeinate -i /private/tmp/mavo-diagnostic --scan-seconds 180 --seconds 600 --diagnostic-reads --start-measure --fetch-log --interactive --output /private/tmp/mavo-live.log
```

Only one client should own the connection. The `--self-test` validates a
synthetic Morre candidate parser; it is explicitly not CK850 hardware proof.
`--start-measure` uses the observed Torre command; success still requires real
readings and screen correlation, whether obtained by a query response or a
notification. Notifications are not a prerequisite. The user explicitly
authorized the binding/authentication experiment after the initial automated
approval rejection. The resulting experiments are recorded below.

### Authorized binding and authentication experiments

Binding trace: `work_notes/mavo-2026-09-08/mavo-20260908-torre-08-binding.log`.
The original state was 0. The probe wrote `1c020101`, received success
`1c020100`, and read back state 1 (`1c020201`). It repeated `2400`, received
`240100`, then restored state 0 and verified `1c020200` at t=18.355 s.
Later reconnects also read back state 0. No FFF3 measurement followed.
This does not prove every authentication path irrelevant, but setting the
binding bit alone did not enable measurement data.

Authentication trace: `work_notes/mavo-2026-09-08/mavo-20260908-torre-09-auth.log`.
The official SDK's `PPBluetoothPeripheralTorre.startAuth` invokes
`PPAuthCommonCMD.sendAuthDataWithMac:uuid:CMD:` with opcode C0. The reproduced
initial challenge uses a random lowercase UUID prefix of 15 characters,
AES-128-CBC with PKCS7 padding, raw MD5 of uppercase colon-free device MAC as
key, and ASCII `2222222222222222` as IV. The ciphertext is Base64-encoded.
Packets contain opcode, total packet count, zero-based packet index, total
payload length, up to 15 payload bytes, and XOR checksum. A fixed vector was
independently checked against OpenSSL before transmission.

One two-packet challenge was sent to FFF2 at t=17.429/17.633 s. Both received
GATT write acknowledgements, but no application-level C1 authentication reply
was observed at the 5-second checkpoint. A subsequent `2400` still returned
`240100`. The immediate diagnostic-log transfer completed with byte/sequence
validation and recorded `measure start`, but no authentication result or brew
data. No confirmation command was sent without a valid challenge response.
**GATT write success is not authentication success.** Applicability of this
generic Torre authentication extension to CK850 remains unverified.

The authentication capture ran for 180 seconds after connection, received
18 heartbeat replies, and ended normally without any C1 or FFF3 response.
These tests neither flashed firmware nor erased stored brew records. The
binding-state restoration was verified; no complete brew read was achieved.

Independent offline transport verification:

```sh
xcrun swiftc -module-cache-path /private/tmp/mavo-clang-cache tools/mavo/ReplayCapture.swift -o /private/tmp/mavo-replay
/private/tmp/mavo-replay work_notes/mavo-2026-09-08/mavo-20260908-diagnostic-02.log work_notes/mavo-2026-09-08/mavo-20260908-torre-04.log work_notes/mavo-2026-09-08/mavo-20260908-torre-07.log
```

Actual captures passed. A contiguous synthetic transfer passed; an out-of-order
packet and an incorrect declared length were both rejected with exit code 2.
See `work_notes/mavo-2026-09-08/verification.json` for detailed readback.

## Remaining gate

Before iPhone integration, capture real, screen-correlated weight changes via
either active queries or device notifications, plus
a complete brew start/end and the available dose/ratio/time fields. Confirm
whether a genuine historical curve query exists. If the installed firmware
does not expose these through Torre, obtain the CK850-specific SDK/protocol
or compatible firmware from the manufacturer. Generic Morre parsing and
diagnostic-log-derived estimates cannot substitute for that verification.

Current iPhone code only subscribes and counts raw frames; its callback
explicitly defers business decoding. It also lacks the verified clock/MTU/
heartbeat flow. No iPhone release was performed during this investigation.
