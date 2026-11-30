/// Tests for [MazeSession]: movement, locked doors, keycard pickup and
/// scanning, secret hiding, escape, and telemetry hooks.
///
/// Hand-built mazes keep the tests deterministic: the engine generates
/// fresh random mazes, so layout-dependent behaviour is tested on
/// mazes constructed directly here, not on generated ones.
///
/// Note: [ScanResult.wrongBand] is not re-tested here — the starter's
/// [MazeSession.scan] delegates straight to the keycard engine, and
/// wrong-band behaviour is covered by the engine's own keycard tests.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:maze_starter/maze_session.dart';
import 'package:nine_by_nine_maze/nine_by_nine_maze.dart'
    hide MoveOutcome, MoveResult;

/// A two-room maze: A (beginner, shell 2) --east--> B (intermediate,
/// shell 3, the exit). The A->B door crosses into the intermediate
/// band, so it is locked and needs an intermediate keycard. Exactly
/// one intermediate card is placed, in A or in B.
Maze _lockedTwoRoomMaze() {
  final a = MazeRoom(
    position: const Vec3(0, 0, 0),
    shell: 2,
    type: RoomType.normal,
    doors: {Direction.east},
    isExit: false,
    difficultyT: 0.0,
  );
  final b = MazeRoom(
    position: const Vec3(1, 0, 0),
    shell: 3,
    type: RoomType.normal,
    doors: {Direction.west},
    isExit: true,
    difficultyT: 0.5,
  );
  return Maze(
    rooms: [a, b],
    band: DifficultyBand.novice,
    guaranteedPath: const {},
  );
}

/// A two-room maze with no lock: A and B share the intermediate band,
/// so the door between them is open and the exit is reachable.
Maze _openTwoRoomMaze() {
  final a = MazeRoom(
    position: const Vec3(0, 0, 0),
    shell: 3,
    type: RoomType.normal,
    doors: {Direction.east},
    isExit: false,
    difficultyT: 0.5,
  );
  final b = MazeRoom(
    position: const Vec3(1, 0, 0),
    shell: 3,
    type: RoomType.normal,
    doors: {Direction.west},
    isExit: true,
    difficultyT: 0.5,
  );
  return Maze(
    rooms: [a, b],
    band: DifficultyBand.novice,
    guaranteedPath: const {},
  );
}

/// A three-room maze with no locks: A --east--> B --north--> S, where
/// S is a secret room. The only gate on S is its secret lock.
Maze _secretMaze() {
  final a = MazeRoom(
    position: const Vec3(0, 0, 0),
    shell: 3,
    type: RoomType.normal,
    doors: {Direction.east},
    isExit: false,
    difficultyT: 0.5,
  );
  final b = MazeRoom(
    position: const Vec3(1, 0, 0),
    shell: 3,
    type: RoomType.normal,
    doors: {Direction.west, Direction.north},
    isExit: false,
    difficultyT: 0.5,
  );
  final s = MazeRoom(
    position: const Vec3(1, 1, 0),
    shell: 3,
    type: RoomType.secret,
    doors: {Direction.south},
    isExit: false,
    difficultyT: 0.5,
  );
  return Maze(
    rooms: [a, b, s],
    band: DifficultyBand.novice,
    guaranteedPath: const {},
  );
}

void main() {
  group('MazeSession.generate', () {
    test('spawns in a corner room of a fresh maze', () {
      final session = MazeSession.generate();
      expect(Maze.cornerPositions, contains(session.position));
      expect(session.currentRoom.position, session.position);
      expect(session.escaped, isFalse);
      expect(session.elapsed, Duration.zero);
    });

    test('a direction with no door is refused and the player stays', () {
      final session = MazeSession.generate();
      final room = session.currentRoom;
      final blocked = Direction.values.firstWhere(
        (d) => !room.doors.contains(d),
      );
      final outcome = session.move(blocked);
      expect(outcome.result, MoveResult.noDoor);
      expect(session.position, room.position);
    });
  });

  group('locked doors and keycards', () {
    test('the band-crossing door is locked until scanned open', () {
      // Seeds 0-4 cover both placements of the one intermediate card:
      // in A (auto-collected at spawn) or in B (behind the lock).
      var sawCollected = false;
      var sawLockedOut = false;
      for (var seed = 0; seed < 5; seed++) {
        final session = MazeSession(
          maze: _lockedTwoRoomMaze(),
          random: Random(seed),
        );
        expect(session.position, const Vec3(0, 0, 0));
        if (session.carried[KeyBand.intermediate] == 1) {
          sawCollected = true;
          expect(session.telemetryEvents, contains('KEYCARD_FOUND'));
          final scan = session.scan(
            Direction.east,
            KeyBand.intermediate,
          );
          expect(scan, ScanResult.opened);
          expect(session.carried[KeyBand.intermediate] ?? 0, 0);
          final outcome = session.move(Direction.east);
          expect(outcome.result, MoveResult.escaped);
          expect(session.escaped, isTrue);
          expect(session.telemetryEvents, contains('ROOM_ESCAPED'));
        } else {
          sawLockedOut = true;
          final outcome = session.move(Direction.east);
          expect(outcome.result, MoveResult.locked);
          expect(outcome.lockedBand, KeyBand.intermediate);
          expect(session.position, const Vec3(0, 0, 0));
          expect(
            session.scan(Direction.east, KeyBand.intermediate),
            ScanResult.noCard,
          );
          expect(
            session.keycards.keycardsInRoom(const Vec3(1, 0, 0)),
            contains(KeyBand.intermediate),
          );
        }
      }
      expect(sawCollected, isTrue, reason: 'no seed placed the card in A');
      expect(sawLockedOut, isTrue, reason: 'no seed placed the card in B');
    });

    test('scanning an unlocked door reports notLocked', () {
      final session = MazeSession(maze: _secretMaze());
      expect(session.move(Direction.east).result, MoveResult.moved);
      expect(
        session.scan(Direction.north, KeyBand.intermediate),
        ScanResult.notLocked,
      );
    });
  });

  group('secret rooms', () {
    test('a secret room is hidden and sealed until the midpoint', () {
      final session = MazeSession(
        maze: _secretMaze(),
        matchLength: const Duration(minutes: 60),
      );
      final secret = const Vec3(1, 1, 0);
      expect(session.isRoomVisible(secret), isFalse);
      expect(
        session.visibleRoomsOnLayer(0).map((r) => r.position),
        isNot(contains(secret)),
      );
      expect(session.move(Direction.east).result, MoveResult.moved);
      expect(
        session.move(Direction.north).result,
        MoveResult.secretLocked,
      );
      expect(session.position, const Vec3(1, 0, 0));
      session.tick(const Duration(minutes: 29));
      expect(session.secretsUnlocked, isFalse);
      session.tick(const Duration(minutes: 2));
      expect(session.secretsUnlocked, isTrue);
      expect(session.isRoomVisible(secret), isTrue);
      expect(session.move(Direction.north).result, MoveResult.moved);
      expect(session.position, secret);
    });
  });

  group('escape', () {
    test('reaching the exit fires ROOM_ESCAPED', () {
      final session = MazeSession(maze: _openTwoRoomMaze());
      final outcome = session.move(Direction.east);
      expect(outcome.result, MoveResult.escaped);
      expect(session.escaped, isTrue);
      expect(session.telemetryEvents, contains('ROOM_ESCAPED'));
    });
  });
}
