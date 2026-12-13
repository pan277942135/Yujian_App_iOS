# C 线 iPhoneOS Device Build 与 Archive

**历史归档记录：** 下述源码 `09c0f710…` / Run `48993950951` / Archive SHA `c3cfb512…` 已被当前候选的独立 Archive 取代。当前候选 `5029b12b139ebaf45a6bdb29eb8bd908345d4002` 对应 Run `49075928047`、artifact `16659674086` 和 Archive SHA `ab59b482620642741688cc6e9c37c6edab54c7e5d5bb14a485e722d286010aa6`；详见 [`03_IOS_V2_1_CURRENT_CANDIDATE_DELIVERY.md`](../03_IOS_V2_1_CURRENT_CANDIDATE_DELIVERY.md)。

源码：09c0f7104d550739defcaa451158d3fb5312ab30。GitHub Actions Run 48993950951 成功。

Xcode 27.1 / iPhoneOS SDK 27.1，目标 iOS 17.0，Generic iOS Device，ARCHS=arm64。Release Device Build 与 xcarchive 均通过。锁定模型 SHA 与冻结合同一致。Xcode 27 Pods 兼容修复将 12 个较低 Pod deployment target 调整至 App 最低 iOS 17.0，调整清单验证 PASS。

产物为 unsigned YujianApp-unsigned.xcarchive.zip，SHA-256 c3cfb51297fde227761ec703c25d5d19561ec75dc88acbd10178b16093580e36。它不是 IPA，不可直接安装。
