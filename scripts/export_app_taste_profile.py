#!/usr/bin/env python3
"""Export the aggregate-only taste profile used by the iOS comparison scorer."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path
from check_flavor_coverage import checked_flavor_cases

from portable_coffee_rank import (
    FAMILY_NAMES,
    ORIGIN_ALIAS_GROUPS,
    ROASTER_ALIAS_GROUPS,
    SELLER_INTENSITY_WORDING,
    build_portable_profile,
    bridge_qualifies,
    compare_explorer_candidates,
    explorer_exclusion_reason,
    normalized_text,
    profile_digest,
    recommendation_reason,
    resolve_scored_rows,
    round_tenth,
    scorer_contract_version,
    similar_fit_bands,
)


ROOT = Path(__file__).resolve().parents[1]
PRIVATE_DATASET = ROOT / "private" / "coffee_taste" / "dataset.json"
REFERENCE_SCORER = ROOT / "scripts" / "portable_coffee_rank.py"
FLAVOR_LEXICON_SOURCE = ROOT / "scripts" / "coffee_flavor_lexicon.py"
SWIFT_SCORER = ROOT / "Sources" / "CoffeeJournalCore" / "BeanExplorerScoring.swift"
DEFAULT_OUT = ROOT / "Sources" / "CoffeeJournalApp" / "Resources" / "TasteProfile"
GENERATED_SWIFT = ROOT / "Sources" / "CoffeeJournalApp" / "BeanExplorerGeneratedContract.swift"
APP_IDENTITY_SOURCES = sorted([
    path for path in (ROOT / "Sources/CoffeeJournalApp").glob("*.swift")
    if path != GENERATED_SWIFT
] + list((ROOT / "Sources/CoffeeJournalCore").glob("*.swift")))


FIXTURE_CANDIDATES = [
    {
        "id": "fixture-colombia-washed",
        "roaster": "Fixture Roaster A",
        "name": "Citrus Lot",
        "origin": "Colombia",
        "process": "Washed",
        "descriptors": ["orange", "nectarine", "clean"],
    },
    {
        "id": "fixture-ethiopia-natural",
        "roaster": "Fixture Roaster B",
        "name": "Berry Lot",
        "origin": "Ethiopia",
        "process": "Natural",
        "descriptors": ["blueberry", "jasmine"],
    },
    {
        "id": "fixture-unknown-experimental",
        "roaster": "Fixture Roaster C",
        "name": "Tropical Lot",
        "origin": "Ecuador",
        "process": "Experimental",
        "descriptors": ["mango", "cardamom"],
    },
]


def canonical_bytes(value: object) -> bytes:
    return json.dumps(
        value,
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    ).encode()


def pretty_bytes(value: object) -> bytes:
    return (json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode()


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def synchronize_compiled_scorer_version(scorer_version: str) -> None:
    """Keep Swift's fail-closed runtime gate aligned with this contract export."""
    source = SWIFT_SCORER.read_text()
    updated, replacements = re.subn(
        r'(public static let compiledScorerVersion = ")[0-9a-f]{64}("$)',
        rf'\g<1>{scorer_version}\2',
        source,
        count=1,
        flags=re.MULTILINE,
    )
    if replacements != 1:
        raise RuntimeError("expected exactly one Swift compiled scorer version")
    if updated != source:
        SWIFT_SCORER.write_text(updated)


def role_fixture(name: str, rows: list[dict], profile: dict) -> dict:
    resolved = resolve_scored_rows(rows, profile)
    return {
        "name": name,
        "rows": rows,
        "expected_ranking": [row["candidate_id"] for row in resolved["ranking"]],
        "expected_best": resolved["best_supported_match"],
        "expected_frontier": resolved["frontier_pick"],
        "expected_bands": resolved["similar_fit_bands"],
    }


def export(
    out: Path,
    generated_swift: Path = GENERATED_SWIFT,
    dataset_path: Path = PRIVATE_DATASET,
) -> dict[str, object]:
    dataset = json.loads(dataset_path.read_text())
    scorer_version = scorer_contract_version()
    synchronize_compiled_scorer_version(scorer_version)
    profile = build_portable_profile(
        dataset["observations"],
        dataset_generated_at=dataset["generated_at"],
        scorer_version=scorer_version,
    )

    # Small-cell roaster history stays private in the first app release. The
    # JSON still carries the exact zero-effect configuration used by the
    # reference scorer, so Swift/Python parity does not require copied weights.
    profile["statistics"]["roaster_stats"] = []
    profile["privacy"]["roaster_affinity_available"] = False
    profile["scoring"]["near_tie_fit_delta"] = 1.5
    profile["lexicon_version"] = sha256(canonical_bytes(profile["lexicon"]))
    profile["profile_id"] = profile_digest(profile)
    # Independent expected families gate both export and the bundled Swift
    # implementation. Never manufacture expected coverage from matcher output.
    flavor_cases = checked_flavor_cases(profile["lexicon"]["category_terms"])

    state = {
        "is_confirmed": True,
        "confirmed_fields": ["roaster", "name", "origin", "process", "flavor_notes"],
        "field_provenance": {
            "roaster": "userEntered",
            "name": "userEntered",
            "origin": "userEntered",
            "process": "userEntered",
            "flavor_notes": "userEntered",
        },
        "unresolved_fields": [],
    }
    stateful_candidates = [{**candidate, **state} for candidate in FIXTURE_CANDIDATES]
    comparison = compare_explorer_candidates(stateful_candidates, profile)
    adversarial_candidates = [
        {
            **stateful_candidates[0],
            "id": "remote-only-family",
            "name": "Remote-only descriptor",
            "descriptors": ["unmapped remote descriptor"],
            "pre_matched_families": ["fruit.tropical"],
        },
        {**stateful_candidates[0], "id": "cocoa-label", "name": "Cocoa", "descriptors": ["cocoa"]},
        {**stateful_candidates[0], "id": "pome-label", "name": "Pome", "descriptors": ["green apple"]},
        {
            **stateful_candidates[0],
            "id": "multi-origin-no-origin-reason",
            "name": "Multi-origin blend",
            "origin": "",
            "is_multi_origin_blend": True,
            "confirmed_fields": ["roaster", "name", "process", "flavor_notes"],
            "field_provenance": {
                "roaster": "userEntered", "name": "userEntered",
                "process": "userEntered", "flavor_notes": "userEntered",
            },
        },
    ]
    missing_origin = {
        **stateful_candidates[0],
        "id": "single-origin-missing-origin",
        "origin": "",
        "unresolved_fields": ["origin"],
        "confirmed_fields": ["process", "flavor_notes"],
        "field_provenance": {"process": "extracted", "flavor_notes": "extracted"},
    }
    adversarial_candidates.extend([
        missing_origin,
        {**missing_origin, "id": "whitespace-origin", "origin": "  \n"},
        {
            **stateful_candidates[0],
            "id": "user-confirmed-flavor-alias",
            "descriptors": ["pineapple", "紫罗兰"],
            "confirmed_flavor_aliases": {"紫罗兰": "floral"},
        },
        {
            **stateful_candidates[0],
            "id": "batian-classified-roast",
            "roaster": "Heart Roasters",
            "name": "Jacob Kibiri AB",
            "origin": "Kenya",
            "variety": "Batian",
            "process": "Washed",
            "descriptors": ["cloudberry", "xylo_flavor_token"],
            "classified_flavor_families": {"xylo_flavor_token": ["floral"]},
        },
    ])
    all_score_candidates = stateful_candidates + adversarial_candidates
    all_scores = compare_explorer_candidates(all_score_candidates, profile)
    all_scores_by_id = {row["candidate_id"]: row for row in all_scores["ranking"]}
    null_frontier_candidates = [
        {**stateful_candidates[0], "id": "tea-a", "name": "Tea A", "descriptors": ["black tea"]},
        {**stateful_candidates[1], "id": "tea-b", "name": "Tea B", "descriptors": ["oolong"]},
    ]
    null_frontier = compare_explorer_candidates(null_frontier_candidates, profile)
    eligibility_candidates = [
        stateful_candidates[0],
        {**stateful_candidates[0], "id": "unconfirmed", "is_confirmed": False},
        {**stateful_candidates[0], "id": "unresolved", "unresolved_fields": ["origin"]},
        {**stateful_candidates[0], "id": "missing-provenance", "field_provenance": {}},
        {**stateful_candidates[0], "id": "unknown-note", "descriptors": ["silky"]},
        {
            **stateful_candidates[0],
            "id": "missing-optional-name",
            "name": "",
            "confirmed_fields": ["origin", "process", "flavor_notes"],
            "field_provenance": {
                "origin": "userEntered", "process": "userEntered",
                "flavor_notes": "userEntered",
            },
            "unresolved_fields": ["name"],
        },
        {
            **stateful_candidates[0],
            "id": "missing-optional-roaster",
            "roaster": "",
            "confirmed_fields": ["origin", "process", "flavor_notes"],
            "field_provenance": {
                "origin": "userEntered", "process": "userEntered",
                "flavor_notes": "userEntered",
            },
            "unresolved_fields": ["roaster"],
        },
        {
            **stateful_candidates[0], "id": "invalid-remote-family",
            "descriptors": ["unmapped remote descriptor"],
            "pre_matched_families": ["invented.family"],
        },
        {
            **stateful_candidates[0],
            "id": "explicit-multi-origin-blend",
            "name": "Boulder Blend",
            "origin": "",
            "is_multi_origin_blend": True,
            "confirmed_fields": ["roaster", "name", "process", "flavor_notes"],
            "field_provenance": {
                "roaster": "userEntered",
                "name": "userEntered",
                "process": "userEntered",
                "flavor_notes": "userEntered",
            },
        },
    ]
    fixtures = {
        "schema_version": 1,
        "profile_id": profile["profile_id"],
        "scorer_version": scorer_version,
        "flavor_cases": flavor_cases,
        "seller_intensity_cases": [
            {"descriptor": term, "dimension": dimension}
            for dimension, terms in sorted(SELLER_INTENSITY_WORDING.items())
            for term in terms
        ],
        "roaster_alias_groups": [list(group) for group in ROASTER_ALIAS_GROUPS],
        "origin_alias_groups": [list(group) for group in ORIGIN_ALIAS_GROUPS],
        "score_cases": [
            {
                "candidate": candidate,
                "expected": {
                    **next(
                    row for row in all_scores["ranking"]
                    if row["candidate_id"] == candidate["id"]
                    ),
                    "recommendation_reason": recommendation_reason(
                        next(row for row in all_scores["ranking"] if row["candidate_id"] == candidate["id"]),
                        frontier=False,
                    ),
                    "family_labels": [
                        FAMILY_NAMES.get(family, family)
                        for family in next(
                            row for row in all_scores["ranking"]
                            if row["candidate_id"] == candidate["id"]
                        )["descriptor_categories"]
                    ],
                },
            }
            for candidate in all_score_candidates
            if candidate["id"] in all_scores_by_id
        ],
        "comparison_cases": [
            {
                "name": "distinct_frontier_and_ordering",
                "candidates": stateful_candidates,
                "expected_ranking": [row["candidate_id"] for row in comparison["ranking"]],
                "expected_best": comparison["best_supported_match"],
                "expected_frontier": comparison["frontier_pick"],
                "expected_bands": comparison["similar_fit_bands"],
                "expected_bridges": {
                    row["candidate_id"]: row["familiar_bridges"]
                    for row in comparison["ranking"]
                },
            },
            {
                "name": "nullable_frontier_without_bridge",
                "candidates": null_frontier_candidates,
                "expected_ranking": [row["candidate_id"] for row in null_frontier["ranking"]],
                "expected_best": null_frontier["best_supported_match"],
                "expected_frontier": null_frontier["frontier_pick"],
                "expected_bands": null_frontier["similar_fit_bands"],
                "expected_bridges": {
                    row["candidate_id"]: row["familiar_bridges"]
                    for row in null_frontier["ranking"]
                },
            },
        ],
        "eligibility_cases": [
            {
                "candidate": candidate,
                "expected_reason": explorer_exclusion_reason(candidate, profile),
            }
            for candidate in eligibility_candidates
        ],
        "normalization_cases": [
            {"input": value, "expected": normalized_text(value)}
            for value in [" ＣＯＬＯＭＢＩＡ　Washed ", "CAFÉ", "Straße", "果  香"]
        ],
        "rounding_cases": [
            {"input": value, "expected": round_tenth(value)}
            for value in [1.24, 1.25, -1.25, 72.85]
        ],
        "band_cases": [{
            "fits": [80.0, 79.0, 78.0, 76.5],
            "expected": similar_fit_bands([
                {"candidate_id": f"band-{index}", "profile_fit_score": fit}
                for index, fit in enumerate([80.0, 79.0, 78.0, 76.5])
            ], 1.5),
        }],
        "bridge_boundary_cases": [
            {
                "top_tier_count": top_count,
                "observations": observations,
                "expected": bridge_qualifies(top_count, observations, profile["scoring"]),
            }
            for top_count, observations in [(3, 6), (2, 6), (3, 5), (4, 7)]
        ],
        "role_cases": [],
    }
    synthetic_role_rows = [
        (
            "fit_then_novelty_then_id",
            [
                {"candidate_id": "b", "profile_fit_score": 70.0, "profile_novelty_score": 20.0, "familiar_bridges": [{}]},
                {"candidate_id": "a", "profile_fit_score": 70.0, "profile_novelty_score": 20.0, "familiar_bridges": [{}]},
                {"candidate_id": "c", "profile_fit_score": 70.0, "profile_novelty_score": 30.0, "familiar_bridges": [{}]},
            ],
        ),
        (
            "frontier_blend_tie_uses_fit",
            [
                {"candidate_id": "best", "profile_fit_score": 90.0, "profile_novelty_score": 0.0, "familiar_bridges": [{}]},
                {"candidate_id": "lower-fit", "profile_fit_score": 60.0, "profile_novelty_score": 60.0, "familiar_bridges": [{}]},
                {"candidate_id": "higher-fit", "profile_fit_score": 71.0, "profile_novelty_score": 51.0, "familiar_bridges": [{}]},
            ],
        ),
        (
            "frontier_fit_threshold_is_inclusive",
            [
                {"candidate_id": "best", "profile_fit_score": 90.0, "profile_novelty_score": 0.0, "familiar_bridges": [{}]},
                {"candidate_id": "threshold", "profile_fit_score": 60.0, "profile_novelty_score": 100.0, "familiar_bridges": [{}]},
            ],
        ),
        (
            "frontier_is_null_without_bridge",
            [
                {"candidate_id": "best", "profile_fit_score": 90.0, "profile_novelty_score": 0.0, "familiar_bridges": [{}]},
                {"candidate_id": "no-bridge", "profile_fit_score": 80.0, "profile_novelty_score": 100.0, "familiar_bridges": []},
            ],
        ),
        (
            "frontier_is_null_when_novelty_spread_is_flat",
            [
                {"candidate_id": "best", "profile_fit_score": 82.0, "profile_novelty_score": 15.0, "familiar_bridges": [{}]},
                {"candidate_id": "flat-second", "profile_fit_score": 78.0, "profile_novelty_score": 15.04, "familiar_bridges": [{}]},
            ],
        ),
    ]
    fixtures["role_cases"] = [
        role_fixture(name, rows, profile)
        for name, rows in synthetic_role_rows
    ]

    out.mkdir(parents=True, exist_ok=True)
    profile_data = pretty_bytes(profile)
    unsigned_profile = dict(profile)
    unsigned_profile.pop("profile_id", None)
    canonical_profile_data = canonical_bytes(unsigned_profile)
    fixture_data = pretty_bytes(fixtures)
    (out / "profile-prior.json").write_bytes(profile_data)
    (out / "profile-canonical.json").write_bytes(canonical_profile_data)
    (out / "profile-parity-fixtures.json").write_bytes(fixture_data)

    manifest = {
        "schema_version": 1,
        "profile_id": profile["profile_id"],
        "scorer_version": scorer_version,
        "lexicon_version": profile["lexicon_version"],
        "swift_scorer_source_sha256": sha256(SWIFT_SCORER.read_bytes()),
        "python_scorer_source_sha256": sha256(REFERENCE_SCORER.read_bytes()),
        "flavor_lexicon_source_sha256": sha256(FLAVOR_LEXICON_SOURCE.read_bytes()),
        "release_source_identity": sha256(canonical_bytes({
            path.relative_to(ROOT).as_posix(): sha256(path.read_bytes())
            for path in APP_IDENTITY_SOURCES
        })),
        "files": {
            "profile-prior.json": sha256(profile_data),
            "profile-canonical.json": sha256(canonical_profile_data),
            "profile-parity-fixtures.json": sha256(fixture_data),
        },
    }
    manifest_data = pretty_bytes(manifest)
    (out / "manifest.json").write_bytes(manifest_data)

    swift_contract = f'''// Generated by scripts/export_app_taste_profile.py. Do not edit by hand.
import Foundation

enum BeanExplorerGeneratedContract {{
    static let profileID = "{profile["profile_id"]}"
    static let scorerVersion = "{scorer_version}"
    static let lexiconVersion = "{profile["lexicon_version"]}"
    static let manifestSHA256 = "{sha256(manifest_data)}"
    static let profileSHA256 = "{manifest["files"]["profile-prior.json"]}"
    static let canonicalProfileSHA256 = "{manifest["files"]["profile-canonical.json"]}"
    static let fixtureSHA256 = "{manifest["files"]["profile-parity-fixtures.json"]}"
    static let swiftScorerSourceSHA256 = "{manifest["swift_scorer_source_sha256"]}"
    static let pythonScorerSourceSHA256 = "{manifest["python_scorer_source_sha256"]}"
    static let flavorLexiconSourceSHA256 = "{manifest["flavor_lexicon_source_sha256"]}"
    static let releaseSourceIdentity = "{manifest["release_source_identity"]}"
}}
'''
    generated_swift.parent.mkdir(parents=True, exist_ok=True)
    generated_swift.write_text(swift_contract)
    return {
        "out": str(out),
        "profile_id": profile["profile_id"],
        "rated_observations": profile["evidence_base"]["rated_observations"],
        "files": manifest["files"],
        "manifest_sha256": sha256(manifest_data),
        "swift_contract": str(generated_swift),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--swift-contract", type=Path, default=GENERATED_SWIFT)
    parser.add_argument("--dataset", type=Path, default=PRIVATE_DATASET)
    args = parser.parse_args()
    print(json.dumps(export(args.out, args.swift_contract, args.dataset), ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
