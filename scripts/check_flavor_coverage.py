"""Fail export when reviewed market vocabulary regresses or crosses families."""
from __future__ import annotations

import json
from pathlib import Path

from portable_coffee_rank import matched_terms


COVERAGE_PATH = Path(__file__).resolve().parents[1] / "eval/coffee_taste/common-flavor-coverage-v1.json"


def checked_flavor_cases(vocabulary: dict[str, list[str]]) -> list[dict]:
    cases = json.loads(COVERAGE_PATH.read_text())["cases"]
    failures = []
    for case in cases:
        actual = sorted(matched_terms([case["descriptor"]], vocabulary))
        if actual != sorted(case["expected_families"]):
            failures.append({**case, "actual_families": actual})
    if failures:
        raise ValueError(f"reviewed flavor coverage failed: {failures}")
    return cases
