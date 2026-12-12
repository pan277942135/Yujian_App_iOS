# A 线 Android / iOS Runtime Parity

Android 诊断运行在隔离分支 `codex/r1-2-runtime-parity`，候选源码 `468eaa74e669098408238fe4e5457cfcc454dae7`，Actions Run `49002849611`，Evidence artifact `r1-2-android-runtime-diagnostic-468eaa74e669098408238fe4e5457cfcc454dae7`。运行使用 API 36、x86_64 Hosted Emulator、ONNX Runtime 默认 CPU 与 TFLite 默认 CPU。生产识鱼源码基线为 `e8b05e5bf2bd95bdae74bba3d816eb68aefeaf0c`；该 Run 的运行证据将 Android Main 产品快照记录为 `9b803e59dfc107c1da6f676346386dbe48b01dc1`。Android Main 现在为 `273c4baa5b64784e75f1325b79136febec7c0aaf`，后续仅有设计、文档和工作状态变化，没有 Android 应用或识鱼 Runtime 源码变化。诊断候选没有合并到 Android Main。

运行成功执行生产 detector、质量 Gate 和 classifier；单元测试 `productionPipelineExportsSamePhotoTensorEvidence` 通过，E2E 单鱼 Gate 为 READY，Top-1 为 `yellow_catfish`。iOS reference 来源为 `09c0f7104d550739defcaa451158d3fb5312ab30`，双方使用相同 CC-BY-3.0 Fixture SHA `9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee`。原始照片未被打包进 artifact。

## 冻结 E01–E08 对照结果

| Gate | 结果 | 实测 |
|---|---|---|
| E01 同图 Canonical RGB8 | FAIL | 960×720 两边维度相同；691,200 像素中 101,262 个不同，199,192 个通道字节不同；最大差 20，平均差 0.1260354；SHA 不同。 |
| E02 同 Canonical 图的 Detector 预处理 | FAIL | max 3.0、mean 0.0609552、cosine 0.999998818；门槛 max≤1、mean≤0.1、cosine≥0.99999。 |
| E03 同 Detector Tensor 的 ONNX Runtime | PASS | max 0.00122070、mean 0.00001622、cosine 0.99999999999995。 |
| E04 同 Detector 原始输出解码 | PASS | 双方各 1 个框，最小匹配 IoU 1.0。 |
| E05 同图同 BBox 的 Crop | PASS | 双方半开像素框 `[0,65,960,607]`；RGB8 均为 960×542，SHA 一致，字节差为 0。 |
| E06 同 Crop 的 Classifier 预处理 | FAIL | max 1.4989105、mean 0.0194417、cosine 0.9980494；未达到冻结 Tensor 阈值。 |
| E07 同 Classifier Tensor 的 TFLite Runtime | PASS | max 0.00003278、mean 0.00001116、cosine 0.99999999998958。 |
| E08 双方各自独立完整流水线 | FAIL | BBox IoU 0.9955252；状态都为 READY；Top-3 次序不同。Detector 输出 max 4.9084549 / mean 0.0564919；Classifier 输出 max 1.561482 / mean 0.7434686。 |

E08 Top-3：Android `[yellow_catfish, snakehead, blunt_snout_bream]`；iOS `[yellow_catfish, chinese_catfish, snakehead]`。两端 Top-1 一致，但这不足以满足跨平台严格 Parity。E03/E07 的同 Tensor 数值 Runtime 检查通过，也不能抵消 E01/E02/E06/E08 的失败。

该修复版对照器读取 Android instrumentation 的字符串参数 `include_ios_reference`，而不再把 `adb am instrument -e` 参数误读为 Bundle boolean。更早的 Run `49000656648` 已有真实 Android Runtime，但因 reference 参数解析错误导致 comparator 失败；它不是完整跨端对照。Run `49002849611` 完成同输入比较并上传了 artifact；工作流以严格 Parity Gate 失败结束，不能标记 `ANDROID_IOS_RUNTIME_PARITY_PASS`。

Runtime 原始证据与全部指标： https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/49002849611 。Android Main 和 Public 可见性均保持未变。
