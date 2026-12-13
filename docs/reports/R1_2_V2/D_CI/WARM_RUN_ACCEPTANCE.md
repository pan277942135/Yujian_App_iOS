# D 线暖跑验收

## 首轮基准：Run 48999859087

源码：`94f8a15673f3eb773fb6fc1080357c2bb01e560b`。Prime 与三个独立暖跑使用同一 2 unit + 5 UI 测试范围、Xcode 16.4 / iOS 18.5 arm64 Simulator 和精确源码 DerivedData key。三个暖跑都测试通过、Evidence 校验通过、命中 exact CocoaPods 与 DerivedData 缓存；Domain Swift package 测试每次从源码编译。

| 样本 | `script_to_exit` | 完整 L1 Job wall | DerivedData | 结果 |
|---|---:|---:|---|---|
| warm-1 | 580 秒（9:40） | 644 秒（10:44） | `HIT_TEST_WITHOUT_BUILD` | 2 unit + 5 UI、Evidence PASS |
| warm-2 | 704 秒（11:44） | 802 秒（13:22） | `HIT_TEST_WITHOUT_BUILD` | 2 unit + 5 UI、Evidence PASS |
| warm-3 | 606 秒（10:06） | 674 秒（11:14） | `HIT_TEST_WITHOUT_BUILD` | 2 unit + 5 UI、Evidence PASS |

中位数 **606 秒**；观测最大值 **704 秒**。最大预算（≤900 秒）通过，中位数预算（≤600 秒）未通过，超过 6 秒。此次结果保留作为优化前基准，不将其写为 D PASS。

## 优化候选：Run 49007612244

新源码：`d07b23b158b0851d35b05454ece38c97bbe6f0f0`。缓存键绑定完整源码 SHA、macOS runner OS/架构和 Swift 工具链指纹；prime 生成 `Packages/YujianDomain/.build`，暖跑精确命中时通过 `swift test --skip-build` 执行同一 Domain 测试；若缓存不完整，脚本回退为完整 `swift test` 构建与测试。2 unit + 5 UI、真实 Simulator、模型合同、Parity/Evidence 验证范围均不缩减。

Prime 已完成，`script_to_exit` 为 711 秒、完整 L1 Job wall 为 787 秒。Prime 的 Swift Domain cache 是 MISS，完整 `swift test` 编译并执行 22 个 Domain tests，随后保存精确源码缓存。Prime 的 2 个 unit + 5 个 UI tests 与 Evidence 均通过。

| 样本 | `script_to_exit` | 完整 L1 Job wall | Domain cache / tests | DerivedData | 测试与 Evidence |
|---|---:|---:|---|---|---|
| warm-1 | 682 秒（11:22） | 790 秒（13:10） | exact hit / `swift test --skip-build` | `HIT_TEST_WITHOUT_BUILD` | 22 Domain + 2 unit + 5 UI 通过；Evidence PASS |
| warm-2 | 582 秒（9:42） | 673 秒（11:13） | exact hit / `swift test --skip-build` | `HIT_TEST_WITHOUT_BUILD` | 22 Domain + 2 unit + 5 UI 通过；Evidence PASS |
| warm-3 | 539 秒（8:59） | 614 秒（10:14） | exact hit / `swift test --skip-build` | `HIT_TEST_WITHOUT_BUILD` | 22 Domain + 2 unit + 5 UI 通过；Evidence PASS |

三轮 `script_to_exit` 为 682、582、539 秒；中位数 **582 秒**，观测最大值 **682 秒**。暖跑中位数 ≤600 秒、最大值 ≤900 秒两个预算均通过，D04 PASS。保留首轮基准 Run 48999859087 的中位数 606 秒作为优化前失败记录；新候选 d07 才是通过 D4 的源码身份。
