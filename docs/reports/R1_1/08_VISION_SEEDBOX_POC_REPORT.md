# Vision SeedBox POC Report

**Status:** POC_COMPILE_PENDING; VISION_DEVICE_RUNTIME_REQUIRED remains possible.

VisionSeedBoxPOC.swift is compile-isolated with #if compiler(>=6.2) and iOS 27 availability. It describes the Vision asset status, maps the real DET BBOX from top-left normalized coordinates to Vision's lower-left coordinates, and exposes Fast, Balanced, and Accurate requests returning the actual optional PixelBufferObservation.

The adapter is not called by the recognition pipeline. The app does not fabricate a mask; mask_summary.json explicitly reports not run. POC API compilation must pass the Xcode 27 CI job. Simulator runtime support and model asset availability must be observed before any real-mask claim. The reviewed 45-photo quality dataset is not present.
