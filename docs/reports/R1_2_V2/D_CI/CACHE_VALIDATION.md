# D 线缓存校验

## 首轮基准（Run 48999859087）

ONNX Runtime cache 的 prime 和三轮暖跑均为 `valid=true` / `mode=hit`，manifest 及文件 SHA 校验通过，cache key 为 `onnxruntime-ios-e23d1770b5f9f588eb93f6be3ecb0c8b81202e4a6f12a66e45e00ed8292375d8`。CocoaPods 下载/spec cache 与 Pod lock 也精确命中并通过依赖图校验。DerivedData prime 由精确源码 `build-for-testing` 创建测试产物；三轮均验证同 SHA、Xcode、SDK、arm64 Simulator 的完整 App、test bundles 和 `.xctestrun`，随后状态均为 `HIT_TEST_WITHOUT_BUILD`。

## Swift Domain build cache 优化（Run 49007612244）

候选 `d07b23b158b0851d35b05454ece38c97bbe6f0f0` 新增 `Packages/YujianDomain/.build` 精确源码缓存。键由完整 `github.sha`、macOS runner OS/架构和 Swift 工具链指纹组成。Prime 从源代码完整构建并执行 Domain tests 后保存 cache；暖跑若精确 hit，以 `swift test --skip-build` 再执行 Domain tests，并写入 cache 与 test execution JSON。`--skip-build` 失败时自动运行普通 `swift test`，以完整构建回退并记录结果。

三个暖跑均为 Swift Domain exact-source cache hit、DerivedData `HIT_TEST_WITHOUT_BUILD`、CocoaPods exact cache hit，Pod lock 和 Evidence validation 均通过；Domain tests 均通过 `swift test --skip-build` 实际执行。D04 的三次 exact-cache 暖跑证据全部通过。

## warm-1：Run 49007612244 / artifact 16631902920

Swift Domain exact-source key 命中；`swift-domain-test-run.json` 为 `HIT_TEST_WITHOUT_BUILD`，并用 `swift test --skip-build` 实际执行 22 个 Domain tests。Simulator DerivedData 精确来源命中且产品完整，状态为 `HIT_TEST_WITHOUT_BUILD`；CocoaPods exact cache 命中，materialized Pod lock 与 frozen template 相符。iOS 2 unit + 5 UI tests、Domain tests 和 Evidence validation 全部通过。

## warm-2：Run 49007612244 / artifact 16633062128

Swift Domain exact-source key 命中；`swift-domain-test-run.json` 为 `HIT_TEST_WITHOUT_BUILD` 并实际执行 22 个 Domain tests。Simulator DerivedData 精确来源命中且产品完整，CocoaPods exact cache 命中，materialized Pod lock 与 frozen template 相符。iOS 2 unit + 5 UI tests、Domain tests 和 Evidence validation 全部通过。

## warm-3：Run 49007612244 / artifact 16634535577

Swift Domain exact-source key 命中；`swift-domain-test-run.json` 为 `HIT_TEST_WITHOUT_BUILD` 并实际执行 22 个 Domain tests。Simulator DerivedData 精确来源命中且产品完整，CocoaPods exact cache 命中，materialized Pod lock 与 frozen template 相符。iOS 2 unit + 5 UI tests、Domain tests 和 Evidence validation 全部通过。三次 warm 的缓存与 lock 验证均通过；D04 PASS。
