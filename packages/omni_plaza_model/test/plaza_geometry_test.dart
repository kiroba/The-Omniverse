import 'dart:io';
import 'dart:math' as math;

import 'package:omni_plaza_model/omni_plaza_model.dart';
import 'package:test/test.dart';

bool _polysOverlap(List<PlazaPoint> a, List<PlazaPoint> b) {
  // Separating-axis test for convex polygons; touching counts as overlap.
  for (final poly in [a, b]) {
    for (var i = 0; i < poly.length; i++) {
      final p = poly[i];
      final q = poly[(i + 1) % poly.length];
      final ax = -(q.y - p.y);
      final ay = q.x - p.x;
      double lo(List<PlazaPoint> s) =>
          s.map((v) => v.x * ax + v.y * ay).reduce(math.min);
      double hi(List<PlazaPoint> s) =>
          s.map((v) => v.x * ax + v.y * ay).reduce(math.max);
      if (hi(a) < lo(b) || hi(b) < lo(a)) return false;
    }
  }
  return true;
}

void main() {
  final layout = PlazaLayout(levelCount: 2, ringCount: 5);

  test('avenue names and order, ids stable, legacy ids map to new ids', () {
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
    expect(t.avenues.first.id, 'games');
    expect(AvenueTable.legacyIds.length, 11);
    for (final e in AvenueTable.legacyIds.entries) {
      expect(t.has(e.value), isTrue);
      expect(t.has(e.key), isFalse);
    }
  });

  test('the Arcade sits at L0/games/R1 and its spot is a portal', () {
    expect(Frontage.arcade.address.canonical, startsWith('L0/games/R1/'));
    final zones = PlazaGeometry.zones(layout);
    final portal = zones.where((z) => z.kind == ZoneKind.portal).toList();
    expect(portal.length, 1);
    expect(portal.single.address, Frontage.arcade.address);
  });

  test('Games points north; avenue points sit on their radius', () {
    final p = PlazaGeometry.onAvenue(0, 10);
    expect(p.x.abs() < 1e-9, isTrue);
    expect((p.y - 10).abs() < 1e-9, isTrue);
    for (var i = 0; i < 12; i++) {
      final q = PlazaGeometry.onAvenue(i, 10);
      expect((q.distanceFromSeed - 10).abs() < 1e-9, isTrue);
    }
  });

  test('avenues radiate from the seed and never cross', () {
    final avenues = PlazaGeometry.zones(layout)
        .where((z) => z.kind == ZoneKind.avenue)
        .map((z) => (z.shape as PolygonShape).points)
        .toList();
    expect(avenues.length, 12);
    for (var i = 0; i < avenues.length; i++) {
      for (var j = i + 1; j < avenues.length; j++) {
        expect(_polysOverlap(avenues[i], avenues[j]), isFalse,
            reason: 'avenues $i and $j');
      }
    }
  });

  test('the seed is untouched: nothing but seed, desk, board inside it', () {
    final zones = PlazaGeometry.zones(layout);
    expect(PlazaGeometry.plazaRadius, 2 * PlazaGeometry.deskRadius);
    for (final z in zones) {
      if (z.kind == ZoneKind.seed ||
          z.kind == ZoneKind.desk ||
          z.kind == ZoneKind.board) {
        continue;
      }
      final s = z.shape;
      if (s is PolygonShape) {
        for (final p in s.points) {
          expect(p.distanceFromSeed >= PlazaGeometry.plazaRadius, isTrue,
              reason: z.id);
        }
      } else if (s is CircleShape) {
        expect(
            s.center.distanceFromSeed - s.radius >= PlazaGeometry.plazaRadius,
            isTrue,
            reason: z.id);
      } else if (s is AnnulusShape) {
        expect(s.innerRadius >= PlazaGeometry.plazaRadius, isTrue,
            reason: z.id);
      }
    }
  });

  test('spots: one per address, unique ids, none overlap each other', () {
    final zones = PlazaGeometry.zones(layout);
    final spots = zones
        .where(
            (z) => z.kind == ZoneKind.storefront || z.kind == ZoneKind.portal)
        .toList();
    expect(spots.length, layout.allAddresses().length);
    expect(zones.map((z) => z.id).toSet().length, zones.length);
    final level0 = spots.where((z) => z.address!.level == 0).toList();
    for (var i = 0; i < level0.length; i++) {
      final a = level0[i].shape as CircleShape;
      for (var j = i + 1; j < level0.length; j++) {
        final b = level0[j].shape as CircleShape;
        final d = math.sqrt(math.pow(a.center.x - b.center.x, 2) +
            math.pow(a.center.y - b.center.y, 2));
        expect(d >= a.radius + b.radius, isTrue,
            reason: '${level0[i].id} vs ${level0[j].id}');
      }
    }
  });

  test('position is the same on every level; left and right mirror', () {
    for (final addr in layout.allAddresses()) {
      if (addr.level != 1) continue;
      final l0 = PlazaAddress(
          level: 0, avenue: addr.avenue, ring: addr.ring, side: addr.side);
      expect(PlazaGeometry.positionOf(layout, addr),
          PlazaGeometry.positionOf(layout, l0));
    }
    final left =
        PlazaGeometry.position(avenueIndex: 0, ring: 1, side: PlazaSide.left);
    final right =
        PlazaGeometry.position(avenueIndex: 0, ring: 1, side: PlazaSide.right);
    expect(left.y, right.y);
    expect(left.x, -right.x);
    expect(left.x, -PlazaGeometry.sideOffset);
  });

  test('addresses still round-trip with the new ids', () {
    for (final a in layout.allAddresses()) {
      expect(PlazaAddress.parse(a.canonical), a);
    }
  });

  test('zones serialize to plain JSON-ready maps', () {
    final j = PlazaGeometry.zones(PlazaLayout.s3).map((z) => z.toJson());
    expect(j.first['id'], 'seed');
    expect(j.every((m) => m['shape'] is Map), isTrue);
  });

  test('purity: no Flutter or dart:ui imports, no runtime dependencies', () {
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      expect(src.contains('package:flutter'), isFalse, reason: f.path);
      expect(src.contains('dart:ui'), isFalse, reason: f.path);
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
        pubspec.contains(RegExp(r'^dependencies:', multiLine: true)), isFalse);
  });
}
