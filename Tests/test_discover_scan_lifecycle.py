"""Source guards for the Discover scan lifecycle, runnable without a Swift toolchain.

The scheduling rule itself is covered by BeanExplorerSessionTests in Swift.
"""
from __future__ import annotations

import hashlib
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
VIEW = ROOT / "Sources/CoffeeJournalApp/BeanExplorerView.swift"
CONTRACT = ROOT / "Sources/CoffeeJournalCore/BeanExplorerExtractionContract.swift"
PARSER = ROOT / "Sources/CoffeeJournalCore/BeanExplorerExtraction.swift"


def on_disappear_body(source: str) -> str:
    match = re.search(r"\.onDisappear \{\n(.*?)\n        \}", source, re.DOTALL)
    assert match, "BeanExplorerView must keep its onDisappear persistence hook"
    return match.group(1)


class DiscoverScanLifecycleTests(unittest.TestCase):
    def setUp(self) -> None:
        self.source = VIEW.read_text()

    def test_leaving_discover_keeps_reads_running_and_persists(self) -> None:
        body = on_disappear_body(self.source)
        self.assertNotIn("cancel", body)
        self.assertNotIn("removeAll", body)
        self.assertIn("persistCache()", body)

    def test_scan_state_outlives_the_view(self) -> None:
        self.assertIn("private final class BeanExplorerWorkState", self.source)
        for name in ("session", "images", "scanTasks", "scanQueue", "comparison"):
            self.assertNotRegex(self.source, rf"@State private var {name}\b")

    def test_opening_discover_runs_the_once_per_photo_resume(self) -> None:
        self.assertIn("resumeIncompleteScans()", self.source)
        self.assertIn("sourcesToResumeAutomatically", self.source)
        self.assertIn("markAutomaticResumeAttempted", self.source)

    def test_extraction_prompt_and_parser_identity_are_unchanged(self) -> None:
        contract = CONTRACT.read_text()
        self.assertIn(
            'approvedPromptSHA256 = "e6f1c27c113170b45d102bd9b34aa5dbf4ebf3d71ac46451bcd9c1661d90f1a4"',
            contract,
        )
        parser_hash = re.search(r'approvedParserSourceSHA256 = "([0-9a-f]{64})"', contract).group(1)
        self.assertEqual(hashlib.sha256(PARSER.read_bytes()).hexdigest(), parser_hash)


if __name__ == "__main__":
    unittest.main()
