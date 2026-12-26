import 'wiring.dart';

/// The street-type suffix of an avenue's name (accepted Nov 30, 2026):
/// Ave = primary content, Blvd = social/gathering, Lane = specialized/narrow.
enum AvenueKind {
  ave('Ave', 'Avenue', 'primary content'),
  blvd('Blvd', 'Boulevard', 'social / gathering'),
  lane('Lane', 'Lane', 'specialized / narrow');

  final String suffix;
  final String longSuffix;
  final String meaning;
  const AvenueKind(this.suffix, this.longSuffix, this.meaning);
}

/// One of the 12 fixed category avenues on a level.
class Avenue {
  final String id;
  final String displayName;

  /// 0..11; sets the avenue's angle around the service-desk column.
  final int index;
  final WiringStatus status;

  /// Street type, from the name's suffix. Null only for an avenue built
  /// with the old 4-argument form and no kind.
  final AvenueKind? kind;

  const Avenue(this.id, this.displayName, this.index, this.status, {this.kind});

  /// What the UI shows: the name, or "Not wired yet" for a placeholder.
  String get label => status == WiringStatus.wired ? displayName : notWiredYet;
}

/// Exactly 12 category avenues per level, fixed order. The same 12 on every
/// level (provisional; UNKNOWN, Kiro to rule).
class AvenueTable {
  static const int avenueCount = 12;
  static const String gamesId = 'games';

  /// Canonical avenue ids, index order (Nov 30, 2026 names). `games` is
  /// unchanged from S3.1; the other 11 replace the `avenue_02`..`avenue_12`
  /// placeholders.
  static const List<String> canonicalIds = [
    gamesId,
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

  /// Back-compat: S3.1 placeholder id -> canonical id. Placeholder N sat at
  /// index N-1, which is the same slot the named avenue holds now.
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

  /// Maps a legacy placeholder id to its canonical id; any other id is
  /// returned as is. Never guesses.
  static String canonicalIdFor(String id) => legacyIds[id] ?? id;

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

  /// The 12 avenues, names and order accepted Nov 30, 2026 (VERIFIED in the
  /// Dec 26 assignment). Index sets the angle around the seed.
  static final AvenueTable s3 = AvenueTable._(const [
    Avenue(gamesId, 'Games Ave', 0, WiringStatus.wired, kind: AvenueKind.ave),
    Avenue('social', 'Social Blvd', 1, WiringStatus.wired,
        kind: AvenueKind.blvd),
    Avenue('video', 'Video Lane', 2, WiringStatus.wired, kind: AvenueKind.lane),
    Avenue('market', 'Market Ave', 3, WiringStatus.wired, kind: AvenueKind.ave),
    Avenue('creator', 'Creator Lane', 4, WiringStatus.wired,
        kind: AvenueKind.lane),
    Avenue('events', 'Events Blvd', 5, WiringStatus.wired,
        kind: AvenueKind.blvd),
    Avenue('skills', 'Skills Lane', 6, WiringStatus.wired,
        kind: AvenueKind.lane),
    Avenue('companions', 'Companions Lane', 7, WiringStatus.wired,
        kind: AvenueKind.lane),
    Avenue('music', 'Music Blvd', 8, WiringStatus.wired, kind: AvenueKind.blvd),
    Avenue('items', 'Items Lane', 9, WiringStatus.wired, kind: AvenueKind.lane),
    Avenue('worlds', 'Worlds Lane', 10, WiringStatus.wired,
        kind: AvenueKind.lane),
    Avenue('style', 'Style Lane', 11, WiringStatus.wired,
        kind: AvenueKind.lane),
  ]);

  /// True for a canonical id in this table. Legacy placeholder ids are
  /// not members; map them with [canonicalIdFor] first.
  bool has(String id) => avenues.any((a) => a.id == id);

  Avenue byId(String id) => avenues.firstWhere((a) => a.id == id,
      orElse: () => throw ArgumentError.value(id, 'id', 'no such avenue'));

  /// Like [byId], but also accepts a legacy placeholder id.
  Avenue byIdOrLegacy(String id) => byId(canonicalIdFor(id));

  /// Avenues for a level. Same table on every level for now.
  List<Avenue> forLevel(int level) {
    if (level < 0) throw ArgumentError.value(level, 'level', 'must be >= 0');
    return avenues;
  }
}
