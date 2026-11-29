import 'wiring.dart';

/// One of the 12 fixed category avenues on a level.
class Avenue {
  final String id;
  final String displayName;

  /// 0..11; sets the avenue's angle around the service-desk column.
  final int index;
  final WiringStatus status;

  const Avenue(this.id, this.displayName, this.index, this.status);

  /// What the UI shows: the name, or "Not wired yet" for a placeholder.
  String get label => status == WiringStatus.wired ? displayName : notWiredYet;
}

/// Exactly 12 category avenues per level, fixed order. The same 12 on every
/// level (provisional; UNKNOWN, Kiro to rule).
class AvenueTable {
  static const int avenueCount = 12;
  static const String gamesId = 'games';

  final List<Avenue> avenues;

  AvenueTable._(List<Avenue> list) : avenues = List.unmodifiable(list) {
    if (avenues.length != avenueCount) {
      throw ArgumentError('An avenue table has exactly $avenueCount avenues');
    }
    final ids = avenues.map((a) => a.id).toSet();
    if (ids.length != avenueCount)
      throw ArgumentError('Avenue ids must be unique');
    for (var i = 0; i < avenueCount; i++) {
      if (avenues[i].index != i)
        throw ArgumentError('Avenue index out of order at $i');
    }
  }

  factory AvenueTable(List<Avenue> list) => AvenueTable._(list);

  /// S3.1 table: Games is known (VERIFIED); its slot 0 and the other 11
  /// are placeholders until Kiro rules names and order.
  static final AvenueTable s3 = AvenueTable._([
    const Avenue(gamesId, 'Games', 0, WiringStatus.wired),
    for (var n = 2; n <= avenueCount; n++)
      Avenue(
          'avenue_${n.toString().padLeft(2, '0')}',
          'Avenue ${n.toString().padLeft(2, '0')}',
          n - 1,
          WiringStatus.notWiredYet),
  ]);

  bool has(String id) => avenues.any((a) => a.id == id);

  Avenue byId(String id) => avenues.firstWhere((a) => a.id == id,
      orElse: () => throw ArgumentError.value(id, 'id', 'no such avenue'));

  /// Avenues for a level. Same table on every level for now.
  List<Avenue> forLevel(int level) {
    if (level < 0) throw ArgumentError.value(level, 'level', 'must be >= 0');
    return avenues;
  }
}
