#!/usr/bin/env python3
"""Raise generated CocoaPods targets to the app's minimum on Xcode 27 SDKs."""

from __future__ import annotations

import argparse
from pathlib import Path
import json
import re


APP_DEPLOYMENT_TARGET = re.compile(
    r"(?m)^ {2}deploymentTarget:\s*\n {4}iOS:\s*['\"]?([0-9]+(?:\.[0-9]+)*)['\"]?\s*$"
)
PODS_DEPLOYMENT_TARGET = re.compile(
    r"(?m)^(\s*IPHONEOS_DEPLOYMENT_TARGET = )([0-9]+(?:\.[0-9]+)*)(;\s*)$"
)


def version_tuple(value: str) -> tuple[int, ...]:
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", value):
        raise ValueError(f"invalid iOS deployment target: {value}")
    return tuple(int(component) for component in value.split("."))


def read_app_minimum(project_config: Path) -> str:
    text = project_config.read_text(encoding="utf-8")
    match = APP_DEPLOYMENT_TARGET.search(text)
    if match is None:
        raise ValueError("project.yml does not declare deploymentTarget.iOS")
    return match.group(1)


def adjust_pods_project(project_path: Path, minimum_target: str) -> dict[str, object]:
    minimum = version_tuple(minimum_target)
    source = project_path.read_text(encoding="utf-8")
    found = 0
    changed = 0

    def replace(match: re.Match[str]) -> str:
        nonlocal found, changed
        found += 1
        current = version_tuple(match.group(2))
        if current < minimum:
            changed += 1
            return f"{match.group(1)}{minimum_target}{match.group(3)}"
        return match.group(0)

    adjusted = PODS_DEPLOYMENT_TARGET.sub(replace, source)
    if found == 0:
        raise ValueError("Pods project contains no IPHONEOS_DEPLOYMENT_TARGET settings")
    if changed:
        project_path.write_text(adjusted, encoding="utf-8")

    return {
        "status": "PASS",
        "app_minimum_ios_target": minimum_target,
        "deployment_target_settings_found": found,
        "lower_pod_targets_adjusted": changed,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pods-project", type=Path, required=True)
    parser.add_argument("--app-project-config", type=Path, required=True)
    args = parser.parse_args()

    try:
        minimum_target = read_app_minimum(args.app_project_config)
        result = adjust_pods_project(args.pods_project, minimum_target)
    except (OSError, ValueError) as error:
        print(json.dumps({"status": "FAIL", "reason": str(error)}, indent=2))
        return 1

    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
