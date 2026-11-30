/// A playable session on top of the 9x9 engine: one player walking one
/// maze.
///
/// Pure Dart — no Flutter import — so the session logic is testable with
/// `dart test` / `flutter test` without a widget harness.
///
/// The session wires the engine pieces together for one run:
/// [MazeGenerator] builds the maze, [RoomEngine] runs the hidden timers
/// and the secret unlock, [KeycardEngine] locks the band-crossing doors
/// and places the keycards. The player starts in the first corner room.
///
/// Ruled behaviour carried here (not invented by the starter):
/// - Fresh random every run; no seed.
/// - Keycards are found, never crafted; single-use; scanning the right
///   band opens the door and consumes the card.
/// - Secret rooms start locked and unlock at the match midpoint.
/// - Timers are HIDDEN: the session never exposes a room's remaining
///   time to the UI. Only match elapsed time is visible.
///
/// Starter choices (documented, not rulings):
/// - Keycards are picked up automatically on entering a room. Each
///   pickup fires the `KEYCARD_FOUND` telemetry hook.
/// - Reaching the exit room fires `ROOM_ESCAPED` and marks the session
///   escaped. The heart holdout is NOT implemented in slice 1 — reaching
///   the exit counts as escaping here; the holdout needs the runtime
///   shape and is explicitly out of this starter.
/// - Telemetry is an in-memory event list (the hooks), not a backend.
///   Nothing here sends anything anywhere.
library;

import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart'
    hide MoveOutcome, MoveResult;

/// Why a move did not happen, or that it did.
enum MoveResult {
  /// The player moved into the next room.
  moved,

  /// The player moved into the exit room (session is now escaped).
  escaped,

  /// No door in that direction.
  noDoor,

  /// The door is locked and needs a keycard.
  locked,

  /// The next room is secret and the secret lock has not opened yet.
  secretLocked,
}

/// The outcome of [MazeSession.move]: what happened, and — when the
/// door was locked — which keycard band it needs.
class MoveOutcome {
  const MoveOutcome(this.result, {this.lockedBand});

  final MoveResult result;

  /// The band the locked door needs. Set only when [result] is
  /// [MoveResult.locked].
  final KeyBand? lockedBand;
}

class MazeSession {
  /// Build a session around [maze].
  ///
  /// [matchLength] and [matchMidpoint] are the template's config knobs
  /// (defaults: 60 minutes, half of it). [random] is a test seam only.
  MazeSession({
    required this.maze,
    this.matchLength = const Duration(minutes: 60),
    Duration? matchMidpoint,
    Random? random,
  })  : rooms = RoomEngine(
          maze: maze,
          matchLength: matchLength,
          matchMidpoint: matchMidpoint,
          random: random,
        ),
        keycards = KeycardEngine(maze: maze, random: random),
        // Spawn in the first corner room.
        _position = maze.corners.first.position {
    // Pick up anything lying in the spawn room.
    _collectKeycards();
  }

  /// Generate a fresh maze from the template defaults and start a
  /// session on it.
  factory MazeSession.generate({
    DifficultyBand band = DifficultyBand.novice,
    Duration matchLength = const Duration(minutes: 60),
    Duration? matchMidpoint,
    Random? random,
  }) {
    final maze = MazeGenerator().generate(band: band);
    return MazeSession(
      maze: maze,
      matchLength: matchLength,
      matchMidpoint: matchMidpoint,
      random: random,
    );
  }

  /// The maze this session plays.
  final Maze maze;

  /// Nominal match length (template config knob).
  final Duration matchLength;

  /// Live room state: hidden timers, secret unlock, hazard arming.
  final RoomEngine rooms;

  /// Live keycard state: locked doors, placement, scanning.
  final KeycardEngine keycards;

  Vec3 _position;

  bool _escaped = false;

  final List<String> _telemetry = [];

  /// The player's current room.
  Vec3 get position => _position;

  /// The room the player is standing in.
  MazeRoom get currentRoom => maze.roomAt(_position)!;

  /// True once the player has reached the exit room.
  bool get escaped => _escaped;

  /// Match time elapsed so far.
  Duration get elapsed => rooms.elapsed;

  /// True once match time has passed the midpoint and secrets unlocked.
  bool get secretsUnlocked => rooms.secretsUnlocked;

  /// Keycards currently carried, by band.
  Map<KeyBand, int> get carried => keycards.carriedKeycards;

  /// Telemetry hooks fired so far, in order (`KEYCARD_FOUND`,
  /// `ROOM_ESCAPED`). In-memory only; nothing is sent anywhere.
  List<String> get telemetryEvents => List.unmodifiable(_telemetry);

  /// Advance match time. Timers stay hidden; this only moves the
  /// clock (and unlocks secrets at the midpoint).
  void tick(Duration delta) => rooms.tick(delta);

  /// True when the room at [position] is visible to the player: secret
  /// rooms are hidden until the midpoint unlocks them.
  bool isRoomVisible(Vec3 position) {
    final room = maze.roomAt(position);
    if (room == null) return false;
    if (room.isSecret && !rooms.isSecretUnlocked(position)) return false;
    return true;
  }

  /// The visible rooms on layer [z] (north-up view). Secret rooms are
  /// omitted until they unlock.
  List<MazeRoom> visibleRoomsOnLayer(int z) => maze.rooms
      .where((r) => r.position.z == z && isRoomVisible(r.position))
      .toList(growable: false);

  /// Try to walk through the door in [direction] from the current room.
  MoveOutcome move(Direction direction) {
    final room = currentRoom;
    if (!room.doors.contains(direction)) {
      return const MoveOutcome(MoveResult.noDoor);
    }
    final next = _position + direction.offset;
    final nextRoom = maze.roomAt(next);
    if (nextRoom == null) {
      return const MoveOutcome(MoveResult.noDoor);
    }
    final needed = keycards.doorKeyBand(_position, direction);
    if (needed != null) {
      return MoveOutcome(MoveResult.locked, lockedBand: needed);
    }
    if (nextRoom.isSecret && !rooms.isSecretUnlocked(next)) {
      return const MoveOutcome(MoveResult.secretLocked);
    }
    _position = next;
    _collectKeycards();
    if (nextRoom.isExit) {
      _escaped = true;
      _telemetry.add('ROOM_ESCAPED');
      return const MoveOutcome(MoveResult.escaped);
    }
    return const MoveOutcome(MoveResult.moved);
  }

  /// Present a carried keycard of [band] at the door in [direction]
  /// from the current room. Delegates to the keycard engine.
  ScanResult scan(Direction direction, KeyBand band) =>
      keycards.scanDoor(_position, direction, band);

  void _collectKeycards() {
    while (keycards.takeKeycard(_position) != null) {
      _telemetry.add('KEYCARD_FOUND');
    }
  }
}
