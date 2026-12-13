# R1.2 V2.1 当前 iOS 候选交付记录

**记录日期：** 2026-12-13 UTC

**iOS 候选分支：** `codex/yujian-r1-2-v2`

**受测产品源码 SHA：** `5029b12b139ebaf45a6bdb29eb8bd908345d4002`
**候选 Git tree：** `ee9160cf7a59298f6082700c422bd5c648b306de`

此 SHA 指本次 Simulator 与 Device Archive 验证的应用源码树；本报告提交只增加交付记录，不更改应用源码。PR artifact 使用的合成 merge commit 具有相同 Git tree。

Fast、Full Simulator 与 Xcode 27 Vision 工作流均为 pull request run，PR head 是候选源码 `5029b12…`。这些 Actions artifact 名称使用合成 merge commit `df0a17600e13fa16a9c3abd7bc1d1138278d5093`；GitHub API 显示其 Git tree 与候选 HEAD 完全相同。Device Archive 则由 `workflow_dispatch` 直接从候选 HEAD `5029b12…` 构建。

## 状态

| 交付线 | V2.1 状态 | 通用交付状态 | 依据 |
|---|---|---|---|
| A：识鱼记录业务闭环 | `IOS_RECOGNITION_RECORD_FLOW_PASS_MASK_PENDING` | `PASS`（仅业务记录流程） | 系统 PhotosPicker、真实模型推理、独立 Result、编辑、保存、重启读回、同次 Evidence ZIP 重开及身份校验通过。 |
| 模型参考一致性 | `IOS_MODEL_REFERENCE_PARITY_PENDING` | `PARTIAL` | Python 完整参考 parity 状态为 `MODEL_REFERENCE_PARITY_FAIL`；不据此否定已通过的 App 业务记录流程，也不准入正式生产识鱼。 |
| B：Vision 鱼体 Mask | `IOS_MASK_PENDING` | `BLOCKED` | SeedBox 资产在一次有界等待后仍为 `notReady`；一次 Foreground Instance 请求没有观察到 Mask。没有绘制假轮廓。 |
| C：Device Build | `C_DEVICE_BUILD_PASS_SIGNING_BLOCKED` | `PARTIAL` | 当前候选 SHA 的 arm64 Release Build 和 unsigned Archive 通过；有效签名身份与 provisioning profile 均为 0，无 IPA。 |
| D：Simulator / CI | Fast、Full 通过；Xcode 27 job 有一项 UI 断言失败 | `PARTIAL` | 新 SHA 的 Fast 与 Full run 通过；Xcode 27 运行到同次 ZIP 身份断言后，因预览列表的 `result_summary.json` 可访问性断言失败。 |

## A 线：真实 App 入口与 Evidence

授权测试鱼照通过 `simctl addmedia` 放入模拟器系统相册，之后由 App 正常 PhotosPicker UI 选择；没有用 Base64 启动参数注入成功照片，也没有使用 Mock 或固定鱼种。实际推理调用冻结资产及正式 runtime：DET_FISH v0.3 / ONNX Runtime 1.29.0、MODEL_CROP_M1 v0.2 / TensorFlow Lite 2.17.0。

同一次识别：

- Attempt ID：`39b48545-ad6f-47f7-b728-9fe4d03b5687`
- Photo SHA256：`359087f7343aa8df3b78fd1431dee57c2a6298f75e2acbab7a768fc3383afbb5`
- Detector：一个鱼框，confidence `0.84149169921875`。
- Classifier 原始 Top-K：黄骨鱼 `98.5541%`、鲶鱼 `0.4534%`、黑鱼 `0.3549%`；Classifier 输出含 15 个 logits。
- 用户将鱼种改为鳙鱼并保存；终止 App 后重新启动，读回仍为鳙鱼，并保留原始黄骨鱼预测、Attempt ID、Image ID 与相同照片 SHA。
- Evidence ZIP 含原始预测、用户确认结果、Timing、实际 Mask 状态及模型身份；原始照片按隐私约定不打包。ZIP CRC、Manifest 文件清单和各文件 SHA256 均通过；重新打开 ZIP 后 Attempt ID 与 Photo SHA 一致。

Fast run 对应的 Evidence ZIP SHA256：`8ca897da9050366be26cbad4cc89128ea3dcdefe08e427c1b457d0a6568de696`。本机交付副本为 `Yujian_iOS_delivery_5029b12/recognition-evidence.zip`，验证结果 `valid=true`，含 31 条 Timing、11 条内存采样、1 个 Detector 结果及 15 个 Classifier logits。

| 证据 | GitHub Actions run / artifact |
|---|---|
| Fast Simulator 与已列出的 ZIP Attempt `39b48545…` | [Run 49072939297](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49072939297)，artifact `16659261997`：[`ios-fast-validation-df0a176…`](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49072939297/artifacts/16659261997) |
| Full Simulator 与其独立 ZIP Attempt `fa9f9d41-1422-46d5-bdbc-d488b6a66b2c` | [Run 49072939271](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49072939271)，artifact `16659247566`：[`ios-ci-df0a176…`](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49072939271/artifacts/16659247566)。该 ZIP SHA256 `7f1f4bfc3af00fd80efd69582402e9ea02abb1f868be1ca8b393261a8848ec1c`，照片 SHA 与 Attempt `39b…` 相同；CRC 与 Evidence validator 均通过。 |

## B 线：Vision Mask 独立结果

Vision 使用同一照片 SHA 的独立 Attempt `581e71a3-d3c4-4d0e-bd2b-9a7d35fb2f58`，运行环境为 iPhone 18 Pro、iOS 27.0 Simulator。SeedBox 资产下载完成，但 120 秒等待结束时仍为 `notReady`；实测等待 `120008.971 ms`，比标称截止多 `8.971 ms`。共 232 次状态查询，最长查询 `63.135 ms`，没有并发悬挂查询，也没有在截止点后开始新查询；SeedBox 质量请求数为 0。随后只发起一次 Foreground Instance 请求，耗时 `2710.344 ms`，返回 `NO_INSTANCE_MASK_OBSERVATION`，Mask 像素数为 0。

Vision 报告 validator 返回 `valid=true`，但这代表失败诊断记录有效，不代表 Mask 通过。Result 页面保持可编辑、可保存，显示「识鱼记录流程通过，轮廓待验」；未显示 BBox、椭圆或固定轮廓。Xcode 27 任务没有重试 Vision provider。

Xcode 27 Vision artifact：[Run 49072939269](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49072939269)，artifact `16659389720`：[`ios-xcode27-vision-poc-df0a176…`](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49072939269/artifacts/16659389720)。工作流最终失败点是 `Tests/UITests/LaunchFlowTests.swift:222` 对可访问列表中的 `result_summary.json` 行做 `exists` 检查；前面的重开 ZIP 导航、Attempt ID 与 Photo SHA 断言通过。该断言保留，未将失败改成 PASS。

## C 线：精确候选 Device Archive

`workflow_dispatch` Run [49075928047](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49075928047)，artifact `16659674086`：[`ios-unsigned-archive-5029b12…`](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49075928047/artifacts/16659674086)。Build 与 Archive manifest 均绑定源码 SHA `5029b12b139ebaf45a6bdb29eb8bd908345d4002`，Xcode 27.1、iPhoneOS SDK 27.1、arm64、minimum iOS 17.0。Archive 内两项模型资产 SHA 与冻结模型相符。

Archive ZIP SHA256：`ab59b482620642741688cc6e9c37c6edab54c7e5d5bb14a485e722d286010aa6`。下载副本已通过 SHA256 和 `unzip -t` 校验。Preflight 记录有效签名身份数 0、profile 数 0；manifest 记录 `UNSIGNED_CODE_SIGNING_DISABLED`、`ipa_created=false`、`signed_ipa_export_pass=false`。此 Archive 不是可安装 IPA。

Archive manifest 的 `recognition_candidate_admission_enabled=true` 是候选分支的受控 QA 开关，不代表严格模型参考 parity 或正式生产准入通过。

## D 线与既有证据

- 当前候选的 Fast Simulator run `49072939297` 与 Full Simulator run `49072939271` 均通过；Full run 的 4 个 unit tests 与 5 个 UI tests 全部通过。
- Xcode 27 Vision run `49072939269` 编译并执行了 Vision 诊断，但因上述 ZIP 预览行可访问性断言整体失败；因此 D 线不登记全项 CI PASS。
- 既有 D4 三次暖跑数据 682 秒、582 秒、539 秒（中位数 582 秒、最大 682 秒）继续有效；本轮没有重复三轮暖跑。
- 先前 Android exact-head 证据保留在 `A_RECOGNITION/ANDROID_IOS_RUNTIME_PARITY.md`。V2.1 范围内不新增 Android Runtime Parity 任务、不运行 Android Main 修改，也不等待 Android 对照回执。

## 尚未通过或不在本轮验收的事项

- 严格 Python Reference parity 未通过，正式生产模型准入仍为 `NOT_ADMITTED`。
- SeedBox 及 Foreground Instance 未提供可信 Mask；鱼体轮廓待验。
- Apple 签名与 profile 未提供，因此不能签名导出 IPA。
- 相机与权限路径、iPhone 真机性能/QA 留待真机验收；当前 Simulator 通过不等同真机通过。
- TestFlight 按范围延后；Android parity 按范围暂停。
