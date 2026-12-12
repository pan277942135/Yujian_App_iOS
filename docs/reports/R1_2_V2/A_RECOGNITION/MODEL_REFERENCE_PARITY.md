# A 线冻结 Python Reference Parity

测试来源：iOS 09c0f7104d550739defcaa451158d3fb5312ab30，Run 48994002942，受控照片 SHA 9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee。

模型身份与 Shape 一致：DET_FISH v0.3 / [1,3,416,416] / [1,3549,6]；MODEL_CROP_M1 v0.2 / [1,3,224,224] / [1,15]。相同 Tensor 的 ORT / LiteRT Runtime 对照及固定输入预处理的 E02–E07 结果记录于 ROOT_CAUSE_REPORT.md。

最新 Python ai-edge-litert 2.4.1 完整参考比较状态为 MODEL_REFERENCE_PARITY_FAIL：

- Detector Input：max 3 > 1；mean 0.060955、cosine 0.99999882。
- Detector Output：max 4.908058 > 0.005；mean 0.056492 > 0.0001。
- Classifier Input：max 1.917211 > 0.02；mean 0.022520 > 0.005；cosine 0.99347670。
- Classifier Logits：max 0.551177 > 0.01；mean 0.226017 > 0.001；cosine 0.99464158。
- BBox IoU 0.995525 > 0.99，检测数及单鱼 Gate 一致；Top-3 排名第 2/3 项不同。

所有冻结阈值保持不变。单张授权图片只用于根因 Smoke Test，不代表 15 类识别质量。严格 Reference Gate 尚未通过，正式生产识鱼未准入。

## Android 生产 Runtime 对照补充

Android API 36 x86_64 实测及 iOS 同源参考对照见 Run `49002849611` artifact。相同 iOS Detector 输入的 Android ORT 输出数值通过（E03）；相同 Classifier 输入的 Android TFLite 输出通过（E07）。但独立流水线不是同 Tensor：E01 Canonical RGB、E02 Detector preprocessing、E06 Classifier preprocessing 未通过；E08 两端 Top-1 都是 `yellow_catfish`，但 Top-3 顺序不同，Classifier Logits max 1.561482、mean 0.7434686。完整 parity 状态为 `ANDROID_IOS_RUNTIME_PARITY_FAIL`。这些结果与本节的 Android/Python reference 指标用途不同，不以其中一种结果替代另一种。
