import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

/// Band index of a shell, mirroring the engine: 0 beginner,
/// 1 intermediate, 2 veteran, 3 heart.
int _bandIndex(int shell) {
  if (shell == 0) return 3;
  if (shell <= 2) return 0;
  if (shell <= 4) return 1;
  return 2;
}

int _bandIndexOfKeyBand(KeyBand band) =>
    band == KeyBand.intermediate ? 1 : 2;

/// A structural path (ignoring locks) from [from] to [to] as
/// (room, direction) steps.
List<(Vec3, Direction)> _structuralPath(Maze maze, Vec3 from, Vec3 to) {
  final cameFrom = <Vec3, (Vec3, Direction)>{};
  final queue = <Vec3>[from];
  final seen = <Vec3>{from};
  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    if (current == to) break;
    for (final direction in maze.roomAt(current)!.doors) {
      final next = current + direction.offset;
      if (!seen.contains(next) && maze.roomAt(next) != null) {
        seen.add(next);
        cameFrom[next] = (current, direction);
        queue.add(next);
      }
    }
  }
  expect(seen.contains(to), isTrue);
  final steps = <(Vec3, Direction)>[];
  var current = to;
  while (current != from) {
    final (prev, direction) = cameFrom[current]!;
    steps.add((prev, direction));
    current = prev;
  }
  return steps.reversed.toList(growable: false);
}

/// Take a carried card of [band] from wherever one lies, or fail the
/// test when none exists.
void _takeCardOfBand(KeycardEngine engine, KeyBand band) {
  for (final room in engine.roomsWithKeycards) {
    final taken = engine.takeKeycard(room.position, band);
    if (taken != null) {
      expect(taken.band, band);
      return;
    }
  }
  fail('no $band keycard anywhere to take');
}

/// Rooms reachable from the first corner without crossing a door
/// locked with [band] — the seed pool's reachability, as the engine
/// computes it.
Set<Vec3> _reachableWithoutBand(
    Maze maze, KeycardEngine engine, KeyBand band) {
  final start = maze.roomAt(Maze.cornerPositions.first) ??
      (maze.corners.isEmpty ? null : maze.corners.first);
  if (start == null) return {};
  final reachable = <Vec3>{start.position};
  final queue = <Vec3>[start.position];
  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    for (final direction in maze.roomAt(current)!.doors) {
      if (engine.doorKeyBand(current, direction) == band) continue;
      final next = current + direction.offset;
      if (!reachable.contains(next) && maze.roomAt(next) != null) {
        reachable.add(next);
        queue.add(next);
      }
    }
  }
  return reachable;
}

/// Rooms reachable from [from] through doors that are open right now.
Set<Vec3> _unlockedReachable(Maze maze, KeycardEngine engine, Vec3 from) {
  final reachable = <Vec3>{from};
  final queue = <Vec3>[from];
  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    for (final direction in maze.roomAt(current)!.doors) {
      if (engine.isDoorLocked(current, direction)) continue;
      final next = current + direction.offset;
      if (!reachable.contains(next) && maze.roomAt(next) != null) {
        reachable.add(next);
        queue.add(next);
      }
    }
  }
  return reachable;
}

MazeRoom _miniRoom(
    Vec3 position, int shell, RoomType type, Set<Direction> doors) {
  return MazeRoom(
    position: position,
    shell: shell,
    type: type,
    doors: doors,
    isExit: false,
    difficultyT: 0.5,
  );
}

/// A hand-built maze for the Ultimate preference tests: one
/// intermediate door (A->B) and two veteran doors (B->C, G->H), so one
/// intermediate and two veteran cards are placed. C is the near veteran
/// room (one step past a veteran door), E the far one (three steps).
Maze _preferenceMaze({required bool cHazard, required bool eHazard}) {
  final rooms = [
    _miniRoom(const Vec3(0, 0, 0), 1, RoomType.normal, {Direction.east}),
    _miniRoom(const Vec3(1, 0, 0), 3, RoomType.normal, {
      Direction.west,
      Direction.east,
      Direction.north,
    }),
    _miniRoom(const Vec3(2, 0, 0), 5,
        cHazard ? RoomType.hazard : RoomType.normal, {
      Direction.west,
      Direction.east,
    }),
    _miniRoom(const Vec3(3, 0, 0), 5, RoomType.normal, {
      Direction.west,
      Direction.east,
    }),
    _miniRoom(const Vec3(4, 0, 0), 5,
        eHazard ? RoomType.hazard : RoomType.normal, {Direction.west}),
    _miniRoom(const Vec3(1, 1, 0), 3, RoomType.normal, {
      Direction.south,
      Direction.east,
    }),
    _miniRoom(const Vec3(2, 1, 0), 5, RoomType.normal, {Direction.west}),
  ];
  return Maze(
    rooms: rooms,
    band: DifficultyBand.ultimate,
    guaranteedPath: {},
  );
}

void main() {
  group('KeycardEngine', () {
    test('band-crossing doors are locked, same-band and heart doors are not',
        () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      expect(engine.lockedDoors, isNotEmpty);
      for (final room in maze.rooms) {
        for (final direction in room.doors) {
          final neighbor =
              maze.roomAt(room.position + direction.offset)!;
          final thisBand = _bandIndex(room.shell);
          final nextBand = _bandIndex(neighbor.shell);
          // Locked-ness belongs to the edge, not the direction: a door
          // between two bands is locked from both sides.
          final deeper = thisBand > nextBand ? thisBand : nextBand;
          if (thisBand != nextBand && deeper < 3) {
            // Into a deeper keyed band: locked, needing that band.
            final needed = deeper == 1
                ? KeyBand.intermediate
                : KeyBand.veteran;
            expect(engine.isDoorLocked(room.position, direction), isTrue);
            expect(
              engine.doorKeyBand(room.position, direction),
              needed,
            );
          } else {
            expect(engine.isDoorLocked(room.position, direction), isFalse);
            expect(engine.doorKeyBand(room.position, direction), isNull);
          }
        }
      }
      // Every locked door is listed once, from its outer side, and the
      // door is locked from both sides.
      for (final locked in engine.lockedDoors) {
        expect(
          _bandIndex(maze.roomAt(locked.position)!.shell) <
              _bandIndex(maze.roomAt(locked.otherSide)!.shell),
          isTrue,
        );
        expect(
          _bandIndexOfKeyBand(locked.band),
          _bandIndex(maze.roomAt(locked.otherSide)!.shell),
        );
        expect(
          engine.isDoorLocked(locked.otherSide, locked.direction.opposite),
          isTrue,
        );
        expect(
          engine.doorKeyBand(locked.otherSide, locked.direction.opposite),
          locked.band,
        );
      }
      // Heart doors are never locked.
      for (final heart in maze.heartRooms) {
        for (final direction in heart.doors) {
          expect(engine.isDoorLocked(heart.position, direction), isFalse);
        }
      }
    });

    test('placement: one card per locked door, in its band or an outer one',
        () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      for (final band in KeyBand.values) {
        final lockedCount =
            engine.lockedDoors.where((d) => d.band == band).length;
        expect(lockedCount, greaterThan(0));
        expect(engine.keycardsPlaced(band), lockedCount);
      }
      var placedTotal = 0;
      for (final room in maze.rooms) {
        final cards = engine.keycardsInRoom(room.position);
        placedTotal += cards.length;
        for (final band in cards) {
          // A card is found in its own band or an outer one — never
          // deeper than the doors it opens.
          expect(_bandIndex(room.shell), lessThanOrEqualTo(_bandIndexOfKeyBand(band)));
        }
        if (room.isHeart) expect(cards, isEmpty);
      }
      expect(
        placedTotal,
        engine.lockedDoors.length,
      );
      expect(engine.roomsWithKeycards, isNotEmpty);
      expect(engine.carriedKeycards, isEmpty);
    });

    test('takeKeycard moves the card into the carried inventory', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final room = engine.roomsWithKeycards.first;
      final before = engine.keycardsInRoom(room.position);
      expect(before, isNotEmpty);
      final taken = engine.takeKeycard(room.position);
      expect(taken, isNotNull);
      expect(taken!.band, before.first);
      expect(engine.carriedCount(taken.band), 1);
      expect(engine.carriedKeycards[taken.band], 1);
      expect(
        engine.keycardsInRoom(room.position).length,
        before.length - 1,
      );
      // A room with no cards gives back null.
      final emptyRoom = maze.rooms.firstWhere(
        (r) => engine.keycardsInRoom(r.position).isEmpty,
      );
      expect(engine.takeKeycard(emptyRoom.position), isNull);
    });

    test('takeKeycard with a band takes only that band', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      // Find a room holding a veteran card.
      final room = engine.roomsWithKeycards.firstWhere(
        (r) => engine.keycardsInRoom(r.position).contains(KeyBand.veteran),
      );
      final taken = engine.takeKeycard(room.position, KeyBand.veteran);
      expect(taken, isNotNull);
      expect(taken!.band, KeyBand.veteran);
      expect(engine.carriedCount(KeyBand.veteran), 1);
      // Asking for a band the room does not hold returns null and
      // takes nothing.
      final before = engine.keycardsInRoom(room.position);
      expect(
        engine.takeKeycard(room.position, KeyBand.intermediate),
        before.contains(KeyBand.intermediate) ? isNotNull : isNull,
      );
    });

    test('scan with the right band opens the door and consumes the card',
        () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final locked = engine.lockedDoors.first;
      _takeCardOfBand(engine, locked.band);
      expect(engine.carriedCount(locked.band), 1);
      final result = engine.scanDoor(
        locked.position,
        locked.direction,
        locked.band,
      );
      expect(result, ScanResult.opened);
      expect(engine.carriedCount(locked.band), 0);
      expect(engine.carriedKeycards, isEmpty);
      // The door is open from both sides and off the locked list.
      expect(engine.isDoorLocked(locked.position, locked.direction), isFalse);
      expect(engine.doorKeyBand(locked.position, locked.direction), isNull);
      expect(
        engine.isDoorLocked(locked.otherSide, locked.direction.opposite),
        isFalse,
      );
      expect(engine.lockedDoors, isNot(contains(locked)));
      // Scanning an open door changes nothing.
      expect(
        engine.scanDoor(locked.position, locked.direction, locked.band),
        ScanResult.notLocked,
      );
    });

    test('scan from the inner side opens the door too', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final locked = engine.lockedDoors.firstWhere(
        (d) => d.band == KeyBand.veteran,
      );
      _takeCardOfBand(engine, KeyBand.veteran);
      final result = engine.scanDoor(
        locked.otherSide,
        locked.direction.opposite,
        KeyBand.veteran,
      );
      expect(result, ScanResult.opened);
      expect(engine.isDoorLocked(locked.position, locked.direction), isFalse);
    });

    test('scan with the wrong band fails and consumes nothing', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final locked = engine.lockedDoors.firstWhere(
        (d) => d.band == KeyBand.intermediate,
      );
      // Carry a veteran card, then present it at an intermediate door.
      _takeCardOfBand(engine, KeyBand.veteran);
      expect(engine.carriedCount(KeyBand.veteran), 1);
      final result = engine.scanDoor(
        locked.position,
        locked.direction,
        KeyBand.veteran,
      );
      expect(result, ScanResult.wrongBand);
      expect(engine.carriedCount(KeyBand.veteran), 1);
      expect(engine.isDoorLocked(locked.position, locked.direction), isTrue);
      expect(engine.lockedDoors, contains(locked));
    });

    test('scan with a band the carrier holds none of fails cleanly', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final locked = engine.lockedDoors.first;
      expect(engine.carriedCount(locked.band), 0);
      final result = engine.scanDoor(
        locked.position,
        locked.direction,
        locked.band,
      );
      expect(result, ScanResult.noCard);
      expect(engine.isDoorLocked(locked.position, locked.direction), isTrue);
      expect(engine.carriedKeycards, isEmpty);
    });

    test('scan at a wall and at an unlocked door changes nothing', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      // A room with both a wall and an unlocked door.
      final room = maze.rooms.firstWhere(
        (r) =>
            r.doors.any((d) => !engine.isDoorLocked(r.position, d)) &&
            Direction.values.any((d) => !r.doors.contains(d)),
      );
      final wall = Direction.values.firstWhere(
        (d) => !room.doors.contains(d),
      );
      expect(
        engine.scanDoor(room.position, wall, KeyBand.intermediate),
        ScanResult.noDoor,
      );
      final open = Direction.values.firstWhere(
        (d) =>
            room.doors.contains(d) &&
            !engine.isDoorLocked(room.position, d),
      );
      expect(
        engine.scanDoor(room.position, open, KeyBand.intermediate),
        ScanResult.notLocked,
      );
      expect(engine.carriedKeycards, isEmpty);
      expect(engine.lockedDoors.length, greaterThan(0));
    });

    test('the exit is unreachable until the path doors are scanned open',
        () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final corner = Maze.cornerPositions.first;
      final exit = maze.exitRoom.position;
      expect(maze.isConnected(corner, exit), isTrue);
      expect(engine.isReachable(corner, exit), isFalse);
      final path = _structuralPath(maze, corner, exit);
      for (final (position, direction) in path) {
        final needed = engine.doorKeyBand(position, direction);
        if (needed == null) continue;
        _takeCardOfBand(engine, needed);
        expect(engine.scanDoor(position, direction, needed),
            ScanResult.opened);
      }
      expect(engine.isReachable(corner, exit), isTrue);
    });

    test('per-room queries answer for empty cells and plain rooms', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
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
      expect(engine.keycardState(gap!), isNull);
      expect(() => engine.doorKeyBand(gap!, Direction.north),
          throwsArgumentError);
      expect(() => engine.isDoorLocked(gap!, Direction.north),
          throwsArgumentError);
      expect(() => engine.keycardsInRoom(gap!), throwsArgumentError);
      expect(() => engine.takeKeycard(gap!), throwsArgumentError);
      expect(
        () => engine.scanDoor(gap!, Direction.north, KeyBand.intermediate),
        throwsArgumentError,
      );
      expect(engine.isReachable(gap, maze.exitRoom.position), isFalse);
      // A plain room's snapshot reports its locked doors and cards.
      final room = maze.rooms.first;
      final state = engine.keycardState(room.position)!;
      expect(state.position, room.position);
      expect(
        state.lockedDoors,
        equals({
          for (final d in room.doors)
            if (engine.isDoorLocked(room.position, d)) d,
        }),
      );
      expect(state.keycards, engine.keycardsInRoom(room.position));
    });

    test('a seeded random makes placement reproducible', () {
      final maze = MazeGenerator().generate();
      final first = KeycardEngine(maze: maze, random: Random(42));
      final second = KeycardEngine(maze: maze, random: Random(42));
      expect(first.lockedDoors, second.lockedDoors);
      for (final room in maze.rooms) {
        expect(
          first.keycardsInRoom(room.position),
          second.keycardsInRoom(room.position),
        );
      }
    });

    test('fresh random: two engines place cards differently', () {
      final maze = MazeGenerator().generate();
      final first = KeycardEngine(maze: maze);
      final second = KeycardEngine(maze: maze);
      final firstCards = [
        for (final r in maze.rooms) first.keycardsInRoom(r.position),
      ];
      final secondCards = [
        for (final r in maze.rooms) second.keycardsInRoom(r.position),
      ];
      expect(firstCards, isNot(secondCards));
    });
  });

  group('KeycardEngine scarcity', () {
    test('scarcity defaults to the maze band, with an override for tests',
        () {
      for (final band in DifficultyBand.values) {
        final maze = MazeGenerator().generate(band: band);
        expect(KeycardEngine(maze: maze).scarcity, band);
      }
      final novice = MazeGenerator().generate(band: DifficultyBand.novice);
      expect(
        KeycardEngine(maze: novice, scarcity: DifficultyBand.ultimate)
            .scarcity,
        DifficultyBand.ultimate,
      );
      // The override changes placement: an ultimate-scaled engine on a
      // novice maze keeps cards in their own band (plus the one seed),
      // where the default would spread them over outer bands.
      final engine =
          KeycardEngine(maze: novice, scarcity: DifficultyBand.ultimate);
      for (final room in novice.rooms) {
        for (final keyBand in engine.keycardsInRoom(room.position)) {
          final roomBand = _bandIndex(room.shell);
          final keyIndex = _bandIndexOfKeyBand(keyBand);
          expect(roomBand == keyIndex || roomBand == keyIndex - 1, isTrue);
        }
      }
    });

    test('count invariant holds at every band', () {
      for (final band in DifficultyBand.values) {
        for (var i = 0; i < 3; i++) {
          final maze = MazeGenerator().generate(band: band);
          final engine = KeycardEngine(maze: maze);
          for (final keyBand in KeyBand.values) {
            final lockedCount =
                engine.lockedDoors.where((d) => d.band == keyBand).length;
            expect(lockedCount, greaterThan(0));
            expect(engine.keycardsPlaced(keyBand), lockedCount);
          }
          var placedTotal = 0;
          for (final room in maze.rooms) {
            placedTotal += engine.keycardsInRoom(room.position).length;
          }
          expect(placedTotal, engine.lockedDoors.length);
        }
      }
    });

    test('placement tightens with band', () {
      for (final band in DifficultyBand.values) {
        for (var i = 0; i < 2; i++) {
          final maze = MazeGenerator().generate(band: band);
          final engine = KeycardEngine(maze: maze);
          for (final room in maze.rooms) {
            final cards = engine.keycardsInRoom(room.position);
            if (room.isHeart) expect(cards, isEmpty);
            for (final keyBand in cards) {
              final roomBand = _bandIndex(room.shell);
              final keyIndex = _bandIndexOfKeyBand(keyBand);
              switch (band) {
                case DifficultyBand.novice:
                  expect(roomBand, lessThanOrEqualTo(keyIndex));
                case DifficultyBand.adept:
                  expect(roomBand, greaterThanOrEqualTo(keyIndex - 1));
                  expect(roomBand, lessThanOrEqualTo(keyIndex));
                case DifficultyBand.master:
                case DifficultyBand.ultimate:
                  // Own band, except the one seed per band in the
                  // immediately-outer band.
                  expect(
                    roomBand == keyIndex || roomBand == keyIndex - 1,
                    isTrue,
                  );
              }
            }
          }
          if (band == DifficultyBand.adept) {
            // No veteran card sits in a beginner room.
            for (final room in maze.rooms) {
              if (_bandIndex(room.shell) == 0) {
                expect(engine.keycardsInRoom(room.position),
                    isNot(contains(KeyBand.veteran)));
              }
            }
          }
          if (band == DifficultyBand.master ||
              band == DifficultyBand.ultimate) {
            for (final keyBand in KeyBand.values) {
              final keyIndex = _bandIndexOfKeyBand(keyBand);
              final outer = maze.rooms
                  .where((r) =>
                      _bandIndex(r.shell) == keyIndex - 1 &&
                      engine.keycardsInRoom(r.position).contains(keyBand))
                  .toList(growable: false);
              // Exactly one card per band sits outside its own band:
              // the seed.
              expect(outer, hasLength(1));
              // The seed lies where the run can reach it without
              // opening a door of its own band.
              expect(
                _reachableWithoutBand(maze, engine, keyBand)
                    .contains(outer.single.position),
                isTrue,
              );
            }
          }
        }
      }
    });

    test('the exit is reachable at every band once the path doors open',
        () {
      for (final band in DifficultyBand.values) {
        final maze = MazeGenerator().generate(band: band);
        final engine = KeycardEngine(maze: maze);
        final corner = Maze.cornerPositions.first;
        final exit = maze.exitRoom.position;
        expect(maze.isConnected(corner, exit), isTrue);
        expect(engine.isReachable(corner, exit), isFalse);
        final path = _structuralPath(maze, corner, exit);
        for (final (position, direction) in path) {
          final needed = engine.doorKeyBand(position, direction);
          if (needed == null) continue;
          _takeCardOfBand(engine, needed);
          expect(engine.scanDoor(position, direction, needed),
              ScanResult.opened);
        }
        expect(engine.isReachable(corner, exit), isTrue);
      }
    });

    test('the first intermediate door opens from a corner at Master and Ultimate',
        () {
      for (final band in [DifficultyBand.master, DifficultyBand.ultimate]) {
        final maze = MazeGenerator().generate(band: band);
        final engine = KeycardEngine(maze: maze);
        final corner = Maze.cornerPositions.first;
        final reachable = _unlockedReachable(maze, engine, corner);
        final roomWithCard = reachable.firstWhere(
          (pos) => engine.keycardsInRoom(pos).contains(KeyBand.intermediate),
          orElse: () => fail('no intermediate card reachable at $band'),
        );
        expect(
          engine.takeKeycard(roomWithCard, KeyBand.intermediate),
          isNotNull,
        );
        final locked = engine.lockedDoors
            .firstWhere((d) => d.band == KeyBand.intermediate);
        expect(
          engine.scanDoor(
            locked.position,
            locked.direction,
            KeyBand.intermediate,
          ),
          ScanResult.opened,
        );
      }
    });

    test('Ultimate prefers hazard rooms, then the farthest rooms', () {
      // Hazard beats distance: the tight card lands in the hazard room
      // even though the farther room is normal.
      var maze = _preferenceMaze(cHazard: true, eHazard: false);
      var engine = KeycardEngine(maze: maze, random: Random(7));
      expect(engine.keycardsInRoom(const Vec3(0, 0, 0)),
          contains(KeyBand.intermediate));
      expect(engine.keycardsInRoom(const Vec3(2, 0, 0)),
          contains(KeyBand.veteran));
      expect(engine.keycardsInRoom(const Vec3(4, 0, 0)),
          isNot(contains(KeyBand.veteran)));
      // Farthest wins among hazards: both hazard rooms hold the
      // preference, the farther one takes the tight card.
      maze = _preferenceMaze(cHazard: true, eHazard: true);
      engine = KeycardEngine(maze: maze, random: Random(7));
      expect(engine.keycardsInRoom(const Vec3(4, 0, 0)),
          contains(KeyBand.veteran));
      expect(engine.keycardsInRoom(const Vec3(2, 0, 0)),
          isNot(contains(KeyBand.veteran)));
      // Farthest wins with no hazards at all.
      maze = _preferenceMaze(cHazard: false, eHazard: false);
      engine = KeycardEngine(maze: maze, random: Random(7));
      expect(engine.keycardsInRoom(const Vec3(4, 0, 0)),
          contains(KeyBand.veteran));
      // In every case the counts hold and the veteran seed sits in an
      // intermediate room.
      for (final m in [
        _preferenceMaze(cHazard: true, eHazard: false),
        _preferenceMaze(cHazard: true, eHazard: true),
        _preferenceMaze(cHazard: false, eHazard: false),
      ]) {
        final e = KeycardEngine(maze: m, random: Random(7));
        expect(e.keycardsPlaced(KeyBand.intermediate), 1);
        expect(e.keycardsPlaced(KeyBand.veteran), 2);
        expect(e.keycardsInRoom(const Vec3(0, 0, 0)),
            contains(KeyBand.intermediate));
        const seedRooms = [Vec3(1, 0, 0), Vec3(1, 1, 0)];
        final seedCards = seedRooms
            .expand((pos) => e.keycardsInRoom(pos))
            .where((b) => b == KeyBand.veteran)
            .length;
        expect(seedCards, 1);
      }
    });
  });
}
