#!/usr/bin/env python3
"""Freeze and verify the shared App/portable Discover candidate contract."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from portable_coffee_rank import compare_explorer_candidates, recommendation_reason


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CANDIDATES = ROOT / "eval/coffee_taste/discover-candidates-2026-09-05.json"
DEFAULT_PROFILE = ROOT / "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json"
DEFAULT_OUT = ROOT / "eval/coffee_taste/discover-portable-alignment-2026-09-05.json"


def stateful(candidate: dict) -> dict:
    fields = ["roaster", "name", "origin", "process", "flavor_notes"]
    for optional_field in ("farm", "variety"):
        if candidate.get(optional_field):
            fields.append(optional_field)
    return {
        **candidate,
        "is_confirmed": True,
        "is_provisional": False,
        "is_multi_origin_blend": candidate["id"] == "prodigal_boulder_blend",
        "confirmed_fields": fields,
        "field_provenance": {field: "userEntered" for field in fields},
        "unresolved_fields": [],
    }


def descriptors_for(candidate: dict, language: str) -> list[str]:
    if language == "zh":
        return candidate["descriptors_zh"]
    if language == "en":
        return candidate["descriptors_en"]
    return candidate["descriptors"]


def parity_projection(result: dict) -> dict:
    return {
        "ranking": [row["candidate_id"] for row in result["ranking"]],
        "scores": {
            row["candidate_id"]: {
                "families": row["descriptor_categories"],
                "fit": row["profile_fit_score"],
                "novelty": row["profile_novelty_score"],
            }
            for row in result["ranking"]
        },
        "excluded": result["excluded"],
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidates", type=Path, default=DEFAULT_CANDIDATES)
    parser.add_argument("--app-profile", type=Path, default=DEFAULT_PROFILE)
    parser.add_argument("--skill-profile", type=Path)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args()

    raw_candidates = json.loads(args.candidates.read_text())["candidates"]
    candidates = [stateful(row) for row in raw_candidates]
    app_profile = json.loads(args.app_profile.read_text())
    app = compare_explorer_candidates(candidates, app_profile)
    language_results = {
        language: compare_explorer_candidates(
            [stateful({**row, "descriptors": descriptors_for(row, language)}) for row in raw_candidates],
            app_profile,
        )
        for language in ("zh", "en", "bilingual")
    }
    projections = {language: parity_projection(result) for language, result in language_results.items()}
    if len({json.dumps(value, sort_keys=True) for value in projections.values()}) != 1:
        raise SystemExit("Chinese-only, English-only, and bilingual scoring results differ")
    if args.skill_profile:
        skill_profile = json.loads(args.skill_profile.read_text())
        if skill_profile != app_profile:
            raise SystemExit("App and portable skill profiles differ")
        skill = compare_explorer_candidates(candidates, skill_profile)
        if skill != app:
            raise SystemExit("App-profile and skill-profile Python results differ")

    rows = {row["candidate_id"]: row for row in app["ranking"]}
    document = {
        "schema_version": 1,
        "profile_id": app["profile_id"],
        "scorer_version": app["scorer_version"],
        "candidates": candidates,
        "expected": {
            "ranking": [row["candidate_id"] for row in app["ranking"]],
            "best": app["best_supported_match"],
            "top_fit_candidates": app["top_fit_candidates"],
            "frontier": app["frontier_pick"],
            "excluded": app["excluded"],
            "scores": {
                candidate_id: {
                    "fit": row["profile_fit_score"],
                    "novelty": row["profile_novelty_score"],
                    "families": row["descriptor_categories"],
                    "novelty_dimensions": row["novelty_dimensions"],
                }
                for candidate_id, row in rows.items()
            },
            "recommendation_reasons": app["recommendation_reasons"],
            "all_candidate_reasons": {
                candidate_id: recommendation_reason(row, frontier=False)
                for candidate_id, row in rows.items()
            },
        },
        "language_parity": {
            "status": "passed",
            "variants": ["zh", "en", "bilingual"],
            "asserted_fields": ["families", "fit", "novelty", "ranking", "eligibility"],
        },
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({
        "out": str(args.out),
        "profile_id": app["profile_id"],
        "ranked": len(app["ranking"]),
        "excluded": len(app["excluded"]),
        "best": app["best_supported_match"],
        "frontier": app["frontier_pick"],
    }, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
