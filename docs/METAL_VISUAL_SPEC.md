# Metal visual migration

The frozen Android core UI references are listed in `design/system/core_visual_v1/reference/reference_manifest.json` at the locked Android commit. The app must retain the Morning Lake setting, the deep lake blue `#0B2D4B`, lake white `#F7FAFB`, mist blue-gray `#748897`, the gold capture accent, the active AI Orb, waterlight around the image, and the real fish contour.

AGSL files under Android `app/src/main/assets` are optical and motion references only. Recreate their refraction, caustics, particles, mesh motion and local edge light in Metal Shading Language after inspecting their responsibilities and timing. Do not copy AGSL into an `.metal` file.

The locked Android handoff maps the Orb core and its L01–L07 layers to one shared scene frame. R06 uses five authored front/back paths and must retain path identity. Photo-perimeter waterlight is a separate renderer from Orb filaments. Fish mask rendering consumes only the current attempt's reviewed mask; unavailable or rejected masks choose the documented Orb-only branch. Invalid path geometry must not fall back to an ellipse, fabricated contour or another competing FishPath. See `design/recognition_structured_handoff_v1/component_mapping/component_runtime_mapping.md` in the Android source lock for these responsibilities.

All fish geometry must come from one quality-approved mask and one FishPath. A BBOX is never rendered as a fish outline. Stale attempts must not update the active scene, and result presentation must not wait for waterlight or a mask. The current home view uses the separately frozen Morning Lake master as a native image layer. Metal rendering and screenshot parity work have not started.
