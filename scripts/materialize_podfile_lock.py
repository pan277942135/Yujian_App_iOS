#!/usr/bin/env python3
"""Expand the checked-in CocoaPods lock template for the runner's ORT cache path."""

from __future__ import annotations

import argparse
import os
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
TEMPLATE = ROOT / "Podfile.lock.template"
DESTINATION = ROOT / "Podfile.lock"
TOKEN = "__YUJIAN_ORT_PODS_DIR__"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("runtime_directory", type=Path)
    parser.add_argument("--output", type=Path, default=DESTINATION)
    args = parser.parse_args()

    runtime_directory = Path(os.path.abspath(args.runtime_directory))
    if not runtime_directory.is_absolute():
        raise SystemExit("runtime cache directory must resolve to an absolute path")
    source = TEMPLATE.read_text(encoding="utf-8")
    if source.count(TOKEN) != 4:
        raise SystemExit("Podfile.lock template does not contain the expected local pod paths")
    rendered = source.replace(TOKEN, str(runtime_directory))
    if TOKEN in rendered or "__YUJIAN_" in rendered:
        raise SystemExit("unexpanded placeholder remains in the generated Podfile.lock")
    destination = args.output
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(rendered, encoding="utf-8")
    print(f"Materialized {destination.name} from {TEMPLATE.name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
