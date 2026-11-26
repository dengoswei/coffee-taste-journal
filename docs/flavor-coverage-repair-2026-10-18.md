# Market flavor vocabulary repair

The package extraction preserved every seller descriptor. Frequent unmatched
notes came from incomplete deterministic vocabulary: regional Chinese names,
traditional characters, common flower phrases, and English plurals were missing.
The single-character whole-descriptor guard correctly prevented accidental
matches such as peanut becoming floral; weakening it would create false scores.

## Reviewed mappings

| Seller expression | Existing sensory family |
| --- | --- |
| White flowers / 白色花 / 白花 | Floral |
| Wentan pomelo / 文旦柚 | Citrus |
| Apricot / 杏桃; cherry / 车厘子 / 車厘子 | Stone fruit |
| Pineapple / 菠萝 / 凤梨 / 鳳梨 | Tropical fruit |
| Tamarind / 罗望子; wampee / 黄皮果 | Tropical fruit |
| Longjing / 龙井 / 龍井 | Tea |

These are explicit sensory mappings. Botanical Rutaceae membership does not
make wampee a citrus flavor. Existing preferences, weights, family definitions,
missing-origin zero contributions, and optional sensory-field policy are unchanged.

## Regression prevention

`eval/coffee_taste/common-flavor-coverage-v1.json` is an independent reviewed
contract with 159 cases across 34 concepts plus contrast cases. It covers English,
simplified/traditional Chinese, regional names, plurals, and overlapping phrases.
Expected families are written independently, never generated from matcher output.
The App exporter fails on missing or wrong-family matches. It bundles the same
cases for Swift/Python parity; Python also checks the historical-ingestion matcher.
Negative cases preserve unknown warnings and protect single-character matching;
longer phrases keep orange blossom floral and fig leaf herbal.

To admit a newly seen descriptor, preserve its original text, establish its
concept and sensory family, add independent alias and contrast cases, add reviewed
aliases with provenance, then export and pass the release comparison gate. Never
silently fuzzy-match arbitrary words or let remote family suggestions change scores.
A finite reviewed vocabulary cannot recognize every future seller phrase; truly
new or ambiguous terms remain visible for review.

## Release comparison

The archived prior profile is `485f2bd7…`; the new profile is `3e44143b…`.
Scorer identity and aggregate preference statistics are unchanged. Full old/new
ranks, scores, eligibility, explanations, recommendations, and exact ties are in
`eval/coffee_taste/flavor-coverage-score-diff-2026-10-18.json`.
The original 16-candidate and expanded 22-candidate sets have no changes.
The four screenshot-derived candidates now have no unmatched descriptors:

| Process | Previous Fit | New Fit | Novelty | New rank |
| --- | ---: | ---: | ---: | ---: |
| Dark-room cold-fermented natural | 60.5 | 60.5 | 5 | 1, tied |
| Traditional natural | 56.5 | 60.5 | 5 | 1, tied |
| Dark-room cold-fermented washed | 58.0 | 59.2 | 5 | 3 |
| Dark-room dried washed | 59.0 | 59.1 | 5 | 4 |

The first two have exactly equal Fit and Novelty; stable candidate-ID ordering
breaks the display tie. Added families explain each change; no personal cup
observations were added or reinterpreted. Missing origin still produces an
information warning and contributes zero. Profile identity invalidates only
normalization/ranking; package photos and extraction results remain reusable.
