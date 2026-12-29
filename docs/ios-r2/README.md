# iOS R2.0｜原任务启动与审查工具

从正在运行 R1.6 的原 Codex 会话执行。先读同目录 CONTRACT.md。直接在现有候选根目录操作，保护原工作区、官方预览和未提交文件。仅解包或看到 101 行台账均不代表通过。不要对产品运行下文的工具自测替身。

## 1　取资料，不切换工作区

先确认 cwd、现有分支及 origin 对应 pan277942135/Yujian_App_iOS。不要把带凭证的远端地址写进日志。优先直接读取交付提交中的 CONTRACT.md、start.py、Yujian_iOS_R2_0_Kit.zip 和 README.md并放到同一私有目录。若当前候选未同步资料，用以下方法只取对象和归档。设置 PKG_REV 为本次资料完整提交 SHA，不依赖当前分支名称。

```bash
set -euo pipefail
umask 077
REPO="$(git rev-parse --show-toplevel)"
D="$(mktemp -d /tmp/yj-r20-docs-XXXXXXXX)"
git -C "$REPO" fetch --no-tags --no-write-fetch-head --no-recurse-submodules --refmap= origin refs/heads/main
git -C "$REPO" archive "${PKG_REV:?use the supplied full kit commit}" docs/ios-r2 | tar -x -C "$D"
BOOT="$D/docs/ios-r2/start.py"
python3 -I "$BOOT"
```

无参数仅离线解包、校验摘要及曲线并初始化台账，不读取或修改应用。输出 KIT_DIR 和 WORK_DIR。把打印的实际目录分别记作 K 和 W。K 为工具及合同目录，W/run.csv 为当前 101 项台账。每次启动使用新目录，续作沿用已验证的那一份。保持审查输出在仓库和 HTTP 服务根外。需要 Python 3.9+ 和 Git。只有 compare.py 可选依赖 Pillow、NumPy。

## 2　从现场确认 C，再扫描

根据实际官方构建记录找到编译时读取的 Swift 输入，逐个传 --input，或传只含真实编译输入的专用目录。单文件模式传最终拼接后的 Swift 源码，多文件模式包括共享源码和预览壳。外置生成器、构建脚本、资源索引和源映射用 --aux 指定单个文件，可重复。不得传整台机器或含隐私的工作区。C 的产品源码、未提交更改和预览输入必须相互对应。还要手工核对外置资源及实际加载目标。

已明确输入时，以下一条可替代第 1 步最后的无参调用。确认真实路径后以实际入参执行。

```bash
python3 -I "$BOOT" --repo "$REPO" --input "$LIVE_SWIFT" --aux "$LIVE_GENERATOR"
```

若无外置生成器省略 --aux。该模式自动使用 refs.py 读取远端 SHA，获取所需 Git 对象，不写 FETCH_HEAD、不执行 pull。输出 MAIN、PR1、AUDIT_DIR。若已用无参方式启动，或自动读取失败，改在原 K 目录按以下步骤继续。用实际输出传变量，不要把任意文本当 shell 脚本执行。

```bash
python3 -I "$K/tools/refs.py" "$REPO"
ARGS=(--repo "$REPO" --main "$MAIN" --pr "$PR1" --input "$LIVE_SWIFT")
# 如有额外的真实输入，保持扫描与 seal 顺序相同
# ARGS+=(--input "$OTHER_SWIFT" --aux "$LIVE_GENERATOR" --aux "$SOURCE_MAP")
python3 -I "$K/tools/audit.py" scan "${ARGS[@]}"
```

refs.py 针对 origin 的 refs/heads/main 和 refs/pull/1/head。远端别名、镜像、PR 已关闭或拉取限制时，先从 GitHub 核实 Main 和 PR #1 的状态及当前完整 SHA。正常开放的同仓 PR 可核对 codex/yujian-r1-2-v2 分支 SHA 后取回对象。只在本地确有对应对象和可判定历史时手工传 --main 和 --pr。浅克隆按需获取祖先。不要把 merge 测试提交当成 PR 头，也不要添加新凭证。核不到实际三线时输出缺口，继续合同允许的独立只读审查。

## 3　完成审查

将 AUDIT_DIR 记作 A。工具在该私有位置生成下列文件，全部保留在仓库外。

| 名称 | 用途 |
|---|---|
| baseline.json | 三线 SHA、共同祖先、预览输入摘要、额外文件摘要、清单摘要、相对制包指纹的变化 |
| inventory.tsv | 同路径的三组共同祖先、M、P、C 的 HEAD、索引和磁盘。值为模式和 Git 原始 blob。减号表示缺失 |
| source-hints.tsv | 常见图片、任务、视图、数据和渲染调用的行号提示。必须读完整相关实现 |
| files.tsv | 重要差异路径的决策、理由及回归测试。使用合同规定的英文处置值。填写时保留路径列和 UTF-8 制表符格式 |
| topics.tsv | 15 个源码审查主题。填写三方证据、解决方式、测试和 proof 相对路径，如 proof/A01.md。证据文件放 A/proof 下 |
| review.md | 三线报告。替换所有待填写区域，附完整身份和 inventory_sha256。执行者确认条件满足才写 REVIEW_COMPLETE |

清单比较 Git 原始字节，不执行 clean 过滤器。遇到 LFS、换行转换、大小写差异、软链接、子模块、被忽略的二进制、改名、外部生成资产和仅调试构建启用的分支，另查实际路径与 target。工具跳过依赖及生成目录中的非跟踪项、无关非跟踪文件和自身 docs/ios-r2，关键例外手工补入 A/proof。冲突索引或共同祖先不唯一时先记录真实情况，不能强制改历史。共享绑定缺陷可作为修复项，缺少真实候选不能用测试仓库或更改无关文件伪造。

复核所有差异和更新，确认远端未移动。在相同工作区用同样参数执行。若锁定之后源码、预览输入或远端发生变化，重新取当前值并重扫，保留原记录并审查差异。

```bash
python3 -I "$K/tools/refs.py" "$REPO"
python3 -I "$K/tools/audit.py" seal "${ARGS[@]}" --dir "$A"
```

人工核对 refs.py 打印的两值与 ARGS，变动时先更新并复审。只有已完成源码级审查并形成有效回执，才可以开始产品整合。若工具环境不兼容，先修复工具或使用等价的可复核三方源码清单与审查收据，解释差异。不得削弱三线审查。收据只绑定改动前现场，后续每批单独保存新快照。

## 4　资源和验证入口

优先使用原会话已有素材。以下命令只从本地 Git 对象取出 R1 并核对原始 R16 素材，不执行应用、不解密、不触碰预览。R16_DIR 指当初私下解包得到的 R16 目录。若只有资料提交缺少旧版历史，传 --rev "$MAIN" 读取已核实的实际对象。若缺 R16_DIR，去掉该参数并按需使用 --export-locked 取出三段密文与原有启动器。

```bash
python3 -I "$K/tools/materials.py" --repo "$REPO" --r16-dir "$R16_DIR"
```


- inputs/lock.json 记录发布前基线及当前 PR 的 CI 结果，source-index.tsv 是只读版本指纹。REVIEW_BASE.md 说明对应源码位置。main-diff.json 与 pr-diff.json 是发布前两个方向的差异。每次运行以实时值为准。
- 复用现有 docs/ios-r1/Yujian_iOS_R1_Kit.zip 与 start.py。读取既有 R16 私有解压目录并运行 tools/check.py。缺失时可从既有 docs/ios-r1/R16 调用其启动器，用原私聊提供的口令经标准输入还原。禁将口令、私人素材、私链或包含人物的图写入 Git、CI、应用或日志。R2 包不含解密密钥。未取得原图时其对照保留未验，其他可做项继续。
- templates/shared.example.json 与 tools/shared.py 复用 R1 组合器。只供有单文件限制的预览输入。按真实文件调整映射，不把示例路径当生产事实。相同摘要仍需真实入口和调用证据。
- 原 R1 的 54 项与新增 47 项明细在 inputs/。run.csv 的 evidence 写相对于 W 的证据文件，需是 W 内非空文件。跨端用一份证据索引关联分平台结论。PASS 清空 remaining，其他状态写未完成原因。工具只查完整性，不能自动判定业务通过。

```bash
python3 -I "$K/tests/selftest.py"
python3 -I "$K/tools/quality.py" check "$W/run.csv"
python3 -I "$K/tools/motion.py" "$SWIFT_EXPORTED_CSV_DIR"
python3 -I "$K/tools/quality.py" metrics "$W/one-run.csv"
```

selftest.py 只在临时目录生成合成 Git 数据测试工具，自动清理。motion.py 的实际输入必须由产品纯 Swift 采样器独立输出 gold.csv、shutter.csv，列名和顺序同 inputs/，逐毫秒绝对误差 ≤1e−5。无参数只验参考数学，复制参考值无效。compare.py 只比较同几何、同时间、同内容的 sRGB 无损图，运行 --help 查看参数。模板 visual.csv、events.csv、perf.csv 分别记录像素链、脱敏事件和运行结果。

按 templates/frames.csv 导出单次单场景连续有效呈现间隔。interval_ms 取相邻实际呈现时间差，budget_ms 取该时段应有刷新预算，不能用实际慢帧间隔自我归一。main_ms 取对应 UI 帧主线程工作量。不可把回调时刻当实际显示。采不到真实帧和 CPU 对齐数据时保留原始 Instruments 证据并标明缺项。统计采用最近秩分位，严格超预算和超过 1.5 倍预算分列，后者仅用于定位明显卡顿。禁止把静止等待、后台和主动滑动混为同一组。

原生验证在实际工程执行。先看当前工作区与新增文件，再运行适用命令。不要运行来源不明的脚本。准备与当前 Xcode、Pods、ORT 和所选 JPEG 路径匹配的依赖，再执行模拟器脚本。脚本内部可能生成工程，必须在通过审查并备份后进行。

```bash
git diff --check
git diff --cached --check
shasum -a 256 -c Models/SHA256SUMS
python3 scripts/validate_model_contracts.py
swift test --package-path Packages/YujianDomain
bash scripts/ios_simulator_check.sh "$W/native" "$W/DerivedData"
```

Linux 上可用 sha256sum -c Models/SHA256SUMS。若本地候选含未提交更改，构建来源需另附实际差异与清单摘要。原生、模拟器、iPhone、签名和发布分列。禁止把工具自测、旧 CI 或 Cloud 曲线结果记作当前原生 PASS。
