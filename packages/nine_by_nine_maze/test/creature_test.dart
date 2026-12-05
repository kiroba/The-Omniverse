import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

/// A room of type normal with no creatures in it, for deterministic
/// manual spawns.
Vec3 _emptyNormalRoom(CreatureEngine engine, Maze maze, {int? maxShell}) {
  for (final room in maze.rooms) {
    if (room.type != RoomType.normal) continue;
    if (maxShell != null && room.shell > maxShell) continue;
    if (engine.creatures.any((c) => c.position == room.position)) continue;
    return room.position;
  }
  throw StateError('no empty normal room');
}

/// A cell that holds no room.
Vec3 _emptyCell(Maze maze) {
  for (var x = 0; x < 13; x++) {
    for (var y = 0; y < 13; y++) {
      for (var z = 0; z < 13; z++) {
        final position = Vec3(x, y, z);
        if (maze.roomAt(position) == null) return position;
      }
    }
  }
  throw StateError('no empty cell');
}

void main() {
  group('CreatureEngine roster', () {
    test('spawns the roster per the spec counts', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(0),
      );
      final roomCount = maze.rooms.length;
      final byKind = <CreatureKind, int>{};
      for (final creature in engine.creatures) {
        byKind[creature.kind] = (byKind[creature.kind] ?? 0) + 1;
      }
      expect(byKind[CreatureKind.threshold], roomCount ~/ 40);
      expect(byKind[CreatureKind.usher], roomCount ~/ 60);
      expect(byKind[CreatureKind.pallbearer], 1);
      expect(byKind[CreatureKind.undertaker], 1);
      expect(byKind[CreatureKind.choir], 1);
      expect(byKind[CreatureKind.congregation], 4);
      expect(byKind[CreatureKind.fetch], 1);
      expect(byKind[CreatureKind.changeling], 1);
      expect(byKind[CreatureKind.theDouble], 1);
      expect(byKind[CreatureKind.mannequin], 8);
      expect(byKind[CreatureKind.doppelganger], 4);
      expect(byKind[CreatureKind.siphon], roomCount ~/ 40);
      expect(engine.bosses.length, maze.bossRooms.length);
      expect(engine.trapMaster, isNotNull);
      expect(engine.nightmareRoom, isNotNull);
      expect(maze.roomAt(engine.nightmareRoom), isNotNull);
    });

    test('doppelgangers spawn as one pack of 4', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(1),
      );
      final pack = engine.creatures
          .where((c) => c.kind == CreatureKind.doppelganger)
          .toList(growable: false);
      expect(pack, hasLength(4));
      final packIds = {
        for (final c in pack) engine.doppelgangerPack(c.id),
      };
      expect(packIds, hasLength(1));
      expect(packIds.single, isNotNull);
    });

    test('congregations start dormant in the heart rooms', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(2),
      );
      for (final heart in maze.heartRooms) {
        final congregation = engine.creatures
            .where(
              (c) =>
                  c.kind == CreatureKind.congregation &&
                  c.position == heart.position,
            )
            .single;
        expect(congregation.state, CreatureState.dormant);
      }
    });

    test('herder/hunter split follows the spec table', () {
      expect(roleOf(CreatureKind.threshold), CreatureRole.herder);
      expect(roleOf(CreatureKind.passenger), CreatureRole.herder);
      expect(roleOf(CreatureKind.extra), CreatureRole.herder);
      expect(roleOf(CreatureKind.lantern), CreatureRole.herder);
      expect(roleOf(CreatureKind.choir), CreatureRole.herder);
      expect(roleOf(CreatureKind.nightmare), CreatureRole.hunter);
      expect(roleOf(CreatureKind.congregation), CreatureRole.hunter);
      expect(roleOf(CreatureKind.fetch), CreatureRole.hunter);
      expect(roleOf(CreatureKind.usher), CreatureRole.neither);
      expect(roleOf(CreatureKind.pallbearer), CreatureRole.neither);
      expect(roleOf(CreatureKind.undertaker), CreatureRole.neither);
      expect(roleOf(CreatureKind.changeling), CreatureRole.neither);
      expect(roleOf(CreatureKind.siphon), CreatureRole.neither);
      expect(roleOf(CreatureKind.boss), CreatureRole.boss);
    });

    test('boss-pool rotation rolls both picks across seeds', () {
      final seenBeginner = <BossIdentity>{};
      for (var seed = 0; seed < 20; seed++) {
        final maze = MazeGenerator().generate();
        final rooms = RoomEngine(maze: maze);
        final engine = CreatureEngine(
          maze: maze,
          rooms: rooms,
          random: Random(seed),
        );
        for (final boss in engine.bosses) {
          if (boss.band == BossBand.beginner) {
            seenBeginner.add(boss.identity);
          }
        }
      }
      expect(seenBeginner, contains(BossIdentity.gardener));
      expect(seenBeginner, contains(BossIdentity.midwife));
    });
  });

  group('CreatureEngine movement', () {
    test('a hunter moves toward the nearest player every tick', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(3),
      );
      final hunterRoom = _emptyNormalRoom(engine, maze);
      final hunterRoomData = maze.roomAt(hunterRoom)!;
      final neighbour =
          hunterRoom + hunterRoomData.doors.first.offset;
      engine.reportPlayerPosition('player-a', neighbour);
      final hunter = engine.spawnCreature(
        CreatureKind.fetch,
        hunterRoom,
      );
      engine.tick(const Duration(seconds: 1));
      expect(hunter.position, neighbour);
    });

    test('a herder drifts one room per hidden-timer expiry of its room',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(4),
      );
      final herderRoom = _emptyNormalRoom(engine, maze);
      final herder = engine.spawnCreature(
        CreatureKind.threshold,
        herderRoom,
      );
      final farCorner = maze.corners.last.position;
      engine.reportPlayerPosition('player-a', farCorner);
      rooms.tick(const Duration(hours: 2));
      engine.tick(const Duration(seconds: 1));
      expect(herder.position, isNot(herderRoom));
    });

    test('graft smell: hunters target a grafted player first within 3 rooms',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(5),
      );
      // Find a hunter room H with two neighbours n1 and m1, and a
      // room n2 one step past n1 that is not adjacent to m1 — so n1
      // is the unique first step toward n2.
      Vec3? h;
      Vec3? n1;
      Vec3? m1;
      Vec3? n2;
      for (final room in maze.rooms) {
        final neighbours = [
          for (final d in room.doors)
            if (maze.roomAt(room.position + d.offset) != null)
              room.position + d.offset,
        ];
        if (neighbours.length < 2) continue;
        var found = false;
        for (final a in neighbours) {
          for (final b in neighbours) {
            if (a == b) continue;
            final aRoom = maze.roomAt(a)!;
            for (final d in aRoom.doors) {
              final candidate = a + d.offset;
              if (candidate == room.position) continue;
              if (neighbours.contains(candidate)) continue;
              if (maze.roomAt(candidate) == null) continue;
              if (candidate.manhattanDistanceTo(b) <= 1) continue;
              h = room.position;
              n1 = a;
              m1 = b;
              n2 = candidate;
              found = true;
              break;
            }
            if (found) break;
          }
          if (found) break;
        }
        if (found) break;
      }
      expect(h, isNotNull);
      final hunter = engine.spawnCreature(CreatureKind.fetch, h!);
      engine.reportPlayerPosition('grafted', n2!);
      engine.reportPlayerPosition('plain', m1!);
      engine.noteGraftCarrier(
        'grafted',
        const GraftSmell(drawsHunters: true),
      );
      engine.tick(const Duration(seconds: 1));
      expect(hunter.position, n1);
    });

    test('hunters migrate outward after 75% of match length', () {
      // Migration is a 5%-per-minute roll; with a 60-minute tick the
      // roll is near-certain (1 - 0.95^60). The hunter starts in a
      // room with an outward neighbour (shell - 1), so a migration
      // step is possible.
      var sawOutward = false;
      for (var seed = 0; seed < 10; seed++) {
        final maze = MazeGenerator().generate();
        final rooms = RoomEngine(maze: maze);
        final engine = CreatureEngine(
          maze: maze,
          rooms: rooms,
          random: Random(seed),
        );
        Vec3? start;
        for (final room in maze.rooms) {
          if (room.type != RoomType.normal || room.shell < 3) continue;
          if (engine.creatures.any((c) => c.position == room.position)) {
            continue;
          }
          final hasOutward = room.doors.any((d) {
            final next = maze.roomAt(room.position + d.offset);
            return next != null && next.shell == room.shell - 1;
          });
          if (hasOutward) {
            start = room.position;
            break;
          }
        }
        expect(start, isNotNull);
        final hunter = engine.spawnCreature(CreatureKind.fetch, start!);
        final startShell = maze.roomAt(start)!.shell;
        // A player far away, so the hunter would otherwise step
        // inward toward them.
        engine.reportPlayerPosition(
          'player-a',
          maze.heartRooms.first.position,
        );
        rooms.tick(const Duration(minutes: 46));
        engine.tick(const Duration(minutes: 60));
        final afterShell = maze.roomAt(hunter.position)?.shell ?? startShell;
        if (afterShell < startShell) sawOutward = true;
      }
      expect(sawOutward, isTrue);
    });
  });

  group('transport chain', () {
    test('usher grab deposits 1-2 shells deeper and can be broken by '
        'standing still', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(6),
      );
      final usherRoom = _emptyNormalRoom(engine, maze, maxShell: 2);
      final usher = engine.spawnCreature(CreatureKind.usher, usherRoom);
      final usherShell = maze.roomAt(usherRoom)!.shell;
      final encounter = engine.enterRoom(
        usherRoom,
        playerId: 'player-a',
      );
      expect(encounter.kind, EncounterKind.usherGrab);
      expect(encounter.canBreakFree, isTrue);
      final destinationShell =
          maze.roomAt(encounter.destination!)!.shell;
      expect(destinationShell, greaterThanOrEqualTo(usherShell + 1));
      expect(destinationShell, lessThanOrEqualTo(usherShell + 2));
      expect(engine.marksFor('player-a'), isNotEmpty);

      final broken = engine.resolveUsherGrab(
        usher.id,
        'player-a',
        stoodStill: true,
      );
      expect(broken.brokeFree, isTrue);
      expect(broken.stunned, isTrue);
      expect(engine.usherStunned(usher.id), isTrue);

      // A stunned Usher cannot grab again.
      final again = engine.enterRoom(usherRoom, playerId: 'player-a');
      expect(again.kind, isNot(EncounterKind.usherGrab));

      // After one hidden-timer cycle the stun lifts and it grabs again.
      rooms.tick(const Duration(minutes: 8));
      engine.tick(const Duration(seconds: 1));
      expect(engine.usherStunned(usher.id), isFalse);
      final second = engine.enterRoom(usherRoom, playerId: 'player-a');
      expect(second.kind, EncounterKind.usherGrab);
      final held = engine.resolveUsherGrab(
        usher.id,
        'player-a',
        stoodStill: false,
      );
      expect(held.brokeFree, isFalse);
      expect(held.destination, second.destination);
    });

    test('pallbearer grab has no break-free and deposits adjacent to '
        'the Undertaker', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(7),
      );
      final room = _emptyNormalRoom(engine, maze, maxShell: 3);
      engine.spawnCreature(CreatureKind.pallbearer, room);
      final undertaker = engine.creatures.firstWhere(
        (c) => c.kind == CreatureKind.undertaker,
      );
      final encounter = engine.enterRoom(room, playerId: 'player-a');
      expect(encounter.kind, EncounterKind.pallbearerGrab);
      expect(encounter.canBreakFree, isFalse);
      expect(
        encounter.destination!.manhattanDistanceTo(undertaker.position),
        lessThanOrEqualTo(1),
      );
    });

    test('undertaker portals into the nightmare room; surviving spits '
        'the player out 1 shell deeper', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(8),
      );
      final room = _emptyNormalRoom(engine, maze);
      engine.spawnCreature(CreatureKind.undertaker, room);
      final encounter = engine.enterRoom(room, playerId: 'player-a');
      expect(encounter.kind, EncounterKind.undertakerPortal);
      expect(encounter.destination, engine.nightmareRoom);

      final nightmare = engine.enterRoom(
        engine.nightmareRoom,
        playerId: 'player-a',
      );
      expect(nightmare.kind, EncounterKind.nightmareRoom);
      expect(nightmare.nightmare, isNotNull);
      expect(nightmare.nightmare!.playerId, 'player-a');

      final entryShell = maze.roomAt(engine.nightmareRoom)!.shell;
      final out = engine.surviveNightmareRoom(
        'player-a',
        engine.nightmareRoom,
      );
      final expectedShell = entryShell + 1 > 6 ? 6 : entryShell + 1;
      expect(maze.roomAt(out)!.shell, expectedShell);
    });
  });

  group('nightmares', () {
    test('assembled from the player identity seed, deterministically',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(9),
      );
      final first = engine.assembleNightmare('player-a');
      final second = engine.assembleNightmare('player-a');
      expect(first.traits, second.traits);
      expect(first.seed, second.seed);
      expect(first.traits.length, inInclusiveRange(2, 3));
      expect(first.traits.toSet().length, first.traits.length);
    });

    test('the habit trait draws only at 10+ recorded moves', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(10),
      );
      for (var i = 0; i < 100; i++) {
        final nightmare = engine.assembleNightmare('fresh-$i');
        expect(nightmare.traits, isNot(contains(NightmareTrait.habit)));
      }
      var sawHabit = false;
      for (var i = 0; i < 100; i++) {
        for (var m = 0; m < 10; m++) {
          engine.recordMove(
            'moved-$i',
            turn: TurnDirection.left,
            pace: MovePace.walk,
            testedRoom: true,
          );
        }
        final nightmare = engine.assembleNightmare('moved-$i');
        if (nightmare.traits.contains(NightmareTrait.habit)) {
          sawHabit = true;
        }
      }
      expect(sawHabit, isTrue);
    });

    test('habitsTracked exposes the three tracked habits', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(11),
      );
      engine.recordMove(
        'player-a',
        turn: TurnDirection.left,
        pace: MovePace.run,
        testedRoom: true,
      );
      engine.recordMove(
        'player-a',
        turn: TurnDirection.left,
        pace: MovePace.run,
        testedRoom: false,
      );
      engine.recordMove(
        'player-a',
        turn: TurnDirection.right,
        pace: MovePace.walk,
        testedRoom: true,
      );
      final habits = engine.habitsFor('player-a')!;
      expect(habits.moves, 3);
      expect(habits.leftTurns, 2);
      expect(habits.rightTurns, 1);
      expect(habits.runs, 2);
      expect(habits.walks, 1);
      expect(habits.tests, 2);
      expect(habits.barges, 1);
      expect(habits.turnBias, 'left');
      expect(habits.paceBias, 'runner');
      expect(habits.approachBias, 'tester');
      expect(engine.habitsTracked, contains('player-a'));
    });

    test('no item or ability counters a nightmare: the trait pool has '
        'exactly 8 traits', () {
      expect(NightmareTrait.values, hasLength(8));
    });
  });

  group('bosses', () {
    test('bosses wait in their rooms until lurking starts', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(12),
      );
      for (final boss in engine.bosses) {
        expect(boss.state, BossState.waiting);
        expect(
          engine.creatureById(boss.creatureId)!.position,
          boss.roomPosition,
        );
      }
      engine.reportPlayerPosition(
        'player-a',
        maze.corners.first.position,
      );
      rooms.tick(const Duration(minutes: 48));
      engine.tick(const Duration(seconds: 1));
      for (final boss in engine.bosses) {
        expect(boss.state, BossState.lurking);
      }
    });

    test('lurking bosses spawn at most 2 minions, hunter kinds only',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(13),
      );
      engine.reportPlayerPosition(
        'player-a',
        maze.corners.first.position,
      );
      rooms.tick(const Duration(minutes: 48));
      for (var i = 0; i < 5; i++) {
        engine.tick(const Duration(seconds: 1));
      }
      for (final boss in engine.bosses) {
        expect(boss.minionIds.length, lessThanOrEqualTo(2));
        expect(boss.minionIds, isNotEmpty);
        for (final id in boss.minionIds) {
          final minion = engine.creatureById(id)!;
          expect(minion.role, CreatureRole.hunter);
        }
      }
    });

    test('theft alerts all bosses: lurking starts at 60% instead of 80%',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(14),
      );
      engine.reportPlayerPosition(
        'player-a',
        maze.corners.first.position,
      );
      engine.noteGraftTheft();
      expect(engine.theftAlerted, isTrue);
      rooms.tick(const Duration(minutes: 36));
      engine.tick(const Duration(seconds: 1));
      for (final boss in engine.bosses) {
        expect(boss.state, BossState.lurking);
      }
    });

    test('unique abilities resolve and their timed effects are tracked',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(15),
      );
      engine.reportPlayerPosition(
        'player-a',
        maze.corners.first.position,
      );
      for (final boss in engine.bosses) {
        final use = engine.useUniqueAbility(
          boss.creatureId,
          targetPlayerId: 'player-a',
          counter: 'specimen-counter',
        );
        expect(use.ability, abilityFor(boss.identity));
        expect(use.description, isNotEmpty);
        switch (boss.ability) {
          case BossAbility.unmap:
            expect(engine.isUnmapped('player-a'), isTrue);
            expect(use.expiresAt, isNotNull);
          case BossAbility.seal:
            expect(engine.isSealed(boss.roomPosition), isTrue);
          case BossAbility.birth:
            expect(use.minionsSpawned, hasLength(2));
          case BossAbility.catalogue:
            expect(
              engine.cataloguedCountersFor('player-a'),
              contains('specimen-counter'),
            );
          case BossAbility.prune:
          case BossAbility.wake:
          case BossAbility.bloom:
          case BossAbility.survey:
          case BossAbility.trapMastery:
            break;
        }
      }
      final trapMasterUse = engine.useUniqueAbility(
        engine.trapMaster!.creatureId,
      );
      expect(trapMasterUse.ability, BossAbility.trapMastery);
    });

    test('the Trap Master guards the portal gem until killed', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(16),
      );
      expect(engine.portalGemGuarded, isTrue);
      expect(engine.canAccessPortalGem('player-a'), isFalse);
      final result = engine.recordKill(
        engine.trapMaster!.creatureId,
        killerId: 'player-a',
      );
      expect(result.event.kind, XpEventKind.bossKilled);
      expect(engine.portalGemGuarded, isFalse);
      expect(engine.canAccessPortalGem('player-a'), isTrue);
    });

    test('the Trap Master re-arms hazards only via HazardEngine.rearm',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final hazards = HazardEngine(maze: maze, rooms: rooms);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        hazards: hazards,
        random: Random(17),
      );
      Vec3? spent;
      for (final room in maze.rooms.where((r) => r.isHazard)) {
        final hit = hazards.enterRoom(room.position);
        if (hit != null) {
          spent = room.position;
          // Damage-over-time kinds spend only when the entrant leaves.
          hazards.leaveRoom(room.position);
          break;
        }
      }
      expect(spent, isNotNull);
      expect(hazards.isArmed(spent!), isFalse);
      engine.tick(const Duration(seconds: 1));
      expect(hazards.isArmed(spent), isTrue);
    });

    test('the Trap Master places a new trap where players frequent',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final hazards = HazardEngine(maze: maze, rooms: rooms);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        hazards: hazards,
        random: Random(18),
      );
      final room = maze.rooms.first.position;
      for (var i = 0; i < 3; i++) {
        engine.reportPlayerPosition('player-a', room);
      }
      engine.tick(const Duration(seconds: 1));
      expect(hazards.placedTrapAt(room), isNotNull);
    });

    test('a rare boss drops a relic on defeat (Adept+, ~1 in 8)', () {
      Boss? rare;
      CreatureEngine? rareEngine;
      for (var seed = 0; seed < 100; seed++) {
        final maze = MazeGenerator().generate(band: DifficultyBand.adept);
        final rooms = RoomEngine(maze: maze);
        final engine = CreatureEngine(
          maze: maze,
          rooms: rooms,
          random: Random(seed),
        );
        if (engine.rareBoss != null) {
          rare = engine.rareBoss;
          rareEngine = engine;
          break;
        }
      }
      expect(rare, isNotNull);
      expect(rare!.relicDrop, isNotNull);
      expect(
        rare.identity,
        isIn([BossIdentity.rootmother, BossIdentity.paleSurveyor]),
      );
      final result = rareEngine!.recordKill(
        rare.creatureId,
        killerId: 'player-a',
      );
      expect(result.relic, rare.relicDrop);
      expect(result.event.kind, XpEventKind.bossKilled);
      expect(result.event.detail, contains('relic:'));
    });

    test('no rare boss rolls below Adept', () {
      for (var seed = 0; seed < 20; seed++) {
        final maze = MazeGenerator().generate(band: DifficultyBand.novice);
        final rooms = RoomEngine(maze: maze);
        final engine = CreatureEngine(
          maze: maze,
          rooms: rooms,
          random: Random(seed),
        );
        expect(engine.rareBoss, isNull);
      }
    });
  });

  group('the Double', () {
    test('stage machine: fresh smaller bar per stage, thresholds at '
        'quarters', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(19),
      );
      final room = _emptyNormalRoom(engine, maze);
      final double = engine.spawnCreature(CreatureKind.theDouble, room);
      var state = engine.doubleState(double.id)!;
      expect(state.stage, 1);
      expect(state.stageMaxHp, 100);
      expect(state.stageHp, 100);
      expect(state.form, startsWith('boss:'));
      final firstForm = state.form;

      var result = engine.damageCreature(
        double.id,
        25,
        dealerId: 'player-a',
      );
      expect(result.doubleStageChanged, isTrue);
      state = result.doubleStage!;
      expect(state.stage, 2);
      expect(state.stageMaxHp, 75);
      expect(state.stageHp, 75);
      expect(state.form, startsWith('boss:'));
      expect(state.form, isNot(firstForm));

      result = engine.damageCreature(double.id, 25, dealerId: 'player-a');
      state = result.doubleStage!;
      expect(state.stage, 3);
      expect(state.stageMaxHp, 50);
      expect(state.stageHp, 50);
      expect(state.form, 'player (Usher swap)');

      result = engine.damageCreature(double.id, 25, dealerId: 'player-b');
      state = result.doubleStage!;
      expect(state.stage, 4);
      expect(state.stageMaxHp, 25);
      expect(state.stageHp, 25);
      expect(state.form, 'player:player-a');
      expect(state.topDamagePlayerId, 'player-a');

      result = engine.damageCreature(double.id, 25, dealerId: 'player-a');
      expect(result.died, isTrue);
      expect(result.hpRemaining, 0);
    });

    test('usher swap: success swaps the player deeper, failure costs '
        'damage and becomes the top-damage player', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(20),
      );
      final room = _emptyNormalRoom(engine, maze);
      final double = engine.spawnCreature(CreatureKind.theDouble, room);
      engine.damageCreature(double.id, 50, dealerId: 'player-a');
      final roomShell = maze.roomAt(room)!.shell;
      final success = engine.attemptDoubleSwap(
        double.id,
        'player-a',
        swapSucceeds: true,
      );
      expect(success.swapped, isTrue);
      expect(success.damageTaken, 0);
      expect(
        maze.roomAt(success.destination!)!.shell,
        greaterThanOrEqualTo(roomShell),
      );

      final double2 = engine.spawnCreature(CreatureKind.theDouble, room);
      engine.damageCreature(double2.id, 50, dealerId: 'player-a');
      final failure = engine.attemptDoubleSwap(
        double2.id,
        'player-b',
        swapSucceeds: false,
      );
      expect(failure.swapped, isFalse);
      expect(failure.damageTaken, 10);
      final state = engine.doubleState(double2.id)!;
      expect(state.form, 'player:player-a');
      expect(state.cumulativeDamage, 60);
    });
  });

  group('mimic family', () {
    test('extra: misdirection, burst reveal, player-dependent panic',
        () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(21),
      );
      final room = _emptyNormalRoom(engine, maze);
      final extra = engine.spawnCreature(
        CreatureKind.extra,
        room,
        mimickedPlayerId: 'player-a',
      );
      final (mimicked, disguised) = engine.extraInfo(extra.id)!;
      expect(mimicked, 'player-a');
      expect(disguised, isTrue);
      final encounter = engine.enterRoom(room, playerId: 'player-a');
      expect(encounter.kind, EncounterKind.extraMimic);
      expect(encounter.misdirection, isNotNull);
      expect(engine.burstReveal(extra.id), isTrue);
      expect(engine.burstReveal(extra.id), isFalse);
      expect(engine.extraInfo(extra.id)!.$2, isFalse);
      expect(engine.panicFor('player-a'), engine.panicFor('player-a'));
      expect(
        engine.misdirect(extra.id),
        isIn([Misdirection.awayFromUseful, Misdirection.towardDanger]),
      );
    });

    test('mannequin: seeing one triggers horde mode; observed ones '
        'freeze', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(22),
      );
      final room = _emptyNormalRoom(engine, maze);
      final mannequin = engine.spawnCreature(CreatureKind.mannequin, room);
      final encounter = engine.enterRoom(room, playerId: 'player-a');
      expect(encounter.kind, EncounterKind.mannequinSeen);
      expect(engine.hordeTargets, contains('player-a'));

      engine.observeMannequin(mannequin.id, true);
      expect(engine.mannequinObserved(mannequin.id), isTrue);
      final farCorner = maze.corners
          .map((c) => c.position)
          .firstWhere((p) => p != room);
      engine.reportPlayerPosition('player-a', farCorner);
      engine.tick(const Duration(seconds: 1));
      expect(mannequin.position, room);

      engine.observeMannequin(mannequin.id, false);
      engine.tick(const Duration(seconds: 1));
      expect(mannequin.position, isNot(room));
    });

    test('changeling changes form; doppelganger mimics the team', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(23),
      );
      final room = _emptyNormalRoom(engine, maze);
      final changeling = engine.spawnCreature(
        CreatureKind.changeling,
        room,
      );
      final form = engine.changeChangelingForm(changeling.id);
      expect(
        form,
        anyOf([
          'companion',
          startsWith('player:'),
          startsWith('creature:'),
        ]),
      );
      expect(engine.changelingForm(changeling.id), form);

      engine.reportPlayerPosition('player-a', maze.corners.first.position);
      engine.reportPlayerPosition('player-b', maze.corners.last.position);
      final doppel = engine.creatures.firstWhere(
        (c) => c.kind == CreatureKind.doppelganger,
      );
      expect(engine.doppelgangerTarget(doppel.id), 'team');
    });

    test('samesies replays the player last game actions', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(24),
      );
      engine.recordPlayerAction('player-a', 'opened the north door');
      engine.recordPlayerAction('player-a', 'probed the floor');
      engine.recordPlayerAction('player-a', 'ran east');
      expect(engine.samesiesReplay('player-a'), [
        'opened the north door',
        'probed the floor',
        'ran east',
      ]);
      final room = _emptyNormalRoom(engine, maze);
      engine.spawnCreature(
        CreatureKind.samesies,
        room,
        mimickedPlayerId: 'player-a',
      );
      final encounter = engine.enterRoom(room, playerId: 'player-a');
      expect(encounter.kind, EncounterKind.samesiesReplay);
      expect(encounter.replayedActions, hasLength(3));
    });
  });

  group('heart holds, kills, and errors', () {
    test('congregations are dormant until a heart hold begins', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(25),
      );
      final heart = maze.heartRooms.first.position;
      final before = engine.enterRoom(heart, playerId: 'player-a');
      expect(before.kind, EncounterKind.none);
      engine.beginHeartHold();
      expect(engine.heartHoldActive, isTrue);
      final during = engine.enterRoom(heart, playerId: 'player-a');
      expect(during.kind, EncounterKind.congregationAttack);
      expect(during.damage, CreatureEngine.congregationAttackDamage);
      rooms.tick(const Duration(minutes: 1));
      expect(engine.congregationPower, closeTo(1.1, 0.001));
    });

    test('recordKill emits XP events and removes the creature', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(26),
      );
      final threshold = engine.creatures.firstWhere(
        (c) => c.kind == CreatureKind.threshold,
      );
      final kill = engine.recordKill(
        threshold.id,
        killerId: 'player-a',
      );
      expect(kill.event.kind, XpEventKind.creatureKilled);
      expect(kill.event.playerId, 'player-a');
      expect(engine.creatureById(threshold.id), isNull);
      expect(engine.xpEvents, contains(kill.event));

      final other = engine.creatures.firstWhere(
        (c) => c.kind == CreatureKind.siphon,
      );
      final companionKill = engine.recordKill(
        other.id,
        killerId: 'player-a',
        companionKill: true,
      );
      expect(companionKill.event.kind, XpEventKind.companionKilled);

      final boss = engine.bosses.first;
      final bossKill = engine.recordKill(
        boss.creatureId,
        killerId: 'player-a',
      );
      expect(bossKill.event.kind, XpEventKind.bossKilled);
      expect(boss.state, BossState.dead);
    });

    test('damageCreature reduces HP and reports death at 0', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(27),
      );
      final creature = engine.creatures.firstWhere(
        (c) => c.kind == CreatureKind.threshold,
      );
      final startHp = creature.hp;
      final result = engine.damageCreature(creature.id, 10);
      expect(result.hpRemaining, startHp - 10);
      expect(result.died, isFalse);
      final lethal = engine.damageCreature(creature.id, startHp);
      expect(lethal.died, isTrue);
      expect(lethal.hpRemaining, 0);
    });

    test('sharesRoom reports co-location', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(28),
      );
      final creature = engine.creatures.first;
      expect(engine.sharesRoom(creature.id, creature.position), isTrue);
      expect(engine.sharesRoom(creature.id, maze.corners.first.position),
          isFalse);
    });

    test('invalid positions and ids throw ArgumentError', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = CreatureEngine(
        maze: maze,
        rooms: rooms,
        random: Random(29),
      );
      final empty = _emptyCell(maze);
      expect(
        () => engine.enterRoom(empty, playerId: 'player-a'),
        throwsArgumentError,
      );
      expect(
        () => engine.spawnCreature(CreatureKind.fetch, empty),
        throwsArgumentError,
      );
      expect(
        () => engine.reportPlayerPosition('player-a', empty),
        throwsArgumentError,
      );
      expect(() => engine.damageCreature('nope', 5), throwsArgumentError);
      expect(
        () => engine.recordKill('nope', killerId: 'player-a'),
        throwsArgumentError,
      );
      expect(
        () => engine.tick(const Duration(seconds: -1)),
        throwsArgumentError,
      );
    });
  });
}
