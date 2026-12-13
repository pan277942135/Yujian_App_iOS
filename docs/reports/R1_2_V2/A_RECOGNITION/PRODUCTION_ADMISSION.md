# A 线正式识鱼准入

产品源码：`e66d6e3309940ad5b9a07138fa9b1b7933d4de90`；iOS Runtime/业务测试候选：`09c0f7104d550739defcaa451158d3fb5312ab30`；Android 真实 Runtime 诊断：`468eaa74e669098408238fe4e5457cfcc454dae7`。iOS Simulator 测试 Run `48994002942`，Android API 36 Runtime 与严格跨端比较 Run `49002849611`。

候选 Archive 的 Recognition Candidate Admission 已开启，供受控 QA 测试真实模型流程；正常生产构建默认关闭。冻结模型身份、单鱼真实推理、Result 表单、人工修正、保存、防重复、重启回读均已验证。Android 与 iOS 同 Tensor 的 ORT/TFLite Runtime 实测通过。

正式生产准入仍为 **NOT_ADMITTED**：同图 Canonical RGB、Detector 预处理、Classifier 预处理、独立完整流水线严格 Parity 未通过；E08 Top-3 顺序不同。当前证据只覆盖一个授权样本，未覆盖 15 类总体质量。不得将 Level 1 诊断候选描述为生产识鱼能力。
