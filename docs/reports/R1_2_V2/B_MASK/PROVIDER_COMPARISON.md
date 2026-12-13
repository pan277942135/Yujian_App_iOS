# B 线分割 Provider 对照

本表为先前探索证据的概览。V2.1 当前候选已另做一次有界 SeedBox 状态等待及一次 Foreground Instance 兜底；没有 Mask 输出，且按失败策略不再重复请求。当前 Attempt、精确计时、错误状态及截图见 [`03_IOS_V2_1_CURRENT_CANDIDATE_DELIVERY.md`](../03_IOS_V2_1_CURRENT_CANDIDATE_DELIVERY.md)。

| Provider | 实测 | 当前结论 |
|---|---|---|
| Vision GenerateIterativeSegmentationRequest(seedBox:) | Xcode 27 Simulator asset 下载后仍 notReady；Fast 请求 VisionError 21；Balanced/Accurate 跳过 | 无真实 Mask，不能生产准入 |
| VNGenerateForegroundInstanceMaskRequest revision 1 | 同一 iOS 27 Simulator 返回 NO_INSTANCE_MASK_OBSERVATION，0 Mask | 不存在可评估的鱼体质量样本 |
| Android SlimSAM 轻量对照 | 隔离 Android 仓库资产共 13,783,576 bytes（约 13.1 MiB），Q8 ONNX；模型卡标注 Apache-2.0，但上游模型 API license 字段为空且无独立 LICENSE 文件 | 未复制到 iOS。1024×1024 FLOAT32 输入约 12 MiB、两张 256×64×64 FLOAT32 embedding 约 8 MiB；不能据静态体积推断 iPhone 延迟/峰值内存 |

当前 iOS 工程仍无 MaskProvider 生产抽象及已验证生产 Provider。Android SlimSAM 的模型卡声明不足以替代上游分发许可文件复核；尚无 iPhone 实测证据支持移植。
