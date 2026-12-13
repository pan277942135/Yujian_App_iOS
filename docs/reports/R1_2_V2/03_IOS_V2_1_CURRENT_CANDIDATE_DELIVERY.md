# Yujian_App_iOS R1.2 V2.1 当前候选交付记录

**记录日期：** 2026-12-13 UTC
**仓库：** pan277942135/Yujian_App_iOS（Public）
**分支 / PR：** codex/yujian-r1-2-v2 / PR #1 → main（Open）
**当前验证候选 HEAD：** e6d5ba7c31fe2d58db43bbdd5ef6b6b518c44ae4
**候选 Git tree：** 65006c5be5bb0a3afd7f843af672b9cb8c0295b3
**PR Actions 合成 merge SHA：** 19cae0fa3e505118896aff472b9f394a2adc0d80（tree 与候选相同）

候选 HEAD e6d5ba7 修复 Files 导出按钮动态定位；该提交相对应用产品源码 SHA 5029b12 的变更只涉及 UI 测试、workflow 与交付文档，已验证应用源码子树未变。当前本地工作树另有用户未提交修改，均不属于 Actions 候选，也未被本记录提交。Device Archive 因应用源码未变，继续使用已验证的 5029b12 产品源码。

## 状态

| 交付线 | 当前状态 | 证据与边界 |
|---|---|---|
| A：真实识鱼记录流程 | IOS_RECOGNITION_RECORD_FLOW_PASS_MASK_PENDING | 系统 PhotosPicker 选取真实照片、DET_FISH v0.3 / ONNX Runtime 与 MODEL_CROP_M1 v0.2 / TFLite 实际推理、独立 Result、修改、保存、杀进程重启、读回和同一 ZIP 重开通过。 |
| 严格模型准入 | IOS_MODEL_REFERENCE_PARITY_PENDING | 独立 Python Reference parity 仍为 MODEL_REFERENCE_PARITY_FAIL；当前照片预测不代表识别准确率或正式生产模型通过。 |
| B：真实鱼体 Mask | IOS_MASK_PENDING | 既有单次 SeedBox / Foreground Instance 诊断未得到可信 Mask；当前 Fast/Full ZIP 将本识别 Mask 明确记为 NOT_RUN。Result 无假轮廓，显示“识鱼记录流程通过，轮廓待验”。 |
| C：Device Build / Signing | C_DEVICE_BUILD_PASS_SIGNING_BLOCKED | app 源码 SHA 5029b12 的 arm64 Device Build 与 unsigned Archive 通过；签名身份和 provisioning profile 均为 0，无 IPA。 |
| D：Simulator / CI | L0、Fast、Full、Xcode 27 均成功 | e6d5ba7 的 L0、Fast、Full、Xcode 27 Vision SDK 编译与 Simulator 回归全部通过；Fast、Full 各为 4 个 unit tests、5 个 UI tests 全通过；Xcode 27 为 22 个 domain tests、5 个 UI tests 全通过。Xcode 27 workflow 的 Vision POC 输入默认关闭，本次成功不代表获取了 Mask。 |
| 本轮范围 | Android 暂停；TestFlight 延后 | Android 诊断 checkout 和证据保留，未新增 parity、未改 Android Main、未等待其回执。 |

## A 线：真实 App 入口和同次 Evidence

Fast 与 Full 均由 UI 测试把授权测试鱼照放入模拟器系统照片库，再从 App 的系统 PhotosPicker 实际选图；成功识别路径未使用 Base64 注入、Mock 或固定鱼名。运行的模型资产及 runtime 标识为 DET_FISH v0.3 / ONNX Runtime、MODEL_CROP_M1 v0.2 / TensorFlowLiteSwift 2.17.0。

Fast 识别证据：

- Attempt ID：7a57164b-3373-4f17-a947-cc82854cde60
- Photo SHA256：359087f7343aa8df3b78fd1431dee57c2a6298f75e2acbab7a768fc3383afbb5
- Detector：1 个鱼框，confidence 0.84149169921875；模型 SHA256 98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1。
- Classifier：原始 Top-1 黄骨鱼，confidence 0.9855412840843201；Top-K 为黄骨鱼、鲶鱼、黑鱼，15 个 logits；模型 SHA256 29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18。
- 用户将确认鱼种改为鳙鱼并保存。App 进程终止后重新启动，详情仍为鳙鱼，原预测黄骨鱼、Attempt ID 和照片 SHA 保留。
- Run 49082086832 的 UI 用例 testPhotosPickerRecognitionPersistsAndExportsSameEvidenceAfterRelaunch 通过；5 项 UI 与 4 项 unit tests 均无失败。Result 页面截图显示原始鱼照、黄骨鱼与“识鱼记录流程通过，轮廓待验”；编辑页、保存前详情、重启后回读详情均有截图证据。

Fast Evidence ZIP 位于 Actions artifact 16663266664，Run 49082086832。下载副本 SHA256 为 667e3117f87abac110af5531038b2851a5b330c3e0f67af731a5c6b339fdde71。ZIP CRC、Manifest 文件集合和全部内部 SHA256 / size 均通过；Evidence validator 为 valid=true，含 31 条 timing、11 条内存采样、1 个 Detector 结果和 15 个 Classifier logits。原始照片因隐私约定不放入 ZIP，但 Manifest、记录详情和 ZIP preview 的 Photo SHA 一致。

Full Simulator 是独立识别 Attempt：2a0de505-b7cf-41ec-8514-a7651b9f08ee，Photo SHA 与 Fast 相同。其 ZIP SHA256 为 6d59ff06bb9bd6a5eca8d940d846010bc3d9601df85b6c7d787cc9b31597e951；ZIP 与内部 Manifest validator 通过，用户确认结果为鳙鱼。Full artifact 为 16663710944，Run 49082086822。

Xcode 27.1 / iOS 27.0 iPhone 18 Pro Simulator 同一业务回归也通过：22 个 YujianDomain 单元测试、5 个 UI tests 全通过；Attempt cf156fde-92ce-4e21-a26f-afbf42e1a107，Photo SHA 相同，Evidence ZIP SHA256 47dc54896ae2f5c05eafb41c951952345b831755c80d7ab4e7c3e9a1a33d32da，validator valid=true。artifact 16663582925，Run 49082086821。Run 同时保留 MODEL_REFERENCE_PARITY_FAIL 诊断，生产模型准入仍未通过。

## Files 导出按钮修复

旧测试按固定标签查询按钮，在当前系统 Files 页面找不到实际的 Move 按钮。e6d5ba7 的测试现在读取当前页面 Accessibility Tree，从真实 button 角色中动态识别 Save / 保存 / Move / 移动；检查元素存在、enabled 和屏幕内可见后点击真实系统按钮，对不可 hittable 的可访问元素使用该元素自身中心点。测试保留导出完成与重新打开 ZIP 的断言，没有删掉失败断言或强制通过。

Fast 运行记录的系统标签为 Move，enabled=true、visibleInAppFrame=true、hittable=true，frame 为 {{343, 78}, {51, 44}}。系统导出完成回调从 Files 返回的 URL 重新读取 ZIP，按当前记录 Attempt ID 校验，再显示 ZIP 内容预览；测试检查预览中的 Attempt ID、Photo SHA、manifest.json 和 result_summary.json。测试截图和当前 Files Accessibility Tree / 可见按钮清单均在 Fast artifact。旧 SHA 3bcef95 的 Fast / Full 在此步骤失败，作为失败证据保留；本次 e6d5ba7 的 Fast / Full 新 SHA 回归通过。

## B 线：Vision Mask

独立 Vision 诊断曾对 Photo SHA 359087f7… 执行一次有界 SeedBox 等待和一次 Foreground Instance 请求。Attempt 581e71a3-d3c4-4d0e-bd2b-9a7d35fb2f58：SeedBox 资产仍为 notReady；绝对截止时间 120000 ms；实测等待 120008.971 ms，超时 8.971 ms。共有 232 次串行状态查询、单次最大查询 63.135 ms；截止后未发起新查询，SeedBox 质量请求 0 次。Foreground Instance 请求 1 次，返回 NO_INSTANCE_MASK_OBSERVATION，Mask 像素数为 0。诊断记录有效，但不代表 Mask 通过。之后未重复调用 Provider。

当前 Fast 与 Full Evidence 中 foreground_instance_mask_status=NOT_RUN，mask_emitted=false，production_mask_admitted=false，bbox_used_as_mask=false。Xcode 27 Run 49082086821 / artifact 16663582925 的 Vision SeedBox API 编译和 Simulator 回归通过；workflow 的 run_vision_poc 默认关闭，未另发 Vision Provider 请求。Result 截图确认无假轮廓且仍能保存。状态为 IOS_MASK_PENDING；只有可信真实 Mask 像素、正确坐标和可见贴合轮廓的独立证据才能改为 IOS_MASK_PASS。

## C 线：Device Archive

Run 49075928047 的 artifact 16659674086 为 arm64 iPhoneOS Release Build 与 unsigned Archive，SHA 与应用产品源码 5029b12b139ebaf45a6bdb29eb8bd908345d4002 对应。Xcode 27.1 / iPhoneOS SDK 27.1，Archive ZIP SHA256 ab59b482620642741688cc6e9c37c6edab54c7e5d5bb14a485e722d286010aa6。模型资产 SHA 与冻结资产一致。

签名身份数 0、profile 数 0、ipa_created=false、signed_ipa_export_pass=false；该产物不是可安装 IPA。状态 C_DEVICE_BUILD_PASS_SIGNING_BLOCKED / IOS_SIGNING_PENDING。后续需在有 Apple Team 签名身份和 provisioning profile 的环境重跑签名导出，并由用户在 iPhone 真机验收相机、权限和设备行为。

## D 线：当前 SHA 验证

| 验证 | Run | 结果 |
|---|---|---|
| L0 contracts | 49082086832 | 通过 |
| Fast Simulator | 49082086832，artifact 16663266664 | 通过；4 unit + 5 UI tests；真实 PhotosPicker 业务链通过 |
| Full Simulator | 49082086822，artifact 16663710944 | 通过；4 unit + 5 UI tests |
| Xcode 27 Vision SDK / Simulator | 49082086821，artifact 16663582925 | 成功；Vision SeedBox API 编译、22 domain tests、5 UI tests 通过；未执行 Vision Provider POC |
| 历史 D4 三次暖跑 | 682 / 582 / 539 秒 | D4_CI_PASS；中位数 582 秒、最大 682 秒；本轮未重跑三次 |

PR Actions 使用的合成 merge commit 19cae0fa3e505118896aff472b9f394a2adc0d80 与候选 HEAD e6d5ba7 的 Git tree 完全相同。旧 3bcef95 失败后，先 Fast 定位、按 Accessibility Tree 修复，再由新 SHA 完成 Full 与 Xcode 27。当前精确候选的 L0、Fast、Full 与 Xcode 27 CI 均成功；未重复三次 D4 暖跑。

## 保留的本地修改与未通过项

当前 iOS checkout 仍有用户未提交修改，包括 YujianApp/Features/Catches/YujianAccountAPI.swift、00 / 01 / 02 与旧 parity / evidence 文档差异，以及未跟踪 :memory:.ses。它们未纳入 e6d5ba7 Actions 候选、未被本报告暂存或覆盖；其中未提交 app 修改需要后续纳入候选后重验。Android checkout 仍在 b1535990764f91339edeab2a91648310fee2fb74，工作树干净，未修改。

- 业务记录流程通过不代表严格模型参考一致性或正式生产准入通过。
- Mask 待验；不能报告 IOS_FULL_ACCEPTANCE_PASS。
- Device Archive 无签名，不能称为 IPA；相机与权限路径和 iPhone 真机 QA 未执行。
- TestFlight 延后；Android parity 暂停。
- PR #1 仍为 Open，GitHub 仓库维持 Public；Main 未被本轮直接修改。
