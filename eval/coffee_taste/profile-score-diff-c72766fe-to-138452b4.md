# Coffee profile and frozen-candidate score diff — 2026-09-06

## Identities

- Old profile/scorer: `c72766fea2e3b3cc32ef9d2f9b29b41aab789344ab376fb3ef7d37d332f276b0` / `7703b7cc566550ab91dd18b0890d74cf3c01675ef7bdee614c41b572f7f3def5`
- New profile/scorer: `138452b4901856111f6613c55a7750be7bb1996ec8852cc808e1a5de56e4d14e` / `d0974369c4a488e8931dd498588f342cb73e3e755dcd4d5f38889544d3c6e7b4`
- Evidence base: unchanged at 64 rated observations (8 Loved, 41 Liked, 15 Ok, 0 Disliked).

## Intentional change

Add bare Chinese `黛博拉` as an alias of `Finca Deborah`. The estate-signature
bonus remains strict: a candidate must also identify Panama and Gesha. The alias
repairs App extractions where the coffee name contains `黛博拉` but the farm
field is empty; it does not reward generic Savage, generic Gesha, another
country, or another variety.

## Frozen 16-candidate result

The curated frozen set already carries `Finca Deborah` in the farm/name fields,
so all results are intentionally unchanged. Rank numbers use competition
ranking for exact Fit + Novelty ties.

| Candidate | Old rank | Old Fit | Old Nov. | New rank | New Fit | New Nov. | Eligibility | Change |
|---|---:|---:|---:|---:|---:|---:|---|---|
| Finca Deborah Illumination Gesha | 1 | 73.9 | 10.0 | 1 | 73.9 | 10.0 | unchanged eligible | unchanged |
| Finca Deborah Echo Gesha | 2 | 72.8 | 10.0 | 2 | 72.8 | 10.0 | unchanged eligible | unchanged |
| Finca Deborah Interstellar Gesha | 3 | 72.1 | 10.0 | 3 | 72.1 | 10.0 | unchanged eligible | unchanged |
| Finca Deborah Terroir Gesha | 4 | 71.7 | 10.0 | 4 | 71.7 | 10.0 | unchanged eligible | unchanged |
| Don Eduardo Washed Catuai | 5 | 71.5 | 18.3 | 5 | 71.5 | 18.3 | unchanged eligible | exact tie |
| Savage Washed Caturra | 5 | 71.5 | 18.3 | 5 | 71.5 | 18.3 | unchanged eligible | exact tie |
| Savage Natural Caturra | 7 | 70.4 | 22.5 | 7 | 70.4 | 22.5 | unchanged eligible | unchanged |
| Finca Deborah Afterglow Gesha | 8 | 70.3 | 10.0 | 8 | 70.3 | 10.0 | unchanged eligible | unchanged |
| Jorge Rojas 16-Hour Gesha | 9 | 69.3 | 10.0 | 9 | 69.3 | 10.0 | unchanged eligible | unchanged |
| Mate Matiwos Keramo | 10 | 68.6 | 10.0 | 10 | 68.6 | 10.0 | unchanged eligible | unchanged |
| Alejandrina Maytan SL9 | 11 | 68.0 | 10.0 | 11 | 68.0 | 10.0 | unchanged eligible | exact tie |
| Susan Meneses Pink Bourbon | 11 | 68.0 | 10.0 | 11 | 68.0 | 10.0 | unchanged eligible | exact tie |
| Muburi AB | 13 | 67.9 | 10.0 | 13 | 67.9 | 10.0 | unchanged eligible | unchanged |
| Habtamu Danche | 14 | 67.7 | 10.0 | 14 | 67.7 | 10.0 | unchanged eligible | unchanged |
| Takesi Java | 15 | 67.0 | 27.5 | 15 | 67.0 | 27.5 | unchanged eligible | unchanged; frontier unchanged |
| Boulder Blend | — | — | — | — | — | — | unchanged excluded | no recognized concrete flavor note |

## Device-cache compatibility regression

For the five real cached extraction shapes with an empty farm and a Chinese name
containing `巴拿马 黛博拉 ... 瑰夏`, the intended strict bonus is restored:

| Candidate | Old Fit | New Fit | Novelty | Explanation |
|---|---:|---:|---:|---|
| Illumination | 70.9 | 73.9 | 10.0 | +3.0 strict Finca Deborah signature |
| Echo | 69.8 | 72.8 | 10.0 | +3.0 strict Finca Deborah signature |
| Interstellar | 69.1 | 72.1 | 10.0 | +3.0 strict Finca Deborah signature |
| Terroir | 68.7 | 71.7 | 10.0 | +3.0 strict Finca Deborah signature |
| Afterglow | 67.3 | 70.3 | 10.0 | +3.0 strict Finca Deborah signature |

Negative controls for Colombia + `黛博拉` + Gesha and Panama + `黛博拉` +
Catuai remain at zero estate-signature bonus.

## Assessment

- Frozen-set ranking, Fit, Novelty, eligibility, recommendation, exclusions, and exact ties are unchanged.
- The App's semantically equivalent Chinese-only cached extraction now matches the portable/frozen representation.
- The change is attributable solely to an intentional vocabulary alias; no taste evidence or weighting changed.
