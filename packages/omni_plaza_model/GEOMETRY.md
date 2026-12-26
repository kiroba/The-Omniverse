# Plaza geometry (pure data) — PROVISIONAL

Added Dec 26, 2026 (`lib/src/geometry.dart`). Data only: positions and zone
footprints a renderer can read later. No renderer, no camera, no movement,
no presence.

**Every constant on this page is PROVISIONAL, for Kiro's visual verdict.
None of it is ruled.** The proportions are measured off the P0 top-down
frame ("Plaza P0 mock - 02 Top-down 12 avenues.png", Dec 21, 2026), which
labels itself "layout mock only, not canon". The Nov 22 exact-layout record
(`omni-plaza-exact-layout-2026-11-22.md`) was not found, so nothing here
comes from it.

## Frame of reference

- Origin = the seed (desk + board). +y = north, +x = east, units = plaza
  units (PU). P0 frame pixels / 10 = PU.
- Levels stack on z; x/y are the same on every level (the service-desk
  column is "same desk, every level, stacked over the seed").

## Formula: address -> position

For `L<level>/<avenue>/R<ring>/<side>`:

```
b   = firstAvenueBearing + index * 30°        (clockwise from north)
h   = (sin b, cos b)                           outward along the avenue
n   = (-cos b, sin b)                          left of someone walking outward
rho = (ringInner(ring) + ringOuter(ring)) / 2  middle of the ring band
d   = avenueWidth/2 + storefrontGap + storefrontRadius
p   = rho*h + (left ? +d : -d)*n
z   = level * levelHeight
ringInner(1) = seedClearRadius; ringInner(r) = ringOuter(r-1)
ringOuter(r) = ring1OuterRadius + (r-1) * ringSpacing
```

The Arcade, `L0/games/R1/left`, lands at (-2.7, 13.8): due north on Games
Ave, in the Ring 1 band, on the west (left) side.

## Constants

| Constant | Value (PU) | Source | Status |
|---|---|---|---|
| seedDeskRadius | 4.0 | P0 frame, desk disc 40 px | PROVISIONAL (measured off a mock) |
| seedClearRadius | 8.6 | P0 frame, white seed disc + gold rim 86 px | PROVISIONAL (measured) |
| ring1OuterRadius | 19.0 | P0 frame, Ring 1 circle 190 px | PROVISIONAL (measured) |
| ringSpacing | 8.0 | P0 frame, 270-190 = 350-270 = 80 px; beyond Ring 3 extrapolated | PROVISIONAL (measured; R4+ INFERRED) |
| avenueWidth | 3.4 | P0 frame, avenue stroke 34 px | PROVISIONAL (measured) |
| firstAvenueBearingDeg | 0 (north) | P0 frame draws Games up, N arrow up | PROVISIONAL |
| avenue order direction | clockwise | P0 frame: Avenue 02 north-east ... Avenue 12 north-west | PROVISIONAL |
| storefrontRadius | 0.9 | invented (frame draws no storefront footprints) | PROVISIONAL (invented) |
| storefrontGap | 0.1 | invented | PROVISIONAL (invented) |
| portalRadius | 0.3 | invented | PROVISIONAL (invented) |
| levelHeight | 6.0 | invented (frame shows levels stacked, no height) | PROVISIONAL (invented) |
| boardElevation | 3.0 | invented | PROVISIONAL (invented) |
| `PlazaLayout.p0Frame` | 3 levels, 3 rings | P0 frame draws L0-L2 and Rings 1-3 | PROVISIONAL; `PlazaLayout.s3` (1 level, 1 ring) stays the default |

At Ring 1 the closest two storefront spots (Games-left and Style-right, across
the bisector between them) clear each other by about 0.13 PU. That is tight;
a wider storefront or avenue will need a larger Ring 1.

## Zones

`PlazaGeometry.zones(layout)` generates, per level: `seed` (keep-clear
disc), `desk` (service-desk column), `board` (L0 only), one `ring` band per
ring (circle with `innerRadius`), one `avenue` walkway per avenue (convex
polygon from the seed rim to the last ring); then one `storefront` spot per
address and one `portal` spot per addressed `PortalRecord` (Brawler and 9x9
sit in a row inside the Arcade spot). Each zone has `id`, `kind`, `level`,
optional `avenue`/`ring`/`address`, `shape` (circle or polygon), `center`
and `bounds`. `toJson()` uses integer milli-units, so `canonicalJson` stays
float-free.

## Laws (`PlazaGeometry.lawViolations`)

1. Avenues radiate from the seed (each centre line points at the origin).
2. Avenues never cross: walkways never overlap; centre lines meet only at
   the centre.
3. The seed is untouched: no avenue, storefront or portal enters the seed
   disc.
4. Storefront spots never sit on a walkway and never overlap each other.
5. The Arcade is at L0 / games / R1.
