# B 线 Mask 坐标与 FishPath

诊断输入为 960×720、EXIF 正向的受控照片。Detector 给出的 SeedBox 映射为 Vision 归一化底左坐标 [0.0220591, 0.2438051, 0.9417418, 0.5779437]，使用 Vision API revision 1。

本次请求没有返回 Mask，因此没有 mask 尺寸、像素格式、原图恢复变换、连通区域或鱼体几何可供验证；没有将 BBox 或其他几何形状冒充鱼体轮廓，也没有准入 FishPath。后续必须通过真实 Mask 明确 PhotoSpace 变换后再做边界验收。
