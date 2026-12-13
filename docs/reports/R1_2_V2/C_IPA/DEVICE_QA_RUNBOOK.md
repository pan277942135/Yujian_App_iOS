# C 线设备 QA Runbook

1. 从 Actions run 48993950951 下载 unsigned Archive，并核对 SHA-256 后交由用户自己的受信任 macOS/Xcode 环境签名。该文件不是 IPA。
2. 使用 bundle id com.yujian.ai.ios 和用户授权的 Apple Team / Provisioning Profile 生成 arm64 Release IPA；不要把证书、私钥或 Profile 提交到公开仓库。
3. 检查 IPA 内 CFBundleIdentifier、最低系统、arm64 slice、模型 SHA、代码签名与嵌入 Profile。
4. 安装到 iPhone，打开候选识鱼、Result、手动改种、表单保存/回读及 Evidence 导出流程。
5. 单独记录真实 Vision Mask 是否返回、设备耗时、内存和照片方向。未完成上述步骤前，状态保持签名待定、真机验收待定。
