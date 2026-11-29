import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

void main() {
  group('RoomEngine', () {
    test('every room starts with a timer inside its shell-band range', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      for (final room in maze.rooms) {
        final (min, max) = RoomEngine.timerRangeForShell(room.shell);
        final remaining = engine.timerRemaining(room.position);
        expect(remaining, greaterThanOrEqualTo(min));
        expect(remaining, lessThanOrEqualTo(max));
      }
    });

    test('tick advances match time and counts timers down exactly', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      final position = maze.rooms.first.position;
      final before = engine.timerRemaining(position);
      expect(engine.elapsed, Duration.zero);
      // No timer is shorter than 30 s, so a 10 s tick expires nothing.
      engine.tick(const Duration(seconds: 10));
      expect(engine.elapsed, const Duration(seconds: 10));
      expect(engine.timerRemaining(position), before - const Duration(seconds: 10));
      engine.tick(const Duration(seconds: 10));
      expect(engine.elapsed, const Duration(seconds: 20));
      expect(engine.timerRemaining(position), before - const Duration(seconds: 20));
      expect(engine.elapsedEvents, isEmpty);
    });

    test('tick with a negative duration throws', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      expect(
        () => engine.tick(const Duration(seconds: -1)),
        throwsArgumentError,
      );
    });

    test('a timer expiring records an elapsed event and re-rolls in range',
        () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      final heart = maze.heartRooms.first;
      // Heart timers are 30-60 s, so a 61 s tick must expire this one.
      engine.tick(const Duration(seconds: 61));
      final events = engine.elapsedEvents
          .where((e) => e.position == heart.position)
          .toList();
      expect(events, isNotEmpty);
      expect(events.first.at, greaterThanOrEqualTo(const Duration(seconds: 30)));
      expect(events.first.at, lessThanOrEqualTo(const Duration(seconds: 60)));
      // The fresh roll keeps counting down through the rest of the tick,
      // so the remainder can sit below the band minimum — but it stays
      // positive and within the band maximum.
      final (_, max) = RoomEngine.timerRangeForShell(heart.shell);
      expect(engine.timerRemaining(heart.position), greaterThan(Duration.zero));
      expect(engine.timerRemaining(heart.position), lessThanOrEqualTo(max));
    });

    test('one long tick can expire the same room more than once', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      final heart = maze.heartRooms.first;
      // 8 minutes against a 30-60 s timer: at least 8 expirations.
      engine.tick(const Duration(minutes: 8));
      final count = engine.elapsedEvents
          .where((e) => e.position == heart.position)
          .length;
      expect(count, greaterThanOrEqualTo(8));
    });

    test('many ticks expire timers without moving or rotating any room',
        () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      final positionsBefore =
          maze.rooms.map((r) => r.position).toSet();
      final doorsBefore = {
        for (final r in maze.rooms) r.position: Set.of(r.doors),
      };
      for (var i = 0; i < 20; i++) {
        engine.tick(const Duration(minutes: 1));
      }
      expect(engine.elapsed, const Duration(minutes: 20));
      expect(maze.rooms.map((r) => r.position).toSet(), positionsBefore);
      expect(
        {for (final r in maze.rooms) r.position: Set.of(r.doors)},
        equals(doorsBefore),
      );
      // Longest timer is 7 min, so 20 min expires every room at least twice.
      final perRoom = <Vec3, int>{};
      for (final event in engine.elapsedEvents) {
        perRoom[event.position] = (perRoom[event.position] ?? 0) + 1;
      }
      expect(perRoom.length, maze.rooms.length);
      for (final room in maze.rooms) {
        expect(perRoom[room.position], greaterThanOrEqualTo(2));
      }
      for (final corner in Maze.cornerPositions) {
        expect(maze.isConnected(corner, maze.exitRoom.position), isTrue);
      }
    });

    test('secret rooms start locked and unlock at the match midpoint', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      expect(engine.matchLength, const Duration(minutes: 60));
      expect(engine.matchMidpoint, const Duration(minutes: 30));
      expect(engine.secretsUnlocked, isFalse);
      expect(engine.unlockedSecretRooms, isEmpty);
      for (final secret in maze.secretRooms) {
        expect(engine.isSecretUnlocked(secret.position), isFalse);
      }
      engine.tick(const Duration(minutes: 29));
      expect(engine.secretsUnlocked, isFalse);
      expect(engine.unlockedSecretRooms, isEmpty);
      engine.tick(const Duration(minutes: 1));
      expect(engine.secretsUnlocked, isTrue);
      expect(engine.unlockedSecretRooms.length, 6);
      for (final secret in maze.secretRooms) {
        expect(engine.isSecretUnlocked(secret.position), isTrue);
      }
    });

    test('a custom midpoint is honored', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(
        maze: maze,
        matchLength: const Duration(minutes: 10),
        matchMidpoint: const Duration(minutes: 2),
      );
      expect(engine.matchMidpoint, const Duration(minutes: 2));
      engine.tick(const Duration(minutes: 1, seconds: 59));
      expect(engine.secretsUnlocked, isFalse);
      engine.tick(const Duration(seconds: 1));
      expect(engine.secretsUnlocked, isTrue);
      expect(engine.unlockedSecretRooms.length, 6);
    });

    test('the default midpoint is half the match length', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(
        maze: maze,
        matchLength: const Duration(minutes: 10),
      );
      expect(engine.matchMidpoint, const Duration(minutes: 5));
    });

    test('hazard rooms start armed', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      final hazards =
          maze.rooms.where((r) => r.isHazard).toList(growable: false);
      expect(hazards, isNotEmpty);
      expect(engine.armedHazardRooms.length, hazards.length);
      for (final hazard in hazards) {
        expect(engine.isHazardArmed(hazard.position), isTrue);
      }
      final normal =
          maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      expect(engine.isHazardArmed(normal.position), isFalse);
    });

    test('per-room queries answer for empty cells and plain rooms', () {
      final maze = MazeGenerator().generate();
      final engine = RoomEngine(maze: maze);
      // Find an empty cell: scan the cube for a gap.
      Vec3? gap;
      for (var x = 0; x < 13 && gap == null; x++) {
        for (var y = 0; y < 13 && gap == null; y++) {
          for (var z = 0; z < 13 && gap == null; z++) {
            final candidate = Vec3(x, y, z);
            if (maze.roomAt(candidate) == null) gap = candidate;
          }
        }
      }
      expect(gap, isNotNull);
      expect(engine.roomState(gap!), isNull);
      expect(() => engine.timerRemaining(gap!), throwsArgumentError);
      expect(() => engine.isSecretUnlocked(gap!), throwsArgumentError);
      expect(() => engine.isHazardArmed(gap!), throwsArgumentError);
      // A non-secret room is never locked, so it reports unlocked.
      final normal =
          maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      expect(engine.isSecretUnlocked(normal.position), isTrue);
      final state = engine.roomState(normal.position)!;
      expect(state.position, normal.position);
      expect(state.hazardArmed, isFalse);
      expect(state.secretUnlocked, isTrue);
    });

    test('fresh random: two engines roll different timers', () {
      final maze = MazeGenerator().generate();
      final first = RoomEngine(maze: maze);
      final second = RoomEngine(maze: maze);
      final firstTimers = [
        for (final r in maze.rooms) first.timerRemaining(r.position),
      ];
      final secondTimers = [
        for (final r in maze.rooms) second.timerRemaining(r.position),
      ];
      expect(firstTimers, isNot(secondTimers));
    });

    test('a seeded random makes the rolls reproducible', () {
      final maze = MazeGenerator().generate();
      final first = RoomEngine(maze: maze, random: Random(42));
      final second = RoomEngine(maze: maze, random: Random(42));
      for (final room in maze.rooms) {
        expect(
          first.timerRemaining(room.position),
          second.timerRemaining(room.position),
        );
      }
    });

    test('constructor rejects bad match lengths and midpoints', () {
      final maze = MazeGenerator().generate();
      expect(
        () => RoomEngine(maze: maze, matchLength: Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => RoomEngine(
          maze: maze,
          matchMidpoint: Duration.zero,
        ),
        throwsArgumentError,
      );
      expect(
        () => RoomEngine(
          maze: maze,
          matchLength: const Duration(minutes: 10),
          matchMidpoint: const Duration(minutes: 11),
        ),
        throwsArgumentError,
      );
    });
  });
}
