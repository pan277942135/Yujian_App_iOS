# A 线根因复现与隔离实验

源码：iOS `09c0f7104d550739defcaa451158d3fb5312ab30`。iOS 测试 Run `48994002942`。Android 对照源码 `468eaa74e669098408238fe4e5457cfcc454dae7`，真实 API 36 x86_64 Runtime Run `49002849611`。样本 SHA：`9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee`。

| 实验 | 固定输入 | 观测 | Gate |
|---|---|---|---|
| E01 | 同一 JPEG 原始文件 | iOS ImageIO/CoreGraphics 与 Android/Pillow canonical RGB 都为 960×720；同图跨端 101,262/691,200 像素不同，199,192 个通道值不同，最大差 20、平均绝对差 0.1260354。 | FAIL |
| E02 | 同一 iOS Canonical RGB8 | Android 与 iOS Detector Tensor：max 3、mean 0.0609552、cosine 0.999998818；max 超过冻结 1.0 门槛。 | FAIL |
| E03 | 同一 iOS Detector Tensor | Android ONNX Runtime CPU 与 iOS ORT：max 0.00122070、mean 0.00001622、cosine 0.99999999999995。 | PASS |
| E04 | 同一 Detector Raw Output | 双方各 1 个检测，匹配 BBox IoU 1.0。 | PASS |
| E05 | 同一 RGB 与 BBox | Floor/Ceil 半开区间 `[0,65,960,607]`，Crop 960×542，RGB8 SHA 相同。 | PASS |
| E06 | 同一 Classifier Crop RGB8 | Android 与 iOS Classifier Tensor：max 1.4989105、mean 0.0194417、cosine 0.9980494；预处理 Tensor 不同。 | FAIL |
| E07 | 同一 Classifier Tensor | Android TFLite CPU 与 iOS TFLite：max 0.00003278、mean 0.00001116、cosine 0.99999999998958。 | PASS |
| E08 | 各端独立完整流水线 | Detector Input 与 Output、Classifier Input 与 Logits 多项严格数值门槛失败；BBox IoU 0.9955252，双方单鱼状态均 READY，但 Top-3 第 2、3 名次序不同。 | FAIL |

E01 差异位于 JPEG 解码边界：iOS 使用 ImageIO/CoreGraphics，Android reference 按 Pillow/ImageOps 生成 Canonical RGB；固定样本没有 EXIF Orientation 或 ICC Profile。当前证据没有进一步定位到某个底层 decoder 子程序。热图记录的是这个许可控制样本，不应推广为所有图片的普遍像素误差。

E02 的 cosine 很高，但 max 3 超过门槛；相同 RGB 输入下 519,168 个 Detector 元素有 31,195 个不同，差值以 1 为主，最大值 3。E06 的 Crop 字节相同，但 Classifier Tensor 有 57,868/150,528 个元素不同。对原始 Android artifact 的空间扫描发现，Android Tensor 在 y=48 与 y=175 行已有图像像素，而 iOS 仍写入 padding；对于 960×542 crop，iOS 将 fit 尺寸截断为 224×126 并放在 top=49，Android `Canvas.drawBitmap` 按浮点尺寸 224×126.4667、top≈48.7667 绘制。Tensor 内部还存在差异，与 iOS 的 Pillow-compatible separable resize 和 Android Skia Canvas sampling 不同相符；仅修边缘对齐不足以证明整体通过。相同 Tensor 的 E03/E07 通过，说明当前模型 Runtime 本身在同 Tensor 上有很高数值一致性。独立完整流水线中 E08 Top-1 相同，但 Top-3 排序和 logits 不同，仍不满足完整 Parity。

此前 iOS/Python 模型参考 Run `48994002942` 的独立 E08 也超过冻结的 Detector/Classifier max/mean 阈值。冻结合同没有放宽；不能用高 cosine、单张 Top-1 或相同模型权重替代严格门槛。单张授权图片是根因诊断样本，不证明 15 类总体准确率。

![E01 ImageIO/CoreGraphics 与 Pillow Canonical RGB 差异热图](E01_decoder_difference_heatmap.png)
