from __future__ import annotations

import hashlib
import importlib.util
import json
import sys
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

from build_coffee_taste_dataset import RATING_LABELS
import evaluate_coffee_taste_prompts as evaluator
from portable_coffee_rank import (
    build_portable_profile,
    canonical_origin,
    canonical_process,
    compare_explorer_candidates,
    matched_terms,
    score_candidate,
    recommendation_reason,
    scorer_contract_version,
    validate_profile,
)


def observation(
    observation_id: str,
    *,
    name: str,
    roaster: str,
    origin: str,
    process: str,
    score: int,
    categories: list[str],
) -> dict:
    return {
        "id": observation_id,
        "entity_id": f"entity_{observation_id}",
        "source": "test",
        "source_ref": f"private:{observation_id}",
        "date": "2026-01-01",
        "coffee": {
            "roaster": roaster,
            "name": name,
            "origin": origin,
            "farm": "Private Farm",
            "variety": "Private Variety",
            "process": process,
        },
        "rating": {
            "label": RATING_LABELS[score],
            "score": score,
            "explicit": True,
        },
        "sensory": {
            "descriptors": [],
            "descriptor_origin": "test",
            "descriptor_categories": categories,
            "quality_signals": [],
            "claimed_quality_signals": [],
        },
        "user_note": "private first-person note",
        "context": {"brew_method": "private method"},
        "evidence": {
            "rating_weight": 1.0,
            "descriptor_weight": 1.0,
            "substantive_first_person_note": True,
            "limitations": [],
        },
        "provenance_refs": [f"private:{observation_id}"],
    }


class PortableCoffeeRankTests(unittest.TestCase):
    def test_app_export_synchronizes_swift_compiled_scorer_version(self) -> None:
        export_path = ROOT / "scripts" / "export_app_taste_profile.py"
        spec = importlib.util.spec_from_file_location("app_profile_export", export_path)
        assert spec and spec.loader
        exporter = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(exporter)
        with tempfile.TemporaryDirectory() as directory:
            swift = Path(directory) / "BeanExplorerScoring.swift"
            swift.write_text(
                'public static let compiledScorerVersion = "' + ("0" * 64) + '"\n'
            )
            with patch.object(exporter, "SWIFT_SCORER", swift):
                exporter.synchronize_compiled_scorer_version("a" * 64)
            self.assertIn('compiledScorerVersion = "' + ("a" * 64) + '"', swift.read_text())

    def test_refresh_stages_previous_profile_archive_once(self) -> None:
        refresh_path = (
            ROOT / ".claude" / "skills" / "coffee-taste" / "scripts"
            / "refresh_from_iphone.py"
        )
        spec = importlib.util.spec_from_file_location("refresh_archive", refresh_path)
        assert spec and spec.loader
        refresh = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(refresh)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            current, staged = root / "current", root / "staged"
            temp, private = root / "temp", root / "private"
            current.mkdir(); staged.mkdir(); temp.mkdir(); private.mkdir()
            old = {
                "profile_id": "old-profile", "scorer_version": "old-scorer",
                "evidence_base": {"rated_observations": 53},
            }
            new = {
                "profile_id": "new-profile", "scorer_version": "new-scorer",
                "evidence_base": {"rated_observations": 64},
            }
            for name, payload in (
                ("profile-prior.json", old),
                ("profile-parity-fixtures.json", {"old": True}),
                ("manifest.json", {"old": True}),
            ):
                (current / name).write_text(json.dumps(payload))
            (staged / "profile-prior.json").write_text(json.dumps(new))

            publication = refresh.stage_previous_profile_archive(
                current, staged, temp, private,
            )
            self.assertIsNotNone(publication)
            archive_stage, archive_target = publication
            self.assertEqual(archive_target, private / "profile_archives/old-profile")
            self.assertEqual(json.loads((archive_stage / "profile-prior.json").read_text()), old)
            metadata = json.loads((archive_stage / "archive-metadata.json").read_text())
            self.assertEqual(metadata["profile_id"], "old-profile")
            self.assertEqual(metadata["scorer_version"], "old-scorer")
            self.assertEqual(metadata["rated_observations"], 53)

            archive_target.mkdir(parents=True)
            (archive_target / "profile-prior.json").write_text(json.dumps(old))
            self.assertIsNone(refresh.stage_previous_profile_archive(
                current, staged, temp, private,
            ))

    def test_refresh_stages_complete_old_new_score_diff(self) -> None:
        refresh_path = (
            ROOT / ".claude" / "skills" / "coffee-taste" / "scripts"
            / "refresh_from_iphone.py"
        )
        spec = importlib.util.spec_from_file_location("refresh_score_diff", refresh_path)
        assert spec and spec.loader
        refresh = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(refresh)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            old, new = root / "old", root / "new"
            for skill, profile_id, scorer in (
                (old, "old-profile", "old-scorer"),
                (new, "new-profile", "new-scorer"),
            ):
                skill.mkdir()
                (skill / "profile-prior.json").write_text(json.dumps({
                    "profile_id": profile_id, "scorer_version": scorer,
                }))
            candidates = root / "candidates.json"
            candidates.write_text('{"candidates":[]}')
            base = {
                "excluded": [{"candidate_id": "b", "reason": "missing notes"}],
                "top_fit_candidates": ["a"], "frontier_pick": "a",
                "recommendation_reasons": {"top_fit_candidates": {"a": "because"}},
            }
            old_result = {**base, "ranking": [{
                "candidate_id": "a", "fit_score": 70.0, "novelty_score": 20.0,
            }]}
            new_result = {**base, "ranking": [{
                "candidate_id": "a", "fit_score": 71.0, "novelty_score": 18.0,
            }]}
            with patch.object(refresh, "_rank_with_skill", side_effect=[old_result, new_result]):
                publication = refresh.stage_profile_score_diff(
                    old, new, candidates, root, root / "private", {"added_brew_logs": 1},
                )
            self.assertIsNotNone(publication)
            staged, target = publication
            payload = json.loads(staged.read_text())
            self.assertEqual(payload["assessment_status"], "pending_reasoned_review")
            self.assertEqual(payload["changes"], [
                {
                    "candidate_id": "a",
                    "old": {"eligible": True, "rank": 1, "fit": 70.0, "novelty": 20.0},
                    "new": {"eligible": True, "rank": 1, "fit": 71.0, "novelty": 18.0},
                    "changed": True,
                },
                {
                    "candidate_id": "b",
                    "old": {"eligible": False, "rank": None, "fit": None, "novelty": None,
                            "exclusion_reason": "missing notes"},
                    "new": {"eligible": False, "rank": None, "fit": None, "novelty": None,
                            "exclusion_reason": "missing notes"},
                    "changed": False,
                },
            ])
            self.assertEqual(
                target,
                root / "private/profile_score_diffs/old-profile-to-new-profile.json",
            )

    def test_longest_phrase_and_candidate_aliases_are_deterministic(self) -> None:
        self.assertEqual(
            matched_terms(
                ["苹果花", "apple blossom", "杏仁", "almond"],
                {
                    "fruit.pome": ["apple", "苹果"],
                    "fruit.stone": ["杏"],
                    "floral": ["apple blossom", "苹果花"],
                    "cocoa_nut": ["almond", "杏仁"],
                },
            ),
            ["cocoa_nut", "floral"],
        )
        self.assertEqual(canonical_origin("巴拿马"), "Panama")
        self.assertEqual(canonical_process("二氧化碳浸渍水洗"), "Carbonic Maceration")

    def test_juiciness_aliases_are_recognized_but_unknown_songtang_fails_closed(self) -> None:
        self.assertEqual(
            matched_terms(
                ["果汁感", "juice-like"],
                self.profile["lexicon"]["quality_terms"],
            ),
            ["juiciness_positive"],
        )
        base = {
            "id": "base",
            "roaster": "Test",
            "name": "Test",
            "origin": "Ethiopia",
            "process": "Washed",
            "descriptors": ["orange"],
        }
        baseline = score_candidate(base, self.profile)
        aliased = score_candidate(
            {**base, "id": "aliased", "descriptors": ["orange", "果汁感", "松糖"]},
            self.profile,
        )
        self.assertEqual(aliased["unmatched_descriptors"], ["松糖"])
        self.assertEqual(aliased["fit_score"], baseline["fit_score"])
        self.assertEqual(aliased["novelty_score"], baseline["novelty_score"])

    def test_estate_signature_bonus_requires_strict_origin_estate_variety_match(self) -> None:
        base = {
            "id": "deborah",
            "roaster": "SAVAGE COFFEES",
            "name": "Afterglow",
            "origin": "Panama",
            "farm": "Finca Deborah",
            "variety": "Gesha",
            "process": "Natural",
            "descriptors": ["strawberry"],
        }
        matched = score_candidate(base, self.profile)
        self.assertEqual(matched["components"]["estate_signature_bonus"], 3.0)
        self.assertEqual(
            matched["estate_signature"]["id"],
            "finca_deborah_panama_gesha",
        )

        for change in (
            {"origin": "Colombia"},
            {"farm": "Don Eduardo Estate"},
            {"variety": "Catuai"},
        ):
            candidate = {**base, **change}
            scored = score_candidate(candidate, self.profile)
            self.assertEqual(scored["components"]["estate_signature_bonus"], 0.0)
            self.assertIsNone(scored["estate_signature"])

    def test_bare_chinese_deborah_name_matches_only_with_panama_gesha(self) -> None:
        base = {
            "id": "deborah_chinese_cached_extract",
            "roaster": "SAVAGE COFFEES",
            "name": "巴拿马 黛博拉 Afterglow 瑰夏",
            "origin": "巴拿马",
            "farm": "",
            "variety": "瑰夏",
            "process": "传统日晒",
            "descriptors": ["香槟", "草莓", "奶油"],
        }
        matched = score_candidate(base, self.profile)
        self.assertEqual(matched["components"]["estate_signature_bonus"], 3.0)
        self.assertEqual(
            matched["estate_signature"]["id"],
            "finca_deborah_panama_gesha",
        )

        for change in (
            {"origin": "哥伦比亚"},
            {"name": "巴拿马 黛博拉 Afterglow Catuai", "variety": "Catuai"},
        ):
            scored = score_candidate({**base, **change}, self.profile)
            self.assertEqual(scored["components"]["estate_signature_bonus"], 0.0)
            self.assertIsNone(scored["estate_signature"])

    def test_tier_one_signature_bonus_is_capped_and_not_stacked(self) -> None:
        candidate = {
            "id": "las_margaritas_sudan_rume",
            "roaster": "Any Roaster",
            "name": "CGLE Las Margaritas Sudan Rume",
            "origin": "Colombia",
            "farm": "Las Margaritas Farm",
            "variety": "Sudan Rume",
            "process": "Natural",
            "descriptors": ["orange"],
        }
        scored = score_candidate(candidate, self.profile)
        self.assertEqual(scored["components"]["estate_signature_bonus"], 4.0)
        self.assertEqual(
            scored["estate_signature"]["id"],
            "cgle_las_margaritas_sudan_rume",
        )

    def setUp(self) -> None:
        self.observations = [
            observation(
                "secret_citrus",
                name="Secret Citrus Coffee",
                roaster="Known Roaster",
                origin="Ethiopia",
                process="Washed",
                score=3,
                categories=["fruit.citrus"],
            ),
            observation(
                "secret_berry",
                name="Secret Berry Coffee",
                roaster="Known Roaster",
                origin="Ethiopia",
                process="Natural",
                score=2,
                categories=["fruit.berry"],
            ),
            observation(
                "secret_lower",
                name="Secret Lower Coffee",
                roaster="Other Roaster",
                origin="Colombia",
                process="Washed",
                score=1,
                categories=["floral"],
            ),
        ]
        self.profile = build_portable_profile(
            self.observations,
            dataset_generated_at="2026-07-25T00:00:00+00:00",
            scorer_version="test-scorer",
        )

    def test_export_contains_sufficient_statistics_but_no_raw_rows(self) -> None:
        serialized = json.dumps(self.profile, ensure_ascii=False)
        forbidden_keys = {
            "observations",
            "coffee",
            "source_ref",
            "date",
            "user_note",
            "context",
            "evidence",
            "provenance_refs",
        }

        def keys(value: object) -> set[str]:
            if isinstance(value, dict):
                return set(value).union(*(keys(item) for item in value.values()))
            if isinstance(value, list):
                return set().union(*(keys(item) for item in value))
            return set()

        self.assertEqual(self.profile["mode"], "portable_profile")
        self.assertIn("category_stats", self.profile["statistics"])
        self.assertIn("origin_stats", self.profile["statistics"])
        self.assertIn("process_stats", self.profile["statistics"])
        self.assertIn("roaster_stats", self.profile["statistics"])
        self.assertNotIn("observations", self.profile)
        self.assertNotIn("secret_citrus", serialized)
        self.assertNotIn("Secret Citrus Coffee", serialized)
        self.assertNotIn("private first-person note", serialized)
        self.assertNotIn("private method", serialized)
        self.assertNotIn("2026-01-01", serialized)
        self.assertEqual(forbidden_keys.intersection(keys(self.profile)), set())

    def test_portable_profile_fit_matches_private_profile_component(self) -> None:
        candidate = {
            "id": "candidate_new",
            "roaster": "Known Roaster",
            "name": "Unseen Coffee",
            "origin": "Ethiopia",
            "farm": "Unseen Farm",
            "variety": "74158",
            "process": "Washed",
            "descriptors": ["orange", "strawberry"],
        }
        private = evaluator.candidate_prior(
            candidate,
            evaluator.build_evidence_packet(self.observations),
            self.observations,
            portable_profile=self.profile,
        )["deterministic_prior"]
        portable = score_candidate(candidate, self.profile)

        self.assertEqual(portable["score_mode"], "portable_profile")
        self.assertEqual(portable["profile_fit_score"], private["profile_fit_score"])
        self.assertEqual(
            portable["profile_novelty_score"],
            private["profile_novelty_score"],
        )
        self.assertIsNone(portable["history_adjustment"])
        self.assertIsNone(portable["personalized_fit_score"])

    def test_private_history_changes_personalized_not_profile_fit(self) -> None:
        candidate = {
            "id": "candidate_known",
            "roaster": "Known Roaster",
            "name": "Secret Citrus Coffee",
            "origin": "Ethiopia",
            "farm": "Private Farm",
            "variety": "Private Variety",
            "process": "Washed",
            "descriptors": ["orange"],
        }
        private = evaluator.candidate_prior(
            candidate,
            evaluator.build_evidence_packet(self.observations),
            self.observations,
            portable_profile=self.profile,
        )["deterministic_prior"]
        portable = score_candidate(candidate, self.profile)

        self.assertEqual(portable["profile_fit_score"], private["profile_fit_score"])
        self.assertGreater(private["fit_score"], portable["profile_fit_score"])
        self.assertIsNone(portable["history_adjustment"])

    def test_remote_family_mapping_is_ignored_even_when_allowlisted(self) -> None:
        profile = build_portable_profile(
            self.observations,
            dataset_generated_at="remote-mapping-test",
            scorer_version=scorer_contract_version(),
        )
        state = {
            "is_confirmed": True,
            "confirmed_fields": ["roaster", "name", "origin", "process", "flavor_notes"],
            "field_provenance": {key: "extracted" for key in ("roaster", "name", "origin", "process", "flavor_notes")},
            "unresolved_fields": [],
        }
        remote_only = {
            **state, "id": "remote", "roaster": "R", "name": "Remote",
            "origin": "Ethiopia", "process": "Washed", "descriptors": ["silky"],
            "pre_matched_families": ["fruit.citrus"],
        }
        local = {**remote_only, "id": "local", "descriptors": ["strawberry"]}
        result = compare_explorer_candidates([remote_only, local], profile)
        self.assertIn(
            {"candidate_id": "remote", "reason": "Add at least one seller flavor note recognized by the profile."},
            result["excluded"],
        )

        local_wins = {**remote_only, "id": "local", "descriptors": ["strawberry"]}
        result = compare_explorer_candidates([local_wins], profile)
        self.assertEqual(result["ranking"][0]["descriptor_categories"], ["fruit.berry"])

        invalid = {**remote_only, "id": "invalid", "pre_matched_families": ["not.in.profile"]}
        result = compare_explorer_candidates([invalid, local], profile)
        self.assertIn(
            {"candidate_id": "invalid", "reason": "Add at least one seller flavor note recognized by the profile."},
            result["excluded"],
        )

    def test_non_top_generic_reason_never_claims_highest_fit_band(self) -> None:
        row = score_candidate({
            "id": "ordinary", "roaster": "R", "name": "Ordinary",
            "origin": "Colombia", "process": "Washed", "descriptors": ["tea"],
        }, self.profile)
        reason = recommendation_reason(row, frontier=False)
        self.assertNotIn("highest-fit", reason)
        self.assertIn("Seller notes are claims", reason)

    def test_export_requires_explicit_destination(self) -> None:
        exporter = ROOT / ".claude/skills/coffee-taste/scripts/export_portable_skill.py"
        with tempfile.TemporaryDirectory() as directory:
            completed = subprocess.run(
                [sys.executable, str(exporter)],
                cwd=directory,
                capture_output=True,
                text=True,
            )
            self.assertEqual(completed.returncode, 2)
            self.assertIn("required: --out", completed.stderr)
            self.assertEqual(list(Path(directory).iterdir()), [])

    def test_exported_skill_is_self_contained_and_scorer_bound(self) -> None:
        exporter_path = (
            ROOT / ".claude" / "skills" / "coffee-taste" / "scripts"
            / "export_portable_skill.py"
        )
        spec = importlib.util.spec_from_file_location(
            "export_portable_skill",
            exporter_path,
        )
        assert spec and spec.loader
        exporter = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(exporter)

        with tempfile.TemporaryDirectory() as directory:
            out = Path(directory) / "gos-coffee-taste"
            result = exporter.export_skill(
                {
                    "generated_at": "2026-07-25T00:00:00+00:00",
                    "observations": self.observations,
                },
                out,
            )
            expected = {
                "SKILL.md",
                "export-manifest.json",
                "profile-snapshot.md",
                "profile-prior.json",
                "references/scoring-method.md",
                "references/prestige-regions-estates.md",
                "scripts/rank_candidates.py",
                "scripts/refresh_from_iphone.py",
            }
            self.assertEqual(set(result["files"]), expected)
            exported = json.loads((out / "profile-prior.json").read_text())
            self.assertEqual(exported["scorer_version"], result["scorer_version"])
            self.assertEqual(exported["scorer_version"], scorer_contract_version())
            self.assertFalse(exported["privacy"]["contains_raw_observations"])
            self.assertFalse(exported["privacy"]["history_adjustment_available"])
            self.assertEqual(exported["statistics"]["roaster_stats"], [])
            self.assertNotIn("覆盖的烘焙商", (out / "profile-snapshot.md").read_text())
            manifest = json.loads((out / "export-manifest.json").read_text())
            self.assertEqual(manifest["source_project"], "coffee-taste-journal")
            self.assertNotIn(str(ROOT), json.dumps(manifest))
            self.assertEqual(manifest["profile_id"], exported["profile_id"])
            self.assertEqual(
                manifest["scorer_contract_version"],
                scorer_contract_version(),
            )
            for name, digest in manifest["files"].items():
                self.assertEqual(
                    hashlib.sha256((out / name).read_bytes()).hexdigest(),
                    digest,
                )

            state = {
                "is_confirmed": True,
                "confirmed_fields": ["roaster", "name", "origin", "process", "flavor_notes"],
                "field_provenance": {
                    "roaster": "userEntered", "name": "userEntered",
                    "origin": "userEntered", "process": "userEntered",
                    "flavor_notes": "userEntered",
                },
                "unresolved_fields": [],
            }
            candidates = [
                {
                    **state, "id": "scored", "roaster": "R", "name": "Known",
                    "origin": "Ethiopia", "process": "Washed", "descriptors": ["orange"],
                },
                {
                    **state, "id": "excluded", "roaster": "R", "name": "Unknown",
                    "origin": "Ethiopia", "process": "Washed", "descriptors": ["silky"],
                },
                {
                    "id": "missing-provenance", "roaster": "R", "name": "No proof",
                    "origin": "Ethiopia", "process": "Washed", "descriptors": ["orange"],
                    "is_confirmed": True,
                },
            ]
            candidate_path = Path(directory) / "candidates.json"
            candidate_path.write_text(json.dumps({"candidates": candidates}))
            cli = subprocess.run(
                [sys.executable, str(out / "scripts/rank_candidates.py"),
                 "--profile", str(out / "profile-prior.json"),
                 "--candidates", str(candidate_path)],
                check=True, capture_output=True, text=True,
            )
            cli_result = json.loads(cli.stdout)
            self.assertEqual(cli_result, compare_explorer_candidates(candidates, exported))
            self.assertIn(
                {"candidate_id": "missing-provenance", "reason": "Confirm every field used by the scorer."},
                cli_result["excluded"],
            )

    def test_every_publication_failure_rolls_back_generation(self) -> None:
        refresh_path = (
            ROOT / ".claude" / "skills" / "coffee-taste" / "scripts"
            / "refresh_from_iphone.py"
        )
        spec = importlib.util.spec_from_file_location("refresh_from_iphone", refresh_path)
        assert spec and spec.loader
        refresh = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(refresh)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            live_app, live_skill = root / "live-app", root / "live-skill"
            staged_app, staged_skill = root / "staged-app", root / "staged-skill"
            for path in (live_app, live_skill, staged_app, staged_skill):
                path.mkdir()
            (live_app / "old.txt").write_text("old-app")
            (live_app / "stale.txt").write_text("must disappear")
            (live_skill / "old.txt").write_text("old-skill")
            (staged_app / "new.txt").write_text("new-app")
            (staged_skill / "new.txt").write_text("new-skill")
            journal = root / "transaction.json"

            for fail_after in (1, 2):
                with self.assertRaisesRegex(RuntimeError, "injected publication failure"):
                    refresh.publish_generation(
                        [(staged_app, live_app), (staged_skill, live_skill)],
                        journal=journal,
                        fail_after_swap=fail_after,
                    )
                self.assertEqual(
                    sorted(path.name for path in live_app.iterdir()),
                    ["old.txt", "stale.txt"],
                )
                self.assertEqual((live_skill / "old.txt").read_text(), "old-skill")
                self.assertFalse(journal.exists())

            refresh.publish_generation(
                [(staged_app, live_app), (staged_skill, live_skill)],
                journal=journal,
            )
            self.assertEqual(sorted(path.name for path in live_app.iterdir()), ["new.txt"])
            self.assertEqual(sorted(path.name for path in live_skill.iterdir()), ["new.txt"])

            # Simulate an uncatchable termination after each completed switch.
            # The next invocation must restore the entire preceding generation.
            import shutil
            for switched_count in (1, 2):
                transaction = f"crash-{switched_count}"
                entries = []
                crash_app = root / f"crash-app-{switched_count}"
                crash_skill = root / f"crash-skill-{switched_count}"
                crash_app.mkdir()
                crash_skill.mkdir()
                (crash_app / "crash.txt").write_text("crash-app-generation")
                (crash_skill / "crash.txt").write_text("crash-skill-generation")
                for staged, live in ((crash_app, live_app), (crash_skill, live_skill)):
                    incoming = live.parent / f".{live.name}.incoming-{transaction}"
                    previous = live.parent / f".{live.name}.previous-{transaction}"
                    shutil.copytree(staged, incoming)
                    entries.append({
                        "target": str(live), "incoming": str(incoming),
                        "previous": str(previous), "had_target": True,
                    })
                journal.write_text(json.dumps({
                    "schema_version": 2, "phase": "switching", "entries": entries,
                }))
                for row in entries[:switched_count]:
                    Path(row["target"]).replace(Path(row["previous"]))
                    Path(row["incoming"]).replace(Path(row["target"]))
                refresh.recover_publication(journal)
                self.assertEqual(sorted(path.name for path in live_app.iterdir()), ["new.txt"])
                self.assertEqual(sorted(path.name for path in live_skill.iterdir()), ["new.txt"])
                self.assertFalse(journal.exists())

            # Once the committed marker is durable, cleanup interruption must
            # finish forward and retain an entirely new generation.
            entries = []
            for label, live in (("committed-app", live_app), ("committed-skill", live_skill)):
                incoming = live.parent / f".{live.name}.incoming-committed"
                previous = live.parent / f".{live.name}.previous-committed"
                incoming.mkdir()
                (incoming / "committed.txt").write_text(label)
                live.replace(previous)
                incoming.replace(live)
                entries.append({
                    "target": str(live), "incoming": str(incoming),
                    "previous": str(previous), "had_target": True,
                })
            # Simulate termination after only one rollback artifact was cleaned.
            shutil.rmtree(Path(entries[0]["previous"]))
            journal.write_text(json.dumps({
                "schema_version": 2, "phase": "committed", "entries": entries,
            }))
            refresh.recover_publication(journal)
            self.assertEqual((live_app / "committed.txt").read_text(), "committed-app")
            self.assertEqual((live_skill / "committed.txt").read_text(), "committed-skill")
            self.assertFalse(journal.exists())

    def test_profile_digest_rejects_tampering(self) -> None:
        validate_profile(self.profile)
        tampered = json.loads(json.dumps(self.profile))
        tampered["scoring"]["fit_weights"]["sensory"] = 0.5
        with self.assertRaisesRegex(ValueError, "digest mismatch"):
            validate_profile(tampered)


if __name__ == "__main__":
    unittest.main()
