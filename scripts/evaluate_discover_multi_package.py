#!/usr/bin/env python3
"""Evaluate the exact Discover prompt on multi-package image fixtures."""

from __future__ import annotations

import argparse
import base64
import hashlib
import importlib.util
import itertools
import json
import math
import mimetypes
import re
import textwrap
import time
import unicodedata
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
SCANNER_SOURCE = ROOT / "Sources/CoffeeJournalApp/BagPhotoScanner.swift"
CONTRACT_SOURCE = ROOT / "Sources/CoffeeJournalCore/BeanExplorerExtractionContract.swift"
DEFAULT_MODEL = "doubao-seed-2-1-lite-260915"
SCALAR_FIELDS = ("roaster", "name", "origin", "farm", "variety", "process")


def load_module(path: Path, name: str) -> Any:
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"failed to load module: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def extract_swift_prompt(name: str) -> str:
    source = SCANNER_SOURCE.read_text()
    block = source.split("private extension BeanExplorerPhotoScanner", 1)[1]
    block = block.split("struct ArkResponsesClient", 1)[0]
    match = re.search(
        rf"static let {re.escape(name)} = \"\"\"\n(?P<body>.*?)\n\s*\"\"\"",
        block,
        flags=re.DOTALL,
    )
    if match is None:
        raise RuntimeError(f"could not extract {name} from {SCANNER_SOURCE}")
    return textwrap.dedent(match.group("body"))


def approved_prompt_hash() -> str:
    source = CONTRACT_SOURCE.read_text()
    match = re.search(r'approvedPromptSHA256 = "([0-9a-f]{64})"', source)
    if match is None:
        raise RuntimeError(f"could not read approved prompt hash from {CONTRACT_SOURCE}")
    return match.group(1)


def prompt_contract() -> tuple[str, str, str]:
    system_prompt = extract_swift_prompt("systemPrompt")
    user_prompt = extract_swift_prompt("userPrompt")
    digest = hashlib.sha256(f"{system_prompt}\n\n{user_prompt}".encode()).hexdigest()
    approved = approved_prompt_hash()
    if digest != approved:
        raise RuntimeError(f"Discover prompt hash mismatch: live={digest} approved={approved}")
    return system_prompt, user_prompt, digest


def data_url(path: Path) -> str:
    mime = mimetypes.guess_type(path.name)[0] or "image/jpeg"
    return f"data:{mime};base64,{base64.b64encode(path.read_bytes()).decode()}"


def extract_response_text(body: dict[str, Any]) -> str:
    output_text = body.get("output_text")
    if isinstance(output_text, str) and output_text.strip():
        return output_text
    texts = []
    for item in body.get("output") or []:
        for content in item.get("content") or []:
            text = content.get("text")
            if isinstance(text, str) and text.strip():
                texts.append(text)
    if not texts:
        reason = (body.get("incomplete_details") or {}).get("reason")
        raise ValueError(f"response has no output text; incomplete_reason={reason or 'none'}")
    return "\n".join(texts)


def parse_json_object(text: str) -> dict[str, Any]:
    stripped = text.strip().replace("```json", "").replace("```JSON", "").replace("```", "").strip()
    start, end = stripped.find("{"), stripped.rfind("}")
    if start < 0 or end < start:
        raise ValueError("output does not contain a JSON object")
    value = json.loads(stripped[start : end + 1])
    if not isinstance(value, dict):
        raise ValueError("output JSON is not an object")
    return value


def call_ark(
    *,
    api_key: str,
    base_url: str,
    model: str,
    image: Path,
    detail: str,
    max_tokens: int,
    timeout: int,
    system_prompt: str,
    user_prompt: str,
) -> dict[str, Any]:
    payload = {
        "model": model,
        "input": [
            {
                "role": "system",
                "content": [{"type": "input_text", "text": system_prompt}],
            },
            {
                "role": "user",
                "content": [
                    {"type": "input_image", "image_url": data_url(image), "detail": detail},
                    {"type": "input_text", "text": user_prompt},
                ],
            },
        ],
        "temperature": 0,
        "max_output_tokens": max_tokens,
    }
    request = urllib.request.Request(
        f"{base_url.rstrip('/')}/responses",
        data=json.dumps(payload).encode(),
        headers={"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"},
        method="POST",
    )
    started = time.time()
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = json.loads(response.read().decode())
            return {"status": response.status, "elapsed_ms": int((time.time() - started) * 1000), "body": body}
    except urllib.error.HTTPError as error:
        raise RuntimeError(f"Ark HTTP {error.code}") from error


def normalized(value: Any) -> str:
    if value is None:
        return ""
    text = str(value).casefold().replace("&", " and ")
    return " ".join("".join(char if char.isalnum() else " " for char in text).split())


def scalar_score(expected: Any, actual: Any) -> float:
    expected_value, actual_value = normalized(expected), normalized(actual)
    if not expected_value:
        return 1.0 if not actual_value else 0.0
    if not actual_value:
        return 0.0
    if expected_value == actual_value:
        return 1.0
    if expected_value in actual_value or actual_value in expected_value:
        return 0.75
    return 0.0


def note_set(value: Any) -> set[str]:
    if not isinstance(value, list):
        return set()
    return {normalized(item) for item in value if normalized(item)}


def note_scores(expected: Any, actual: Any) -> tuple[float, float]:
    expected_values, actual_values = note_set(expected), note_set(actual)
    if not expected_values:
        return (1.0 if not actual_values else 0.0, 1.0)
    if not actual_values:
        return 0.0, 0.0
    overlap = len(expected_values & actual_values)
    return overlap / len(actual_values), overlap / len(expected_values)


def identity_score(expected: dict[str, Any], actual: dict[str, Any]) -> float:
    coffee = actual.get("coffee") if isinstance(actual.get("coffee"), dict) else {}
    return (
        scalar_score(expected.get("name"), coffee.get("name")) * 4
        + scalar_score(expected.get("roaster"), coffee.get("roaster")) * 2
        + scalar_score(expected.get("variety"), coffee.get("variety"))
        + scalar_score(expected.get("process"), coffee.get("process"))
    )


def contains_farm_role_marker(value: Any) -> bool:
    if not value:
        return False
    text = str(value)
    if any(marker in text for marker in ("庄园", "莊園", "农场", "農場")):
        return True
    folded = "".join(
        char for char in unicodedata.normalize("NFKD", text.casefold())
        if not unicodedata.combining(char)
    )
    return re.search(
        r"(?i)(^|[^a-z])(farm|finca|estate|hacienda|fazenda|sitio|granja)([^a-z]|$)",
        folded,
    ) is not None


def explicitly_labeled_farm(value: Any, evidence: Any) -> bool:
    if contains_farm_role_marker(value):
        return True
    if not value or not evidence or not contains_farm_role_marker(evidence):
        return False
    return normalized(value) in normalized(evidence)


def apply_app_farm_gate(packages: list[dict[str, Any]]) -> list[dict[str, Any]]:
    sanitized = json.loads(json.dumps(packages, ensure_ascii=False))
    for package in sanitized:
        coffee = package.get("coffee") if isinstance(package.get("coffee"), dict) else {}
        evidence = package.get("evidence") if isinstance(package.get("evidence"), dict) else {}
        if coffee.get("farm") and not explicitly_labeled_farm(coffee.get("farm"), evidence.get("farm")):
            coffee["farm"] = None
            evidence.pop("farm", None)
    return sanitized


def best_assignment(
    expected: list[dict[str, Any]],
    actual: list[dict[str, Any]],
) -> list[tuple[int, int]]:
    if not expected or not actual:
        return []
    pair_count = min(len(expected), len(actual))
    best: tuple[float, list[tuple[int, int]]] = (-1, [])
    for expected_indexes in itertools.combinations(range(len(expected)), pair_count):
        for actual_indexes in itertools.permutations(range(len(actual)), pair_count):
            pairs = list(zip(expected_indexes, actual_indexes))
            score = sum(identity_score(expected[e], actual[a]) for e, a in pairs)
            if score > best[0]:
                best = (score, pairs)
    return best[1]


def score_result(expected: list[dict[str, Any]], parsed: dict[str, Any] | None) -> dict[str, Any]:
    raw_packages = parsed.get("packages") if isinstance(parsed, dict) else []
    model_actual = raw_packages if isinstance(raw_packages, list) else []
    model_actual = [package for package in model_actual if isinstance(package, dict)]
    actual = apply_app_farm_gate(model_actual)
    pairs = best_assignment(expected, actual)
    accepted_pairs = [(e, a) for e, a in pairs if identity_score(expected[e], actual[a]) >= 3]
    true_positive = len(accepted_pairs)
    precision = true_positive / len(actual) if actual else (1.0 if not expected else 0.0)
    recall = true_positive / len(expected) if expected else 1.0
    assignment_f1 = 0.0 if precision + recall == 0 else 2 * precision * recall / (precision + recall)

    field_scores: dict[str, list[float]] = {field: [] for field in SCALAR_FIELDS}
    flavor_precision: list[float] = []
    flavor_recall: list[float] = []
    body_flavor_recall: list[float] = []
    hallucinated = 0
    model_hallucinated = 0
    null_expected = 0
    pair_map = dict(accepted_pairs)
    for expected_index, expected_package in enumerate(expected):
        actual_package = actual[pair_map[expected_index]] if expected_index in pair_map else {}
        model_package = model_actual[pair_map[expected_index]] if expected_index in pair_map else {}
        coffee = actual_package.get("coffee") if isinstance(actual_package.get("coffee"), dict) else {}
        model_coffee = model_package.get("coffee") if isinstance(model_package.get("coffee"), dict) else {}
        for field in SCALAR_FIELDS:
            expected_value = expected_package.get(field)
            actual_value = coffee.get(field)
            field_scores[field].append(scalar_score(expected_value, actual_value))
            if expected_value is None:
                null_expected += 1
                hallucinated += int(bool(normalized(actual_value)))
                model_hallucinated += int(bool(normalized(model_coffee.get(field))))
        note_precision, note_recall = note_scores(expected_package.get("flavor_notes"), coffee.get("flavor_notes"))
        flavor_precision.append(note_precision)
        flavor_recall.append(note_recall)
        if expected_package.get("body_flavor_notes"):
            _, body_recall = note_scores(expected_package["body_flavor_notes"], coffee.get("flavor_notes"))
            body_flavor_recall.append(body_recall)

    all_field_values = [value for values in field_scores.values() for value in values]
    return {
        "expected_package_count": len(expected),
        "actual_package_count": len(actual),
        "package_count_exact": len(expected) == len(actual),
        "package_assignment_precision": round(precision, 4),
        "package_assignment_recall": round(recall, 4),
        "package_assignment_f1": round(assignment_f1, 4),
        "critical_field_macro_accuracy": round(sum(all_field_values) / len(all_field_values), 4) if all_field_values else 0,
        "field_accuracy": {
            field: round(sum(values) / len(values), 4) if values else 0
            for field, values in field_scores.items()
        },
        "flavor_precision": round(sum(flavor_precision) / len(flavor_precision), 4) if flavor_precision else 0,
        "flavor_recall": round(sum(flavor_recall) / len(flavor_recall), 4) if flavor_recall else 0,
        "body_flavor_recall_best_effort": (
            round(sum(body_flavor_recall) / len(body_flavor_recall), 4)
            if body_flavor_recall else None
        ),
        "model_hallucination_rate_on_null_fields": (
            round(model_hallucinated / null_expected, 4) if null_expected else 0
        ),
        "hallucination_rate_on_null_fields": round(hallucinated / null_expected, 4) if null_expected else 0,
    }


def percentile(values: list[int], percentile_value: float) -> int | None:
    if not values:
        return None
    ordered = sorted(values)
    index = math.ceil(percentile_value / 100 * len(ordered)) - 1
    return ordered[max(0, min(index, len(ordered) - 1))]


def write_json(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def summarize(detail: str, results: list[dict[str, Any]]) -> dict[str, Any]:
    valid = [result for result in results if result.get("parsed") is not None]
    scores = [result["score"] for result in results]
    latencies = [result["elapsed_ms"] for result in results if result.get("elapsed_ms") is not None]
    body_flavor_recalls = [
        score["body_flavor_recall_best_effort"]
        for score in scores
        if score["body_flavor_recall_best_effort"] is not None
    ]
    return {
        "detail": detail,
        "cases": len(results),
        "json_validity": round(len(valid) / len(results), 4) if results else 0,
        "package_count_exact": round(sum(score["package_count_exact"] for score in scores) / len(scores), 4),
        "package_assignment_f1": round(sum(score["package_assignment_f1"] for score in scores) / len(scores), 4),
        "critical_field_macro_accuracy": round(
            sum(score["critical_field_macro_accuracy"] for score in scores) / len(scores), 4
        ),
        "flavor_precision": round(sum(score["flavor_precision"] for score in scores) / len(scores), 4),
        "flavor_recall": round(sum(score["flavor_recall"] for score in scores) / len(scores), 4),
        "body_flavor_recall_best_effort": (
            round(sum(body_flavor_recalls) / len(body_flavor_recalls), 4)
            if body_flavor_recalls else None
        ),
        "model_hallucination_rate_on_null_fields": round(
            sum(score["model_hallucination_rate_on_null_fields"] for score in scores) / len(scores),
            4,
        ),
        "hallucination_rate_on_null_fields": round(
            sum(score["hallucination_rate_on_null_fields"] for score in scores) / len(scores), 4
        ),
        "latency_ms": {
            "avg": round(sum(latencies) / len(latencies), 1) if latencies else None,
            "p50": percentile(latencies, 50),
            "p95": percentile(latencies, 95),
        },
    }


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixture", type=Path, required=True)
    parser.add_argument("--config", type=Path, default=ROOT / "config.json")
    parser.add_argument("--output-dir", type=Path, default=ROOT / ".generated/discover_multi_eval")
    parser.add_argument("--model", default=DEFAULT_MODEL)
    parser.add_argument("--details", nargs="+", choices=["low", "auto", "high"], default=["low", "auto", "high"])
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--max-side", type=int, default=1800)
    parser.add_argument("--jpeg-quality", type=int, default=80)
    parser.add_argument("--max-tokens", type=int, default=3000)
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--max-attempts", type=int, default=3)
    parser.add_argument(
        "--rescore-existing",
        action="store_true",
        help="Recompute scores and summaries from existing result JSON without calling Ark.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    fixture = json.loads(args.fixture.read_text())
    system_prompt, user_prompt, prompt_hash = prompt_contract()

    if args.rescore_existing:
        expected_by_id = {case["id"]: case["packages"] for case in fixture["cases"]}
        all_results = []
        for detail in args.details:
            detail_results = []
            for run in range(1, args.runs + 1):
                for case_id, packages in expected_by_id.items():
                    path = args.output_dir / "results" / detail / f"run-{run}" / f"{case_id}.json"
                    result = json.loads(path.read_text())
                    result["score"] = score_result(packages, result.get("parsed"))
                    write_json(path, result)
                    detail_results.append(result)
                    all_results.append(result)
            write_json(args.output_dir / f"summary-{detail}.json", summarize(detail, detail_results))

        summary = {
            "prompt_sha256": prompt_hash,
            "model": args.model,
            "runs": args.runs,
            "settings": {
                "max_side": args.max_side,
                "jpeg_quality": args.jpeg_quality,
                "max_tokens": args.max_tokens,
            },
            "variants": [
                summarize(detail, [result for result in all_results if result["detail"] == detail])
                for detail in args.details
            ],
        }
        write_json(args.output_dir / "summary.json", summary)
        print(json.dumps(summary, ensure_ascii=False, indent=2))
        return 0

    probe = load_module(ROOT / "scripts/coffee_bag_vlm_probe.py", "coffee_bag_vlm_probe")
    evaluator = load_module(ROOT / "scripts/evaluate_coffee_bag_models.py", "evaluate_coffee_bag_models")
    config = probe.read_config(str(args.config))
    api_key = probe.config_api_key(config)
    if not api_key:
        raise RuntimeError("Ark API key is not configured")
    base_url = probe.config_string(config, "base_url") or probe.DEFAULT_BASE_URL

    prepared_dir = args.output_dir / "prepared"
    prepared_cases = []
    for case in fixture["cases"]:
        source = Path(case["source_image"]).expanduser()
        prepared = prepared_dir / f"{case['id']}.jpg"
        evaluator.prepare_image(source, prepared, args.max_side, args.jpeg_quality, force=True)
        prepared_cases.append({**case, "prepared_image": str(prepared)})

    all_results = []
    for detail in args.details:
        detail_results = []
        for run in range(1, args.runs + 1):
            for case in prepared_cases:
                result: dict[str, Any] = {
                    "detail": detail,
                    "run": run,
                    "case_id": case["id"],
                    "source_image": case["source_image"],
                    "prepared_image": case["prepared_image"],
                }
                attempts = []
                parsed = None
                last_text = None
                last_body = None
                total_elapsed_ms = 0
                for attempt in range(1, args.max_attempts + 1):
                    response = None
                    text = None
                    try:
                        response = call_ark(
                            api_key=api_key,
                            base_url=base_url,
                            model=args.model,
                            image=Path(case["prepared_image"]),
                            detail=detail,
                            max_tokens=args.max_tokens,
                            timeout=args.timeout,
                            system_prompt=system_prompt,
                            user_prompt=user_prompt,
                        )
                        total_elapsed_ms += response["elapsed_ms"]
                        last_body = response["body"]
                        text = extract_response_text(response["body"])
                        last_text = text
                        parsed = parse_json_object(text)
                        attempts.append(
                            {
                                "attempt": attempt,
                                "status": response["status"],
                                "elapsed_ms": response["elapsed_ms"],
                                "error": None,
                            }
                        )
                        break
                    except Exception as error:
                        attempts.append(
                            {
                                "attempt": attempt,
                                "status": response["status"] if response else None,
                                "elapsed_ms": response["elapsed_ms"] if response else None,
                                "error": str(error),
                            }
                        )
                        if text is not None:
                            last_text = text
                        if attempt < args.max_attempts:
                            delay = 0.4 * attempt
                            time.sleep(delay)
                            total_elapsed_ms += int(delay * 1000)

                last_attempt = attempts[-1]
                result.update(
                    status=last_attempt["status"],
                    elapsed_ms=total_elapsed_ms or None,
                    error=None if parsed is not None else last_attempt["error"],
                    raw_content=last_text,
                    response_body=None if parsed is not None else last_body,
                    parsed=parsed,
                    attempt_count=len(attempts),
                    attempts=attempts,
                )
                result["score"] = score_result(case["packages"], result.get("parsed"))
                path = args.output_dir / "results" / detail / f"run-{run}" / f"{case['id']}.json"
                write_json(path, result)
                detail_results.append(result)
                all_results.append(result)
        write_json(args.output_dir / f"summary-{detail}.json", summarize(detail, detail_results))

    summary = {
        "prompt_sha256": prompt_hash,
        "model": args.model,
        "runs": args.runs,
        "settings": {
            "max_side": args.max_side,
            "jpeg_quality": args.jpeg_quality,
            "max_tokens": args.max_tokens,
        },
        "variants": [
            summarize(detail, [result for result in all_results if result["detail"] == detail])
            for detail in args.details
        ],
    }
    write_json(args.output_dir / "summary.json", summary)
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
