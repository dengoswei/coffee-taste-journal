# Current Drinking: timing guidance

Status: approved compact design implemented, 2026-10-21. Device verification is recorded in `drinking-window-release-2026-10-21.md`. Reading guidance does not migrate or write the user store.

## Default timing update, 2026-11-19

Bag-specific rest settings and applicable roaster guidance take priority. For room-temperature whole-bean filter coffee with no documented window, the app shows an estimated peak from D21 through D42. A longer saved rest can shorten or remove that window. Explicit medium and darker roast claims skip the light-roast peak estimate. Partial roaster windows retain their documented bounds. The default minimum rest remains D14.

D90 adds a reminder that flavor may be fading. An explicit later window takes priority through its last day. The reminder suggests brewing a small cup and deciding by taste. The strip retains its D60 scale and shows the actual age and a short reminder on the card.

- Dialect describes 3–6 weeks as the tastiest interval for its coffees. La Cabra uses this interval on its brew bar and also reports excellent cups beyond six weeks. [Dialect Peak Freshness](https://dialect.coffee/en-uk/products/26000_peak_freshness_uk), [La Cabra Resting Coffee](https://lacabra.com/pages/resting-coffee)
- SEY describes a 3–4 week peak and good results afterward in its espresso collaboration. The public Tanat material reviewed supplied no numerical tasting window. [SEY with La Marzocco](https://home.lamarzoccousa.com/sey-coffee-june-2020/), [Tanat Roasting Process](https://tanat.coffee/en/la-torrefaction/)
- Bold Bean reports noticeable decline around three months for sealed light roasts. Passenger recommends two weeks of rest and reports that its coffees can taste great for months. [Bold Bean Resting Light Roast Coffee](https://boldbeancoffee.com/blogs/news/resting-light-roast-coffee), [Passenger FAQs](https://drinkpassenger.com/faqs)

## Original release design, 2026-10-21

The [interactive preview](design-assets/drinking-window-preview.html) uses synthetic data. Its fictional roaster has a 14-day minimum rest and a suggested D21–D42 window. These numbers illustrate the distinction between rest and the window; they are not research findings for a real brand.

## Card and detail

Keep the thumbnail, roaster, origin/process and grams remaining. The compact card adds only a thin roast-age colour strip and the current day marker, for example D24. Move the roast date, status wording, suggested dates, source, scale explanation and colour legend into Bean Detail. Remove the quantity progress bar; the remaining amount stays visible as a grams label. Preserve the current oldest-roast-first ordering and existing swipe actions.

The revised preview follows the user's colour-and-position direction: muted green for resting, warm gold for the applicable suggested window, then gradual desaturation toward grey-brown after an explicit suggestion. The whole card follows the current stage with a pale background and subtle matching border. The strip retains richer colours and a dark marker so it remains distinct. Colour communicates a suggested stage, not a measured quality score or expiry. Keep the actual day label on the card, with the full status available in its accessibility label and Bean Detail. A known minimum without a supported end has no invented ageing transition.

Use a fixed D0–D60 viewport across cards so positions remain comparable. Position is `min(actualDays, 60) / 60`; at D60 and beyond the marker stays at the right edge. Beyond D60, retain the actual label, for example `D89 →`, and explain the display cap in detail. D60 is a rendering limit, not a flavour or safety cutoff. If researched guidance extends beyond D60, continue to show the actual suggested dates and stage, with an edge-continuation cue; do not truncate the underlying guidance. Missing roast dates show a neutral strip without a marker.

The entire row continues to open Bean Detail. A Drinking guidance section there contains the minimum rest, suggested start/end, applicability, source link and relevant wording, last verification date, and an override for this bag. Avoid a nested info button inside the existing NavigationLink. The preview opens just this detail section in a dialog to make it easy to inspect.

The following wording appears in detail and accessibility labels, not as additional card rows.

| Condition | Detail wording | Treatment |
| --- | --- | --- |
| Age below minimum rest | Resting · 6d to go | Muted green, clock icon |
| Minimum rest reached, suggested start still ahead | Ready · still developing | Green-gold transition, developing icon |
| Within an applicable suggested window | In suggested window | Warm gold, check icon |
| After an applicable explicit end | Beyond guidance · taste & decide | Gradually muted grey-brown, arrow; never an expiry alarm |
| Default or minimum rest only, no supported end | Ready to brew | Estimated or roaster-minimum label; end unspecified |
| Roast date missing | Add roast date | Neutral, no guessed age or window |

Only call a window a sensory peak if the source actually describes a peak. A broader recommended brewing window remains a suggested window. A known end with an unknown start is displayed as an upper advisory, not as proof that the bean is currently in its window. Missing data must not be inferred from the status examples.

Count calendar days in the bag's recorded roast-date context, with roast day D0. Minimum rest D14 is reached on D14. An inclusive D21–D42 range becomes past the suggestion on D43. Invalid future roast dates request correction. Long labels wrap and status remains readable without color. Support Dynamic Type and VoiceOver.

## Independent fields and defaults

Keep minimum rest, suggested best-after and suggested best-before separate. All three are roast-relative only when the source says so. Preserve source wording and the temporal anchor. Never add the end offset to the end of resting, or convert an opening-relative recommendation into a roast-relative deadline.

Proposed fallback: estimated rest/start at D14 for room-temperature whole-bean filter coffee; end remains unknown. This is a configurable scheduling policy, not a claimed universal optimum. Do not restore a universal D45 cutoff. If a user wants a finish-by reminder, model it separately from researched best-before. Cold/frozen storage and opening-relative timers are deferred.

Resolve each field independently, so official minimum rest can coexist with an estimated start and an unknown end. Display mixed provenance honestly. Reject contradictory ranges instead of silently clamping them. Existing bag restDays is treated as a saved bag-specific value, never overwritten by fetched defaults.

## Researched guidance and cache

Use a versioned local guidance catalog: Codex researches and verifies sources, then the App reads the bundled/cached structured entries offline. Opening Beans does not make a search request. Search credentials stay outside the iPhone App.

Lookup priority, per field:

1. Explicit bag override.
2. Verified exact product/lot guidance.
3. Verified roaster guidance matching roast style, filter use, relevant packaging/storage and any stated scope.
4. Clearly labeled product fallback.

A roaster identity is useful but insufficient as the only key. Maintain a stable roaster ID with aliases and verified official domains; do not merge unrelated businesses with similar names. Unknown roast styles cannot inherit a light-roast-specific rule automatically. A general rule applies only within its documented scope. Product exceptions must not leak into the brand default.

Each guidance entry records source URL, relevant quotation, date checked, scope, temporal anchor, numerical values, per-field provenance and catalog revision. Keep technical identities out of product copy. Read the actual official page; a search snippet or generated answer alone is insufficient. Missing information, conflicting guidance and retrieval failures are distinct states. Never derive resting duration from a fermentation duration.

This release uses a reviewed, bundled JSON catalog, decoded once per process. It has no runtime search, network refresh, TTL or negative-cache service. Missing, unreadable or inapplicable entries use the default estimate; manual `restDays` remains higher priority. New catalog versions ship with App updates. Date-based status refreshes every minute while the list is alive and immediately on foregrounding.

For future catalog maintenance, the proposed review interval is 90 days; a service could cache verified searches with no applicable result for 30 days. These are operational policies, not coffee science. A future refresh service must distinguish network failures from genuine negative results and preserve its last verified source on failure. That service is outside this release.

Use the previously evaluated DeepSeek Search + Fetch workflow for this research task, with an alternate source/fetch path if required. The provider helps discover evidence; it does not determine applicability. Searches contain public roaster/product terms only. Human-reviewed structured entries, not raw search prose, become App guidance.

No per-bag catalog revision is persisted in this initial release. Before a later catalog update changes an existing rule materially, implement an applied-revision snapshot and an explicit update action so suggested dates do not silently move. Existing manual rest settings are already preserved and take priority. Unreviewed product exceptions are not added to the catalog.

## Implementation boundary and verification

This release concerns timing cues only; it does not change Fit, Novelty, eligibility, ranking, or the taste profile. Core tests cover calendar boundaries, missing/partial/mixed guidance, invalid dates, source scope, precedence, manual overrides and unchanged snapshots. App tests verify bundled resources, compact rendering, display bounds and read-only list/detail rendering on an existing store. Swipe actions and oldest-first ordering remain in their existing paths. Negative-cache expiry and catalog migration tests belong to the future refresh/version-pinning work described above.

Research basis: `.generated/search-rest-recheck-20261018/findings.md` and `eval/coffee_taste/search-api-rest-eval-2026-10-18.json`. That research withdrew the earlier universal D14–D45 proposal; the unknown end here is intentional.

## Supporting recheck, 2026-10-21

Public first-party pages were re-read for the distinction between a recommended window and continued enjoyment. The selected DeepSeek Fetch path returned connection failures in this environment; the public pages were then retrieved through the web tool. This refresh is not a new provider benchmark.

- [La Cabra](https://lacabra.com/pages/resting-coffee) states that excellent results can occur beyond six weeks, especially for dense coffees. Its cafe uses D21–D42 and supplies recipes for coffee beyond six weeks.
- [Elm](https://elmcoffeeroasters.com/pages/brew) describes a peak around two to four weeks and continued enjoyable results up to three months, potentially with less high-end acidity.
- [Sample](https://samplecoffee.com.au/brewguides/brewing-window-recommendations) recommends D15–D49 for its omni single origins, expressly allows enjoyment outside the range, and assumes finishing approximately seven days after opening.

These support a gentle advisory after the applicable window, not a claim that every bean remains equally good for two months. Opening, storage, roast and individual coffee still matter. The ageing colours must not imply that D60 is a universal end of enjoyment.
