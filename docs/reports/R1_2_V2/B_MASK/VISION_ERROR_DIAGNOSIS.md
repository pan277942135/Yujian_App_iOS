# B 线 Vision Asset 与错误诊断

**历史诊断记录：** 下文是 Run `48992125802` 的旧实现和约 8 秒等待策略，不代表 V2.1 当前 Mask 结果。V2.1 当前候选的单次 120 秒有界验证及 Foreground 结果见 [`03_IOS_V2_1_CURRENT_CANDIDATE_DELIVERY.md`](../03_IOS_V2_1_CURRENT_CANDIDATE_DELIVERY.md)：资产仍为 `notReady`，Foreground 无 Mask，故当前状态为 `IOS_MASK_PENDING`。

证据来自 Xcode 27.1 / Swift 6.4 Vision POC Run 48992125802，iOS 27.0 Simulator / iPhone 18 Pro，照片 SHA 9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee。

SeedBox API revision 1。下载调用返回 DOWNLOAD_COMPLETED（约 3.1 ms），但 assetStatus 下载前、下载后、轮询后均为 notReady。源代码声明 8,000 ms 最大等待，但循环当前固定为 10 次 × 500 ms，再加每次状态查询耗时；没有按墙钟 deadline 严格强制该上限。原始 artifact 记录实际 `vision_asset_ready_wait_duration_ms=6,952.68`，最终 `notReady` / `ASSET_NOT_READY_TIMEOUT`，因此不能表述为已等待完整 8 秒。Fast 执行一次，约 168.9 ms，NSError Domain Vision.VisionError、Code 21、Localized Description detectorBaseTypeToDetectorConcreteType(for:)；无安全过滤后 UserInfo，也无 underlying error。Balanced 与 Accurate 因未就绪被跳过。

同一运行的 VNGenerateForegroundInstanceMaskRequest revision 1 返回 NO_INSTANCE_MASK_OBSERVATION，0 个 Mask。production_mask_admitted=false。结论仅为当前 iOS 27 Simulator 环境下没有可用资产/前景实例结果；没有证据证明 Vision 不支持鱼类。

这缩小了当前失败条件至 Simulator Asset 状态及 Vision 请求失败，但没有独立 Apple 示例对照或真机验证。按有限失败策略，不重复执行相同三档请求。
