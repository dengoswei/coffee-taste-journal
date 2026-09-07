#!/usr/bin/env python3
"""Run release regressions and save their unedited outputs in one JSON artifact."""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import subprocess
import tempfile
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_installer():
    path = ROOT / "scripts/install_reviewed_coffee_release.py"
    spec = importlib.util.spec_from_file_location("release_installer_for_tests", path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_subject(subject_path: Path, skill: Path, app: Path) -> dict:
    installer = load_installer()
    subject = json.loads(subject_path.read_text())
    installer.verify_group(ROOT, subject["repo_files"])
    installer.verify_group(skill, subject["skill_files"], exhaustive=True)
    installer.verify_group(app, subject["app_files"], exhaustive=True)
    return {
        "subject_manifest_sha256": digest(subject_path),
        "repo_file_count": len(subject["repo_files"]),
        "skill_file_count": len(subject["skill_files"]),
        "app_file_count": len(subject["app_files"]),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--subject-manifest", type=Path, required=True)
    parser.add_argument("--skill", type=Path, required=True)
    parser.add_argument("--app", type=Path, required=True)
    args = parser.parse_args()
    before = verify_subject(args.subject_manifest, args.skill, args.app)
    result_bundle = Path(tempfile.mkdtemp(prefix="coffee-release-xcresult-")) / "Tests.xcresult"
    commands = [
        ["python3", "-m", "unittest", "discover", "-s", "Tests", "-p", "test_*.py"],
        ["env", "CLANG_MODULE_CACHE_PATH=/private/tmp/coffee-clang-cache",
         "SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/coffee-clang-cache",
         "/usr/bin/arch", "-arm64", "/usr/bin/swift", "test",
         "--scratch-path", "/private/tmp/coffee-swift-evidence-build"],
        ["xcodebuild", "-quiet", "-project", "CoffeeTasteJournal.xcodeproj",
         "-scheme", "CoffeeJournalApp", "-destination", "platform=iOS Simulator,name=iPhone 17",
         "-derivedDataPath", "/private/tmp/CoffeeTasteReviewedSimulator",
         "-resultBundlePath", str(result_bundle), "test"],
    ]
    rows = []
    for command in commands:
        started = datetime.now(timezone.utc).isoformat()
        result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True)
        row = {
            "command": command,
            "started_at": started,
            "finished_at": datetime.now(timezone.utc).isoformat(),
            "exit_code": result.returncode,
            "stdout": result.stdout,
            "stderr": result.stderr,
        }
        if result.returncode == 0 and command[0] == "xcodebuild":
            summary = subprocess.run([
                "xcrun", "xcresulttool", "get", "test-results", "summary",
                "--path", str(result_bundle),
            ], cwd=ROOT, text=True, capture_output=True, check=True)
            row["test_summary"] = json.loads(summary.stdout)
        rows.append(row)
        if result.returncode != 0:
            break
    after = verify_subject(args.subject_manifest, args.skill, args.app)
    if before != after:
        raise SystemExit("release subject changed during test execution")
    artifact = {
        "schema_version": 2,
        "subject_manifest": str(args.subject_manifest),
        "subject_before": before,
        "subject_after": after,
        "results": rows,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(
        artifact, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
    ) + "\n")
    print(json.dumps({
        "out": str(args.out),
        "commands": len(rows),
        "status": "passed" if len(rows) == len(commands) and all(row["exit_code"] == 0 for row in rows) else "failed",
    }))
    return 0 if len(rows) == len(commands) and all(row["exit_code"] == 0 for row in rows) else 1


if __name__ == "__main__":
    raise SystemExit(main())
