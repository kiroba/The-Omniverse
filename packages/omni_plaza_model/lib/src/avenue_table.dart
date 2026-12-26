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

  /// Accepted Nov 30, 2026 names, in order. Suffix: Ave = primary content,
  /// Blvd = social/gathering, Lane = specialized/narrow. Games is the only
  /// wired avenue; the rest keep the "Not wired yet" label until they have
  /// live content.
  static final AvenueTable s3 = AvenueTable._([
    const Avenue(gamesId, 'Games Ave', 0, WiringStatus.wired),
    for (var n = 1; n < avenueCount; n++)
      Avenue(_ids[n - 1], _names[n - 1], n, WiringStatus.notWiredYet),
  ]);

  static const List<String> _ids = [
    'social',
    'video',
    'market',
    'creator',
    'events',
    'skills',
    'companions',
    'music',
    'items',
    'worlds',
    'style',
  ];

  static const List<String> _names = [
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
  ];

  /// Placeholder ids from the first S3.1 table (PR #124) and the id that
  /// replaced each. `games` never changed.
  static const Map<String, String> legacyIds = {
    'avenue_02': 'social',
    'avenue_03': 'video',
    'avenue_04': 'market',
    'avenue_05': 'creator',
    'avenue_06': 'events',
    'avenue_07': 'skills',
    'avenue_08': 'companions',
    'avenue_09': 'music',
    'avenue_10': 'items',
    'avenue_11': 'worlds',
    'avenue_12': 'style',
  };

  bool has(String id) => avenues.any((a) => a.id == id);

  Avenue byId(String id) => avenues.firstWhere((a) => a.id == id,
      orElse: () => throw ArgumentError.value(id, 'id', 'no such avenue'));

  /// Avenues for a level. Same table on every level for now.
  List<Avenue> forLevel(int level) {
    if (level < 0) throw ArgumentError.value(level, 'level', 'must be >= 0');
    return avenues;
  }
}
