# D 线 CI 阶段计时

## 首轮：`94f8a15673f3eb773fb6fc1080357c2bb01e560b`（Run 48999859087）

Prime `script_to_exit` 1,082 秒（18:02），完整 Job wall 1,212 秒（20:12），不计入暖样本。Prime 的 CocoaPods local spec refresh 为 559 秒，Simulator boot 108 秒，xcodebuild test-without-building 267 秒。

| Warm 样本 | `script_to_exit` | 完整 Job wall | Pod spec refresh | Domain test | Simulator boot | xcodebuild | 结果 |
|---|---:|---:|---:|---:|---:|---:|---|
| 1 | 580 | 644 | 103 | 131 | 102 | 275 | 全测与 Evidence PASS |
| 2 | 704 | 802 | 177 | 112 | 178 | 265 | 全测与 Evidence PASS |
| 3 | 606 | 674 | 41 | 248 | 88 | 235 | 全测与 Evidence PASS |

首轮暖跑中位数 606 秒，观测最大值 704 秒；D4 中位数目标未通过，最大值目标通过。Domain 编译时间在不同 Runner 之间从 112 到 248 秒波动，成为本轮最明显的可缓存阶段。

## Swift Domain build cache 优化：`d07b23b158b0851d35b05454ece38c97bbe6f0f0`

Run `49007612244` 为新源码建立 Prime + 3 次暖跑。`Packages/YujianDomain/.build` 的缓存身份按 exact source SHA、runner OS/architecture、Swift 工具链指纹隔离；hit 后使用 `swift test --skip-build` 执行完整 Domain tests，并记录命中及命令模式。若缓存或测试产物缺失则自动 fallback 到 `swift test`，保持测试内容。

Prime `script_to_exit=711` 秒（11:51），完整 L1 Job wall=787 秒（13:07）；Domain cache MISS，执行普通 `swift test` 并构建后保存 exact-source cache。完整 L1 计时仍含真实 Simulator 启动、相同 2 unit + 5 UI 与 Evidence 导出校验。

### 已完成样本：warm-1

Run `49007612244` artifact `16631902920`，源码 SHA 为 `d07b23b158b0851d35b05454ece38c97bbe6f0f0`。`script_to_exit=682` 秒，完整 L1 Job wall=790 秒。Pod local spec refresh 214 秒，Domain tests 阶段 37 秒，Simulator boot 205 秒，`xcodebuild test-without-building` 276 秒。Domain exact-source cache 命中且仍执行 22 个 Domain tests；2 unit + 5 UI tests 与 Evidence 校验通过。

### 已完成样本：warm-2

Run `49007612244` artifact `16633062128`，源码 SHA 同为 `d07b23b158b0851d35b05454ece38c97bbe6f0f0`。`script_to_exit=582` 秒，完整 L1 Job wall=673 秒。Pod local spec refresh 163 秒，Domain tests 阶段 39 秒，Simulator boot 159 秒，`xcodebuild test-without-building` 267 秒。Domain exact-source cache 命中并执行 22 个 tests；2 unit + 5 UI tests、Pod lock 与 Evidence 校验通过。

### 已完成样本：warm-3

Run `49007612244` artifact `16634535577`，源码 SHA 同为 `d07b23b158b0851d35b05454ece38c97bbe6f0f0`。`script_to_exit=539` 秒，完整 L1 Job wall=614 秒。Pod local spec refresh 40 秒，Domain tests 阶段 47 秒，Simulator boot 81 秒，`xcodebuild test-without-building` 280 秒。Domain exact-source cache 命中并执行 22 个 tests；2 unit + 5 UI tests、Pod lock 与 Evidence 校验通过。

三次暖跑的中位数为 **582 秒**，最大值 **682 秒**；D4 中位数预算 ≤600 秒与最大预算 ≤900 秒均通过。首轮基准的 606 秒中位数未通过，保留为优化前对照。
