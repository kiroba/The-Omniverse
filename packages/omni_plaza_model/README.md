# omni_plaza_model (S3.1)

Pure-Dart data model for the walkable Plaza, built from
"S3.1 Model Spec (draft) 2026-11-29". Data only: nothing here renders,
and nothing imports Flutter, `dart:ui` or flutter_scene.

Rulings folded in (Kiro, Nov 29): the model lives in The-Omniverse and the
3D module lives in OmniStudio; Halo customization is a §12 variant and rides
the mesh lane as a small recipe (base + seed + parameters), never a stored asset.

Avenues (Dec 26, 2026): the 12 accepted Nov 30 names, in order: Games Ave,
Social Blvd, Video Lane, Market Ave, Creator Lane, Events Blvd, Skills Lane,
Companions Lane, Music Blvd, Items Lane, Worlds Lane, Style Lane (Ave = primary
content, Blvd = social/gathering, Lane = specialized). Ids: `games` unchanged;
the placeholders `avenue_02`..`avenue_12` became `social`..`style`, and
`AvenueTable.legacyIds` / `PlazaAddress.migrateLegacy()` map the old ids.

Geometry (Dec 26, 2026): address -> x/y, generated zones and the Plaza laws,
as pure data. All proportions are PROVISIONAL; see [GEOMETRY.md](GEOMETRY.md).

Placeholders, shown as "Not wired yet" until Kiro rules: level and ring counts (1 and 1 for now),
the side values (`left`/`right`), the service-desk services, the Halo slot list,
and Hub Link.

Run the tests with plain Dart, no GPU and no Flutter:

    dart pub get
    dart test
