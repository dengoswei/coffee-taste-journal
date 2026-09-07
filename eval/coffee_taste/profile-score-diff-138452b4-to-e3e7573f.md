# Coffee profile and frozen-candidate score diff — 2026-09-07

## Identities

- Old profile/scorer: `138452b4901856111f6613c55a7750be7bb1996ec8852cc808e1a5de56e4d14e` / `d0974369c4a488e8931dd498588f342cb73e3e755dcd4d5f38889544d3c6e7b4`
- New profile/scorer: `e3e7573f3154df791c1ba02ec54671dbc7eac64fbd95ebae61de3ced78831ab5` / `d0974369c4a488e8931dd498588f342cb73e3e755dcd4d5f38889544d3c6e7b4`
- Evidence base: unchanged at 64 rated observations (8 Loved, 41 Liked, 15 Ok, 0 Disliked).

## Intentional change

Recognize `果汁感`, `juice-like`, and `juicy mouthfeel` as aliases of the
non-scoring quality signal `juiciness_positive`. Keep the original seller text.
`松糖` remains explicitly unmatched because its intended sensory meaning is not
established. The quality bonus cap remains `0.0`, so this vocabulary repair must
not change Fit, Novelty, eligibility, recommendation, or ranking.

## Frozen 22-candidate result

All material old/new results are byte-equivalent after excluding profile identity.

| Rank | Candidate | Old Fit | Old Nov. | New Fit | New Nov. | Eligibility/change |
|---:|---|---:|---:|---:|---:|---|
| 1 | Finca Deborah Illumination Gesha | 73.9 | 10.0 | 73.9 | 10.0 | unchanged eligible |
| 2 | Finca Deborah Echo Gesha | 72.8 | 10.0 | 72.8 | 10.0 | unchanged eligible |
| 3 | Finca Deborah Interstellar Gesha | 72.1 | 10.0 | 72.1 | 10.0 | unchanged eligible |
| 4 | Finca Deborah Terroir Gesha | 71.7 | 10.0 | 71.7 | 10.0 | unchanged eligible |
| 5 | Don Eduardo Washed Catuai | 71.5 | 18.3 | 71.5 | 18.3 | unchanged eligible; exact tie |
| 5 | Savage Washed Caturra | 71.5 | 18.3 | 71.5 | 18.3 | unchanged eligible; exact tie |
| 7 | Savage Natural Caturra | 70.4 | 22.5 | 70.4 | 22.5 | unchanged eligible |
| 8 | Finca Deborah Afterglow Gesha | 70.3 | 10.0 | 70.3 | 10.0 | unchanged eligible |
| 9 | Jorge Rojas 16-Hour Gesha | 69.3 | 10.0 | 69.3 | 10.0 | unchanged eligible |
| 10 | Mate Matiwos Keramo | 68.6 | 10.0 | 68.6 | 10.0 | unchanged eligible |
| 11 | Carmen Montoya Chiroso | 68.3 | 10.0 | 68.3 | 10.0 | unchanged eligible |
| 12 | Alejandrina Maytan SL9 | 68.0 | 10.0 | 68.0 | 10.0 | unchanged eligible; exact tie |
| 12 | Guiliar Perez Cuellar Pink Bourbon | 68.0 | 10.0 | 68.0 | 10.0 | unchanged eligible; exact tie |
| 12 | Susan Meneses Pink Bourbon | 68.0 | 10.0 | 68.0 | 10.0 | unchanged eligible; exact tie |
| 15 | Muburi AB | 67.9 | 10.0 | 67.9 | 10.0 | unchanged eligible |
| 16 | William Ortiz Chiroso | 67.7 | 18.3 | 67.7 | 18.3 | unchanged eligible |
| 17 | Habtamu Danche | 67.7 | 10.0 | 67.7 | 10.0 | unchanged eligible |
| 18 | Takesi Java | 67.0 | 27.5 | 67.0 | 27.5 | unchanged eligible; frontier unchanged |
| 19 | Demeka Becha | 66.7 | 10.0 | 66.7 | 10.0 | unchanged eligible |
| 20 | Sike Bokasso | 65.6 | 18.3 | 65.6 | 18.3 | unchanged eligible |
| 21 | Raro Boda Uraga | 63.8 | 10.0 | 63.8 | 10.0 | unchanged eligible |
| — | Boulder Blend | — | — | — | — | unchanged excluded: no recognized concrete flavor note |

## Assessment

- Rank, Fit, Novelty, eligibility, recommendation text, exclusions, near-tie bands, and exact ties are unchanged.
- Chinese-only, English-only, and bilingual fixture inputs produce identical family matches, Fit, Novelty, and ranking.
- On the current Budhas candidate, `果汁感` leaves the unmatched list while `松糖` remains visible; its Fit 70.5 and Novelty 10.0 are unchanged.
