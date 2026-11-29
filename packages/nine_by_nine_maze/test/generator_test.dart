import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

void main() {
  group('MazeGenerator', () {
    test('produces exactly the target room count (~30% of 2,197)', () {
      final maze = MazeGenerator().generate();
      expect(maze.rooms.length, MazeGenerator.targetRoomCount);
      expect(maze.rooms.length, greaterThan(600));
      expect(maze.rooms.length, lessThan(720));
    });

    test('all eight corners are spawn rooms', () {
      final maze = MazeGenerator().generate();
      expect(maze.corners.length, 8);
      for (final corner in Maze.cornerPositions) {
        expect(maze.roomAt(corner), isNotNull, reason: 'corner $corner');
      }
    });

    test('every corner connects to the exit room', () {
      final maze = MazeGenerator().generate();
      for (final corner in Maze.cornerPositions) {
        expect(
          maze.isConnected(corner, maze.exitRoom.position),
          isTrue,
          reason: 'corner $corner',
        );
      }
    });

    test('every room connects back to the heart', () {
      final maze = MazeGenerator().generate();
      for (final room in maze.rooms) {
        expect(
          maze.isConnected(room.position, maze.exitRoom.position),
          isTrue,
          reason: 'room ${room.position}',
        );
      }
    });

    test('shell assignment matches Chebyshev distance from center', () {
      final maze = MazeGenerator().generate();
      for (final room in maze.rooms) {
        final expected = MazeGenerator.heartCells.contains(room.position)
            ? 0
            : 7 - room.position.chebyshevDistanceTo(Vec3.center);
        expect(room.shell, expected, reason: 'room ${room.position}');
      }
    });

    test('shell bands hold the ruled sizes', () {
      // S1 866, S2 602, S3 386, S4 218, S5 98 positions; S6 23 + 4 heart.
      // Aggregated over ten mazes so the ordering is a property of the
      // shape, not one random draw: outer shells hold the most rooms,
      // inner shells the fewest.
      final byShell = <int, int>{};
      for (var i = 0; i < 10; i++) {
        final maze = MazeGenerator().generate();
        for (final room in maze.rooms) {
          byShell[room.shell] = (byShell[room.shell] ?? 0) + 1;
        }
      }
      expect(byShell[1], greaterThan(byShell[2]!));
      expect(byShell[2], greaterThan(byShell[3]!));
      expect(byShell[3], greaterThan(byShell[4]!));
      expect(byShell[4], greaterThan(byShell[5]!));
      expect(byShell[5], greaterThan(byShell[6]!));
    });

    test('exactly four heart rooms: one exit, three decoys', () {
      final maze = MazeGenerator().generate();
      expect(maze.heartRooms.length, 4);
      expect(maze.heartRooms.where((r) => r.isExit).length, 1);
      expect(maze.heartRooms.where((r) => !r.isExit).length, 3);
      for (final room in maze.heartRooms) {
        expect(room.shell, 0);
        expect(room.type, RoomType.heart);
      }
    });

    test('one boss per band at the band inner edge', () {
      final maze = MazeGenerator().generate();
      expect(maze.bossRooms.length, 3);
      final bossShells = maze.bossRooms.map((r) => r.shell).toSet();
      expect(bossShells, {2, 4, 6});
    });

    test('secret rooms: two per band, never heart, boss, or corner', () {
      final maze = MazeGenerator().generate();
      expect(maze.secretRooms.length, 6);
      final byBand = <String, int>{};
      for (final room in maze.secretRooms) {
        byBand[room.bandName] = (byBand[room.bandName] ?? 0) + 1;
        expect(room.type, RoomType.secret);
        expect(room.shell, isNot(0));
        expect(Maze.cornerPositions, isNot(contains(room.position)));
      }
      expect(byBand, {
        'beginner': 2,
        'intermediate': 2,
        'veteran': 2,
      });
    });

    test('hazard rooms are never heart, boss, secret, or corner rooms', () {
      final maze = MazeGenerator().generate();
      for (final room in maze.rooms.where((r) => r.isHazard)) {
        expect(room.type, RoomType.hazard);
        expect(room.shell, isNot(0));
        expect(Maze.cornerPositions, isNot(contains(room.position)));
      }
    });

    test('hazard density rises with the difficulty band', () {
      var noviceHazards = 0;
      var ultimateHazards = 0;
      for (var i = 0; i < 10; i++) {
        noviceHazards +=
            MazeGenerator().generate(band: DifficultyBand.novice).rooms.where((r) => r.isHazard).length;
        ultimateHazards +=
            MazeGenerator().generate(band: DifficultyBand.ultimate).rooms.where((r) => r.isHazard).length;
      }
      expect(ultimateHazards, greaterThan(noviceHazards));
    });

    test('doors only lead to existing rooms, and are symmetric', () {
      final maze = MazeGenerator().generate();
      for (final room in maze.rooms) {
        for (final direction in room.doors) {
          final neighbor = maze.roomAt(room.position + direction.offset);
          expect(neighbor, isNotNull);
          expect(
            neighbor!.doors,
            contains(direction.opposite),
            reason: '${room.position} -> $direction',
          );
        }
      }
    });

    test('difficulty climb runs 0.0 at the outer shell to 1.0 at the heart',
        () {
      final maze = MazeGenerator().generate();
      for (final room in maze.rooms) {
        if (room.shell == 1) expect(room.difficultyT, 0.0);
        if (room.shell == 6) expect(room.difficultyT, 1.0);
        if (room.shell == 0) expect(room.difficultyT, 1.0);
      }
      final byShell = <int, double>{};
      for (final room in maze.rooms) {
        byShell[room.shell] = room.difficultyT;
      }
      for (var shell = 1; shell < 6; shell++) {
        expect(byShell[shell], lessThan(byShell[shell + 1]!));
      }
    });

    test('fresh random: no two mazes are alike', () {
      final first = MazeGenerator().generate();
      final second = MazeGenerator().generate();
      final firstCells = first.rooms.map((r) => r.position).toSet();
      final secondCells = second.rooms.map((r) => r.position).toSet();
      expect(firstCells, isNot(secondCells));
    });

    test('invariants hold across twenty fresh mazes', () {
      for (var i = 0; i < 20; i++) {
        final maze = MazeGenerator().generate();
        expect(maze.rooms.length, MazeGenerator.targetRoomCount);
        expect(maze.heartRooms.length, 4);
        expect(maze.bossRooms.length, 3);
        expect(maze.secretRooms.length, 6);
        for (final corner in Maze.cornerPositions) {
          expect(maze.isConnected(corner, maze.exitRoom.position), isTrue);
        }
      }
    });
  });
}
