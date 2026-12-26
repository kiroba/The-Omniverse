import 'address.dart';
import 'avenue_table.dart';

/// Bounds of the Plaza. Level count and ring count are UNKNOWN (Kiro to
/// rule), so the S3.1 default is the smallest Plaza that holds the Arcade:
/// one level (L0) and one ring (R1).
class PlazaLayout {
  final int levelCount;
  final int ringCount;
  final AvenueTable avenues;

  PlazaLayout({
    required this.levelCount,
    required this.ringCount,
    AvenueTable? avenues,
  }) : avenues = avenues ?? AvenueTable.s3 {
    if (levelCount < 1) {
      throw ArgumentError.value(levelCount, 'levelCount', 'must be >= 1');
    }
    if (ringCount < 1) {
      throw ArgumentError.value(ringCount, 'ringCount', 'must be >= 1');
    }
  }

  /// Provisional S3.1 layout: L0 only, R1 only, the 12-avenue table.
  static final PlazaLayout s3 = PlazaLayout(levelCount: 1, ringCount: 1);

  /// What the P0 top-down frame (Dec 21, 2026 mock) draws: 3 levels in the
  /// service-desk column and 3 rings. PROVISIONAL, not ruled; [s3] stays the
  /// default.
  static final PlazaLayout p0Frame = PlazaLayout(levelCount: 3, ringCount: 3);

  /// True when [a] sits inside this layout. Never clamps.
  bool contains(PlazaAddress a) =>
      a.level < levelCount && a.ring <= ringCount && avenues.has(a.avenue);

  /// Throws when [a] is outside this layout.
  PlazaAddress check(PlazaAddress a) {
    if (!contains(a)) {
      throw ArgumentError.value(
          a.canonical, 'address', 'outside the Plaza layout');
    }
    return a;
  }

  /// Every frontage address, level by level, avenue by avenue, ring, side.
  Iterable<PlazaAddress> allAddresses() sync* {
    for (var l = 0; l < levelCount; l++) {
      for (final av in avenues.avenues) {
        for (var r = 1; r <= ringCount; r++) {
          for (final s in PlazaSide.values) {
            yield PlazaAddress(level: l, avenue: av.id, ring: r, side: s);
          }
        }
      }
    }
  }
}
