import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

void main() {
  const entrance = Vec3(1, 1, 1);
  const exit = Vec3(3, 1, 1);

  PortalEngine engine(DifficultyBand band, {int seed = 1}) =>
      PortalEngine(band: band, random: Random(seed));

  group('cost (RULED Dec 1: portal gem + 10 HP, 15 at Ultimate)', () {
    test('HP cost is 10 below Ultimate', () {
      for (final band in [
        DifficultyBand.novice,
        DifficultyBand.adept,
        DifficultyBand.master,
      ]) {
        expect(engine(band).hpCost, 10, reason: '$band');
      }
    });

    test('HP cost is 15 at Ultimate', () {
      expect(engine(DifficultyBand.ultimate).hpCost, 15);
    });

    test('a passage spends exactly one portal gem', () {
      final e = engine(DifficultyBand.novice)
        ..addPortal(entrance: entrance, exit: exit);
      final result = e.usePortal(entrance, portalGems: 3, currentHp: 100);
      expect(result, isNotNull);
      expect(result!.portalGemsSpent, 1);
      expect(result.hpCost, 10);
    });

    test('Ultimate passage charges 15 HP', () {
      final e = engine(DifficultyBand.ultimate)
        ..addPortal(entrance: entrance, exit: exit);
      final result = e.usePortal(entrance, portalGems: 1, currentHp: 100);
      expect(result!.hpCost, 15);
    });

    test('no portal gem, no passage — and the portal stays live', () {
      final e = engine(DifficultyBand.novice)
        ..addPortal(entrance: entrance, exit: exit);
      expect(e.usePortal(entrance, portalGems: 0, currentHp: 100), isNull);
      expect(e.isLive(entrance), isTrue);
    });

    test('HP that cannot cover the cost refuses the passage', () {
      final e = engine(DifficultyBand.novice)
        ..addPortal(entrance: entrance, exit: exit);
      expect(e.usePortal(entrance, portalGems: 1, currentHp: 10), isNull);
      expect(e.isLive(entrance), isTrue);
      expect(e.usePortal(entrance, portalGems: 1, currentHp: 11), isNotNull);
    });
  });

  group('the gamble (RULED Nov 30: destination hidden)', () {
    test('exit and kind are hidden while the portal is live', () {
      final e = engine(DifficultyBand.novice);
      final portal = e.addPortal(
        entrance: entrance,
        exit: exit,
        exitKind: PortalExitKind.nightmare,
      );
      expect(portal.exit, isNull);
      expect(portal.exitKind, isNull);
    });

    test('stepping through reveals a safe room', () {
      final e = engine(DifficultyBand.novice);
      final portal = e.addPortal(
        entrance: entrance,
        exit: exit,
        exitKind: PortalExitKind.safe,
      );
      final result = e.usePortal(entrance, portalGems: 1, currentHp: 100);
      expect(result!.exit, exit);
      expect(result.exitKind, PortalExitKind.safe);
      expect(portal.exit, exit);
      expect(portal.exitKind, PortalExitKind.safe);
    });

    test('stepping through reveals a nightmare room', () {
      final e = engine(DifficultyBand.novice);
      final portal = e.addPortal(
        entrance: entrance,
        exit: exit,
        exitKind: PortalExitKind.nightmare,
      );
      final result = e.usePortal(entrance, portalGems: 1, currentHp: 100);
      expect(result!.exit, exit);
      expect(result.exitKind, PortalExitKind.nightmare);
      expect(portal.exitKind, PortalExitKind.nightmare);
    });

    test('rolled portals land on both outcomes over many seeds', () {
      final kinds = <PortalExitKind>{};
      for (var seed = 0; seed < 50; seed++) {
        final e = engine(DifficultyBand.novice, seed: seed)
          ..addPortal(entrance: entrance, exit: exit);
        kinds.add(
          e.usePortal(entrance, portalGems: 1, currentHp: 100)!.exitKind,
        );
      }
      expect(kinds, {PortalExitKind.safe, PortalExitKind.nightmare});
    });

    test('safe odds tilt against the player as band rises (UNRULED)', () {
      expect(engine(DifficultyBand.novice).safeChance, closeTo(2 / 3, 1e-9));
      expect(engine(DifficultyBand.adept).safeChance, closeTo(2 / 3, 1e-9));
      expect(engine(DifficultyBand.master).safeChance, closeTo(1 / 2, 1e-9));
      expect(engine(DifficultyBand.ultimate).safeChance, closeTo(1 / 3, 1e-9));
    });
  });

  group('one-way and dark after use', () {
    test('a used portal cannot be used again', () {
      final e = engine(DifficultyBand.novice)
        ..addPortal(entrance: entrance, exit: exit);
      expect(e.usePortal(entrance, portalGems: 2, currentHp: 100), isNotNull);
      expect(e.isLive(entrance), isFalse);
      expect(e.usePortal(entrance, portalGems: 2, currentHp: 100), isNull);
    });

    test('the exit room holds no way back', () {
      final e = engine(DifficultyBand.novice)
        ..addPortal(entrance: entrance, exit: exit);
      expect(e.portalAt(exit), isNull);
      expect(e.usePortal(exit, portalGems: 1, currentHp: 100), isNull);
    });

    test('no portal at a room means no passage', () {
      final e = engine(DifficultyBand.novice);
      expect(e.portalAt(entrance), isNull);
      expect(e.isLive(entrance), isFalse);
      expect(e.usePortal(entrance, portalGems: 1, currentHp: 100), isNull);
    });
  });
}
