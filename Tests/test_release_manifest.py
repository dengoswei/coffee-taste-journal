from __future__ import annotations

import hashlib
import importlib.util
import json
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
INSTALLER = ROOT / "scripts/install_reviewed_coffee_release.py"
SPEC = importlib.util.spec_from_file_location("release_installer", INSTALLER)
assert SPEC and SPEC.loader
release_installer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(release_installer)
AUDIT = ROOT / "scripts/audit_coffee_release_privacy.py"
AUDIT_SPEC = importlib.util.spec_from_file_location("release_privacy_audit", AUDIT)
assert AUDIT_SPEC and AUDIT_SPEC.loader
release_privacy_audit = importlib.util.module_from_spec(AUDIT_SPEC)
AUDIT_SPEC.loader.exec_module(release_privacy_audit)


class ReleaseManifestBindingTests(unittest.TestCase):
    def test_privacy_scan_covers_individual_identity_short_nonstring_and_unicode_forms(self) -> None:
        dataset = {"observations": [{
            "id": "x", "entity_id": 7, "source_ref": "r", "date": None,
            "coffee": {"roaster": "Ｒ", "name": "é", "farm": "F", "variety": "1"},
            "user_note": "ok", "context": {"ratio": 2, "iced": False},
            "provenance_refs": ["p"],
        }], "entities": []}
        values = release_privacy_audit.protected_values(dataset)
        self.assertIn(("observations[0].coffee.roaster", "Ｒ"), values)
        self.assertIn(("observations[0].context", "2"), values)
        self.assertIn(("observations[0].context", "false"), values)
        self.assertTrue(any(len(encoded) < 8 for _, encoded in release_privacy_audit.encoded_forms("x")))
        forms = dict(release_privacy_audit.normalized_forms("Ｒ"))
        self.assertEqual(forms["nfkc"], "R")
        self.assertIn("nfc", dict(release_privacy_audit.normalized_forms("e\u0301")))

    def test_injected_private_values_are_unapproved_in_every_release_artifact_class(self) -> None:
        protected_fields = (
            "coffee.roaster", "coffee.name", "coffee.farm", "coffee.variety",
            "coffee_identity", "id", "entity_id", "source_ref", "date",
            "user_note", "context", "provenance_refs",
        )
        artifact_classes = (
            "profile-prior.json", "profile-canonical.json", "profile-snapshot.md",
            "references/scoring-method.md", "scripts/rank_candidates.py", "Coffee Journal",
        )
        for field in protected_fields:
            injected = f"private-injection-{field}"
            for artifact in artifact_classes:
                with self.subTest(field=field, artifact=artifact):
                    self.assertIsNone(release_privacy_audit.adjudicate_collision(
                        injected, artifact, {}, {},
                    ))

    def test_end_to_end_privacy_sentinel_matrix_uses_live_audit_matcher(self) -> None:
        dataset = {
            "observations": [{
                "id": "obs", "entity_id": "entity", "source_ref": "source",
                "date": "2026-01-01", "coffee": {
                    "roaster": "R", "name": "N", "farm": "F", "variety": "V",
                }, "user_note": "note", "context": {}, "provenance_refs": ["ref"],
            }],
            "entities": [{
                "entity_id": "entity", "observation_ids": ["obs"],
                "coffee": {"roaster": "R", "name": "N", "farm": "F", "variety": "V"},
            }],
        }
        private_strings = release_privacy_audit.protected_values(dataset)
        skill_files = {"profile-prior.json": "a", "scripts/rank_candidates.py": "b"}
        app_files = {"Coffee Journal": "c", "manifest.json": "d"}
        result = release_privacy_audit.run_sentinel_injection_tests(
            private_strings, skill_files, app_files,
        )
        self.assertEqual(result["status"], "passed")
        self.assertIn("entities[].observation_ids", result["field_classes"])
        self.assertEqual(result["artifact_paths"], [
            "skill:profile-prior.json", "skill:scripts/rank_candidates.py",
            "app:Coffee Journal", "app:manifest.json",
        ])
        self.assertEqual(
            result["case_count"],
            len(result["field_classes"])
            * len(result["artifact_paths"])
            * len(result["encodings"]),
        )

    def test_same_scope_gate_cannot_be_replayed_for_another_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "release.json"
            manifest.write_text('{"generation":1}')
            prereg = root / "prereg.json"
            prereg.write_text(json.dumps({"inputs": [{
                "path": "release.json",
                "sha256": hashlib.sha256(manifest.read_bytes()).hexdigest(),
            }]}))
            gate = root / "gate.json"
            gate.write_text(json.dumps({"preregistration": str(prereg)}))

            release_installer.require_gate_manifest_binding(gate, manifest, root=root)
            manifest.write_text('{"generation":2}')
            with self.assertRaisesRegex(SystemExit, "not bound"):
                release_installer.require_gate_manifest_binding(gate, manifest, root=root)

    def test_gate_for_same_scope_without_manifest_input_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "release.json"
            manifest.write_text("{}")
            prereg = root / "prereg.json"
            prereg.write_text(json.dumps({"inputs": []}))
            gate = root / "gate.json"
            gate.write_text(json.dumps({"preregistration": str(prereg)}))
            with self.assertRaisesRegex(SystemExit, "not bound"):
                release_installer.require_gate_manifest_binding(gate, manifest, root=root)

    def test_development_signature_requires_exact_nested_results_and_metadata(self) -> None:
        results = [{"path": ".", "exit_code": 0, "output": "<APP>: valid on disk\n"}]
        metadata = {"bundle_id": "com.dengos.CoffeeJournal"}
        expected = {**metadata, "verification_results": results}
        with patch.object(release_installer, "signature_verification_results", return_value=results), \
             patch.object(release_installer, "signing_metadata", return_value=metadata):
            release_installer.verify_development_signature(Path("Coffee Journal.app"), expected)

        with patch.object(release_installer, "signature_verification_results", return_value=[
            {"path": ".", "exit_code": 1, "output": "invalid"}
        ]):
            with self.assertRaisesRegex(SystemExit, "signature verification failed"):
                release_installer.verify_development_signature(Path("Coffee Journal.app"), expected)
        with patch.object(release_installer, "signature_verification_results", return_value=[
            {"path": ".", "exit_code": 0, "output": "different"}
        ]):
            with self.assertRaisesRegex(SystemExit, "Exact nested signature results"):
                release_installer.verify_development_signature(Path("Coffee Journal.app"), expected)

    def test_installed_identity_requires_release_unique_source_identity(self) -> None:
        expected = {
            "bundle_id": "com.dengos.CoffeeJournal", "bundle_version": "1",
            "short_version": "0.1.0", "release_source_identity": "release-abc",
        }

        def fake_run(command):
            if "--json-output" in command:
                output = Path(command[command.index("--json-output") + 1])
                output.write_text(json.dumps({"result": {"apps": [{
                    "bundleIdentifier": expected["bundle_id"],
                    "bundleVersion": expected["bundle_version"],
                    "version": expected["short_version"],
                }]}}))

        challenge = {}

        def capture_challenge(_device, source, _destination):
            challenge.update(json.loads(source.read_text()))

        def matching_copy(_device, _source, destination):
            destination.write_text(json.dumps({
                "nonce": challenge["nonce"],
                "release_source_identity": "release-abc",
            }))

        with patch.object(release_installer, "run", side_effect=fake_run), \
             patch.object(release_installer, "terminate_app") as terminate, \
             patch.object(release_installer, "copy_to_phone", side_effect=capture_challenge), \
             patch.object(release_installer, "copy_phone_path", side_effect=matching_copy):
            release_installer.verify_installed_identity("device", expected)
            terminate.assert_called_once_with("device")

        def stale_copy(_device, _source, destination):
            destination.write_text(json.dumps({"release_source_identity": "stale"}))

        with patch.object(release_installer, "run", side_effect=fake_run), \
             patch.object(release_installer, "terminate_app"), \
             patch.object(release_installer, "copy_to_phone"), \
             patch.object(release_installer, "copy_phone_path", side_effect=stale_copy), \
             patch.object(release_installer.time, "sleep"):
            with self.assertRaisesRegex(SystemExit, "challenge receipt"):
                release_installer.verify_installed_identity("device", expected)

    def test_terminate_app_resolves_pid_before_termination(self) -> None:
        commands = []

        def fake_subprocess(command, **_kwargs):
            commands.append(command)
            if "processes" in command:
                output = Path(command[command.index("--json-output") + 1])
                output.write_text(json.dumps({"result": {"runningProcesses": [
                    {"executable": "file:///usr/libexec/unrelated", "processIdentifier": 1},
                    {"executable": "file:///x/Coffee%20Journal.app/Coffee%20Journal", "processIdentifier": 42},
                ]}}))
            return subprocess.CompletedProcess(command, 0)

        with patch.object(release_installer.subprocess, "run", side_effect=fake_subprocess):
            release_installer.terminate_app("device")
        self.assertEqual(len(commands), 2)
        self.assertEqual(commands[1][-2:], ["--pid", "42"])

    def test_phone_store_mismatch_at_every_boundary_restores_exact_snapshot(self) -> None:
        boundaries = ("prepared", "skill_installed", "app_installed", "identity_verified", "verified")
        for boundary in boundaries:
            with self.subTest(boundary=boundary), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                before = root / "before.json"; before.write_text('{"value":"original"}')
                state = {"content": '{"value":"changed"}', "restores": 0}

                def fake_copy(_device, destination):
                    destination.write_text(state["content"])

                def fake_restore(_device, source, destination):
                    self.assertEqual(source, before)
                    self.assertEqual(destination, release_installer.DEVICE_STORE)
                    state["content"] = source.read_text()
                    state["restores"] += 1

                with patch.object(release_installer, "copy_phone_store", side_effect=fake_copy), \
                     patch.object(release_installer, "copy_to_phone", side_effect=fake_restore), \
                     patch.object(release_installer, "terminate_app"):
                    result = release_installer.preserve_phone_store(
                        "device", before, hashlib.sha256(before.read_bytes()).hexdigest()
                    )
                self.assertEqual(result, hashlib.sha256(before.read_bytes()).hexdigest())
                self.assertEqual(state, {"content": '{"value":"original"}', "restores": 1})

    def test_phone_store_missing_or_unreadable_is_restored_and_snapshot_is_authenticated(self) -> None:
        for broken in (None, "not-json"):
            with self.subTest(broken=broken), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                before = root / "before.json"
                before.write_text('{"value":"original"}')
                state = {"content": broken}

                def fake_copy(_device, destination):
                    if state["content"] is None:
                        raise subprocess.CalledProcessError(1, ["copy"])
                    destination.write_text(state["content"])

                def fake_restore(_device, source, _destination):
                    state["content"] = source.read_text()

                with patch.object(release_installer, "copy_phone_store", side_effect=fake_copy), \
                     patch.object(release_installer, "copy_to_phone", side_effect=fake_restore), \
                     patch.object(release_installer, "terminate_app") as terminate:
                    release_installer.preserve_phone_store(
                        "device", before, hashlib.sha256(before.read_bytes()).hexdigest(),
                    )
                terminate.assert_called_once_with("device")
                self.assertEqual(state["content"], '{"value":"original"}')

        with tempfile.TemporaryDirectory() as directory:
            before = Path(directory) / "before.json"
            before.write_text('{"value":"tampered"}')
            with self.assertRaisesRegex(SystemExit, "snapshot hash"):
                release_installer.preserve_phone_store("device", before, "0" * 64)

    def test_exhaustive_tree_rejects_extras_and_symlinks(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            payload = root / "payload.txt"
            payload.write_text("approved")
            expected = {"payload.txt": hashlib.sha256(payload.read_bytes()).hexdigest()}
            release_installer.verify_group(root, expected, exhaustive=True)
            (root / "extra.txt").write_text("unreviewed")
            with self.assertRaisesRegex(SystemExit, "extras"):
                release_installer.verify_group(root, expected, exhaustive=True)
            (root / "extra.txt").unlink()
            (root / "link.txt").symlink_to(payload)
            with self.assertRaisesRegex(SystemExit, "symlink"):
                release_installer.verify_group(root, expected, exhaustive=True)

    def test_install_resumes_after_device_install_interruption(self) -> None:
        class FakeRefresh:
            @staticmethod
            def _durable_write_json(path, payload):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(payload))

            @staticmethod
            def _durable_unlink(path):
                path.unlink()

            @staticmethod
            def publish_generation(rows, journal):
                source, target = rows[0]
                target.mkdir(parents=True, exist_ok=True)
                (target / "profile-prior.json").write_bytes((source / "profile-prior.json").read_bytes())

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            skill = root / "skill"
            app = root / "App.app"
            destination = root / "installed-skill"
            skill.mkdir(); app.mkdir()
            profile = {"profile_id": "p", "scorer_version": "s"}
            (skill / "profile-prior.json").write_text(json.dumps(profile))
            dataset = root / "private/coffee_taste/dataset.json"
            dataset.parent.mkdir(parents=True)
            dataset.write_text('{"schema_version":1,"observations":[],"entities":[]}')
            manifest = root / "manifest.json"
            manifest.write_text(json.dumps({
                "schema_version": 1, "scope": "scope", "profile_id": "p",
                "scorer_version": "s", "repo_files": {}, "skill_files": {},
                "app_files": {}, "signing": {}, "private_dataset_commitment": {
                    "path": "private/coffee_taste/dataset.json",
                    "sha256": hashlib.sha256(dataset.read_bytes()).hexdigest(),
                },
            }))
            gate = root / "gate.json"; gate.write_text("{}")
            failed_once = {"value": False}

            def fake_run(command):
                if "install" in command and not failed_once["value"]:
                    failed_once["value"] = True
                    raise RuntimeError("simulated device interruption")

            def fake_copy(_device, destination_path):
                destination_path.parent.mkdir(parents=True, exist_ok=True)
                destination_path.write_text('{"coffees":[]}')

            argv = [
                "installer", "--manifest", str(manifest), "--skill-stage", str(skill),
                "--app", str(app), "--install", "--gate", str(gate),
                "--device", "device", "--skill-destination", str(destination),
            ]
            common = (
                patch.object(release_installer, "ROOT", root),
                patch.object(release_installer, "verify_group"),
                patch.object(release_installer, "require_gate_manifest_binding"),
                patch.object(release_installer, "verify_development_signature"),
                patch.object(release_installer, "verify_installed_identity"),
                patch.object(release_installer, "terminate_app"),
                patch.object(release_installer, "copy_phone_store", side_effect=fake_copy),
                patch.object(release_installer, "load_refresh_module", return_value=FakeRefresh),
                patch.object(release_installer, "run", side_effect=fake_run),
                patch.object(sys, "argv", argv),
            )
            for item in common: item.start()
            try:
                with self.assertRaisesRegex(RuntimeError, "device interruption"):
                    release_installer.main()
                transaction = root / "private/coffee_taste/.reviewed-release-install-transaction.json"
                self.assertEqual(json.loads(transaction.read_text())["phase"], "skill_installed")
                self.assertEqual(release_installer.main(), 0)
                self.assertFalse(transaction.exists())
            finally:
                for item in reversed(common): item.stop()

    def test_verification_does_not_require_optional_sol_gate(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            skill = root / "skill"; skill.mkdir()
            app = root / "App.app"; app.mkdir()
            (skill / "profile-prior.json").write_text(json.dumps({
                "profile_id": "p", "scorer_version": "s",
            }))
            dataset = root / "private/coffee_taste/dataset.json"
            dataset.parent.mkdir(parents=True)
            dataset.write_text('{"schema_version":1,"observations":[],"entities":[]}')
            manifest = root / "manifest.json"
            manifest.write_text(json.dumps({
                "schema_version": 1, "scope": "scope", "profile_id": "p",
                "scorer_version": "s", "repo_files": {}, "skill_files": {},
                "app_files": {}, "signing": {}, "private_dataset_commitment": {
                    "path": "private/coffee_taste/dataset.json",
                    "sha256": hashlib.sha256(dataset.read_bytes()).hexdigest(),
                },
            }))
            argv = [
                "installer", "--manifest", str(manifest),
                "--skill-stage", str(skill), "--app", str(app),
            ]
            with (
                patch.object(release_installer, "ROOT", root),
                patch.object(release_installer, "verify_group"),
                patch.object(release_installer, "require_gate_manifest_binding") as gate,
                patch.object(sys, "argv", argv),
            ):
                self.assertEqual(release_installer.main(), 0)
                gate.assert_not_called()

    def test_install_resumes_after_every_marker_and_side_effect_boundary(self) -> None:
        class FakeRefresh:
            @staticmethod
            def _durable_write_json(path, payload):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(payload))

            @staticmethod
            def _durable_unlink(path):
                path.unlink()

            @staticmethod
            def publish_generation(rows, journal):
                source, target = rows[0]
                target.mkdir(parents=True, exist_ok=True)
                (target / "profile-prior.json").write_bytes((source / "profile-prior.json").read_bytes())

        cases = [
            (release_installer.INSTALL_PHASE_FAILURE_ENV, phase, phase)
            for phase in ("preparing", "prepared", "skill_installed", "app_installed", "verified")
        ] + [
            (release_installer.INSTALL_EFFECT_FAILURE_ENV, effect, preceding)
            for effect, preceding in (
                ("snapshot_copied", "preparing"),
                ("skill_published", "prepared"),
                ("app_installed", "skill_installed"),
                ("app_verified", "app_installed"),
            )
        ]
        for failure_env, failure_point, recorded_phase in cases:
            with self.subTest(failure_point=failure_point), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                skill = root / "skill"; skill.mkdir()
                app = root / "App.app"; app.mkdir()
                destination = root / "installed-skill"
                profile = {"profile_id": "p", "scorer_version": "s"}
                (skill / "profile-prior.json").write_text(json.dumps(profile))
                dataset = root / "private/coffee_taste/dataset.json"
                dataset.parent.mkdir(parents=True)
                dataset.write_text('{"schema_version":1,"observations":[],"entities":[]}')
                manifest = root / "manifest.json"
                manifest.write_text(json.dumps({
                    "schema_version": 1, "scope": "scope", "profile_id": "p",
                    "scorer_version": "s", "repo_files": {}, "skill_files": {},
                    "app_files": {}, "signing": {}, "private_dataset_commitment": {
                        "path": "private/coffee_taste/dataset.json",
                        "sha256": hashlib.sha256(dataset.read_bytes()).hexdigest(),
                    },
                }))
                gate = root / "gate.json"; gate.write_text("{}")

                def fake_copy(_device, destination_path):
                    destination_path.parent.mkdir(parents=True, exist_ok=True)
                    destination_path.write_text('{"coffees":[]}')

                argv = [
                    "installer", "--manifest", str(manifest), "--skill-stage", str(skill),
                    "--app", str(app), "--install", "--gate", str(gate),
                    "--device", "device", "--skill-destination", str(destination),
                ]
                patches = (
                    patch.object(release_installer, "ROOT", root),
                    patch.object(release_installer, "verify_group"),
                    patch.object(release_installer, "require_gate_manifest_binding"),
                    patch.object(release_installer, "verify_development_signature"),
                    patch.object(release_installer, "verify_installed_identity"),
                    patch.object(release_installer, "terminate_app"),
                    patch.object(release_installer, "copy_phone_store", side_effect=fake_copy),
                    patch.object(release_installer, "load_refresh_module", return_value=FakeRefresh),
                    patch.object(release_installer, "run"),
                    patch.object(sys, "argv", argv),
                    patch.dict("os.environ", {failure_env: failure_point}),
                )
                for item in patches: item.start()
                try:
                    with self.assertRaisesRegex(RuntimeError, failure_point):
                        release_installer.main()
                    transaction = root / "private/coffee_taste/.reviewed-release-install-transaction.json"
                    self.assertEqual(json.loads(transaction.read_text())["phase"], recorded_phase)
                finally:
                    for item in reversed(patches): item.stop()

                resume = (
                    patch.object(release_installer, "ROOT", root),
                    patch.object(release_installer, "verify_group"),
                    patch.object(release_installer, "require_gate_manifest_binding"),
                    patch.object(release_installer, "verify_development_signature"),
                    patch.object(release_installer, "verify_installed_identity"),
                    patch.object(release_installer, "terminate_app"),
                    patch.object(release_installer, "copy_phone_store", side_effect=fake_copy),
                    patch.object(release_installer, "load_refresh_module", return_value=FakeRefresh),
                    patch.object(release_installer, "run"),
                    patch.object(sys, "argv", argv),
                    patch.dict("os.environ", {}, clear=True),
                )
                for item in resume: item.start()
                try:
                    self.assertEqual(release_installer.main(), 0)
                    self.assertFalse(transaction.exists())
                    self.assertGreaterEqual(release_installer.verify_installed_identity.call_count, 1)
                    exhaustive_skill_verifications = [
                        call for call in release_installer.verify_group.call_args_list
                        if call.args and call.args[0] == destination and call.kwargs.get("exhaustive") is True
                    ]
                    self.assertTrue(exhaustive_skill_verifications)
                finally:
                    for item in reversed(resume): item.stop()


if __name__ == "__main__":
    unittest.main()
