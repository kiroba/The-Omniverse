import 'avenue_table.dart';

/// Which side of an avenue a frontage faces, read walking outward from the
/// service-desk column. left/right is provisional (UNKNOWN, Kiro to rule).
enum PlazaSide { left, right }

final RegExp _avenueId = RegExp(r'^[a-z][a-z0-9_]*$');
final RegExp _canonical =
    RegExp(r'^L(0|[1-9][0-9]*)/([a-z][a-z0-9_]*)/R([1-9][0-9]*)/([a-z]+)$');

/// A Plaza address: level / avenue / ring / side.
/// Canonical form: `L0/games/R1/left`. parse(format(a)) == a, always.
class PlazaAddress {
  final int level;
  final String avenue;
  final int ring;
  final PlazaSide side;

  PlazaAddress({
    required this.level,
    required this.avenue,
    required this.ring,
    required this.side,
  }) {
    if (level < 0) throw ArgumentError.value(level, 'level', 'must be >= 0');
    if (ring < 1) throw ArgumentError.value(ring, 'ring', 'must be >= 1');
    if (!_avenueId.hasMatch(avenue)) {
      throw ArgumentError.value(
          avenue, 'avenue', 'must be a lowercase avenue id');
    }
  }

  /// Parses the canonical string. Rejects anything else; never repairs.
  factory PlazaAddress.parse(String s) {
    final m = _canonical.firstMatch(s);
    if (m == null) throw FormatException('Not a canonical Plaza address', s);
    final sideName = m.group(4)!;
    final side = PlazaSide.values.where((v) => v.name == sideName);
    if (side.isEmpty) throw FormatException('Unknown side', s);
    return PlazaAddress(
      level: int.parse(m.group(1)!),
      avenue: m.group(2)!,
      ring: int.parse(m.group(3)!),
      side: side.single,
    );
  }

  String get canonical => 'L$level/$avenue/R$ring/${side.name}';

  /// The same address with an S3.1 placeholder avenue id (`avenue_02`..
  /// `avenue_12`) replaced by its canonical id. Explicit and opt-in:
  /// [PlazaAddress.parse] itself never repairs.
  PlazaAddress migrateLegacy() {
    final id = AvenueTable.canonicalIdFor(avenue);
    if (id == avenue) return this;
    return PlazaAddress(level: level, avenue: id, ring: ring, side: side);
  }

  @override
  String toString() => canonical;

  @override
  bool operator ==(Object other) =>
      other is PlazaAddress &&
      other.level == level &&
      other.avenue == avenue &&
      other.ring == ring &&
      other.side == side;

  @override
  int get hashCode => Object.hash(level, avenue, ring, side);
}
