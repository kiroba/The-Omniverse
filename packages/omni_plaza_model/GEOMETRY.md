# Plaza geometry (pure data) — PROVISIONAL

Added Dec 26, 2026 (`lib/src/geometry.dart`). Data only: positions and zone
footprints a renderer can read later. No renderer, no camera, no movement,
no presence.

**Dec 28, 2026: the Nov 22 exact-layout record
(`omni-plaza-exact-layout-2026-11-22.md`, in the Hark Drive folder) is now
applied.** Lines marked RULED come from it. Every other constant is still
PROVISIONAL, for Kiro's visual verdict. The proportions are measured off the
P0 top-down frame ("Plaza P0 mock - 02 Top-down 12 avenues.png", Dec 21,
2026), which labels itself "layout mock only, not canon".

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

The Arcade, `L0/games/R1/left`, lands at (-2.6, 13.5): due north on Games
Ave, in the Ring 1 band, on the west (left) side.

## Constants

| Constant | Value (PU) | Source | Status |
|---|---|---|---|
| seedDeskRadius | 4.0 | P0 frame, desk disc 40 px | PROVISIONAL (measured off a mock) |
| seedClearRadius (plaza circle) | 8.0 | 2 x seedDeskRadius (was 8.6 off the P0 frame, 2.15 x) | RULED Nov 22: plaza circle = 2 x desk circle |
| ring1OuterRadius | 19.0 | P0 frame, Ring 1 circle 190 px | PROVISIONAL (measured) |
| ringSpacing | 8.0 | P0 frame, 270-190 = 350-270 = 80 px; beyond Ring 3 extrapolated | PROVISIONAL (measured; R4+ INFERRED) |
| avenueWidth | 3.4 | P0 frame, avenue stroke 34 px | PROVISIONAL (measured) |
| firstAvenueBearingDeg | 0 (north) | P0 frame draws Games up, N arrow up | PROVISIONAL |
| avenue order direction | clockwise | P0 frame: Avenue 02 north-east ... Avenue 12 north-west | PROVISIONAL |
| storefrontRadius | 0.8 | invented (was 0.9; 0.9 overlapped at Ring 1 once the circle became 2x) | PROVISIONAL (invented) |
| storefrontGap | 0.1 | invented | PROVISIONAL (invented) |
| portalRadius | 0.3 | invented | PROVISIONAL (invented) |
| levelHeight | 6.0 | invented (frame shows levels stacked, no height) | PROVISIONAL (invented) |
| boardElevation | 3.0 | invented | PROVISIONAL (invented) |
| deskFirstSectorStartDeg | -60 | Info faces north up Games Ave; User Stats SE; Connections SW | thirds RULED Nov 22; orientation PROVISIONAL |
| arrivalBearingDeg | 180 (south rim) | desk, staff, board and Games Ave in one first frame | rim + facing the desk RULED Nov 22; bearing PROVISIONAL |
| `PlazaLayout.p0Frame` | 3 levels, 3 rings | P0 frame draws L0-L2 and Rings 1-3 | PROVISIONAL; `PlazaLayout.s3` (1 level, 1 ring) stays the default |

At Ring 1 the closest two storefront spots (Games-left and Style-right, across
the bisector between them) now clear each other by about 0.37 PU (it was 0.13).

## Seed stage (RULED Nov 22, 2026)

- **Plaza circle** = 2 x desk circle (`plazaCircleRadius`, law 6).
- **Visitor zone**: the ring between the desk circle and the plaza circle,
  all 360 degrees. Zone `L<n>/visitors` on every level.
- **Desk NPCs**: 3, each owning a fixed 120-degree sector and facing
  outward over it: Info, User Stats, Connections (`deskSectors`, zones
  `L<n>/desk/<role>`, law 7). Same desk, same NPCs on every level.
- **Approach** is free from every side; the board floats above the desk.
- **Arrival**: on the plaza circle's rim, facing the desk (`arrival`, law 8).
- **Rotation**: Level 0 never rotates (`Frontage.rotates`; ruled Nov 24 as
  part of the permanent set).
- **Not placed (record says "not pinned")**: the OmniMesh Monitor kiosk and
  its small board. Left out until Kiro pins it.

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
6. The plaza circle is 2x the desk circle (RULED Nov 22).
7. Three 120-degree desk sectors cover the desk once each, in the order
   Info, User Stats, Connections (RULED Nov 22).
8. Arrival is on the plaza circle's rim, facing the desk (RULED Nov 22).
