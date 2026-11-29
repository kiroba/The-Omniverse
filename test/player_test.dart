import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

MazeRoom _room(
  Vec3 position,
  int shell, {
  Set<Direction> doors = const {},
  RoomType type = RoomType.normal,
  bool isExit = false,
}) => MazeRoom(
  position: position,
  shell: shell,
  type: type,
  doors: doors,
  isExit: isExit,
  difficultyT: 0.0,
);

Maze _handMaze(List<MazeRoom> rooms) => Maze(
  rooms: rooms,
  band: DifficultyBand.novice,
  guaranteedPath: rooms.map((r) => r.position).toSet(),
);

/// Two rooms: a spawn room at the corner and the exit room next to it.
Maze _exitMaze() => _handMaze([
  _room(const Vec3(0, 0, 0), 2, doors: {Direction.east}),
  _room(
    const Vec3(1, 0, 0),
    0,
    doors: {Direction.west, Direction.east},
    type: RoomType.heart,
    isExit: true,
  ),
  _room(
    const Vec3(2, 0, 0),
    0,
    doors: {Direction.west},
    type: RoomType.heart,
  ),
]);

/// One room with a door to nowhere: the target cell holds no room.
Maze _danglingMaze() => _handMaze([
  _room(const Vec3(0, 0, 0), 2, doors: {Direction.east}),
]);

/// Rooms reachable from the player's position through doors that are
/// open right now. Locked doors do not count.
Set<Vec3> _openReachable(PlayerController controller) {
  final seen = <Vec3>{controller.position};
  final queue = <Vec3>[controller.position];
  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    for (final direction in controller.maze.roomAt(current)!.doors) {
      if (controller.keycards.isDoorLocked(current, direction)) continue;
      final next = current + direction.offset;
      if (!seen.contains(next) &&
          controller.maze.roomAt(next) != null) {
        seen.add(next);
        queue.add(next);
      }
    }
  }
  return seen;
}

/// Walk the player to [target] through open doors only, expecting
/// every step to move.
void _walkTo(PlayerController controller, Vec3 target) {
  final cameFrom = <Vec3, (Vec3, Direction)>{};
  final queue = <Vec3>[controller.position];
  final seen = <Vec3>{controller.position};
  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    if (current == target) break;
    for (final direction in controller.maze.roomAt(current)!.doors) {
      if (controller.keycards.isDoorLocked(current, direction)) continue;
      final next = current + direction.offset;
      if (!seen.contains(next) &&
          controller.maze.roomAt(next) != null) {
        seen.add(next);
        cameFrom[next] = (current, direction);
        queue.add(next);
      }
    }
  }
  expect(seen.contains(target), isTrue, reason: 'target unreachable');
  final steps = <Direction>[];
  var current = target;
  while (current != controller.position) {
    final (prev, direction) = cameFrom[current]!;
    steps.add(direction);
    current = prev;
  }
  for (final direction in steps.reversed) {
    expect(
      controller.move(direction).result,
      MoveResult.moved,
      reason: 'walking $direction',
    );
  }
  expect(controller.position, target);
}

/// A locked door on the frontier of the open-reachable region whose
/// band has a keycard lying in a reachable room, with that room.
/// Null when no such door exists.
({Vec3 position, Direction direction, KeyBand band, Vec3 cardRoom})?
_findLockedDoorWithCard(PlayerController controller) {
  final reachable = _openReachable(controller);
  for (final position in reachable) {
    for (final direction
        in controller.maze.roomAt(position)!.doors) {
      final band = controller.keycards.doorKeyBand(position, direction);
      if (band == null) continue;
      for (final room in reachable) {
        if (controller.keycards.keycardsInRoom(room).contains(band)) {
          return (
            position: position,
            direction: direction,
            band: band,
            cardRoom: room,
          );
        }
      }
    }
  }
  return null;
}

/// A locked door on the frontier of the open-reachable region.
/// Null when no locked door is reachable.
({Vec3 position, Direction direction, KeyBand band})?
_findLockedDoor(PlayerController controller) {
  final reachable = _openReachable(controller);
  for (final position in reachable) {
    for (final direction
        in controller.maze.roomAt(position)!.doors) {
      final band = controller.keycards.doorKeyBand(position, direction);
      if (band != null) {
        return (position: position, direction: direction, band: band);
      }
    }
  }
  return null;
}

void main() {
  group('spawn', () {
    test('spawns at the first corner by default', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      expect(controller.position, maze.corners.first.position);
      expect(controller.position, const Vec3(0, 0, 0));
      expect(controller.facing, Direction.north);
      expect(controller.viewMode, ViewMode.firstPerson);
      expect(controller.isAtExit, isFalse);
    });

    test('spawn places the player at a given corner and re-places', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      final farCorner = const Vec3(12, 12, 12);
      controller.spawn(farCorner);
      expect(controller.position, farCorner);
      controller.spawn();
      expect(controller.position, maze.corners.first.position);
    });

    test('spawn rejects a non-corner and a corner with no room', () {
      final controller = PlayerController(maze: _danglingMaze());
      expect(
        () => controller.spawn(const Vec3(1, 0, 0)),
        throwsArgumentError,
      );
      expect(
        () => controller.spawn(const Vec3(12, 12, 12)),
        throwsArgumentError,
      );
      expect(
        () => PlayerController(
          maze: _danglingMaze(),
          spawnCorner: const Vec3(1, 0, 0),
        ),
        throwsArgumentError,
      );
    });
  });

  group('movement', () {
    test('move through an open door moves the player, facing unchanged', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      final start = controller.position;
      final open = controller.maze
          .roomAt(start)!
          .doors
          .firstWhere((d) => controller.canMove(d));
      final outcome = controller.move(open);
      expect(outcome.result, MoveResult.moved);
      expect(controller.position, start + open.offset);
      expect(controller.facing, Direction.north);
    });

    test('move with no door reports noDoor and stays put', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      // The first corner (0, 0, 0) has no west, south, or down door.
      expect(controller.move(Direction.west).result, MoveResult.noDoor);
      expect(controller.move(Direction.down).result, MoveResult.noDoor);
      expect(controller.position, const Vec3(0, 0, 0));
    });

    test('move toward an empty cell reports noRoom', () {
      final controller = PlayerController(maze: _danglingMaze());
      expect(controller.move(Direction.east).result, MoveResult.noRoom);
      expect(controller.position, const Vec3(0, 0, 0));
    });

    test('locked door blocks, then scanning the right band opens it', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final keys = KeycardEngine(maze: maze, random: Random(7));
      final controller = PlayerController(maze: maze, keycards: keys);
      final locked = _findLockedDoorWithCard(controller);
      expect(locked, isNotNull, reason: 'no locked door with a card');
      final (:position, :direction, :band, :cardRoom) = locked!;

      _walkTo(controller, cardRoom);
      final card = keys.takeKeycard(cardRoom, band);
      expect(card, isNotNull);
      expect(keys.carriedCount(band), 1);

      _walkTo(controller, position);
      final blocked = controller.move(direction);
      expect(blocked.result, MoveResult.locked);
      expect(blocked.lockedBand, band);
      expect(controller.position, position);
      expect(controller.canMove(direction), isFalse);
      // A blocked move consumes nothing.
      expect(keys.carriedCount(band), 1);
      expect(keys.isDoorLocked(position, direction), isTrue);

      expect(controller.scan(direction, band), ScanResult.opened);
      expect(keys.carriedCount(band), 0);
      expect(keys.isDoorLocked(position, direction), isFalse);
      expect(controller.canMove(direction), isTrue);
      expect(controller.move(direction).result, MoveResult.moved);
      expect(controller.position, position + direction.offset);
    });

    test('scanning the wrong band fails without consuming', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final keys = KeycardEngine(maze: maze, random: Random(7));
      final controller = PlayerController(maze: maze, keycards: keys);
      final reachable = _openReachable(controller);
      // Carry a veteran card: take one from a reachable room that
      // holds one.
      Vec3? veteranRoom;
      for (final room in reachable) {
        if (keys.keycardsInRoom(room).contains(KeyBand.veteran)) {
          veteranRoom = room;
          break;
        }
      }
      expect(veteranRoom, isNotNull, reason: 'no reachable veteran card');
      _walkTo(controller, veteranRoom!);
      expect(keys.takeKeycard(veteranRoom, KeyBand.veteran), isNotNull);
      expect(keys.carriedCount(KeyBand.veteran), 1);
      // Find a frontier door needing the intermediate band.
      ({Vec3 position, Direction direction, KeyBand band})? intermediate;
      for (final position in reachable) {
        for (final direction
            in controller.maze.roomAt(position)!.doors) {
          if (keys.doorKeyBand(position, direction) ==
              KeyBand.intermediate) {
            intermediate = (
              position: position,
              direction: direction,
              band: KeyBand.intermediate,
            );
            break;
          }
        }
        if (intermediate != null) break;
      }
      expect(
        intermediate,
        isNotNull,
        reason: 'no frontier intermediate door',
      );
      final (:position, :direction, :band) = intermediate!;
      expect(band, KeyBand.intermediate);
      _walkTo(controller, position);
      expect(
        controller.scan(direction, KeyBand.veteran),
        ScanResult.wrongBand,
      );
      expect(keys.carriedCount(KeyBand.veteran), 1);
      expect(keys.isDoorLocked(position, direction), isTrue);
    });

    test('scanning without carrying a card reports noCard', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      final locked = _findLockedDoor(controller);
      expect(locked, isNotNull, reason: 'no reachable locked door');
      final (:position, :direction, :band) = locked!;
      _walkTo(controller, position);
      expect(controller.scan(direction, band), ScanResult.noCard);
      expect(controller.keycards.isDoorLocked(position, direction), isTrue);
    });
  });

  group('facing and view mode', () {
    test('turn changes facing without moving', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      final start = controller.position;
      for (final direction in Direction.values) {
        controller.turn(direction);
        expect(controller.facing, direction);
        expect(controller.position, start);
      }
    });

    test('toggleViewMode flips the mode; movement is identical', () {
      final controller = PlayerController(maze: _exitMaze());
      expect(controller.viewMode, ViewMode.firstPerson);
      controller.toggleViewMode();
      expect(controller.viewMode, ViewMode.thirdPerson);
      expect(controller.move(Direction.east).result, MoveResult.moved);
      expect(controller.isAtExit, isTrue);
      controller.toggleViewMode();
      expect(controller.viewMode, ViewMode.firstPerson);
    });
  });

  group('exit', () {
    test('isAtExit tracks the exit room, not a decoy heart room', () {
      final controller = PlayerController(maze: _exitMaze());
      expect(controller.isAtExit, isFalse);
      expect(controller.move(Direction.east).result, MoveResult.moved);
      expect(controller.isAtExit, isTrue);
      expect(controller.currentRoom.isExit, isTrue);
      expect(controller.move(Direction.east).result, MoveResult.moved);
      expect(controller.isAtExit, isFalse);
      expect(controller.currentRoom.isExit, isFalse);
    });
  });

  group('queries', () {
    test('canMove answers open, missing, locked, and empty doors', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      expect(controller.canMove(Direction.west), isFalse);
      final open = controller.maze
          .roomAt(controller.position)!
          .doors
          .firstWhere((d) => controller.canMove(d));
      expect(controller.canMove(open), isTrue);
      final locked = _findLockedDoor(controller);
      expect(locked, isNotNull, reason: 'no reachable locked door');
      final (:position, :direction, :band) = locked!;
      expect(
        controller.keycards.doorKeyBand(position, direction),
        band,
      );
      _walkTo(controller, position);
      expect(controller.canMove(direction), isFalse);

      final dangling = PlayerController(maze: _danglingMaze());
      expect(dangling.canMove(Direction.east), isFalse);
    });

    test('state snapshot is immutable and current', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      final before = controller.state;
      expect(before.position, controller.position);
      expect(before.facing, controller.facing);
      expect(before.viewMode, controller.viewMode);
      final open = controller.maze
          .roomAt(controller.position)!
          .doors
          .firstWhere((d) => controller.canMove(d));
      controller.move(open);
      expect(before.position, const Vec3(0, 0, 0));
      expect(controller.state.position, const Vec3(0, 0, 0) + open.offset);
    });

    test('currentRoom matches the position', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      expect(controller.currentRoom.position, controller.position);
    });
  });

  group('keycard engine', () {
    test('an injected engine is the one used', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final keys = KeycardEngine(maze: maze, random: Random(7));
      final controller = PlayerController(maze: maze, keycards: keys);
      expect(identical(controller.keycards, keys), isTrue);
      expect(controller.keycards.lockedDoors, isNotEmpty);
    });

    test('without one the controller builds its own', () {
      final maze = MazeGenerator().generate(band: DifficultyBand.novice);
      final controller = PlayerController(maze: maze);
      expect(controller.keycards, isNotNull);
      expect(controller.keycards.lockedDoors, isNotEmpty);
    });
  });
}
