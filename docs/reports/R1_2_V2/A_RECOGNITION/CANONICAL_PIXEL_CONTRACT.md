# A 线 Canonical Pixel 合同

本轮受控图片为 JPEG，原始照片 SHA-256 为 `9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee`；照片没有 EXIF Orientation 或 ICC Profile。iOS 与 Android/Pillow 参考尺寸均为 960×720。

模型流水线输入采用按行排列 RGB8，Row Stride = width × 3，逐像素 RGB、无 Alpha；Tensor 为 little-endian Float32、NCHW。iOS 将同一次 Canonical 解码结果提供给 Detector 与 Classifier Crop；Detector 输入 `[1,3,416,416]`，Classifier 输入 `[1,3,224,224]`。Crop 使用半开区间与 Floor/Ceil。

ImageIO/CoreGraphics 与 Android/Pillow reference 的 Canonical RGB 不同：同图 691,200 像素中 101,262 个至少有一个颜色通道差异，199,192 个通道字节不同，max delta 20、mean absolute delta 0.1260354。较早仅以 iOS RGB 固定输入的 Python Resize/Crop 隔离实验通过，不能替代 Android 生产 Runtime 对照。实际 Android API 36 相同 iOS 输入比较结果：E02 Detector Tensor max 3（FAIL）；E05 Crop RGB8 同 SHA、尺寸为 960×542（PASS）；E06 Classifier Tensor max 1.49891、mean 0.0194417（FAIL）。

当前结论：Canonical 尺寸、通道及 Tensor 形状合同已记录，但跨端解码像素、Detector 预处理和 Classifier 预处理未通过冻结门槛。后续需用真实 Android/iOS Runtime 证据决定是否引入共享确定性解码/预处理；不得只为 Python 输出更改已冻结模型语义或放宽阈值。iOS 候选的正式生产准入保持关闭。
