# omni_plaza_model (S3.1)

Pure-Dart data model for the walkable Plaza, built from
"S3.1 Model Spec (draft) 2026-11-29". Data only: nothing here renders,
and nothing imports Flutter, `dart:ui` or flutter_scene.

Rulings folded in (Kiro, Nov 29): the model lives in The-Omniverse and the
3D module lives in OmniStudio; Halo customization is a §12 variant and rides
the mesh lane as a small recipe (base + seed + parameters), never a stored asset.

Placeholders, shown as "Not wired yet" until Kiro rules: the 11 avenues besides
Games (names are accepted Nov 30, 2026; wiring is still "Not wired yet"), level and ring counts (1 and 1 for now),
the side values (`left`/`right`), the service-desk services, the Halo slot list,
and Hub Link.

Run the tests with plain Dart, no GPU and no Flutter:

    dart pub get
    dart test

## Dec 26 update: avenue names and geometry (pure data)

Avenue ids and names: `games` Games Ave, `social` Social Blvd, `video` Video
Lane, `market` Market Ave, `creator` Creator Lane, `events` Events Blvd,
`skills` Skills Lane, `companions` Companions Lane, `music` Music Blvd,
`items` Items Lane, `worlds` Worlds Lane, `style` Style Lane. The placeholder
ids `avenue_02`..`avenue_12` are retired; `AvenueTable.legacyIds` maps each to
its new id. `games` is unchanged.

`PlazaGeometry` maps an address to an x/y point and generates zones (seed,
desk, board, avenue corridors, rings, storefront and portal spots). Every
numeric constant except the ruled ratios is PROVISIONAL, for Kiro's visual
verdict. Ruled: plaza circle radius = 2 x desk circle radius; Games points
north; 12 avenues radiate from the seed and cross only at the centre.
