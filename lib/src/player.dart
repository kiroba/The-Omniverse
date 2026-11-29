import 'keycard.dart';
import 'maze.dart';
import 'vec3.dart';

/// First-person or third-person view.
///
/// Ruled (Kiro, Nov 25): both, player-selectable. The mode changes
/// nothing about movement — it is the renderer's concern later.
enum ViewMode {
  /// First-person: the camera is the player's eyes.
  firstPerson,

  /// Third-person: the camera follows behind the player's Halo.
  thirdPerson,
}

/// Why a move did not happen, or that it did.
enum MoveResult {
  /// The player moved into the next room.
  moved,

  /// No door in that direction from the current room.
  noDoor,

  /// The door is locked and needs a keycard. Nothing was consumed;
  /// scan the door (see [PlayerController.scan]) and then move.
  locked,

  /// A door exists in that direction but the target cell holds no
  /// room. Defensive: a generated maze's doors are symmetric, so this
  /// cannot happen on a generated maze — it only fires on a maze
  /// whose doors and rooms disagree.
  noRoom,
}

/// The outcome of [PlayerController.move]: what happened, and — when
/// the door was locked — which keycard band it needs.
class MoveOutcome {
  const MoveOutcome(this.result, {this.lockedBand});

  final MoveResult result;

  /// The band the locked door needs. Set only when [result] is
  /// [MoveResult.locked].
  final KeyBand? lockedBand;
}

/// Runtime state of the player in one match: where they stand, which
/// way they face, and which view mode they use.
///
/// Snapshots are immutable: [PlayerController.state] returns a fresh
/// snapshot, so a [PlayerState] never changes under the caller.
class PlayerState {
  const PlayerState({
    required this.position,
    required this.facing,
    required this.viewMode,
  });

  /// Grid position of the room the player stands in.
  final Vec3 position;

  /// The direction the player faces.
  final Direction facing;

  /// First-person or third-person view.
  final ViewMode viewMode;
}

/// The player controller: spawn, movement, facing, and view mode for
/// one 9x9 match.
///
/// Built from a [Maze] (slice 1). It never touches the maze itself:
/// positions, doors, and connections are fixed for the match. Locked
/// doors are the [KeycardEngine]'s business — the controller asks it
/// whether a door is locked and delegates scanning to it; it never
/// re-implements locking.
///
/// Ruled:
/// - FPS/TPS toggle: both views, player-selectable.
/// - Keycards are SINGLE-USE and FOUND, never crafted; the right band
///   opens a locked door and consumes the card (the keycard engine's
///   rules, reused here, not restated).
/// - Rotation is PARKED: movement never moves, rotates, or changes
///   any room's doors or position.
///
/// Choices (documented, UNRULED):
/// - Spawn defaults to the first corner room; [spawn] takes any of
///   the eight corners. The player spawns at construction and [spawn]
///   re-places them.
/// - Facing starts north. Moving never turns the player; only [turn]
///   changes facing.
/// - The controller picks up no keycards by itself: taking a card is
///   the caller's job, through [keycards].
class PlayerController {
  /// Build the controller for [maze] and spawn the player.
  ///
  /// [keycards] is the match's keycard engine; omit it and one is
  /// built fresh for this maze. [viewMode] defaults to first-person.
  /// [spawnCorner] places the spawn at that corner instead of the
  /// first one; it must be one of the maze's corners holding a room.
  PlayerController({
    required this.maze,
    KeycardEngine? keycards,
    this.viewMode = ViewMode.firstPerson,
    Vec3? spawnCorner,
  }) : keycards = keycards ?? KeycardEngine(maze: maze) {
    spawn(spawnCorner ?? maze.corners.first.position);
  }

  /// The maze this controller plays.
  final Maze maze;

  /// The match's keycard engine: locked doors, placement, scanning.
  /// Either the one passed in or one built fresh for [maze].
  final KeycardEngine keycards;

  /// First-person or third-person view. Changed by [toggleViewMode];
  /// it never affects movement.
  ViewMode viewMode;

  late Vec3 _position;
  Direction _facing = Direction.north;

  /// The player's current room.
  Vec3 get position => _position;

  /// The room the player is standing in.
  MazeRoom get currentRoom => maze.roomAt(_position)!;

  /// The direction the player faces. Starts north; only [turn]
  /// changes it — moving never turns the player.
  Direction get facing => _facing;

  /// True when the player stands on the exit room.
  bool get isAtExit => currentRoom.isExit;

  /// Immutable snapshot of the player's current state.
  PlayerState get state => PlayerState(
    position: _position,
    facing: _facing,
    viewMode: viewMode,
  );

  /// Place the player at [corner], defaulting to the first corner
  /// room. Re-places a player who has already spawned.
  ///
  /// Throws [ArgumentError] when [corner] is not one of the maze's
  /// eight corners, or when the corner cell holds no room.
  void spawn([Vec3? corner]) {
    final target = corner ?? maze.corners.first.position;
    if (!Maze.cornerPositions.contains(target)) {
      throw ArgumentError.value(
        target,
        'corner',
        'not one of the maze corners',
      );
    }
    if (maze.roomAt(target) == null) {
      throw ArgumentError.value(
        target,
        'corner',
        'no room at this corner',
      );
    }
    _position = target;
  }

  /// Turn to face [direction] without moving.
  void turn(Direction direction) {
    _facing = direction;
  }

  /// Flip between first-person and third-person view. Movement is
  /// identical in both modes.
  void toggleViewMode() {
    viewMode = viewMode == ViewMode.firstPerson
        ? ViewMode.thirdPerson
        : ViewMode.firstPerson;
  }

  /// True when [PlayerController.move] in [direction] would move the
  /// player: a door exists, the target cell holds a room, and the
  /// door is not locked. A locked door reports false until it is
  /// scanned open.
  bool canMove(Direction direction) {
    final room = maze.roomAt(_position);
    if (room == null) return false;
    if (!room.doors.contains(direction)) return false;
    final next = _position + direction.offset;
    if (maze.roomAt(next) == null) return false;
    return keycards.doorKeyBand(_position, direction) == null;
  }

  /// Try to walk through the door in [direction] from the current
  /// room.
  ///
  /// A locked door blocks the move and reports which band it needs;
  /// nothing is consumed. Scan the door first (see [scan]) and then
  /// move. Moving never turns the player.
  MoveOutcome move(Direction direction) {
    final room = maze.roomAt(_position)!;
    if (!room.doors.contains(direction)) {
      return const MoveOutcome(MoveResult.noDoor);
    }
    final next = _position + direction.offset;
    if (maze.roomAt(next) == null) {
      return const MoveOutcome(MoveResult.noRoom);
    }
    final needed = keycards.doorKeyBand(_position, direction);
    if (needed != null) {
      return MoveOutcome(MoveResult.locked, lockedBand: needed);
    }
    _position = next;
    return const MoveOutcome(MoveResult.moved);
  }

  /// Present a carried keycard of [band] at the door in [direction]
  /// from the current room. Delegates to the keycard engine: the
  /// right band opens the door and consumes the card.
  ScanResult scan(Direction direction, KeyBand band) =>
      keycards.scanDoor(_position, direction, band);
}
