from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

from build_coffee_taste_dataset import app_entity_id
from evaluate_coffee_taste_prompts import build_evidence_packet, direct_history_match
from portable_coffee_rank import (
    canonical_roaster_name,
    is_seller_intensity_wording,
    roaster_identity,
    score_candidate,
)

SPELLINGS = ("启程拓殖", "啟程拓殖", "TERRAFORM", "TERRAFORM COFFEE ROASTERS")
PROFILE_PATH = ROOT / "Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json"


def candidate(roaster: str, **fields: object) -> dict:
    return {
        "id": "c", "roaster": roaster, "name": "Lot A", "origin": "Kenya",
        "process": "Washed", "descriptors": ["blackcurrant"], **fields,
    }


class RoasterIdentityTests(unittest.TestCase):
    def test_curated_spellings_are_one_identity(self) -> None:
        self.assertEqual({roaster_identity(value) for value in SPELLINGS}, {"terraform coffee roasters"})
        self.assertEqual(roaster_identity(" terraform  coffee  roasters "), "terraform coffee roasters")
        self.assertEqual(canonical_roaster_name("SAVAGE"), "Savage Coffees")
        self.assertEqual(canonical_roaster_name("BUDHAS"), canonical_roaster_name("budha"))
        self.assertEqual(canonical_roaster_name("只写中文的烘焙商"), "只写中文的烘焙商")

    def test_other_roasters_are_never_fuzzy_matched(self) -> None:
        for value in ("TERRAFORM COFFEE", "TERRA", "启程", "Terraforming Roasters", ""):
            with self.subTest(value=value):
                self.assertEqual(roaster_identity(value), " ".join(value.lower().split()))
                self.assertEqual(canonical_roaster_name(value), value)

    def test_duplicate_history_identity_crosses_spellings_only(self) -> None:
        history = [{
            "id": "history",
            "coffee": {"roaster": "启程拓殖", "name": "Lot A", "farm": "Karimikui", "variety": "SL28"},
            "rating": {"score": 3},
            "evidence": {"rating_weight": 1.0},
        }]
        same = {"name": "Lot A", "farm": "Karimikui", "variety": "SL28"}
        for spelling in SPELLINGS:
            with self.subTest(spelling=spelling):
                self.assertEqual(
                    direct_history_match({"roaster": spelling, **same}, history)["match_scope"],
                    "name",
                )
        other = direct_history_match({"roaster": "Terra Coffee", **same}, history)
        self.assertNotEqual((other or {}).get("match_scope"), "name")

    def test_entity_ids_collapse_aliases_and_keep_other_ids(self) -> None:
        coffee = {"id": "x", "name": "Lot A", "origin": "Kenya", "variety": "SL28", "process": "Washed"}
        ids = {app_entity_id({**coffee, "roaster": spelling}) for spelling in SPELLINGS}
        self.assertEqual(len(ids), 1)
        self.assertNotEqual(app_entity_id({**coffee, "roaster": "Terra Coffee"}), ids.copy().pop())

    def test_private_statistics_merge_spellings_into_one_row(self) -> None:
        def observation(roaster: str, index: int) -> dict:
            return {
                "id": f"o{index}", "source": "app", "source_ref": f"app:{index}",
                "date": "2026-01-01", "entity_id": f"e{index}",
                "coffee": {"roaster": roaster, "name": f"Lot {index}", "origin": "Kenya", "process": "Washed"},
                "rating": {"score": 2, "label": "Liked", "explicit": True},
                "sensory": {
                    "descriptors": ["orange"], "descriptor_origin": "seller",
                    "descriptor_categories": ["fruit.citrus"],
                    "quality_signals": [], "claimed_quality_signals": [],
                },
                "evidence": {
                    "rating_weight": 1.0, "descriptor_weight": 1.0,
                    "substantive_first_person_note": False, "limitations": [],
                },
                "user_note": None, "context": {}, "provenance_refs": [f"app:{index}"],
            }
        packet = build_evidence_packet([observation("启程拓殖", 1), observation("TERRAFORM", 2)])
        rows = [row for row in packet["roaster_stats"] if roaster_identity(row["feature"]) == "terraform coffee roasters"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["feature"], "Terraform Coffee Roasters")
        self.assertEqual(rows[0]["observations"], 2)

    def test_alias_reaches_an_existing_roaster_statistic_but_the_app_profile_has_none(self) -> None:
        app_profile = json.loads(PROFILE_PATH.read_text())
        self.assertEqual(app_profile["statistics"]["roaster_stats"], [])
        fits = {score_candidate(candidate(s), app_profile)["fit_score"] for s in SPELLINGS}
        self.assertEqual(len(fits), 1)
        self.assertEqual(fits, {score_candidate(candidate("Other"), app_profile)["fit_score"]})

        private_profile = json.loads(json.dumps(app_profile))
        private_profile["statistics"]["roaster_stats"] = [
            {"feature": "启程拓殖", "n": 4, "weighted_rating": 3.0},
        ]
        bonuses = {
            score_candidate(candidate(s), private_profile)["components"]["roaster_affinity_bonus"]
            for s in SPELLINGS
        }
        self.assertEqual(bonuses, {1.5})
        self.assertEqual(
            score_candidate(candidate("Terra Coffee"), private_profile)["components"]["roaster_affinity_bonus"],
            0.0,
        )


class SellerIntensityWordingTests(unittest.TestCase):
    def setUp(self) -> None:
        self.profile = json.loads(PROFILE_PATH.read_text())

    def test_only_the_exact_reviewed_phrases_qualify(self) -> None:
        for term in ("中低酸度", "中等酸度", "中低酸度咖啡", "非常甜"):
            self.assertTrue(is_seller_intensity_wording(term), term)
        for term in ("甜", "酸度", "高酸度", "非常甜的桃子", "中等酸度的柑橘"):
            self.assertFalse(is_seller_intensity_wording(term), term)

    def test_wording_is_not_reported_and_never_moves_fit_or_novelty(self) -> None:
        base = score_candidate(candidate("Any"), self.profile)
        with_wording = score_candidate(
            candidate("Any", descriptors=["blackcurrant", "中低酸度咖啡", "非常甜", "中等酸度", "中低酸度"]),
            self.profile,
        )
        self.assertEqual(with_wording["unmatched_descriptors"], [])
        self.assertEqual(with_wording["fit_score"], base["fit_score"])
        self.assertEqual(with_wording["novelty_score"], base["novelty_score"])
        self.assertEqual(with_wording["descriptor_categories"], base["descriptor_categories"])

    def test_truly_unknown_wording_stays_visible(self) -> None:
        row = score_candidate(candidate("Any", descriptors=["blackcurrant", "丁香", "未知风味词"]), self.profile)
        self.assertEqual(row["unmatched_descriptors"], ["丁香", "未知风味词"])


if __name__ == "__main__":
    unittest.main()
