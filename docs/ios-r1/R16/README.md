# 渔见 AI · iOS R1.6 高清校准包

供当前已经运行的 R1.5 官方 SwiftUI 会话增量开发。以 iOS 原生交互、设备端画质与持续帧时间为主要验收依据。保留生产工程和预览共用的首页、布局、状态与动效采样器。预览环境能力不足时只调整渲染叶子，生产目标不得沿用低分辨率预览纹理。

## 读取完整开发任务

三段加密文件共同保存原始 Yujian_iOS_R1_6_Visual_Kit.zip。该包含真实人物画面。使用在私有会话中给出的专用口令。不得把口令放入仓库、工单、日志或公开脚本。启动器不访问网络，不修改当前分支或预览。

在现有项目根目录同步远端引用并导出本目录。可用交付时的固定提交替换 origin/main。不要 checkout、pull 或 reset 覆盖现有候选。

```bash
git fetch --no-tags origin main
work=$(mktemp -d)
git archive FETCH_HEAD docs/ios-r1/R16 | tar -x -C "$work"
python3 "$work/docs/ios-r1/R16/start.py"
```

需要 Python 3 与支持 PBKDF2 的 OpenSSL。交互输入使用隐藏提示，非交互可通过标准输入传一行口令。加 --verify-only 仅校验密文。启动器恢复原始 ZIP，校验原包与三张原图，解压到私有临时目录，自动运行 tools/check.py。**随后读取输出 READ 对应的完整 R16/README.md 并在原候选上执行**。不得在公开 CI 中解密，不得把临时目录设为静态服务根目录。

## 核验

| 项目 | 期望结果 |
|---|---|
| 原始包 | 16,627,139 字节，20 个文件，13 项资源 |
| 原始包 SHA-256 | `5512ccb572e1b1bd37e781f1b7ab5d008da64c75bd49c70221f6e44eeb03e1e5` |
| 01_Home_R3_Rest.png | 844×1864 |
| 02_Home_R3_Swipe.png | 844×1864 |
| Home_Dawn_Original.png | 841×1870 |

原图只供人工视觉对照。先排查解码、纹理、离屏合成与屏幕显示，提交私有的两屏前后无损对照并继续 R1 全部 54 项。原生编译、模拟器、物理 iPhone 和官方预览各自留证。本交付仅为校准资料，不修改产品代码或运行中的预览。
