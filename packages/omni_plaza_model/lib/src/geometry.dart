import 'dart:math' as math;

import 'address.dart';
import 'frontage.dart';
import 'plaza_layout.dart';

/// A point in Plaza units. x grows east, y grows north, the seed is (0, 0).
class PlazaPoint {
  final double x;
  final double y;
  const PlazaPoint(this.x, this.y);

  double get distanceFromSeed => math.sqrt(x * x + y * y);

  @override
  bool operator ==(Object other) =>
      other is PlazaPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => '($x, $y)';
}

/// Shape of a zone. Data only.
abstract class ZoneShape {
  const ZoneShape();
  String get type;
  Map<String, Object?> toJson();
}

class CircleShape extends ZoneShape {
  final PlazaPoint center;
  final double radius;
  const CircleShape(this.center, this.radius);

  @override
  String get type => 'circle';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'cx': center.x,
        'cy': center.y,
        'r': radius,
      };
}

/// The band between two circles around the seed.
class AnnulusShape extends ZoneShape {
  final double innerRadius;
  final double outerRadius;
  const AnnulusShape(this.innerRadius, this.outerRadius);

  @override
  String get type => 'annulus';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'inner': innerRadius,
        'outer': outerRadius,
      };
}

/// A convex polygon, corners in order.
class PolygonShape extends ZoneShape {
  final List<PlazaPoint> points;
  PolygonShape(List<PlazaPoint> points) : points = List.unmodifiable(points) {
    if (points.length < 3) throw ArgumentError('A polygon needs 3+ points');
  }

  @override
  String get type => 'polygon';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'points': [
          for (final p in points) [p.x, p.y]
        ],
      };
}

enum ZoneKind { seed, desk, board, avenue, ring, storefront, portal }

/// One generated zone: id, kind, optional address, shape.
class PlazaZone {
  final String id;
  final ZoneKind kind;
  final PlazaAddress? address;
  final ZoneShape shape;

  const PlazaZone({
    required this.id,
    required this.kind,
    required this.shape,
    this.address,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        if (address != null) 'address': address!.canonical,
        'shape': shape.toJson(),
      };
}

/// Pure-data Plaza geometry: address -> x/y and the generated zones.
///
/// RULED (Nov 22/24, 2026): the plaza circle's radius is 2 x the desk
/// circle's; Games points north; 12 avenues radiate from the seed and never
/// cross except at the centre; the seed is untouched.
///
/// PROVISIONAL (invented here, for Kiro's visual verdict): the unit scale,
/// [firstRingRadius], [ringSpacing], [sideOffset], [avenueHalfWidth],
/// [storefrontRadius], clockwise avenue order and the left/right sign.
class PlazaGeometry {
  PlazaGeometry._();

  /// PROVISIONAL scale: 1 unit = the desk circle's radius.
  static const double deskRadius = 1.0;

  /// RULED ratio: plaza circle radius = 2 x desk circle radius.
  static const double plazaRadius = 2.0 * deskRadius;

  /// PROVISIONAL: distance from the seed to the centre of ring 1.
  static const double firstRingRadius = 8.0;

  /// PROVISIONAL: distance between ring centres.
  static const double ringSpacing = 3.0;

  /// PROVISIONAL: lateral distance from an avenue centreline to a frontage.
  static const double sideOffset = 1.1;

  /// PROVISIONAL: half the width of the kept-clear avenue corridor.
  static const double avenueHalfWidth = 0.4;

  /// PROVISIONAL: radius of a storefront or portal spot.
  static const double storefrontRadius = 0.6;

  static const int avenueCount = 12;

  /// Angle of avenue [index] in radians, clockwise from north. Index 0
  /// (Games) points north (RULED). Clockwise order is PROVISIONAL.
  static double avenueAngle(int index) {
    if (index < 0 || index >= avenueCount) {
      throw ArgumentError.value(index, 'index', 'must be 0..11');
    }
    return index * (2 * math.pi / avenueCount);
  }

  /// Distance from the seed to the centre of [ring].
  static double ringCentreRadius(int ring) {
    if (ring < 1) throw ArgumentError.value(ring, 'ring', 'must be >= 1');
    return firstRingRadius + (ring - 1) * ringSpacing;
  }

  /// Where an avenue centreline point at [radius] sits.
  static PlazaPoint onAvenue(int avenueIndex, double radius) {
    final a = avenueAngle(avenueIndex);
    return PlazaPoint(radius * math.sin(a), radius * math.cos(a));
  }

  /// The address-to-position formula. [avenueIndex] is the avenue's index in
  /// the avenue table. Level does not move x/y: every level shares one plan.
  /// Left/right is read walking outward from the seed (PROVISIONAL).
  static PlazaPoint position({
    required int avenueIndex,
    required int ring,
    required PlazaSide side,
  }) {
    final a = avenueAngle(avenueIndex);
    final r = ringCentreRadius(ring);
    final ux = math.sin(a);
    final uy = math.cos(a);
    // Left of the walking direction is u rotated +90 degrees.
    final sign = side == PlazaSide.left ? 1.0 : -1.0;
    return PlazaPoint(
      r * ux + sign * sideOffset * -uy,
      r * uy + sign * sideOffset * ux,
    );
  }

  /// Position of [address] in [layout].
  static PlazaPoint positionOf(PlazaLayout layout, PlazaAddress address) {
    layout.check(address);
    final index = layout.avenues.byId(address.avenue).index;
    return position(
        avenueIndex: index, ring: address.ring, side: address.side);
  }

  /// Every zone for [layout], in a stable order: seed, desk, board, then
  /// avenues, rings, storefront spots, portal spots. A spot at an address in
  /// [portalAddresses] is a portal spot; the default is the Arcade's.
  static List<PlazaZone> zones(
    PlazaLayout layout, {
    List<PlazaAddress>? portalAddresses,
  }) {
    final portals = portalAddresses ?? [Frontage.arcade.address];
    final outer = ringCentreRadius(layout.ringCount) + ringSpacing / 2;
    final out = <PlazaZone>[
      const PlazaZone(
        id: 'seed',
        kind: ZoneKind.seed,
        shape: CircleShape(PlazaPoint(0, 0), plazaRadius),
      ),
      const PlazaZone(
        id: 'desk',
        kind: ZoneKind.desk,
        shape: CircleShape(PlazaPoint(0, 0), deskRadius),
      ),
      // The board floats over the desk: same footprint, readable all around.
      const PlazaZone(
        id: 'board',
        kind: ZoneKind.board,
        shape: CircleShape(PlazaPoint(0, 0), deskRadius),
      ),
    ];
    for (final av in layout.avenues.avenues) {
      final a = avenueAngle(av.index);
      final ux = math.sin(a);
      final uy = math.cos(a);
      final nx = -uy;
      final ny = ux;
      PlazaPoint corner(double along, double across) => PlazaPoint(
          along * ux + across * nx * avenueHalfWidth,
          along * uy + across * ny * avenueHalfWidth);
      out.add(PlazaZone(
        id: 'avenue/${av.id}',
        kind: ZoneKind.avenue,
        shape: PolygonShape([
          corner(plazaRadius, -1),
          corner(outer, -1),
          corner(outer, 1),
          corner(plazaRadius, 1),
        ]),
      ));
    }
    for (var r = 1; r <= layout.ringCount; r++) {
      final mid = ringCentreRadius(r);
      out.add(PlazaZone(
        id: 'ring/R$r',
        kind: ZoneKind.ring,
        shape: AnnulusShape(mid - ringSpacing / 2, mid + ringSpacing / 2),
      ));
    }
    for (final addr in layout.allAddresses()) {
      final isPortal = portals.contains(addr);
      out.add(PlazaZone(
        id: '${isPortal ? 'portal' : 'spot'}/${addr.canonical}',
        kind: isPortal ? ZoneKind.portal : ZoneKind.storefront,
        address: addr,
        shape: CircleShape(positionOf(layout, addr), storefrontRadius),
      ));
    }
    return List.unmodifiable(out);
  }
}
