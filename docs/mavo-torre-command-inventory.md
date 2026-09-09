# Torre command inventory and human-operated MAVO capture boundary

Date: 2026-09-08. Scope: the locally inspected public Torre SDK header and
installed MAVO SDK binary, not a complete CK850 firmware command specification.

## Conclusion

BLE writes are not necessarily remote button operations. Subscribe/indicate,
MTU negotiation and heartbeat configure the communication session.
`codeStartMeasure` explicitly enables measurement reporting, but the header
does not guarantee that it leaves every physical measurement state unchanged.
The official example calls it on connection, before physical measurement.
It must not be relabeled as "start brewing" without device evidence.

The desired workflow is reasonable: human controls the scale; BLE initializes
reporting and observes data. It is supported at the generic SDK architecture
level, but has NOT passed on this CK850 firmware. The existing `2400` trials
already returned `240100` and firmware `measure start`; no FFF3 measurement
payload followed. Binding/authentication trials did not change this outcome.

## Relevant wire commands

Hex below is application payload, not a complete Bluetooth radio packet.
Only verified or directly extracted encodings are listed; missing encodings
must not be guessed.

| Operation | Channel / payload | Effect and evidence |
|---|---|---|
| Discover device information | Standard GATT 180A | Identity/firmware read, not mode control |
| Subscribe responses/data | GATT notify/indicate on FFF1/FFF2/FFF3 | Enable reception; distinct from application measurement gate |
| Keepalive | FFF1 `1000` | Verified `100100`; connection timeout refresh, not verified anti-sleep |
| Negotiate application MTU | FFF1 `0200` | Verified `0202f400` |
| Start measurement reporting | FFF1 `2400` | Verified `240100`; physical side-effect boundary not verified |
| Stop measurement | FFF1 `2800` | Extracted from official binary; not tested here, not assumed equal to brew stop |
| Sync clock | FFF1 `0406` + timestamp LE32 + zone/format bytes | Changes device clock; not strictly read-only |
| Read unit | FFF1 `05020200` | Verified reply; raw enum 0 must not be interpreted with a different protocol's units |
| Read brightness | FFF1 `03020200` | Verified reply with value 70 |
| Set brightness | FFF1 `030201` + value byte | Extracted; changes display setting |
| Read binding | FFF1 `1c020200` | Verified state 0 |
| Set bound / unbound | FFF1 `1c020101` / `1c020100` | Tested 0→1→0; restoration verified |
| Fetch diagnostic log | FFF2 `010101`, followed by transfer handshake | Validated log transfer; not original brew curve |
| Initial authentication | FFF2 C0 packet sequence | SDK-derived experiment, no C1 response; no successful authentication |
| Fetch history | `dataFetchHistoryData:` with user identity | Generic user/member history; no verified CK850 coffee-history mapping |

## What the SDK can observe (not equivalent to physical button codes)

The Torre delegate exposes:
- `monitorProcessData:advModel:`: measurement samples.
- `monitorLockData:advModel:`: locked/stable measurement.
- `monitorHistoryData:advModel:`: optional history callback.
- `monitorBatteryInfoChange:advModel:`: optional battery callback.
- `monitorScaleState:`: optional current device state; header explicitly says not to cache it.

The generic base model includes weight, sign, unit, overload, `isEnd` and
`isPowerOff`. These are declarations, not proof this MAVO sends them.
`PPScaleState` includes zero capture, weight, power and measurement status.
Its `measureModeType` means measurement vs calibration, NOT pour-over vs
espresso. Its weight state covers changing/stable/overload/leave-scale.
A locked weight or generic `isEnd` must not finalize a coffee brew:
pauses between pours also produce stable weight.

The inspected Torre base model does not declare coffee dose, water ratio,
brew duration or a brew-curve array. The SDK's separate coffee delegate
uses `PPCoffeeScaleDataModel`; importing that different protocol's model
does not prove CK850 compatibility.

## Human actions and required evidence

| Human action | BLE role | Current CK850 verification |
|---|---|---|
| Power on | Discover, connect, initialize reporting | Connection/control replies verified |
| Select weighing / pour-over / espresso | Observe resulting mode, never issue mode switch | Exact coffee-mode report unverified |
| Tare / zero | Observe new baseline/sign and distinguish reset | Debug-log evidence exists; formal event mapping unverified |
| Start/pause/resume timer or brew | Observe device timer/stage | Exact event/field mapping unverified |
| Add/remove load or pour water | Receive raw measurement changes | Log counter correlated with 40.7 g; normal sample stream absent |
| Finish brew | Freeze final dose/ratio/duration and accumulated curve | No complete verified result |
| Reset after brew | Preserve previous completed result, start a new session only on evidence | Reset-vs-end distinction unverified |
| Power off / sleep | Handle disconnect; explicit power event if supplied | Disconnect detected; log confirms prior power-off |

These rows describe actions, not invented BLE button opcodes. The inspected
Torre public interface does not provide a complete "MAVO physical button →
reported event" table.

## Complete public Torre method inventory

All 64 declarations in the inspected `PPBluetoothPeripheralTorre.h` are
included below (including constructor/discovery helpers, which are not wire
commands). This is complete for that header snapshot only. Many methods
target body scales, Wi-Fi devices or other variants and are irrelevant or
unsupported on MAVO. Nothing in this inventory is permission to execute
unneeded mutations.

| SDK selector | Classification |
|---|---|
| `initWithPeripheral:andDevice:` | Local SDK / GATT discovery |
| `discoverDeviceInfoService:` | Local SDK / GATT discovery |
| `discoverFFF0Service` | Local SDK / GATT discovery |
| `sendKeepAliveCode` | Transport/session |
| `codeEnableBabyModel:weight:withHandler:` | Device/session setting or operation; not passive observation |
| `codeExitBabyModel:` | Device/session setting or operation; not passive observation |
| `codeStartMeasure:` | Measurement gate; physical side effects unverified |
| `codeStopMeasure:` | Measurement gate; physical side effects unverified |
| `codeUpdateMTU:` | Transport/session |
| `codeSyncTime:` | Device/session setting or operation; not passive observation |
| `codeSyncTimeWithTimeFormat:handler:` | Device/session setting or operation; not passive observation |
| `codeFetchUnit:` | Query/status; device support unverified unless listed above |
| `codeChangeUnit:withHandler:` | Device/session setting or operation; not passive observation |
| `codeOtaUpdateWithHandler:` | Firmware update |
| `codeClearDeviceData:withHandler:` | Destructive data mutation |
| `codeFetchHeartRateSwitch:` | Query/status; device support unverified unless listed above |
| `codeOpenHeartRateSwitch:` | Device/session setting or operation; not passive observation |
| `codeCloseHeartRateSwitch:` | Device/session setting or operation; not passive observation |
| `codeFetchImpedanceSwitch:` | Query/status; device support unverified unless listed above |
| `codeOpenImpedanceSwitch:` | Device/session setting or operation; not passive observation |
| `codeCloseImpedanceSwitch:` | Device/session setting or operation; not passive observation |
| `codeFetchWifiConfig:` | Query/status; device support unverified unless listed above |
| `codeSetBindingState:` | Device/session setting or operation; not passive observation |
| `codeSetUnbindingState:` | Device/session setting or operation; not passive observation |
| `codeFetchBindingState:` | Query/status; device support unverified unless listed above |
| `codeFetchWifiMac:` | Query/status; device support unverified unless listed above |
| `codeFetchScreenLuminance:` | Query/status; device support unverified unless listed above |
| `codeSetScreenLuminance:handler:` | Device/session setting or operation; not passive observation |
| `dataSyncUserList:withHandler:` | Device/session setting or operation; not passive observation |
| `dataSyncUserInfo:withHandler:` | Device/session setting or operation; not passive observation |
| `dataSelectUser:withHandler:` | Device/session setting or operation; not passive observation |
| `dataDeleteUser:withHandler:` | Destructive data mutation |
| `dataFetchUserID:` | Query/status; device support unverified unless listed above |
| `dataFindSurroundDevice:` | Device/session setting or operation; not passive observation |
| `dataConfigNetWork:domain:withHandler:` | Device/session setting or operation; not passive observation |
| `dataExitWifiConfig:` | Device/session setting or operation; not passive observation |
| `dataFetchConfigNetworkSSID:` | Query/status; device support unverified unless listed above |
| `dataHistoricalDataStatusReport:` | Query/status; device support unverified unless listed above |
| `dataFetchHistoryData:withHandler:` | Query/status; device support unverified unless listed above |
| `dataSyncLog:` | Diagnostic transfer; not brew history |
| `dataSyncLogWithLogFolder:handler:` | Diagnostic transfer; not brew history |
| `dataDFUStart:` | Firmware update |
| `dataDFUCheck:` | Firmware update |
| `dataDFUSend:maxPacketSize:transferContinueStatus:deviceVersion:handler:` | Firmware update |
| `startLocalUpdateWithHandle:` | Firmware update |
| `openImpedanceTestMode:` | Device/session setting or operation; not passive observation |
| `closeImpedanceTestMode:` | Device/session setting or operation; not passive observation |
| `fetchImpedanceTestMode:` | Query/status; device support unverified unless listed above |
| `setLanguage:completion:` | Device/session setting or operation; not passive observation |
| `getLanguageWithCompletion:` | Query/status; device support unverified unless listed above |
| `getSupportedLanguageListWithCompletion:` | Query/status; device support unverified unless listed above |
| `fetchDeviceBatteryInfoWithCompletion:` | Query/status; device support unverified unless listed above |
| `showWifiIcon:` | Device/session setting or operation; not passive observation |
| `hideWifiIcon:` | Device/session setting or operation; not passive observation |
| `fetchWifiIconStatus:` | Query/status; device support unverified unless listed above |
| `deleteFingerprint:withHandler:` | Destructive data mutation |
| `registerFingerprint:withHandler:` | Device/session setting or operation; not passive observation |
| `fetchFingerprintList:` | Query/status; device support unverified unless listed above |
| `setDisplayMetrics:hanlder:` | Device/session setting or operation; not passive observation |
| `getDisplayMetricsWithHanlder:` | Query/status; device support unverified unless listed above |
| `setPrivacyMode:handler:` | Device/session setting or operation; not passive observation |
| `getPrivacyModeWithHandler:` | Query/status; device support unverified unless listed above |
| `setGravityAcceleration:hanlder:` | Device/session setting or operation; not passive observation |
| `getGravityAccelerationWithHanlder:` | Query/status; device support unverified unless listed above |

Authentication methods observed in the installed binary but absent from this
public header: `startAuth:` and `sendConfirmAuth:`. Only the initial challenge
was tested. This is another reason not to call the public header a complete
firmware protocol specification.

## Acceptance test for observational use

1. Record screen mode, displayed weight, running timer and tare before connect.
2. Subscribe, negotiate MTU and send one `2400`; verify both its reply and that
   the screen, tare, mode and timer were not changed by that command.
3. Keep a single client and automated heartbeat. Let the human perform tare,
   start, two load changes, pause/resume if supported, finish, then reset.
4. Match timestamped raw BLE payloads against each physical action. Validate
   units, signs and actual data freshness. Retain negative raw values rather
   than silently clamping the evidence.
5. Pass only if real samples and appropriate final state are obtained.
   Generic stable weight, a command ACK, or log counters alone do not pass.
6. If only live weight exists, an app-built curve may be possible, but is not
   scale-stored history. Dose, ratio and timer need separate validation or
   explicit manual/app-derived provenance.

This is an acceptance plan, not a new hardware test executed in this turn.

## Sources

- [Official Torre example](https://github.com/LefuHengqi/pp_bluetooth_kit_flutter/blob/master/example/lib/Device/device_torre.dart), live fetched 2026-09-08.
- Local public SDK: `/private/tmp/pp_bluetooth_kit_flutter/ios/Frameworks/PPBluetoothKit.xcframework/ios-arm64/PPBluetoothKit.framework/Headers/`:
  `PPBluetoothPeripheralTorre.h`, `PPBluetoothInterface.h`,
  `PPBluetoothScaleBaseModel.h`, `PPScaleState.h`, `PPBluetoothDefine.h`.
- Installed binary: `/Applications/MAVO COFFEE.app/Wrapper/Mavo.app/Frameworks/PPBluetoothKit.framework/PPBluetoothKit`.
- [Live validation and raw trace references](mavo-mac-validation-2026-09-08.md).
