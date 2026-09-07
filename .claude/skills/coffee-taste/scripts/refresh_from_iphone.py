#!/usr/bin/env python3
"""Safely sync Coffee Journal ratings from iPhone and refresh all profiles.

The phone store is copied read-only. The repository keeps a private backup of
the previous snapshot, atomically installs the new snapshot, rebuilds the
private dataset/profile, exports the aggregate-only App profile, and optionally
refreshes the installed portable skill. No app uninstall or container reset is
performed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path


BUNDLE_ID = "com.dengos.CoffeeJournal"
DEVICE_STORE = "Library/Application Support/CoffeeJournal/store.json"


def run(
    command: list[str], *, cwd: Path, capture: bool = False, attempts: int = 1
) -> subprocess.CompletedProcess[str]:
    result: subprocess.CompletedProcess[str] | None = None
    for attempt in range(attempts):
        result = subprocess.run(command, cwd=cwd, text=True, capture_output=capture)
        if result.returncode == 0:
            return result
        if attempt + 1 < attempts:
            time.sleep(2)
    assert result is not None
    if capture:
        print(result.stdout, end="")
        print(result.stderr, file=sys.stderr, end="")
    raise SystemExit(result.returncode)


def discover_connected_device(repo: Path) -> str:
    uuid = re.compile(r"\b[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\b")
    last_output = ""
    for attempt in range(3):
        result = subprocess.run(
            ["xcrun", "devicectl", "list", "devices"],
            cwd=repo, text=True, capture_output=True,
        )
        last_output = result.stdout + result.stderr
        if result.returncode == 0:
            matches = [uuid.search(line).group(0) for line in result.stdout.splitlines()
                       if "connected" in line.lower() and uuid.search(line)]
            if len(matches) == 1:
                return matches[0]
            if len(matches) > 1:
                raise SystemExit("Multiple connected iPhones found; pass --device explicitly.")
        if attempt < 2:
            time.sleep(2)
    raise SystemExit("Could not identify one connected iPhone. Pass --device explicitly.\n" + last_output)


def validate_store(path: Path) -> dict:
    try:
        store = json.loads(path.read_text())
    except (OSError, json.JSONDecodeError) as error:
        raise SystemExit(f"Invalid copied store: {error}") from error
    for key in ("coffees", "bags", "brewLogs"):
        if not isinstance(store.get(key), list):
            raise SystemExit(f"Invalid copied store: {key} must be an array")
    return store


def rating_delta(old: dict, new: dict) -> dict:
    old_ids = {row.get("id") for row in old.get("brewLogs", [])}
    added = [row for row in new.get("brewLogs", []) if row.get("id") not in old_ids]
    return {
        "added_brew_logs": len(added),
        "added_verdicts": dict(sorted(Counter(row.get("verdict") for row in added).items())),
        "coffees_before": len(old.get("coffees", [])),
        "coffees_after": len(new.get("coffees", [])),
    }


def stage_previous_profile_archive(
    app_resources: Path,
    staged_app: Path,
    temp_dir: Path,
    private_dir: Path,
    previous_skill: Path | None = None,
    candidate_set: Path | None = None,
) -> tuple[Path, Path] | None:
    current_profile_path = app_resources / "profile-prior.json"
    staged_profile_path = staged_app / "profile-prior.json"
    if not current_profile_path.exists() or current_profile_path.read_bytes() == staged_profile_path.read_bytes():
        return None
    current_profile = json.loads(current_profile_path.read_text())
    profile_id = current_profile["profile_id"]
    target = private_dir / "profile_archives" / profile_id
    if target.exists():
        archived = target / "profile-prior.json"
        if not archived.exists() or archived.read_bytes() != current_profile_path.read_bytes():
            raise RuntimeError(f"profile archive collision for {profile_id}")
        return None
    staged = temp_dir / f"profile-archive-{profile_id}"
    staged.mkdir()
    for name in ("profile-prior.json", "profile-parity-fixtures.json", "manifest.json"):
        source = app_resources / name
        if source.exists():
            shutil.copy2(source, staged / name)
    if previous_skill is not None:
        previous_skill_profile = previous_skill / "profile-prior.json"
        previous_scorer = previous_skill / "scripts" / "rank_candidates.py"
        if not previous_skill_profile.is_file() or not previous_scorer.is_file():
            raise RuntimeError("previous portable skill is incomplete; cannot archive its scorer")
        if json.loads(previous_skill_profile.read_text())["profile_id"] != profile_id:
            raise RuntimeError("previous App and portable skill profile identities differ")
        shutil.copy2(previous_scorer, staged / "rank_candidates.py")
    if candidate_set is not None:
        shutil.copy2(candidate_set, staged / "frozen-candidates.json")
    (staged / "archive-metadata.json").write_text(json.dumps({
        "profile_id": profile_id,
        "scorer_version": current_profile["scorer_version"],
        "rated_observations": current_profile["evidence_base"]["rated_observations"],
        "archived_at": datetime.now(timezone.utc).isoformat(),
    }, ensure_ascii=False, indent=2) + "\n")
    return staged, target


def _rank_with_skill(skill: Path, candidate_set: Path, *, cwd: Path) -> dict:
    result = run([
        sys.executable, str(skill / "scripts" / "rank_candidates.py"),
        "--profile", str(skill / "profile-prior.json"),
        "--candidates", str(candidate_set),
    ], cwd=cwd, capture=True)
    return json.loads(result.stdout)


def stage_profile_score_diff(
    previous_skill: Path,
    staged_skill: Path,
    candidate_set: Path,
    temp_dir: Path,
    private_dir: Path,
    increment: dict,
) -> tuple[Path, Path] | None:
    old_profile = json.loads((previous_skill / "profile-prior.json").read_text())
    new_profile = json.loads((staged_skill / "profile-prior.json").read_text())
    if old_profile["profile_id"] == new_profile["profile_id"]:
        return None
    old_result = _rank_with_skill(previous_skill, candidate_set, cwd=candidate_set.parent)
    new_result = _rank_with_skill(staged_skill, candidate_set, cwd=candidate_set.parent)

    def rows(result: dict) -> dict[str, dict]:
        ranking = result["ranking"]
        ranks: dict[str, int] = {}
        preceding_fit = None
        displayed_rank = 0
        for index, row in enumerate(ranking, 1):
            fit = row["fit_score"]
            if fit != preceding_fit:
                displayed_rank = index
                preceding_fit = fit
            ranks[row["candidate_id"]] = displayed_rank
        return {
            row["candidate_id"]: {
                "eligible": True,
                "rank": ranks[row["candidate_id"]],
                "fit": row["fit_score"],
                "novelty": row["novelty_score"],
            }
            for row in ranking
        } | {
            row["candidate_id"]: {
                "eligible": False, "rank": None, "fit": None, "novelty": None,
                "exclusion_reason": row["reason"],
            }
            for row in result["excluded"]
        }

    old_rows, new_rows = rows(old_result), rows(new_result)
    changes = []
    for candidate_id in sorted(set(old_rows) | set(new_rows)):
        old, new = old_rows.get(candidate_id), new_rows.get(candidate_id)
        changes.append({
            "candidate_id": candidate_id,
            "old": old,
            "new": new,
            "changed": old != new,
        })
    payload = {
        "schema_version": 1,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "candidate_set": str(candidate_set),
        "candidate_set_sha256": digest(candidate_set),
        "increment": increment,
        "old_profile_id": old_profile["profile_id"],
        "old_scorer_version": old_profile["scorer_version"],
        "new_profile_id": new_profile["profile_id"],
        "new_scorer_version": new_profile["scorer_version"],
        "old_recommendations": {
            "top_fit_candidates": old_result["top_fit_candidates"],
            "frontier_pick": old_result["frontier_pick"],
        },
        "new_recommendations": {
            "top_fit_candidates": new_result["top_fit_candidates"],
            "frontier_pick": new_result["frontier_pick"],
            "reasons": new_result["recommendation_reasons"],
        },
        "changes": changes,
        "assessment_status": (
            "pending_reasoned_review" if any(row["changed"] for row in changes)
            else "no_change"
        ),
        "review_requirement": (
            "Explain every material movement from the recorded increment or an "
            "intentional scorer/lexicon change before release."
        ),
    }
    name = f"{old_profile['profile_id']}-to-{new_profile['profile_id']}.json"
    staged = temp_dir / name
    staged.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n")
    return staged, private_dir / "profile_score_diffs" / name


def find_repo(value: Path | None) -> Path:
    candidates = [value.resolve()] if value else [Path.cwd().resolve(), *Path.cwd().resolve().parents]
    for candidate in candidates:
        if (candidate / "Package.swift").exists() and (candidate / "scripts" / "export_app_taste_profile.py").exists():
            return candidate
    raise SystemExit("Could not find coffee-taste-journal; pass --repo PATH.")


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _remove_exact(path: Path) -> None:
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path)
    elif path.exists() or path.is_symlink():
        path.unlink()


def _fsync_directory(path: Path) -> None:
    descriptor = os.open(path, os.O_RDONLY)
    try:
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


def _fsync_tree(path: Path) -> None:
    if path.is_file():
        with path.open("rb") as handle:
            os.fsync(handle.fileno())
        return
    for child in path.rglob("*"):
        if child.is_file():
            with child.open("rb") as handle:
                os.fsync(handle.fileno())
    for directory in sorted(
        (item for item in path.rglob("*") if item.is_dir()),
        key=lambda item: len(item.parts),
        reverse=True,
    ):
        _fsync_directory(directory)
    _fsync_directory(path)


def _durable_write_json(path: Path, payload: dict) -> None:
    temporary = path.with_name(f".{path.name}.writing-{uuid.uuid4().hex}")
    with temporary.open("w") as handle:
        json.dump(payload, handle, indent=2)
        handle.write("\n")
        handle.flush()
        os.fsync(handle.fileno())
    temporary.replace(path)
    _fsync_directory(path.parent)


def _durable_unlink(path: Path) -> None:
    path.unlink()
    _fsync_directory(path.parent)


def recover_publication(journal: Path) -> None:
    """Resolve an interrupted publication to an entirely old or new generation."""
    if not journal.exists():
        return
    payload = json.loads(journal.read_text())
    committed = payload.get("phase") == "committed"
    for row in reversed(payload["entries"]):
        target = Path(row["target"])
        previous = Path(row["previous"])
        incoming = Path(row["incoming"])
        if committed:
            # Every target was switched before the committed marker became
            # durable. Finish cleanup; never roll a subset back.
            _remove_exact(incoming)
            _remove_exact(previous)
        else:
            if previous.exists():
                _remove_exact(target)
                previous.replace(target)
            elif not row["had_target"] and not incoming.exists():
                _remove_exact(target)
            _remove_exact(incoming)
            _remove_exact(previous)
        _fsync_directory(target.parent)
    _durable_unlink(journal)


def publish_generation(
    staged_targets: list[tuple[Path, Path]],
    *,
    journal: Path,
    fail_after_swap: int | None = None,
) -> None:
    """Publish complete trees/files with stale removal and crash recovery.

    All incoming artifacts are materialized before a transaction journal is
    committed. Each live-path switch is an atomic rename. If termination lands
    between switches, the next invocation sees the journal and restores the
    complete previous generation.
    """
    recover_publication(journal)
    transaction = uuid.uuid4().hex
    entries = []
    for staged, target in staged_targets:
        target.parent.mkdir(parents=True, exist_ok=True)
        incoming = target.parent / f".{target.name}.incoming-{transaction}"
        previous = target.parent / f".{target.name}.previous-{transaction}"
        _remove_exact(incoming)
        if staged.is_dir():
            shutil.copytree(staged, incoming)
        else:
            shutil.copy2(staged, incoming)
        _fsync_tree(incoming)
        _fsync_directory(target.parent)
        entries.append({
            "target": str(target),
            "incoming": str(incoming),
            "previous": str(previous),
            "had_target": target.exists(),
        })
    journal.parent.mkdir(parents=True, exist_ok=True)
    journal_payload = {"schema_version": 2, "phase": "switching", "entries": entries}
    _durable_write_json(journal, journal_payload)
    try:
        for index, row in enumerate(entries, 1):
            target = Path(row["target"])
            previous = Path(row["previous"])
            incoming = Path(row["incoming"])
            if target.exists():
                target.replace(previous)
            incoming.replace(target)
            _fsync_directory(target.parent)
            if fail_after_swap == index:
                raise RuntimeError(f"injected publication failure after swap {index}")
        journal_payload["phase"] = "committed"
        _durable_write_json(journal, journal_payload)
        for row in entries:
            previous = Path(row["previous"])
            if previous.exists() or previous.is_symlink():
                _remove_exact(previous)
                _fsync_directory(previous.parent)
        _durable_unlink(journal)
    except BaseException:
        recover_publication(journal)
        raise


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, help="coffee-taste-journal repository root")
    parser.add_argument("--device", help="CoreDevice identifier; auto-detected when omitted")
    parser.add_argument("--bundle-id", default=BUNDLE_ID)
    parser.add_argument("--skip-tests", action="store_true")
    parser.add_argument("--dry-run", action="store_true", help="Copy and report only; do not update files")
    parser.add_argument("--publish-skill", type=Path, help="portable gos-coffee-taste output directory")
    parser.add_argument("--previous-skill", type=Path, help="installed portable skill to archive/evaluate")
    parser.add_argument("--candidate-set", type=Path, help="frozen candidate set used for old/new evaluation")
    args = parser.parse_args()

    repo = find_repo(args.repo)
    device = args.device or discover_connected_device(repo)
    private_dir = repo / "private" / "coffee_taste"
    publication_journal = private_dir / ".refresh-publication-transaction.json"
    recover_publication(publication_journal)
    current_store = private_dir / "app_store.json"
    old = validate_store(current_store) if current_store.exists() else {"coffees": [], "bags": [], "brewLogs": []}

    with tempfile.TemporaryDirectory(prefix="coffee-iphone-sync-") as temp_dir_value:
        temp_dir = Path(temp_dir_value)
        incoming = temp_dir / "store.json"
        run([
            "xcrun", "devicectl", "device", "copy", "from",
            "--device", device,
            "--domain-type", "appDataContainer",
            "--domain-identifier", args.bundle_id,
            "--source", DEVICE_STORE,
            "--destination", str(incoming),
        ], cwd=repo, attempts=3)
        new = validate_store(incoming)
        delta = rating_delta(old, new)
        if args.dry_run:
            print(json.dumps({"device": device, "dry_run": True, **delta}, ensure_ascii=False, indent=2))
            return 0

        source_skill_dir = Path(__file__).resolve().parents[1]
        publish = args.publish_skill
        if publish is None and source_skill_dir.name == "gos-coffee-taste":
            publish = source_skill_dir
        publish = publish.resolve() if publish else None
        previous_skill = (args.previous_skill.resolve() if args.previous_skill else publish)
        candidate_set = (args.candidate_set.resolve() if args.candidate_set else
                         repo / "eval/coffee_taste/discover-portable-alignment-2026-09-05.json")
        if not candidate_set.is_file():
            raise RuntimeError(f"frozen candidate set is missing: {candidate_set}")

        app_resources = repo / "Sources/CoffeeJournalApp/Resources/TasteProfile"
        swift_contract = repo / "Sources/CoffeeJournalApp/BeanExplorerGeneratedContract.swift"
        private_dir.mkdir(parents=True, exist_ok=True)
        staged_backup: Path | None = None
        backup_target: Path | None = None
        if current_store.exists() and current_store.read_bytes() != incoming.read_bytes():
            stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
            staged_backup = temp_dir / f"app_store-{stamp}.json"
            backup_target = private_dir / "sync_backups" / staged_backup.name
            shutil.copy2(current_store, staged_backup)

        staged_private = temp_dir / "private-output"
        staged_private.mkdir()
        staged_store = staged_private / "app_store.json"
        shutil.copy2(incoming, staged_store)
        refresh = [
            sys.executable,
            str(repo / ".claude/skills/coffee-taste/scripts/refresh_profile.py"),
            "--store", str(staged_store),
            "--output-dir", str(staged_private),
        ]
        if args.skip_tests:
            refresh.append("--skip-tests")
        run(refresh, cwd=repo)

        staged_dataset = staged_private / "dataset.json"
        staged_app = temp_dir / "app-profile"
        staged_swift = temp_dir / "BeanExplorerGeneratedContract.swift"
        run([
            sys.executable, str(repo / "scripts/export_app_taste_profile.py"),
            "--dataset", str(staged_dataset),
            "--out", str(staged_app), "--swift-contract", str(staged_swift),
        ], cwd=repo)
        staged_skill = temp_dir / "gos-coffee-taste"
        run([
            sys.executable,
            str(repo / ".claude/skills/coffee-taste/scripts/export_portable_skill.py"),
            "--dataset", str(staged_dataset), "--out", str(staged_skill),
        ], cwd=repo)
        if (staged_skill / "profile-prior.json").read_bytes() != (staged_app / "profile-prior.json").read_bytes():
            raise RuntimeError("Staged App and skill profiles differ")

        profile_changed = (
            (app_resources / "profile-prior.json").is_file()
            and (app_resources / "profile-prior.json").read_bytes()
            != (staged_app / "profile-prior.json").read_bytes()
        )
        if profile_changed and previous_skill is None:
            raise RuntimeError(
                "profile changed but no previous portable skill is available; "
                "pass --previous-skill so the old scorer can be reproduced"
            )

        profile_archive = stage_previous_profile_archive(
            app_resources, staged_app, temp_dir, private_dir,
            previous_skill=previous_skill if profile_changed else None,
            candidate_set=candidate_set if profile_changed else None,
        )
        score_diff = (
            stage_profile_score_diff(
                previous_skill, staged_skill, candidate_set, temp_dir, private_dir, delta,
            ) if profile_changed and previous_skill is not None else None
        )

        publications = [
            (staged_store, current_store),
            (staged_dataset, private_dir / "dataset.json"),
            (staged_private / "current_profile.json", private_dir / "current_profile.json"),
            (staged_private / "current_profile_flomo_only.md", private_dir / "current_profile_flomo_only.md"),
            (staged_app, app_resources),
            (staged_swift, swift_contract),
        ]
        if staged_backup is not None and backup_target is not None:
            publications.append((staged_backup, backup_target))
        if profile_archive is not None:
            publications.append(profile_archive)
        if score_diff is not None:
            publications.append(score_diff)
        if publish:
            publications.append((staged_skill, publish))
        injected = os.environ.get("COFFEE_REFRESH_FAIL_AFTER_SWAP")
        publish_generation(
            publications,
            journal=publication_journal,
            fail_after_swap=int(injected) if injected else None,
        )

        expected_profile_hash = digest(staged_app / "profile-prior.json")
        if digest(app_resources / "profile-prior.json") != expected_profile_hash:
            raise RuntimeError("Post-install App profile hash mismatch")
        if publish and digest(publish / "profile-prior.json") != expected_profile_hash:
            raise RuntimeError("Post-install skill profile hash mismatch")

    profile_path = repo / "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json"
    profile = json.loads(profile_path.read_text())
    print(json.dumps({
        "device": device,
        **delta,
        "rated_observations": profile["evidence_base"]["rated_observations"],
        "profile_id": profile["profile_id"],
        "scorer_version": profile["scorer_version"],
        "profile_sha256": digest(profile_path),
        "score_diff": str(score_diff[1]) if score_diff else None,
        "score_diff_assessment": "pending_reasoned_review" if score_diff else "no_change",
        "published_skill": str(publish) if publish else None,
    }, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
