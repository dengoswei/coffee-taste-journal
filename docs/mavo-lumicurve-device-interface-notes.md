# MAVO 光曲称设备接口与探测记录

> 2026-09-08 correction: CK850 is configured as **Torre (3)** in the official
> app, not Morre (11). Mac diagnostic-log transfer is now verified, including
> a 40.7 g control-object correlation, but complete brew data is still unproven.
> See [Mac validation and raw-capture evidence](mavo-mac-validation-2026-09-08.md).

> 调研快照：2026-09-07
> 目标设备：MAVO LUMICURVE / CK850
> 目标：从蓝牙读取冲煮数据（粉水比、重量、时间、流量、重量曲线），并接入 Coffee Taste Journal。本文不讨论通过蓝牙控制秤的模式、去皮或计时。

## 结论

MAVO 光曲称运行的是厂商自定义嵌入式固件，不是 Linux、Android 等通用操作系统。设备具有 BLE、称重传感器及 ADC、彩色显示、内部与外部 Flash，并在固件内维护冲煮状态机和重量/时间采样数组。

设备屏幕已经能够显示水粉比、重量、时间、流量和重量曲线，因此这些数据或其计算输入在设备内部确实存在。当前实测只能确认 BLE 私有服务和传输通道，尚未解码“读取实时冲煮数据”或“读取历史冲煮记录”的帧格式。官方 App 的“日志同步”文件是固件诊断日志，不是 BLE 抓包，也不包含完整曲线采样点。

面向 Coffee Taste Journal，优先目标应是逆向只读的历史记录查询；如果固件没有提供历史数据查询，则订阅实时重量数据，由 App 本地计算时间、流量和曲线。即使是只读协议，也可能需要向控制点写入一条“请求返回数据”的查询帧；这不等于控制秤。

## 证据等级

- **已确认**：本机硬件探测、GATT 读取、设备日志原文或设备屏幕直接显示。
- **推断**：由 UUID 属性、日志命名或数据关系推导，尚未通过原始 BLE 包验证。
- **未知**：现有材料不足，不能作为实现接口使用。

## 原始材料

### 设备日志

- 文件：本地 MAVO App 同步出的设备日志（未提交到仓库）
- 大小：501,367 bytes，11,040 行
- SHA-256：`f77251354b2677c76e388b61b40df3f1183dea54300fe3006f1e57f74d711c61`
- 产生方式：MAVO COFFEE App 的“日志同步”功能
- 性质：设备内部诊断日志；不是 CoreBluetooth/HCI 数据包记录

### 设备屏幕照片

- 文件：本地设备屏幕照片（未提交到仓库）
- 屏幕直接显示：`水粉比(x)`、`流量(g/s)`、`重量(g)`、`时间`和`重量曲线`
- 照片示例读数约为：水粉比 `0.6x`、流量 `13.5 g/s`、重量 `40.7 g`、时间显示 `4:40`
- `4:40` 的时间格式含义尚未独立确认，不能先验解释为 `4 分 40 秒`或`4.40 秒`

## 设备身份与固件

| 项目 | 实测值 | 证据等级 | 说明 |
| --- | --- | --- | --- |
| BLE 名称 | `MAVO LUMICURVE` | 已确认 | 广播和 CoreBluetooth 扫描 |
| 型号 | `CK850` | 已确认 | GATT Device Information |
| 制造商字符串 | `Lefu` | 已确认 | GATT `2A29`；它不一定等于品牌方名称 |
| BLE MAC | 已确认，公开文档中隐去 | 已确认 | 设备日志；属于单台设备标识 |
| macOS CoreBluetooth ID | 已确认，公开文档中隐去 | 已确认 | 仅对当前 Mac 的 CoreBluetooth 缓存稳定，不是 BLE MAC |
| 硬件版本 | `V1.9` | 已确认 | GATT `2A27` |
| 固件版本 | `048.21` | 已确认 | GATT `2A26` 与日志 `Project MAVO LUMICURVE v048.21` |
| 构建时间 | `May 11 2026 22:36:55` | 已确认 | 设备日志 |
| 外部资源版本 | `v21` | 已确认 | 设备日志 `ext flash res version v21` |
| 固件运行模式 | `usr mode` | 已确认 | 设备日志；不是“手冲模式”的语义字段 |

用户通过官方 App 执行升级后，GATT 仍报告 `048.21`。这只能说明升级后的当前版本是 `048.21`；不能据此判断升级是否重复、升级前后内容是否相同，或版本特征值是否完整反映资源包版本。

## 硬件组成

### 日志直接确认

| 组件 | 证据 |
| --- | --- |
| 内部 Flash | ID `0x00eb6014` |
| 外部 Flash | ID `0x00852018` |
| BLE 控制器/协议栈 | 广播、连接、MTU 244、GATT 与 TSPP 日志 |
| 实时时钟 RTC | App 连接时设置 UTC、时区和 24 小时格式 |
| 称重采样链路 | `[SW]` 日志包含锁定值、原始 ADC `ad:` 和 `cw:` 字段 |
| 显示与 UI 状态机 | `[UI] page[...]` 转换与设备彩色屏幕 |

Flash ID 尚未映射到经过验证的具体芯片型号，因此本文不猜测容量或厂商。

### 由产品行为推断但型号未知

- 应变式称重传感器（load cell）及称重 ADC/模拟前端
- MCU 或 BLE SoC
- 彩色显示面板和触控/按键输入
- 锂电池、电源管理和 USB-C 充电电路

本次 USB-C 探测中没有枚举出串口、HID 或其他 USB 数据设备，表现为充电接口。此结论仅适用于当前连接方式和固件状态；没有拆机证据证明电路上绝对不存在 USB 数据线。

## BLE 广播

| 项目 | 实测结果 |
| --- | --- |
| Local Name | `MAVO LUMICURVE` |
| Connectable | 是 |
| RSSI | 约 `-64` 至 `-78 dBm` |
| Manufacturer Data | 含设备标识，具体值已隐去 |

广播内容在改变重量和切换到手冲页面时保持不变。因此当前证据表明广播包不直接携带实时重量、模式、粉水比或曲线数据，必须建立 GATT 连接。

## GATT 接口图

### 标准服务

| Service | Characteristic | 属性 | 实测值 |
| --- | --- | --- | --- |
| `180A` Device Information | `2A29` Manufacturer Name | Read | `Lefu` |
| `180A` | `2A24` Model Number | Read | `CK850` |
| `180A` | `2A25` Serial Number | Read | 与 BLE MAC 对应；具体值已隐去 |
| `180A` | `2A27` Hardware Revision | Read | `V1.9` |
| `180A` | `2A26` Firmware Revision | Read | `048.21` |
| `180F` Battery Service | `2A19` Battery Level | Read/Notify（以实测属性为准） | 一次读数为 `0x62`，即 98% |

### 私有服务

| Service | Characteristic | 属性 | 无握手直接读取 |
| --- | --- | --- | --- |
| `FFF0` | `FFF1` | Read / Write / Notify | ASCII `V1.1` |
| `FFF0` | `FFF2` | Read / Write / Write Without Response / Notify | ASCII `V1.0` |
| `FFF0` | `FFF3` | Indicate | 无静态业务值 |

订阅 `FFF1`、`FFF2`、`FFF3` 均成功，但随后改变秤上重量、去皮或进入手冲页面，没有收到业务通知。这说明设备不是连接后自动推流，而是需要 App 握手、查询命令，或者只有特定状态才启用数据通道。

## 私有传输层：TSPP

设备日志在官方 App 连接时出现：

```text
[BLE] mtu len = 244
[BLE] tspp cp cfg:1
[BLE] tspp dp cfg:1
[BLE] tspp ind cfg:2
[CP] reqeust mtu size 244
[CP] set utc sec=0x6a9e43eb,zone=0x8
[RTC] set utc ts=1788756971,zone=8,format=24
```

可确认：

- App 会启用 TSPP 的 `cp`、`dp` 通知和 `ind` 指示通道。
- App 会执行应用层 MTU 协商，请求大小为 244。
- App 会通过控制点设置 UTC 时间、时区 `+8` 和时间格式。
- 日志只记录固件已经解析出的语义，不记录 App 写入的原始字节，因此不能据此构造可靠请求帧。

较可信的映射推断是：`FFF1`/`FFF2` 分别承担 control point 与 data point，`FFF3` 承担 indication；但 `FFF1` 和 `FFF2` 的精确角色仍需抓包确认。

## 冲煮状态与曲线存储证据

一次完整流程的典型日志如下：

```text
[MP] change step 0 8
[UI] page[1 to 29]
[MP] change step 8 9
...
[MP] change step 9 10
[MP] weight num 152 time 152
[UI] page[29 to 34]
```

本份日志共有 67 条 `weight num N time N` 完成记录。`N` 的观测范围为 89 到 599；大多数记录约为 100–176。`weight num` 与 `time` 的数量始终成对相等，强烈说明完成的冲煮记录保存了等长的重量采样和时间采样数组。

这证明设备内部具有生成重量曲线所需的采样数据，但同步出来的诊断日志只保留数组长度，没有打印每个采样点，无法仅凭该文本恢复曲线。

`[SW]` 的典型称重日志为：

```text
[SW] lock=3652-1826-0,10069-5035-0,ad:573684[558476],cw:17
```

- `ad:` 明显是称重 ADC 原始值与参考值。
- `lock=` 中各数字与秤的过滤、稳定或分段重量状态有关。
- `cw:` 可能与当前重量变化或流量计算有关。

这些字段的单位和换算尚未通过对照实验标定，不能直接作为克数接口。

## 目标字段可读性

| 目标字段 | 设备内部存在 | 日志可提取 | BLE 已解码 | 当前结论 |
| --- | --- | --- | --- | --- |
| 当前重量 | 是 | 仅有未标定内部值 | 否 | 优先寻找实时 DP 通知 |
| 最终重量 | 是 | 无明确克数记录 | 否 | 屏幕显示，协议待解码 |
| 冲煮时间 | 是 | 有状态时间和数组长度 | 否 | 精确业务时间格式待解码 |
| 重量曲线 | 是 | 只有采样点数量 | 否 | 设备保存数组，历史查询能力未知 |
| 实时流量 | 是 | `cw:` 可能相关但未证实 | 否 | 可由重量曲线的导数在 App 侧重算 |
| 粉水比 | 是或可由固件计算 | 没有命名字段 | 否 | 屏幕显示；也可由粉重和水重派生 |
| 粉重 | 计算粉水比所需 | 没有命名字段 | 否 | 可能由冲煮前称重阶段记录，待验证 |
| 冲煮模式 | 有内部状态机 | 只有数字 step/page | 否 | 数字到“手冲”等语义的映射未知 |

日志中没有找到明确命名的 `ratio`、`dose`、`powder`、`water`、`flow` 或业务模式字段。`usr mode` 是固件运行模式，不能解释为手冲模式。

## 面向 Coffee Taste Journal 的统一接口

下面是 App 内部应采用的归一化数据模型，不是已经解码的 MAVO 原始协议：

```swift
struct MavoBrewSession: Codable, Sendable {
    var deviceIdentifier: String
    var deviceSerial: String?
    var firmwareVersion: String?

    var startedAt: Date?
    var elapsedMilliseconds: Int
    var mode: String?

    var doseGrams: Double?
    var finalWeightGrams: Double
    var waterToCoffeeRatio: Double?
    var samples: [MavoWeightSample]

    var provenance: MavoFieldProvenance
}

struct MavoWeightSample: Codable, Sendable {
    var elapsedMilliseconds: Int
    var weightGrams: Double
    var flowGramsPerSecond: Double?
}

struct MavoFieldProvenance: Codable, Sendable {
    var weight: Source       // device / derived / userEntered
    var elapsedTime: Source
    var dose: Source
    var ratio: Source
    var flow: Source
}
```

计算规则建议：

- 优先保留设备原始重量和时间采样，不要只存屏幕最终值。
- 当设备不直接返回流量时，从重量曲线进行平滑后求导，计算 `g/s`。
- 当设备不直接返回粉水比时，使用 `finalWaterGrams / doseGrams` 派生，并记录字段来源为 `derived`。
- 如果 BLE 只能返回总重量而不能区分粉重和注水量，粉重应由用户选择豆子/配方时输入或在冲煮开始前单独捕获，不能把总重量直接当水重。

## 建议的读取架构

### 路径 A：读取设备历史记录（首选）

1. 连接 `MAVO LUMICURVE`。
2. 读取标准设备信息并订阅 `FFF1`、`FFF2`、`FFF3`。
3. 完成官方 App 使用的 TSPP 握手。
4. 发送“列出冲煮记录”或“读取曲线”的查询帧。
5. 按 MTU 244 分片重组记录，校验样本数量与 `weight num/time`。
6. 转换为 `MavoBrewSession`，再导入 Coffee Taste Journal。

此路径是否真实存在仍是未知项。设备保存曲线不代表固件一定通过 BLE 暴露曲线读取 API。

### 路径 B：实时采样并由 App 保存（可靠回退）

1. App 在冲煮前连接并完成握手。
2. 订阅实时重量数据。
3. 本地记录单调时钟、重量和状态变化。
4. 本地计算流量、粉水比并绘制曲线。
5. 冲煮结束后直接写入 Coffee Taste Journal。

此路径不依赖秤的历史同步能力，但要求冲煮期间 App 保持连接。

## 下一步逆向实验

最有效的下一步是抓取官方 App 执行“日志同步”时的原始 BLE/HCI 流量：

1. iPhone 通过 USB 连接 Mac。
2. 使用 Apple PacketLogger 或等价的 iOS Bluetooth HCI 抓包工具。
3. 清晰分段记录四个动作：连接、空闲、点击“日志同步”、断开。
4. 过滤 handle/UUID `FFF1`、`FFF2`、`FFF3` 的 Write、Notify、Indicate。
5. 对比两次同步，识别固定帧头、命令码、长度、序号、payload 和校验字段。
6. 只回放已确认的查询命令，不回放升级、去皮、模式切换或其他控制命令。

抓包验收标准：至少获得一组“App 请求 → 秤响应”的原始十六进制帧，并能让响应中的记录数、采样数或时间与设备日志/屏幕相互对应。

## 可复现实测命令

macOS 可用 CoreBluetooth Swift 脚本扫描；以下是最小入口，完整探测逻辑应完成名称过滤、服务发现、特征读取和订阅：

```bash
swift /private/tmp/mavo_ble_scan.swift
swift /private/tmp/mavo_ble_gatt.swift
swift /private/tmp/mavo_adv_watch.swift
```

这些脚本当前位于临时目录，不属于仓库，也不应被视为稳定接口实现。运行 GATT 探测前应完全退出 iPhone 上的 MAVO COFFEE App；BLE 外设通常只能被一个 central 稳定占用。

设备日志快速核验：

```bash
rg -n 'Project MAVO|Build May|inside flash id|ext flash id|Mac:|mtu len|tspp|\[CP\]|\[RTC\]' \
  '<device-log.txt>'

rg -n -i 'weight num|change step|lock=.*ad:' \
  '<device-log.txt>'
```

## 外部资料快照

- MAVO 官方网站：[mavocoffee.com](https://mavocoffee.com/)
- Apple App Store：[MAVO COFFEE](https://apps.apple.com/cn/app/mavo-coffee/id6751526355)
- App 用途以 OTA 升级和日志同步为主；尚未发现官方公开的 BLE SDK、协议文档或面向第三方的冲煮数据 API。

第三方 Varia AKU 项目也使用 `FFF0/FFF1/FFF2`，只能作为协议结构线索，不能把它的命令直接当作 MAVO 协议。此前没有向 MAVO 成功发送任何 Varia 控制命令，后续也不应沿用该方向。

## 未解决问题

1. TSPP 帧头、长度、命令码、序号、校验和分片规则。
2. `FFF1` 与 `FFF2` 中哪个是精确的 CP/DP 通道。
3. 是否存在历史记录列表和完整曲线读取命令。
4. 实时重量通知的单位、符号、采样率和稳定标志。
5. 粉重、水重、粉水比和冲煮模式是否为独立字段，还是由状态机实时派生。
6. 设备屏幕时间格式及曲线时间数组的单位。
7. 67 条完成日志是否全部对应唯一的用户冲煮记录；诊断日志可能包含重复启动片段或内部测试记录。
