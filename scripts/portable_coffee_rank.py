#!/usr/bin/env python3
"""Rank coffee candidates from aggregate profile statistics only.

The exported profile contains no observation rows, coffee identities, notes,
dates, or brew details. This scorer reproduces the profile-dependent component
of the journal's ``candidate_prior``. Direct-history adjustments remain
unavailable unless the private journal pipeline is used.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import statistics
import unicodedata
from collections import Counter
from pathlib import Path
from typing import Any


PORTABLE_SCHEMA_VERSION = 1

FAMILY_NAMES = {
    "fruit.citrus": "Citrus", "fruit.stone": "Stone fruit",
    "fruit.berry": "Berries", "fruit.tropical": "Tropical fruit",
    "fruit.dried": "Dried fruit", "fruit.melon": "Melon",
    "fruit.grape": "Grape & wine", "fruit.pome": "Apple & pear",
    "floral": "Floral", "spice_herbal": "Spice & herbs", "tea": "Tea",
    "sweet.browning": "Caramel sweetness", "cocoa_nut": "Cocoa & nuts",
    "fermented_alcoholic": "Fermented & alcoholic",
}


def normalized_text(value: Any) -> str:
    text = unicodedata.normalize("NFKC", str(value or "")).lower()
    return " ".join(text.split())


def normalized_key(value: Any) -> str:
    return normalized_text(value)


def canonical_origin(value: Any) -> str:
    raw = str(value or "").strip()
    aliases = {
        "玻利维亚": "Bolivia", "bolivia": "Bolivia",
        "哥伦比亚": "Colombia", "colombia": "Colombia",
        "埃塞俄比亚": "Ethiopia", "ethiopia": "Ethiopia",
        "肯尼亚": "Kenya", "kenya": "Kenya",
        "巴拿马": "Panama", "panama": "Panama",
        "秘鲁": "Peru", "peru": "Peru",
    }
    return aliases.get(normalized_text(raw), raw)


def canonical_process(value: Any) -> str:
    raw = str(value or "").strip()
    key = normalized_text(raw)
    rules = (
        (("carbonic", "maceration", "二氧化碳浸渍", "cm果皮", "cm co-ferment"), "Carbonic Maceration"),
        (("anaerobic washed", "厌氧水洗"), "Anaerobic Washed"),
        (("anaerobic", "anoxic", "厌氧"), "Anaerobic Natural"),
        (("semi-washed", "semi washed", "半水洗"), "Semi-washed"),
        (("honey", "蜜处理"), "Honey"),
        (("washed", "水洗"), "Washed"),
        (("natural", "日晒"), "Natural"),
        (("blend", "拼配", "配方豆"), "Blend"),
    )
    return next((canonical for needles, canonical in rules if any(term in key for term in needles)), raw)


def term_match_spans(haystack: str, term: str) -> list[tuple[int, int]]:
    normalized = normalized_text(term)
    if not normalized:
        return []
    if re.search(r"[a-z0-9]", normalized):
        return [match.span() for match in re.finditer(
            rf"(?<![a-z0-9]){re.escape(normalized)}(?![a-z0-9])", haystack
        )]
    return [match.span() for match in re.finditer(re.escape(normalized), haystack)]


def term_matches(haystack: str, term: str) -> bool:
    return bool(term_match_spans(haystack, term))


def matched_terms(parts: list[str], vocabulary: dict[str, list[str]]) -> list[str]:
    matched: set[str] = set()
    for raw_part in parts:
        part = normalized_text(raw_part)
        hits: list[tuple[int, int, str]] = []
        for key, terms in vocabulary.items():
            for term in terms:
                for start, end in term_match_spans(part, term):
                    hits.append((start, end, key))
        selected: list[tuple[int, int]] = []
        for start, end, key in sorted(
            hits, key=lambda hit: (-(hit[1] - hit[0]), hit[0], hit[2])
        ):
            if any(
                start < kept_end and kept_start < end and (start, end) != (kept_start, kept_end)
                for kept_start, kept_end in selected
            ):
                continue
            if (start, end) not in selected:
                selected.append((start, end))
            matched.add(key)
    return sorted(matched)


def normalized_rating(value: float, config: dict[str, Any]) -> float:
    minimum = float(config["rating_scale"]["min"])
    maximum = float(config["rating_scale"]["max"])
    span = maximum - minimum
    return max(0.0, min(100.0, ((float(value) - minimum) / span) * 100))


def stat_map(rows: list[dict[str, Any]]) -> dict[str, dict[str, Any]]:
    return {normalized_key(row["feature"]): row for row in rows}


def compact_stats(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    return [
        {
            "feature": row["feature"],
            "n": row["observations"],
            "weighted_rating": row.get("weighted_rating"),
        }
        for row in rows
    ]


def profile_digest(profile: dict[str, Any]) -> str:
    unsigned = dict(profile)
    unsigned.pop("profile_id", None)
    canonical = json.dumps(
        unsigned,
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    )
    return hashlib.sha256(canonical.encode()).hexdigest()


def round_tenth(value: float) -> float:
    scaled = float(value) * 10.0
    rounded = math.floor(scaled + 0.5) if scaled >= 0 else math.ceil(scaled - 0.5)
    return rounded / 10.0


def scorer_contract_version() -> str:
    contract = {
        "contract_version": 6,
        "normalization": "Unicode NFKC, lowercase en_US_POSIX-equivalent, collapse whitespace",
        "canonical_aliases": "shared country and process aliases for zh/en candidate fields",
        "term_matching": "per descriptor, longest non-overlapping phrase; identical full phrase may map to multiple families; ASCII alphanumeric boundaries; non-ASCII substring",
        "remote_mapping": "disabled; only deterministic bundled-lexicon matches may affect scores",
        "rounding": "IEEE-754 binary64 multiply by 10, then half away from zero, divide by 10",
        "ranking": "fit descending, novelty descending, canonical candidate id ascending",
        "eligibility": (
            "confirmed or provisional score-field provenance; unresolved score fields fail closed; "
            "explicit multi-origin blends may omit origin"
        ),
        "multi_origin_blend": (
            "missing origin uses unknown_fit and receives no novelty credit from absent origin data"
        ),
        "frontier": "distinct, min fit, familiar bridge, blend descending, fit descending, id ascending",
        "similar_fit": "non-chaining bands anchored at each band's highest fit",
        "scoring": scoring_config(),
    }
    canonical = json.dumps(contract, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canonical.encode()).hexdigest()


def validate_profile(
    profile: dict[str, Any],
    *,
    scorer_version: str | None = None,
) -> None:
    if profile.get("schema_version") != PORTABLE_SCHEMA_VERSION:
        raise ValueError("unsupported portable profile schema")
    if profile.get("mode") != "portable_profile":
        raise ValueError("portable scorer requires mode=portable_profile")
    if profile.get("profile_id") != profile_digest(profile):
        raise ValueError("portable profile digest mismatch")
    if scorer_version is not None and profile.get("scorer_version") != scorer_version:
        raise ValueError("portable scorer version mismatch")
    estate_config = profile.get("scoring", {}).get("estate_signature_bonus", {})
    cap = estate_config.get("cap")
    rules = estate_config.get("rules")
    if cap != 4.0 or not isinstance(rules, list) or not rules:
        raise ValueError("invalid estate signature bonus configuration")
    for rule in rules:
        if (
            not rule.get("id")
            or not rule.get("label")
            or not rule.get("origins")
            or not rule.get("estate_aliases")
            or not rule.get("variety_aliases")
            or not 0 < rule.get("bonus", 0) <= cap
        ):
            raise ValueError("invalid estate signature bonus rule")


def scoring_config() -> dict[str, Any]:
    return {
        "rating_scale": {"min": 0.0, "max": 3.0},
        "fit_weights": {"sensory": 0.75, "origin": 0.15, "process": 0.10},
        "unknown_fit": 50.0,
        "quality_bonus": {
            # Candidate notes are seller claims. Marketing adjectives such as
            # "clean" or "bright" must not move personal Fit.
            "cap": 0.0,
            "signals": {},
        },
        "top_tier_bonus": {"per_family": 2.5, "cap": 5.0},
        "estate_signature_bonus": {
            "cap": 4.0,
            "rules": [
                {
                    "id": "finca_deborah_panama_gesha",
                    "label": "Finca Deborah × Panama Gesha",
                    "origins": ["Panama"],
                    "estate_aliases": ["finca deborah", "deborah estate", "黛博拉庄园", "黛博拉"],
                    "variety_aliases": ["gesha", "geisha", "瑰夏"],
                    "bonus": 3.0,
                },
                {
                    "id": "cgle_cerro_azul_colombia_gesha",
                    "label": "CGLE Cerro Azul × Colombia Gesha",
                    "origins": ["Colombia"],
                    "estate_aliases": ["cerro azul", "finca cerro azul"],
                    "variety_aliases": ["gesha", "geisha", "瑰夏"],
                    "bonus": 4.0,
                },
                {
                    "id": "cgle_las_margaritas_sudan_rume",
                    "label": "CGLE Las Margaritas × Sudan Rume",
                    "origins": ["Colombia"],
                    "estate_aliases": ["las margaritas", "las margaritas farm"],
                    "variety_aliases": ["sudan rume", "苏丹汝梅", "苏丹鲁梅"],
                    "bonus": 4.0,
                },
                {
                    "id": "hacienda_la_esmeralda_panama_gesha",
                    "label": "Hacienda La Esmeralda × Panama Gesha",
                    "origins": ["Panama"],
                    "estate_aliases": ["hacienda la esmeralda", "finca esmeralda", "翡翠庄园"],
                    "variety_aliases": ["gesha", "geisha", "瑰夏"],
                    "bonus": 4.0,
                },
                {
                    "id": "lamastus_panama_gesha",
                    "label": "Lamastus/Elida/Luito × Panama Gesha",
                    "origins": ["Panama"],
                    "estate_aliases": ["lamastus family estates", "elida estate", "luito estate"],
                    "variety_aliases": ["gesha", "geisha", "瑰夏"],
                    "bonus": 4.0,
                },
                {
                    "id": "finca_el_injerto_signature",
                    "label": "Finca El Injerto × Pacamara/Gesha",
                    "origins": ["Guatemala"],
                    "estate_aliases": ["finca el injerto", "el injerto"],
                    "variety_aliases": ["pacamara", "gesha", "geisha", "帕卡马拉", "瑰夏"],
                    "bonus": 4.0,
                },
                {
                    "id": "gesha_village_ethiopia_gesha",
                    "label": "Gesha Village × Ethiopia Gesha",
                    "origins": ["Ethiopia"],
                    "estate_aliases": ["gesha village", "瑰夏村"],
                    "variety_aliases": ["gesha", "geisha", "瑰夏"],
                    "bonus": 4.0,
                },
                {
                    "id": "ninety_plus_gesha",
                    "label": "Ninety Plus × Gesha",
                    "origins": ["Panama", "Ethiopia"],
                    "estate_aliases": ["ninety plus", "ninetyplus", "gesha estates", "barú estates"],
                    "variety_aliases": ["gesha", "geisha", "瑰夏"],
                    "bonus": 4.0,
                },
            ],
        },
        "roaster_bonus": {"scale": 0.09, "cap": 3.0},
        "novelty": {
            "weights": {"category": 0.50, "origin": 0.25, "process": 0.25},
            "category_full_familiarity_observations": 6,
            "origin_familiarity": {"known": 80.0, "unknown": 10.0},
            "process_familiarity": {"known": 80.0, "unknown": 20.0},
        },
        "frontier": {
            "min_fit": 60.0,
            "novelty_weight": 0.55,
            "fit_weight": 0.45,
            "min_top_tier_count": 3,
            "min_category_observations": 6,
        },
        "near_tie_fit_delta": 1.5,
        "history": {
            "mode": "unavailable_without_private",
            "fit_bonus": None,
            "novelty_penalty": None,
        },
    }


def build_portable_profile(
    observations: list[dict[str, Any]],
    *,
    dataset_generated_at: str,
    scorer_version: str,
) -> dict[str, Any]:
    """Build irreversible sufficient statistics from private observations."""
    from build_coffee_taste_dataset import CATEGORY_TERMS, QUALITY_TERMS
    from evaluate_coffee_taste_prompts import (
        TOP_TIER_MIN_OBSERVATIONS,
        build_evidence_packet,
    )

    packet = build_evidence_packet(observations)
    tiers = Counter(
        item["rating"].get("label")
        for item in observations
        if item["rating"].get("score") is not None
    )
    profile: dict[str, Any] = {
        "schema_version": PORTABLE_SCHEMA_VERSION,
        "mode": "portable_profile",
        "dataset_generated_at": dataset_generated_at,
        "scorer_version": scorer_version,
        "privacy": {
            "classification": "derived_personal_preference_aggregates",
            "contains_raw_observations": False,
            "contains_coffee_identities": False,
            "contains_notes_dates_or_brew_details": False,
            "history_adjustment_available": False,
        },
        "evidence_base": {
            "rated_observations": sum(tiers.values()),
            "rating_distribution": dict(sorted(tiers.items())),
        },
        "statistics": {
            "category_stats": compact_stats(packet["category_stats"]),
            "origin_stats": compact_stats(packet["origin_stats"]),
            "process_stats": compact_stats(packet["process_stats"]),
            "roaster_stats": compact_stats(packet.get("roaster_stats", [])),
            "top_tier_families": [
                {
                    "category": row["category"],
                    "top_tier_count": row["top_tier_count"],
                }
                for row in packet["top_tier_family_stats"]
                if row["top_tier_count"] >= TOP_TIER_MIN_OBSERVATIONS
            ],
        },
        "lexicon": {
            "category_terms": {
                key: list(terms) for key, terms in sorted(CATEGORY_TERMS.items())
            },
            "quality_terms": {
                key: list(terms) for key, terms in sorted(QUALITY_TERMS.items())
            },
            "matching": "NFKC lowercase; ASCII word boundaries; CJK substring",
        },
        "scoring": scoring_config(),
    }
    profile["profile_id"] = profile_digest(profile)
    return profile


def score_candidate(
    candidate: dict[str, Any],
    profile: dict[str, Any],
) -> dict[str, Any]:
    candidate = normalized_candidate(candidate, profile)
    config = profile["scoring"]
    stats = profile["statistics"]
    categories = candidate.get("pre_matched_families") or []
    quality_signals = matched_terms(
        candidate.get("descriptors", []),
        profile["lexicon"]["quality_terms"],
    )
    unmatched_descriptors = [
        descriptor
        for descriptor in candidate.get("descriptors", [])
        if not matched_terms([descriptor], profile["lexicon"]["category_terms"])
        and not matched_terms([descriptor], profile["lexicon"]["quality_terms"])
    ]
    category_stats = stat_map(stats["category_stats"])
    origin_stats = stat_map(stats["origin_stats"])
    process_stats = stat_map(stats["process_stats"])
    roaster_stats = stat_map(stats.get("roaster_stats", []))

    family_breakdown = []
    family_scores = []
    for category in categories:
        row = category_stats.get(normalized_key(category))
        score = (
            normalized_rating(row["weighted_rating"], config)
            if row and row.get("weighted_rating") is not None else None
        )
        if score is not None:
            family_scores.append(score)
        family_breakdown.append({
            "category": category,
            "n": row["n"] if row else 0,
            "weighted_rating": row.get("weighted_rating") if row else None,
            "score": round_tenth(score) if score is not None else None,
        })
    sensory_fit = (
        statistics.mean(family_scores)
        if family_scores else config["unknown_fit"]
    )

    origin_row = origin_stats.get(normalized_key(canonical_origin(candidate.get("origin"))))
    process_row = process_stats.get(normalized_key(canonical_process(candidate.get("process"))))
    origin_fit = (
        normalized_rating(origin_row["weighted_rating"], config)
        if origin_row and origin_row.get("weighted_rating") is not None
        else config["unknown_fit"]
    )
    process_fit = (
        normalized_rating(process_row["weighted_rating"], config)
        if process_row and process_row.get("weighted_rating") is not None
        else config["unknown_fit"]
    )
    weights = config["fit_weights"]
    base_fit = (
        sensory_fit * weights["sensory"]
        + origin_fit * weights["origin"]
        + process_fit * weights["process"]
    )

    quality_cfg = config["quality_bonus"]
    quality_bonus = min(
        quality_cfg["cap"],
        sum(quality_cfg["signals"].get(signal, 0.0) for signal in quality_signals),
    )
    top_tier = {row["category"] for row in stats["top_tier_families"]}
    top_cfg = config["top_tier_bonus"]
    top_tier_hits = sorted(top_tier.intersection(categories))
    top_tier_bonus = min(top_cfg["cap"], top_cfg["per_family"] * len(top_tier_hits))

    estate_cfg = config["estate_signature_bonus"]
    estate_sources = [candidate.get("farm"), candidate.get("name")]
    variety_sources = [candidate.get("variety"), candidate.get("name")]
    matched_estate_signatures = [
        rule for rule in estate_cfg["rules"]
        if canonical_origin(candidate.get("origin")) in rule["origins"]
        and any(
            term_matches(normalized_text(source), alias)
            for source in estate_sources if normalized_text(source)
            for alias in rule["estate_aliases"]
        )
        and any(
            term_matches(normalized_text(source), alias)
            for source in variety_sources if normalized_text(source)
            for alias in rule["variety_aliases"]
        )
    ]
    estate_signature = max(
        matched_estate_signatures,
        key=lambda rule: (float(rule["bonus"]), rule["id"]),
        default=None,
    )
    estate_signature_bonus = min(
        float(estate_cfg["cap"]),
        float(estate_signature["bonus"]) if estate_signature else 0.0,
    )

    roaster_row = roaster_stats.get(normalized_key(candidate.get("roaster")))
    roaster_bonus = 0.0
    if roaster_row and roaster_row.get("weighted_rating") is not None:
        scaled = normalized_rating(roaster_row["weighted_rating"], config)
        roaster_cfg = config["roaster_bonus"]
        roaster_bonus = max(
            -roaster_cfg["cap"],
            min(roaster_cfg["cap"], (scaled - 50.0) * roaster_cfg["scale"]),
        )
    profile_fit = min(
        100.0,
        base_fit + quality_bonus + top_tier_bonus + estate_signature_bonus + roaster_bonus,
    )

    novelty_cfg = config["novelty"]
    category_familiarity_scores = [
        min(
            1.0,
            category_stats[normalized_key(category)]["n"]
            / novelty_cfg["category_full_familiarity_observations"],
        ) * 100
        for category in categories
        if normalized_key(category) in category_stats
    ]
    category_familiarity = (
        statistics.mean(category_familiarity_scores)
        if category_familiarity_scores else 0.0
    )
    origin_familiarity = novelty_cfg["origin_familiarity"][
        "known" if origin_row or candidate.get("is_multi_origin_blend") else "unknown"
    ]
    process_familiarity = novelty_cfg["process_familiarity"][
        "known" if process_row else "unknown"
    ]
    novelty_weights = novelty_cfg["weights"]
    profile_novelty = 100 - (
        category_familiarity * novelty_weights["category"]
        + origin_familiarity * novelty_weights["origin"]
        + process_familiarity * novelty_weights["process"]
    )
    profile_novelty = max(0.0, min(100.0, profile_novelty))

    top_tier_by_category = {
        row["category"]: row["top_tier_count"]
        for row in stats["top_tier_families"]
    }
    familiar_bridges = [
        {
            "category": category,
            "top_tier_count": top_tier_by_category[category],
            "observations": category_stats[normalized_key(category)]["n"],
        }
        for category in categories
        if bridge_qualifies(
            top_tier_by_category.get(category, 0),
            category_stats.get(normalized_key(category), {}).get("n", 0),
            config,
        )
    ]
    novelty_dimensions = [
        value for value in (
            "an origin absent from this profile snapshot"
            if origin_row is None and not candidate.get("is_multi_origin_blend") else None,
            "a process absent from this profile snapshot" if process_row is None else None,
            "flavor families with sparse snapshot coverage" if category_familiarity < 100 else None,
        ) if value is not None
    ]

    return {
        "candidate_id": candidate["id"],
        "roaster": candidate.get("roaster"),
        "name": candidate.get("name"),
        "score_mode": "portable_profile",
        "profile_fit_score": round_tenth(profile_fit),
        "profile_novelty_score": round_tenth(profile_novelty),
        "history_adjustment": None,
        "personalized_fit_score": None,
        "personalized_novelty_score": None,
        "fit_score": round_tenth(profile_fit),
        "novelty_score": round_tenth(profile_novelty),
        "components": {
            "sensory_fit": round_tenth(sensory_fit),
            "origin_fit": round_tenth(origin_fit),
            "process_fit": round_tenth(process_fit),
            "base_fit": round_tenth(base_fit),
            "quality_claim_bonus": round_tenth(quality_bonus),
            "top_tier_affinity_bonus": round_tenth(top_tier_bonus),
            "estate_signature_bonus": round_tenth(estate_signature_bonus),
            "roaster_affinity_bonus": round_tenth(roaster_bonus),
        },
        "estate_signature": (
            {"id": estate_signature["id"], "label": estate_signature["label"]}
            if estate_signature else None
        ),
        "descriptor_categories": categories,
        "unmatched_descriptors": unmatched_descriptors,
        "family_breakdown": family_breakdown,
        "top_tier_hits": top_tier_hits,
        "familiar_bridges": familiar_bridges,
        "novelty_dimensions": novelty_dimensions,
        "missing_signals": ["direct_history"],
    }


def recommendation_reason(row: dict[str, Any], *, frontier: bool) -> str:
    bridge_ids = [item["category"] for item in row.get("familiar_bridges", [])]
    labels = ", ".join(FAMILY_NAMES.get(item, item) for item in bridge_ids[:3])
    evidence = (
        f"its seller notes connect to {labels}, which recur in your higher-rated coffees"
        if labels else
        "its seller notes have no computed familiar bridge in the current profile"
    )
    signature = row.get("estate_signature")
    provenance = (
        f" Its verified estate/variety combination matches the curated signature "
        f"{signature['label']} (+{row['components']['estate_signature_bonus']:.1f} Fit)."
        if signature else ""
    )
    unmatched = row.get("unmatched_descriptors", [])
    gap = (
        " Unrecognized original seller terms did not affect Fit: "
        + ", ".join(unmatched) + "."
        if unmatched else ""
    )
    if frontier:
        dimensions = row.get("novelty_dimensions", [])
        exploration = (
            f", while adding {dimensions[0]} for exploration"
            if dimensions else
            "; no computed novelty dimension was identified"
        )
        return (
            f"Why this pick: {evidence}{exploration}.{provenance}{gap} "
            "Seller notes are claims, not guaranteed cup results."
        )
    return (
        f"Why this pick: {evidence}.{provenance}{gap} "
        "Seller notes are claims, not guaranteed cup results."
    )


def normalized_candidate(candidate: dict[str, Any], profile: dict[str, Any]) -> dict[str, Any]:
    """Apply the reviewed normalization contract used by Swift.

    Only deterministic local matches are score inputs. Remote or caller-supplied
    family mappings are ignored so stale or forged derived values cannot affect
    ranking. Eligibility/provenance remain unchanged and are checked separately.
    """
    normalized = dict(candidate)
    terms = profile["lexicon"]["category_terms"]
    deterministic = matched_terms(candidate.get("descriptors", []), terms)
    normalized["pre_matched_families"] = deterministic
    normalized["origin"] = canonical_origin(candidate.get("origin"))
    normalized["process"] = canonical_process(candidate.get("process"))
    return normalized


def explorer_exclusion_reason(candidate: dict[str, Any], profile: dict[str, Any]) -> str | None:
    candidate = normalized_candidate(candidate, profile)
    score_fields = {"roaster", "name", "origin", "process", "flavor_notes"}
    required_score_fields = score_fields - {"origin"} if candidate.get("is_multi_origin_blend") else score_fields
    if not (candidate.get("is_confirmed") or candidate.get("is_provisional")):
        return "Confirm this candidate after reviewing the extracted fields."
    if set(candidate.get("unresolved_fields") or []).intersection(required_score_fields):
        return "Resolve uncertain score inputs before comparison."
    for field, label in (
        ("roaster", "Roaster"),
        ("name", "Full coffee name"),
        ("origin", "Origin"),
        ("process", "Process"),
    ):
        if field == "origin" and candidate.get("is_multi_origin_blend"):
            continue
        if not normalized_text(candidate.get(field)):
            return f"{label} is required."
    families = candidate.get("pre_matched_families") or []
    if not set(families).issubset(profile["lexicon"]["category_terms"]):
        return "Normalized flavor families must belong to the bundled profile."
    if not families:
        return "Add at least one seller flavor note recognized by the profile."
    if not required_score_fields.issubset(set(candidate.get("confirmed_fields", []))):
        return "Confirm every field used by the scorer."
    provenance = candidate.get("field_provenance") or {}
    if not all(provenance.get(field) in {"extracted", "userEntered"} for field in required_score_fields):
        return "Every score input needs visible or user-entered provenance."
    return None


def similar_fit_bands(rows: list[dict[str, Any]], threshold: float) -> list[list[str]]:
    bands: list[list[str]] = []
    anchor_fit: float | None = None
    for row in rows:
        fit = float(row["profile_fit_score"])
        if anchor_fit is None or anchor_fit - fit > threshold:
            bands.append([])
            anchor_fit = fit
        bands[-1].append(row["candidate_id"])
    return bands


def bridge_qualifies(top_tier_count: int, observations: int, config: dict[str, Any]) -> bool:
    frontier = config["frontier"]
    return (
        top_tier_count >= frontier["min_top_tier_count"]
        and observations >= frontier["min_category_observations"]
    )


def resolve_scored_rows(rows: list[dict[str, Any]], profile: dict[str, Any]) -> dict[str, Any]:
    ranked = sorted(rows, key=lambda row: (
        -row["profile_fit_score"],
        -row["profile_novelty_score"],
        row["candidate_id"],
    ))
    if not ranked:
        raise ValueError("no scorable candidates")
    best = ranked[0]
    frontier_cfg = profile["scoring"]["frontier"]
    frontier = next(iter(sorted(
        [
            row for row in ranked
            if row["candidate_id"] != best["candidate_id"]
            and row["profile_fit_score"] >= frontier_cfg["min_fit"]
            and row.get("familiar_bridges")
        ],
        key=lambda row: (
            -(row["profile_novelty_score"] * frontier_cfg["novelty_weight"]
              + row["profile_fit_score"] * frontier_cfg["fit_weight"]),
            -row["profile_fit_score"],
            row["candidate_id"],
        ),
    )), None)
    return {
        "ranking": ranked,
        "best_supported_match": best["candidate_id"],
        "top_fit_candidates": [
            row["candidate_id"] for row in ranked
            if row["profile_fit_score"] == best["profile_fit_score"]
            and row["profile_novelty_score"] == best["profile_novelty_score"]
        ],
        "frontier_pick": frontier["candidate_id"] if frontier else None,
        "similar_fit_bands": similar_fit_bands(
            ranked,
            profile["scoring"]["near_tie_fit_delta"],
        ),
    }


def compare_explorer_candidates(
    candidates: list[dict[str, Any]],
    profile: dict[str, Any],
) -> dict[str, Any]:
    validate_profile(profile, scorer_version=scorer_contract_version())
    rows = []
    excluded = []
    for candidate in candidates:
        candidate = normalized_candidate(candidate, profile)
        reason = explorer_exclusion_reason(candidate, profile)
        if reason is None:
            rows.append(score_candidate(candidate, profile))
        else:
            excluded.append({"candidate_id": candidate["id"], "reason": reason})
    resolved = resolve_scored_rows(rows, profile)
    result = {
        "score_mode": "portable_profile",
        "profile_id": profile["profile_id"],
        "scorer_version": profile["scorer_version"],
        "history_adjustment_available": False,
        "excluded": excluded,
        **resolved,
    }
    by_id = {row["candidate_id"]: row for row in resolved["ranking"]}
    result["recommendation_reasons"] = {
        "best_supported_match": recommendation_reason(
            by_id[resolved["best_supported_match"]], frontier=False
        ),
        "frontier_pick": (
            recommendation_reason(by_id[resolved["frontier_pick"]], frontier=True)
            if resolved["frontier_pick"] else None
        ),
        "top_fit_candidates": {
            candidate_id: recommendation_reason(by_id[candidate_id], frontier=False)
            for candidate_id in resolved["top_fit_candidates"]
        },
    }
    return result


def rank_candidates(
    candidates: list[dict[str, Any]],
    profile: dict[str, Any],
) -> dict[str, Any]:
    validate_profile(profile, scorer_version=scorer_contract_version())
    rows = [
        score_candidate(candidate, profile)
        for candidate in candidates
    ]
    if not rows:
        raise ValueError("no available candidates")
    resolved = resolve_scored_rows(rows, profile)
    return {
        "score_mode": "portable_profile",
        "profile_id": profile["profile_id"],
        "scorer_version": profile["scorer_version"],
        "history_adjustment_available": False,
        "safe_match": resolved["best_supported_match"],
        "frontier_pick": resolved["frontier_pick"],
        "similar_fit_bands": resolved["similar_fit_bands"],
        "ranking": resolved["ranking"],
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", type=Path, required=True)
    parser.add_argument("--candidates", type=Path, required=True)
    args = parser.parse_args()
    profile = json.loads(args.profile.read_text())
    scorer_version = scorer_contract_version()
    validate_profile(profile, scorer_version=scorer_version)
    candidate_document = json.loads(args.candidates.read_text())
    print(json.dumps(
        compare_explorer_candidates(candidate_document["candidates"], profile),
        ensure_ascii=False,
        indent=2,
    ))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
