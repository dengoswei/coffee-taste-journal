#!/usr/bin/env python3
"""Fetch an auditable AGROVOC fruit candidate report for manual review.

The report never mutates the scorer vocabulary. Accepted mappings come only
from ``coffee_flavor_lexicon.CURATED_FLAVOR_CONCEPTS`` and are surfaced next to
the source labels so a reviewer can audit what will be bundled.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
from typing import Any
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from coffee_flavor_lexicon import SOURCE_CATALOG, curated_concepts_by_uri


ENDPOINT = "https://agrovoc.fao.org/sparql"
FRUITS_URI = "http://aims.fao.org/aos/agrovoc/c_3131"
QUERY = f"""
SELECT DISTINCT ?fruit ?en ?zh ?altEn ?altZh ?broader ?broaderEn ?broaderZh
WHERE {{
  ?fruit <http://www.w3.org/2004/02/skos/core#broader>+ <{FRUITS_URI}> ;
         <http://www.w3.org/2004/02/skos/core#prefLabel> ?en .
  FILTER(lang(?en) = "en")
  OPTIONAL {{
    ?fruit <http://www.w3.org/2004/02/skos/core#prefLabel> ?zh .
    FILTER(lang(?zh) = "zh")
  }}
  OPTIONAL {{
    ?fruit <http://www.w3.org/2004/02/skos/core#altLabel> ?altEn .
    FILTER(lang(?altEn) = "en")
  }}
  OPTIONAL {{
    ?fruit <http://www.w3.org/2004/02/skos/core#altLabel> ?altZh .
    FILTER(lang(?altZh) = "zh")
  }}
  OPTIONAL {{
    ?fruit <http://www.w3.org/2004/02/skos/core#broader> ?broader .
    OPTIONAL {{
      ?broader <http://www.w3.org/2004/02/skos/core#prefLabel> ?broaderEn .
      FILTER(lang(?broaderEn) = "en")
    }}
    OPTIONAL {{
      ?broader <http://www.w3.org/2004/02/skos/core#prefLabel> ?broaderZh .
      FILTER(lang(?broaderZh) = "zh")
    }}
  }}
}}
ORDER BY LCASE(STR(?en))
""".strip()


def download_payload(timeout: float = 30.0) -> dict[str, Any]:
    url = f"{ENDPOINT}?{urlencode({'query': QUERY, 'format': 'application/sparql-results+json'})}"
    request = Request(
        url,
        headers={
            "Accept": "application/sparql-results+json",
            "User-Agent": "CoffeeJournalFlavorLexicon/1.0 (+offline-maintenance)",
        },
    )
    with urlopen(request, timeout=timeout) as response:
        return json.load(response)


def _value(binding: dict[str, Any], key: str) -> str | None:
    item = binding.get(key)
    if item is None:
        return None
    value = item.get("value")
    return value if isinstance(value, str) and value else None


def parse_payload(payload: dict[str, Any]) -> list[dict[str, Any]]:
    try:
        bindings = payload["results"]["bindings"]
    except (KeyError, TypeError) as error:
        raise ValueError("AGROVOC response has no results.bindings array") from error
    if not isinstance(bindings, list):
        raise ValueError("AGROVOC results.bindings must be an array")

    concepts: dict[str, dict[str, Any]] = {}
    for binding in bindings:
        if not isinstance(binding, dict):
            raise ValueError("AGROVOC binding must be an object")
        uri = _value(binding, "fruit")
        english = _value(binding, "en")
        if not uri or not english:
            raise ValueError("AGROVOC binding is missing fruit URI or English label")
        concept = concepts.setdefault(
            uri,
            {
                "uri": uri,
                "preferred_labels": {"en": set(), "zh": set()},
                "alternate_labels": {"en": set(), "zh": set()},
                "broader": {},
            },
        )
        concept["preferred_labels"]["en"].add(english)
        for key, language in (("zh", "zh"), ("altEn", "en"), ("altZh", "zh")):
            value = _value(binding, key)
            if value:
                target = "preferred_labels" if key == "zh" else "alternate_labels"
                concept[target][language].add(value)
        broader = _value(binding, "broader")
        if broader:
            row = concept["broader"].setdefault(
                broader, {"uri": broader, "labels": {"en": set(), "zh": set()}},
            )
            for key, language in (("broaderEn", "en"), ("broaderZh", "zh")):
                value = _value(binding, key)
                if value:
                    row["labels"][language].add(value)

    normalized: list[dict[str, Any]] = []
    for concept in concepts.values():
        normalized.append({
            "uri": concept["uri"],
            "preferred_labels": {
                language: sorted(values, key=str.casefold)
                for language, values in concept["preferred_labels"].items()
            },
            "alternate_labels": {
                language: sorted(values, key=str.casefold)
                for language, values in concept["alternate_labels"].items()
            },
            "broader": [
                {
                    "uri": row["uri"],
                    "labels": {
                        language: sorted(values, key=str.casefold)
                        for language, values in row["labels"].items()
                    },
                }
                for row in sorted(concept["broader"].values(), key=lambda item: item["uri"])
            ],
        })
    return sorted(
        normalized,
        key=lambda item: (item["preferred_labels"]["en"][0].casefold(), item["uri"]),
    )


def build_report(payload: dict[str, Any]) -> dict[str, Any]:
    curated = curated_concepts_by_uri(collection="fruit")
    concepts = []
    accepted_aliases = 0
    for source in parse_payload(payload):
        reviewed = curated.get(source["uri"])
        row = dict(source)
        if reviewed is None:
            row.update({
                "review_status": "deferred",
                "family": None,
                "curated_aliases": [],
                "source_ids": ["agrovoc"],
            })
        else:
            aliases = list(reviewed.aliases)
            accepted_aliases += len(aliases)
            row.update({
                "review_status": "accepted",
                "family": reviewed.family,
                "curated_aliases": aliases,
                "source_ids": list(reviewed.source_ids),
            })
        concepts.append(row)

    accepted = sum(item["review_status"] == "accepted" for item in concepts)
    missing = sorted(set(curated) - {item["uri"] for item in concepts})
    if missing:
        raise ValueError(f"curated AGROVOC concepts missing from source response: {missing}")
    return {
        "schema_version": 1,
        "source": {
            **SOURCE_CATALOG["agrovoc"],
            "endpoint": ENDPOINT,
            "query_sha256": hashlib.sha256(QUERY.encode()).hexdigest(),
        },
        "policy": (
            "Source discovery is report-only. Only explicit reviewed mappings in "
            "scripts/coffee_flavor_lexicon.py enter the bundled scorer vocabulary."
        ),
        "summary": {
            "source_concepts": len(concepts),
            "accepted_concepts": accepted,
            "deferred_concepts": len(concepts) - accepted,
            "accepted_aliases": accepted_aliases,
        },
        "concepts": concepts,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", type=Path, help="read a saved SPARQL JSON response")
    parser.add_argument(
        "--out",
        type=Path,
        default=Path(".generated/flavor-lexicon/agrovoc-fruits.json"),
    )
    parser.add_argument("--timeout", type=float, default=30.0)
    args = parser.parse_args()
    payload = json.loads(args.snapshot.read_text()) if args.snapshot else download_payload(args.timeout)
    report = build_report(payload)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(report["summary"], ensure_ascii=False, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
