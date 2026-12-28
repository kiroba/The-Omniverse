import 'dart:math' as math;

import 'address.dart';
import 'avenue_table.dart';
import 'frontage.dart';
import 'plaza_layout.dart';
import 'portal.dart';

// Plaza geometry as pure data: where an address sits, and the zones a
// renderer may draw later. Nothing here renders, moves or tracks anyone.
//
// Frame of reference: the seed is the origin. +y is north, +x is east,
// units are "plaza units" (PU). Levels stack on z.
//
// Proportions come from the P0 top-down frame ("Plaza P0 mock - 02 Top-down
// 12 avenues.png", Dec 21, 2026), measured in frame pixels and divided by
// 10. That frame labels itself "layout mock only, not canon".
//
// Dec 28, 2026: the Nov 22 exact-layout record
// ("omni-plaza-exact-layout-2026-11-22.md") is now applied. What it RULED
// is marked RULED below: the plaza circle is 2x the desk circle, the
// visitor zone is the ring between them (all 360 degrees), the 3 desk NPCs
// each own a fixed 120-degree sector facing outward (Info, User Stats,
// Connections), and arrival is on the plaza circle's rim, facing the desk.
// Everything else stays PROVISIONAL, for Kiro's visual verdict.

/// A point on the plan, in plaza units.
class PlazaPoint {
  final double x;
  final double y;
  const PlazaPoint(this.x, this.y);

  static const PlazaPoint origin = PlazaPoint(0, 0);

  double get distanceFromSeed => math.sqrt(x * x + y * y);

  double distanceTo(PlazaPoint o) {
    final dx = x - o.x, dy = y - o.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Integer milli-units, so canonical JSON stays float-free.
  List<int> toJson() => [_milli(x), _milli(y)];

  @override
  bool operator ==(Object other) =>
      other is PlazaPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => '(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)})';
}

int _milli(double v) => (v * 1000).round();

/// Axis-aligned bounds of a zone.
class PlazaBounds {
  final double minX, minY, maxX, maxY;
  const PlazaBounds(this.minX, this.minY, this.maxX, this.maxY);

  factory PlazaBounds.ofPoints(Iterable<PlazaPoint> pts) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
    return PlazaBounds(minX, minY, maxX, maxY);
  }

  List<int> toJson() =>
      [_milli(minX), _milli(minY), _milli(maxX), _milli(maxY)];
}

/// A zone's footprint: a circle (optionally with a hole: a ring band) or a
/// convex polygon.
sealed class ZoneShape {
  const ZoneShape();
  PlazaPoint get center;
  PlazaBounds get bounds;
  Map<String, Object> toJson();
}

class CircleShape extends ZoneShape {
  @override
  final PlazaPoint center;
  final double radius;

  /// 0 for a disc; > 0 for an annulus (a ring band).
  final double innerRadius;

  const CircleShape(this.center, this.radius, {this.innerRadius = 0});

  @override
  PlazaBounds get bounds => PlazaBounds(center.x - radius, center.y - radius,
      center.x + radius, center.y + radius);

  @override
  Map<String, Object> toJson() => {
        'type': 'circle',
        'c': center.toJson(),
        'r': _milli(radius),
        if (innerRadius > 0) 'ri': _milli(innerRadius),
      };
}

class PolygonShape extends ZoneShape {
  /// Vertices, counter-clockwise, convex.
  final List<PlazaPoint> points;
  PolygonShape(List<PlazaPoint> points) : points = List.unmodifiable(points) {
    if (this.points.length < 3) {
      throw ArgumentError('A polygon needs at least 3 points');
    }
  }

  @override
  PlazaPoint get center {
    var x = 0.0, y = 0.0;
    for (final p in points) {
      x += p.x;
      y += p.y;
    }
    return PlazaPoint(x / points.length, y / points.length);
  }

  @override
  PlazaBounds get bounds => PlazaBounds.ofPoints(points);

  @override
  Map<String, Object> toJson() => {
        'type': 'polygon',
        'pts': [for (final p in points) p.toJson()],
      };
}

enum ZoneKind {
  /// The seed at the centre. Nothing else may enter it.
  seed,

  /// The service-desk column, one per level, over the seed.
  desk,

  /// The board floating above the desk (L0).
  board,

  /// An avenue's clear walkway, from the seed rim out to the last ring.
  avenue,

  /// A ring band, measured out from the seed.
  ring,

  /// A storefront spot beside an avenue walkway, at one address.
  storefront,

  /// A portal spot inside a storefront (e.g. an Arcade cabinet).
  portal,

  /// The visitor zone: the ring between the desk circle and the plaza
  /// circle, all 360 degrees. RULED Nov 22, 2026.
  visitorZone,

  /// One desk NPC's third of the desk circle (120 degrees). RULED Nov 22,
  /// 2026. Which way the first sector points is PROVISIONAL.
  deskSector,
}

/// The 3 desk NPC roles, one per sector. RULED Nov 22, 2026 (Kiro).
enum DeskRole {
  info('Info'),
  userStats('User Stats'),
  connections('Connections');

  final String label;
  const DeskRole(this.label);
}

/// One desk NPC's sector: [startDeg] to [startDeg] + 120, clockwise from
/// north. The NPC faces outward along [facingDeg], the sector's middle.
class DeskSector {
  final DeskRole role;
  final double startDeg;
  const DeskSector(this.role, this.startDeg);

  static const double spanDeg = 120;

  double get endDeg => (startDeg + spanDeg) % 360;
  double get facingDeg => (startDeg + spanDeg / 2) % 360;

  /// True when [bearingDeg] falls in this sector (start inclusive).
  bool contains(double bearingDeg) {
    final d = (bearingDeg - startDeg) % 360;
    return d >= 0 && d < spanDeg;
  }
}

/// Where a visitor lands: on the plaza circle's rim, facing the desk.
/// RULED Nov 22, 2026. Which point on the rim is PROVISIONAL.
class PlazaArrival {
  final PlazaPoint position;

  /// Degrees clockwise from north. Always points at the seed.
  final double facingDeg;
  const PlazaArrival(this.position, this.facingDeg);
}

/// One generated zone. [level] is always set; [avenue], [ring] and
/// [address] are set when the zone has them.
class PlazaZone {
  final String id;
  final ZoneKind kind;
  final int level;
  final String? avenue;
  final int? ring;
  final PlazaAddress? address;
  final ZoneShape shape;

  const PlazaZone({
    required this.id,
    required this.kind,
    required this.level,
    required this.shape,
    this.avenue,
    this.ring,
    this.address,
  });

  PlazaPoint get center => shape.center;
  PlazaBounds get bounds => shape.bounds;

  /// Canonical-JSON-ready map (ints only).
  Map<String, Object> toJson() => {
        'id': id,
        'kind': kind.name,
        'level': level,
        if (avenue != null) 'avenue': avenue!,
        if (ring != null) 'ring': ring!,
        if (address != null) 'address': address!.canonical,
        'shape': shape.toJson(),
        'bounds': bounds.toJson(),
      };
}

/// The constants and formulas. Every value is PROVISIONAL (see top of file).
class PlazaGeometry {
  /// Seed desk disc radius. PROVISIONAL (P0 frame: 40 px).
  final double seedDeskRadius;

  /// Radius of the seed's keep-clear disc: the plaza circle (desk + the
  /// visitor zone around it). Avenues start here; nothing generated enters
  /// it. RULED Nov 22, 2026: 2 x the desk circle, so 8.0 with the
  /// provisional desk (was 8.6 off the P0 frame, 2.15 x).
  final double seedClearRadius;

  /// Outer radius of Ring 1. PROVISIONAL (P0 frame: 190 px).
  final double ring1OuterRadius;

  /// Width of each further ring band. PROVISIONAL (P0 frame: 270 - 190 =
  /// 350 - 270 = 80 px; beyond Ring 3 the frame shows nothing, so the
  /// same spacing is extrapolated, INFERRED).
  final double ringSpacing;

  /// Clear walkway width of every avenue. PROVISIONAL (P0 frame: 34 px).
  final double avenueWidth;

  /// Bearing of avenue index 0 (Games), degrees clockwise from north.
  /// PROVISIONAL (P0 frame draws Games Avenue straight up, N arrow up).
  final double firstAvenueBearingDeg;

  /// Storefront spot radius. PROVISIONAL, invented: the P0 frame draws no
  /// storefront footprints ("storefronts line the sides"). 0.8 since Dec 28
  /// (was 0.9): with the ruled 2x plaza circle, 0.9 made Ring 1 neighbours
  /// across a bisector overlap. 0.8 leaves them about 0.37 apart.
  final double storefrontRadius;

  /// Gap between the walkway edge and a storefront spot. PROVISIONAL,
  /// invented.
  final double storefrontGap;

  /// Portal spot radius inside a storefront. PROVISIONAL, invented.
  final double portalRadius;

  /// Height between levels (z only; x/y identical on every level).
  /// PROVISIONAL, invented: the P0 frame shows the column stacked but no
  /// height.
  final double levelHeight;

  /// Height of the board above its level's floor. PROVISIONAL, invented.
  final double boardElevation;

  /// Where the Info sector starts, degrees clockwise from north. The 120
  /// degree thirds are RULED; their orientation is PROVISIONAL: -60 puts
  /// Info facing straight up Games Ave (north), then User Stats facing
  /// south-east and Connections south-west.
  final double deskFirstSectorStartDeg;

  /// Which point of the rim a visitor lands on, degrees clockwise from
  /// north. Landing on the rim facing the desk is RULED; the bearing is
  /// PROVISIONAL: 180 (south rim, facing north) puts the desk, its staff,
  /// the board above it and Games Ave beyond in one first frame.
  final double arrivalBearingDeg;

  const PlazaGeometry({
    this.seedDeskRadius = 4.0,
    this.seedClearRadius = 8.0,
    this.ring1OuterRadius = 19.0,
    this.ringSpacing = 8.0,
    this.avenueWidth = 3.4,
    this.firstAvenueBearingDeg = 0,
    this.storefrontRadius = 0.8,
    this.storefrontGap = 0.1,
    this.portalRadius = 0.3,
    this.levelHeight = 6.0,
    this.boardElevation = 3.0,
    this.deskFirstSectorStartDeg = -60,
    this.arrivalBearingDeg = 180,
  });

  /// RULED Nov 22, 2026: plaza circle radius = 2 x desk circle radius.
  static const double plazaToDeskRatio = 2;

  /// The plaza circle: the seed's keep-clear disc.
  double get plazaCircleRadius => seedClearRadius;

  /// The 3 desk sectors, in role order (Info, User Stats, Connections),
  /// clockwise. Same desk, same NPCs, on every level.
  List<DeskSector> get deskSectors => [
        for (final r in DeskRole.values)
          DeskSector(r,
              (deskFirstSectorStartDeg + r.index * DeskSector.spanDeg) % 360),
      ];

  /// The desk NPC whose sector holds [bearingDeg].
  DeskSector deskSectorAt(double bearingDeg) =>
      deskSectors.firstWhere((s) => s.contains(bearingDeg % 360));

  /// Where a visitor lands: on the rim at [arrivalBearingDeg], facing the
  /// seed.
  PlazaArrival get arrival {
    final t = arrivalBearingDeg * math.pi / 180;
    final r = plazaCircleRadius;
    return PlazaArrival(PlazaPoint(r * math.sin(t), r * math.cos(t)),
        (arrivalBearingDeg + 180) % 360);
  }

  /// A desk sector as a convex polygon: the seed, then points along the
  /// desk arc (clockwise bearings, listed counter-clockwise).
  PolygonShape deskSectorShape(DeskSector s, {int arcSteps = 8}) {
    final pts = <PlazaPoint>[PlazaPoint.origin];
    for (var k = arcSteps; k >= 0; k--) {
      final b =
          (s.startDeg + DeskSector.spanDeg * k / arcSteps) * math.pi / 180;
      pts.add(PlazaPoint(
          seedDeskRadius * math.sin(b), seedDeskRadius * math.cos(b)));
    }
    return PolygonShape(pts);
  }

  /// The provisional P0-frame proportions. NOT RULED.
  static const PlazaGeometry p0 = PlazaGeometry();

  /// Degrees between neighbouring avenues: 360 / 12.
  static const double avenueStepDeg = 360.0 / AvenueTable.avenueCount;

  /// Bearing (degrees clockwise from north) of avenue [index], 0..11.
  /// Clockwise order follows the P0 frame (Avenue 02 to the north-east).
  double bearingDeg(int index) {
    if (index < 0 || index >= AvenueTable.avenueCount) {
      throw ArgumentError.value(index, 'index', 'must be 0..11');
    }
    return (firstAvenueBearingDeg + index * avenueStepDeg) % 360;
  }

  /// Unit vector pointing outward along avenue [index].
  PlazaPoint heading(int index) {
    final t = bearingDeg(index) * math.pi / 180;
    return PlazaPoint(math.sin(t), math.cos(t));
  }

  /// Unit vector to the LEFT of someone walking outward along avenue
  /// [index] (the heading turned 90 degrees counter-clockwise).
  PlazaPoint leftNormal(int index) {
    final h = heading(index);
    return PlazaPoint(-h.y, h.x);
  }

  /// Inner radius of ring [ring] (>= 1). Ring 1 starts at the seed rim.
  double ringInnerRadius(int ring) {
    _checkRing(ring);
    return ring == 1 ? seedClearRadius : ringOuterRadius(ring - 1);
  }

  /// Outer radius of ring [ring] (>= 1).
  double ringOuterRadius(int ring) {
    _checkRing(ring);
    return ring1OuterRadius + (ring - 1) * ringSpacing;
  }

  /// Distance from the seed of a storefront at ring [ring]: the middle of
  /// the ring band.
  double ringMidRadius(int ring) =>
      (ringInnerRadius(ring) + ringOuterRadius(ring)) / 2;

  /// Sideways distance from an avenue's centre line to a storefront spot.
  double get storefrontOffset =>
      avenueWidth / 2 + storefrontGap + storefrontRadius;

  /// THE FORMULA. Address -> plan position (x, y):
  ///   b = bearing(avenue index)            (clockwise from north)
  ///   h = (sin b, cos b)                    (outward)
  ///   n = (-cos b, sin b)                   (left of outward)
  ///   rho = middle of ring band
  ///   d = avenueWidth/2 + gap + storefrontRadius
  ///   p = rho * h + (side == left ? +d : -d) * n
  /// Level does not move x/y; it only sets z ([levelZ]).
  PlazaPoint positionOf(PlazaAddress a, {AvenueTable? avenues}) {
    if (a.level < 0) throw ArgumentError.value(a.level, 'level');
    final table = avenues ?? AvenueTable.s3;
    final index = table.byIdOrLegacy(a.avenue).index;
    final h = heading(index);
    final n = leftNormal(index);
    final rho = ringMidRadius(a.ring);
    final d = a.side == PlazaSide.left ? storefrontOffset : -storefrontOffset;
    return PlazaPoint(rho * h.x + d * n.x, rho * h.y + d * n.y);
  }

  /// Floor height of a level.
  double levelZ(int level) {
    if (level < 0) throw ArgumentError.value(level, 'level', 'must be >= 0');
    return level * levelHeight;
  }

  /// The avenue's walkway rectangle (CCW), seed rim to [outerRadius].
  PolygonShape avenueWalkway(int index, double outerRadius) {
    final h = heading(index);
    final n = leftNormal(index);
    final w = avenueWidth / 2;
    PlazaPoint at(double r, double s) =>
        PlazaPoint(r * h.x + s * n.x, r * h.y + s * n.y);
    // CCW order: right-inner, right-outer, left-outer, left-inner.
    // Inner edge is pushed out so its corners stay outside the seed disc.
    final inner = math.sqrt(seedClearRadius * seedClearRadius + w * w);
    return PolygonShape(
        [at(inner, -w), at(outerRadius, -w), at(outerRadius, w), at(inner, w)]);
  }

  void _checkRing(int ring) {
    if (ring < 1) throw ArgumentError.value(ring, 'ring', 'must be >= 1');
  }

  /// Every zone for [layout], level by level: seed, desk, board (L0), then
  /// rings, avenues, storefront spots, and portal spots for [portals].
  List<PlazaZone> zones(PlazaLayout layout, {List<PortalRecord>? portals}) {
    final out = <PlazaZone>[];
    final outer = ringOuterRadius(layout.ringCount);
    for (var l = 0; l < layout.levelCount; l++) {
      out.add(PlazaZone(
          id: 'L$l/seed',
          kind: ZoneKind.seed,
          level: l,
          shape: CircleShape(PlazaPoint.origin, seedClearRadius)));
      out.add(PlazaZone(
          id: 'L$l/desk',
          kind: ZoneKind.desk,
          level: l,
          shape: CircleShape(PlazaPoint.origin, seedDeskRadius)));
      out.add(PlazaZone(
          id: 'L$l/visitors',
          kind: ZoneKind.visitorZone,
          level: l,
          shape: CircleShape(PlazaPoint.origin, plazaCircleRadius,
              innerRadius: seedDeskRadius)));
      for (final s in deskSectors) {
        out.add(PlazaZone(
            id: 'L$l/desk/${s.role.name}',
            kind: ZoneKind.deskSector,
            level: l,
            shape: deskSectorShape(s)));
      }
      if (l == 0) {
        out.add(PlazaZone(
            id: 'L0/board',
            kind: ZoneKind.board,
            level: 0,
            shape: CircleShape(PlazaPoint.origin, seedDeskRadius)));
      }
      for (var r = 1; r <= layout.ringCount; r++) {
        out.add(PlazaZone(
            id: 'L$l/R$r',
            kind: ZoneKind.ring,
            level: l,
            ring: r,
            shape: CircleShape(PlazaPoint.origin, ringOuterRadius(r),
                innerRadius: ringInnerRadius(r))));
      }
      for (final av in layout.avenues.forLevel(l)) {
        out.add(PlazaZone(
            id: 'L$l/${av.id}',
            kind: ZoneKind.avenue,
            level: l,
            avenue: av.id,
            shape: avenueWalkway(av.index, outer)));
      }
    }
    for (final a in layout.allAddresses()) {
      out.add(PlazaZone(
          id: a.canonical,
          kind: ZoneKind.storefront,
          level: a.level,
          avenue: a.avenue,
          ring: a.ring,
          address: a,
          shape: CircleShape(
              positionOf(a, avenues: layout.avenues), storefrontRadius)));
    }
    final placed = (portals ?? PortalRecord.s3)
        .where((p) => p.address != null && layout.contains(p.address!))
        .toList();
    final byAddress = <PlazaAddress, List<PortalRecord>>{};
    for (final p in placed) {
      byAddress.putIfAbsent(p.address!, () => []).add(p);
    }
    for (final entry in byAddress.entries) {
      final a = entry.key;
      final list = entry.value;
      final c = positionOf(a, avenues: layout.avenues);
      final h = heading(layout.avenues.byId(a.avenue).index);
      // Cabinets sit in a row along the avenue, inside the storefront spot.
      final spread = storefrontRadius - portalRadius;
      for (var k = 0; k < list.length; k++) {
        final t = list.length == 1 ? 0.0 : -1 + 2 * k / (list.length - 1);
        out.add(PlazaZone(
            id: 'portal/${list[k].id}',
            kind: ZoneKind.portal,
            level: a.level,
            avenue: a.avenue,
            ring: a.ring,
            address: a,
            shape: CircleShape(
                PlazaPoint(c.x + t * spread * h.x, c.y + t * spread * h.y),
                portalRadius)));
      }
    }
    return List.unmodifiable(out);
  }

  /// Checks the Plaza laws on the generated zones. Empty list = all hold.
  ///  1. Every avenue radiates from the seed (its centre line points at the
  ///     origin).
  ///  2. Avenue walkways never overlap one another (centre lines meet only
  ///     at the centre).
  ///  3. The seed is untouched: no avenue, storefront or portal enters the
  ///     seed disc.
  ///  4. Storefront spots never sit on a walkway and never overlap.
  ///  5. The Arcade lands at L0 / games / R1.
  ///  6. The plaza circle is 2x the desk circle (RULED Nov 22).
  ///  7. Three desk sectors of 120 degrees cover the desk once each, in
  ///     the order Info, User Stats, Connections (RULED Nov 22).
  ///  8. Arrival is on the plaza circle's rim, facing the desk (RULED
  ///     Nov 22).
  List<String> lawViolations(PlazaLayout layout) {
    final v = <String>[];
    if ((seedClearRadius - plazaToDeskRatio * seedDeskRadius).abs() > 1e-9) {
      v.add('plaza circle is not 2x the desk circle');
    }
    final secs = deskSectors;
    for (var b = 0; b < 360; b += 5) {
      final n = secs.where((s) => s.contains(b.toDouble())).length;
      if (n != 1) v.add('desk bearing $b is in $n sectors');
    }
    if (secs.map((s) => s.role).toList().join() != DeskRole.values.join()) {
      v.add('desk sectors are out of role order');
    }
    final arr = arrival;
    if ((arr.position.distanceFromSeed - plazaCircleRadius).abs() > 1e-9) {
      v.add('arrival is not on the plaza rim');
    }
    final toSeed =
        (math.atan2(-arr.position.x, -arr.position.y) * 180 / math.pi) % 360;
    final off = ((toSeed - arr.facingDeg + 540) % 360) - 180;
    if (off.abs() > 1e-6) v.add('arrival does not face the desk');
    final zs = zones(layout);
    for (var l = 0; l < layout.levelCount; l++) {
      final avs =
          zs.where((z) => z.level == l && z.kind == ZoneKind.avenue).toList();
      for (final z in avs) {
        final poly = z.shape as PolygonShape;
        final c = z.center;
        final h = heading(layout.avenues.byId(z.avenue!).index);
        final cross = c.x * h.y - c.y * h.x;
        if (cross.abs() > 1e-9) v.add('${z.id} does not radiate from the seed');
        for (final p in poly.points) {
          if (p.distanceFromSeed < seedClearRadius - 1e-9) {
            v.add('${z.id} enters the seed');
          }
        }
      }
      for (var i = 0; i < avs.length; i++) {
        for (var j = i + 1; j < avs.length; j++) {
          if (convexPolygonsOverlap((avs[i].shape as PolygonShape).points,
              (avs[j].shape as PolygonShape).points)) {
            v.add('${avs[i].id} crosses ${avs[j].id}');
          }
        }
      }
      final spots = zs
          .where((z) =>
              z.level == l &&
              (z.kind == ZoneKind.storefront || z.kind == ZoneKind.portal))
          .toList();
      for (final s in spots) {
        final c = s.shape as CircleShape;
        if (c.center.distanceFromSeed - c.radius < seedClearRadius) {
          v.add('${s.id} enters the seed');
        }
        for (final a in avs) {
          if (circleOverlapsConvexPolygon(
              c.center, c.radius, (a.shape as PolygonShape).points)) {
            v.add('${s.id} sits on ${a.id}');
          }
        }
      }
      final fronts = spots.where((z) => z.kind == ZoneKind.storefront).toList();
      for (var i = 0; i < fronts.length; i++) {
        for (var j = i + 1; j < fronts.length; j++) {
          final a = fronts[i].shape as CircleShape;
          final b = fronts[j].shape as CircleShape;
          if (a.center.distanceTo(b.center) < a.radius + b.radius) {
            v.add('${fronts[i].id} overlaps ${fronts[j].id}');
          }
        }
      }
    }
    final arcade = Frontage.arcade.address;
    if (arcade.level != 0 ||
        arcade.avenue != AvenueTable.gamesId ||
        arcade.ring != 1 ||
        !layout.contains(arcade)) {
      v.add('Arcade is not at L0/games/R1');
    }
    return v;
  }
}

/// Separating-axis test for two convex polygons (touching edges count as
/// no overlap).
bool convexPolygonsOverlap(List<PlazaPoint> a, List<PlazaPoint> b) {
  for (final poly in [a, b]) {
    for (var i = 0; i < poly.length; i++) {
      final p = poly[i], q = poly[(i + 1) % poly.length];
      final ax = -(q.y - p.y), ay = q.x - p.x;
      var minA = double.infinity, maxA = -double.infinity;
      var minB = double.infinity, maxB = -double.infinity;
      for (final s in a) {
        final d = s.x * ax + s.y * ay;
        minA = math.min(minA, d);
        maxA = math.max(maxA, d);
      }
      for (final s in b) {
        final d = s.x * ax + s.y * ay;
        minB = math.min(minB, d);
        maxB = math.max(maxB, d);
      }
      if (maxA <= minB + 1e-9 || maxB <= minA + 1e-9) return false;
    }
  }
  return true;
}

/// True when a disc overlaps a convex polygon (touching counts as no
/// overlap).
bool circleOverlapsConvexPolygon(
    PlazaPoint c, double r, List<PlazaPoint> poly) {
  var inside = true;
  var best = double.infinity;
  for (var i = 0; i < poly.length; i++) {
    final p = poly[i], q = poly[(i + 1) % poly.length];
    final ex = q.x - p.x, ey = q.y - p.y;
    // CCW polygon: inside is to the left of every edge.
    if (ex * (c.y - p.y) - ey * (c.x - p.x) < 0) inside = false;
    final len2 = ex * ex + ey * ey;
    var t = ((c.x - p.x) * ex + (c.y - p.y) * ey) / len2;
    t = t.clamp(0.0, 1.0);
    final dx = c.x - (p.x + t * ex), dy = c.y - (p.y + t * ey);
    best = math.min(best, math.sqrt(dx * dx + dy * dy));
  }
  return inside || best < r - 1e-9;
}
