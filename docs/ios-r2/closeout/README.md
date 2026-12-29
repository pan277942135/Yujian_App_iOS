# 渔见 iOS R2.0 增量资源包

[开发合同](CONTRACT.md) · [父合同](../CONTRACT.md) · [资源包](Yujian_iOS_R20_Closeout_Kit.zip) · [启动器](start.py)

## 给原 Codex 的一句话

在原会话原 checkout 接最新 main，执行 `docs/ios-r2/closeout/CONTRACT.md` 和同目录资源包，保留原实时预览，CI 后台并行，每轮验证后立即直推 main 并回读，逐项交付四项实证。

## 启动

在已核实的 iOS 原仓库根目录读取现有工作区状态，保护原有本地改动。最新 main 比本地更新时，先安全获取最新对象，按合同整合。工作区不宜直接更新时，可用 `git archive` 将最新主干上的本目录只读导到仓库外新私有目录运行启动器，不切换开发 checkout。

```bash
REPO="$(git rev-parse --show-toplevel)"
cd "$REPO"
git fetch origin main
BASE="$(git rev-parse FETCH_HEAD)"
python3 -I docs/ios-r2/closeout/start.py --repo "$REPO" --main "$BASE"
```

Python 3.9+，标准库。无参数也可离线解包，`--repo` 与 `--main` 配对时追加只读 Git 对象核对。读取终端打印的 `KIT_DIR` 与 `WORK_DIR` 设为下文的 `K`、`W`。启动器校验外部合同、ZIP、成员清单及 SHA-256，在 /tmp 创建全新私有目录，运行资源包自测。它不修改源码、原台账、预览服务或远端。完成后须接续合同的实际开发。

```bash
python3 -I "$K/tools/verify.py" baseline "$REPO" d2681d1f160209acc9a8e7e77ee0c372bc136291
git diff --name-status d2681d1f160209acc9a8e7e77ee0c372bc136291 "$BASE" --
python3 -I "$K/tools/quality.py" check /workspace/Main2/qa/run.csv
```

若原台账路径不同，使用实际文件及原相对证据。仅在无可恢复台账时用 `quality.py init "$W/run.csv"` 建立空清单。`inputs/history.json` 是父合同至 d2681d1 的变更清单。`inputs/lock.json` 是该提交的 78 个重点文件 Git blob、预览映射、模型锁与严格比较常量。源文件变化清单供审查，无法覆盖新增文件，须同时读完整 diff。浅历史缺对象时补取，不能回退覆盖最新代码。

## 使用资源

| 文件 | 操作及范围 |
| --- | --- |
| `inputs/probes.tsv` | 34 个专项步骤对照 `r1-cases.csv` 和 `r2-cases.csv` 的 101 项。`CO-A01` 等只在增量覆盖表里使用。模板复制到仓库外按 SHA 和平台分开填写 |
| `inputs/contour.json` | 21 组纯结构正反例。在测试宿主取 identity 为独立预期元数据，替换其 maskSHA 为 expectedMaskSHA。为每例创建 bytes 长度零数组，把前 prefixCount 个字节设为 prefixValue，传给实际 envelope 判定。逐行导出小写 true/false，不用 expect 驱动实现。禁止将几何夹具登记为真实分割 |
| `inputs/archive.csv` | 合成元数据，取前 N 条后可打乱输入，以真实投影计算 `archive-actual.csv`。species_id 缺失时回退 species_key，仅测原有统计语义。N=0/1/2/30/1000，空首中尾写减号，非空中位下标为去重条数整除 2，按排序后的 client ID 用 LF 连接、不加末尾 LF 后算 UTF-8 SHA-256。`archive-expected.csv` 只作预言值 |
| `templates/hot-actual.csv` | 30 和 1000 行各一组。限预热后无数据变化窗口，events 为完成换卡次数，selected_lookups 为实际定位次数，linear_scans 等填真实全表工作次数，date_formats 为热路重新格式化次数。另附冷启、有界换页及更新跟踪 |
| `inputs/touch.csv` | 旧布局风险算例。实测 `touch-actual.csv` 中 size 使用表内名称，scale 用 1、1.3、2。all_bottom_pt 与 drag_top_pt 取按钮横向交集范围内的实际命中边界，转换到同一内容坐标。min_primary_side_pt 填主要交互目标最小边。分别导出环境、九点及边界原始日志 |
| `templates/chain.csv` | 一条成功路径一个文件，规则见下。失败注入和取消使用 `events.csv`。`admission.csv` 分开登记解码配置、来源和准入，`rounds.csv` 逐轮回执。`coverage.csv`、`frames.csv`、`visual.csv`、`perf.csv` 为结果索引 |

### 实测导出与交叉核对

`SHA` 指本轮实测源码完整 40 位提交，`E` 为仓库外该提交的实测目录。模板只有列名，不能把参考结果复制为实测。工具非零退出时保留失败输入和定位信息。

```bash
for kind in contour archive hot touch
do
  python3 -I "$K/tools/verify.py" "$kind" "$E/$kind-actual.csv" "$SHA" || break
done
python3 -I "$K/tools/chain.py" "$E/recognition.csv" "$SHA" recognition
python3 -I "$K/tools/chain.py" "$E/glint.csv" "$SHA" glint
python3 -I "$K/tools/quality.py" metrics "$E/intervals.csv"
```

`chain.py` 校验单次正例的里程碑索引。平台填 `iphone` 或 `simulator`，outcome 填 `ok`，evidence 填该 CSV 所在私有目录下真实非空证据相对路径。匿名键指向同一原始识别来源，重启后从持久化溯源，不伪造新会话。elapsed_ms 用同一外部跑测时钟从起点计时。每阶段取一次真实观测，按发生顺序排列。

- recognition 路径为 `photo → detect → classify → result → confirm → commit → readback → locate → detail → reopen`。reopen 指重启后核对原记录。commit 起要求同一 record_ref。
- glint 需同时包含上述十项与 `mask → publish → reload → turn → stable → frame`。mask 可在 detect 后先到或迟到，publish 表示主记录与轮廓均已验证发布，须在 readback 后。reload 指重启后的有效加载，turn 为再次有效翻入，stable 为原照稳定，frame 为真实流金帧。保留同一 mask_ref、revision 及独立的真实质量结论。
- `intervals.csv` 的列为 `run,scenario,interval_ms,budget_ms,main_ms`，每文件一个场景及设备运行，至少两条数据才可算分位数。真实验收样本量遵从合同。`perf.csv` 是汇总表。

### 严格模型比较

从实际产物定位同时含 evidence、model-reference-tensors 的目录 `A`。在仓库根目录运行下列命令，生产等价和调试两组分别指定 A、E，保留退出码和全部独立失败报告。

```bash
python3 scripts/validate_recognition_evidence.py "$A/evidence/recognition-evidence.zip"
python3 scripts/compare_model_reference.py \
  --reference docs/reports/R1_1/04_python_model_reference_yellow_catfish.json \
  --ios-evidence "$A/evidence/recognition-evidence.zip" \
  --ios-tensors "$A/model-reference-tensors" --output "$E/recomputed.json"
python3 -I "$K/tools/verify.py" parity "$E/recomputed.json" "$SHA"
```

先验证产物来源及实际构建身份，缺失时不得拿其他提交代填。最后一项是黄颡鱼许可样本的报告交叉检查，不重算原始张量或近似并列概率。核对原比较器退出码、置信度、设备、构建与解码分支。`tests/ci93-negative.json` 来自 #93 失败报告的必要字段，仅作负例。`tests/selftest.py` 使用临时构造数据测试工具自身，不得把成功输出作为 App 通过记录。

### 每轮主干交付

先完成实际开发、最小回归、范围与隐私检查。以下基础验证按变更选用，终轮执行全部适用项。Swift 或 Apple SDK 缺失时在后台对应作业补齐，禁止虚报本地通过。每轮使用全新输出目录。预览输入准备依赖原会话的图像打包环境，按原方式运行官方预览。

```bash
sha256sum -c Models/SHA256SUMS
python3 scripts/validate_model_contracts.py
python3 -B -m unittest discover -s scripts/tests
swift test --package-path Packages/YujianDomain
bash scripts/r2/check.sh "$W/r2-$SHA"
python3 -I "$K/tools/motion.py" "$W/r2-$SHA"
bash PreviewSupport/prepare.sh "$K" "$W/preview-$SHA"
```

`BASE` 必须是这一轮开始时核实的最新远端完整 SHA。仅提交该轮明确文件，保留无关暂存与本地改动。提交后若 HEAD 确为本轮候选，在原仓库按下列顺序执行。检查器只读，推送只在检查成功时执行。

```bash
ROUND_SHA="$(git rev-parse HEAD)"
python3 -I "$K/tools/main_round.py" check --repo "$REPO" --base "$BASE" --commit "$ROUND_SHA" &&
git -C "$REPO" -c push.followTags=false push --no-follow-tags --recurse-submodules=no origin "$ROUND_SHA:refs/heads/main" &&
python3 -I "$K/tools/main_round.py" verify --repo "$REPO" --base "$BASE" --commit "$ROUND_SHA"
```

已采用原 checkout 独立索引或连接器且候选不在 HEAD 时，不移动用户分支来适配脚本。以相同的单父、非空、目标仓库、差异、远端旧值校验和正常快进规则交付。远端又推进时取回对象核实祖先关系并记录实际新 tip，不能凭请求成功判断到达。立即记录 CI 运行链接，继续下一轮。最终回查所有失败或未执行项以及最新产品提交。工具和台账的通过只在其声明的范围内有效。
