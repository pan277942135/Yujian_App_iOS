# C 线签名状态

Run 48993950951 的 Device Preflight 显示 valid signing identity count=0，provisioning profile count=0；Archive 明确标注 UNSIGNED_CODE_SIGNING_DISABLED，signed_ipa_export_pass=false。

这是签名条件缺失，不是编译失败。没有创建 IPA、没有嵌入个人证书/配置描述文件，也没有写入签名秘密。下一步须在用户控制的安全 Apple Team / Xcode 环境完成签名并重新生成 IPA，不能把未签名 Archive 作为可安装包交付。
