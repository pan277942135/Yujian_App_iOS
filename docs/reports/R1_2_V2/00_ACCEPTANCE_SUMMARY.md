# R1.2 V2 四线验收摘要

当前状态：`PARTIAL`。每条线单独记录真实构建与 Runtime 证据；未通过的冻结门槛没有被弱化。

| 交付线 | 当前结果 | 已交付 | 剩余 Gate |
|---|---|---|---|
| A 识鱼 | PARTIAL | 真实 DET_FISH v0.3 / MODEL_CROP_M1 v0.2；iOS Result、人工改种、保存、重启回读；Android API 36 x86_64 生产 Runtime；同 Tensor E03/E07 通过 | E01 Canonical RGB 不一致；E02/E06 预处理差异；E08 独立流水线严格 Parity 失败，Top-3 顺序不同；不得生产准入 |
| B Mask | BLOCKED | Xcode 27.1 Vision 编译与受控诊断；Vision 错误和备选资产调查 | 没有真实 Mask 或生产 Provider；缺 45 张 Ground Truth 和 iPhone 设备性能证据 |
| C IPA | PARTIAL | iPhoneOS ARM64 Release Device Build 与 unsigned `.xcarchive` 成功 | Runner 没有有效签名身份或 Provisioning Profile；没有 IPA、安装或真机验收 |
| D CI | PASS | d07 prime + 3 warm runs 通过；Swift Domain / CocoaPods / DerivedData exact cache 命中；22 Domain + 2 unit + 5 UI tests 与 Evidence 校验通过 | 首轮基准中位数 606 秒；d07 中位数 582 秒、最大 682 秒，均达到优化候选预算 |

## 源码身份与证据

- iOS 产品 Swift 源码最后变更：`e66d6e3309940ad5b9a07138fa9b1b7933d4de90`。
- A/C 测试与 Device Archive 来源：`09c0f7104d550739defcaa451158d3fb5312ab30`。
- D 首轮缓存预算来源：`94f8a15673f3eb773fb6fc1080357c2bb01e560b`；新 Swift Domain cache 优化验证来源：`d07b23b158b0851d35b05454ece38c97bbe6f0f0`。
- 候选基线 iOS Main：`ee948fa794ff6073a117d1614774298ef7e8e8aa`。
- 最新复核 Android Main：`273c4baa5b64784e75f1325b79136febec7c0aaf`；诊断分支保持独立，Android Main 未被修改。
- iOS Simulator 真实模型、Result 业务、2 单元 + 5 UI 测试：Run [48994002942](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48994002942)。
- Xcode 27.1 ARM64 Device Build / unsigned Archive：Run [48993950951](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48993950951)。
- Android API 36 Runtime 与严格跨端比较：Run [49002849611](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/49002849611)，完整结果见 [Evidence artifact](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/49002849611/artifacts/16629204427)。
- D prime 与三次暖跑工作流：Run [48999859087](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48999859087)。

GitHub 仓库保持 Public，符合用户选择。候选保持 Level 1 诊断身份。严格模型参考与跨平台 Parity 未通过；unsigned Archive 不是 IPA。完整阻断条件、阶段耗时、缓存记录及原始 artifact 见本目录各线报告和 `EVIDENCE_INDEX.md`。
