#!/usr/bin/env python3
"""Export the portable, self-contained `gos-coffee-taste` skill.

The project skill (this repo) owns the pipeline, private data, and iteration.
This exporter freezes a SNAPSHOT of the taste profile plus a portable evaluation
method into a skill directory with a standalone Python scorer. The exported
bundle needs Python, but no journal repository or raw personal data.

Loop: taste a bean -> refresh_profile.py -> export_portable_skill.py -> sync.

Outputs (into the explicitly supplied --out directory):
  SKILL.md
  export-manifest.json        (workflow/profile/scorer identities and file hashes)
  profile-snapshot.md          (data-driven; regenerated each run)
  profile-prior.json           (aggregate sufficient statistics; no raw rows)
  scripts/rank_candidates.py   (standalone deterministic portable scorer)
  scripts/coffee_flavor_lexicon.py (reviewed vocabulary used by the scorer)
  scripts/refresh_from_iphone.py (data-preserving incremental refresh workflow)
  references/scoring-method.md
  references/prestige-regions-estates.md   (copied from this skill)

Only aggregate signals are exported. Observation rows, coffee identities,
first-person notes, dates, and brew details stay private in the journal repo.
"""
import argparse
import hashlib
import json
import shutil
import sys
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

SKILL_DIR = Path(__file__).resolve().parents[1]          # .../skills/coffee-taste
REPO = Path(__file__).resolve().parents[4]               # journal repo root
sys.path.insert(0, str(REPO / "scripts"))
PRIVATE = REPO / "private" / "coffee_taste"
PORTABLE_SCORER = REPO / "scripts" / "portable_coffee_rank.py"

from build_coffee_taste_dataset import RATING_SCORE_MAX  # noqa: E402
from evaluate_coffee_taste_prompts import (  # noqa: E402
    TOP_TIER_MIN_OBSERVATIONS,
    build_evidence_packet,
    build_profile_contract,
)
from portable_coffee_rank import (  # noqa: E402
    build_portable_profile,
    profile_digest,
    scorer_contract_version,
)

TIER_BY_SCORE = {3: "Loved", 2: "Liked", 1: "Ok", 0: "Disliked"}


def build_snapshot(observations: list[dict], *, dataset_generated_at: str) -> str:
    packet = build_evidence_packet(observations)
    contract = build_profile_contract(observations)

    tiers = Counter()
    notes = 0
    for obs in observations:
        score = obs["rating"].get("score")
        if score is not None:
            tiers[TIER_BY_SCORE.get(score, "?")] += 1
        note = (obs.get("user_note") or "").strip()
        if note and obs.get("source_ref", "").startswith(("chat", "flomo")):
            notes += 1
    rated = sum(tiers.values())

    top_tier = [
        row for row in packet["top_tier_family_stats"]
        if row["top_tier_count"] >= TOP_TIER_MIN_OBSERVATIONS
    ]
    likely = contract["likely_sensory_families"]
    likely_by_cat = {f["category"]: f for f in likely}

    # Firmness comes from the Loved-tier COUNT, not the average. In a
    # self-selected sample almost every family averages near 2.0, so the average
    # barely discriminates — the number of Loved-tier appearances is the real
    # signal. "Thin" = only just cleared the bar (count == the minimum): one data
    # point in or out flips it (this is how floral just entered, via Santamaria).
    firm = [row for row in top_tier
            if row["top_tier_count"] > TOP_TIER_MIN_OBSERVATIONS]
    thin = [row for row in top_tier
            if row["top_tier_count"] == TOP_TIER_MIN_OBSERVATIONS]
    # For the one explicit "count says top, average says lowest" example, pick the
    # thin family with the lowest average.
    lowest_thin = min(
        (r for r in thin if likely_by_cat.get(r["category"], {}).get("weighted_rating") is not None),
        key=lambda r: likely_by_cat[r["category"]]["weighted_rating"],
        default=None,
    )

    rated_entities = packet["data_quality"].get("rated_entities", rated)
    variety_lines = [
        f"- {row['feature']}: {row['weighted_rating']}（n={row['observations']}）"
        for row in packet.get("variety_stats", [])[:6]
        if row.get("weighted_rating") is not None
    ]
    style_labels = {
        "ultra_light": "极浅 Nordic / Ultra-Light",
        "light_filter": "浅烘手冲 Light Filter",
        "omni_light_medium": "中浅 / 通用烘焙 Omni / Light-Medium",
        "expressive_ferment": "高发酵 / 特殊处理 Expressive Ferment",
    }
    roast_style_lines = [
        f"- {style_labels.get(row['feature'], row['feature'])} (`{row['feature']}`): "
        f"{row['weighted_rating']}（n={row['observations']}）"
        for row in packet.get("roast_style_stats", [])
        if row.get("weighted_rating") is not None
    ]

    def pct(n):
        return f"{round(100 * n / rated)}%" if rated else "—"

    today = datetime.now(timezone.utc).date().isoformat()
    lines = [
        "# 口味画像快照 (frozen snapshot — NOT live)",
        "",
        f"导出时间：{today}；源数据生成时间：{dataset_generated_at}。",
        "**这是快照**：反映导出当刻的口味，不随后续品鉴自动更新。",
        "真源与迭代在 `coffee-taste-journal` 仓库;喝了新豆需重跑 export 才会更新此处。",
        "",
        "## 证据基础",
        "",
        f"- {rated_entities} 支独立咖啡实体（共 {rated} 条明确评分） / {notes} 条第一人称笔记(笔记**不**参与偏好判定)。",
        f"- 实体级全球先验均值 `global_prior_rating = {packet.get('global_prior_rating', 2.0)}`（Empirical Bayes 先验强度 m=5）。",
        f"- 档位分布:**Loved {tiers['Loved']}（{pct(tiers['Loved'])}）· "
        f"Liked {tiers['Liked']}（{pct(tiers['Liked'])}）· "
        f"Ok {tiers['Ok']}（{pct(tiers['Ok'])}）· Disliked {tiers['Disliked']}**。",
        f"- ⚠ **自选样本**:用户只买预期会喜欢的,当前 Disliked={tiers['Disliked']}。能答"
        "「哪支更合我」,答不了「我的下限在哪」。",
        "",
        "## 主证据:高分层(Loved)家族集中度",
        "",
        "命中这些家族 = 强信号(它们在你最爱的杯子里反复出现)。"
        "**信号强弱看 Loved 计数**,不看均分(见下方警告):",
        "",
        *[
            f"- **{row['label']}**（`{row['category']}`）：Loved 层出现 "
            f"{row['top_tier_count']} 次 "
            + ("— 稳" if row['top_tier_count'] > TOP_TIER_MIN_OBSERVATIONS
               else "— ⚠ 薄(压线,一个数据点就可能进出)")
            for row in top_tier
        ],
        "",
        "## 评分 × 家族相关性(全样本加权分，满分 "
        f"{RATING_SCORE_MAX}）",
        "",
        *[
            f"- {f['label']}（`{f['category']}`）：{f['weighted_rating']} "
            f"（n={f['observations']}）"
            for f in likely
        ],
        "",
        "## ⚠ 已知不稳定 / 必须带的警告",
        "",
        f"- **稳的高分家族(Loved 计数 >{TOP_TIER_MIN_OBSERVATIONS})**："
        + ("、".join(r["label"] for r in firm) or "暂无")
        + "。这些才是可靠的强项。",
        f"- **薄的高分家族(压线,计数={TOP_TIER_MIN_OBSERVATIONS})**："
        + ("、".join(r["label"] for r in thin) or "暂无")
        + "。一条 Loved 就能让它进出高分层,别当稳。"
        + (
            f"例:**{lowest_thin['label']}** "
            f"是最近一条 Loved 才压进来的(均分仅 "
            f"{likely_by_cat[lowest_thin['category']]['weighted_rating']},全场最低档)。"
            if lowest_thin else ""
        ),
        "- **均分别过度解读**:自选样本把多数家族均分拉在 2.0 附近, Scorer v15 已引入 Empirical Bayes（m=5）收缩小样本均分,"
        "但家族覆盖深度仍**以 Loved 计数为主信号**。",
        f"- **Disliked = {tiers['Disliked']}**:负评证据不足时,画像无法可靠锚定口味下限。",
        "- **价格未建模**:贵豆和便宜豆同等对待,性价比自行判断。",
        f"- ~{rated_entities} 支独立咖啡下,**中段排序不稳**:一条 Loved 就能重排中间。"
        "可信的是两端,别把中段精确名次当真。",
        "",
        *(["## 品种统计（实体去重）", "", *variety_lines, ""] if variety_lines else []),
        *(["## 烘焙风格统计（实体去重）", "", *roast_style_lines, ""] if roast_style_lines else []),
    ]
    return "\n".join(lines)


SKILL_MD = """\
---
name: gos-coffee-taste
description: Evaluate which coffee beans suit THIS user and recommend from a candidate list, with reasons split into emotive (感性) and rational (理性). Use whenever the user mentions drinking, rating, or buying coffee — a candidate/shortlist table (候选/清单/豆子/推荐), asking what to buy next, or asking about their 风味画像/taste profile — even without saying "profile" or "recommend". This is the portable, snapshot-based skill; the full pipeline lives in the coffee-taste-journal repo.
---

# gos-coffee-taste — portable bean evaluator

Self-contained. It carries a frozen human-readable snapshot plus aggregate
sufficient statistics and a deterministic scorer. It never contains raw tasting
rows, coffee identities, notes, dates, or brew details.

**Always open `profile-snapshot.md` first** and read
`references/scoring-method.md`. Consult `references/prestige-regions-estates.md`
for estate/region provenance.

## Choose the scoring mode

1. Always produce the shared `portable_profile` ranking first. Normalize the
   candidates into `{"candidates": [...]}` — either with explicit confirmation
   and provenance fields, or pass `--portable-defaults` on clean candidate lists.
   Resolve paths relative to this `SKILL.md`, then run:

   `python3 <skill-dir>/scripts/rank_candidates.py --profile <skill-dir>/profile-prior.json --candidates <file> --portable-defaults`

   Its `profile_fit_score` is the App-aligned Scorer v15 baseline;
   `history_adjustment` is unavailable, not zero.
2. If the journal repo and private dataset are available, a `private_full`
   result may be shown only as a separately labeled sensitivity view after the
   portable ranking. Never let it silently replace the baseline.
3. Never compare `private_full.fit_score` directly with portable Fit without
   separating direct-history and private roaster adjustments.

## Refresh from Coffee Journal on iPhone

When the user asks to sync new Loved/Liked/Ok/Disliked records, run this from
the journal repository (source the user's shell environment first):

`python3 <skill-dir>/scripts/refresh_from_iphone.py --repo <journal-repo>`

The workflow copies the app store read-only, reports the increment, keeps a
private backup, rebuilds the private dataset/profile, exports the aggregate-only
App profile, and refreshes this installed skill. It never uninstalls the App or
resets its container. Use `--dry-run` for inspection only and `--device <id>`
when more than one phone is connected.

## The one thing to say every time

This is a **snapshot** (its date and current tier counts are in
`profile-snapshot.md`). It can lag the user's latest tastings until they
re-export from the journal repo. The ratings behind it are a **self-selected
sample** because they buy what they expect to like. Read the actual negative
count from the snapshot; do not hard-code it. Say so and never oversell.

## Workflow — user gives candidate beans

1. For each candidate, map its declared flavor descriptors to flavor **families**
   (see `references/scoring-method.md` for the family list). Seller words are
   claims, not facts — treat them as such. Preserve source-language terms; do
   not add a translation to make scoring pass. Chinese-only, English-only, and
   bilingual equivalents must resolve to the same canonical family IDs.
2. Use the scorer output. Do not hand-invent numeric Fit or novelty values.
   Fit is an **ordering signal, not a probability**.
3. Pick the **稳妥之选** option(s): every candidate with exactly tied highest
   Fit and Novelty. Also pick a **拓展之选**(higher novelty that still bridges
   to a strong family). The portable snapshot has no coffee identities, so it
   must never claim that a candidate is a repeat purchase or previously rated.
4. General provenance and accolades remain context only. The only exception is
   the scorer's audited `estate_signature_bonus`: it requires an exact country +
   estate alias + signature variety combination and is displayed separately.

### Output format

For **稳妥之选** and **拓展之选**, each:

```
### [Roaster - full bean name]

**推荐理由** — Use only the scorer's matched families, familiar bridges, and
`novelty_dimensions`. Include the exact disclaimer: "Seller notes are claims,
not guaranteed cup results." If the top item shares a similar-fit band, call it
one of the top-fit options rather than a unique winner.

**非评分背景（可选）** — Estate/region/accolade only when explicitly sourced;
label it "不进分，仅参考". Do not turn it into a recommendation reason.
```

Always show one complete table covering every candidate: full roaster and bean
name, eligibility, Fit /100, Novelty /100, and any exclusion reason. Copy native
precision and preserve exact ties. Do not omit the recommended rows merely
because they are explained above the table.

## Ground rules

- **Ratings are the evidence, notes are not.** Never derive a stated preference
  from the user's written words; the rating distribution is the signal.
- **Same farm != same coffee.** Exact rebuy credit requires the same complete
  normalized seller coffee name and roaster. Farm-only overlap is a weak hint,
  not a rating of this bean. **Same variety name ≠ same coffee** either.
- **General provenance/accolades/price do not move fit.** Only a bundled,
  signature-specific country + estate + variety rule may add the separately
  displayed capped estate bonus. A roaster, broad producer group, or famous
  estate without its recognized strength receives zero. Price is not modeled.
- **Do not claim ranking stability without measuring it.** With a finite,
  self-selected sample, close scores deserve close language. Use versioned
  old-versus-new frozen-set results to describe observed movement; do not call
  either end or the middle stable without a sensitivity analysis.
- Deterministic local descriptor matches win. A remote-only mapping is usable
  only when every supplied family ID exists in the bundled profile; unknown
  IDs, unresolved fields, or missing provenance fail closed.
- Surface `unmatched_descriptors` in the recommendation analysis and local
  diagnostics. They are preserved seller terms that did not affect Fit and are
  candidates for a reviewed bilingual alias update.
- Full identifiers always (full bean names, roasters). If the pipeline/snapshot
  and the user disagree, the user is right — tell them to log it in the journal.
"""

SCORING_MD = """\
# Scoring method (portable profile component)

Do not reproduce numeric scores by free-form reasoning. Run the bundled
`scripts/rank_candidates.py` against `profile-prior.json`. The scorer carries the
same profile-fit formula and vocabulary version as the journal export.

## Modes

- `private_full`: journal data is available. Output contains `profile_fit_score`
  plus a direct-history adjustment and a personalized final score.
- `portable_profile`: raw data is absent. Output reproduces
  `profile_fit_score`; history is `unavailable`, never silently treated as zero.

## Flavor families (map descriptors to these)

`fruit.citrus` (lime, orange, lemon, bergamot) · `fruit.stone` (peach, apricot,
nectarine, plum) · `fruit.berry` (strawberry, raspberry, blueberry, mulberry, cloudberry) ·
`fruit.tropical` (mango, pineapple, passionfruit, lychee, soursop) ·
`fruit.dried` (raisin, dried fig, dates) · `fruit.melon` (melon, watermelon, cantaloupe) ·
`fruit.pome` (apple, pear) · `fruit.grape` (grape, riesling, wine, champagne when no boozy/fermented cue is present) · `floral`
(jasmine, rose, orange blossom, honeysuckle) ·
`spice_herbal` (cardamom, mint, lavender, eucalyptus, clove) · `tea` (black tea,
rooibos, oolong) · `sweet.browning` (honey, caramel, toffee, sugarcane) · `cocoa_nut`
(cocoa, dark chocolate, almond, hazelnut) ·
`fermented_alcoholic` (rum, boozy, fermented, winey). Map both Chinese and
English terms. Plain `champagne` / `香槟` is a grape/wine aroma association;
only explicit alcoholic or fermentation cues add this family.

The original descriptor text remains unchanged for display and audit. Scoring
uses canonical family IDs rather than English display strings. A release must
verify equivalent Chinese-only, English-only, and bilingual candidate sets;
unmatched raw terms are reported instead of silently ignored.

## Fit ordering (Scorer v15 — higher = better predicted match)

All profile statistics are deduplicated at the **coffee entity** level (with within-tier Bradley-Terry pairwise adjustments when recorded) and smoothed with **Empirical Bayes** (`m = 5.0` toward `global_prior_rating`).

Exact base blend:
- **Sensory (0.75)** — Empirical Bayes smoothed standing of matched families, sorted descending and combined with anti-dilution weighting (`top 2` carry `0.70`, remaining carry `0.30`). If none match stats, falls back to the user's Empirical Bayes global prior.
- **Origin (0.15)** and **Process (0.10)** — Empirical Bayes smoothed nudges from historical origin/process ratings; unfamiliar provided values fall back to global prior; missing single-origin receives `0.0` Origin Fit.

Bonuses & style modifiers:
- **Graduated top-tier affinity bonus** — `2.5` per firm Loved-tier family (`n >= 3`), `1.0` per thin Loved-tier family (`n == 2`), capped at `5.0`.
- **Roast style bonus** — maps roaster/process/roast wording into `ultra_light`, `light_filter`, `omni_light_medium`, or `expressive_ferment`, nudging Fit gently (`scale = 0.08`, capped `±2.5`) around the user's Empirical Bayes baseline.
- Seller quality adjectives (`quality_bonus.cap = 0.0`) and raw roaster stats (`roaster_stats = []`) do not move portable Fit.
- Direct history is deliberately not exported. When private data is available, `private_full` may show it separately as a sensitivity view; same-farm-only evidence receives one-third credit.

## Novelty (0–100, continuous with variety)

Portable novelty is weighted continuously across four dimensions:
- **40%** flavor-family familiarity (`6` entities = full familiarity)
- **20%** origin familiarity (`8` entities = full familiarity; blank origin = `0` novelty contribution)
- **20%** process familiarity (`8` entities = full familiarity)
- **20%** cultivar/variety familiarity (`5` entities = full familiarity; missing/unknown variety = `0` novelty contribution)

Frontier pick (`frontier_pick`) requires Fit >= 60.0, a qualified familiar bridge, and meaningful novelty separation (`max - min > 0.05`).

## Rarity highlights (non-scoring badges)

Notable/rare cultivars (e.g., `Batian`, `Sudan Rume`, `Eugenioides`, `Laurina`) and curated micro-regions/estates surface in `rarity_highlights` as informational badges without inflating Fit or Novelty scores.

## Estate signature bonus

The bundled allowlist gives a capped, non-stacking bonus only when country,
estate alias, and recognized signature variety all match. Tier 1 signatures add
4.0; Finca Deborah × Panama Gesha adds 3.0. A roaster name alone, a broad group
name, or a different variety receives zero. The matched signature and bonus must
be shown in the recommendation reason.

## What does NOT enter fit

Generic `provenance_reputation`, `accolades`, `rarity_highlights`, and **price**
are context only. They do not move ordering unless the candidate independently
satisfies one of the exact estate signature rules above.
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out", type=Path,
        required=True,
        help="Explicit output skill directory; no assistant-specific default.",
    )
    parser.add_argument(
        "--dataset", type=Path, default=PRIVATE / "dataset.json",
        help="Dataset JSON to aggregate into the portable skill.",
    )
    args = parser.parse_args()
    dataset = json.loads(args.dataset.read_text())
    result = export_skill(dataset, args.out)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


def export_skill(dataset: dict, out: Path) -> dict:
    (out / "references").mkdir(parents=True, exist_ok=True)
    (out / "scripts").mkdir(parents=True, exist_ok=True)

    observations = dataset["observations"]
    scorer_version = scorer_contract_version()
    portable_profile = build_portable_profile(
        observations,
        dataset_generated_at=dataset["generated_at"],
        scorer_version=scorer_version,
    )
    # Keep the portable skill byte-for-byte equivalent to the App profile.
    # Private roaster cells and direct identity history remain in private_full
    # only; otherwise two callers labeled "portable_profile" can legitimately
    # produce different numbers from the same candidates.
    portable_profile["statistics"]["roaster_stats"] = []
    portable_profile["privacy"]["roaster_affinity_available"] = False
    portable_profile["scoring"]["near_tie_fit_delta"] = 1.5
    portable_profile["lexicon_version"] = hashlib.sha256(
        json.dumps(
            portable_profile["lexicon"], ensure_ascii=False,
            sort_keys=True, separators=(",", ":"),
        ).encode()
    ).hexdigest()
    portable_profile["profile_id"] = profile_digest(portable_profile)

    (out / "profile-snapshot.md").write_text(
        build_snapshot(
            observations,
            dataset_generated_at=dataset["generated_at"],
        ) + "\n"
    )
    (out / "profile-prior.json").write_text(
        json.dumps(portable_profile, ensure_ascii=False, indent=2) + "\n"
    )
    (out / "SKILL.md").write_text(SKILL_MD)
    (out / "references" / "scoring-method.md").write_text(SCORING_MD)
    shutil.copy2(PORTABLE_SCORER, out / "scripts" / "rank_candidates.py")
    shutil.copy2(PORTABLE_SCORER.with_name("coffee_flavor_lexicon.py"), out / "scripts")
    shutil.copy2(
        SKILL_DIR / "scripts" / "refresh_from_iphone.py",
        out / "scripts" / "refresh_from_iphone.py",
    )
    shutil.copyfile(
        SKILL_DIR / "references" / "prestige-regions-estates.md",
        out / "references" / "prestige-regions-estates.md",
    )
    managed_files = [
        "SKILL.md",
        "profile-snapshot.md",
        "profile-prior.json",
        "scripts/rank_candidates.py",
        "scripts/coffee_flavor_lexicon.py",
        "scripts/refresh_from_iphone.py",
        "references/scoring-method.md",
        "references/prestige-regions-estates.md",
    ]
    data_schemas = SKILL_DIR / "references" / "data-schemas.md"
    if data_schemas.is_file():
        shutil.copyfile(data_schemas, out / "references" / "data-schemas.md")
        managed_files.append("references/data-schemas.md")
    manifest = {
        "workflow_version": 4,
        "source_project": "coffee-taste-journal",
        "exporter_relative_path": str(Path(__file__).resolve().relative_to(REPO)),
        "exporter_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "dataset_generated_at": dataset["generated_at"],
        "profile_id": portable_profile["profile_id"],
        "scorer_contract_version": scorer_version,
        "files": {
            name: hashlib.sha256((out / name).read_bytes()).hexdigest()
            for name in managed_files
        },
    }
    (out / "export-manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    )
    return {
        "out": str(out),
        "files": sorted(str(p.relative_to(out)) for p in out.rglob("*") if p.is_file()),
        "rated_observations": sum(
            1 for o in observations if o["rating"].get("score") is not None
        ),
        "profile_id": portable_profile["profile_id"],
        "scorer_version": scorer_version,
    }


if __name__ == "__main__":
    sys.exit(main())
