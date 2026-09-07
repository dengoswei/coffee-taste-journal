# Coffee profile and frozen-candidate score diff — 2026-09-05

## Frozen identities

- Previous profile: `0baa7bac874e6da3365bdf9778dd760e154f34bf42b2089b5b2ac291c8f9c54d`
- Previous scorer: `0e445b82063751dcecf40beb35d39255a7f219c6b0a00bd0bb1a67aff5a88bd4`
- New profile: `ae53989847959cd6f6f7155f9e7901bde16b2de479e120ff0c55143b4bb4ab2d`
- New scorer: `a0879af4a31c53dcf220a69abf3be9d1d77134f05ecf28a62287f7d8bb47c0c4`
- Rated evidence: 53 → 64 (`Loved` 7→8, `Liked` 34→41, `Ok` 12→15).
- Frozen shortlist: the same 16 user-provided candidates; 15 scoreable and Boulder Blend excluded in both releases.

## Complete Fit, Novelty, eligibility, and rank diff

| Coffee | Old rank | Old Fit | New rank | New Fit | Fit Δ | Old Nov. | New Nov. | Nov. Δ |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Don Eduardo Washed Catuai | 1 | 72.0 | 1= | 71.5 | -0.5 | 21.1 | 18.3 | -2.8 |
| Savage Washed Caturra | 2 | 72.0 | 1= | 71.5 | -0.5 | 21.1 | 18.3 | -2.8 |
| Illumination Gesha | 3 | 71.9 | 3 | 70.9 | -1.0 | 10.0 | 10.0 | 0.0 |
| Savage Natural Caturra | 4 | 71.7 | 4 | 70.4 | -1.3 | 32.2 | 22.5 | -9.7 |
| Jorge Rojas 16-Hour Gesha | 9 | 68.7 | 5 | 69.3 | +0.6 | 25.0 | 10.0 | -15.0 |
| Echo Gesha | 11 | 68.3 | 6 | 69.1 | +0.8 | 25.0 | 10.0 | -15.0 |
| Interstellar Gesha | 14 | 66.4 | 7 | 69.1 | +2.7 | 25.0 | 10.0 | -15.0 |
| Terroir Gesha | 7 | 69.2 | 8 | 68.7 | -0.5 | 10.0 | 10.0 | 0.0 |
| Mate Matiwos Keramo Honey | 6 | 69.3 | 9 | 68.6 | -0.7 | 10.0 | 10.0 | 0.0 |
| Alejandrina Maytan SL9 | 10 | 68.4 | 10 | 68.0 | -0.4 | 10.0 | 10.0 | 0.0 |
| Susan Meneses Pink Bourbon | 12 | 67.9 | 11 | 68.0 | +0.1 | 10.0 | 10.0 | 0.0 |
| Muburi AB | 5 | 69.4 | 12 | 67.9 | -1.5 | 10.0 | 10.0 | 0.0 |
| Habtamu Danche | 8 | 68.9 | 13 | 67.7 | -1.2 | 10.0 | 10.0 | 0.0 |
| Takesi Java | 13 | 67.0 | 14 | 67.0 | 0.0 | 27.5 | 27.5 | 0.0 |
| Afterglow Gesha | 15 | 64.1 | 15 | 56.0 | -8.1 | 23.9 | 30.8 | +6.9 |
| Boulder Blend | excluded | — | excluded | — | unchanged | — | — | unchanged |

All 15 scoreable candidates remain eligible; Boulder remains excluded because
none of its seller flavor notes map to a recognized family. The previous UI
showed Don Eduardo alone as the provisional best match even though Don Eduardo
and Washed Caturra both displayed 72.0. The new deterministic tie rule recommends
both exact co-top candidates. The exploration choice changes from Natural
Caturra to Takesi Java: after shared normalization, Takesi retains the strongest
novel origin bridge (Bolivia) without relying on remote/caller mappings.

## Change review

- Expected data movement: 11 newly rated observations increase the portable
  evidence base. Citrus and stone fruit remain the strongest top-tier signals
  at 5/8 each; berry and tropical fruit remain secondary at 3/8 each.
- Expected scorer movement: App and portable scoring now use longest,
  non-overlapping local lexicon matches; ignore caller/remote family mappings;
  remove seller-quality and roaster bonuses; keep private direct-history effects
  out of App Fit; and share origin/process aliases and tie handling.
- Large Novelty drops for Jorge, Echo, and Interstellar are expected: their
  prior 25.0 values came from inconsistent remote/caller novelty inputs; the
  shared local contract finds no supported novel dimension and returns the
  10.0 floor. Natural Caturra drops 9.7 as the same normalization removes an
  unsupported novelty contribution. Afterglow rises 6.9 because champagne now
  maps consistently to the rare fermented/alcoholic family.
- The largest move, Afterglow -8.1, is expected: its champagne descriptor is now
  consistently classified as the sparse, lower-rated fermented/alcoholic family
  instead of receiving unrelated substring or seller-claim lift.
- Interstellar +2.7 is expected: rose and tea survive deterministic matching as
  separate supported families, while the old path did not consistently preserve
  the same local mapping.
- Smaller ±1.5 changes are consistent with the new aggregate observations and
  removal of unreviewed seller-quality/roaster adjustments. No eligibility
  regression, unexplained large movement, lost exact tie, or App/portable delta
  remains.

## Release decision

The changes are accepted as intentional alignment and incremental-profile
movement. Fit remains a relative ranking signal, not a probability. The history
contains no `Disliked` observations, and seller notes are claims rather than
verified cup outcomes.
