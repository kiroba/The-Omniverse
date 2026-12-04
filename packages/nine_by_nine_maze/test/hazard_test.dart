import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

void main() {
  group('HazardEngine', () {
    test('every hazard room gets exactly one kind, rolled fresh', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final first = HazardEngine(maze: maze, rooms: rooms);
      final second = HazardEngine(maze: maze, rooms: rooms);
      final hazards = maze.rooms.where((r) => r.isHazard).toList();
      expect(hazards, isNotEmpty);
      for (final hazard in hazards) {
        expect(first.hazardKind(hazard.position), isNotNull);
        expect(second.hazardKind(hazard.position), isNotNull);
      }
      // Fresh random: two engines roll different kinds somewhere.
      final firstKinds = [
        for (final h in hazards) first.hazardKind(h.position),
      ];
      final secondKinds = [
        for (final h in hazards) second.hazardKind(h.position),
      ];
      expect(firstKinds, isNot(secondKinds));
      // A seeded random makes the rolls reproducible.
      final seededA = HazardEngine(maze: maze, rooms: rooms, random: Random(7));
      final seededB = HazardEngine(maze: maze, rooms: rooms, random: Random(7));
      for (final hazard in hazards) {
        expect(
          seededA.hazardKind(hazard.position),
          seededB.hazardKind(hazard.position),
        );
        expect(
          seededA.falseDoorOutcomeOf(hazard.position),
          seededB.falseDoorOutcomeOf(hazard.position),
        );
      }
    });

    test('all seven kinds appear across seeded mazes', () {
      final seen = <HazardKind>{};
      for (var seed = 0; seed < 10; seed++) {
        final maze = MazeGenerator().generate();
        final rooms = RoomEngine(maze: maze);
        final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(seed));
        for (final hazard in maze.rooms.where((r) => r.isHazard)) {
          seen.add(engine.hazardKind(hazard.position)!);
        }
      }
      expect(seen, equals(HazardKind.values.toSet()));
    });

    test('spore cloud only rolls in veteran rooms', () {
      for (var seed = 0; seed < 4; seed++) {
        final maze = MazeGenerator().generate();
        final rooms = RoomEngine(maze: maze);
        final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(seed));
        for (final hazard in maze.rooms.where((r) => r.isHazard)) {
          if (engine.hazardKind(hazard.position) == HazardKind.sporeCloud) {
            expect(hazard.shell, greaterThanOrEqualTo(5));
          }
        }
      }
    });

    test('every kind reports its fixed sensor', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(3));
      final expected = {
        HazardKind.spikes: TrapSensor.pressure,
        HazardKind.laser: TrapSensor.motion,
        HazardKind.falseDoor: TrapSensor.pressure,
        HazardKind.crush: TrapSensor.motion,
        HazardKind.sporeCloud: TrapSensor.electrochemical,
        HazardKind.snare: TrapSensor.pressure,
        HazardKind.digestivePool: TrapSensor.pressure,
      };
      for (final hazard in maze.rooms.where((r) => r.isHazard)) {
        final kind = engine.hazardKind(hazard.position)!;
        expect(engine.sensorOf(hazard.position), expected[kind]);
        expect(HazardEngine.sensorForKind(kind), expected[kind]);
      }
      final normal = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      expect(engine.hazardKind(normal.position), isNull);
      expect(() => engine.sensorOf(normal.position), throwsArgumentError);
    });

    test('damage scales by band: 15/20/25 at Novice, doubled at Ultimate',
        () {
      for (final band in DifficultyBand.values) {
        final maze = MazeGenerator().generate(band: band);
        final rooms = RoomEngine(maze: maze);
        final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(11));
        final multiplier = HazardEngine.damageMultiplierFor(band);
        expect(
          engine.damageForKind(HazardKind.spikes),
          (15 * multiplier).round(),
        );
        expect(
          engine.damageForKind(HazardKind.laser),
          (20 * multiplier).round(),
        );
        expect(
          engine.damageForKind(HazardKind.falseDoor),
          (25 * multiplier).round(),
        );
      }
      expect(HazardEngine.damageMultiplierFor(DifficultyBand.novice), 1.0);
      expect(HazardEngine.damageMultiplierFor(DifficultyBand.adept), 1.25);
      expect(HazardEngine.damageMultiplierFor(DifficultyBand.master), 1.5);
      expect(HazardEngine.damageMultiplierFor(DifficultyBand.ultimate), 2.0);
      // Adept spikes: 15 x 1.25 = 18.75 rounds to 19.
      final adept = MazeGenerator().generate(band: DifficultyBand.adept);
      final adeptRooms = RoomEngine(maze: adept);
      final adeptEngine = HazardEngine(maze: adept, rooms: adeptRooms);
      expect(adeptEngine.damageForKind(HazardKind.spikes), 19);
      expect(adeptEngine.damageForKind(HazardKind.falseDoor), 31);
      // Master spikes: 15 x 1.5 = 22.5 rounds to 23.
      expect(
        HazardEngine.damageMultiplierFor(DifficultyBand.master) * 15,
        22.5,
      );
    });

    test('new-kind base damage follows the sensor table', () {
      expect(HazardEngine.baseDamageForKind(HazardKind.crush), 20);
      expect(HazardEngine.baseDamageForKind(HazardKind.sporeCloud), 25);
      expect(HazardEngine.baseDamageForKind(HazardKind.snare), 0);
      expect(HazardEngine.baseDamageForKind(HazardKind.digestivePool), 15);
      expect(HazardEngine.sensorDamage(TrapSensor.motion), 20);
      expect(HazardEngine.sensorDamage(TrapSensor.pressure), 15);
      expect(HazardEngine.sensorDamage(TrapSensor.electrochemical), 25);
      expect(HazardEngine.sensorDamage(TrapSensor.sound), 15);
      expect(HazardEngine.sensorDamage(TrapSensor.heat), 20);
      expect(HazardEngine.sensorDamage(TrapSensor.scent), 25);
    });

    test('entering a hazard room fires it once and spends it', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final hazard = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.spikes,
      );
      expect(engine.isArmed(hazard.position), isTrue);
      final hit = engine.enterRoom(hazard.position)!;
      expect(hit.position, hazard.position);
      expect(hit.kind, HazardKind.spikes);
      expect(hit.sensor, TrapSensor.pressure);
      expect(hit.damage, 15);
      expect(hit.entrant, HazardEntrant.player);
      expect(hit.held, isFalse);
      expect(engine.isArmed(hazard.position), isFalse);
      // Single-use: a second entry fires nothing.
      expect(engine.enterRoom(hazard.position), isNull);
      expect(engine.hits, [hit]);
      // No self re-arm: expiring timers do not bring it back.
      rooms.tick(const Duration(minutes: 30));
      expect(engine.isArmed(hazard.position), isFalse);
    });

    test('entering a non-hazard room fires nothing', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final normal = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      expect(engine.isArmed(normal.position), isFalse);
      expect(engine.enterRoom(normal.position), isNull);
      expect(engine.linger(normal.position), isNull);
      expect(engine.hits, isEmpty);
    });

    test('bosses never trip hazards; herders and hunters trip like players',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final hazard = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.laser,
      );
      expect(
        engine.enterRoom(hazard.position, entrant: HazardEntrant.boss),
        isNull,
      );
      expect(engine.isArmed(hazard.position), isTrue);
      final hit = engine.enterRoom(
        hazard.position,
        entrant: HazardEntrant.herder,
      )!;
      expect(hit.entrant, HazardEntrant.herder);
      expect(hit.damage, 20);
      expect(engine.isArmed(hazard.position), isFalse);

      final second = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            r.position != hazard.position &&
            engine.hazardKind(r.position) == HazardKind.spikes,
      );
      final hunterHit = engine.enterRoom(
        second.position,
        entrant: HazardEntrant.hunter,
      )!;
      expect(hunterHit.entrant, HazardEntrant.hunter);
    });

    test('false doors carry one of three outcomes, rolled per door', () {
      final seen = <FalseDoorOutcome>{};
      for (var seed = 0; seed < 6; seed++) {
        final maze = MazeGenerator().generate();
        final rooms = RoomEngine(maze: maze);
        final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(seed));
        for (final hazard in maze.rooms.where((r) => r.isHazard)) {
          final outcome = engine.falseDoorOutcomeOf(hazard.position);
          if (engine.hazardKind(hazard.position) == HazardKind.falseDoor) {
            expect(outcome, isNotNull);
            seen.add(outcome!);
            // Stable per room: the same door always carries the same outcome.
            expect(
              engine.falseDoorOutcomeOf(hazard.position),
              outcome,
            );
          } else {
            expect(outcome, isNull);
          }
        }
      }
      expect(seen, equals(FalseDoorOutcome.values.toSet()));
    });

    test('a false-door hit reports its outcome and 25 HP at Novice', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final door = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.falseDoor,
      );
      final outcome = engine.falseDoorOutcomeOf(door.position)!;
      final hit = engine.enterRoom(door.position)!;
      expect(hit.kind, HazardKind.falseDoor);
      expect(hit.falseDoorOutcome, outcome);
      expect(hit.damage, 25);
      expect(engine.isArmed(door.position), isFalse);
    });

    test('crush fires only on lingering, not on entry', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final crushRoom = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.crush,
      );
      expect(engine.enterRoom(crushRoom.position), isNull);
      expect(engine.isArmed(crushRoom.position), isTrue);
      final hit = engine.linger(crushRoom.position)!;
      expect(hit.kind, HazardKind.crush);
      expect(hit.damage, 20);
      expect(engine.isArmed(crushRoom.position), isFalse);
      expect(engine.linger(crushRoom.position), isNull);
    });

    test('spore cloud ticks while inside and spends on leaving', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final cloud = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.sporeCloud,
      );
      final first = engine.enterRoom(cloud.position)!;
      expect(first.kind, HazardKind.sporeCloud);
      expect(first.damage, 25);
      // Damage over time, not one hit: still live while inside.
      expect(engine.isArmed(cloud.position), isTrue);
      final second = engine.linger(cloud.position)!;
      expect(second.kind, HazardKind.sporeCloud);
      expect(second.damage, 25);
      expect(engine.hits.length, 2);
      // Leaving spends it: a return visit finds it inert.
      engine.leaveRoom(cloud.position);
      expect(engine.isArmed(cloud.position), isFalse);
      expect(engine.enterRoom(cloud.position), isNull);
      expect(engine.linger(cloud.position), isNull);
    });

    test('digestive pool ticks while inside and spends on leaving', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final pool = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.digestivePool,
      );
      expect(engine.enterRoom(pool.position)!.damage, 15);
      expect(engine.linger(pool.position)!.damage, 15);
      engine.leaveRoom(pool.position);
      expect(engine.isArmed(pool.position), isFalse);
    });

    test('a snare holds without damage and spends on firing', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final snareRoom = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.snare,
      );
      final hit = engine.enterRoom(snareRoom.position)!;
      expect(hit.kind, HazardKind.snare);
      expect(hit.damage, 0);
      expect(hit.held, isTrue);
      expect(engine.isArmed(snareRoom.position), isFalse);
    });

    test('leaving a room that never fired is a no-op', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final hazard = maze.rooms.firstWhere((r) => r.isHazard);
      engine.leaveRoom(hazard.position);
      expect(engine.isArmed(hazard.position), isTrue);
    });

    test('rearm only re-arms a spent hazard; nothing re-arms itself', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final hazard = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.spikes,
      );
      // Never fired: nothing to re-arm.
      expect(engine.rearm(hazard.position), isFalse);
      engine.enterRoom(hazard.position);
      expect(engine.isArmed(hazard.position), isFalse);
      // The Trap Master entry point: re-arm, and it fires again.
      expect(engine.rearm(hazard.position), isTrue);
      expect(engine.isArmed(hazard.position), isTrue);
      expect(engine.enterRoom(hazard.position), isNotNull);
      expect(engine.isArmed(hazard.position), isFalse);
      // Re-arming twice: the second finds nothing spent.
      expect(engine.rearm(hazard.position), isTrue);
      expect(engine.rearm(hazard.position), isFalse);
      // A non-hazard room has nothing to re-arm.
      final normal = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      expect(engine.rearm(normal.position), isFalse);
    });

    test('a probe with a learned tell always succeeds and never fires',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      for (final hazard in maze.rooms.where((r) => r.isHazard)) {
        final sensor = engine.probe(hazard.position, learnedTell: true);
        expect(sensor, engine.sensorOf(hazard.position));
        expect(engine.isArmed(hazard.position), isTrue);
      }
      expect(engine.hits, isEmpty);
    });

    test('an unlearned probe succeeds or fails, and a failure fires', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      var successes = 0;
      var failures = 0;
      for (final hazard in maze.rooms.where((r) => r.isHazard)) {
        final sensor = engine.probe(hazard.position);
        if (sensor == null) {
          failures++;
          // The failed probe fired the hazard.
          expect(engine.isArmed(hazard.position), isFalse);
        } else {
          successes++;
          expect(sensor, engine.sensorOf(hazard.position));
          expect(engine.isArmed(hazard.position), isTrue);
        }
      }
      expect(successes, greaterThan(0));
      expect(failures, greaterThan(0));
      expect(engine.hits.length, failures);
      // Probing a room with no live hazard learns nothing, fires nothing.
      final normal = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      expect(engine.probe(normal.position), isNull);
      expect(engine.hits.length, failures);
    });

    test('hazard state snapshots are immutable and current', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final hazard = maze.rooms.firstWhere(
        (r) =>
            r.isHazard &&
            engine.hazardKind(r.position) == HazardKind.laser,
      );
      final before = engine.hazardState(hazard.position)!;
      expect(before.kind, HazardKind.laser);
      expect(before.sensor, TrapSensor.motion);
      expect(before.armed, isTrue);
      expect(before.falseDoorOutcome, isNull);
      expect(before.placedTrap, isNull);
      engine.enterRoom(hazard.position);
      // The old snapshot never changes under the caller.
      expect(before.armed, isTrue);
      expect(engine.hazardState(hazard.position)!.armed, isFalse);
      final normal = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      final normalState = engine.hazardState(normal.position)!;
      expect(normalState.kind, isNull);
      expect(normalState.sensor, isNull);
      expect(normalState.armed, isFalse);
    });

    test('empty cells throw ArgumentError on the throwing queries', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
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
      final empty = gap!;
      expect(engine.hazardKind(empty), isNull);
      expect(engine.hazardState(empty), isNull);
      expect(() => engine.falseDoorOutcomeOf(empty), throwsArgumentError);
      expect(() => engine.isArmed(empty), throwsArgumentError);
      expect(() => engine.enterRoom(empty), throwsArgumentError);
      expect(() => engine.linger(empty), throwsArgumentError);
      expect(() => engine.leaveRoom(empty), throwsArgumentError);
      expect(() => engine.probe(empty), throwsArgumentError);
      expect(() => engine.rearm(empty), throwsArgumentError);
      expect(
        () => engine.placeTrap(
          empty,
          sensor: TrapSensor.motion,
          kind: TrapKind.spike,
          owner: 'p1',
        ),
        throwsArgumentError,
      );
      expect(() => engine.placedTrapAt(empty), throwsArgumentError);
      expect(() => engine.liftTrap(empty), throwsArgumentError);
      expect(() => engine.tripPlacedTrap(empty), throwsArgumentError);
    });

    test('placed traps: place, trip, lift, one per room', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final room = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      final trap = engine.placeTrap(
        room.position,
        sensor: TrapSensor.pressure,
        kind: TrapKind.spike,
        owner: 'p1',
      )!;
      expect(trap.position, room.position);
      expect(engine.placedTrapAt(room.position), trap);
      expect(engine.placedTraps, [trap]);
      // One armed placed trap per room.
      expect(
        engine.placeTrap(
          room.position,
          sensor: TrapSensor.motion,
          kind: TrapKind.snare,
          owner: 'p2',
        ),
        isNull,
      );
      // The owner is immune; the trap stays armed.
      expect(
        engine.tripPlacedTrap(
          room.position,
          entrantId: 'p1',
        ),
        isNull,
      );
      expect(engine.placedTrapAt(room.position), trap);
      // Another player trips it: pressure spike, flat 15 HP.
      final hit = engine.tripPlacedTrap(
        room.position,
        entrantId: 'p2',
      )!;
      expect(hit.kind, TrapKind.spike);
      expect(hit.sensor, TrapSensor.pressure);
      expect(hit.damage, 15);
      expect(hit.held, isFalse);
      // Fired traps are spent and cannot be lifted.
      expect(engine.placedTrapAt(room.position), isNull);
      expect(engine.liftTrap(room.position), isNull);
      // Lift an armed trap back up.
      final second = engine.placeTrap(
        room.position,
        sensor: TrapSensor.motion,
        kind: TrapKind.snare,
        owner: 'p1',
      )!;
      expect(engine.liftTrap(room.position), second);
      expect(engine.placedTrapAt(room.position), isNull);
      expect(engine.placedTraps, isEmpty);
    });

    test('placed spike damage is flat by sensor, with no band scaling',
        () {
      final maze = MazeGenerator().generate(band: DifficultyBand.ultimate);
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final room = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      for (final entry in {
        TrapSensor.motion: 20,
        TrapSensor.pressure: 15,
        TrapSensor.electrochemical: 25,
        TrapSensor.sound: 15,
        TrapSensor.heat: 20,
        TrapSensor.scent: 25,
      }.entries) {
        engine.placeTrap(
          room.position,
          sensor: entry.key,
          kind: TrapKind.spike,
          owner: 'p1',
        );
        final hit = engine.tripPlacedTrap(room.position, entrantId: 'p2')!;
        // At Ultimate a room spike would hit for 30; a placed spike
        // stays on the flat table.
        expect(hit.damage, entry.value);
      }
    });

    test('placed snare holds without damage; lure draws without damage',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final room = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      engine.placeTrap(
        room.position,
        sensor: TrapSensor.pressure,
        kind: TrapKind.snare,
        owner: 'p1',
      );
      final snareHit = engine.tripPlacedTrap(room.position, entrantId: 'p2')!;
      expect(snareHit.kind, TrapKind.snare);
      expect(snareHit.damage, 0);
      expect(snareHit.held, isTrue);
      engine.placeTrap(
        room.position,
        sensor: TrapSensor.sound,
        kind: TrapKind.lure,
        owner: 'p1',
      );
      final lureHit = engine.tripPlacedTrap(room.position, entrantId: 'p2')!;
      expect(lureHit.kind, TrapKind.lure);
      expect(lureHit.damage, 0);
      expect(lureHit.held, isFalse);
    });

    test('bosses never trip placed traps; herders and hunters do', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final room = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      engine.placeTrap(
        room.position,
        sensor: TrapSensor.motion,
        kind: TrapKind.spike,
        owner: 'p1',
      );
      expect(
        engine.tripPlacedTrap(
          room.position,
          entrant: HazardEntrant.boss,
        ),
        isNull,
      );
      expect(engine.placedTrapAt(room.position), isNotNull);
      final hit = engine.tripPlacedTrap(
        room.position,
        entrant: HazardEntrant.herder,
      )!;
      expect(hit.entrant, HazardEntrant.herder);
      expect(hit.damage, 20);
    });

    test('a placed trap digests after 10 minutes of match time', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final room = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      engine.placeTrap(
        room.position,
        sensor: TrapSensor.pressure,
        kind: TrapKind.spike,
        owner: 'p1',
      );
      rooms.tick(const Duration(minutes: 9, seconds: 59));
      expect(engine.placedTrapAt(room.position), isNotNull);
      rooms.tick(const Duration(seconds: 1));
      expect(engine.placedTrapAt(room.position), isNull);
      expect(engine.placedTraps, isEmpty);
      // A digested trap frees the room for a fresh placement.
      expect(
        engine.placeTrap(
          room.position,
          sensor: TrapSensor.pressure,
          kind: TrapKind.spike,
          owner: 'p1',
        ),
        isNotNull,
      );
      // A triggered trap never digests: it is already gone.
      engine.tripPlacedTrap(room.position, entrantId: 'p2');
      rooms.tick(const Duration(minutes: 30));
      expect(engine.placedTrapAt(room.position), isNull);
    });

    test('hazard state carries a placed trap', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = HazardEngine(maze: maze, rooms: rooms, random: Random(5));
      final normal = maze.rooms.firstWhere((r) => r.type == RoomType.normal);
      final trap = engine.placeTrap(
        normal.position,
        sensor: TrapSensor.heat,
        kind: TrapKind.lure,
        owner: 'p1',
      )!;
      expect(engine.hazardState(normal.position)!.placedTrap, trap);
    });
  });
}
