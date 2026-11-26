#!/usr/bin/env python3
"""Seed Coffee Journal's iOS Keychain with local API credentials and scene settings.

This script reads ignored local config.json and launches the installed app once
with DEBUG environment variables. The app copies those values into Keychain.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
from pathlib import Path


DEFAULT_DEVICE = "00008130-000544543678001C"
DEFAULT_BUNDLE_ID = "com.dengos.CoffeeJournal"
DEFAULT_MODEL = "doubao-seed-2-1-lite-260915"
DEFAULT_BASE_URL = "https://ark.cn-beijing.volces.com/api/v3"
SCENARIOS = {"add_bean", "discover", "normalization", "artwork"}
FIELDS = {"provider", "api_key", "model", "base_url"}


def load_config(path: Path) -> dict[str, str]:
    data = json.loads(path.read_text())
    api_key = data.get("api_key")
    if isinstance(api_key, dict):
        api_key = api_key.get("secret")
    if not isinstance(api_key, str) or not api_key:
        raise SystemExit("config.json must contain api_key.secret")
    return {
        "ARK_API_KEY": api_key,
        "ARK_MODEL": data.get("model") or DEFAULT_MODEL,
        "ARK_BASE_URL": data.get("base_url") or DEFAULT_BASE_URL,
    }


def load_scenario_config(path: Path) -> dict[str, str]:
    settings = json.loads(path.read_text())
    if not isinstance(settings, dict) or settings.keys() - SCENARIOS:
        raise SystemExit("Use only add_bean, discover, normalization, and artwork scenes.")
    result = {}
    for scene, fields in settings.items():
        if not isinstance(fields, dict) or fields.keys() - FIELDS:
            raise SystemExit(f"Unsupported configuration fields for {scene}.")
        provider = fields.get("provider")
        if provider is not None and provider not in ("ark", "openai"):
            raise SystemExit(f"{scene}.provider must be ark or openai.")
        if any(field != "provider" for field in fields) and provider is None:
            raise SystemExit(f"{scene} settings require an explicit provider.")
        if "base_url" in fields and "api_key" not in fields:
            raise SystemExit(f"{scene}.base_url requires an explicit api_key.")
        for field, value in fields.items():
            if not isinstance(value, str) or not value.strip():
                raise SystemExit(f"{scene}.{field} requires a nonempty string.")
            setting = field if field == "provider" else f"{provider}_{field}"
            result[f"COFFEE_{scene.upper()}_{setting.upper()}"] = value.strip()
    return result


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, help="Legacy shared Ark config (default when no scene config is supplied).")
    parser.add_argument("--scenario-config", type=Path, help="Local JSON file with scene-specific provider and credentials.")
    parser.add_argument("--refresh-current-artwork", action="store_true")
    parser.add_argument("--device", default=DEFAULT_DEVICE)
    parser.add_argument("--bundle-id", default=DEFAULT_BUNDLE_ID)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    settings = load_config(args.config or Path("config.json")) if args.config or not args.scenario_config else {}
    if args.scenario_config:
        settings.update(load_scenario_config(args.scenario_config))
    env = {**os.environ, **{f"DEVICECTL_CHILD_{name}": value for name, value in settings.items()}}
    command = [
        "xcrun",
        "devicectl",
        "device",
        "process",
        "launch",
        "--device",
        args.device,
        "--terminate-existing",
        args.bundle_id,
    ]
    if args.refresh_current_artwork:
        command.append("--refresh-current-artwork")
    result = subprocess.run(command, check=False, env=env)
    if result.returncode == 0:
        print("Seed launch completed. The app reads the supplied configuration into Keychain.")
    else:
        print("Seed launch failed. Unlock the device and retry, or set ARK_API_KEY in the Xcode Run scheme once.")
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
