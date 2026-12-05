import 'dart:math';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

void main() {
  group('Hotbar', () {
    test('five slots, no more', () {
      expect(Hotbar.slots, 5);
      final hotbar = Hotbar();
      expect(hotbar.items, hasLength(5));
      expect(hotbar.isFull, isFalse);
      expect(hotbar.freeSlots, 5);
    });

    test('add fills the first empty slot; a full hotbar refuses', () {
      final hotbar = Hotbar();
      for (var i = 0; i < 5; i++) {
        expect(
          hotbar.add(const Item(kind: ItemKind.bait, usesLeft: 1)),
          isTrue,
        );
      }
      expect(hotbar.isFull, isTrue);
      expect(hotbar.freeSlots, 0);
      expect(
        hotbar.add(const Item(kind: ItemKind.bait, usesLeft: 1)),
        isFalse,
      );
    });

    test('take removes and returns the item; slotOfKind finds kinds', () {
      final hotbar = Hotbar();
      hotbar.add(const Item(kind: ItemKind.pruningTool, usesLeft: 3));
      hotbar.add(const Item(kind: ItemKind.bait, usesLeft: 1));
      expect(hotbar.slotOfKind(ItemKind.bait), 1);
      expect(hotbar.findKind(ItemKind.pruningTool)?.usesLeft, 3);
      expect(hotbar.take(1)?.kind, ItemKind.bait);
      expect(hotbar[1], isNull);
      expect(hotbar.slotOfKind(ItemKind.bait), isNull);
    });

    test('use drops uses by one and leaves the hotbar at zero', () {
      final hotbar = Hotbar();
      hotbar.add(const Item(kind: ItemKind.markingTool, usesLeft: 2));
      final first = hotbar.use(0);
      expect(first.result, ItemUseResult.used);
      expect(first.usesLeft, 1);
      final second = hotbar.use(0);
      expect(second.result, ItemUseResult.spent);
      expect(hotbar[0], isNull);
      expect(
        hotbar.use(0).result,
        ItemUseResult.nothingToUse,
      );
    });

    test('spend leaves a spent item in the slot (dead weight)', () {
      final hotbar = Hotbar();
      hotbar.add(const Item(kind: ItemKind.pruningTool, usesLeft: 1));
      final spent = hotbar.spend(0);
      expect(spent.result, ItemUseResult.spent);
      expect(spent.usesLeft, 0);
      // Still there: a spent tool takes a hotbar slot until dropped.
      expect(hotbar[0], isNotNull);
      expect(hotbar[0]!.usesLeft, 0);
    });

    test('bad slots throw', () {
      final hotbar = Hotbar();
      expect(() => hotbar[5], throwsArgumentError);
      expect(() => hotbar.take(-1), throwsArgumentError);
      expect(() => hotbar.use(9), throwsArgumentError);
    });

    test('families: gear vs lore', () {
      expect(
        const Item(kind: ItemKind.pruningTool, usesLeft: 3).family,
        ItemFamily.gear,
      );
      expect(
        const Item(kind: ItemKind.keycard, usesLeft: 1).family,
        ItemFamily.gear,
      );
      expect(
        const Item(kind: ItemKind.tablet, usesLeft: 1).family,
        ItemFamily.lore,
      );
      expect(
        const Item(kind: ItemKind.specimen, usesLeft: 1).family,
        ItemFamily.lore,
      );
      expect(
        const Item(kind: ItemKind.remains, usesLeft: 1).family,
        ItemFamily.lore,
      );
    });
  });

  group('Pickup and the full-hotbar rule', () {
    test('walk-over takes floor items until the hotbar fills', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final generated = s.items.floorItems(room).length;
      // Drop three baits in the room via another player's hotbar.
      final donor = s.items.hotbarFor('donor');
      for (var i = 0; i < 3; i++) {
        donor.add(const Item(kind: ItemKind.bait, usesLeft: 1));
        s.items.drop('donor', donor.slotOfKind(ItemKind.bait)!, room);
      }
      expect(s.items.floorItems(room), hasLength(generated + 3));
      final outcome = s.items.walkOver('p', room);
      expect(outcome.taken, hasLength(generated + 3));
      expect(outcome.left, isEmpty);
      expect(s.items.floorItems(room), isEmpty);
    });

    test('a walked-over item stays on the floor when the hotbar is full',
        () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final generated = s.items.floorItems(room).length;
      final donor = s.items.hotbarFor('donor');
      donor.add(const Item(kind: ItemKind.bait, usesLeft: 1));
      s.items.drop('donor', 0, room);
      // Fill the walker's hotbar.
      final hotbar = s.items.hotbarFor('p');
      for (var i = 0; i < 5; i++) {
        hotbar.add(const Item(kind: ItemKind.bait, usesLeft: 1));
      }
      final outcome = s.items.walkOver('p', room);
      expect(outcome.taken, isEmpty);
      expect(outcome.left, hasLength(generated + 1));
      expect(s.items.floorItems(room), hasLength(generated + 1));
    });

    test('pickUp of a missing item reports noSuchItem', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      expect(
        s.items.pickUp('p', room, 'floor-nope').result,
        PickUpResult.noSuchItem,
      );
    });

    test('dropping is deliberate and the item digests after 5 minutes',
        () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final generated = s.items.floorItems(room).length;
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.bait, usesLeft: 1));
      final dropped = s.items.drop('p', 0, room);
      expect(dropped?.kind, ItemKind.bait);
      expect(s.items.floorItems(room), hasLength(generated + 1));
      s.rooms.tick(const Duration(minutes: 4, seconds: 59));
      expect(s.items.floorItems(room), hasLength(generated + 1));
      s.rooms.tick(const Duration(seconds: 1));
      expect(s.items.floorItems(room), hasLength(generated));
    });

    test('generated floor items do not digest', () {
      final s = _build();
      final placed = s.items.allFloorItems;
      expect(placed.length, greaterThan(50));
      final first = placed.first;
      s.rooms.tick(const Duration(minutes: 6));
      expect(
        s.items.floorItems(first.position).map((f) => f.id),
        contains(first.id),
      );
    });
  });

  group('Keycard pickup (item-side surface)', () {
    test('a walked-over card is taken into a free slot', () {
      final s = _build();
      final room = s.maze.rooms
          .firstWhere((r) => s.keycards.keycardsInRoom(r.position).isNotEmpty)
          .position;
      final pickup = s.items.tryTakeKeycard('p', room);
      expect(pickup.result, KeycardPickupResult.taken);
      expect(pickup.band, isNotNull);
      final carried = s.items.hotbarFor('p').findKind(ItemKind.keycard);
      expect(carried, isNotNull);
      expect(carried!.detail, pickup.band!.name);
    });

    test('a walked-over card stays on the floor when the hotbar is full',
        () {
      final s = _build();
      final roomsWithCards = s.maze.rooms
          .where((r) => s.keycards.keycardsInRoom(r.position).isNotEmpty)
          .toList(growable: false);
      expect(roomsWithCards.length, greaterThan(1));
      final hotbar = s.items.hotbarFor('p');
      for (var i = 0; i < 5; i++) {
        hotbar.add(const Item(kind: ItemKind.bait, usesLeft: 1));
      }
      final pickup =
          s.items.tryTakeKeycard('p', roomsWithCards.first.position);
      expect(pickup.result, KeycardPickupResult.staysOnFloor);
      // The card is still there to take later.
      expect(
        s.keycards.keycardsInRoom(roomsWithCards.first.position),
        isNotEmpty,
      );
    });

    test('no card in the room reports noCard; no engine reports noEngine',
        () {
      final s = _build();
      final empty = s.maze.rooms.firstWhere(
        (r) => s.keycards.keycardsInRoom(r.position).isEmpty,
      );
      expect(
        s.items.tryTakeKeycard('p', empty.position).result,
        KeycardPickupResult.noCard,
      );
      final noEngine = _build(withKeycards: false);
      final room = noEngine.maze.rooms.first.position;
      expect(
        noEngine.items.tryTakeKeycard('p', room).result,
        KeycardPickupResult.noEngine,
      );
    });
  });

  group('Pruning tool, attention, harvesting', () {
    test('three cuts, each raising attention by 1', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.pruningTool, usesLeft: 3));
      for (var i = 0; i < 3; i++) {
        final cut = s.items.cut(
          'p',
          0,
          room,
          CutTarget.graftStem,
          graftId: 'farseeing',
        );
        expect(cut.result, CutResultKind.cut);
        expect(cut.graftId, 'farseeing');
        expect(cut.usesLeft, 2 - i);
      }
      expect(s.items.attentionAt(room), 3);
      // Spent: still in the slot (dead weight until dropped).
      expect(hotbar[0], isNotNull);
      expect(hotbar[0]!.usesLeft, 0);
    });

    test('a cut with no tool reports noTool', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      expect(
        s.items
            .cut('p', 0, room, CutTarget.graftStem, graftId: 'farseeing')
            .result,
        CutResultKind.noTool,
      );
    });

    test('a graft stem cut needs its graft id', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.pruningTool, usesLeft: 3),
      );
      expect(
        () => s.items.cut('p', 0, room, CutTarget.graftStem),
        throwsArgumentError,
      );
    });

    test('a spent tool re-sharpens with one remedy dose', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.pruningTool, usesLeft: 1));
      hotbar.add(const Item(kind: ItemKind.remedy, usesLeft: 1));
      s.items.cut('p', 0, room, CutTarget.graftStem, graftId: 'farseeing');
      expect(hotbar[0]!.usesLeft, 0);
      expect(s.items.resharpen('p', 0, 1), isTrue);
      expect(hotbar[0]!.usesLeft, 3);
      expect(hotbar[1], isNull); // the dose was spent
    });

    test('re-sharpen fails without a dose or without a spent tool', () {
      final s = _build();
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.pruningTool, usesLeft: 3));
      expect(s.items.resharpen('p', 0, 1), isFalse);
      hotbar.add(const Item(kind: ItemKind.remedy, usesLeft: 1));
      expect(s.items.resharpen('p', 0, 1), isFalse); // tool is not spent
    });

    test('remedy harvest: one per room per match', () {
      final s = _build();
      final room = s.maze.rooms.firstWhere(
        (r) => s.items.remedyGrowsAt(r.position),
      );
      final dose = s.items.harvestByHand('p', room.position);
      expect(dose?.kind, ItemKind.remedy);
      expect(s.items.remedyHarvested(room.position), isTrue);
      expect(s.items.harvestByHand('p', room.position), isNull);
    });

    test('bare-hand harvesting raises attention by 2', () {
      final s = _build();
      final room = s.maze.rooms.firstWhere(
        (r) => s.items.remedyGrowsAt(r.position),
      );
      s.items.harvestByHand('p', room.position);
      expect(s.items.attentionAt(room.position), 2);
    });

    test('nothing grows in the deep', () {
      final s = _build();
      for (final room in s.maze.rooms) {
        if (room.bandName == 'veteran' || room.bandName == 'heart') {
          expect(s.items.remedyGrowsAt(room.position), isFalse);
        }
      }
      final deep = s.maze.rooms
          .firstWhere((r) => r.bandName == 'veteran')
          .position;
      expect(s.items.harvestByHand('p', deep), isNull);
    });

    test('attention decays by 1 per hidden-timer expiry', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.pruningTool, usesLeft: 3),
      );
      for (var i = 0; i < 3; i++) {
        s.items.cut('p', 0, room, CutTarget.graftStem, graftId: 'farseeing');
      }
      expect(s.items.attentionAt(room), 3);
      final remaining = s.rooms.timerRemaining(room);
      s.rooms.tick(remaining + const Duration(seconds: 1));
      expect(s.items.attentionAt(room), 2);
    });

    test('at attention 3 an armed hazard fires without a probe', () {
      final s = _build();
      final hazardRoom =
          s.maze.rooms.firstWhere((r) => r.isHazard).position;
      expect(s.items.hazardFiresUnprobed(hazardRoom), isFalse);
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.pruningTool, usesLeft: 3),
      );
      for (var i = 0; i < 3; i++) {
        s.items.cut(
          'p',
          0,
          hazardRoom,
          CutTarget.graftStem,
          graftId: 'farseeing',
        );
      }
      expect(s.items.hazardFiresUnprobed(hazardRoom), isTrue);
    });

    test('cutting a hazard tendril marks the room', () {
      final s = _build();
      final hazardRoom =
          s.maze.rooms.firstWhere((r) => r.isHazard).position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.pruningTool, usesLeft: 3),
      );
      expect(s.items.tendrilCutAt(hazardRoom), isFalse);
      final cut = s.items.cut(
        'p',
        0,
        hazardRoom,
        CutTarget.hazardTendril,
      );
      expect(cut.result, CutResultKind.cut);
      expect(s.items.tendrilCutAt(hazardRoom), isTrue);
    });

    test('a remedy cut yields a dose; a second cut finds nothing', () {
      final s = _build();
      final room = s.maze.rooms.firstWhere(
        (r) => s.items.remedyGrowsAt(r.position),
      );
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.pruningTool, usesLeft: 3),
      );
      final cut = s.items.cut(
        'p',
        0,
        room.position,
        CutTarget.remedyHarvest,
      );
      expect(cut.result, CutResultKind.cut);
      expect(cut.remedyDose?.kind, ItemKind.remedy);
      expect(s.items.attentionAt(room.position), 1);
      final again = s.items.cut(
        'p',
        0,
        room.position,
        CutTarget.remedyHarvest,
      );
      expect(again.result, CutResultKind.nothingToCut);
      expect(s.items.attentionAt(room.position), 1); // not spent
    });
  });

  group('Healing and light', () {
    test('a remedy heal delivers 25 HP after 30 seconds', () {
      final s = _build();
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.remedy, usesLeft: 1));
      expect(s.items.startHeal('p', 0), isTrue);
      expect(s.items.healing('p'), isTrue);
      expect(s.items.completeHeal('p'), isNull); // still ticking
      s.rooms.tick(const Duration(seconds: 29));
      expect(s.items.completeHeal('p'), isNull);
      s.rooms.tick(const Duration(seconds: 1));
      expect(s.items.completeHeal('p'), 25);
      expect(s.items.healing('p'), isFalse);
    });

    test('taking damage interrupts the heal: dose lost, no HP', () {
      final s = _build();
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.remedy, usesLeft: 1),
      );
      expect(s.items.startHeal('p', 0), isTrue);
      s.rooms.tick(const Duration(seconds: 15));
      s.items.interruptHeal('p');
      expect(s.items.healing('p'), isFalse);
      expect(s.items.completeHeal('p'), isNull);
      expect(s.items.hotbarFor('p')[0], isNull); // dose is gone
    });

    test('a jar refills with one remedy dose and burns 10 minutes', () {
      final s = _build();
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.light, usesLeft: 1));
      hotbar.add(const Item(kind: ItemKind.remedy, usesLeft: 1));
      expect(s.items.canReadRoom('p'), isFalse);
      expect(s.items.refillJar('p', 0, 1), isTrue);
      expect(s.items.canReadRoom('p'), isTrue);
      expect(
        s.items.lightRemaining('p'),
        const Duration(minutes: 10),
      );
      s.rooms.tick(const Duration(minutes: 9, seconds: 59));
      expect(s.items.canReadRoom('p'), isTrue);
      s.rooms.tick(const Duration(seconds: 1));
      expect(s.items.canReadRoom('p'), isFalse);
    });

    test('without light the room cannot be read', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      expect(s.items.readRoomTells('p', room), isNull);
    });

    test('with light the room tells are read, hazard sensor included',
        () {
      final s = _build();
      final hazardRoom =
          s.maze.rooms.firstWhere((r) => r.isHazard).position;
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.light, usesLeft: 1));
      hotbar.add(const Item(kind: ItemKind.remedy, usesLeft: 1));
      s.items.refillJar('p', 0, 1);
      final tells = s.items.readRoomTells('p', hazardRoom);
      expect(tells, isNotNull);
      expect(tells!.hazardSensor, isNotNull);
      expect(
        tells.hazardSensor,
        s.hazards.sensorOf(hazardRoom),
      );
    });
  });

  group('Chalk marks', () {
    test('six marks per stick; a mark stays on the room', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(kind: ItemKind.markingTool, usesLeft: 6));
      for (var i = 0; i < 6; i++) {
        final mark = s.items.writeMark('p', 0, room, 'mark $i');
        expect(mark, isNotNull);
        expect(mark!.author, 'p');
      }
      expect(s.items.marksInRoom(room), hasLength(6));
      expect(hotbar[0], isNull); // stick spent
      expect(s.items.writeMark('p', 0, room, 'one more'), isNull);
    });

    test('only the author may erase a mark', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.markingTool, usesLeft: 6),
      );
      final mark = s.items.writeMark('p', 0, room, 'danger')!;
      expect(s.items.eraseMark('q', room, mark.id), isFalse);
      expect(s.items.marksInRoom(room), hasLength(1));
      expect(s.items.eraseMark('p', room, mark.id), isTrue);
      expect(s.items.marksInRoom(room), isEmpty);
    });

    test('marks do not digest', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.markingTool, usesLeft: 6),
      );
      s.items.writeMark('p', 0, room, 'safe');
      s.rooms.tick(const Duration(minutes: 6));
      expect(s.items.marksInRoom(room), hasLength(1));
    });
  });

  group('Ancient markings', () {
    test('twelve marks in the language', () {
      expect(AncientMark.values, hasLength(12));
      for (final mark in AncientMark.values) {
        expect(mark.meaning, isNotEmpty);
      }
    });

    test('every room carries 1-3 ancient marks', () {
      final s = _build();
      for (final room in s.maze.rooms) {
        final marks = s.items.markingsInRoom(room.position);
        expect(marks.length, inInclusiveRange(1, 3));
      }
    });

    test('marks are noticed on a second pass, not the first', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      expect(s.items.canNoticeMarkings('p', room), isFalse);
      s.items.noteVisit('p', room);
      expect(s.items.canNoticeMarkings('p', room), isFalse);
      s.items.noteVisit('p', room);
      expect(s.items.canNoticeMarkings('p', room), isTrue);
    });

    test('a learned mark reads; an unlearned mark is decoration', () {
      final s = _build();
      // Learn a mark through a tablet, then find a room carrying it.
      final tabletFloor = s.items.allFloorItems.firstWhere(
        (f) => f.item.kind == ItemKind.tablet,
      );
      s.items.pickUp('p', tabletFloor.position, tabletFloor.id);
      final slot = s.items.hotbarFor('p').slotOfKind(ItemKind.tablet)!;
      s.items.startTabletRead('p', slot);
      s.rooms.tick(const Duration(seconds: 10));
      final learned = s.items.completeTabletRead('p')!;
      expect(learned.isNew, isTrue);
      final room = s.maze.rooms.firstWhere(
        (r) => s.items.markingsInRoom(r.position).contains(learned.mark),
      );
      s.items.noteVisit('p', room.position);
      expect(s.items.readMarkings('p', room.position), isEmpty);
      s.items.noteVisit('p', room.position);
      expect(
        s.items.readMarkings('p', room.position),
        contains(learned.mark),
      );
    });
  });

  group('Bait and companions', () {
    test('bait repels a herder for the room timer cycle', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.bait, usesLeft: 1),
      );
      final outcome = s.items.useBait(
        'p',
        0,
        targetKind: CreatureKind.threshold,
        position: room,
      );
      expect(outcome.result, BaitOutcomeKind.herderRepelled);
      expect(outcome.until, isNotNull);
      expect(s.items.baitRepels('p'), isTrue);
      expect(s.items.hotbarFor('p')[0], isNull); // bait spent
    });

    test('bait pauses a hunter for 2 seconds', () {
      final s = _build();
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.bait, usesLeft: 1),
      );
      final outcome = s.items.useBait(
        'p',
        0,
        targetKind: CreatureKind.fetch,
      );
      expect(outcome.result, BaitOutcomeKind.hunterPaused);
      expect(s.items.huntersPaused('p'), isTrue);
      s.rooms.tick(const Duration(seconds: 2));
      expect(s.items.huntersPaused('p'), isFalse);
    });

    test('bait is perfect against the mimic: it becomes obvious', () {
      final s = _build();
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.bait, usesLeft: 1),
      );
      final outcome = s.items.useBait(
        'p',
        0,
        targetKind: CreatureKind.extra,
      );
      expect(outcome.result, BaitOutcomeKind.mimicRevealed);
    });

    test('bait with nothing to bait is not spent', () {
      final s = _build();
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.bait, usesLeft: 1),
      );
      final outcome = s.items.useBait('p', 0);
      expect(outcome.result, BaitOutcomeKind.nothingToBait);
      expect(s.items.hotbarFor('p')[0]!.usesLeft, 1);
    });

    test('a cowering companion is fed back to full with one bait', () {
      final s = _build();
      expect(s.items.companionState('p'), CompanionState.full);
      s.items.companionDown('p');
      expect(s.items.companionState('p'), CompanionState.cowering);
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.bait, usesLeft: 1),
      );
      expect(s.items.feedCompanion('p', 0), isTrue);
      expect(s.items.companionState('p'), CompanionState.full);
    });
  });

  group('Trap kits', () {
    test('a kit sets a trap through the hazard engine', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(
          kind: ItemKind.trapKit,
          usesLeft: 1,
          detail: 'motion/spike',
        ),
      );
      final outcome = s.items.useTrapKit('p', 0, room);
      expect(outcome.result, TrapKitOutcomeKind.placed);
      expect(outcome.trap, isNotNull);
      expect(outcome.trap!.sensor, TrapSensor.motion);
      expect(outcome.trap!.kind, TrapKind.spike);
      expect(outcome.trap!.owner, 'p');
      expect(s.hazards.placedTrapAt(room), isNotNull);
      expect(s.items.hotbarFor('p')[0], isNull); // kit spent
    });

    test('a second kit in an occupied room is not spent', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final hotbar = s.items.hotbarFor('p');
      hotbar.add(const Item(
        kind: ItemKind.trapKit,
        usesLeft: 1,
        detail: 'motion/spike',
      ));
      hotbar.add(const Item(
        kind: ItemKind.trapKit,
        usesLeft: 1,
        detail: 'pressure/snare',
      ));
      expect(s.items.useTrapKit('p', 0, room).result,
          TrapKitOutcomeKind.placed);
      expect(s.items.useTrapKit('p', 1, room).result,
          TrapKitOutcomeKind.roomOccupied);
      expect(hotbar[1], isNotNull); // kit kept
    });

    test('without a hazard engine no trap can be set', () {
      final s = _build(withHazards: false);
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(
          kind: ItemKind.trapKit,
          usesLeft: 1,
          detail: 'motion/spike',
        ),
      );
      expect(s.items.useTrapKit('p', 0, room).result,
          TrapKitOutcomeKind.noHazardEngine);
      expect(s.items.hotbarFor('p')[0], isNotNull);
    });

    test('lifting a trap returns the kit', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(
          kind: ItemKind.trapKit,
          usesLeft: 1,
          detail: 'pressure/snare',
        ),
      );
      s.items.useTrapKit('p', 0, room);
      final lifted = s.items.liftTrap('p', room);
      expect(lifted.result, TrapLiftResult.lifted);
      expect(lifted.kit?.detail, 'pressure/snare');
      expect(
        s.items.hotbarFor('p').findKind(ItemKind.trapKit),
        isNotNull,
      );
      expect(s.hazards.placedTrapAt(room), isNull);
    });

    test('lifting where there is no trap reports noTrap', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      expect(s.items.liftTrap('p', room).result, TrapLiftResult.noTrap);
    });

    test('trap kit details round-trip through parse', () {
      final (sensor, kind) =
          ItemEngine.parseTrapKitDetail('electrochemical/lure');
      expect(sensor, TrapSensor.electrochemical);
      expect(kind, TrapKind.lure);
    });
  });

  group('Tablets', () {
    test('reading takes 10 seconds standing still; the tablet goes dark',
        () {
      final s = _build();
      final tabletFloor = s.items.allFloorItems.firstWhere(
        (f) => f.item.kind == ItemKind.tablet,
      );
      final picked = s.items.pickUp(
        'p',
        tabletFloor.position,
        tabletFloor.id,
      );
      expect(picked.result, PickUpResult.taken);
      final markName = picked.item!.detail!;
      final slot = s.items.hotbarFor('p').slotOfKind(ItemKind.tablet)!;
      final read = s.items.startTabletRead('p', slot);
      expect(read, isNotNull);
      expect(read!.mark.name, markName);
      s.rooms.tick(const Duration(seconds: 9));
      expect(s.items.completeTabletRead('p'), isNull);
      s.rooms.tick(const Duration(seconds: 1));
      final learned = s.items.completeTabletRead('p')!;
      expect(learned.mark.name, markName);
      expect(learned.isNew, isTrue);
      // The tablet goes dark but still takes a hotbar slot.
      final tablet = s.items.hotbarFor('p')[slot];
      expect(tablet, isNotNull);
      expect(tablet!.usesLeft, 0);
      // One lore event, exactly once.
      expect(s.items.loreEvents, hasLength(1));
      expect(s.items.loreEvents.first.kind, LoreKind.tablet);
      expect(s.items.loreEvents.first.learnedId, markName);
      expect(s.items.loreEvents.first.matchId, 'test-match');
      expect(s.items.learnedMarks('p'), contains(learned.mark));
    });

    test('interrupting a read does not consume the tablet', () {
      final s = _build();
      final tabletFloor = s.items.allFloorItems.firstWhere(
        (f) => f.item.kind == ItemKind.tablet,
      );
      s.items.pickUp('p', tabletFloor.position, tabletFloor.id);
      final slot = s.items.hotbarFor('p').slotOfKind(ItemKind.tablet)!;
      s.items.startTabletRead('p', slot);
      s.rooms.tick(const Duration(seconds: 5));
      s.items.cancelTabletRead('p');
      expect(s.items.completeTabletRead('p'), isNull);
      expect(s.items.hotbarFor('p')[slot]!.usesLeft, 1);
      expect(s.items.loreEvents, isEmpty);
    });

    test('a mark already learned teaches nothing new', () {
      final s = _build();
      final tabletFloor = s.items.allFloorItems.firstWhere(
        (f) => f.item.kind == ItemKind.tablet,
      );
      s.items.pickUp('p', tabletFloor.position, tabletFloor.id);
      final slot = s.items.hotbarFor('p').slotOfKind(ItemKind.tablet)!;
      s.items.startTabletRead('p', slot);
      s.rooms.tick(const Duration(seconds: 10));
      final first = s.items.completeTabletRead('p')!;
      expect(first.isNew, isTrue);
      // Drop the dark tablet, then read a second tablet carrying the
      // same mark.
      s.items.hotbarFor('p').take(slot);
      s.items.hotbarFor('p').add(Item(
        kind: ItemKind.tablet,
        usesLeft: 1,
        detail: first.mark.name,
      ));
      final slot2 = s.items.hotbarFor('p').slotOfKind(ItemKind.tablet)!;
      s.items.startTabletRead('p', slot2);
      s.rooms.tick(const Duration(seconds: 10));
      final second = s.items.completeTabletRead('p')!;
      expect(second.isNew, isFalse);
      expect(s.items.loreEvents, hasLength(1)); // no duplicate event
    });
  });

  group('Specimens', () {
    test('studying teaches the counter permanently', () {
      final s = _build();
      final specimenFloor = s.items.allFloorItems.firstWhere(
        (f) => f.item.kind == ItemKind.specimen,
      );
      s.items.pickUp('p', specimenFloor.position, specimenFloor.id);
      final slot = s.items.hotbarFor('p').slotOfKind(ItemKind.specimen)!;
      final kindName =
          s.items.hotbarFor('p')[slot]!.detail!;
      final study = s.items.startSpecimenStudy('p', slot);
      expect(study, isNotNull);
      expect(study!.creatureKind.name, kindName);
      s.rooms.tick(const Duration(seconds: 10));
      final learned = s.items.completeSpecimenStudy('p')!;
      expect(learned.isNew, isTrue);
      expect(
        s.items.learnedCounters('p').map((k) => k.name),
        contains(kindName),
      );
      expect(s.items.loreEvents, hasLength(1));
      expect(s.items.loreEvents.first.kind, LoreKind.specimen);
      // Studying does not consume the specimen.
      expect(s.items.hotbarFor('p')[slot], isNotNull);
    });

    test('the detector shivers when its creature is near, then dries out',
        () {
      final s = _build();
      final specimenFloor = s.items.allFloorItems.firstWhere(
        (f) => f.item.kind == ItemKind.specimen,
      );
      final picked = s.items.pickUp(
        'p',
        specimenFloor.position,
        specimenFloor.id,
      );
      final kind = CreatureKind.values.firstWhere(
        (k) => k.name == picked.item!.detail,
      );
      final playerRoom = s.maze.corners.first;
      final neighbor =
          playerRoom.position + playerRoom.doors.first.offset;
      expect(
        s.items.specimenDetects('p', kind, playerRoom.position, [neighbor]),
        isTrue,
      );
      // Far away: nothing shivers.
      final farCorner = s.maze.corners.last.position;
      expect(
        s.items.specimenDetects('p', kind, playerRoom.position, [farCorner]),
        isFalse,
      );
      // After 5 minutes the detector use has dried out.
      s.rooms.tick(const Duration(minutes: 5));
      expect(
        s.items.specimenDetects('p', kind, playerRoom.position, [neighbor]),
        isFalse,
      );
    });
  });

  group('Remains', () {
    test('remains persist across matches by room shape, not position',
        () {
      final first = _build();
      final deathRoom = first.maze.rooms
          .firstWhere((r) => r.bandName == 'intermediate');
      final gear = [
        const Item(kind: ItemKind.pruningTool, usesLeft: 2),
        const Item(kind: ItemKind.keycard, usesLeft: 1, detail: 'veteran'),
      ];
      final remains = first.items.recordDeath(
        'fallen',
        deathRoom.position,
        gear: gear,
        sigil: Sigil(graftId: 'farseeing', earnedAt: DateTime(2026, 12, 5)),
      );
      expect(remains.shell, deathRoom.shell);
      expect(remains.band, 'intermediate');
      // A fresh random maze: the remains attach to the nearest room
      // of the same shell and band.
      final second = _build(previousRemains: [remains]);
      expect(second.items.remains, hasLength(1));
      final carried = second.items.remains.first;
      final room = second.maze.roomAt(carried.position)!;
      expect(room.shell, deathRoom.shell);
      expect(room.bandName, 'intermediate');
      expect(carried.gear, hasLength(2));
      expect(carried.sigil?.graftId, 'farseeing');
    });

    test('taking gear from remains is free; the full hotbar leaves some',
        () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final remains = s.items.recordDeath(
        'fallen',
        room,
        gear: [
          const Item(kind: ItemKind.bait, usesLeft: 1),
          const Item(kind: ItemKind.bait, usesLeft: 1),
        ],
      );
      // Fill the taker's hotbar with 4 items: room for one piece.
      final hotbar = s.items.hotbarFor('p');
      for (var i = 0; i < 4; i++) {
        hotbar.add(const Item(kind: ItemKind.bait, usesLeft: 1));
      }
      final taken = s.items.takeRemainsGear('p', remains.id);
      expect(taken, hasLength(1));
      expect(s.items.remainsAt(room)!.gear, hasLength(1));
    });

    test('taking the sigil marks the taker; a second take finds none',
        () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      final remains = s.items.recordDeath(
        'fallen',
        room,
        sigil: Sigil(graftId: 'keen-ear', earnedAt: DateTime(2026, 12, 5)),
      );
      final sigil = s.items.takeRemainsSigil('p', remains.id);
      expect(sigil?.graftId, 'keen-ear');
      expect(s.items.takeRemainsSigil('p', remains.id), isNull);
    });

    test('remains do not digest', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.recordDeath('fallen', room);
      s.rooms.tick(const Duration(minutes: 6));
      expect(s.items.remainsAt(room), isNotNull);
    });
  });

  group('Mimic counterplay', () {
    test('hush-moss silences steps for one hidden-timer cycle', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.hushMoss, usesLeft: 1),
      );
      expect(s.items.useHushMoss('p', 0, room), isTrue);
      expect(s.items.hushActive('p'), isTrue);
      final remaining = s.rooms.timerRemaining(room);
      s.rooms.tick(remaining + const Duration(seconds: 1));
      expect(s.items.hushActive('p'), isFalse);
    });

    test('hush-moss affects hunters and herders, not the Extra', () {
      final s = _build();
      expect(s.items.hushAffects(CreatureKind.fetch), isTrue);
      expect(s.items.hushAffects(CreatureKind.threshold), isTrue);
      expect(s.items.hushAffects(CreatureKind.extra), isFalse);
      expect(s.items.hushAffects(CreatureKind.boss), isFalse);
      expect(s.items.hushAffects(CreatureKind.mannequin), isFalse);
    });

    test('the compass points at the nearest visited room', () {
      final s = _build();
      final room = s.maze.rooms.first;
      final neighbor = room.position + room.doors.first.offset;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.compassOfRoots, usesLeft: 3),
      );
      final reading = s.items.useCompass(
        'p',
        0,
        from: room.position,
        visitedRooms: [neighbor],
        mimicPositions: const [],
      );
      expect(reading, isNotNull);
      expect(reading!.pointsAt, neighbor);
      expect(reading.isMimic, isFalse);
      expect(s.items.hotbarFor('p')[0]!.usesLeft, 2);
    });

    test('the compass points at the mimic and shows the true mimic', () {
      final s = _build();
      final room = s.maze.rooms.first;
      final neighbor = room.position + room.doors.first.offset;
      final elsewhere =
          room.position + room.doors.last.offset;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.compassOfRoots, usesLeft: 3),
      );
      final reading = s.items.useCompass(
        'p',
        0,
        from: room.position,
        visitedRooms: [elsewhere],
        mimicPositions: [neighbor],
      );
      expect(reading, isNotNull);
      expect(reading!.pointsAt, neighbor);
      expect(reading.isMimic, isTrue);
    });

    test('a decoy figure draws the Extra and pauses hunters', () {
      final s = _build();
      final room = s.maze.rooms.first.position;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.decoyFigure, usesLeft: 1),
      );
      final decoy = s.items.placeDecoy('p', 0, room);
      expect(decoy, isNotNull);
      expect(decoy!.position, room);
      expect(decoy.placedBy, 'p');
      expect(s.items.decoyAt(room), isNotNull);
      expect(s.items.hotbarFor('p')[0], isNull); // figure spent
    });
  });

  group('Root-rope and sap-glue', () {
    test('a root-rope takes an item from the adjacent room', () {
      final s = _build();
      final room = s.maze.rooms.first;
      final neighbor = room.position + room.doors.first.offset;
      // Drop a bait in the neighbor room first.
      s.items.hotbarFor('q').add(
        const Item(kind: ItemKind.bait, usesLeft: 1),
      );
      s.items.drop('q', 0, neighbor);
      final before = s.items.floorItems(neighbor).length;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.rootRope, usesLeft: 2),
      );
      final take = s.items.useRootRope(
        'p',
        0,
        room.position,
        room.doors.first,
      );
      expect(take.taken, isNotNull);
      expect(take.inHotbar, isTrue);
      expect(s.items.floorItems(neighbor), hasLength(before - 1));
      expect(s.items.hotbarFor('p')[0]!.usesLeft, 1);
    });

    test('a root-rope through a wall, or at an empty room, is not spent',
        () {
      final s = _build();
      // Pick a room that actually has a wall in some direction.
      final room = s.maze.rooms.firstWhere(
        (r) => Direction.values.any((d) => !r.doors.contains(d)),
      );
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.rootRope, usesLeft: 2),
      );
      final noDoor = Direction.values.firstWhere(
        (d) => !room.doors.contains(d),
      );
      final missed = s.items.useRootRope('p', 0, room.position, noDoor);
      expect(missed.taken, isNull);
      expect(s.items.hotbarFor('p')[0]!.usesLeft, 2);
    });

    test('sap-glue seals a door for one hidden-timer cycle', () {
      final s = _build();
      final room = s.maze.rooms.first;
      final direction = room.doors.first;
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.sapGlue, usesLeft: 1),
      );
      final seal = s.items.useSapGlue('p', 0, room.position, direction);
      expect(seal, isNotNull);
      expect(s.items.isDoorSealed(room.position, direction), isTrue);
      // Sealed from the other side too: the door is one door.
      final next = room.position + direction.offset;
      expect(s.items.isDoorSealed(next, direction.opposite), isTrue);
      final remaining = s.rooms.timerRemaining(room.position);
      s.rooms.tick(remaining + const Duration(seconds: 1));
      expect(s.items.isDoorSealed(room.position, direction), isFalse);
    });

    test('sap-glue on a wall is not spent', () {
      final s = _build();
      final room = s.maze.rooms.firstWhere(
        (r) => Direction.values.any((d) => !r.doors.contains(d)),
      );
      final noDoor = Direction.values.firstWhere(
        (d) => !room.doors.contains(d),
      );
      s.items.hotbarFor('p').add(
        const Item(kind: ItemKind.sapGlue, usesLeft: 1),
      );
      expect(
        s.items.useSapGlue('p', 0, room.position, noDoor),
        isNull,
      );
      expect(s.items.hotbarFor('p')[0]!.usesLeft, 1);
    });
  });

  group('Placement and load-in', () {
    test('placement respects the band rules', () {
      final s = _build();
      for (final room in s.maze.rooms) {
        final items = s.items.floorItems(room.position);
        for (final floorItem in items) {
          switch (floorItem.item.kind) {
            case ItemKind.trapKit:
            case ItemKind.compassOfRoots:
              expect(
                room.bandName,
                anyOf('intermediate', 'veteran'),
              );
            case ItemKind.bait:
            case ItemKind.rootRope:
              expect(
                room.bandName,
                anyOf('beginner', 'intermediate'),
              );
            case ItemKind.tablet:
            case ItemKind.specimen:
            case ItemKind.hushMoss:
            case ItemKind.decoyFigure:
            case ItemKind.sapGlue:
              expect(room.bandName, isNot('heart'));
            case ItemKind.pruningTool:
            case ItemKind.light:
            case ItemKind.markingTool:
            case ItemKind.keycard:
            case ItemKind.remedy:
            case ItemKind.remains:
              break;
          }
        }
      }
    });

    test('carried-in gear loads the hotbar; naked means empty', () {
      final geared = _build(carriedIn: {
        'p': [const Item(kind: ItemKind.pruningTool, usesLeft: 3)],
      });
      expect(
        geared.items.hotbarFor('p').findKind(ItemKind.pruningTool),
        isNotNull,
      );
      final naked = _build();
      expect(naked.items.hotbarFor('p').items, everyElement(isNull));
    });

    test('a fresh engine rolls fresh placement', () {
      final first = _build();
      final second = _build();
      // Same seed, same engine rules — but the mazes are fresh random
      // runs, so the two engines place items in different rooms.
      final firstRooms = first.items.allFloorItems
          .map((f) => f.position)
          .toSet();
      final secondRooms = second.items.allFloorItems
          .map((f) => f.position)
          .toSet();
      expect(firstRooms, isNotEmpty);
      expect(secondRooms, isNotEmpty);
      expect(firstRooms, isNot(secondRooms));
    });
  });
}


({Maze maze, RoomEngine rooms, KeycardEngine keycards, HazardEngine hazards,
    ItemEngine items}) _build({
  bool withKeycards = true,
  bool withHazards = true,
  Map<String, List<Item>>? carriedIn,
  List<Remains>? previousRemains,
}) {
  final maze = MazeGenerator().generate();
  final rooms = RoomEngine(maze: maze);
  final keycards = KeycardEngine(maze: maze);
  final hazards = HazardEngine(maze: maze, rooms: rooms);
  final items = ItemEngine(
    maze: maze,
    rooms: rooms,
    keycards: withKeycards ? keycards : null,
    hazards: withHazards ? hazards : null,
    matchId: 'test-match',
    previousRemains: previousRemains,
    carriedIn: carriedIn,
    random: Random(7),
  );
  return (
    maze: maze,
    rooms: rooms,
    keycards: keycards,
    hazards: hazards,
    items: items,
  );
}