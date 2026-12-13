# A 线 Result、保存与回读验收

Run 48994002942 使用真实 DET_FISH v0.3 与 MODEL_CROP_M1 v0.2，在受控黄骨鱼照片上进入 Recognition Result。模型 Top-1 为 yellow_catfish（黄骨鱼），置信度 0.988231；15 维 Logits 已导出到受控 Evidence。

UI 测试通过人工改鱼种为 bighead_carp（鳙鱼），填写长度 34.5 cm、重量 2.1 kg、地点和故事后保存；退出并重启后从列表/详情读回，同一照片 SHA、预测鱼种和人工确认鱼种均保留。重复保存提示不会重复创建记录。Evidence ZIP 检查 valid=true、save_status=READBACK_CONFIRMED、34 条 Timing 记录、原图未包含。

此结果证明单个受控功能闭环，不证明 15 类识别质量、跨平台严格 Parity 或正式生产准入。UI 测试 5 项，单元测试 2 项，均零失败。
