from __future__ import annotations

import sys
import importlib.util
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

from evaluate_coffee_taste_prompts import (
    build_evidence_packet,
    candidate_prior,
    direct_history_match,
    enrich_candidates_with_analogs,
    ground_recommendation,
)
from portable_coffee_rank import build_portable_profile, score_candidate


def rated(name: str) -> dict:
    return {
        "id": "history",
        "coffee": {
            "roaster": "Prodigal Coffee",
            "name": name,
            "farm": "El Jardin",
            "variety": "Gesha",
        },
        "rating": {"score": 3},
        "evidence": {"rating_weight": 1.0},
    }


class HistoryIdentityContractTests(unittest.TestCase):
    def candidate(self, name: str) -> dict:
        return {
            "roaster": "Prodigal Coffee",
            "name": name,
            "farm": "El Jardin",
            "variety": "Gesha",
        }

    def test_same_complete_name_is_exact(self) -> None:
        match = direct_history_match(
            self.candidate("Jorge Rojas Lot 1"),
            [rated("Jorge Rojas Lot 1")],
        )
        self.assertEqual(match["match_scope"], "name")

    def test_numeric_lot_change_is_only_farm_level(self) -> None:
        match = direct_history_match(
            self.candidate("Jorge Rojas Lot 2"),
            [rated("Jorge Rojas Lot 1")],
        )
        self.assertEqual(match["match_scope"], "farm_only")
        self.assertEqual(match["name_matched_observations"], 0)

    def test_crop_year_change_is_only_farm_level(self) -> None:
        match = direct_history_match(
            self.candidate("El Jardin Gesha 2026"),
            [rated("El Jardin Gesha 2025")],
        )
        self.assertEqual(match["match_scope"], "farm_only")
        self.assertEqual(match["name_matched_observations"], 0)

    def test_farm_only_history_gets_named_one_third_adjustment(self) -> None:
        observations = [rated("Jorge Rojas Lot 1")]
        observations[0]["rating"]["score"] = 3
        candidate = self.candidate("Jorge Rojas Lot 2")
        candidate.update({"id": "new-lot", "origin": "Colombia", "process": "Washed", "descriptors": ["orange"]})
        profile = json.loads((
            ROOT / "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json"
        ).read_text())
        prior = candidate_prior(
            candidate, {}, observations, portable_profile=profile,
        )["deterministic_prior"]
        self.assertEqual(prior["history_adjustment"]["match_scope"], "farm_only")
        self.assertEqual(prior["history_adjustment"]["fit_bonus"], 3.3)

    def test_private_mode_starts_from_exact_portable_baseline(self) -> None:
        observations = [rated("Jorge Rojas Lot 1")]
        observations[0].update({
            "source": "app", "source_ref": "app:history",
            "date": "2026-01-01", "entity_id": "entity-history",
            "sensory": {
                "descriptors": ["orange"],
                "descriptor_origin": "seller",
                "descriptor_categories": ["fruit.citrus"],
                "quality_signals": [], "claimed_quality_signals": [],
            },
            "user_note": None, "context": {},
            "provenance_refs": ["app:history"],
        })
        observations[0]["coffee"].update({"origin": "Colombia", "process": "Washed"})
        observations[0]["rating"]["explicit"] = True
        observations[0]["evidence"].update({
            "descriptor_weight": 1.0,
            "substantive_first_person_note": False,
            "limitations": [],
        })
        profile = build_portable_profile(
            observations, dataset_generated_at="test", scorer_version="test",
        )
        candidate = {
            "id": "candidate", "roaster": "Prodigal Coffee",
            "name": "Jorge Rojas Lot 1", "farm": "El Jardin",
            "variety": "Gesha", "origin": "Colombia", "process": "Washed",
            "descriptors": ["orange"],
        }
        portable = score_candidate(candidate, profile)
        private = candidate_prior(
            candidate, build_evidence_packet(observations), observations,
            portable_profile=profile,
        )["deterministic_prior"]
        self.assertEqual(private["profile_fit_score"], portable["profile_fit_score"])
        self.assertEqual(private["profile_novelty_score"], portable["profile_novelty_score"])
        self.assertEqual(private["quality_claim_bonus"], 0.0)
        self.assertGreater(private["history_adjustment"]["fit_bonus"], 0.0)

        candidate_row = dict(candidate)
        candidate_row["descriptor_categories"] = ["fruit.berry"]
        candidate_row["pre_matched_families"] = ["fruit.berry"]
        candidate_row["deterministic_prior"] = private
        alternative = dict(candidate_row)
        alternative["id"] = "alternative"
        alternative["roaster"] = "Another Roaster"
        grounded = ground_recommendation(
            {}, [candidate_row, alternative], {"history"}, {}, {},
            lock_to_prior=True,
        )
        self.assertTrue(all(
            row["fit_score"] == private["fit_score"]
            for row in grounded["ranking"]
        ))
        self.assertFalse(grounded["grounding_adjustments"]["safe_fit_raised"])
        self.assertTrue(all("柑橘" in row["short_reason"] for row in grounded["ranking"]))
        self.assertTrue(all("莓果" not in row["short_reason"] for row in grounded["ranking"]))

    def test_private_entrypoint_reuses_eligibility_and_persists_identity(self) -> None:
        path = ROOT / ".claude/skills/coffee-taste/scripts/recommend.py"
        spec = importlib.util.spec_from_file_location("private_recommend", path)
        assert spec and spec.loader
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        app_profile = json.loads((
            ROOT / "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json"
        ).read_text())
        state = {
            "is_confirmed": True,
            "confirmed_fields": ["roaster", "name", "origin", "process", "flavor_notes"],
            "field_provenance": {
                key: "userEntered"
                for key in ("roaster", "name", "origin", "process", "flavor_notes")
            },
            "unresolved_fields": [],
        }
        with tempfile.TemporaryDirectory() as directory:
            private = Path(directory)
            module.PRIVATE = private
            (private / "dataset.json").write_text(json.dumps({"observations": []}))
            candidates = private / "candidates.json"
            candidates.write_text(json.dumps({"candidates": [
                {
                    **state, "id": "eligible", "roaster": "R", "name": "A",
                    "origin": "Ethiopia", "process": "Washed",
                    "descriptors": ["orange"],
                    "pre_matched_families": ["fruit.berry"],
                    "descriptor_categories": ["fruit.berry"],
                },
                {
                    "id": "missing-provenance", "roaster": "R", "name": "B",
                    "origin": "Ethiopia", "process": "Washed",
                    "descriptors": ["orange"], "is_confirmed": True,
                },
            ]}))
            output = io.StringIO()
            with patch.object(sys, "argv", [
                "recommend.py", "--mode", "private_full",
                "--candidates", str(candidates),
            ]), redirect_stdout(output):
                self.assertEqual(module.main(), 0)
            result = json.loads(output.getvalue())
            persisted = json.loads((private / "current_recommendations.json").read_text())
            self.assertEqual(result["score_mode"], "private_full")
            self.assertEqual(result["baseline_score_mode"], "portable_profile")
            self.assertEqual(result["profile_id"], app_profile["profile_id"])
            self.assertEqual(result["scorer_version"], app_profile["scorer_version"])
            self.assertEqual(result["top_fit_candidates"], ["eligible"])
            self.assertIn(
                {"candidate_id": "missing-provenance", "reason": "Confirm every field used by the scorer."},
                result["excluded"],
            )
            self.assertEqual(persisted["ranking"][0]["baseline"]["score_mode"], "portable_profile")
            self.assertEqual(persisted["ranking"][0]["descriptor_categories"], ["fruit.citrus"])
            self.assertIn("history_adjustment", persisted["ranking"][0])

    def test_analog_evaluator_recomputes_families_from_descriptors(self) -> None:
        candidate = {
            "id": "candidate", "descriptors": ["orange"],
            "descriptor_categories": ["fruit.berry"],
            "pre_matched_families": ["fruit.berry"],
        }
        observation = {
            "id": "obs", "rating": {"score": 3, "label": "Loved"},
            "sensory": {
                "descriptor_categories": ["fruit.citrus"],
                "descriptor_origin": "seller",
            },
            "evidence": {"substantive_first_person_note": False},
        }
        enriched = enrich_candidates_with_analogs([candidate], [observation])[0]
        self.assertEqual(enriched["descriptor_categories"], ["fruit.citrus"])
        self.assertEqual(
            enriched["analog_evidence"]["top_positive"][0]["observation_id"], "obs",
        )

    def test_private_entrypoint_preserves_exact_ties_and_reasons_for_every_cotop(self) -> None:
        path = ROOT / ".claude/skills/coffee-taste/scripts/recommend.py"
        spec = importlib.util.spec_from_file_location("private_recommend_ties", path)
        assert spec and spec.loader
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        state = {
            "is_confirmed": True,
            "confirmed_fields": ["roaster", "name", "origin", "process", "flavor_notes"],
            "field_provenance": {key: "extracted" for key in ("roaster", "name", "origin", "process", "flavor_notes")},
            "unresolved_fields": [],
        }
        with tempfile.TemporaryDirectory() as directory:
            private = Path(directory); module.PRIVATE = private
            (private / "dataset.json").write_text(json.dumps({"observations": []}))
            candidates = private / "candidates.json"
            candidates.write_text(json.dumps({"candidates": [
                {**state, "id": "a", "roaster": "R", "name": "A", "origin": "Ethiopia", "process": "Washed", "descriptors": ["orange"]},
                {**state, "id": "b", "roaster": "R", "name": "B", "origin": "Ethiopia", "process": "Washed", "descriptors": ["orange"]},
            ]}))
            output = io.StringIO()
            with patch.object(sys, "argv", ["recommend.py", "--mode", "private_full", "--candidates", str(candidates)]), redirect_stdout(output):
                self.assertEqual(module.main(), 0)
            result = json.loads(output.getvalue())
            self.assertEqual(result["top_fit_candidates"], ["a", "b"])
            self.assertEqual(set(result["recommendation_reasons"]["top_fit_candidates"]), {"a", "b"})


if __name__ == "__main__":
    unittest.main()
