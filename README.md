# 渔见 AI for iOS

原生 iPhone 应用工程，技术栈为 Swift 6、SwiftUI、AVFoundation、PhotosUI、SwiftData 和 Swift Concurrency。导航、照片采集、鱼种目录、鱼获记录、账号登录和按条同步已实现。ONNX Runtime 与 TensorFlow Lite 已接入；真实模型输出目前只在 DEBUG 模型联调区显示，正式识别仍等待 Android 张量对照和真机验收。Android Main 与后端只作为经过版本锁定的产品、模型和 API 合同来源。

## 开发环境

- macOS 15 或更新版本
- Xcode 16.4 或更新版本，iOS 17 SDK 部署目标
- Swift 6
- XcodeGen
- CocoaPods
- ONNX Runtime Objective-C 1.29.0
- TensorFlowLiteSwift 2.17.0（Android 参考版为 2.16.1，尚未做输出 parity 对照）

`build_onnxruntime_ios.sh` 在 macOS 从锁定的 Microsoft ONNX Runtime v1.29.0 源码构建设备与模拟器 framework，避免依赖有 TLS 主机名错误的预编译包下载域。构建使用官方仓库提交 `2e2543fbe9fae542f921d47a72d21d5a4ef0b710`，且保留 Git、Python 和 CocoaPods 的证书校验。

Linux 云实例可维护源码、模型合同和 GitHub Actions，但没有 Apple SDK，不能在本机编译或运行 iOS Simulator。`main` 上的 macOS 工作流负责实际 iOS 构建和模拟器 UI 测试。

## 本地构建

```sh
brew install xcodegen
brew install cocoapods
sha256sum -c Models/SHA256SUMS
python3 scripts/validate_model_contracts.py
bash scripts/prepare_libjpeg_turbo_ios.sh artifacts
xcodegen generate --spec project.yml
scripts/build_onnxruntime_ios.sh
pod install --project-directory=.
swift test --package-path Packages/YujianDomain
xcodebuild -workspace YujianApp.xcworkspace -scheme YujianApp \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

运行 UI 测试时，先从 `xcrun simctl list devices available` 选择已安装的 iPhone Simulator，再将其 UDID 传给 `xcodebuild test -destination 'platform=iOS Simulator,id=<UDID>'`。

## 当前工作范围

- 已审计 Android Main 与后端 Main，并锁定源 SHA，见 [SOURCE_LOCK](docs/SOURCE_LOCK.md)。
- 已迁移 DET_FISH v0.3、MODEL_CROP_M1 v0.2 的模型文件和合同，保留模型字节 SHA256。
- 首轮实现原生首页、导航、相机和相册取图、15 类模型目录、手动鱼获表单，以及本地保存和回读。
- 鱼种目录和鱼获档案支持本地搜索；鱼获可经确认删除，并在本地记录成功删除后清理关联照片。
- 鱼种目录会读取后端已发布的鱼种与在线详情（特征、习性、垂钓建议、图库、视频和相似鱼种）；网络不可用时回退到 15 类离线模型目录。
- 鱼获详情提供注册/登录和按条手动同步：登录凭据进入 Keychain，照片只在用户确认同步后上传；服务端按客户端记录 ID 幂等保存并回读，之后才将服务端 ID 写回本机。
- DEBUG 构建可运行实际 ONNX/TFLite 模型实验，但前处理和运行时输出尚未完成 Android 对照，输出不会作为正式识别或写入鱼获。Release 拍照流程仍不生成预测。Vision 分割、Metal 渲染、设备性能、物理 iPhone 验收和 TestFlight 按 [阶段状态](docs/reports/INITIAL_READINESS.md) 继续推进。

## 产品与数据原则

- 模型类别索引、本地 `species_key` 和后端稳定 `species_id` 分开保存。离线手动记录暂存本地键，服务端 ID 留空，等待后端鱼种目录映射。
- 候选检测框不能当作鱼体轮廓，模型未运行时不生成预测。
- 用户鱼照保存在 App 沙盒。不会写进源码、测试快照或 CI 工件。
- 用户鱼获先在设备本地保存并回读。需要登录和联网时，再按后端合同增加同步。
- `Models/SHA256SUMS` 校验模型二进制。更新模型时先审阅新的上游 Main、合同、字节哈希和使用权。

## 隐私与授权

仓库按用户最新指示保持公开，首轮代码和模型资产已推送。模型源仓库没有声明 SPDX 许可证；用户明确授权将本轮内容发布到此公开仓库。仓库外的再分发权仍未在源合同中说明。
