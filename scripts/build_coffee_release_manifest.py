#!/usr/bin/env python3
"""Freeze the exact reviewed coffee release subject and optional evidence manifest."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

from install_reviewed_coffee_release import (
    signature_verification_results,
    signing_metadata,
)


ROOT = Path(__file__).resolve().parents[1]
SCOPE = "release corrected bean extraction and strict identity merging, guarded bag deletion, optional Discover identity fields, the reviewed bilingual flavor lexicon, and the 2026-09-18 reviewed seller-card aliases while preserving deterministic offline scoring"
REPO_FILES = [
    "AGENTS.md",
    ".claude/skills/coffee-taste/SKILL.md",
    ".claude/skills/coffee-taste/scripts/export_portable_skill.py",
    ".claude/skills/coffee-taste/scripts/inspect_app_export.py",
    ".claude/skills/coffee-taste/scripts/recommend.py",
    ".claude/skills/coffee-taste/scripts/refresh_from_iphone.py",
    ".claude/skills/coffee-taste/scripts/refresh_profile.py",
    ".claude/skills/coffee-taste/references/prestige-regions-estates.md",
    ".claude/skills/coffee-taste/references/data-schemas.md",
    "CoffeeTasteJournal.xcodeproj/project.pbxproj",
    "Sources/CoffeeJournalApp/BagPhotoScanner.swift",
    "Sources/CoffeeJournalApp/BeanExplorerGeneratedContract.swift",
    "Sources/CoffeeJournalApp/BeanExplorerPersistence.swift",
    "Sources/CoffeeJournalApp/BeanExplorerProfileResource.swift",
    "Sources/CoffeeJournalApp/BeanExplorerView.swift",
    "Sources/CoffeeJournalApp/CoffeeDescriptorNormalizer.swift",
    "Sources/CoffeeJournalApp/CoffeeJournalApp.swift",
    "Sources/CoffeeJournalApp/DiscoverScanLog.swift",
    "Sources/CoffeeJournalApp/Resources/TasteProfile/manifest.json",
    "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-canonical.json",
    "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-parity-fixtures.json",
    "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json",
    "Sources/CoffeeJournalCore/BeanExplorerExtraction.swift",
    "Sources/CoffeeJournalCore/BeanExplorerExtractionContract.swift",
    "Sources/CoffeeJournalCore/BeanExplorerScoring.swift",
    "Sources/CoffeeJournalCore/BeanExplorerSession.swift",
    "Tests/CoffeeJournalAppTests/BagPhotoScannerTests.swift",
    "Tests/CoffeeJournalAppTests/BeanExplorerProfileResourceTests.swift",
    "Tests/CoffeeJournalCoreTests/BeanExplorerScoringTests.swift",
    "Tests/CoffeeJournalCoreTests/BeanExplorerSessionTests.swift",
    "Tests/test_coffee_taste_pipeline.py",
    "Tests/test_flavor_lexicon.py",
    "eval/coffee_taste/common-flavor-coverage-v1.json",
    "scripts/check_flavor_coverage.py",
    "Tests/test_history_identity_contract.py",
    "Tests/test_portable_coffee_rank.py",
    "Tests/test_release_manifest.py",
    "eval/coffee_taste/discover-portable-alignment-2026-09-05.json",
    "eval/coffee_taste/discover-candidates-2026-09-05.json",
    "eval/coffee_taste/agrovoc-fruit-candidates-2026-09-11.json",
    "eval/coffee_taste/profile-archives/0baa7bac874e6da3365bdf9778dd760e154f34bf42b2089b5b2ac291c8f9c54d.json",
    "eval/coffee_taste/profile-archives/ae53989847959cd6f6f7155f9e7901bde16b2de479e120ff0c55143b4bb4ab2d.json",
    "eval/coffee_taste/profile-archives/c72766fea2e3b3cc32ef9d2f9b29b41aab789344ab376fb3ef7d37d332f276b0.json",
    "eval/coffee_taste/profile-archives/d760af324aaf9a661442b947f08ed0006192f00c2fea2ed84815e63de7db06e9.json",
    "eval/coffee_taste/profile-archives/3b37be56c7daaf5589230d40ac6de1a2a05166eb7b953e6e01f4595bd29d53fe.json",
    "eval/coffee_taste/profile-archives/c7cea6a0fe270c53c4a4ba00b42a794c2f4117db0515d5a3260cedd4d18cb667.json",
    "eval/coffee_taste/profile-score-diff-ae539898-to-c72766fe.md",
    "eval/coffee_taste/profile-score-diff-c72766fe-to-138452b4.md",
    "eval/coffee_taste/profile-score-diff-d760af32-to-3b37be56.json",
    "eval/coffee_taste/profile-score-diff-3b37be56-to-c7cea6a0.json",
    "eval/coffee_taste/profile-score-diff-c7cea6a0-to-c194d7af.json",
    "scripts/audit_coffee_release_privacy.py",
    "scripts/build_coffee_release_manifest.py",
    "scripts/build_coffee_taste_dataset.py",
    "scripts/coffee_flavor_lexicon.py",
    "scripts/crawl_flavor_lexicon_candidates.py",
    "scripts/evaluate_coffee_taste_prompts.py",
    "scripts/evaluate_discover_portable_alignment.py",
    "scripts/export_app_taste_profile.py",
    "scripts/install_reviewed_coffee_release.py",
    "scripts/portable_coffee_rank.py",
    "scripts/record_coffee_release_tests.py",
]
REPO_FILES = sorted(set(REPO_FILES + [
    path.relative_to(ROOT).as_posix()
    for path in (ROOT / "Sources").rglob("*") if path.is_file()
]))


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def tree_hashes(root: Path) -> dict[str, str]:
    return {
        path.relative_to(root).as_posix(): digest(path)
        for path in sorted(root.rglob("*")) if path.is_file() and not path.is_symlink()
    }


def write_json(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skill", type=Path, required=True)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--subject-out", type=Path, required=True)
    parser.add_argument("--release-out", type=Path)
    parser.add_argument(
        "--private-dataset", type=Path,
        default=ROOT / "private/coffee_taste/dataset.json",
    )
    parser.add_argument("--evidence", type=Path, action="append", default=[])
    args = parser.parse_args()

    profile = json.loads((args.skill / "profile-prior.json").read_text())
    signing = signing_metadata(args.app)
    bundled_profile_manifest = json.loads((args.app / "manifest.json").read_text())
    signing["release_source_identity"] = bundled_profile_manifest["release_source_identity"]
    signing["verification_results"] = signature_verification_results(args.app)
    if any(row["exit_code"] != 0 for row in signing["verification_results"]):
        raise SystemExit("nested App signature verification failed")
    private_dataset = json.loads(args.private_dataset.read_text())
    dataset_relative = args.private_dataset.resolve().relative_to(ROOT.resolve()).as_posix()
    subject = {
        "schema_version": 1,
        "scope": SCOPE,
        "profile_id": profile["profile_id"],
        "scorer_version": profile["scorer_version"],
        "private_dataset_commitment": {
            "path": dataset_relative,
            "sha256": digest(args.private_dataset),
            "schema_version": private_dataset.get("schema_version"),
            "generated_at": private_dataset.get("generated_at"),
            "observation_count": len(private_dataset.get("observations", [])),
            "entity_count": len(private_dataset.get("entities", [])),
        },
        "signing": signing,
        "repo_files": {relative: digest(ROOT / relative) for relative in REPO_FILES},
        "skill_files": tree_hashes(args.skill),
        "app_files": tree_hashes(args.app),
    }
    write_json(args.subject_out, subject)

    if args.release_out:
        release = dict(subject)
        release["subject_manifest"] = {
            "path": args.subject_out.resolve().relative_to(ROOT.resolve()).as_posix(),
            "sha256": digest(args.subject_out),
        }
        release["evidence_files"] = {
            path.resolve().relative_to(ROOT.resolve()).as_posix(): digest(path)
            for path in args.evidence
        }
        write_json(args.release_out, release)
    print(json.dumps({
        "subject": str(args.subject_out),
        "release": str(args.release_out) if args.release_out else None,
        "profile_id": profile["profile_id"],
    }))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
