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


# Each group begins with its published English display name.
ROASTER_ALIAS_GROUPS = (
    ("Terraform Coffee Roasters", "Terraform", "启程拓殖", "啟程拓殖"),
    ("Savage Coffees", "Savage Coffee", "Savage"),
    ("Budha's Coffee Roastery", "Budha’s Coffee Roastery", "Budhas Kafferosteri", "Budha's", "Budha’s", "Budhas", "Budha"),
    ("Small Arms Big Heart", "有容乃大", "有容乃大 Small Arms Big Heart", "Small Arms Big Heart 有容乃大"),
    ("Prodigal Coffee", "Prodigal", "PRODIGAL COFFEE"),
)
_ROASTER_NAME_BY_ALIAS = {
    normalized_text(alias): group[0]
    for group in ROASTER_ALIAS_GROUPS
    for alias in group
}


def canonical_roaster_name(value: Any) -> str:
    """Return the group's first spelling for a curated alias, else the input."""
    return _ROASTER_NAME_BY_ALIAS.get(normalized_text(value), " ".join(str(value or "").split()))


def roaster_identity(value: Any) -> str:
    return normalized_text(canonical_roaster_name(value))


# Seller intensity claims that extraction may return as flavor notes. They name
# no flavor family, so they are archived seller sensory, never scored or reported
# as vocabulary gaps. Exact whole descriptors only.
SELLER_INTENSITY_WORDING = {
    "acidity": ("中低酸度", "中等酸度", "中低酸度咖啡"),
    "sweetness": ("非常甜",),
}
_SELLER_INTENSITY_DESCRIPTORS = {
    normalized_text(term)
    for terms in SELLER_INTENSITY_WORDING.values()
    for term in terms
}


def is_seller_intensity_wording(descriptor: Any) -> bool:
    return normalized_text(descriptor) in _SELLER_INTENSITY_DESCRIPTORS


ORIGIN_ALIAS_GROUPS = (
    ("Bolivia", "玻利维亚", "玻利維亞"), ("Brazil", "巴西"),
    ("Burundi", "布隆迪"), ("China", "中国", "中國"),
    ("Colombia", "哥伦比亚", "哥倫比亞", "Columbia"), ("Costa Rica", "哥斯达黎加", "哥斯大黎加"),
    ("Ecuador", "厄瓜多尔", "厄瓜多爾"), ("El Salvador", "萨尔瓦多", "薩爾瓦多"),
    ("Ethiopia", "埃塞俄比亚", "埃塞俄比亞", "衣索比亞", "埃塞", "Éthiopie", "Ethiopie"),
    ("Guatemala", "危地马拉", "瓜地馬拉"), ("Honduras", "洪都拉斯", "宏都拉斯"),
    ("India", "印度"), ("Indonesia", "印度尼西亚", "印度尼西亞", "印尼"),
    ("Kenya", "肯尼亚", "肯尼亞", "肯亞"), ("Mexico", "墨西哥"),
    ("Nicaragua", "尼加拉瓜"), ("Panama", "巴拿马", "巴拿馬"),
    ("Papua New Guinea", "巴布亚新几内亚", "巴布亞紐幾內亞"),
    ("Peru", "秘鲁", "秘魯"), ("Rwanda", "卢旺达", "盧旺達", "盧安達"),
    ("Tanzania", "坦桑尼亚", "坦桑尼亞", "坦尚尼亞"), ("Thailand", "泰国", "泰國"),
    ("Uganda", "乌干达", "烏干達"), ("United States", "美国", "美國", "USA"),
    ("Vietnam", "越南"), ("Yemen", "也门", "葉門"),
)
_ORIGIN_NAME_BY_ALIAS = {
    normalized_text(alias): group[0] for group in ORIGIN_ALIAS_GROUPS for alias in group
}


def canonical_origin(value: Any) -> str:
    parts = (part.strip() for part in str(value or "").split("/"))
    return " / ".join(_ORIGIN_NAME_BY_ALIAS.get(normalized_text(part), part) for part in parts if part)


PROCESS_RULES: tuple[tuple[tuple[str, ...], str], ...] = (
    (("carbonic", "maceration", "二氧化碳浸渍", "cm果皮", "cm co-ferment"), "Carbonic Maceration"),
    (("anaerobic washed", "厌氧水洗", "水洗厌氧"), "Anaerobic Washed"),
    (("anaerobic honey", "厌氧蜜处理", "蜜处理厌氧"), "Anaerobic Honey"),
    (("anaerobic", "anoxic", "厌氧"), "Anaerobic Natural"),
    (("semi-washed", "semi washed", "半水洗"), "Semi-washed"),
    (("honey", "蜜处理"), "Honey"),
    (("washed", "水洗", "lavé", "lave"), "Washed"),
    (("natural", "naturelle", "日晒"), "Natural"),
    (("blend", "拼配", "配方豆"), "Blend"),
)


def canonical_process(value: Any) -> str:
    raw = str(value or "").strip()
    if not raw:
        return ""
    key = normalized_text(raw)
    return next((canonical for needles, canonical in PROCESS_RULES if any(term in key for term in needles)), raw)


VARIETY_ALIAS_GROUPS = (
    ("Gesha", "geisha", "gesha", "gesha 瑰夏", "瑰夏", "green tip geisha", "gesha 1931", "gesha peaberry", "african gesha", "inca gesha", "gesha inca"),
    ("Heirloom", "原生种", "原生种 heirloom", "heirloom", "ethiopian landrace", "ethiopia landrace", "landrace"),
    ("SL9", "sl9*", "sl9"),
    ("SL28", "sl28", "sl 28"),
    ("SL34", "sl34", "sl 34"),
    ("Ruiru 11", "ru11", "ru", "ruiru 11", "ruiru11"),
    ("Batian", "batian", "巴蒂安"),
    ("Sudan Rume", "sudan rume", "rume sudan", "苏丹汝梅", "苏丹鲁梅"),
    ("Java", "java", "java peaberry"),
    ("Sidra", "sidra"),
    ("Pink Bourbon", "pink bourbon", "粉红波旁"),
    ("Bourbon", "bourbon", "波旁"),
    ("Papayo", "yellow papayo", "papayo"),
    ("Tabi", "tabi"),
    ("Yemenia", "yemania", "yemenia"),
    ("Kurume", "kurume"),
    ("Dega", "dega"),
    ("Pacamara", "pacamara", "帕卡马拉"),
    ("Laurina", "laurina", "尖身波旁"),
    ("Eugenioides", "eugenioides"),
    ("Wush Wush", "wush wush"),
    ("Caturra", "caturra", "卡杜拉"),
    ("Catuai", "catuai", "catuaí", "catuai peaberry", "卡杜艾"),
    ("Typica", "typica", "铁皮卡"),
    ("Maragogype", "maragogype", "maragogipe", "象豆"),
    ("Chiroso", "chiroso"),
    ("74158", "74158"),
    ("74110", "74110"),
    ("74112", "74112"),
)
_VARIETY_NAME_BY_ALIAS = {
    normalized_text(alias): group[0]
    for group in VARIETY_ALIAS_GROUPS
    for alias in group
}
_NON_VARIETY_TOKENS = {
    "", "unknown", "blend", "拼配", "未知", "n/a", "none", "null",
    *_ORIGIN_NAME_BY_ALIAS.keys(),
}


def canonical_varieties(value: Any) -> list[str]:
    raw = str(value or "").strip()
    if not raw:
        return []
    result: list[str] = []
    seen: set[str] = set()
    for part in re.split(r"[/&,、+]+", raw):
        cleaned = re.sub(r"\([^)]*\)|（[^）]*）", " ", part)
        collapsed = " ".join(cleaned.split())
        key = normalized_text(collapsed)
        if key in _NON_VARIETY_TOKENS:
            continue
        canonical = _VARIETY_NAME_BY_ALIAS.get(key, collapsed)
        canonical_key = normalized_text(canonical)
        if canonical_key in _NON_VARIETY_TOKENS or canonical_key in seen:
            continue
        seen.add(canonical_key)
        result.append(canonical)
    return result


def canonical_variety(value: Any) -> str:
    return " / ".join(canonical_varieties(value))


FERMENT_PROCESS_NEEDLES = (
    "anaerobic", "anoxic", "carbonic", "thermal shock", "co-ferment", "co ferment",
    "koji", "yeast", "infus", "experimental", "厌氧", "二氧化碳", "热冲击", "酵母", "酒桶",
)
ROAST_STYLE_TEXT_RULES: tuple[tuple[tuple[str, ...], str], ...] = (
    (("ultra-light", "ultra light", "ultralight", "nordic", "极浅", "超浅"), "ultra_light"),
    ((
        "light-medium", "light medium", "medium-light", "medium light",
        "omni", "中浅", "浅中", "中烘", "medium-dark", "medium dark",
        "中深", "深烘", "dark", "medium",
    ), "omni_light_medium"),
    (("light roast", "浅烘", "浅度烘焙", "light"), "light_filter"),
)
ROAST_STYLE_ROASTER_MAP: dict[str, str] = {
    **{
        roaster_identity(name): "ultra_light"
        for name in (
            "SEY", "April", "La Cabra", "Tim Wendelboe", "Prodigal Coffee",
            "Coffee Collective", "Drop Coffee", "Subtext", "Morgan Coffee Roasters",
        )
    },
    **{
        roaster_identity(name): "expressive_ferment"
        for name in ("DAK", "Manhattan", "Black & White", "Friedhats")
    },
    **{
        roaster_identity(name): "light_filter"
        for name in (
            "Heart Roasters", "Small Arms Big Heart", "Onyx", "Kurasu", "Leaves",
            "Glitch", "Ilse", "Shokunin", "Passenger", "Regalia", "Luna",
        )
    },
}


def canonical_roast_style(
    roaster: Any,
    process: Any,
    roast_texts: list[str] | tuple[str, ...] = (),
) -> str | None:
    proc = canonical_process(process)
    proc_key = normalized_text(process)
    if (
        proc in {"Anaerobic Natural", "Anaerobic Honey", "Anaerobic Washed", "Carbonic Maceration"}
        or any(needle in proc_key for needle in FERMENT_PROCESS_NEEDLES)
    ):
        return "expressive_ferment"
    combined_text = normalized_text(" ".join(str(item or "") for item in roast_texts if str(item or "").strip()))
    if combined_text:
        for needles, style in ROAST_STYLE_TEXT_RULES:
            if any(needle in combined_text for needle in needles):
                return style
    roaster_key = roaster_identity(canonical_roaster_name(roaster))
    if roaster_key in ROAST_STYLE_ROASTER_MAP:
        return ROAST_STYLE_ROASTER_MAP[roaster_key]
    if proc:
        return "light_filter"
    return None


def compute_rarity_highlights(candidate: dict[str, Any], config: dict[str, Any]) -> list[str]:
    rules = config.get("rarity_rules") or {}
    highlights: list[str] = []
    seen: set[str] = set()
    variety_text = normalized_text(" ".join(
        str(candidate.get(field) or "") for field in ("variety", "name")
    ))
    canonical_vars = {normalized_text(item) for item in canonical_varieties(candidate.get("variety"))}
    for rule in rules.get("rare_cultivars", []):
        canonical = normalized_text(rule.get("canonical"))
        aliases = rule.get("aliases") or [rule.get("canonical")]
        if canonical in canonical_vars or (
            variety_text and any(term_matches(variety_text, alias) for alias in aliases)
        ):
            badge = str(rule["badge"])
            if badge not in seen:
                seen.add(badge)
                highlights.append(badge)
    origin = canonical_origin(candidate.get("origin"))
    terroir_text = normalized_text(" ".join(
        str(candidate.get(field) or "") for field in ("farm", "name")
    ))
    for rule in rules.get("notable_terroirs", []):
        allowed_origins = rule.get("origins") or []
        if allowed_origins and origin not in allowed_origins:
            continue
        aliases = rule.get("aliases") or []
        if terroir_text and any(term_matches(terroir_text, alias) for alias in aliases):
            badge = str(rule["badge"])
            if badge not in seen:
                seen.add(badge)
                highlights.append(badge)
    return highlights[:3]


def term_match_spans(haystack: str, term: str) -> list[tuple[int, int]]:
    normalized = normalized_text(term)
    if not normalized:
        return []
    if re.search(r"[a-z0-9]", normalized):
        return [match.span() for match in re.finditer(
            rf"(?<![a-z0-9]){re.escape(normalized)}(?![a-z0-9])", haystack
        )]
    if len(normalized) == 1:
        return [(0, len(haystack))] if haystack == normalized else []
    return [match.span() for match in re.finditer(re.escape(normalized), haystack)]


def term_matches(haystack: str, term: str) -> bool:
    return bool(term_match_spans(haystack, term))


def matched_terms(parts: list[str], vocabulary: dict[str, list[str]]) -> list[str]:
    matched: set[str] = set()
    from coffee_flavor_lexicon import translate_flavor_note

    for raw_part in parts:
        part = normalized_text(translate_flavor_note(str(raw_part or "")))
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
        "contract_version": 15,
        "normalization": "Unicode NFKC, lowercase en_US_POSIX-equivalent, collapse whitespace; a whole flavor note in another language translates to one existing Chinese or English lexicon term before matching",
        "flavor_note_translations": [
            [item.source, item.canonical] for item in __import__(
                "coffee_flavor_lexicon", fromlist=["REVIEWED_FLAVOR_TRANSLATIONS"]
            ).REVIEWED_FLAVOR_TRANSLATIONS
        ],
        "canonical_aliases": "shared country, process, and variety aliases for zh/en candidate fields",
        "term_matching": "per descriptor, longest non-overlapping phrase; identical full phrase may map to multiple families; ASCII alphanumeric boundaries; one-character CJK whole-descriptor only; longer non-ASCII substring",
        "confirmed_flavor_aliases": (
            "explicitly reviewed mappings may replace unmatched raw descriptors with an exact bundled "
            "term in one family, excluding quality and intensity wording; ignore remote family IDs"
        ),
        "classified_flavor_families": (
            "LLM-classified 1..2 bundled family keys persisted in learned cache apply only after "
            "bundled lexicon/quality/intensity and confirmed aliases"
        ),
        "seller_intensity_wording": SELLER_INTENSITY_WORDING,
        "roaster_alias_groups": ROASTER_ALIAS_GROUPS,
        "origin_alias_groups": ORIGIN_ALIAS_GROUPS,
        "variety_alias_groups": VARIETY_ALIAS_GROUPS,
        "roast_style_rules": {
            "ferment_needles": FERMENT_PROCESS_NEEDLES,
            "text_rules": ROAST_STYLE_TEXT_RULES,
            "roaster_map": sorted(ROAST_STYLE_ROASTER_MAP.items()),
        },
        "entity_aggregation": "entity_id equal weight, pairwise Bradley-Terry within-tier adjustment [-0.25, +0.25]",
        "rounding": "IEEE-754 binary64 multiply by 10, then half away from zero, divide by 10",
        "ranking": "fit descending, novelty descending, canonical candidate id ascending",
        "eligibility": (
            "confirmed or provisional score-field provenance; unresolved score fields fail closed; "
            "name and roaster are optional identity fields; missing origin is allowed without provenance"
        ),
        "missing_origin": (
            "blank origin contributes zero to Novelty and keeps other weights unchanged; "
            "an explicitly labeled blend uses Empirical Bayes prior without a warning; "
            "other blank origins contribute zero to Fit and warn about incomplete information; "
            "a provided unfamiliar origin retains Empirical Bayes prior and novelty semantics"
        ),
        "missing_variety": "blank or non-variety values contribute zero to Novelty",
        "frontier": "distinct, min fit, novelty spread > 0.05, familiar bridge, blend descending, fit descending, id ascending",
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
    scoring = profile.get("scoring", {})
    eb_cfg = scoring.get("empirical_bayes", {})
    if float(eb_cfg.get("prior_strength", 0)) <= 0:
        raise ValueError("invalid empirical_bayes configuration")
    novelty_cfg = scoring.get("novelty", {})
    n_weights = novelty_cfg.get("weights", {})
    if abs(sum(float(n_weights.get(k, 0)) for k in ("category", "origin", "process", "variety")) - 1.0) > 1e-6:
        raise ValueError("invalid novelty weights")
    if float(novelty_cfg.get("variety_full_familiarity_observations", 0)) <= 0:
        raise ValueError("invalid variety novelty familiarity threshold")
    estate_config = scoring.get("estate_signature_bonus", {})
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
        "empirical_bayes": {"prior_strength": 5.0},
        "sensory_top_k": {"k": 2, "top_weight": 0.70},
        "quality_bonus": {
            # Candidate notes are seller claims. Marketing adjectives such as
            # "clean" or "bright" must not move personal Fit.
            "cap": 0.0,
            "signals": {},
        },
        "top_tier_bonus": {
            "firm_min_count": 3,
            "firm_per_family": 2.5,
            "thin_per_family": 1.0,
            "cap": 5.0,
        },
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
        "roast_style_bonus": {"scale": 0.08, "cap": 2.5},
        "novelty": {
            "weights": {"category": 0.40, "origin": 0.20, "process": 0.20, "variety": 0.20},
            "category_full_familiarity_observations": 6,
            "origin_full_familiarity_observations": 8,
            "process_full_familiarity_observations": 8,
            "variety_full_familiarity_observations": 5,
        },
        "rarity_rules": {
            "rare_cultivars": [
                {"canonical": "Eugenioides", "aliases": ["eugenioides"], "badge": "Rare species: Eugenioides"},
                {"canonical": "Sudan Rume", "aliases": ["sudan rume", "rume sudan", "苏丹汝梅", "苏丹鲁梅"], "badge": "Rare cultivar: Sudan Rume"},
                {"canonical": "Laurina", "aliases": ["laurina", "尖身波旁"], "badge": "Rare cultivar: Laurina"},
                {"canonical": "Batian", "aliases": ["batian", "巴蒂安"], "badge": "Rare cultivar: Batian"},
                {"canonical": "Wush Wush", "aliases": ["wush wush"], "badge": "Rare cultivar: Wush Wush"},
                {"canonical": "Sidra", "aliases": ["sidra"], "badge": "Rare cultivar: Sidra"},
                {"canonical": "Chiroso", "aliases": ["chiroso"], "badge": "Rare cultivar: Chiroso"},
                {"canonical": "Ombligon", "aliases": ["ombligon"], "badge": "Rare cultivar: Ombligon"},
                {"canonical": "Mokka", "aliases": ["mokka", "mocca"], "badge": "Rare cultivar: Mokka"},
                {"canonical": "Maragesha", "aliases": ["maragesha"], "badge": "Rare cultivar: Maragesha"},
                {"canonical": "Java", "aliases": ["java", "java peaberry"], "badge": "Rare cultivar: Java"},
                {"canonical": "Pink Bourbon", "aliases": ["pink bourbon", "粉红波旁"], "badge": "Notable cultivar: Pink Bourbon"},
                {"canonical": "Gesha", "aliases": ["gesha", "geisha", "瑰夏"], "badge": "Prestige cultivar: Gesha"},
            ],
            "notable_terroirs": [
                {"origins": ["Kenya"], "aliases": ["nakuru"], "badge": "Rare micro-region: Nakuru"},
                {"origins": ["Kenya"], "aliases": ["nyeri"], "badge": "Classic Kenya: Nyeri"},
                {"origins": ["Kenya"], "aliases": ["kirinyaga"], "badge": "Classic Kenya: Kirinyaga"},
                {"origins": ["Ethiopia"], "aliases": ["gedeb"], "badge": "High-altitude Gedeb"},
                {"origins": ["Ethiopia"], "aliases": ["guji"], "badge": "Classic Guji"},
                {"origins": ["Ethiopia"], "aliases": ["gesha village", "瑰夏村"], "badge": "Notable estate: Gesha Village"},
                {"origins": ["Panama"], "aliases": ["boquete"], "badge": "Notable terroir: Boquete"},
                {"origins": ["Panama"], "aliases": ["volcan", "barú", "baru"], "badge": "Notable terroir: Volcan"},
                {"origins": ["Panama"], "aliases": ["hacienda la esmeralda", "finca esmeralda", "翡翠庄园"], "badge": "Prestige estate: Esmeralda"},
                {"origins": ["Panama"], "aliases": ["finca deborah", "deborah estate", "黛博拉"], "badge": "Prestige estate: Finca Deborah"},
                {"origins": ["Colombia"], "aliases": ["las flores"], "badge": "Notable estate: Las Flores"},
                {"origins": ["Colombia"], "aliases": ["el paraiso", "el paraíso"], "badge": "Notable estate: El Paraiso"},
                {"origins": ["Colombia"], "aliases": ["el diviso"], "badge": "Notable estate: El Diviso"},
                {"origins": ["Colombia"], "aliases": ["la palma", "la palma y el tucan"], "badge": "Notable estate: La Palma"},
                {"origins": ["Colombia"], "aliases": ["cerro azul", "las margaritas"], "badge": "Prestige estate: CGLE"},
                {"origins": ["Guatemala"], "aliases": ["el injerto", "finca el injerto"], "badge": "Prestige estate: El Injerto"},
            ],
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
            "substantive_first_person_notes": packet["data_quality"]["substantive_first_person_notes"],
            "rated_entities": packet["data_quality"]["rated_entities"],
        },
        "statistics": {
            "global_prior_rating": packet["global_prior_rating"],
            "category_stats": compact_stats(packet["category_stats"]),
            "origin_stats": compact_stats(packet["origin_stats"]),
            "process_stats": compact_stats(packet["process_stats"]),
            "variety_stats": compact_stats(packet.get("variety_stats", [])),
            "roast_style_stats": compact_stats(packet.get("roast_style_stats", [])),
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
            "matching": "NFKC lowercase; ASCII word boundaries; one-character CJK whole-descriptor only; longer CJK substring",
        },
        "scoring": scoring_config(),
    }
    profile["profile_id"] = profile_digest(profile)
    return profile


def eb_rating(row: dict[str, Any] | None, *, mu0: float, prior_strength: float, config: dict[str, Any]) -> float:
    if row and row.get("weighted_rating") is not None:
        n = float(row.get("n") or 0)
        wr = float(row["weighted_rating"])
        smoothed = (n * wr + prior_strength * mu0) / (n + prior_strength)
        return normalized_rating(smoothed, config)
    return normalized_rating(mu0, config)


def score_candidate(
    candidate: dict[str, Any],
    profile: dict[str, Any],
) -> dict[str, Any]:
    candidate = normalized_candidate(candidate, profile)
    config = profile["scoring"]
    stats = profile["statistics"]
    categories = candidate.get("pre_matched_families") or []
    suppressed_set = {
        normalized_text(item)
        for item in (candidate.get("suppressed_intensity_notes") or [])
        if normalized_text(item)
    }
    classified_resolved = set(candidate.get("_classified_resolved_notes") or [])
    quality_signals = matched_terms(
        candidate.get("descriptors", []),
        profile["lexicon"]["quality_terms"],
    )
    unmatched_descriptors = [
        descriptor
        for descriptor in candidate.get("descriptors", [])
        if not matched_terms([descriptor], profile["lexicon"]["category_terms"])
        and not matched_terms([descriptor], profile["lexicon"]["quality_terms"])
        and not is_seller_intensity_wording(descriptor)
        and normalized_text(descriptor) not in suppressed_set
        and normalized_text(descriptor) not in classified_resolved
    ]
    category_stats = stat_map(stats["category_stats"])
    origin_stats = stat_map(stats["origin_stats"])
    process_stats = stat_map(stats["process_stats"])
    variety_stats = stat_map(stats.get("variety_stats", []))
    roast_style_stats = stat_map(stats.get("roast_style_stats", []))
    roaster_stats = {
        roaster_identity(row["feature"]): row
        for row in stats.get("roaster_stats", [])
    }

    mu0 = float(stats.get("global_prior_rating") if stats.get("global_prior_rating") is not None else 2.0)
    prior_strength = float((config.get("empirical_bayes") or {}).get("prior_strength", 5.0))
    prior_fit = normalized_rating(mu0, config)

    family_breakdown = []
    family_scores = []
    for category in categories:
        row = category_stats.get(normalized_key(category))
        score = eb_rating(row, mu0=mu0, prior_strength=prior_strength, config=config) if row and row.get("weighted_rating") is not None else None
        if score is not None:
            family_scores.append(score)
        family_breakdown.append({
            "category": category,
            "n": row["n"] if row else 0,
            "weighted_rating": row.get("weighted_rating") if row else None,
            "score": round_tenth(score) if score is not None else None,
        })
    if family_scores:
        sorted_scores = sorted(family_scores, reverse=True)
        top_k_cfg = config.get("sensory_top_k") or {}
        k = int(top_k_cfg.get("k", 2))
        top_weight = float(top_k_cfg.get("top_weight", 0.70))
        if len(sorted_scores) <= k:
            sensory_fit = statistics.mean(sorted_scores)
        else:
            sensory_fit = top_weight * statistics.mean(sorted_scores[:k]) + (1.0 - top_weight) * statistics.mean(sorted_scores[k:])
    else:
        sensory_fit = prior_fit

    has_origin = bool(normalized_text(candidate.get("origin")))
    name = normalized_text(candidate.get("name"))
    labeled_blend = "拼配" in name or "配方豆" in name or "blend" in re.findall(r"[^\W_]+", name)
    missing_single_origin = not has_origin and not (candidate.get("is_multi_origin_blend") or labeled_blend)
    origin_row = origin_stats.get(normalized_key(canonical_origin(candidate.get("origin"))))
    process_row = process_stats.get(normalized_key(canonical_process(candidate.get("process"))))
    origin_fit = (
        eb_rating(origin_row, mu0=mu0, prior_strength=prior_strength, config=config)
        if origin_row and origin_row.get("weighted_rating") is not None
        else 0.0 if missing_single_origin else prior_fit
    )
    process_fit = (
        eb_rating(process_row, mu0=mu0, prior_strength=prior_strength, config=config)
        if process_row and process_row.get("weighted_rating") is not None
        else prior_fit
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
    top_tier_counts = {
        row["category"]: int(row["top_tier_count"])
        for row in stats["top_tier_families"]
    }
    top_cfg = config["top_tier_bonus"]
    top_tier_hits = sorted(set(top_tier_counts).intersection(categories))
    firm_min_count = int(top_cfg.get("firm_min_count", 3))
    firm_per_family = float(top_cfg.get("firm_per_family", top_cfg.get("per_family", 2.5)))
    thin_per_family = float(top_cfg.get("thin_per_family", 1.0))
    raw_top_tier = sum(
        firm_per_family if top_tier_counts[cat] >= firm_min_count else thin_per_family
        for cat in top_tier_hits
    )
    top_tier_bonus = min(float(top_cfg["cap"]), raw_top_tier)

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

    roaster_row = roaster_stats.get(roaster_identity(candidate.get("roaster")))
    roaster_bonus = 0.0
    if roaster_row and roaster_row.get("weighted_rating") is not None:
        scaled = eb_rating(roaster_row, mu0=mu0, prior_strength=prior_strength, config=config)
        roaster_cfg = config["roaster_bonus"]
        roaster_bonus = max(
            -roaster_cfg["cap"],
            min(roaster_cfg["cap"], (scaled - prior_fit) * roaster_cfg["scale"]),
        )

    roast_style = candidate.get("roast_style")
    style_row = roast_style_stats.get(normalized_key(roast_style)) if roast_style else None
    roast_style_bonus = 0.0
    if style_row and style_row.get("weighted_rating") is not None:
        style_scaled = eb_rating(style_row, mu0=mu0, prior_strength=prior_strength, config=config)
        style_cfg = config.get("roast_style_bonus") or {"scale": 0.08, "cap": 2.5}
        roast_style_bonus = max(
            -float(style_cfg["cap"]),
            min(float(style_cfg["cap"]), (style_scaled - prior_fit) * float(style_cfg["scale"])),
        )

    profile_fit = max(
        0.0,
        min(
            100.0,
            base_fit
            + quality_bonus
            + top_tier_bonus
            + estate_signature_bonus
            + roaster_bonus
            + roast_style_bonus,
        ),
    )

    novelty_cfg = config["novelty"]
    category_familiarity_scores = [
        min(
            1.0,
            category_stats.get(normalized_key(category), {}).get("n", 0)
            / float(novelty_cfg["category_full_familiarity_observations"]),
        ) * 100.0
        for category in categories
    ]
    category_familiarity = (
        statistics.mean(category_familiarity_scores)
        if category_familiarity_scores else 0.0
    )
    origin_n = origin_row.get("n", 0) if origin_row else 0
    origin_familiarity = (
        100.0
        if candidate.get("is_multi_origin_blend")
        else min(1.0, origin_n / float(novelty_cfg["origin_full_familiarity_observations"])) * 100.0
    )
    process_n = process_row.get("n", 0) if process_row else 0
    process_familiarity = min(
        1.0,
        process_n / float(novelty_cfg["process_full_familiarity_observations"]),
    ) * 100.0
    varieties = candidate.get("varieties") or canonical_varieties(candidate.get("variety"))
    if varieties:
        variety_familiarity = statistics.mean(
            min(
                1.0,
                variety_stats.get(normalized_key(var), {}).get("n", 0)
                / float(novelty_cfg["variety_full_familiarity_observations"]),
            ) * 100.0
            for var in varieties
        )
    else:
        variety_familiarity = 100.0
    novelty_weights = novelty_cfg["weights"]
    profile_novelty = 100.0 - (
        category_familiarity * novelty_weights["category"]
        + origin_familiarity * novelty_weights["origin"]
        + process_familiarity * novelty_weights["process"]
        + variety_familiarity * novelty_weights["variety"]
    )
    if not has_origin:
        # Remove the entire origin novelty contribution, without rescaling the
        # flavor/process/variety dimensions or treating absent data as a novel origin.
        profile_novelty -= (100.0 - origin_familiarity) * novelty_weights["origin"]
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
            if has_origin and origin_row is None and not candidate.get("is_multi_origin_blend") else None,
            "a process absent from this profile snapshot" if process_row is None else None,
            "a variety absent from this profile snapshot"
            if varieties and any(normalized_key(v) not in variety_stats for v in varieties) else None,
            "flavor families with sparse snapshot coverage" if category_familiarity < 100.0 else None,
        ) if value is not None
    ]
    rarity_highlights = compute_rarity_highlights(candidate, config)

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
            "roast_style_bonus": round_tenth(roast_style_bonus),
        },
        "roast_style": roast_style,
        "rarity_highlights": rarity_highlights,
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
        "missing_inputs": ["origin"] if missing_single_origin else [],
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
    if "origin" in row.get("missing_inputs", []):
        gap += " Information incomplete: Origin is missing; its contribution to Fit and Novelty is 0."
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

    Strict precedence per descriptor:
    1) Bundled category/quality/intensity rules always win.
    2) Confirmed user-reviewed flavor aliases (one bundled term in one family).
    3) Learned suppressed intensity notes.
    4) Validated LLM-classified 1..2 bundled families.
    Caller-supplied `pre_matched_families` is always ignored.
    """
    normalized = dict(candidate)
    terms = profile["lexicon"]["category_terms"]
    quality = profile["lexicon"]["quality_terms"]
    aliases = candidate.get("confirmed_flavor_aliases")
    classified = candidate.get("classified_flavor_families") or {}
    suppressed = {
        normalized_text(item)
        for item in (candidate.get("suppressed_intensity_notes") or [])
        if normalized_text(item)
    }
    descriptors = list(candidate.get("descriptors") or [])
    classified_families: set[str] = set()
    classified_resolved: set[str] = set()
    for index, note in enumerate(descriptors):
        if (
            matched_terms([note], terms)
            or matched_terms([note], quality)
            or is_seller_intensity_wording(note)
        ):
            continue
        canonical = aliases.get(note) if isinstance(aliases, dict) else None
        if isinstance(canonical, str) and normalized_text(canonical):
            families = matched_terms([canonical], terms)
            if (
                len(families) == 1
                and normalized_text(canonical) in {normalized_text(term) for term in terms[families[0]]}
                and not matched_terms([canonical], quality)
                and not is_seller_intensity_wording(canonical)
            ):
                descriptors[index] = canonical
                continue
        if normalized_text(note) in suppressed:
            continue
        if isinstance(classified, dict):
            raw_classified = classified.get(note)
            if raw_classified is None:
                raw_classified = classified.get(normalized_key(note))
            if isinstance(raw_classified, list) and 1 <= len(raw_classified) <= 2:
                valid_classified = [fam for fam in raw_classified if fam in terms]
                if len(valid_classified) == len(raw_classified):
                    classified_families.update(valid_classified)
                    classified_resolved.add(normalized_text(note))
    deterministic = sorted(set(matched_terms(descriptors, terms)) | classified_families)
    normalized["descriptors"] = descriptors
    if candidate.get("roaster") is not None:
        normalized["roaster"] = canonical_roaster_name(candidate["roaster"])
    normalized["pre_matched_families"] = deterministic
    normalized["_classified_resolved_notes"] = sorted(classified_resolved)
    normalized["origin"] = canonical_origin(candidate.get("origin"))
    normalized["process"] = canonical_process(candidate.get("process"))
    normalized["varieties"] = canonical_varieties(candidate.get("variety"))
    normalized["variety"] = " / ".join(normalized["varieties"])
    roast_texts = [
        str(candidate.get("roast_level") or ""),
        str((candidate.get("seller_sensory") or {}).get("roast_level") or ""),
    ]
    normalized["roast_style"] = canonical_roast_style(
        normalized.get("roaster"),
        normalized.get("process"),
        roast_texts,
    )
    return normalized


def explorer_exclusion_reason(candidate: dict[str, Any], profile: dict[str, Any]) -> str | None:
    candidate = normalized_candidate(candidate, profile)
    # Name and roaster identify the listing but are not base Fit/Novelty inputs.
    # Optional estate and roaster bonuses fail closed when identifiers are absent.
    score_fields = {"origin", "process", "flavor_notes"}
    has_origin = bool(normalized_text(candidate.get("origin")))
    required_score_fields = score_fields - {"origin"} if candidate.get("is_multi_origin_blend") or not has_origin else score_fields
    if not (candidate.get("is_confirmed") or candidate.get("is_provisional")):
        return "Confirm this candidate after reviewing the extracted fields."
    if set(candidate.get("unresolved_fields") or []).intersection(required_score_fields):
        return "Resolve uncertain score inputs before comparison."
    for field, label in (
        ("origin", "Origin"),
        ("process", "Process"),
    ):
        if field == "origin" and (candidate.get("is_multi_origin_blend") or not has_origin):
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
    novelties = [float(row["profile_novelty_score"]) for row in ranked]
    frontier = None
    if len(ranked) >= 2 and (max(novelties) - min(novelties)) > 0.05:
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


def apply_portable_defaults(candidate: dict[str, Any]) -> dict[str, Any]:
    updated = dict(candidate)
    if "is_confirmed" not in updated:
        updated["is_confirmed"] = True
    confirmed = set(updated.get("confirmed_fields") or [])
    confirmed.update({"roaster", "name", "origin", "process", "flavor_notes"})
    if str(updated.get("farm") or "").strip():
        confirmed.add("farm")
    if str(updated.get("variety") or "").strip():
        confirmed.add("variety")
    updated["confirmed_fields"] = sorted(confirmed)
    provenance = dict(updated.get("field_provenance") or {})
    for field in ("roaster", "name", "origin", "farm", "variety", "process", "flavor_notes"):
        value = (
            updated.get("flavor_notes") or updated.get("descriptors")
            if field == "flavor_notes"
            else updated.get(field)
        )
        has_value = bool(value) if isinstance(value, list) else bool(str(value or "").strip())
        if has_value and field not in provenance:
            provenance[field] = "extracted"
    updated["field_provenance"] = provenance
    return updated


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", type=Path, required=True)
    parser.add_argument("--candidates", type=Path, required=True)
    parser.add_argument(
        "--portable-defaults",
        action="store_true",
        help="Fill missing confirmation/provenance metadata for portable candidate JSON files.",
    )
    args = parser.parse_args()
    profile = json.loads(args.profile.read_text())
    scorer_version = scorer_contract_version()
    validate_profile(profile, scorer_version=scorer_version)
    candidate_document = json.loads(args.candidates.read_text())
    candidates = candidate_document["candidates"]
    if args.portable_defaults:
        candidates = [apply_portable_defaults(item) for item in candidates]
    print(json.dumps(
        compare_explorer_candidates(candidates, profile),
        ensure_ascii=False,
        indent=2,
    ))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
