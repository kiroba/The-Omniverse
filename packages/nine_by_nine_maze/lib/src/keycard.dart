import 'dart:math';

import 'maze.dart';
import 'vec3.dart';

/// The band a keycard opens.
///
/// Only two bands have locked doors: the doors from the beginner band
/// into the intermediate band need an [intermediate] card, and the doors
/// from the intermediate band into the veteran band need a [veteran]
/// card. Beginner doors are never locked (there is no band outside the
/// beginner band), and heart doors are never locked — the heart is
/// governed by its own holdout mechanic, not by keycards.
enum KeyBand {
  intermediate,
  veteran,
}

/// One keycard: a single-use key for the locked doors of its band.
///
/// Keycards are FOUND, never crafted. A used keycard is consumed.
class Keycard {
  const Keycard({required this.band});

  /// The band of locked doors this card opens.
  final KeyBand band;

  @override
  bool operator ==(Object other) => other is Keycard && other.band == band;

  @override
  int get hashCode => band.hashCode;

  @override
  String toString() => 'Keycard($band)';
}

/// The outcome of scanning a keycard at a door.
enum ScanResult {
  /// The door was locked, the presented band was right, the card was
  /// consumed, and the door is now open.
  opened,

  /// The door is locked but the presented band is not the one it needs.
  /// Nothing was consumed.
  wrongBand,

  /// The caller carries no keycard of the presented band. Nothing was
  /// consumed and the door is unchanged.
  noCard,

  /// The door exists but is not locked. Nothing was consumed.
  notLocked,

  /// There is no door in that direction from that room. Nothing was
  /// consumed.
  noDoor,
}

/// One locked door, seen once from its outer side: the room in the
/// shallower band, the direction toward the deeper room, and the band
/// of keycard it needs.
class LockedDoor {
  const LockedDoor({
    required this.position,
    required this.direction,
    required this.band,
  });

  /// The room on the outer (shallower) side of the door.
  final Vec3 position;

  /// The direction from [position] toward the deeper room.
  final Direction direction;

  /// The keycard band that opens this door.
  final KeyBand band;

  /// The room on the inner (deeper) side of the door.
  Vec3 get otherSide => position + direction.offset;

  @override
  bool operator ==(Object other) =>
      other is LockedDoor &&
      other.position == position &&
      other.direction == direction &&
      other.band == band;

  @override
  int get hashCode => Object.hash(position, direction, band);

  @override
  String toString() => 'LockedDoor($position $direction, $band)';
}

/// Runtime state of one room's keycard side: its still-locked doors and
/// the keycards lying in it.
///
/// Snapshots are immutable: [KeycardEngine.keycardState] returns a fresh
/// snapshot, so a [KeycardState] never changes under the caller.
class KeycardState {
  const KeycardState({
    required this.position,
    required this.lockedDoors,
    required this.keycards,
  });

  /// Grid position of the room this state describes.
  final Vec3 position;

  /// Directions from this room whose doors are still locked.
  final Set<Direction> lockedDoors;

  /// The bands of the keycards lying in this room, in placement order.
  final List<KeyBand> keycards;
}

/// The keycard engine: locked doors, keycard placement, and scanning
/// for one 9x9 match.
///
/// Built from a [Maze] (slice 1). It never touches the maze itself:
/// positions, doors, and connections are fixed for the match. It is
/// independent of [RoomEngine]: a match runs one of each.
///
/// Ruled:
/// - Keys are SINGLE-USE; a used keycard is consumed.
/// - Deep doors need keys from their OWN band: a door into the
///   intermediate band needs an intermediate card, a door into the
///   veteran band needs a veteran card.
/// - Keys are FOUND, never crafted: keycards lie in rooms, placed fresh
///   every run; nothing here creates one.
///
/// Placement (first-pass tuning, UNRULED): every door that crosses a
/// band boundary is locked, and exactly one keycard per locked door of
/// that band is placed in the maze. A keycard for a band is placed in a
/// room of that band or an outer one, never deeper than the doors it
/// opens — so the maze always holds exactly enough cards to open every
/// locked door, and no run can soft-lock for lack of a card.
class KeycardEngine {
  /// Build the engine for [maze]: lock the band-crossing doors and
  /// place fresh random keycards.
  ///
  /// [random] is a test seam only: omit it and placement rolls fresh
  /// random, as ruled.
  KeycardEngine({required this.maze, Random? random})
      : _random = random ?? Random() {
    // Lock every door that crosses into a deeper keyed band, from
    // both sides at once so the two directions of one door agree.
    for (final room in maze.rooms) {
      for (final direction in room.doors) {
        final neighbor = maze.roomAt(room.position + direction.offset);
        if (neighbor == null) continue;
        final thisBand = _bandIndex(room.shell);
        final nextBand = _bandIndex(neighbor.shell);
        if (nextBand <= thisBand) continue;
        final band = _keyBandOfIndex(nextBand);
        if (band == null) continue; // Into the heart: never locked.
        _locks.putIfAbsent(room.position, () => {})[direction] = band;
        _locks.putIfAbsent(neighbor.position, () => {})[direction.opposite] =
            band;
        _lockedDoors.add(
          LockedDoor(position: room.position, direction: direction, band: band),
        );
      }
    }

    // Place one keycard per locked door of each band, in rooms of that
    // band or an outer one. Rooms are shuffled so placement is fresh
    // every run; if cards ever outnumber eligible rooms the shuffled
    // list wraps, so a room can hold more than one card.
    for (final band in KeyBand.values) {
      final needed =
          _lockedDoors.where((d) => d.band == band).length;
      _placed[band] = needed;
      if (needed == 0) continue;
      final bandIndex = _bandIndexOfKeyBand(band);
      final eligible = maze.rooms
          .where((r) => _bandIndex(r.shell) <= bandIndex)
          .map((r) => r.position)
          .toList(growable: false)
        ..shuffle(_random);
      for (var i = 0; i < needed; i++) {
        final room = eligible[i % eligible.length];
        (_roomCards[room] ??= []).add(band);
      }
    }
  }

  /// The maze this engine runs.
  final Maze maze;

  final Random _random;
  final Map<Vec3, Map<Direction, KeyBand>> _locks = {};
  final List<LockedDoor> _lockedDoors = [];
  final Map<Vec3, List<KeyBand>> _roomCards = {};
  final Map<KeyBand, int> _carried = {};
  final Map<KeyBand, int> _placed = {};

  /// Every locked door in the maze, one entry per door from its outer
  /// side. Doors opened by scanning drop out of this list.
  List<LockedDoor> get lockedDoors => List.unmodifiable(_lockedDoors);

  /// Rooms holding at least one keycard.
  List<MazeRoom> get roomsWithKeycards => maze.rooms
      .where((r) => (_roomCards[r.position] ?? const []).isNotEmpty)
      .toList(growable: false);

  /// Keycards currently carried, by band. Bands with none are absent.
  Map<KeyBand, int> get carriedKeycards => Map.unmodifiable(_carried);

  /// How many keycards of [band] were placed when the engine was
  /// built. One per locked door of that band.
  int keycardsPlaced(KeyBand band) => _placed[band] ?? 0;

  /// How many keycards of [band] are currently carried.
  int carriedCount(KeyBand band) => _carried[band] ?? 0;

  /// Snapshot of the keycard state of the room at [position], or null
  /// when the cell holds no room.
  KeycardState? keycardState(Vec3 position) {
    final room = maze.roomAt(position);
    if (room == null) return null;
    return KeycardState(
      position: position,
      lockedDoors: Set.unmodifiable(_locks[position]?.keys ?? const {}),
      keycards: List.unmodifiable(_roomCards[position] ?? const []),
    );
  }

  /// The keycard band the door from [position] in [direction] needs,
  /// or null when there is no door there or the door is not locked.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  KeyBand? doorKeyBand(Vec3 position, Direction direction) {
    _requireRoom(position);
    return _locks[position]?[direction];
  }

  /// True while the door from [position] in [direction] is locked.
  /// A direction with no door at all reports false.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  bool isDoorLocked(Vec3 position, Direction direction) =>
      doorKeyBand(position, direction) != null;

  /// The bands of the keycards lying in the room at [position].
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  List<KeyBand> keycardsInRoom(Vec3 position) {
    _requireRoom(position);
    return List.unmodifiable(_roomCards[position] ?? const []);
  }

  /// Take a keycard lying in the room at [position].
  ///
  /// With [band] given, takes a card of that band; without it, takes
  /// the first card in the room. The card moves into the carried
  /// inventory. Returns null when the room holds no (matching) card.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  Keycard? takeKeycard(Vec3 position, [KeyBand? band]) {
    _requireRoom(position);
    final cards = _roomCards[position];
    if (cards == null || cards.isEmpty) return null;
    final index = band == null ? 0 : cards.indexOf(band);
    if (index < 0) return null;
    final taken = cards.removeAt(index);
    if (cards.isEmpty) _roomCards.remove(position);
    _carried[taken] = (_carried[taken] ?? 0) + 1;
    return Keycard(band: taken);
  }

  /// Present a carried keycard of [band] at the door from [position]
  /// in [direction].
  ///
  /// The right band opens the door and consumes the card; the wrong
  /// band fails without consuming it; presenting a band the carrier
  /// holds none of fails the same way. An unlocked door and a missing
  /// door both leave everything unchanged. The door opens from either
  /// side.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  ScanResult scanDoor(Vec3 position, Direction direction, KeyBand band) {
    _requireRoom(position);
    final room = maze.roomAt(position)!;
    if (!room.doors.contains(direction)) return ScanResult.noDoor;
    final needed = _locks[position]?[direction];
    if (needed == null) return ScanResult.notLocked;
    if ((_carried[band] ?? 0) == 0) return ScanResult.noCard;
    if (band != needed) return ScanResult.wrongBand;
    _carried[band] = _carried[band]! - 1;
    if (_carried[band] == 0) _carried.remove(band);
    _locks[position]!.remove(direction);
    final otherSide = position + direction.offset;
    _locks[otherSide]?.remove(direction.opposite);
    _lockedDoors.removeWhere(
      (d) => d.position == position && d.direction == direction,
    );
    return ScanResult.opened;
  }

  /// True when [to] can be reached from [from] through doors that are
  /// open right now — locked doors do not count. False when either cell
  /// holds no room.
  bool isReachable(Vec3 from, Vec3 to) {
    if (maze.roomAt(from) == null || maze.roomAt(to) == null) {
      return false;
    }
    final seen = <Vec3>{from};
    final queue = <Vec3>[from];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      if (current == to) return true;
      for (final direction in maze.roomAt(current)!.doors) {
        if (_locks[current]?[direction] != null) continue;
        final next = current + direction.offset;
        if (!seen.contains(next) && maze.roomAt(next) != null) {
          seen.add(next);
          queue.add(next);
        }
      }
    }
    return false;
  }

  void _requireRoom(Vec3 position) {
    if (maze.roomAt(position) == null) {
      throw ArgumentError.value(
        position,
        'position',
        'no room at this position',
      );
    }
  }

  /// Band index of a shell: 0 beginner, 1 intermediate, 2 veteran,
  /// 3 heart. Mirrors the shell bands in maze.dart.
  static int _bandIndex(int shell) {
    if (shell == 0) return 3;
    if (shell <= 2) return 0;
    if (shell <= 4) return 1;
    return 2;
  }

  /// The keycard band that opens doors into band [index], or null when
  /// doors into that band are never locked (beginner, heart).
  static KeyBand? _keyBandOfIndex(int index) {
    switch (index) {
      case 1:
        return KeyBand.intermediate;
      case 2:
        return KeyBand.veteran;
      default:
        return null;
    }
  }

  /// Band index a [KeyBand] opens doors into.
  static int _bandIndexOfKeyBand(KeyBand band) {
    switch (band) {
      case KeyBand.intermediate:
        return 1;
      case KeyBand.veteran:
        return 2;
    }
  }
}
