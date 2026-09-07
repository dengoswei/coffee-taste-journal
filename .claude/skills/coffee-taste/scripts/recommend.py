#!/usr/bin/env python3
"""Rank candidates against the App-aligned profile, with optional private sensitivity.

Every number comes from the deterministic prior + ground_recommendation
(lock_to_prior=True) — the same grounded path the eval harness scores. The
JSON printed to stdout includes a per-candidate breakdown (bonus components,
history match scope, matched flavor families, top-tier hits) so the caller
can explain each pick without inventing evidence.

Outputs (under private/, gitignored):
  private/coffee_taste/current_profile_and_recommendations.md
  private/coffee_taste/current_recommendations.json
"""
import argparse
import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(REPO / "scripts"))

from evaluate_coffee_taste_prompts import (  # noqa: E402
    TOP_TIER_MIN_OBSERVATIONS,
    build_evidence_packet,
    build_profile_contract,
    candidate_prior,
    enrich_candidates_with_analogs,
    ground_profile,
    ground_recommendation,
    render_current_report,
    score_recommendation,
    shortlist_live_candidates,
    validate_model_narrative,
)
from portable_coffee_rank import (  # noqa: E402
    compare_explorer_candidates,
    normalized_candidate,
    recommendation_reason,
    resolve_scored_rows,
    scorer_contract_version,
    validate_profile,
)

PRIVATE = REPO / "private" / "coffee_taste"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--candidates",
        type=Path,
        default=PRIVATE / "live_candidates.json",
        help="Candidate list JSON ({'candidates': [...]}).",
    )
    parser.add_argument(
        "--mode",
        choices=("portable_profile", "private_full"),
        default="portable_profile",
        help="App-aligned portable baseline (default) or separately labeled private sensitivity.",
    )
    parser.add_argument(
        "--narrative",
        type=Path,
        default=None,
        help="Optional guardrail-validated emotive summary JSON; "
        "fallback contract summary is used when omitted or invalid.",
    )
    parser.add_argument(
        "--scope",
        default="User-provided shortlist",
        help="purchase_scope string recorded in the constraints.",
    )
    args = parser.parse_args()

    live = json.loads(args.candidates.read_text())
    if args.mode == "portable_profile":
        profile_path = REPO / "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json"
        portable_profile = json.loads(profile_path.read_text())
        validate_profile(portable_profile, scorer_version=scorer_contract_version())
        candidates = [dict(raw) for raw in live["candidates"]]
        result = compare_explorer_candidates(candidates, portable_profile)
        result["scope"] = args.scope
        out = PRIVATE / "current_portable_recommendations.json"
        out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(json.dumps({**result, "report": str(out)}, ensure_ascii=False, indent=2))
        return 0

    dataset = json.loads((PRIVATE / "dataset.json").read_text())
    observations = dataset["observations"]
    app_profile = json.loads(
        (REPO / "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json").read_text()
    )
    validate_profile(app_profile, scorer_version=scorer_contract_version())
    portable = compare_explorer_candidates(live["candidates"], app_profile)
    portable_by_id = {row["candidate_id"]: row for row in portable["ranking"]}
    allowed_ids = set(portable_by_id)
    scored_candidates = []
    for raw_candidate in live["candidates"]:
        if raw_candidate["id"] not in allowed_ids:
            continue
        candidate = normalized_candidate(raw_candidate, app_profile)
        scored_candidates.append(candidate_prior(
            candidate, {}, observations, portable_profile=app_profile,
        ))

    resolution_rows = []
    for candidate in scored_candidates:
        prior = candidate["deterministic_prior"]
        baseline = portable_by_id[candidate["id"]]
        resolution_rows.append({
            **baseline,
            "profile_fit_score": prior["personalized_fit_score"],
            "profile_novelty_score": prior["personalized_novelty_score"],
        })
    resolved = resolve_scored_rows(resolution_rows, app_profile)
    by_id = {item["id"]: item for item in scored_candidates}
    breakdown = []
    for row in resolved["ranking"]:
        candidate = by_id[row["candidate_id"]]
        prior = candidate["deterministic_prior"]
        match = candidate.get("direct_history_match") or {}
        breakdown.append({
            "id": row["candidate_id"],
            "roaster": candidate.get("roaster"),
            "name": candidate.get("name"),
            "fit": prior["personalized_fit_score"],
            "novelty": prior["personalized_novelty_score"],
            "baseline": {
                "score_mode": "portable_profile",
                "profile_fit": prior["profile_fit_score"],
                "profile_novelty": prior["profile_novelty_score"],
            },
            "history_adjustment": prior["history_adjustment"],
            "descriptor_categories": candidate.get("descriptor_categories", []),
            "unmatched_descriptors": portable_by_id[row["candidate_id"]].get("unmatched_descriptors", []),
            "top_tier_hits": portable_by_id[row["candidate_id"]]["top_tier_hits"],
            "familiar_bridges": portable_by_id[row["candidate_id"]]["familiar_bridges"],
            "novelty_dimensions": portable_by_id[row["candidate_id"]]["novelty_dimensions"],
            "bonuses": {
                "quality_claim": prior["quality_claim_bonus"],
                "direct_history": prior["direct_history_bonus"],
                "top_tier_affinity": prior["top_tier_affinity_bonus"],
                "estate_signature": portable_by_id[row["candidate_id"]]["components"]["estate_signature_bonus"],
                "roaster_affinity": prior["roaster_affinity_bonus"],
            },
            "history_match": {
                "scope": match.get("match_scope"),
                "rated_observations": match.get("rated_observations", 0),
                "weighted_rating": match.get("weighted_rating"),
                "observation_ids": match.get("observation_ids", []),
            },
        })

    reason_rows = {row["candidate_id"]: row for row in resolved["ranking"]}
    result = {
        "score_mode": "private_full",
        "baseline_score_mode": "portable_profile",
        "profile_id": app_profile["profile_id"],
        "scorer_version": app_profile["scorer_version"],
        "history_adjustment_available": True,
        "scope": args.scope,
        "excluded": portable["excluded"],
        "best_supported_match": resolved["best_supported_match"],
        "top_fit_candidates": resolved["top_fit_candidates"],
        "frontier_pick": resolved["frontier_pick"],
        "similar_fit_bands": resolved["similar_fit_bands"],
        "recommendation_reasons": {
            "top_fit_candidates": {
                candidate_id: recommendation_reason(reason_rows[candidate_id], frontier=False)
                for candidate_id in resolved["top_fit_candidates"]
            },
            "frontier_pick": (
                recommendation_reason(reason_rows[resolved["frontier_pick"]], frontier=True)
                if resolved["frontier_pick"] else None
            ),
        },
        "ranking": breakdown,
    }
    out = PRIVATE / "current_recommendations.json"
    out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({**result, "report": str(out)}, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
