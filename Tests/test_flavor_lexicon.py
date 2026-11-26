from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

from build_coffee_taste_dataset import CATEGORY_TERMS, LEGACY_CATEGORY_TERMS, category_matches
from coffee_flavor_lexicon import (
    CURATED_FLAVOR_CONCEPTS,
    REVIEWED_SELLER_ALIAS_SETS,
    CuratedFlavorConcept,
    ReviewedFlavorAliasSet,
    merge_category_terms,
    curated_concepts_by_uri,
    validate_curated_concepts,
    validate_reviewed_alias_sets,
)
from crawl_flavor_lexicon_candidates import build_report, parse_payload
from check_flavor_coverage import checked_flavor_cases
from portable_coffee_rank import SELLER_INTENSITY_WORDING


def binding(
    uri: str,
    english: str,
    *,
    chinese: str | None = None,
    alternate_english: str | None = None,
) -> dict:
    row = {
        "fruit": {"type": "uri", "value": uri},
        "en": {"type": "literal", "xml:lang": "en", "value": english},
    }
    if chinese:
        row["zh"] = {"type": "literal", "xml:lang": "zh", "value": chinese}
    if alternate_english:
        row["altEn"] = {
            "type": "literal", "xml:lang": "en", "value": alternate_english,
        }
    return row


class FlavorLexiconTests(unittest.TestCase):
    def test_independent_market_vocabulary_and_contrast_contract(self) -> None:
        cases = checked_flavor_cases(CATEGORY_TERMS)
        self.assertGreaterEqual(len(cases), 150)
        for case in cases:
            with self.subTest(descriptor=case["descriptor"]):
                self.assertEqual(category_matches([case["descriptor"]]), case["expected_families"])

    def test_coverage_gate_rejects_a_missing_or_misclassified_common_alias(self) -> None:
        vocabulary = {family: list(terms) for family, terms in CATEGORY_TERMS.items()}
        vocabulary["fruit.tropical"].remove("凤梨")
        with self.assertRaisesRegex(ValueError, "reviewed flavor coverage failed"):
            checked_flavor_cases(vocabulary)
        vocabulary["fruit.citrus"].append("凤梨")
        with self.assertRaisesRegex(ValueError, "reviewed flavor coverage failed"):
            checked_flavor_cases(vocabulary)

    def test_curated_aliases_validate_and_extend_only_known_families(self) -> None:
        validate_curated_concepts()
        self.assertGreaterEqual(len(CURATED_FLAVOR_CONCEPTS), 50)
        self.assertTrue(CURATED_FLAVOR_CONCEPTS[0].uri.rsplit("/", 1)[-1].startswith("c_"))
        self.assertEqual(set(CATEGORY_TERMS), set(LEGACY_CATEGORY_TERMS))
        self.assertIn("star fruit", CATEGORY_TERMS["fruit.tropical"])
        self.assertIn("奇异果", CATEGORY_TERMS["fruit.tropical"])
        self.assertIn("blackcurrant", CATEGORY_TERMS["fruit.berry"])
        self.assertIn("kumquat", CATEGORY_TERMS["fruit.citrus"])
        self.assertIn("quince", CATEGORY_TERMS["fruit.pome"])

    def test_reviewed_seller_aliases_cover_discover_unmatched_terms(self) -> None:
        validate_reviewed_alias_sets()
        self.assertEqual(len(REVIEWED_SELLER_ALIAS_SETS), 10)
        expected = {
            "蜜饯橙皮": "fruit.citrus",
            "成熟核果": "fruit.stone",
            "帚石楠": "floral",
            "马里恩莓": "fruit.berry",
            "红莓": "fruit.berry",
            "煎茶": "tea",
            "水蜜桃莉": "fruit.stone",
            "ginger": "spice_herbal",
            "姜": "spice_herbal",
            "生姜": "spice_herbal",
            "黄姜": "spice_herbal",
            "甜黄姜": "spice_herbal",
            "lilac": "floral",
            "丁香花": "floral",
            "紫丁香": "floral",
            "杏儿": "fruit.stone",
        }
        for alias, family in expected.items():
            self.assertIn(alias, CATEGORY_TERMS[family])

    def test_ambiguous_or_embedded_glyphs_stay_out_of_flavor_families(self) -> None:
        self.assertNotIn("丁香", {term for terms in CATEGORY_TERMS.values() for term in terms})
        self.assertEqual(category_matches(["丁香"]), [])
        self.assertEqual(category_matches(["杏仁"]), ["cocoa_nut"])
        self.assertEqual(category_matches(["姜黄"]), [])
        self.assertEqual(category_matches(["姜花"]), [])
        self.assertEqual(category_matches(["gingerbread"]), [])

    def test_seller_intensity_wording_is_not_a_flavor_family(self) -> None:
        for dimension, terms in SELLER_INTENSITY_WORDING.items():
            for term in terms:
                with self.subTest(dimension=dimension, term=term):
                    self.assertEqual(category_matches([term]), [])

    def test_reviewed_seller_aliases_require_provenance_and_fail_on_conflict(self) -> None:
        with self.assertRaisesRegex(ValueError, "provenance and rationale"):
            validate_reviewed_alias_sets((
                ReviewedFlavorAliasSet("fruit.berry", ("alias",), "", ""),
            ))
        conflicting = (
            ReviewedFlavorAliasSet("fruit.berry", ("collision",), "source", "reason"),
            ReviewedFlavorAliasSet("fruit.citrus", ("collision",), "source", "reason"),
        )
        with self.assertRaisesRegex(ValueError, "conflicting families"):
            validate_reviewed_alias_sets(conflicting)

    def test_conflicting_curated_aliases_fail_closed(self) -> None:
        concepts = (
            CuratedFlavorConcept("one", "fruit.berry", ("collision",)),
            CuratedFlavorConcept("two", "fruit.citrus", ("collision",)),
        )
        with self.assertRaisesRegex(ValueError, "conflicting families"):
            validate_curated_concepts(concepts)
        with self.assertRaisesRegex(ValueError, "conflicting families"):
            merge_category_terms(LEGACY_CATEGORY_TERMS, concepts)

    def test_equivalent_prefixed_concept_ids_fail_closed(self) -> None:
        concepts = (
            CuratedFlavorConcept("123", "fruit.berry", ("one",)),
            CuratedFlavorConcept("c_123", "fruit.berry", ("two",)),
        )
        with self.assertRaisesRegex(ValueError, "duplicate curated concept"):
            validate_curated_concepts(concepts)

    def test_parser_deduplicates_labels_and_keeps_missing_optional_chinese(self) -> None:
        uri = "http://aims.fao.org/aos/agrovoc/c_example"
        payload = {
            "results": {
                "bindings": [
                    binding(uri, "example fruits", alternate_english="example fruit"),
                    binding(uri, "example fruits", chinese="示例水果"),
                ]
            }
        }
        parsed = parse_payload(payload)
        self.assertEqual(len(parsed), 1)
        self.assertEqual(parsed[0]["preferred_labels"]["en"], ["example fruits"])
        self.assertEqual(parsed[0]["preferred_labels"]["zh"], ["示例水果"])
        self.assertEqual(parsed[0]["alternate_labels"]["en"], ["example fruit"])

    def test_parser_rejects_malformed_source_response(self) -> None:
        with self.assertRaisesRegex(ValueError, "results.bindings"):
            parse_payload({})
        with self.assertRaisesRegex(ValueError, "fruit URI or English label"):
            parse_payload({"results": {"bindings": [{}]}})

    def test_report_separates_reviewed_and_deferred_concepts(self) -> None:
        fruit_concepts = list(curated_concepts_by_uri(collection="fruit").values())
        rows = [
            binding(concept.uri, concept.aliases[0])
            for concept in fruit_concepts
        ]
        rows.append(binding("http://aims.fao.org/aos/agrovoc/c_deferred", "olive"))
        report = build_report({"results": {"bindings": rows}})
        self.assertEqual(
            report["summary"]["accepted_concepts"], len(fruit_concepts)
        )
        self.assertEqual(report["summary"]["deferred_concepts"], 1)
        deferred = next(
            item for item in report["concepts"]
            if item["uri"].endswith("c_deferred")
        )
        self.assertEqual(deferred["review_status"], "deferred")
        self.assertIsNone(deferred["family"])
        self.assertEqual(deferred["curated_aliases"], [])


if __name__ == "__main__":
    unittest.main()
