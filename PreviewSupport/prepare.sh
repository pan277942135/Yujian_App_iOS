#!/bin/bash
set -eu
kit=$1
out=$2
python3 "$kit/tools/shared.py" "$PWD" PreviewSupport/shared.json "$out"
python3 PreviewSupport/pack.py "$out/Bank.swift" > "$out/assets.txt"
sha256sum "$out"/*.swift > "$out/input.sha256"
