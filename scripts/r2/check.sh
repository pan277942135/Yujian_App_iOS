#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../.."
out=${1:?provide external output directory}
mkdir -p "$out"
sources=(YujianApp/Features/Catches/PhotoVersion.swift YujianApp/Features/Home/CenterSamples.swift YujianApp/Features/Home/HomeArchive.swift YujianApp/HomeShared/Axis.swift YujianApp/Features/Recognition/ContourQuality.swift YujianApp/Features/Home/HomeRowIndex.swift YujianApp/Features/Recognition/PhotoSelection.swift YujianApp/Features/Catches/CatchSubmission.swift YujianApp/Features/Catches/ExclusivePhoto.swift YujianApp/HomeShared/{GoldMotion,PhotoPlan}.swift YujianApp/Features/Home/GoldFrameClock.swift YujianApp/Features/Recognition/RecognitionAdmission.swift scripts/r2/main.swift)
swiftc -swift-version 6 "${sources[@]}" -o "$out/check"
"$out/check" "$out" --recognition-candidate-admission
swiftc -swift-version 6 -D DEBUG "${sources[@]}" -o "$out/debug"
"$out/debug" "$out" --recognition-candidate-admission
