# Expanded 22-coffee ranking — 2026-09-06

## Snapshot

- Profile: `c72766fea2e3b3cc32ef9d2f9b29b41aab789344ab376fb3ef7d37d332f276b0`
- Scorer: `7703b7cc566550ab91dd18b0890d74cf3c01675ef7bdee614c41b572f7f3def5`
- Evidence: 64 rated observations (8 Loved, 41 Liked, 15 Ok, 0 Disliked)
- Mode: `portable_profile`; direct-history adjustment is unavailable.

## New candidates transcribed from seller cards

1. SEY Coffee — Guiliar Pérez Cuéllar Pink Bourbon Washed: Colombia; Huila, Santa María; La Grecia; 1850 masl; `柠檬水 / 新鲜蓝莓 / 花香`.
2. SEY Coffee — Carmen Montoya Chiroso Washed: Colombia; Antioquia, Urrao; Bellavista; 2000 masl; `李子 / 桑葚 / 糖渍柠檬`.
3. SEY Coffee — Sike Bokasso Ethiopian Landrace Washed: Ethiopia; Guji, near Gedeb; 2400 masl; `西瓜 / 桃子 / 柠檬草`.
4. SEY Coffee — Demeka Becha Ethiopian Landrace Washed: Ethiopia; Sidama, Bona Zuria; 2200 masl; `菠萝 / 茉莉 / 伯爵茶`.
5. SEY Coffee — William Ortiz Chiroso End of Season Washed: Colombia; seller card reads `Huila, Pitato`; La Cabaña; 1700 masl; `热带水果 / 甜瓜 / 青柠`.
6. SEY Coffee — Raro Boda Uraga Ethiopian Landrace Washed: Ethiopia; Guji, Uraga; 1900–2150 masl; washed plus seller-described 12-hour dry fermentation; `成熟核果 / 鲜活明亮酸质 / 玫瑰果`.

## Descriptor diagnostics

The released bilingual lexicon produces two false-shorter matches and one miss:

- `柠檬草` is currently captured by shorter `柠檬` as citrus; it should be `spice_herbal`.
- `玫瑰果` is currently captured by shorter `玫瑰` as floral; it should be treated as a fruit descriptor rather than rose floral.
- `成熟核果` is unmatched; canonical `核果` should map to `fruit.stone`.

Therefore the released baseline JSON remains the audit result, but Sike and Raro
must not be interpreted from that baseline. A deterministic alias-sensitivity
run (`柠檬草 → spice_herbal`, `核果 → fruit.stone`, `玫瑰果 → fruit.berry`)
changes only these two candidates: Sike `65.6/18.3 → 69.0/26.7`; Raro
`63.8/10.0 → 66.5/10.0`. The ordering below uses those semantically corrected
values and leaves every other released score unchanged.

## Complete ranking

| Rank | Roaster — full coffee name | Fit | Novelty | Note |
|---:|---|---:|---:|---|
| 1 | SAVAGE COFFEES — Finca Deborah Illumination Gesha | 73.9 | 10.0 | +3.0 strict Finca Deborah × Panama Gesha signature |
| 2 | SAVAGE COFFEES — Finca Deborah Echo Gesha | 72.8 | 10.0 | +3.0 strict signature |
| 3 | SAVAGE COFFEES — Finca Deborah Interstellar Gesha | 72.1 | 10.0 | +3.0 strict signature |
| 4 | SAVAGE COFFEES — Finca Deborah Terroir Gesha | 71.7 | 10.0 | +3.0 strict signature |
| 5 | SAVAGE COFFEES — Don Eduardo Estate Washed Catuai | 71.5 | 18.3 | exact tie |
| 5 | SAVAGE COFFEES — Savage Washed Caturra | 71.5 | 18.3 | exact tie |
| 7 | SAVAGE COFFEES — Savage Natural Caturra | 70.4 | 22.5 |  |
| 8 | SAVAGE COFFEES — Finca Deborah Afterglow Gesha | 70.3 | 10.0 | +3.0 strict signature |
| 9 | Prodigal Coffee — Jorge Rojas 16-Hour Gesha | 69.3 | 10.0 |  |
| 10 | SEY Coffee — Sike Bokasso Ethiopian Landrace Washed | 69.0 | 26.7 | alias-corrected sensitivity; released baseline is 65.6/18.3 |
| 11 | SEY — Mate Matiwos Keramo 74158 Honey | 68.6 | 10.0 |  |
| 12 | SEY Coffee — Carmen Montoya Chiroso Washed | 68.3 | 10.0 |  |
| 13 | SEY — Alejandrina Maytan SL9 Washed | 68.0 | 10.0 | exact tie |
| 13 | SEY Coffee — Guiliar Pérez Cuéllar Pink Bourbon Washed | 68.0 | 10.0 | exact tie |
| 13 | SEY — Susan Meneses Pink Bourbon Washed | 68.0 | 10.0 | exact tie |
| 16 | Prodigal Coffee — Muburi AB Washed | 67.9 | 10.0 |  |
| 17 | SEY Coffee — William Ortiz Chiroso End of Season Washed | 67.7 | 18.3 | same Fit as #18; higher Novelty |
| 18 | Prodigal Coffee — Habtamu Danche Washed | 67.7 | 10.0 |  |
| 19 | Monogram Coffee — Takesi Java Washed | 67.0 | 27.5 | released-profile frontier before alias correction |
| 20 | SEY Coffee — Demeka Becha Ethiopian Landrace Washed | 66.7 | 10.0 |  |
| 21 | SEY Coffee — Raro Boda Uraga Ethiopian Landrace Washed | 66.5 | 10.0 | alias-corrected sensitivity; released baseline is 63.8/10.0 |
| — | Prodigal Coffee — Boulder Blend | — | — | excluded: no recognized concrete flavor note |

## Recommendations

### Overall top-fit option — SAVAGE COFFEES Finca Deborah Illumination Gesha

Its claimed berry, citrus, and tropical-fruit families are all stable strong
families in the snapshot. It also receives the audited +3.0 Finca Deborah ×
Panama Gesha signature bonus. It belongs to the same similar-fit band as Echo,
so it is one of the top-fit options rather than a categorical cup-quality winner.
Seller notes are claims, not guaranteed cup results.

### Safest new candidate — SEY Coffee Carmen Montoya Chiroso Washed

Its plum, mulberry, and candied-lemon claims map to stone fruit, berry, and
citrus; each of these three is a stable Loved-layer family in the
snapshot. It needs no thin floral or processing prior to reach 68.3 Fit. The
seller-card CoE narrative is not used in scoring. Seller notes are claims, not
guaranteed cup results.

### Exploration pick — SEY Coffee Sike Bokasso Ethiopian Landrace Washed

After correcting the `柠檬草` collision, peach supplies a stable stone-fruit
bridge while watermelon and lemongrass add sparsely covered melon and
spice/herbal dimensions. This produces 69.0 Fit with 26.7 Novelty and replaces
Takesi Java as the frontier pick in the alias-sensitivity view. The spice/herbal
preference is based on thin evidence, so this is an exploration recommendation,
not the safest prediction. Seller notes are claims, not guaranteed cup results.
