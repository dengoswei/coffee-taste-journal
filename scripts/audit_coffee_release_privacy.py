#!/usr/bin/env python3
"""Audit exact App/skill profile artifacts for private-data leakage."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tempfile
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from install_reviewed_coffee_release import (  # noqa: E402
    signature_verification_results,
    verify_group,
)


from portable_coffee_rank import VARIETY_ALIAS_GROUPS

ALLOWED_ORIGINS = {
    "Bolivia", "Brazil", "Colombia", "Costa Rica", "Ecuador", "El Salvador",
    "Ethiopia", "Guatemala", "Honduras", "Indonesia", "Kenya", "Mexico",
    "Nicaragua", "Panama", "Peru", "Rwanda", "Tanzania", "Uganda", "Yemen",
    "Burundi", "Colombia / Ethiopia",
}
ALLOWED_PROCESSES = {
    "Anaerobic", "Carbonic Maceration", "Honey", "Natural", "Washed",
    "Wet Hulled", "Anaerobic Natural", "Anaerobic Honey", "Anaerobic Washed",
    "Blend", "Semi-washed",
}
ALLOWED_VARIETIES = {group[0] for group in VARIETY_ALIAS_GROUPS}
ALLOWED_ROAST_STYLES = {
    "ultra_light", "light_filter", "omni_light_medium", "expressive_ferment",
}


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


PROFILE_KEYS = {
    "schema_version", "mode", "dataset_generated_at", "scorer_version",
    "privacy", "evidence_base", "statistics", "lexicon", "scoring",
    "profile_id", "lexicon_version",
}
PRIVACY_KEYS = {
    "classification", "contains_raw_observations", "contains_coffee_identities",
    "contains_notes_dates_or_brew_details", "history_adjustment_available",
    "roaster_affinity_available",
}
STATISTICS_KEYS = {
    "global_prior_rating", "category_stats", "origin_stats", "process_stats",
    "variety_stats", "roast_style_stats", "roaster_stats", "top_tier_families",
}
LEXICON_KEYS = {"category_terms", "quality_terms", "matching"}


def require_exact_keys(value: dict, expected: set[str], label: str) -> None:
    if set(value) != expected:
        raise SystemExit(f"{label} schema mismatch: {sorted(set(value) ^ expected)}")


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for child in value.values():
            yield from strings(child)
    elif isinstance(value, list):
        for child in value:
            yield from strings(child)


def scalars(value):
    if isinstance(value, dict):
        for child in value.values():
            yield from scalars(child)
    elif isinstance(value, list):
        for child in value:
            yield from scalars(child)
    else:
        yield value


def scalar_text(value) -> str:
    if isinstance(value, str):
        return value
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def protected_values(dataset: dict) -> list[tuple[str, str]]:
    values: list[tuple[str, str]] = []
    for index, row in enumerate(dataset["observations"]):
        coffee = row.get("coffee") or {}
        identity_parts = []
        for key in ("roaster", "name", "farm", "variety"):
            value = scalar_text(coffee.get(key)).strip()
            values.append((f"observations[{index}].coffee.{key}", value))
            if value and value != "null":
                identity_parts.append(value)
        identity = " :: ".join(identity_parts)
        if identity:
            values.append((f"observations[{index}].coffee_identity", identity))
        for key in ("id", "entity_id", "source_ref", "date", "user_note", "context", "provenance_refs"):
            for scalar in scalars(row.get(key)):
                value = scalar_text(scalar).strip()
                if value != "Fresh cup, note later.":
                    values.append((f"observations[{index}].{key}", value))
    for index, entity in enumerate(dataset.get("entities", [])):
        coffee = entity.get("coffee") or {}
        identity_parts = []
        for key in ("roaster", "name", "farm", "variety"):
            value = scalar_text(coffee.get(key)).strip()
            values.append((f"entities[{index}].coffee.{key}", value))
            if value and value != "null":
                identity_parts.append(value)
        identity = " :: ".join(identity_parts)
        if identity:
            values.append((f"entities[{index}].coffee_identity", identity))
        for key in ("entity_id", "observation_ids"):
            for scalar in scalars(entity.get(key)):
                values.append((f"entities[{index}].{key}", scalar_text(scalar).strip()))
    return sorted(set(values))


def normalized_forms(value: str) -> list[tuple[str, str]]:
    return sorted(set([
        ("raw", value),
        ("nfc", unicodedata.normalize("NFC", value)),
        ("nfkc", unicodedata.normalize("NFKC", value)),
        ("nfkc_casefold", unicodedata.normalize("NFKC", value).casefold()),
    ]))


def encoded_forms(value: str) -> list[tuple[str, bytes]]:
    rows = []
    for normalization, normalized in normalized_forms(value):
        escaped = json.dumps(normalized, ensure_ascii=True)[1:-1]
        rows.extend([
            (f"{normalization}:utf8", normalized.encode("utf-8")),
            (f"{normalization}:utf16le", normalized.encode("utf-16le")),
            (f"{normalization}:utf16be", normalized.encode("utf-16be")),
            (f"{normalization}:json_escaped_utf8", escaped.encode("utf-8")),
        ])
    return sorted(set(rows))


def subject_snapshot(subject_path: Path, subject: dict, skill: Path, app: Path) -> dict:
    verify_group(ROOT, subject["repo_files"])
    verify_group(skill, subject["skill_files"], exhaustive=True)
    verify_group(app, subject["app_files"], exhaustive=True)
    return {
        "subject_manifest_sha256": sha(subject_path),
        "repo_file_count": len(subject["repo_files"]),
        "skill_file_count": len(subject["skill_files"]),
        "app_file_count": len(subject["app_files"]),
    }


def scalar_paths(value, prefix: str = "$") -> dict[str, list[str]]:
    result: dict[str, list[str]] = {}
    if isinstance(value, dict):
        for key, child in value.items():
            for text, paths in scalar_paths(child, f"{prefix}.{key}").items():
                result.setdefault(text, []).extend(paths)
    elif isinstance(value, list):
        for index, child in enumerate(value):
            for text, paths in scalar_paths(child, f"{prefix}[{index}]").items():
                result.setdefault(text, []).extend(paths)
    else:
        result.setdefault(scalar_text(value), []).append(prefix)
    return result


def adjudicate_collision(
    value: str,
    relative: str,
    profile_scalar_evidence: dict[str, list[str]],
    public_source_evidence: dict[str, list[str]],
) -> dict | None:
    for normalization, normalized in normalized_forms(value):
        if relative in {"profile-prior.json", "profile-canonical.json", "profile-snapshot.md"}:
            if normalized in profile_scalar_evidence:
                return {
                    "kind": "exact_profile_schema_scalar",
                    "normalization": normalization,
                    "profile_paths": profile_scalar_evidence[normalized][:8],
                }
        if normalized in public_source_evidence:
            return {
                "kind": "exact_public_source_value",
                "normalization": normalization,
                "source_paths": public_source_evidence[normalized][:8],
            }
    return None


def contains_encoded_value(content: bytes, encoded: bytes) -> bool:
    if not encoded:
        return False
    if len(encoded) >= 8:
        return encoded in content
    start = 0
    while True:
        index = content.find(encoded, start)
        if index < 0:
            return False
        before = content[index - 1] if index else None
        after_index = index + len(encoded)
        after = content[after_index] if after_index < len(content) else None
        if (before is None or not chr(before).isalnum()) and (after is None or not chr(after).isalnum()):
            return True
        start = index + 1


def protected_field_class(field: str) -> str:
    return re.sub(r"\[\d+\]", "[]", field)


def release_artifact_taxonomy(
    skill_files: dict[str, str], app_files: dict[str, str],
) -> list[tuple[str, str]]:
    return [
        *((f"skill:{path}", path) for path in sorted(skill_files)),
        *((f"app:{path}", path) for path in sorted(app_files)),
    ]


def run_sentinel_injection_tests(
    private_strings: list[tuple[str, str]],
    skill_files: dict[str, str],
    app_files: dict[str, str],
) -> dict:
    field_classes = sorted({protected_field_class(field) for field, _ in private_strings})
    artifacts = release_artifact_taxonomy(skill_files, app_files)
    encodings = [name for name, _ in encoded_forms("sentinel-é-Ｒ")]
    case_count = 0
    with tempfile.TemporaryDirectory(prefix="coffee-privacy-sentinels-") as directory:
        root = Path(directory)
        for field in field_classes:
            value = f"sentinel-{field}-é-Ｒ"
            for artifact_id, relative in artifacts:
                for encoding, encoded in encoded_forms(value):
                    target = root / hashlib.sha256(
                        f"{artifact_id}:{field}:{encoding}".encode()
                    ).hexdigest()
                    target.write_bytes(b"prefix\x00" + encoded + b"\x00suffix")
                    detected = contains_encoded_value(target.read_bytes(), encoded)
                    adjudication = adjudicate_collision(value, relative, {}, {})
                    if not detected or adjudication is not None:
                        raise SystemExit(
                            f"privacy sentinel escaped: field={field}, artifact={artifact_id}, encoding={encoding}"
                        )
                    case_count += 1
    return {
        "status": "passed",
        "field_classes": field_classes,
        "artifact_paths": [artifact_id for artifact_id, _ in artifacts],
        "encodings": encodings,
        "case_count": case_count,
    }


def compact_collision_inventory(rows: list[dict]) -> dict:
    keys = {
        "files": sorted({row["file"] for row in rows}),
        "fields": sorted({row["field"] for row in rows}),
        "encodings": sorted({row["encoding"] for row in rows}),
        "value_sha256": sorted({row["value_sha256"] for row in rows}),
        "adjudications": sorted({
            json.dumps(row["adjudication"], ensure_ascii=False, sort_keys=True,
                       separators=(",", ":"))
            for row in rows
        }),
    }
    indexes = {name: {value: index for index, value in enumerate(values)} for name, values in keys.items()}
    compact_rows = []
    for row in rows:
        adjudication = json.dumps(
            row["adjudication"], ensure_ascii=False, sort_keys=True,
            separators=(",", ":"),
        )
        compact_rows.append([
            indexes["files"][row["file"]],
            indexes["fields"][row["field"]],
            indexes["encodings"][row["encoding"]],
            indexes["value_sha256"][row["value_sha256"]],
            indexes["adjudications"][adjudication],
            row["encoded_length"],
        ])
    return {**keys, "rows": compact_rows}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--private-dataset", type=Path, required=True)
    parser.add_argument("--skill", type=Path, required=True)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--subject-manifest", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    subject = json.loads(args.subject_manifest.read_text())
    subject_before = subject_snapshot(args.subject_manifest, subject, args.skill, args.app)

    dataset = json.loads(args.private_dataset.read_text())
    commitment = subject.get("private_dataset_commitment") or {}
    expected_commitment = {
        "path": args.private_dataset.resolve().relative_to(ROOT.resolve()).as_posix(),
        "sha256": sha(args.private_dataset),
        "schema_version": dataset.get("schema_version"),
        "generated_at": dataset.get("generated_at"),
        "observation_count": len(dataset.get("observations", [])),
        "entity_count": len(dataset.get("entities", [])),
    }
    if commitment != expected_commitment:
        raise SystemExit("private dataset does not match frozen subject commitment")
    profile = json.loads((args.skill / "profile-prior.json").read_text())
    app_profile = json.loads((args.app / "profile-prior.json").read_text())
    if profile != app_profile:
        raise SystemExit("App and skill profiles differ")
    require_exact_keys(profile, PROFILE_KEYS, "portable profile")
    require_exact_keys(profile["privacy"], PRIVACY_KEYS, "portable privacy")
    require_exact_keys(profile["statistics"], STATISTICS_KEYS, "portable statistics")
    require_exact_keys(profile["lexicon"], LEXICON_KEYS, "portable lexicon")
    for label in ("category_stats", "origin_stats", "process_stats", "variety_stats", "roast_style_stats"):
        for row in profile["statistics"][label]:
            require_exact_keys(row, {"feature", "n", "weighted_rating"}, label)
    global_prior = profile["statistics"]["global_prior_rating"]
    if not isinstance(global_prior, (int, float)) or not (0.0 <= float(global_prior) <= 3.0):
        raise SystemExit("portable global_prior_rating out of range")
    for row in profile["statistics"]["top_tier_families"]:
        require_exact_keys(row, {"category", "top_tier_count"}, "top_tier_families")
    privacy = profile["privacy"]
    protected_flags = (
        "contains_raw_observations", "contains_coffee_identities",
        "contains_notes_dates_or_brew_details", "history_adjustment_available",
        "roaster_affinity_available",
    )
    if any(privacy[key] for key in protected_flags):
        raise SystemExit("portable privacy exposure flag is true")
    if profile["statistics"]["roaster_stats"]:
        raise SystemExit("portable profile contains roaster statistics")

    origins = {row["feature"] for row in profile["statistics"]["origin_stats"]}
    processes = {row["feature"] for row in profile["statistics"]["process_stats"]}
    varieties = {row["feature"] for row in profile["statistics"]["variety_stats"]}
    roast_styles = {row["feature"] for row in profile["statistics"]["roast_style_stats"]}
    families = set(profile["lexicon"]["category_terms"])
    category_features = {row["feature"] for row in profile["statistics"]["category_stats"]}
    if not origins.issubset(ALLOWED_ORIGINS):
        raise SystemExit(f"non-allowlisted aggregate origin: {sorted(origins - ALLOWED_ORIGINS)}")
    if not processes.issubset(ALLOWED_PROCESSES):
        raise SystemExit(f"non-allowlisted aggregate process: {sorted(processes - ALLOWED_PROCESSES)}")
    if not varieties.issubset(ALLOWED_VARIETIES):
        raise SystemExit(f"non-allowlisted aggregate variety: {sorted(varieties - ALLOWED_VARIETIES)}")
    if not roast_styles.issubset(ALLOWED_ROAST_STYLES):
        raise SystemExit(f"non-allowlisted aggregate roast style: {sorted(roast_styles - ALLOWED_ROAST_STYLES)}")
    if not category_features.issubset(families):
        raise SystemExit("category statistics contain a non-lexicon family")
    profile_scalar_evidence: dict[str, list[str]] = {}
    for value, paths in scalar_paths(profile).items():
        for _, normalized in normalized_forms(value):
            profile_scalar_evidence.setdefault(normalized, []).extend(paths)
    public_source_evidence: dict[str, list[str]] = {}
    for relative in subject["repo_files"]:
        path = ROOT / relative
        try:
            source_text = path.read_text()
        except UnicodeDecodeError:
            continue
        for _field, protected in protected_values(dataset):
            for _, normalized in normalized_forms(protected):
                if normalized and normalized in source_text:
                    public_source_evidence.setdefault(normalized, []).append(relative)

    private_strings = protected_values(dataset)
    sentinel_results = run_sentinel_injection_tests(
        private_strings, subject["skill_files"], subject["app_files"],
    )
    audited_files = [path for root in (args.skill, args.app) for path in root.rglob("*") if path.is_file()]
    leaked = []
    classified_collisions = []
    checks_by_encoding = {name: 0 for name, _ in encoded_forms("probe")}
    for path in audited_files:
        content = path.read_bytes()
        for field, value in private_strings:
            for encoding, encoded in encoded_forms(value):
                checks_by_encoding[encoding] += 1
                if contains_encoded_value(content, encoded):
                    base = args.skill if path.is_relative_to(args.skill) else args.app
                    relative = path.relative_to(base).as_posix()
                    match = {
                        "file": f"{'skill' if base == args.skill else 'app'}:{relative}",
                        "field": field, "encoding": encoding,
                        "value_sha256": hashlib.sha256(value.encode()).hexdigest(),
                        "encoded_length": len(encoded),
                    }
                    adjudication = adjudicate_collision(
                        value, relative, profile_scalar_evidence, public_source_evidence
                    )
                    if adjudication is None:
                        leaked.append(match)
                    else:
                        match["adjudication"] = adjudication
                        classified_collisions.append(match)
    if leaked:
        raise SystemExit(
            f"private identity or note found in release artifact: count={len(leaked)}, sample={leaked[:20]}"
        )

    signature_results = signature_verification_results(args.app)
    if any(row["exit_code"] != 0 for row in signature_results):
        raise SystemExit("nested App signature verification failed")
    subject_after = subject_snapshot(args.subject_manifest, subject, args.skill, args.app)
    if subject_before != subject_after:
        raise SystemExit("release subject changed during privacy audit")

    result = {
        "schema_version": 2,
        "status": "passed",
        "subject_manifest": str(args.subject_manifest),
        "subject_before": subject_before,
        "subject_after": subject_after,
        "profile_id": profile["profile_id"],
        "private_dataset_commitment": commitment,
        "audited_file_count": len(audited_files),
        "protected_values_checked": len(private_strings),
        "checks_by_encoding": checks_by_encoding,
        "private_matches": 0,
        "sentinel_injection_results": sentinel_results,
        "classified_collision_count": len(classified_collisions),
        "collision_inventory": compact_collision_inventory(classified_collisions),
        "allowed_aggregate_origins": sorted(origins),
        "allowed_aggregate_processes": sorted(processes),
        "allowed_aggregate_families": sorted(category_features),
        "skill_profile_sha256": sha(args.skill / "profile-prior.json"),
        "app_profile_sha256": sha(args.app / "profile-prior.json"),
        "signature_verification_results": signature_results,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    # Keep the complete, interned collision inventory small enough to attach to
    # the independent review packet without dropping any audited row.
    args.out.write_text(json.dumps(
        result, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
    ) + "\n")
    print(json.dumps(result, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
