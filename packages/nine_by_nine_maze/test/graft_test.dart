import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

void main() {
  group('Graft catalogue', () {
    test('nine grafts, three per family, levels by band', () {
      expect(GraftCatalogue.all, hasLength(9));
      for (final family in GraftFamily.values) {
        expect(
          GraftCatalogue.all.where((g) => g.family == family),
          hasLength(3),
        );
      }
      expect(GraftCatalogue.byId('farseeing')?.name, 'Farseeing');
      expect(GraftCatalogue.byId('keen-ear')?.family, GraftFamily.sight);
      expect(GraftCatalogue.byId('soft-step')?.family, GraftFamily.movement);
      expect(
        GraftCatalogue.byId('thick-skin')?.family,
        GraftFamily.resistance,
      );
      expect(GraftCatalogue.byId('nope'), isNull);
      // Level is take-difficulty by band: beginner 3, intermediate 2,
      // veteran 1 (RULED, Kiro Dec 1).
      expect(Graft.levelForShell(1), 3);
      expect(Graft.levelForShell(2), 3);
      expect(Graft.levelForShell(3), 2);
      expect(Graft.levelForShell(4), 2);
      expect(Graft.levelForShell(5), 1);
      expect(Graft.levelForShell(6), 1);
    });

    test('smell by family: Sight draws the Extra, Movement the '
        'Threshold, Resistance the hunters', () {
      expect(
        GraftEngine.smellFor(GraftFamily.sight),
        const GraftSmell(attractedKind: CreatureKind.extra),
      );
      expect(
        GraftEngine.smellFor(GraftFamily.movement),
        const GraftSmell(attractedKind: CreatureKind.threshold),
      );
      expect(
        GraftEngine.smellFor(GraftFamily.resistance),
        const GraftSmell(drawsHunters: true),
      );
    });
  });

  group('GraftEngine', () {
    test('the secret ability is one of three enhancements, in a boss room',
        () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(0));
      final secret = engine.secretAbility!;
      expect(
        secret.enhancement,
        isIn(SecretEnhancement.values),
      );
      expect(
        maze.bossRooms.map((r) => r.position),
        contains(secret.bossRoom),
      );
    });

    test('one graft per match: a second found graft cannot be taken '
        'but can be gifted', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(1));
      final room = maze.rooms.first.position;
      engine.findGraft('player-a', GraftCatalogue.farseeing, room);
      final taken = engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.cleanKill,
      );
      expect(taken, isNotNull);
      expect(taken!.take, GraftTake.cleanKill);
      expect(taken.heightened, isFalse);
      expect(taken.completionsRequired, 1);
      expect(engine.carriedGraft('player-a'), taken);

      engine.findGraft('player-a', GraftCatalogue.softStep, room);
      final second = engine.takeGraft(
        'player-a',
        'soft-step',
        take: GraftTake.cleanKill,
      );
      expect(second, isNull);

      final gifted = engine.giftGraft('player-a', 'player-b', 'soft-step');
      expect(gifted, isNotNull);
      expect(gifted!.giftedTo, 'player-b');
      final takenByB = engine.takeGraft(
        'player-b',
        'soft-step',
        take: GraftTake.cleanKill,
      );
      expect(takenByB, isNotNull);
      expect(engine.carriedGraft('player-b')?.graft.id, 'soft-step');
    });

    test('clean kill emits graftTakenClean; a sigil earns in one '
        'completion', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(2));
      final room = maze.rooms.first.position;
      engine.findGraft('player-a', GraftCatalogue.farseeing, room);
      engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.cleanKill,
      );
      expect(
        engine.xpEvents.map((e) => e.kind),
        contains(XpEventKind.graftTakenClean),
      );
      final sigil = engine.completeChallenge('player-a');
      expect(sigil, isNotNull);
      expect(sigil!.graftId, 'farseeing');
      expect(engine.sigilsFor('player-a'), contains(sigil));
      expect(engine.completeChallenge('nobody'), isNull);
    });

    test('steal: heightened with negatives, theft alerts, hostility '
        'in the thief band; sigil takes two completions', () {
      final maze = MazeGenerator().generate();
      final rooms = RoomEngine(maze: maze);
      final engine = GraftEngine(
        maze: maze,
        rooms: rooms,
        random: Random(3),
      );
      final bossRoom = maze.bossRooms.first;
      engine.findGraft(
        'player-a',
        GraftCatalogue.farseeing,
        bossRoom.position,
      );
      final stolen = engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.stolen,
        bossCreatureId: 'boss-0',
        bossShell: bossRoom.shell,
      );
      expect(stolen, isNotNull);
      expect(stolen!.take, GraftTake.stolen);
      expect(stolen.stolenState, StolenGraftState.live);
      expect(stolen.heightened, isTrue);
      expect(stolen.completionsRequired, 2);
      expect(engine.theftAlerted, isTrue);
      expect(
        engine.xpEvents.map((e) => e.kind),
        contains(XpEventKind.graftStolen),
      );
      final band = BossBand.bandForShell(bossRoom.shell).name;
      final hostility = engine.hostilityByBand[band]!;
      expect(hostility.extraHunterSpawnsPerCycle, 1);
      expect(hostility.hazardPointsBonus, 10);

      // A heightened graft's sigil takes two completions.
      expect(engine.completeChallenge('player-a'), isNull);
      final sigil = engine.completeChallenge('player-a');
      expect(sigil, isNotNull);
      expect(engine.sigilsFor('player-a'), hasLength(1));
    });

    test('others kill the boss: frenzy ends, graft goes INERT', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(4));
      final room = maze.rooms.first.position;
      engine.findGraft('player-a', GraftCatalogue.farseeing, room);
      engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.stolen,
        bossCreatureId: 'boss-0',
        bossShell: 2,
      );
      final outcome = engine.resolveBossKill(
        bossCreatureId: 'boss-0',
        killerId: 'player-b',
        bossShell: 2,
      );
      expect(outcome.frenzyEnded, isTrue);
      expect(outcome.graftBecame, StolenGraftState.inert);
      expect(outcome.event.kind, XpEventKind.bossKilled);
      final carried = engine.carriedGraft('player-a')!;
      expect(carried.stolenState, StolenGraftState.inert);
      expect(carried.heightened, isFalse);
      expect(engine.hostilityByBand, isEmpty);
    });

    test('thief kills own boss: graft becomes CHARGED 2x', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(5));
      final room = maze.rooms.first.position;
      engine.findGraft('player-a', GraftCatalogue.farseeing, room);
      engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.stolen,
        bossCreatureId: 'boss-0',
        bossShell: 2,
      );
      final outcome = engine.resolveBossKill(
        bossCreatureId: 'boss-0',
        killerId: 'player-a',
        bossShell: 2,
      );
      expect(outcome.frenzyEnded, isTrue);
      expect(outcome.graftBecame, StolenGraftState.charged);
      final carried = engine.carriedGraft('player-a')!;
      expect(carried.stolenState, StolenGraftState.charged);
      expect(carried.charged, isTrue);
      expect(carried.heightened, isTrue);
      expect(engine.hostilityByBand, isEmpty);
    });

    test('boss kill with no stolen graft changes nothing', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(6));
      final outcome = engine.resolveBossKill(
        bossCreatureId: 'boss-0',
        killerId: 'player-a',
      );
      expect(outcome.frenzyEnded, isFalse);
      expect(outcome.graftBecame, isNull);
      expect(outcome.event.kind, XpEventKind.bossKilled);
    });

    test('escape with a stolen graft: permanent effects, boss targets '
        'everybody, worth more than a clean kill', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(7));
      final room = maze.rooms.first.position;
      engine.findGraft('player-a', GraftCatalogue.farseeing, room);
      engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.stolen,
        bossCreatureId: 'boss-0',
        bossShell: 2,
      );
      final event = engine.escapeWithGraft('player-a');
      expect(event, isNotNull);
      expect(event!.kind, XpEventKind.escapedWithGraft);
      expect(engine.bossTargetsEveryone, isTrue);
      expect(
        engine.carriedGraft('player-a')!.stolenState,
        StolenGraftState.escapedWith,
      );
      expect(engine.xpEvents, contains(event));
      expect(engine.escapeWithGraft('player-b'), isNull);
    });

    test('fading on exit: a charged graft becomes a cooled trophy; '
        'a clean graft leaves nothing; sigils stay', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(8));
      final room = maze.rooms.first.position;

      // Charged path.
      engine.findGraft('player-a', GraftCatalogue.farseeing, room);
      engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.stolen,
        bossCreatureId: 'boss-0',
        bossShell: 2,
      );
      engine.resolveBossKill(
        bossCreatureId: 'boss-0',
        killerId: 'player-a',
      );
      engine.completeChallenge('player-a');
      engine.completeChallenge('player-a');
      expect(engine.sigilsFor('player-a'), hasLength(1));
      final trophy = engine.fadeOnExit('player-a');
      expect(trophy, isNotNull);
      expect(trophy!.graftId, 'farseeing');
      expect(trophy.take, GraftTake.stolen);
      expect(trophy.aura, isNotEmpty);
      expect(trophy.chargeCooled, isTrue);
      expect(engine.carriedGraft('player-a'), isNull);
      expect(engine.sigilsFor('player-a'), hasLength(1));

      // Clean path leaves nothing behind.
      engine.findGraft('player-b', GraftCatalogue.softStep, room);
      engine.takeGraft(
        'player-b',
        'soft-step',
        take: GraftTake.cleanKill,
      );
      expect(engine.fadeOnExit('player-b'), isNull);
      expect(engine.fadeOnExit('nobody'), isNull);
    });

    test('sigil detection: ~4 rooms through doors, never in boss rooms',
        () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(9));
      final from = maze.corners.first.position;
      engine.findGraft('player-a', GraftCatalogue.farseeing, from);
      engine.takeGraft(
        'player-a',
        'farseeing',
        take: GraftTake.cleanKill,
      );
      engine.completeChallenge('player-a');

      // Same room: detected.
      expect(
        engine.sigilDetects(
          playerId: 'player-a',
          from: from,
          graftPosition: from,
          inBossRoom: false,
        ),
        isTrue,
      );
      // A far corner: not detected.
      final far = maze.corners.last.position;
      expect(
        engine.sigilDetects(
          playerId: 'player-a',
          from: from,
          graftPosition: far,
          inBossRoom: false,
        ),
        isFalse,
      );
      // Boss-room abilities are invisible to sigils, even adjacent.
      expect(
        engine.sigilDetects(
          playerId: 'player-a',
          from: from,
          graftPosition: from,
          inBossRoom: true,
        ),
        isFalse,
      );
      // No sigils, no detection.
      expect(
        engine.sigilDetects(
          playerId: 'player-b',
          from: from,
          graftPosition: from,
          inBossRoom: false,
        ),
        isFalse,
      );
    });

    test('findGraft throws on an empty cell; takeGraft returns null '
        'for an unfound graft', () {
      final maze = MazeGenerator().generate();
      final engine = GraftEngine(maze: maze, random: Random(10));
      Vec3? empty;
      for (var x = 0; x < 13 && empty == null; x++) {
        for (var y = 0; y < 13 && empty == null; y++) {
          for (var z = 0; z < 13 && empty == null; z++) {
            final position = Vec3(x, y, z);
            if (maze.roomAt(position) == null) empty = position;
          }
        }
      }
      expect(empty, isNotNull);
      expect(
        () => engine.findGraft(
          'player-a',
          GraftCatalogue.farseeing,
          empty!,
        ),
        throwsArgumentError,
      );
      expect(
        engine.takeGraft(
          'player-a',
          'farseeing',
          take: GraftTake.cleanKill,
        ),
        isNull,
      );
      expect(engine.giftGraft('player-a', 'player-b', 'farseeing'), isNull);
    });

    test('heightened negatives are all three, as ruled', () {
      const negatives = HeightenedNegatives();
      expect(negatives.louderToEverySensor, isTrue);
      expect(negatives.attentionRateMultiplier, 2.0);
      expect(negatives.sigilCompletionsRequired, 2);
    });
  });
}
