# Coffee taste profile/scorer change review — 2026-09-05

## Identities

- Old profile/scorer: `ae53989847959cd6f6f7155f9e7901bde16b2de479e120ff0c55143b4bb4ab2d` / `a0879af4a31c53dcf220a69abf3be9d1d77134f05ecf28a62287f7d8bb47c0c4`
- New profile/scorer: `c72766fea2e3b3cc32ef9d2f9b29b41aab789344ab376fb3ef7d37d332f276b0` / `7703b7cc566550ab91dd18b0890d74cf3c01675ef7bdee614c41b572f7f3def5`
- Evidence base: unchanged at 64 rated observations (8 Loved, 41 Liked, 15 Ok).

## Intentional changes

1. `champagne` / `香槟` maps to `fruit.grape`, not `fermented_alcoholic`.
2. Curated estate signatures require exact origin + estate alias + signature variety. Tier-1 adds 4.0 Fit; Finca Deborah × Panama Gesha adds 3.0. Bonuses do not stack and cap at 4.0.
3. Chinese and English aliases map to canonical family IDs. `玫瑰茶` and `rose tea` both map to `floral + tea`; original strings remain unchanged for display/audit.
4. Echo's original `CM果皮茶共发酵混合水洗` is preserved and canonicalized to `Carbonic Maceration` for scoring.
5. Unmatched raw seller terms are emitted in scorer output, Debug diagnostics, and the Discover result UI.

## Frozen 16-candidate result

| Candidate | Old rank | Old Fit | Old Nov. | New rank | New Fit | New Nov. | Eligibility | Explanation |
|---|---:|---:|---:|---:|---:|---:|---|---|
| Finca Deborah Illumination Gesha | 3 | 70.9 | 10.0 | 1 | 73.9 | 10.0 | unchanged eligible | +3.0 strict signature |
| Finca Deborah Echo Gesha | 6 | 69.1 | 10.0 | 2 | 72.8 | 10.0 | unchanged eligible | +3.0 signature; +0.7 from corrected CM process |
| Finca Deborah Interstellar Gesha | 6 | 69.1 | 10.0 | 3 | 72.1 | 10.0 | unchanged eligible | +3.0 strict signature |
| Finca Deborah Terroir Gesha | 8 | 68.7 | 10.0 | 4 | 71.7 | 10.0 | unchanged eligible | +3.0 strict signature |
| Don Eduardo Washed Catuai | 1 | 71.5 | 18.3 | 5 | 71.5 | 18.3 | unchanged eligible | score unchanged; displaced by signature coffees |
| Savage Washed Caturra | 1 | 71.5 | 18.3 | 5 | 71.5 | 18.3 | unchanged eligible | score unchanged; exact tie with Don Eduardo |
| Savage Natural Caturra | 4 | 70.4 | 22.5 | 7 | 70.4 | 22.5 | unchanged eligible | score unchanged |
| Finca Deborah Afterglow Gesha | 15 | 56.0 | 30.8 | 8 | 70.3 | 10.0 | unchanged eligible | champagne correction to 67.3/10.0, then +3.0 signature |
| Jorge Rojas 16-Hour Gesha | 5 | 69.3 | 10.0 | 9 | 69.3 | 10.0 | unchanged eligible | score unchanged |
| Mate Matiwos Keramo | 9 | 68.6 | 10.0 | 10 | 68.6 | 10.0 | unchanged eligible | score unchanged |
| Alejandrina Maytan SL9 | 10 | 68.0 | 10.0 | 11 | 68.0 | 10.0 | unchanged eligible | score unchanged; exact tie with Susan |
| Susan Meneses Pink Bourbon | 10 | 68.0 | 10.0 | 11 | 68.0 | 10.0 | unchanged eligible | score unchanged; exact tie with Alejandrina |
| Muburi AB | 12 | 67.9 | 10.0 | 13 | 67.9 | 10.0 | unchanged eligible | score unchanged |
| Habtamu Danche | 13 | 67.7 | 10.0 | 14 | 67.7 | 10.0 | unchanged eligible | score unchanged |
| Takesi Java | 14 | 67.0 | 27.5 | 15 | 67.0 | 27.5 | unchanged eligible | score unchanged; remains frontier pick |
| Boulder Blend | — | — | — | — | — | — | unchanged excluded | no recognized concrete flavor note |

## Assessment

- Best changes from the exact tie Don Eduardo / Savage Washed Caturra to Illumination (73.9), as intended by the approved strict-signature prior.
- All five and only the five Finca Deborah Panama Geshas receive +3.0; generic Savage, generic Gesha, and other varieties receive zero.
- Echo moves slightly above Interstellar because its actual CM process is no longer flattened to Washed. Afterglow's +14.3 is fully explained by the champagne correction (+11.3 including Novelty normalization) and signature (+3.0).
- Chinese-only, English-only, and bilingual versions produce exactly identical families, Fit, Novelty, eligibility, ties, and ranking.
- Frontier remains Takesi Java. No eligibility changes. Exact ties are preserved and shown above.
