# Log Cup Visual Audit

## Scope

Single-screen review of the Log Cup entry state shown on iPhone. The user goal is to confirm the bean, enter or import brew parameters, optionally add taste feedback, and save without the form feeling heavy.

## Verdict

The current screen is understandable, but its visual hierarchy is fragmented. The main issue is not the warm palette; it is the number of independent containers and permanently expanded controls. Navigation pills, the bean image, the Brew Details card, each picker band, the Grind field, and the Taste card all behave like separate visual objects.

## What already works

- The bean artwork gives the screen a distinctive identity and useful context.
- Temperature appears before scale-derived values, matching the brew workflow.
- MAVO state is compact and does not add instructional copy to the form.
- Taste is clearly optional and visually separated from brew capture.

## Highest-impact changes

1. Replace the two oversized navigation pills with a quiet text Cancel action and one compact filled Save action.
2. Remove always-visible wheel pickers. Present stable values in compact rows and open the picker only after the user taps an editable value.
3. Treat Brew Details as one continuous information surface: Temperature, Method, the paired Dose/Ratio controls, and optional Grind. Water is derived and does not need its own visible control.
4. Give the bean hero the same page margin and corner language as the form; remove the pale side strips and improve the image crop.
5. Use one consistent spacing rhythm and fewer border treatments. Hierarchy should come from grouping and typography rather than another rounded rectangle.

## Interaction notes

- Temperature remains user-editable and opens a compact picker sheet or inline expansion.
- Method and Grind open their existing selectors from the row.
- Dose and Ratio use the same final layout in every MAVO state. When MAVO has a validated connection, the imported values become read-only without visually rebuilding the section; Grind remains user-editable.
- The yellow MAVO dot can remain visually minimal, but its control needs a full VoiceOver label such as `MAVO searching` and must not rely on color alone.
- The dashed Taste surface expands in place to the existing rating and Taste Memory controls.

## Accessibility limits

A screenshot cannot verify Dynamic Type reflow, VoiceOver reading order, focus behavior, tap targets, or state announcements. The implementation should preserve 44-point targets, semantic labels for MAVO state, and sufficient contrast for muted labels and dividers.

## Proposed visual direction

![Measured Warmth Log Cup redesign](log-cup-measured-warmth.png)

The accompanying [Measured Warmth](measured-warmth.md) philosophy defines the visual system used for this exploration.
