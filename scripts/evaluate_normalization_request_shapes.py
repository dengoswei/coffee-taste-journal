#!/usr/bin/env python3
"""Compare CoffeeDescriptorNormalizer batch and per-candidate request shapes.

The evaluator reads only text fields from a Discover session cache. It never
opens paths from imageFiles or any candidate source image.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import dataclasses
import datetime as dt
import hashlib
import json
import os
import re
import socket
import textwrap
import time
import unicodedata
import urllib.error
import urllib.request
from collections import Counter
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
NORMALIZER_SOURCE = ROOT / "Sources/CoffeeJournalApp/CoffeeDescriptorNormalizer.swift"
SCANNER_SOURCE = ROOT / "Sources/CoffeeJournalApp/BagPhotoScanner.swift"
GENERATED_CONTRACT_SOURCE = ROOT / "Sources/CoffeeJournalApp/BeanExplorerGeneratedContract.swift"
PROFILE_DIR = ROOT / "Sources/CoffeeJournalApp/Resources/TasteProfile"
DEFAULT_PROFILE = PROFILE_DIR / "profile-prior.json"
DEFAULT_MANIFEST = PROFILE_DIR / "manifest.json"
DEFAULT_SESSION = Path("/tmp/coffee-discover-session.json")
DEFAULT_MODEL = "ep-20260516191128-js45j"
DEFAULT_BASE_URL = "https://ark.cn-beijing.volces.com/api/v3"
DEFAULT_TIMEOUT_SECONDS = 45
DEFAULT_MAX_TRANSPORT_ATTEMPTS = 2
FIELDS = (
    "flavor_families",
    "origin",
    "process",
    "descriptor_terms_kept_for_display",
)
TRANSIENT_HTTP_STATUSES = {408, 429}


class EvaluationError(RuntimeError):
    """Expected evaluator failure with a safe, non-response-bearing message."""


@dataclasses.dataclass(frozen=True)
class CandidateInput:
    candidate_index: int
    candidate_id: str
    descriptors: list[str]
    origin: str
    process: str

    def prompt_value(self) -> dict[str, Any]:
        return {
            "candidate_index": self.candidate_index,
            "descriptors": self.descriptors,
            "origin": self.origin,
            "process": self.process,
        }

    def result_value(self) -> dict[str, Any]:
        return {"candidate_id": self.candidate_id, **self.prompt_value()}


@dataclasses.dataclass(frozen=True)
class RequestContract:
    system_prompt: str
    single_prompt_template: str
    batch_prompt_template: str
    allowed_families: set[str]
    allowed_origins: set[str]
    allowed_processes: set[str]


@dataclasses.dataclass
class AttemptResult:
    body: dict[str, Any] | None
    record: dict[str, Any]
    transient: bool


def sha256_bytes(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(path.read_bytes())


def swift_constant(source: str, name: str) -> str:
    match = re.search(rf'static let {re.escape(name)} = "([^"]+)"', source)
    if match is None:
        raise EvaluationError(f"Could not read generated contract constant {name}")
    return match.group(1)


def load_profile(profile_path: Path, manifest_path: Path) -> dict[str, Any]:
    generated = GENERATED_CONTRACT_SOURCE.read_text()
    manifest_bytes = manifest_path.read_bytes()
    profile_bytes = profile_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    profile = json.loads(profile_bytes)

    checks = {
        "manifest_sha256": (
            sha256_bytes(manifest_bytes),
            swift_constant(generated, "manifestSHA256"),
        ),
        "profile_sha256": (
            sha256_bytes(profile_bytes),
            swift_constant(generated, "profileSHA256"),
        ),
        "manifest_profile_sha256": (
            manifest.get("files", {}).get("profile-prior.json"),
            sha256_bytes(profile_bytes),
        ),
        "profile_id": (
            profile.get("profile_id"),
            swift_constant(generated, "profileID"),
        ),
        "scorer_version": (
            profile.get("scorer_version"),
            swift_constant(generated, "scorerVersion"),
        ),
        "lexicon_version": (
            profile.get("lexicon_version"),
            swift_constant(generated, "lexiconVersion"),
        ),
    }
    failures = [name for name, values in checks.items() if values[0] != values[1]]
    if failures:
        raise EvaluationError(f"Profile integrity mismatch: {', '.join(failures)}")
    return profile


def extract_multiline_literal(block: str, prefix_pattern: str, label: str) -> str:
    match = re.search(
        rf"{prefix_pattern}\s*\"\"\"\n(?P<body>.*?)\n\s*\"\"\"",
        block,
        flags=re.DOTALL,
    )
    if match is None:
        raise EvaluationError(f"Could not extract {label} from CoffeeDescriptorNormalizer.swift")
    return textwrap.dedent(match.group("body"))


def load_request_contract(profile: dict[str, Any]) -> RequestContract:
    source = NORMALIZER_SOURCE.read_text()
    families = sorted(profile["lexicon"]["category_terms"].keys())
    origins = sorted(item["feature"] for item in profile["statistics"]["origin_stats"])
    processes = sorted(item["feature"] for item in profile["statistics"]["process_stats"])

    system_block = source.split("private static func systemPrompt", 1)[1]
    system_template = extract_multiline_literal(
        system_block,
        r"return",
        "system prompt",
    )
    system_prompt = (
        system_template
        .replace(r"\(familyList)", "\n  - ".join(families))
        .replace(r"\(originList)", "\n  - ".join(origins))
        .replace(r"\(processList)", "\n  - ".join(processes))
    )
    if re.search(r"\\\([^)]+\)", system_prompt):
        raise EvaluationError("Unresolved interpolation in system prompt")

    single_block = source.split("private func buildUserPrompt", 1)[1]
    single_block = single_block.split("private func buildRetryContext", 1)[0]
    single_template = extract_multiline_literal(
        single_block,
        r"var prompt =",
        "single-candidate prompt",
    )

    batch_block = source.split("private func attemptNormalizeBatch", 1)[1]
    batch_block = batch_block.split("private func decodeBatch", 1)[0]
    batch_template = extract_multiline_literal(
        batch_block,
        r"var userPrompt =",
        "batch prompt",
    )

    return RequestContract(
        system_prompt=system_prompt,
        single_prompt_template=single_template,
        batch_prompt_template=batch_template,
        allowed_families=set(families),
        allowed_origins={contract_normalize(value) for value in origins},
        allowed_processes={contract_normalize(value) for value in processes},
    )


def load_active_candidates(session_path: Path, expected_count: int) -> list[CandidateInput]:
    session_cache = json.loads(session_path.read_text())
    candidates = session_cache.get("session", {}).get("candidates")
    if not isinstance(candidates, list):
        raise EvaluationError("Session cache does not contain session.candidates")

    active: list[CandidateInput] = []
    for raw in candidates:
        if not isinstance(raw, dict) or raw.get("isRemoved") is not False:
            continue
        draft = raw.get("draft")
        if not isinstance(draft, dict):
            raise EvaluationError("Active candidate is missing a draft")
        descriptors = draft.get("flavorNotes")
        if not isinstance(descriptors, list) or not all(isinstance(item, str) for item in descriptors):
            raise EvaluationError("Active candidate flavorNotes must be a string array")
        origin = draft.get("origin")
        process = draft.get("process")
        candidate_id = raw.get("id")
        if not all(isinstance(value, str) for value in (origin, process, candidate_id)):
            raise EvaluationError("Active candidate is missing text normalization fields")
        active.append(
            CandidateInput(
                candidate_index=len(active),
                candidate_id=candidate_id,
                descriptors=descriptors,
                origin=origin,
                process=process,
            )
        )

    if len(active) != expected_count:
        raise EvaluationError(
            f"Expected {expected_count} non-removed candidates, found {len(active)}"
        )
    return active


def contract_normalize(value: str) -> str:
    return " ".join(unicodedata.normalize("NFKC", value).lower().split())


def render_single_prompt(template: str, candidate: CandidateInput) -> str:
    result = (
        template
        .replace(r'\(descriptors.joined(separator: ", "))', ", ".join(candidate.descriptors))
        .replace(r"\(origin)", candidate.origin)
        .replace(r"\(process)", candidate.process)
    )
    if re.search(r"\\\([^)]+\)", result):
        raise EvaluationError("Unresolved interpolation in single-candidate prompt")
    return result


def render_batch_prompt(template: str, candidates: list[CandidateInput]) -> str:
    encoded = json.dumps(
        [candidate.prompt_value() for candidate in candidates],
        ensure_ascii=False,
        separators=(",", ":"),
    )
    result = template.replace(r"\(inputJSON)", encoded)
    if re.search(r"\\\([^)]+\)", result):
        raise EvaluationError("Unresolved interpolation in batch prompt")
    return result


def response_payload(
    *,
    model: str,
    system_prompt: str,
    user_prompt: str,
    max_output_tokens: int,
) -> dict[str, Any]:
    return {
        "model": model,
        "input": [
            {
                "role": "system",
                "content": [{"type": "input_text", "text": system_prompt}],
            },
            {
                "role": "user",
                "content": [{"type": "input_text", "text": user_prompt}],
            },
        ],
        "temperature": 0,
        "max_output_tokens": max_output_tokens,
        "thinking": {"type": "disabled"},
    }


def token_usage(body: dict[str, Any]) -> dict[str, int | None]:
    usage = body.get("usage")
    if not isinstance(usage, dict):
        return {"input_tokens": None, "output_tokens": None, "total_tokens": None}
    return {
        key: usage.get(key) if isinstance(usage.get(key), int) else None
        for key in ("input_tokens", "output_tokens", "total_tokens")
    }


def http_attempt(
    *,
    api_key: str,
    base_url: str,
    payload: dict[str, Any],
    timeout: int,
) -> AttemptResult:
    request = urllib.request.Request(
        f"{base_url.rstrip('/')}/responses",
        data=json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8"),
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
        },
        method="POST",
    )
    started = time.perf_counter()
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            status = response.status
            raw_body = response.read()
        elapsed_ms = round((time.perf_counter() - started) * 1000)
        try:
            body = json.loads(raw_body)
        except (UnicodeDecodeError, json.JSONDecodeError):
            return AttemptResult(
                body=None,
                record={
                    "status": status,
                    "latency_ms": elapsed_ms,
                    "usage": {
                        "input_tokens": None,
                        "output_tokens": None,
                        "total_tokens": None,
                    },
                    "error_category": "invalid_response_envelope",
                },
                transient=False,
            )
        if not isinstance(body, dict):
            return AttemptResult(
                body=None,
                record={
                    "status": status,
                    "latency_ms": elapsed_ms,
                    "usage": token_usage({}),
                    "error_category": "invalid_response_envelope",
                },
                transient=False,
            )
        return AttemptResult(
            body=body,
            record={
                "status": status,
                "latency_ms": elapsed_ms,
                "usage": token_usage(body),
                "error_category": None,
            },
            transient=False,
        )
    except urllib.error.HTTPError as error:
        elapsed_ms = round((time.perf_counter() - started) * 1000)
        status = error.code
        error.close()
        transient = status in TRANSIENT_HTTP_STATUSES or 500 <= status < 600
        return AttemptResult(
            body=None,
            record={
                "status": status,
                "latency_ms": elapsed_ms,
                "usage": token_usage({}),
                "error_category": "transient_http" if transient else "http",
            },
            transient=transient,
        )
    except (urllib.error.URLError, TimeoutError, socket.timeout):
        elapsed_ms = round((time.perf_counter() - started) * 1000)
        return AttemptResult(
            body=None,
            record={
                "status": None,
                "latency_ms": elapsed_ms,
                "usage": token_usage({}),
                "error_category": "transport",
            },
            transient=True,
        )


def request_with_transport_retries(
    *,
    api_key: str,
    base_url: str,
    payload: dict[str, Any],
    timeout: int,
    max_attempts: int,
) -> tuple[dict[str, Any] | None, list[dict[str, Any]], str | None]:
    attempts: list[dict[str, Any]] = []
    for attempt_number in range(1, max_attempts + 1):
        attempt = http_attempt(
            api_key=api_key,
            base_url=base_url,
            payload=payload,
            timeout=timeout,
        )
        attempts.append({"attempt": attempt_number, **attempt.record})
        if attempt.body is not None:
            return attempt.body, attempts, None
        if not attempt.transient:
            return None, attempts, attempt.record["error_category"]
    return None, attempts, attempts[-1]["error_category"]


def extract_response_text(body: dict[str, Any]) -> str:
    output_text = body.get("output_text")
    if isinstance(output_text, str) and output_text.strip():
        return output_text
    texts: list[str] = []
    output = body.get("output")
    if isinstance(output, list):
        for item in output:
            if not isinstance(item, dict) or not isinstance(item.get("content"), list):
                continue
            for content in item["content"]:
                text = content.get("text") if isinstance(content, dict) else None
                if isinstance(text, str) and text.strip():
                    texts.append(text)
    if not texts:
        raise EvaluationError("invalid_response")
    return "\n".join(texts)


def stripped_json(content: str) -> str:
    trimmed = content.strip()
    if not trimmed.startswith("```"):
        return trimmed
    lines = trimmed.splitlines()
    code_lines = lines[1:]
    while code_lines and not code_lines[0].strip():
        code_lines.pop(0)
    end_index = next(
        (index for index in range(len(code_lines) - 1, -1, -1)
         if code_lines[index].strip() == "```"),
        len(code_lines),
    )
    return "\n".join(code_lines[:end_index])


def decode_json_object(content: str) -> dict[str, Any]:
    try:
        value = json.loads(stripped_json(content))
    except json.JSONDecodeError as error:
        raise EvaluationError("invalid_json") from error
    if not isinstance(value, dict):
        raise EvaluationError("invalid_json")
    return value


def decode_normalized(value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise EvaluationError("invalid_json")
    families = value.get("flavor_families")
    origin = value.get("origin")
    process = value.get("process")
    display = value.get("descriptor_terms_kept_for_display")
    if (
        not isinstance(families, list)
        or not all(isinstance(item, str) for item in families)
        or (origin is not None and not isinstance(origin, str))
        or (process is not None and not isinstance(process, str))
        or not isinstance(display, list)
        or not all(isinstance(item, str) for item in display)
    ):
        raise EvaluationError("invalid_json")
    return {
        "flavor_families": families,
        "origin": origin,
        "process": process,
        "descriptor_terms_kept_for_display": display,
    }


def validate_normalized(
    normalized: dict[str, Any],
    contract: RequestContract,
) -> None:
    families = normalized["flavor_families"]
    origin = normalized["origin"]
    process = normalized["process"]
    if any(family not in contract.allowed_families for family in families):
        raise EvaluationError("unknown_family")
    if origin is not None and contract_normalize(origin) not in contract.allowed_origins:
        raise EvaluationError("invalid_origin_or_process")
    if process is not None and contract_normalize(process) not in contract.allowed_processes:
        raise EvaluationError("invalid_origin_or_process")


def evaluate_batch(
    *,
    candidates: list[CandidateInput],
    contract: RequestContract,
    api_key: str,
    base_url: str,
    model: str,
    timeout: int,
    max_transport_attempts: int,
) -> dict[str, Any]:
    max_output_tokens = min(3_000, max(800, len(candidates) * 220))
    payload = response_payload(
        model=model,
        system_prompt=contract.system_prompt,
        user_prompt=render_batch_prompt(contract.batch_prompt_template, candidates),
        max_output_tokens=max_output_tokens,
    )
    started = time.perf_counter()
    body, attempts, error_category = request_with_transport_retries(
        api_key=api_key,
        base_url=base_url,
        payload=payload,
        timeout=timeout,
        max_attempts=max_transport_attempts,
    )
    outputs: dict[int, dict[str, Any]] = {}
    if body is not None:
        try:
            envelope = decode_json_object(extract_response_text(body))
            items = envelope.get("items")
            if not isinstance(items, list):
                raise EvaluationError("invalid_json")
            decoded_items: list[tuple[int, dict[str, Any]]] = []
            for item in items:
                if not isinstance(item, dict):
                    raise EvaluationError("invalid_json")
                index = item.get("candidate_index")
                if not isinstance(index, int) or isinstance(index, bool):
                    raise EvaluationError("invalid_json")
                decoded_items.append((index, decode_normalized(item)))
            counts = Counter(index for index, _ in decoded_items)
            expected_indexes = {candidate.candidate_index for candidate in candidates}
            for index, normalized in decoded_items:
                if index not in expected_indexes or counts[index] != 1:
                    continue
                try:
                    validate_normalized(normalized, contract)
                except EvaluationError:
                    continue
                outputs[index] = normalized
            if len(outputs) < len(candidates):
                error_category = "partial_invalid_items"
        except EvaluationError as error:
            error_category = str(error)

    wall_clock_ms = round((time.perf_counter() - started) * 1000)
    request_record = {
        "request_id": "batch",
        "candidate_index": None,
        "max_output_tokens": max_output_tokens,
        "latency_ms": sum(item["latency_ms"] for item in attempts),
        "attempt_count": len(attempts),
        "attempts": attempts,
        "valid_item_count": len(outputs),
        "error_category": error_category,
    }
    return summarize_variant(
        candidates=candidates,
        requests=[request_record],
        outputs=outputs,
        wall_clock_ms=wall_clock_ms,
    )


def evaluate_single_candidate(
    *,
    candidate: CandidateInput,
    contract: RequestContract,
    api_key: str,
    base_url: str,
    model: str,
    timeout: int,
    max_transport_attempts: int,
) -> tuple[int, dict[str, Any], dict[str, Any] | None]:
    payload = response_payload(
        model=model,
        system_prompt=contract.system_prompt,
        user_prompt=render_single_prompt(contract.single_prompt_template, candidate),
        max_output_tokens=800,
    )
    started = time.perf_counter()
    body, attempts, error_category = request_with_transport_retries(
        api_key=api_key,
        base_url=base_url,
        payload=payload,
        timeout=timeout,
        max_attempts=max_transport_attempts,
    )
    normalized = None
    if body is not None:
        try:
            normalized = decode_normalized(
                decode_json_object(extract_response_text(body))
            )
            validate_normalized(normalized, contract)
        except EvaluationError as error:
            error_category = str(error)
            normalized = None
    request_record = {
        "request_id": f"single-{candidate.candidate_index}",
        "candidate_index": candidate.candidate_index,
        "max_output_tokens": 800,
        "latency_ms": round((time.perf_counter() - started) * 1000),
        "attempt_count": len(attempts),
        "attempts": attempts,
        "valid_item_count": int(normalized is not None),
        "error_category": error_category,
    }
    return candidate.candidate_index, request_record, normalized


def evaluate_singles(
    *,
    candidates: list[CandidateInput],
    contract: RequestContract,
    api_key: str,
    base_url: str,
    model: str,
    timeout: int,
    max_transport_attempts: int,
    max_concurrency: int,
) -> dict[str, Any]:
    started = time.perf_counter()
    requests: list[dict[str, Any]] = []
    outputs: dict[int, dict[str, Any]] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=max_concurrency) as executor:
        futures = [
            executor.submit(
                evaluate_single_candidate,
                candidate=candidate,
                contract=contract,
                api_key=api_key,
                base_url=base_url,
                model=model,
                timeout=timeout,
                max_transport_attempts=max_transport_attempts,
            )
            for candidate in candidates
        ]
        for future in concurrent.futures.as_completed(futures):
            index, request_record, normalized = future.result()
            requests.append(request_record)
            if normalized is not None:
                outputs[index] = normalized
    requests.sort(key=lambda item: item["candidate_index"])
    return summarize_variant(
        candidates=candidates,
        requests=requests,
        outputs=outputs,
        wall_clock_ms=round((time.perf_counter() - started) * 1000),
    )


def sum_usage(requests: list[dict[str, Any]]) -> dict[str, Any]:
    attempts = [attempt for request in requests for attempt in request["attempts"]]
    result: dict[str, Any] = {
        "reported_attempt_count": sum(
            1 for attempt in attempts if attempt["usage"]["total_tokens"] is not None
        ),
        "attempt_count": len(attempts),
    }
    for field in ("input_tokens", "output_tokens", "total_tokens"):
        values = [
            attempt["usage"][field]
            for attempt in attempts
            if attempt["usage"][field] is not None
        ]
        result[field] = sum(values) if values else None
    return result


def summarize_variant(
    *,
    candidates: list[CandidateInput],
    requests: list[dict[str, Any]],
    outputs: dict[int, dict[str, Any]],
    wall_clock_ms: int,
) -> dict[str, Any]:
    return {
        "wall_clock_latency_ms": wall_clock_ms,
        "logical_request_count": len(requests),
        "network_request_count": sum(request["attempt_count"] for request in requests),
        "valid_item_count": len(outputs),
        "valid_item_rate": round(len(outputs) / len(candidates), 6),
        "tokens": sum_usage(requests),
        "requests": requests,
        "outputs_by_candidate_index": {
            str(index): outputs[index] for index in sorted(outputs)
        },
    }


def compare_outputs(
    candidates: list[CandidateInput],
    batch: dict[str, Any],
    singles: dict[str, Any],
) -> dict[str, Any]:
    batch_outputs = batch["outputs_by_candidate_index"]
    single_outputs = singles["outputs_by_candidate_index"]
    by_candidate = []
    field_matches = Counter()
    comparable_items = 0
    exact_items = 0
    for candidate in candidates:
        key = str(candidate.candidate_index)
        batch_value = batch_outputs.get(key)
        single_value = single_outputs.get(key)
        comparable = batch_value is not None and single_value is not None
        matches = {
            field: (batch_value[field] == single_value[field]) if comparable else None
            for field in FIELDS
        }
        if comparable:
            comparable_items += 1
            field_matches.update(field for field, matched in matches.items() if matched)
            exact_items += int(all(matches.values()))
        by_candidate.append(
            {
                "candidate_index": candidate.candidate_index,
                "candidate_id": candidate.candidate_id,
                "comparable": comparable,
                "field_agreement": matches,
                "all_fields_agree": all(matches.values()) if comparable else None,
            }
        )
    denominator = comparable_items * len(FIELDS)
    return {
        "comparable_item_count": comparable_items,
        "exact_item_count": exact_items,
        "exact_item_rate_among_comparable": (
            round(exact_items / comparable_items, 6) if comparable_items else None
        ),
        "field_agreement_rate_among_comparable": {
            field: (
                round(field_matches[field] / comparable_items, 6)
                if comparable_items else None
            )
            for field in FIELDS
        },
        "overall_field_agreement_rate_among_comparable": (
            round(sum(field_matches.values()) / denominator, 6) if denominator else None
        ),
        "by_candidate": by_candidate,
    }


def ratio(numerator: int | float | None, denominator: int | float | None) -> float | None:
    if numerator is None or denominator in (None, 0):
        return None
    return round(numerator / denominator, 6)


def variant_ratios(batch: dict[str, Any], singles: dict[str, Any]) -> dict[str, Any]:
    batch_tokens = batch["tokens"]
    single_tokens = singles["tokens"]
    return {
        "direction": "individual_over_batch",
        "logical_requests": ratio(
            singles["logical_request_count"], batch["logical_request_count"]
        ),
        "network_requests": ratio(
            singles["network_request_count"], batch["network_request_count"]
        ),
        "wall_clock_latency": ratio(
            singles["wall_clock_latency_ms"], batch["wall_clock_latency_ms"]
        ),
        "input_tokens": ratio(
            single_tokens["input_tokens"], batch_tokens["input_tokens"]
        ),
        "output_tokens": ratio(
            single_tokens["output_tokens"], batch_tokens["output_tokens"]
        ),
        "total_tokens": ratio(
            single_tokens["total_tokens"], batch_tokens["total_tokens"]
        ),
    }


def load_config(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text()) if path.is_file() else {}


def config_secret(config: dict[str, Any]) -> str | None:
    value = config.get("api_key")
    if isinstance(value, dict):
        value = value.get("secret")
    return value if isinstance(value, str) and value else None


def resolve_credentials(args: argparse.Namespace) -> tuple[str, str, str]:
    config = load_config(args.config)
    api_key = args.api_key or os.environ.get("ARK_API_KEY") or config_secret(config)
    model = args.model or os.environ.get("ARK_MODEL") or config.get("model") or DEFAULT_MODEL
    base_url = (
        args.base_url
        or os.environ.get("ARK_BASE_URL")
        or config.get("base_url")
        or DEFAULT_BASE_URL
    )
    if not api_key:
        raise EvaluationError(
            "Ark credential unavailable: set ARK_API_KEY or config.json api_key.secret"
        )
    if not all(isinstance(value, str) and value for value in (model, base_url)):
        raise EvaluationError("Ark model or base URL is invalid")
    return api_key, model, base_url


def contract_metadata(
    *,
    profile: dict[str, Any],
    contract: RequestContract,
    timeout: int,
    max_transport_attempts: int,
) -> dict[str, Any]:
    return {
        "normalizer_source_sha256": sha256_file(NORMALIZER_SOURCE),
        "scanner_source_sha256": sha256_file(SCANNER_SOURCE),
        "profile_sha256": sha256_file(DEFAULT_PROFILE),
        "profile_id": profile["profile_id"],
        "system_prompt_sha256": sha256_bytes(contract.system_prompt.encode()),
        "allowed_label_counts": {
            "flavor_families": len(contract.allowed_families),
            "origins": len(contract.allowed_origins),
            "processes": len(contract.allowed_processes),
        },
        "payload": {
            "api": "responses",
            "temperature": 0,
            "thinking_type": "disabled",
            "timeout_seconds_per_attempt": timeout,
            "batch_max_output_tokens_formula": "min(3000, max(800, candidate_count * 220))",
            "single_max_output_tokens": 800,
        },
        "retry_policy": {
            "max_transport_attempts": max_transport_attempts,
            "transient_transport_only": True,
            "transient_http_statuses": ["408", "429", "5xx"],
            "invalid_output_retries": 0,
            "cost_bound_note": (
                "The active app path constructs CoffeeDescriptorNormalizer(maxRetries: 2), "
                "which can retry invalid model output. This one-trial evaluation suppresses "
                "invalid-output correction calls to honor the requested network cost bound."
            ),
        },
    }


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--session", type=Path, default=DEFAULT_SESSION)
    parser.add_argument("--profile", type=Path, default=DEFAULT_PROFILE)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--config", type=Path, default=ROOT / "config.json")
    parser.add_argument("--api-key", help="Prefer ARK_API_KEY or local config.json")
    parser.add_argument("--model")
    parser.add_argument("--base-url")
    parser.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT_SECONDS)
    parser.add_argument("--max-concurrency", type=int, default=2)
    parser.add_argument(
        "--max-transport-attempts",
        type=int,
        default=DEFAULT_MAX_TRANSPORT_ATTEMPTS,
    )
    parser.add_argument("--expected-candidates", type=int, default=11)
    parser.add_argument("--output-dir", type=Path, default=ROOT / "eval/coffee_taste")
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate inputs, profile integrity, and prompt rendering without network calls.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if not 1 <= args.max_concurrency <= 2:
        raise EvaluationError("--max-concurrency must be 1 or 2")
    if args.timeout != DEFAULT_TIMEOUT_SECONDS:
        raise EvaluationError("The current app normalization timeout is exactly 45 seconds")
    if not 1 <= args.max_transport_attempts <= DEFAULT_MAX_TRANSPORT_ATTEMPTS:
        raise EvaluationError("--max-transport-attempts must be 1 or 2")

    profile = load_profile(args.profile, args.manifest)
    contract = load_request_contract(profile)
    candidates = load_active_candidates(args.session, args.expected_candidates)
    # Render both shapes during dry-run so source drift fails before any request.
    render_batch_prompt(contract.batch_prompt_template, candidates)
    for candidate in candidates:
        render_single_prompt(contract.single_prompt_template, candidate)

    if args.dry_run:
        print(
            json.dumps(
                {
                    "dry_run": True,
                    "candidate_count": len(candidates),
                    "logical_request_count": 1 + len(candidates),
                    "max_concurrency": args.max_concurrency,
                    "images_read": 0,
                    "contract": contract_metadata(
                        profile=profile,
                        contract=contract,
                        timeout=args.timeout,
                        max_transport_attempts=args.max_transport_attempts,
                    ),
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return 0

    api_key, model, base_url = resolve_credentials(args)
    started = time.perf_counter()
    batch = evaluate_batch(
        candidates=candidates,
        contract=contract,
        api_key=api_key,
        base_url=base_url,
        model=model,
        timeout=args.timeout,
        max_transport_attempts=args.max_transport_attempts,
    )
    singles = evaluate_singles(
        candidates=candidates,
        contract=contract,
        api_key=api_key,
        base_url=base_url,
        model=model,
        timeout=args.timeout,
        max_transport_attempts=args.max_transport_attempts,
        max_concurrency=args.max_concurrency,
    )
    created_at = dt.datetime.now(dt.timezone.utc)
    result = {
        "schema_version": 1,
        "created_at": created_at.isoformat(),
        "evaluation": {
            "name": "coffee_descriptor_normalization_request_shapes",
            "order": ["full_batch", "individual"],
            "trial_count_per_shape": 1,
            "candidate_count": len(candidates),
            "max_concurrency": args.max_concurrency,
            "total_wall_clock_latency_ms": round(
                (time.perf_counter() - started) * 1000
            ),
            "model": model,
            "base_url": base_url,
            "currency_cost": None,
            "currency_cost_note": "No repository-visible endpoint pricing was used.",
            "human_gold_available": False,
        },
        "contract": contract_metadata(
            profile=profile,
            contract=contract,
            timeout=args.timeout,
            max_transport_attempts=args.max_transport_attempts,
        ),
        "inputs": [candidate.result_value() for candidate in candidates],
        "variants": {
            "full_batch": batch,
            "individual": singles,
        },
        "agreement": compare_outputs(candidates, batch, singles),
        "ratios": variant_ratios(batch, singles),
        "caveats": [
            "There is no human-labeled gold normalization in this A/B.",
            "Cross-shape agreement measures consistency, not semantic correctness.",
            "The batch shape ran first, so endpoint load over time is a possible confound.",
            "One trial per shape cannot estimate latency variance.",
            "Invalid-output correction retries were disabled by the requested cost bound.",
        ],
    }
    timestamp = created_at.strftime("%Y%m%dT%H%M%SZ")
    output_path = (
        args.output_dir
        / f"normalization-request-shapes-{timestamp}.json"
    )
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(
        json.dumps(
            {
                "output": str(output_path),
                "model": model,
                "candidate_count": len(candidates),
                "full_batch": {
                    key: batch[key]
                    for key in (
                        "wall_clock_latency_ms",
                        "logical_request_count",
                        "network_request_count",
                        "valid_item_count",
                        "valid_item_rate",
                        "tokens",
                    )
                },
                "individual": {
                    key: singles[key]
                    for key in (
                        "wall_clock_latency_ms",
                        "logical_request_count",
                        "network_request_count",
                        "valid_item_count",
                        "valid_item_rate",
                        "tokens",
                    )
                },
                "agreement": {
                    key: result["agreement"][key]
                    for key in (
                        "comparable_item_count",
                        "exact_item_count",
                        "exact_item_rate_among_comparable",
                        "overall_field_agreement_rate_among_comparable",
                        "field_agreement_rate_among_comparable",
                    )
                },
                "ratios": result["ratios"],
            },
            ensure_ascii=False,
            indent=2,
        )
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except EvaluationError as error:
        raise SystemExit(f"error: {error}") from error
