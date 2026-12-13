# B 线 Mask 质量验收

状态：NOT_RUN。B-SMOKE 未通过，因为当前 Vision Simulator 两个 API 路径均未生成真实 Mask。B-QUALITY 无经审核的 45 张 Mask Ground Truth，也未计算 IoU、Dice、Boundary F1、头尾/鱼鳍完整性或背景误分割。B-PERFORMANCE 没有真实 iPhone 冷/热耗时、峰值内存或连续稳定性数据。

因此 B 线不授予 Mask Provider 或 FishPath 生产准入。最终验收需要先获得真实设备上的 Mask，再冻结质量阈值并补充标注数据。
