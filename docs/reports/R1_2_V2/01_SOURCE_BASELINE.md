# 源码与模型基线

## 当前源码身份

| 项目 | SHA / 证据 |
|---|---|
| iOS 候选基线 Main | `ee948fa794ff6073a117d1614774298ef7e8e8aa` |
| iOS 产品 Swift 源码最后变更 | `e66d6e3309940ad5b9a07138fa9b1b7933d4de90` |
| iOS A/C 测试及 Device Archive 候选 | `09c0f7104d550739defcaa451158d3fb5312ab30` |
| iOS D 缓存优化基准候选 | `94f8a15673f3eb773fb6fc1080357c2bb01e560b` |
| iOS D Swift Domain cache 候选 | `d07b23b158b0851d35b05454ece38c97bbe6f0f0` |
| Android Main 最新复核 | `273c4baa5b64784e75f1325b79136febec7c0aaf` |
| Android 诊断分支候选 | `468eaa74e669098408238fe4e5457cfcc454dae7` |
| Android 识鱼 Runtime 实际源码基线 | `e8b05e5bf2bd95bdae74bba3d816eb68aefeaf0c` |
| Android API 36 Runtime Run | `49002849611` |

Android Main 自 `9b803e59...` 到 `273c4baa...` 的后续变化仅涉及 KF00/KF01 设计、文档、工作状态与控制面文件，没有应用、识鱼 Runtime、模型、Gradle 或 CI Workflow 源码变化。Android 生产识鱼代码仍以 `e8b05e5...` 为准；诊断候选未写入 Android Main。iOS 与 Android Main SHA 均在 Source Lock 及该目录证据中记录。

A/C 真实功能测试及 unsigned Archive 针对 iOS `09c0f71...`；D 首轮缓存预算测量针对 `94f8a15...`；新的 Swift Domain cache 优化测试候选为 `d07b23b...`。它们是不同候选树，不能把暖跑结果误当作 `09c0f71...` 的源码构建。

## 冻结模型

- Detector：DET_FISH_v0.3，SHA-256 `98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1`。
- Classifier：MODEL_CROP_M1_v0.2，SHA-256 `29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18`。
- Parity Fixture：CC-BY-3.0 yellow catfish，照片 SHA-256 `9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee`。
- Android/iOS 实际 Runtime 同 Tensor E03/E07 检查通过；完整 RGB/预处理/独立流水线仍有失败。模型权重一致不等于完整 Runtime 输出一致。

## 归档身份

最终报告随 iOS candidate report commit 提交。该提交不会包含用户修改的 `YujianApp/Features/Catches/YujianAccountAPI.swift` 或本地 `:memory:.ses`。
