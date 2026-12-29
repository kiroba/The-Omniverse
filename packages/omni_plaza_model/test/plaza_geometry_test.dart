// Dec 26, 2026 additions: real avenue names and geometry as pure data.
// Every geometry constant under test is PROVISIONAL (see GEOMETRY.md).
import 'dart:io';

import 'package:omni_plaza_model/omni_plaza_model.dart';
import 'package:test/test.dart';

const g = PlazaGeometry.p0;
final layouts = {
  's3': PlazaLayout.s3,
  'p0Frame': PlazaLayout.p0Frame,
  'big': PlazaLayout(levelCount: 2, ringCount: 8),
};

void main() {
  test('10. avenue names and order (Nov 30, 2026) with suffix kinds', () {
    final t = AvenueTable.s3;
    expect(t.avenues.map((a) => a.displayName).toList(), [
      'Games Ave',
      'Social Blvd',
      'Video Lane',
      'Market Ave',
      'Creator Lane',
      'Events Blvd',
      'Skills Lane',
      'Companions Lane',
      'Music Blvd',
      'Items Lane',
      'Worlds Lane',
      'Style Lane',
    ]);
    expect(t.avenues.map((a) => a.id).toList(), AvenueTable.canonicalIds);
    for (final a in t.avenues) {
      expect(a.kind, isNotNull, reason: a.id);
      expect(a.displayName.endsWith(' ${a.kind!.suffix}'), isTrue,
          reason: '${a.displayName} suffix matches ${a.kind}');
      expect(a.status, WiringStatus.wired);
      expect(a.label, a.displayName);
    }
    expect(AvenueKind.ave.meaning, 'primary content');
    expect(AvenueKind.blvd.meaning, 'social / gathering');
    expect(AvenueKind.lane.meaning, 'specialized / narrow');
    // Back-compat: every legacy placeholder maps to the avenue at its slot.
    expect(AvenueTable.legacyIds.length, 11);
    AvenueTable.legacyIds.forEach((legacy, id) {
      final n = int.parse(legacy.substring('avenue_'.length));
      expect(t.byId(id).index, n - 1);
    });
    final old = PlazaAddress.parse('L0/avenue_04/R1/right');
    expect(PlazaLayout.s3.contains(old), isFalse,
        reason: 'parse never repairs');
    expect(old.migrateLegacy().canonical, 'L0/market/R1/right');
    expect(PlazaLayout.s3.contains(old.migrateLegacy()), isTrue);
    expect(Frontage.arcade.address.migrateLegacy(), Frontage.arcade.address);
    // The old 4-argument constructor still compiles and works.
    const legacyAvenue = Avenue('x', 'X', 0, WiringStatus.notWiredYet);
    expect(legacyAvenue.kind, isNull);
    expect(legacyAvenue.label, notWiredYet);
  });

  test('11. Arcade lands at L0/games/R1: north, ring-1 band, left = west', () {
    final a = Frontage.arcade.address;
    expect(a.canonical, 'L0/games/R1/left');
    final p = g.positionOf(a);
    expect(g.bearingDeg(0), 0, reason: 'Games runs due north');
    expect(p.y, closeTo(g.ringMidRadius(1), 1e-9));
    expect(p.x, closeTo(-g.storefrontOffset, 1e-9), reason: 'left of north');
    final rho = p.y;
    expect(rho, greaterThan(g.ringInnerRadius(1)));
    expect(rho, lessThan(g.ringOuterRadius(1)));
    for (final layout in layouts.values) {
      final zs = g.zones(layout);
      final spot = zs.singleWhere((z) => z.id == 'L0/games/R1/left');
      expect(spot.kind, ZoneKind.storefront);
      expect(spot.address, a);
      expect(spot.center, p);
      final portals = zs.where((z) => z.kind == ZoneKind.portal).toList();
      expect(portals.map((z) => z.id).toSet(),
          {'portal/plaza_brawler', 'portal/nine_by_nine'});
      for (final z in portals) {
        final c = z.shape as CircleShape;
        expect(z.address, a);
        expect(c.center.distanceTo(p) + c.radius,
            lessThanOrEqualTo(g.storefrontRadius + 1e-9),
            reason: 'cabinet inside the Arcade spot');
      }
    }
  });

  test('12. avenues radiate from the seed and never cross', () {
    for (var i = 0; i < 12; i++) {
      expect(g.bearingDeg(i), closeTo(i * 30.0, 1e-9));
    }
    expect(g.bearingDeg(1), 30, reason: 'clockwise: Social Blvd north-east');
    expect(g.bearingDeg(3), 90, reason: 'Market Ave due east');
    // Centre lines are rays from the origin; two distinct rays meet only
    // at the origin.
    for (var i = 0; i < 12; i++) {
      for (var j = i + 1; j < 12; j++) {
        final a = g.heading(i), b = g.heading(j);
        final cross = a.x * b.y - a.y * b.x;
        final dot = a.x * b.x + a.y * b.y;
        expect(cross.abs() > 1e-9 || dot < 0, isTrue,
            reason: 'avenues $i and $j are not the same ray');
      }
    }
    for (final e in layouts.entries) {
      final zs = g.zones(e.value);
      for (var l = 0; l < e.value.levelCount; l++) {
        final avs =
            zs.where((z) => z.level == l && z.kind == ZoneKind.avenue).toList();
        expect(avs.length, 12);
        for (var i = 0; i < avs.length; i++) {
          for (var j = i + 1; j < avs.length; j++) {
            expect(
                convexPolygonsOverlap((avs[i].shape as PolygonShape).points,
                    (avs[j].shape as PolygonShape).points),
                isFalse,
                reason: '${e.key}: ${avs[i].id} vs ${avs[j].id}');
          }
        }
      }
      expect(g.lawViolations(e.value), isEmpty, reason: e.key);
    }
    // The checker itself catches a crossing: a fat-avenue geometry fails.
    const fat = PlazaGeometry(avenueWidth: 6);
    expect(fat.lawViolations(PlazaLayout.s3).any((v) => v.contains('crosses')),
        isTrue);
  });

  test('13. the seed is untouched', () {
    for (final e in layouts.entries) {
      final zs = g.zones(e.value);
      for (final z in zs) {
        switch (z.kind) {
          case ZoneKind.seed:
          case ZoneKind.desk:
          case ZoneKind.board:
          case ZoneKind.visitorZone:
            expect(z.center, PlazaPoint.origin);
          case ZoneKind.deskSector:
            for (final p in (z.shape as PolygonShape).points) {
              expect(p.distanceFromSeed,
                  lessThanOrEqualTo(g.seedDeskRadius + 1e-9));
            }
          case ZoneKind.ring:
            final c = z.shape as CircleShape;
            expect(c.innerRadius, greaterThanOrEqualTo(g.seedClearRadius));
          case ZoneKind.avenue:
            for (final p in (z.shape as PolygonShape).points) {
              expect(p.distanceFromSeed,
                  greaterThanOrEqualTo(g.seedClearRadius - 1e-9),
                  reason: '${e.key}: ${z.id}');
            }
          case ZoneKind.storefront:
          case ZoneKind.portal:
            final c = z.shape as CircleShape;
            expect(c.center.distanceFromSeed - c.radius,
                greaterThan(g.seedClearRadius),
                reason: '${e.key}: ${z.id}');
        }
      }
      final seeds = zs.where((z) => z.kind == ZoneKind.seed).toList();
      expect(seeds.length, e.value.levelCount);
      expect(
          zs.where((z) => z.kind == ZoneKind.desk).length, e.value.levelCount);
      expect(zs.where((z) => z.kind == ZoneKind.board).single.level, 0);
    }
    expect(g.seedDeskRadius, lessThan(g.seedClearRadius));
    const intrusive = PlazaGeometry(seedClearRadius: 2);
    expect(
        intrusive
            .lawViolations(PlazaLayout.s3)
            .any((v) => v.contains('crosses') || v.contains('seed')),
        isTrue,
        reason: 'a tiny seed rim makes avenues collide at the centre');
  });

  test('14. zones: ids unique, every address has one spot, JSON is ints', () {
    for (final e in layouts.entries) {
      final layout = e.value;
      final zs = g.zones(layout);
      expect(zs.map((z) => z.id).toSet().length, zs.length, reason: e.key);
      final spots = zs.where((z) => z.kind == ZoneKind.storefront).toList();
      expect(spots.length, layout.allAddresses().length);
      for (final a in layout.allAddresses()) {
        final s = spots.singleWhere((z) => z.address == a);
        expect(s.id, a.canonical);
        expect(PlazaAddress.parse(s.id), a, reason: 'round-trip via zone id');
        // The spot is on its own avenue's side and in its own ring band.
        final idx = layout.avenues.byId(a.avenue).index;
        final h = g.heading(idx), n = g.leftNormal(idx);
        final c = s.center;
        final along = c.x * h.x + c.y * h.y;
        final side = c.x * n.x + c.y * n.y;
        expect(along, closeTo(g.ringMidRadius(a.ring), 1e-9));
        expect(side.sign, a.side == PlazaSide.left ? 1 : -1);
        expect(g.levelZ(a.level), a.level * g.levelHeight);
      }
      expect(zs.where((z) => z.kind == ZoneKind.ring).length,
          layout.levelCount * layout.ringCount);
      for (final z in zs) {
        final json = canonicalJson(z.toJson());
        expect(json.contains('.'), isFalse,
            reason: 'no floats in canonical JSON: ${z.id}');
        expect(canonicalJson(z.toJson()), json, reason: 'stable bytes');
      }
    }
    // Ring bands tile outward with no gap.
    for (var r = 2; r <= 8; r++) {
      expect(g.ringInnerRadius(r), g.ringOuterRadius(r - 1));
    }
    // P0 frame measurements (px / 10): rings at 19, 27, 35. Ring 1 now
    // starts at the ruled 2x plaza circle (8.0).
    expect(g.ringInnerRadius(1), 8.0);
    expect([1, 2, 3].map(g.ringOuterRadius).toList(), [19.0, 27.0, 35.0]);
    expect(() => g.ringOuterRadius(0), throwsArgumentError);
    expect(() => g.bearingDeg(12), throwsArgumentError);
    expect(() => g.levelZ(-1), throwsArgumentError);
    expect(
        g
            .positionOf(PlazaAddress.parse('L0/avenue_02/R1/left'))
            .distanceTo(g.positionOf(PlazaAddress.parse('L0/social/R1/left'))),
        0,
        reason: 'legacy ids land on the same spot');
  });

  test('15. purity still holds with geometry: only dart:core/math/convert', () {
    final allowed =
        RegExp(r'''^import\s+['"](dart:math|dart:convert|[a-z_]+\.dart)['"]''');
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      for (final line in f.readAsLinesSync()) {
        if (line.startsWith('import ')) {
          expect(allowed.hasMatch(line), isTrue, reason: '${f.path}: $line');
        }
      }
    }
  });

  test(
      '16. Nov 22 seed layout: 2x circle, visitor zone, 3 sectors, rim arrival',
      () {
    // Plaza circle = 2 x desk circle.
    expect(g.plazaCircleRadius, 2 * g.seedDeskRadius);
    expect(PlazaGeometry.plazaToDeskRatio, 2);
    const wrong = PlazaGeometry(seedClearRadius: 8.6);
    expect(wrong.lawViolations(PlazaLayout.s3),
        contains('plaza circle is not 2x the desk circle'));

    for (final e in layouts.entries) {
      final zs = g.zones(e.value);
      // One visitor zone per level: desk circle to plaza circle, 360 degrees.
      final vz = zs.where((z) => z.kind == ZoneKind.visitorZone).toList();
      expect(vz.length, e.value.levelCount, reason: e.key);
      for (final z in vz) {
        final c = z.shape as CircleShape;
        expect(c.innerRadius, g.seedDeskRadius);
        expect(c.radius, g.plazaCircleRadius);
      }
      // Three desk sectors per level, one per role.
      final ds = zs.where((z) => z.kind == ZoneKind.deskSector).toList();
      expect(ds.length, 3 * e.value.levelCount, reason: e.key);
      expect(ds.where((z) => z.level == 0).map((z) => z.id).toList(),
          ['L0/desk/info', 'L0/desk/userStats', 'L0/desk/connections']);
      for (final z in zs) {
        final json = canonicalJson(z.toJson());
        expect(json.contains('.'), isFalse, reason: z.id);
      }
    }

    // Each NPC owns 120 degrees; together they cover the desk once.
    final secs = g.deskSectors;
    expect(secs.map((s) => s.role.label).toList(),
        ['Info', 'User Stats', 'Connections']);
    for (var b = 0.0; b < 360; b += 1) {
      expect(secs.where((s) => s.contains(b)).length, 1, reason: 'bearing $b');
    }
    // Provisional orientation: Info faces up Games Ave (north).
    expect(secs.first.facingDeg, 0);
    expect(g.deskSectorAt(0).role, DeskRole.info);
    expect(g.deskSectorAt(120).role, DeskRole.userStats);
    expect(g.deskSectorAt(240).role, DeskRole.connections);
    // A different orientation still keeps the law.
    const turned = PlazaGeometry(deskFirstSectorStartDeg: 15);
    expect(turned.lawViolations(PlazaLayout.s3), isEmpty);

    // Arrival: on the rim, facing the desk.
    final a = g.arrival;
    expect(a.position.distanceFromSeed, closeTo(g.plazaCircleRadius, 1e-9));
    expect(a.position.y, closeTo(-g.plazaCircleRadius, 1e-9),
        reason: 'provisional: south rim');
    expect(a.facingDeg, 0, reason: 'facing north, at the desk');
    for (final bearing in [0.0, 47.0, 200.0, 333.0]) {
      final other = PlazaGeometry(arrivalBearingDeg: bearing);
      expect(other.lawViolations(PlazaLayout.s3), isEmpty,
          reason: 'arrival at $bearing still faces the desk');
    }
  });

  test('17. Level 0 never rotates; upper levels may', () {
    final l0 = Frontage(
        address: PlazaAddress.parse('L0/market/R1/right'),
        kind: FrontageKind.shop,
        variants: ['a', 'b', 'c', 'd', 'e']);
    final l1 = Frontage(
        address: PlazaAddress.parse('L1/market/R1/right'),
        kind: FrontageKind.shop,
        variants: ['a', 'b', 'c', 'd', 'e']);
    expect(l0.rotates, isFalse);
    expect(l1.rotates, isTrue);
    expect(Frontage.arcade.rotates, isFalse);
    final picks = <String>{};
    final upper = <String>{};
    for (var seed = 0; seed < 50; seed++) {
      picks.add(Visit.pick(seed, l0));
      upper.add(Visit.pick(seed, l1));
    }
    expect(picks, {'a'});
    expect(upper.length, greaterThan(1));
  });

  test('18. Ring 1 storefronts clear each other with room to spare', () {
    final layout = PlazaLayout.p0Frame;
    final spots = g
        .zones(layout)
        .where((z) => z.kind == ZoneKind.storefront && z.level == 0)
        .toList();
    var closest = double.infinity;
    for (var i = 0; i < spots.length; i++) {
      for (var j = i + 1; j < spots.length; j++) {
        final a = spots[i].shape as CircleShape;
        final b = spots[j].shape as CircleShape;
        closest = closest < a.center.distanceTo(b.center) - a.radius - b.radius
            ? closest
            : a.center.distanceTo(b.center) - a.radius - b.radius;
      }
    }
    expect(closest, greaterThan(0.3));
  });
}
