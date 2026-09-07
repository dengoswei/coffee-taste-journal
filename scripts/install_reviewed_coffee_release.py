#!/usr/bin/env python3
"""Verify and install one independently reviewed coffee release manifest."""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import plistlib
import secrets
import subprocess
import tempfile
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BUNDLE_ID = "com.dengos.CoffeeJournal"
DEVICE_STORE = "Library/Application Support/CoffeeJournal/store.json"
DEVICE_RELEASE_IDENTITY = "tmp/release-identity.json"
DEVICE_RELEASE_CHALLENGE = "tmp/release-challenge.json"
INSTALL_PHASE_FAILURE_ENV = "COFFEE_INSTALL_FAIL_AFTER_PHASE"
INSTALL_EFFECT_FAILURE_ENV = "COFFEE_INSTALL_FAIL_AFTER_EFFECT"


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_group(base: Path, expected: dict[str, str], *, exhaustive: bool = False) -> None:
    if exhaustive:
        symlinks = [path for path in base.rglob("*") if path.is_symlink()]
        if symlinks:
            raise SystemExit(f"release tree contains symlink: {symlinks[0]}")
        actual = {
            path.relative_to(base).as_posix()
            for path in base.rglob("*") if path.is_file()
        }
        if actual != set(expected):
            missing = sorted(set(expected) - actual)
            extras = sorted(actual - set(expected))
            raise SystemExit(f"release tree mismatch: missing={missing}, extras={extras}")
    for relative, expected_hash in expected.items():
        path = base / relative
        if not path.is_file() or digest(path) != expected_hash:
            raise SystemExit(f"release hash mismatch: {path}")


def run(command: list[str]) -> None:
    subprocess.run(command, cwd=ROOT, check=True)


def copy_phone_path(device: str, source: str, destination: Path) -> None:
    run([
        "xcrun", "devicectl", "device", "copy", "from",
        "--device", device,
        "--domain-type", "appDataContainer",
        "--domain-identifier", BUNDLE_ID,
        "--source", source,
        "--destination", str(destination),
    ])


def copy_phone_store(device: str, destination: Path) -> None:
    copy_phone_path(device, DEVICE_STORE, destination)


def copy_to_phone(device: str, source: Path, destination: str) -> None:
    run([
        "xcrun", "devicectl", "device", "copy", "to",
        "--device", device,
        "--domain-type", "appDataContainer",
        "--domain-identifier", BUNDLE_ID,
        "--source", str(source),
        "--destination", destination,
    ])


def terminate_app(device: str) -> None:
    """Stop the App before reading or restoring its mutable store."""
    with tempfile.TemporaryDirectory(prefix="coffee-device-processes-") as directory:
        output = Path(directory) / "processes.json"
        subprocess.run([
            "xcrun", "devicectl", "device", "info", "processes",
            "--device", device, "--json-output", str(output), "--quiet",
        ], cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        processes = json.loads(output.read_text())["result"]["runningProcesses"]
    app_marker = "/Coffee%20Journal.app/Coffee%20Journal"
    for process in processes:
        if app_marker not in str(process.get("executable", "")):
            continue
        subprocess.run([
            "xcrun", "devicectl", "device", "process", "terminate",
            "--device", device, "--pid", str(process["processIdentifier"]),
        ], cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)


def require_valid_store(path: Path, expected_hash: str) -> None:
    if not path.is_file() or digest(path) != expected_hash:
        raise SystemExit("local phone-store snapshot hash does not match transaction")
    try:
        payload = json.loads(path.read_text())
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as error:
        raise SystemExit("local phone-store snapshot is unreadable") from error
    if not isinstance(payload, dict):
        raise SystemExit("local phone-store snapshot is not a JSON object")


def durable_install_phase(refresh, transaction_path: Path, transaction: dict, phase: str) -> None:
    transaction["phase"] = phase
    refresh._durable_write_json(transaction_path, transaction)
    if os.environ.get(INSTALL_PHASE_FAILURE_ENV) == phase:
        raise RuntimeError(f"injected interruption after durable phase: {phase}")


def install_effect_checkpoint(effect: str) -> None:
    if os.environ.get(INSTALL_EFFECT_FAILURE_ENV) == effect:
        raise RuntimeError(f"injected interruption after external effect: {effect}")


def signing_metadata(app: Path) -> dict:
    info = plistlib.loads((app / "Info.plist").read_bytes())
    identity = subprocess.run(
        ["codesign", "-d", "--verbose=4", str(app)],
        cwd=ROOT, text=True, capture_output=True, check=True,
    )
    identity_text = identity.stdout + identity.stderr
    fields = {}
    for line in identity_text.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            fields[key] = value
    entitlements = subprocess.run(
        ["codesign", "-d", "--entitlements", ":-", str(app)],
        cwd=ROOT, capture_output=True, check=True,
    )
    provision = subprocess.run(
        ["security", "cms", "-D", "-i", str(app / "embedded.mobileprovision")],
        cwd=ROOT, capture_output=True, check=True,
    )
    provision_data = plistlib.loads(provision.stdout)
    return {
        "bundle_id": info["CFBundleIdentifier"],
        "bundle_version": info["CFBundleVersion"],
        "short_version": info["CFBundleShortVersionString"],
        "team_id": fields.get("TeamIdentifier"),
        "entitlements": plistlib.loads(entitlements.stdout),
        "provisioning_uuid": provision_data["UUID"],
        "provisioning_name": provision_data["Name"],
        "provisioning_team_id": provision_data["TeamIdentifier"][0],
    }


CODE_OBJECTS = [
    ".", "Coffee Journal", "Coffee Journal.debug.dylib", "__preview.dylib",
    "Frameworks/CoffeeJournalCore.framework",
    "Frameworks/CoffeeJournalCore.framework/CoffeeJournalCore",
]


def signature_verification_results(app: Path) -> list[dict]:
    rows = []
    for relative in CODE_OBJECTS:
        path = app if relative == "." else app / relative
        result = subprocess.run(
            ["codesign", "--verify", "--strict", "--verbose=4", str(path)],
            cwd=ROOT, text=True, capture_output=True,
        )
        rows.append({
            "path": relative,
            "exit_code": result.returncode,
            "output": (result.stdout + result.stderr).replace(str(app), "<APP>"),
        })
    return rows


def verify_development_signature(app: Path, expected: dict) -> None:
    results = signature_verification_results(app)
    failures = [row for row in results if row["exit_code"] != 0]
    if failures:
        raise SystemExit(f"App signature verification failed: {failures}")
    if results != expected.get("verification_results"):
        raise SystemExit("Exact nested signature results do not match release manifest")
    metadata_expected = {
        key: value for key, value in expected.items()
        if key not in {"verification_results", "release_source_identity"}
    }
    if signing_metadata(app) != metadata_expected:
        raise SystemExit("Development signing metadata does not match release manifest")


def verify_installed_identity(device: str, expected: dict) -> None:
    with tempfile.TemporaryDirectory(prefix="coffee-installed-identity-") as directory:
        output = Path(directory) / "apps.json"
        run([
            "xcrun", "devicectl", "device", "info", "apps", "--device", device,
            "--bundle-id", expected["bundle_id"], "--json-output", str(output),
        ])
        apps = json.loads(output.read_text())["result"]["apps"]
    if len(apps) != 1:
        raise SystemExit("installed App identity is missing or ambiguous")
    installed = apps[0]
    if (
        installed.get("bundleIdentifier") != expected["bundle_id"]
        or installed.get("bundleVersion") != expected["bundle_version"]
        or installed.get("version") != expected["short_version"]
    ):
        raise SystemExit("installed App identity does not match release manifest")
    nonce = secrets.token_hex(32)
    expected_receipt = {
        "nonce": nonce,
        "release_source_identity": expected["release_source_identity"],
    }
    with tempfile.TemporaryDirectory(prefix="coffee-installed-release-identity-") as directory:
        root = Path(directory)
        challenge_path = root / "release-challenge.json"
        challenge_path.write_text(json.dumps({"nonce": nonce}))
        # A running App does not execute its launch-time receipt hook again.
        # Force a fresh process for every nonce so a preceding successful
        # identity check cannot be mistaken for the current challenge.
        terminate_app(device)
        copy_to_phone(device, challenge_path, DEVICE_RELEASE_CHALLENGE)
        run([
            "xcrun", "devicectl", "device", "process", "launch",
            "--device", device, "--terminate-existing", BUNDLE_ID,
        ])
        identity = None
        for attempt in range(5):
            identity_path = root / f"release-identity-{attempt}.json"
            try:
                copy_phone_path(device, DEVICE_RELEASE_IDENTITY, identity_path)
                identity = json.loads(identity_path.read_text())
            except (OSError, json.JSONDecodeError, subprocess.CalledProcessError):
                identity = None
            if identity == expected_receipt:
                break
            time.sleep(0.2)
    if identity != expected_receipt:
        raise SystemExit("fresh installed App challenge receipt does not match release manifest")


def preserve_phone_store(device: str, before_store: Path, expected_hash: str) -> str:
    require_valid_store(before_store, expected_hash)
    terminate_app(device)
    with tempfile.TemporaryDirectory(prefix="coffee-phone-store-boundary-") as directory:
        current = Path(directory) / "current.json"
        current_valid = False
        try:
            copy_phone_store(device, current)
            require_valid_store(current, expected_hash)
            current_valid = True
        except (SystemExit, OSError, UnicodeDecodeError, json.JSONDecodeError,
                subprocess.CalledProcessError):
            current_valid = False
        if not current_valid:
            # The source snapshot was authenticated above. Keep the App stopped
            # across restore and readback so it cannot race the repair.
            copy_to_phone(device, before_store, DEVICE_STORE)
            restored = Path(directory) / "restored.json"
            copy_phone_store(device, restored)
            require_valid_store(restored, expected_hash)
        return expected_hash


def load_refresh_module():
    path = ROOT / ".claude/skills/coffee-taste/scripts/refresh_from_iphone.py"
    spec = importlib.util.spec_from_file_location("reviewed_refresh", path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def require_gate_manifest_binding(
    gate_path: Path, manifest_path: Path, *, root: Path = ROOT
) -> None:
    gate = json.loads(gate_path.read_text())
    preregistration = Path(gate["preregistration"])
    prereg = json.loads(preregistration.read_text())
    relative = manifest_path.resolve().relative_to(root.resolve()).as_posix()
    expected = {row["path"]: row["sha256"] for row in prereg["inputs"]}
    if expected.get(relative) != digest(manifest_path):
        raise SystemExit("approval gate is not bound to this exact release manifest")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--skill-stage", type=Path, required=True)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--install", action="store_true")
    parser.add_argument("--gate", type=Path)
    parser.add_argument("--device")
    parser.add_argument("--skill-destination", type=Path)
    args = parser.parse_args()

    manifest = json.loads(args.manifest.read_text())
    if manifest.get("schema_version") != 1:
        raise SystemExit("unsupported release manifest")
    verify_group(ROOT, manifest["repo_files"])
    subject_entry = manifest.get("subject_manifest")
    if subject_entry:
        subject_path = ROOT / subject_entry["path"]
        if digest(subject_path) != subject_entry["sha256"]:
            raise SystemExit("release subject manifest hash mismatch")
        subject = json.loads(subject_path.read_text())
        for key in (
            "scope", "profile_id", "scorer_version", "signing", "repo_files",
            "skill_files", "app_files", "private_dataset_commitment",
        ):
            if manifest[key] != subject[key]:
                raise SystemExit(f"release manifest differs from frozen subject: {key}")
    verify_group(ROOT, manifest.get("evidence_files", {}))
    verify_group(args.skill_stage, manifest["skill_files"], exhaustive=True)
    verify_group(args.app, manifest["app_files"], exhaustive=True)
    profile = json.loads((args.skill_stage / "profile-prior.json").read_text())
    if profile["profile_id"] != manifest["profile_id"] or profile["scorer_version"] != manifest["scorer_version"]:
        raise SystemExit("profile identity does not match approved manifest")
    commitment = manifest["private_dataset_commitment"]
    committed_dataset = ROOT / commitment["path"]
    if digest(committed_dataset) != commitment["sha256"]:
        raise SystemExit("private dataset differs from the independently reviewed release")

    if not args.install:
        print(json.dumps({"status": "verified", "manifest": str(args.manifest)}))
        return 0
    if not args.device or not args.skill_destination:
        raise SystemExit("--install requires --device and --skill-destination")
    if args.gate:
        require_gate_manifest_binding(args.gate, args.manifest)
        run([
            "python3", "scripts/verify_sol_max_gate.py", str(args.gate),
            "--scope", manifest["scope"],
        ])
    verify_development_signature(args.app, manifest["signing"])

    refresh = load_refresh_module()
    private_dir = ROOT / "private/coffee_taste"
    transaction_path = private_dir / ".reviewed-release-install-transaction.json"
    manifest_hash = digest(args.manifest)
    expected_transaction = {
        "schema_version": 1,
        "manifest_sha256": manifest_hash,
        "device": args.device,
        "app": str(args.app.resolve()),
        "skill_stage": str(args.skill_stage.resolve()),
        "skill_destination": str(args.skill_destination.resolve()),
    }
    if transaction_path.exists():
        transaction = json.loads(transaction_path.read_text())
        if any(transaction.get(key) != value for key, value in expected_transaction.items()):
            raise SystemExit("another reviewed release installation needs recovery")
    else:
        private_dir.mkdir(parents=True, exist_ok=True)
        before = private_dir / f"reviewed-install-before-{manifest_hash[:16]}.json"
        transaction = {
            **expected_transaction,
            "phase": "preparing",
            "before_store": str(before),
        }
        durable_install_phase(refresh, transaction_path, transaction, "preparing")

    if transaction["phase"] == "preparing":
        before = Path(transaction["before_store"])
        if before.exists():
            before.unlink()
        copy_phone_store(args.device, before)
        with before.open("rb") as handle:
            os.fsync(handle.fileno())
        transaction["before_store_sha256"] = digest(before)
        install_effect_checkpoint("snapshot_copied")
        durable_install_phase(refresh, transaction_path, transaction, "prepared")

    phone_store_hash = transaction["before_store_sha256"]
    before_store = Path(transaction["before_store"])
    phone_store_hash = preserve_phone_store(args.device, before_store, phone_store_hash)
    if transaction["phase"] == "prepared":
        refresh.publish_generation(
            [(args.skill_stage, args.skill_destination)],
            journal=private_dir / ".reviewed-skill-install-transaction.json",
        )
        install_effect_checkpoint("skill_published")
        durable_install_phase(refresh, transaction_path, transaction, "skill_installed")
        phone_store_hash = preserve_phone_store(args.device, before_store, phone_store_hash)
    if transaction["phase"] == "skill_installed":
        run(["xcrun", "devicectl", "device", "install", "app", "--device", args.device, str(args.app)])
        install_effect_checkpoint("app_installed")
        durable_install_phase(refresh, transaction_path, transaction, "app_installed")
        phone_store_hash = preserve_phone_store(args.device, before_store, phone_store_hash)
    if transaction["phase"] == "app_installed":
        verify_installed_identity(args.device, manifest["signing"])
        phone_store_hash = preserve_phone_store(args.device, before_store, phone_store_hash)
        install_effect_checkpoint("app_verified")
        durable_install_phase(refresh, transaction_path, transaction, "verified")

    if transaction["phase"] == "verified":
        verify_installed_identity(args.device, manifest["signing"])
        phone_store_hash = preserve_phone_store(args.device, before_store, phone_store_hash)

    verify_group(args.skill_destination, manifest["skill_files"], exhaustive=True)
    refresh._durable_unlink(transaction_path)
    print(json.dumps({
        "status": "installed_and_verified",
        "profile_id": manifest["profile_id"],
        "phone_store_sha256": phone_store_hash,
        "skill_destination": str(args.skill_destination),
    }))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
