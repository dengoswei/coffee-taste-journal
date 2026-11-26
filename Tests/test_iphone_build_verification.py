import json
import plistlib
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
VERIFY = ROOT / "scripts" / "verify-iphone-app.sh"
PROFILE_ROOT = ROOT / "Sources" / "CoffeeJournalApp" / "Resources" / "TasteProfile"


class IPhoneBuildVerificationTests(unittest.TestCase):
    def test_ignores_xcode_user_state_but_tracks_project_files(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for directory in ("scripts", "Sources", "Configuration", "CoffeeTasteJournal.xcodeproj"):
                (root / directory).mkdir()
            verify = root / "scripts" / VERIFY.name
            shutil.copy2(VERIFY, verify)
            project = root / "CoffeeTasteJournal.xcodeproj" / "project.pbxproj"
            project.write_text("first")
            state = root / "CoffeeTasteJournal.xcodeproj" / "xcuserdata" / "user.xcuserdatad" / "state"
            state.parent.mkdir(parents=True)
            state.write_text("first")
            fingerprint = lambda: subprocess.check_output([str(verify), "--print-source-fingerprint"], text=True).strip()
            initial = fingerprint()
            state.write_text("second")
            self.assertEqual(initial, fingerprint())
            project.write_text("second")
            self.assertNotEqual(initial, fingerprint())

    def make_bundle(self, root: Path) -> Path:
        bundle = root / "Coffee Journal.app"
        bundle.mkdir()
        fingerprint = subprocess.check_output(
            [str(VERIFY), "--print-source-fingerprint"], text=True
        ).strip()
        with (bundle / "Info.plist").open("wb") as handle:
            plistlib.dump({"CoffeeJournalSourceFingerprint": fingerprint}, handle)
        for name in (
            "manifest.json",
            "profile-prior.json",
            "profile-canonical.json",
            "profile-parity-fixtures.json",
        ):
            source = PROFILE_ROOT / name
            if source.exists():
                shutil.copy2(source, bundle / name)
        return bundle

    def test_accepts_current_worktree_and_profile_resources(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            bundle = self.make_bundle(Path(temp))
            subprocess.run([str(VERIFY), str(bundle)], check=True)

    def test_rejects_stale_profile_resource(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            bundle = self.make_bundle(Path(temp))
            manifest_path = bundle / "manifest.json"
            manifest = json.loads(manifest_path.read_text())
            manifest["profile_id"] = "stale-profile"
            manifest_path.write_text(json.dumps(manifest))
            result = subprocess.run(
                [str(VERIFY), str(bundle)], text=True, capture_output=True
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("stale profile resource", result.stderr)

    def test_rejects_missing_source_fingerprint(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            bundle = self.make_bundle(Path(temp))
            with (bundle / "Info.plist").open("wb") as handle:
                plistlib.dump({}, handle)
            result = subprocess.run(
                [str(VERIFY), str(bundle)], text=True, capture_output=True
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("source fingerprint mismatch", result.stderr)


if __name__ == "__main__":
    unittest.main()
