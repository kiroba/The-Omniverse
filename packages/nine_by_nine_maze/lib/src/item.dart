import 'dart:math';

import 'creature.dart';
import 'graft.dart';
import 'hazard.dart';
import 'keycard.dart';
import 'maze.dart';
import 'room_engine.dart';
import 'vec3.dart';

/// The two families. Gear is used; lore is learned. The hotbar does
/// not care which family an item is — it only has 5 slots.
enum ItemFamily {
  /// Use-items: consumed or worn down by use.
  gear,

  /// Learn-from items: studied or read, the learning permanent.
  lore,
}

/// Every item type in the game.
enum ItemKind {
  /// 3 clean cuts per tool; each cut raises the room's attention.
  pruningTool,

  /// Item-side surface only — the engine is [KeycardEngine]. A
  /// keycard takes one hotbar slot (RULED, Kiro Nov 30).
  keycard,

  /// Grown sap / poultice. Heals 25 of 100 HP, slow. One dose is one
  /// use; a harvest yields one dose.
  remedy,

  /// A glow-moss jar, fed by remedy sap. Healing and seeing share one
  /// resource.
  light,

  /// Chalk: 6 marks per stick.
  markingTool,

  /// Herders take it cleanly; hunters pause 2–3 seconds; the only way
  /// to heal a companion; perfect against the mimic.
  bait,

  /// One kit = one trap. The kit's sensor and kind are rolled when
  /// the kit is found.
  trapKit,

  /// One tablet teaches one mark's meaning, permanently. Reading =
  /// standing still and exposed; the tablet goes dark once read.
  tablet,

  /// A dead player's bundle: gear + wall marks + readable sigil.
  /// Persists across matches by room shape, not position.
  remains,

  /// Creature parts. Study teaches the counter permanently; the
  /// physical detector use fades as it dries out.
  specimen,

  /// A grown rope; reach through a doorway to take an item from the
  /// adjacent room without entering it. 2 uses per rope. UNRULED
  /// proposal (Kiro, Nov 30: more gear items).
  rootRope,

  /// A wad of moss pressed over the mouth; silences the player's
  /// steps for one hidden-timer cycle. 1 use. UNRULED proposal.
  hushMoss,

  /// A root that leans toward the nearest room the player has already
  /// visited — and toward the mimic. 3 uses. The rarest and hardest
  /// to obtain of the three mimic-counterplay items (RULED, Kiro
  /// Nov 30). UNRULED proposal.
  compassOfRoots,

  /// A hologram of a generic character (RULED form, Kiro Nov 30).
  /// Left in a room, it draws the Extra away and makes hunters pause
  /// on arrival. 1 use. UNRULED proposal.
  decoyFigure,

  /// Seals one door shut for one hidden-timer cycle: nothing passes,
  /// including the player. 1 use. UNRULED proposal.
  sapGlue,
}

/// One item: its kind, its family, and its remaining uses. Some items
/// are single-use (keycard, tablet); some carry a count (pruning
/// tool: 3 cuts; chalk: 6 marks; remedy: doses).
///
/// [detail] carries the item's rolled identity, when it has one: a
/// tablet's mark id, a specimen's creature-kind name, a trap kit's
/// `sensor/kind` pair. Items without a rolled identity carry null.
class Item {
  const Item({required this.kind, required this.usesLeft, this.detail});

  final ItemKind kind;

  /// Remaining uses. 0 means spent — dead weight until dropped.
  final int usesLeft;

  /// Rolled identity (see the class doc), or null.
  final String? detail;

  ItemFamily get family {
    switch (kind) {
      case ItemKind.tablet:
      case ItemKind.remains:
      case ItemKind.specimen:
        return ItemFamily.lore;
      case ItemKind.pruningTool:
      case ItemKind.keycard:
      case ItemKind.remedy:
      case ItemKind.light:
      case ItemKind.markingTool:
      case ItemKind.bait:
      case ItemKind.trapKit:
      case ItemKind.rootRope:
      case ItemKind.hushMoss:
      case ItemKind.compassOfRoots:
      case ItemKind.decoyFigure:
      case ItemKind.sapGlue:
        return ItemFamily.gear;
    }
  }

  /// A copy with [usesLeft] (and optionally [detail]) replaced.
  Item copyWith({int? usesLeft, String? detail}) => Item(
    kind: kind,
    usesLeft: usesLeft ?? this.usesLeft,
    detail: detail ?? this.detail,
  );

  @override
  bool operator ==(Object other) =>
      other is Item &&
      other.kind == kind &&
      other.usesLeft == usesLeft &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, usesLeft, detail);

  @override
  String toString() =>
      'Item($kind, $usesLeft uses${detail == null ? '' : ', $detail'})';
}

/// What one use of a hotbar item did.
enum ItemUseResult {
  /// One use was consumed; the item still has uses left.
  used,

  /// The last use was consumed; the item left the hotbar.
  spent,

  /// Nothing was in the slot — nothing happened.
  nothingToUse,
}

/// One use of a hotbar item: what happened, and what is left.
class ItemUse {
  const ItemUse({
    required this.result,
    required this.kind,
    required this.usesLeft,
  });

  final ItemUseResult result;

  final ItemKind kind;

  /// Uses left after this use (0 when spent).
  final int usesLeft;

  @override
  String toString() => 'ItemUse($kind, $result, $usesLeft left)';
}

/// The 5-slot hotbar. Five slots, no more — the use-vs-learn choice
/// is the point. Keycards take one hotbar slot (RULED, Kiro Nov 30):
/// they compete with gear and lore for the 5 slots, and planning is
/// the point.
class Hotbar {
  static const int slots = 5;

  Hotbar();

  final List<Item?> _items = List<Item?>.filled(slots, null);

  /// Items currently carried, in slot order. Empty slots are null.
  List<Item?> get items => List.unmodifiable(_items);

  /// True when every slot is full.
  bool get isFull => !_items.contains(null);

  /// Number of free slots.
  int get freeSlots => _items.where((i) => i == null).length;

  /// The item in [slot], or null when the slot is empty.
  Item? operator [](int slot) {
    _requireSlot(slot);
    return _items[slot];
  }

  /// Put [item] in the first empty slot. False when full.
  bool add(Item item) {
    final slot = _items.indexOf(null);
    if (slot < 0) return false;
    _items[slot] = item;
    return true;
  }

  /// Remove and return the item in [slot].
  Item? take(int slot) {
    _requireSlot(slot);
    final item = _items[slot];
    _items[slot] = null;
    return item;
  }

  /// The slot holding an item of [kind], or null when none is carried.
  int? slotOfKind(ItemKind kind) {
    for (var slot = 0; slot < slots; slot++) {
      if (_items[slot]?.kind == kind) return slot;
    }
    return null;
  }

  /// The first carried item of [kind], or null.
  Item? findKind(ItemKind kind) {
    final slot = slotOfKind(kind);
    return slot == null ? null : _items[slot];
  }

  /// Use the item in [slot]. Returns what happened; the item's uses
  /// drop by one and it leaves the hotbar at zero. Returns
  /// [ItemUseResult.nothingToUse] when the slot is empty.
  ItemUse use(int slot) {
    _requireSlot(slot);
    final item = _items[slot];
    if (item == null) {
      return const ItemUse(
        result: ItemUseResult.nothingToUse,
        kind: ItemKind.remedy,
        usesLeft: 0,
      );
    }
    final left = item.usesLeft - 1;
    if (left <= 0) {
      _items[slot] = null;
      return ItemUse(
        result: ItemUseResult.spent,
        kind: item.kind,
        usesLeft: 0,
      );
    }
    _items[slot] = item.copyWith(usesLeft: left);
    return ItemUse(
      result: ItemUseResult.used,
      kind: item.kind,
      usesLeft: left,
    );
  }

  /// Spend one use of the item in [slot], leaving a spent item in
  /// the slot (dead weight until dropped): a spent pruning tool and
  /// a read tablet still take a hotbar slot (spec §3.3, §3.9).
  /// Returns what happened; [ItemUseResult.nothingToUse] when the
  /// slot is empty.
  ItemUse spend(int slot) {
    _requireSlot(slot);
    final item = _items[slot];
    if (item == null) {
      return const ItemUse(
        result: ItemUseResult.nothingToUse,
        kind: ItemKind.remedy,
        usesLeft: 0,
      );
    }
    final left = item.usesLeft - 1;
    _items[slot] = item.copyWith(usesLeft: left < 0 ? 0 : left);
    return ItemUse(
      result: left <= 0 ? ItemUseResult.spent : ItemUseResult.used,
      kind: item.kind,
      usesLeft: left < 0 ? 0 : left,
    );
  }

  void _requireSlot(int slot) {
    if (slot < 0 || slot >= slots) {
      throw ArgumentError.value(slot, 'slot', 'must be 0..${slots - 1}');
    }
  }
}

/// The mark language: 12 marks, a dozen, learnable in a few runs
/// (RULED, Kiro Dec 1). The ancient markings are the language; the
/// tells are what they mean. A player who has learned a mark reads
/// its rooms' tells; a player who has not sees only decoration.
///
/// The lexicon itself is an UNRULED first-pass proposal: twelve
/// short marks, each naming one organic tell of the rooms.
enum AncientMark {
  /// The exit is near — within a few rooms.
  exitNear('the exit is near'),

  /// A trap is near — within a few rooms.
  trapNear('a trap is near'),

  /// Water runs below the floor here.
  waterBelow('water runs below'),

  /// The growth is thick here; the room is well fed.
  growthThick('the growth is thick'),

  /// The wall is hollow behind this mark.
  hollowWall('the wall is hollow'),

  /// A cold draft passes through this room.
  coldDraft('a cold draft passes'),

  /// The stone is warm to the touch here.
  warmStone('the stone is warm'),

  /// Roots run toward the deep from this room.
  rootPath('roots run toward the deep'),

  /// This room is hushed; sound does not carry here.
  hushed('this room is hushed'),

  /// Something watches this room.
  watching('something watches'),

  /// The deep is close below this room.
  deepBelow('the deep is close below'),

  /// This room is safe to rest in — for now.
  safeHere('this room is safe, for now');

  const AncientMark(this.meaning);

  /// What the mark means, once learned.
  final String meaning;
}

/// One player-written chalk mark on a room's wall. A mark stays on
/// the room and travels with it through rotations (ruled) — rotation
/// is parked today, so the mark is keyed by the room's position; when
/// rotation un-parks, the mark moves with the room object. Marks do
/// not digest: they are writing on the walls, not items on a floor.
class ChalkMark {
  const ChalkMark({
    required this.id,
    required this.author,
    required this.text,
    required this.position,
  });

  /// Stable id, e.g. `mark-3`.
  final String id;

  /// The player who wrote it. Only the author may erase it (UNRULED
  /// first-pass tuning).
  final String author;

  /// A short player-written note — a symbol, a warning, a direction.
  final String text;

  /// The room it is written on.
  final Vec3 position;

  @override
  bool operator ==(Object other) =>
      other is ChalkMark &&
      other.id == id &&
      other.author == author &&
      other.text == text &&
      other.position == position;

  @override
  int get hashCode => Object.hash(id, author, text, position);

  @override
  String toString() => 'ChalkMark($id by $author at $position: "$text")';
}

/// What a lit player reads in a room: the tells darkness hides —
/// sensor kinds, chalk marks, portal shimmer (see portals-spec).
class RoomTells {
  const RoomTells({
    required this.position,
    required this.marks,
    required this.hazardSensor,
    required this.markings,
  });

  /// The room read.
  final Vec3 position;

  /// The chalk marks written on the room's walls.
  final List<ChalkMark> marks;

  /// The hazard's sensor kind, when the room holds a live hazard.
  final TrapSensor? hazardSensor;

  /// The ancient marks the player can notice in this room's
  /// architecture (second pass or later — see
  /// [ItemEngine.canNoticeMarkings]).
  final List<AncientMark> markings;
}

/// One item lying on a room's floor: generated there, or dropped by
/// a player. Dropped items digest after 5 minutes of match time
/// (UNRULED tuning); generated items do not digest — they are part
/// of the room's growth until taken.
class FloorItem {
  const FloorItem({
    required this.id,
    required this.item,
    required this.position,
    this.droppedAt,
  });

  /// Stable id, e.g. `floor-12`.
  final String id;

  /// The item lying here.
  final Item item;

  /// The room it lies in.
  final Vec3 position;

  /// Match time it was dropped, or null when it grew here.
  final Duration? droppedAt;

  /// True when a player dropped this item (and it can digest).
  bool get isDropped => droppedAt != null;

  @override
  bool operator ==(Object other) =>
      other is FloorItem &&
      other.id == id &&
      other.item == item &&
      other.position == position &&
      other.droppedAt == droppedAt;

  @override
  int get hashCode => Object.hash(id, item, position, droppedAt);

  @override
  String toString() => 'FloorItem($id $item at $position)';
}

/// What a pickup attempt did.
enum PickUpResult {
  /// The item is in the player's hotbar now.
  taken,

  /// The hotbar is full: the item stays on the floor. The player
  /// must make room first (UNRULED first-pass tuning, §3.2).
  staysOnFloor,

  /// No such floor item in the room.
  noSuchItem,
}

/// One pickup attempt: what happened, and where the item is now.
class PickUpOutcome {
  const PickUpOutcome({required this.result, this.item});

  final PickUpResult result;

  /// The item taken, when [result] is [PickUpResult.taken].
  final Item? item;
}

/// What a walk-over auto-pickup did: which floor items were taken,
/// and which stayed because the hotbar filled up.
class WalkOverOutcome {
  const WalkOverOutcome({required this.taken, required this.left});

  /// Items taken into the hotbar.
  final List<Item> taken;

  /// Floor items left behind (hotbar full).
  final List<FloorItem> left;
}

/// What a keycard pickup attempt did. The card itself is owned by
/// [KeycardEngine]; this engine only asks it and the hotbar.
enum KeycardPickupResult {
  /// The card is in the player's hotbar now (one slot spent).
  taken,

  /// The hotbar is full: the card stays on the floor (UNRULED
  /// first-pass tuning, §3.2).
  staysOnFloor,

  /// The room holds no card of that band to take.
  noCard,

  /// No [KeycardEngine] was passed to this engine, so no card can
  /// be taken. The card is untouched.
  noEngine,
}

/// One keycard pickup attempt.
class KeycardPickup {
  const KeycardPickup({required this.result, this.band});

  final KeycardPickupResult result;

  /// The band of the card taken, when [result] is
  /// [KeycardPickupResult.taken].
  final KeyBand? band;
}

/// A dead player's remains: their hotbar items (gear), their chalk
/// marks (already on the walls), and their sigil (readable — it
/// names the graft it belongs to and the challenge it records).
/// Remains persist across matches by room shape — shell + band
/// (RULED, Kiro Dec 1) — not by exact position. Remains do not
/// digest: the 9x9 keeps its dead.
class Remains {
  const Remains({
    required this.id,
    required this.deadPlayerId,
    required this.shell,
    required this.band,
    required this.position,
    required this.gear,
    this.sigil,
    required this.fellAt,
  });

  /// Stable id, e.g. `remains-2`.
  final String id;

  /// The player who died.
  final String deadPlayerId;

  /// The shell of the room where they fell.
  final int shell;

  /// The band of the room where they fell.
  final String band;

  /// The room the remains lie in now (this match's maze).
  final Vec3 position;

  /// The dead player's hotbar items at death (gear, including
  /// keycards). Taking gear from remains is free.
  final List<Item> gear;

  /// The dead player's sigil, when they carried one. Readable — it
  /// names the graft and the challenge. Taking it marks the taker:
  /// the Congregation notices (UNRULED).
  final Sigil? sigil;

  /// Match time the player fell (this match, or the match of death
  /// when carried across matches — the clock does not carry over).
  final Duration fellAt;
}

/// One lore learning, for OmniMind: the engine emits this event
/// exactly once per learning (mark id, player id, match id). What
/// OmniMind does with it is OmniMind's business, not this engine's.
class LoreEvent {
  const LoreEvent({
    required this.kind,
    required this.learnedId,
    required this.playerId,
    required this.matchId,
    required this.at,
  });

  /// What was learned: a tablet's mark, or a specimen's counter.
  final LoreKind kind;

  /// The mark id learned, or the creature-kind name whose counter
  /// was learned.
  final String learnedId;

  final String playerId;

  final String matchId;

  /// Match time the learning happened.
  final Duration at;
}

/// What kind of learning a [LoreEvent] records.
enum LoreKind {
  /// A tablet taught a mark's meaning.
  tablet,

  /// A specimen study taught a creature's counter.
  specimen,
}

/// A companion's fed state. A companion at zero is not dead — it is
/// cowering: it will not sense the Extra, and it will not warn of
/// hazards, until fed (UNRULED first-pass tuning). Bait is the only
/// way to feed one.
enum CompanionState {
  /// Fed and alert.
  full,

  /// At zero: cowering, silent, unhelpful until fed.
  cowering,
}

/// What a pruning cut removes from a room.
enum CutTarget {
  /// A remedy harvest: one dose of grown sap. One harvest per room
  /// per match; nothing grows in the deep.
  remedyHarvest,

  /// A light refill: cut glow-moss to refill the jar.
  lightRefill,

  /// A hazard's tendril: the next probe in this room always succeeds
  /// (UNRULED first-pass tuning).
  hazardTendril,

  /// A graft's stem: the graft is found for the player (the session
  /// then calls the graft engine). The graft id is passed in.
  graftStem,
}

/// What a pruning cut did.
enum CutResultKind {
  /// The cut removed something; the room's attention rose by 1.
  cut,

  /// Nothing to cut here — the cut was not spent.
  nothingToCut,

  /// No pruning tool in the slot.
  noTool,
}

/// One pruning cut: what happened, and what it yielded.
class CutResult {
  const CutResult({
    required this.result,
    this.remedyDose,
    this.graftId,
    this.usesLeft,
  });

  final CutResultKind result;

  /// The remedy dose harvested, when the cut was a remedy harvest.
  final Item? remedyDose;

  /// The graft id whose stem was cut, when the cut was a graft stem.
  final String? graftId;

  /// The tool's uses left after the cut.
  final int? usesLeft;
}

/// What bait did.
enum BaitOutcomeKind {
  /// A herder ate it and leaves the player alone for the rest of
  /// this room's hidden-timer cycle.
  herderRepelled,

  /// A hunter paused — 2 seconds (UNRULED pick from the ruled
  /// 2–3 seconds). Bait buys a breath, not safety.
  hunterPaused,

  /// A mimic took the bait's form and became obvious. Bait is
  /// perfect against the mimic (RULED, Kiro Nov 30).
  mimicRevealed,

  /// No creature to bait here — the bait was not spent.
  nothingToBait,
}

/// One bait use: what happened, and until when it holds.
class BaitOutcome {
  const BaitOutcome({required this.result, this.until});

  final BaitOutcomeKind result;

  /// Match time the effect holds until (herder repel: the room
  /// timer's end; hunter pause: 2 seconds from now).
  final Duration? until;
}

/// What a trap-kit use did. The mechanics live in the hazards
/// engine; the kit's sensor and kind are rolled when the kit is
/// found (by this engine).
enum TrapKitOutcomeKind {
  /// The trap is set in the room.
  placed,

  /// The room already holds an armed placed trap — the kit was not
  /// spent.
  roomOccupied,

  /// No [HazardEngine] was passed to this engine, so no trap can be
  /// set. The kit was not spent.
  noHazardEngine,

  /// No trap kit in the slot.
  noKit,
}

/// One trap-kit use.
class TrapKitOutcome {
  const TrapKitOutcome({required this.result, this.trap});

  final TrapKitOutcomeKind result;

  /// The placed trap, when [result] is [TrapKitOutcomeKind.placed].
  final PlacedTrap? trap;
}

/// What lifting a placed trap did.
enum TrapLiftResult {
  /// The trap is lifted; the kit returns to the lifter's hotbar
  /// (or the floor, when the hotbar is full).
  lifted,

  /// The room holds no armed placed trap.
  noTrap,

  /// No [HazardEngine] was passed to this engine.
  noHazardEngine,
}

/// One trap lift.
class TrapLiftOutcome {
  const TrapLiftOutcome({required this.result, this.kit});

  final TrapLiftResult result;

  /// The recovered kit, when [result] is [TrapLiftResult.lifted].
  final Item? kit;
}

/// What the compass of roots points at.
class CompassReading {
  const CompassReading({required this.pointsAt, required this.isMimic});

  /// The room the root leans toward: the nearest room the player
  /// has already visited — or the mimic's room, when a mimic is
  /// near. Null when the player has visited nowhere else and no
  /// mimic is near.
  final Vec3? pointsAt;

  /// True when the root points at the mimic, showing the true mimic
  /// (RULED, Kiro Nov 30).
  final bool isMimic;
}

/// What a root-rope reach took from the adjacent room.
class RootRopeTake {
  const RootRopeTake({required this.taken, required this.inHotbar});

  /// The item taken, or null when the adjacent room held nothing
  /// (the rope was not spent).
  final Item? taken;

  /// True when the item went into the hotbar; false when it stayed
  /// on the floor (hotbar full) or nothing was taken.
  final bool inHotbar;
}

/// A decoy figure left in a room: a hologram of a generic character
/// (RULED form, Kiro Nov 30). It draws the Extra away from the
/// player and makes hunters pause 2–3 seconds on arrival (like
/// bait). A mimic in the room takes the hologram's form and becomes
/// obvious.
class Decoy {
  const Decoy({
    required this.position,
    required this.placedBy,
    required this.placedAt,
  });

  /// The room it stands in.
  final Vec3 position;

  /// The player who left it.
  final String placedBy;

  /// Match time it was placed.
  final Duration placedAt;
}

/// A door sealed shut with sap-glue: nothing passes, including the
/// player, for one hidden-timer cycle of the sealing room.
class SapGlueSeal {
  const SapGlueSeal({
    required this.position,
    required this.direction,
    required this.sealedBy,
    required this.until,
  });

  /// The room the seal was placed from.
  final Vec3 position;

  /// The sealed door's direction from [position].
  final Direction direction;

  /// The player who sealed it.
  final String sealedBy;

  /// Match time the seal lets go.
  final Duration until;
}

/// A tablet read in progress: reading takes 10 seconds of standing
/// still (UNRULED: 10 seconds). Moving, or taking damage,
/// interrupts the read — the tablet is not consumed.
class TabletRead {
  const TabletRead({
    required this.playerId,
    required this.slot,
    required this.mark,
    required this.startedAt,
  });

  final String playerId;

  final int slot;

  /// The mark this tablet teaches.
  final AncientMark mark;

  /// Match time the read started.
  final Duration startedAt;
}

/// A completed tablet read: the tablet goes dark, and the player
/// learns the mark's meaning — permanently.
class TabletLearned {
  const TabletLearned({required this.mark, required this.isNew});

  /// The mark learned.
  final AncientMark mark;

  /// True when the player did not know this mark before (a lore
  /// event is emitted only then).
  final bool isNew;
}

/// A specimen study in progress: studying takes the same stillness
/// as reading a tablet (10 seconds).
class SpecimenStudy {
  const SpecimenStudy({
    required this.playerId,
    required this.slot,
    required this.creatureKind,
    required this.startedAt,
  });

  final String playerId;

  final int slot;

  /// The creature this specimen came from.
  final CreatureKind creatureKind;

  /// Match time the study started.
  final Duration startedAt;
}

/// A completed specimen study: the counter for the creature is
/// learned permanently.
class SpecimenLearned {
  const SpecimenLearned({required this.creatureKind, required this.isNew});

  final CreatureKind creatureKind;

  /// True when the counter was not already learned (a lore event is
  /// emitted only then).
  final bool isNew;
}

/// The item engine: gear vs lore, the 5-slot hotbar, harvesting,
/// digestion, and the lore layer (tablets, remains, specimens,
/// ancient markings) that OmniMind updates from what players learn
/// (spec §3).
///
/// Built from a [Maze] and the match's [RoomEngine] (for match time,
/// hidden timers, and timer expiries). It owns placement (what lies
/// where), the hotbar, harvesting, and digestion. It asks
/// [KeycardEngine] about keys (it does not re-implement them) and
/// [HazardEngine] about traps (it does not re-implement them); the
/// session wires the engines together.
///
/// The engine never owns player health: heals, damage, and
/// displacement are reported in results and applied by the caller.
/// It does own item state: hotbars, floor items, marks, remains,
/// learned marks and counters.
///
/// Ruled:
/// - Two families (gear / lore); the 5-slot hotbar forces
///   use-vs-learn choices. Gear persists across matches while
///   abilities fade (the session carries the hotbar in; see
///   [carriedIn]).
/// - Keycards take one hotbar slot (RULED, Kiro Nov 30).
/// - Pruning tool: 3 clean cuts; each cut raises the room's
///   attention.
/// - Remedies: grown sap; one harvest per room per match; 25 of 100
///   HP, slow; nothing grows in the deep (veteran rooms and the
///   heart).
/// - Light: a glow-moss jar fed by remedy sap — healing and seeing
///   share one resource.
/// - Chalk: 6 marks per stick; a mark stays on the room and travels
///   with it through rotations.
/// - Bait: herders take it cleanly; hunters pause 2–3 seconds; the
///   only way to heal a companion; perfect against the mimic.
/// - Trap kits: one kit = one trap; travels with its room; liftable
///   if unused.
/// - Tablets: one teaches one mark's meaning, permanently; reading =
///   standing still and exposed; the tablet goes dark once read.
/// - Remains: a dead player's gear + wall marks + readable sigil;
///   persist across matches by room shape — shell + band (RULED,
///   Kiro Dec 1), NOT exact position.
/// - Specimens: study teaches the counter permanently; the physical
///   detector use fades as it dries out.
/// - Ancient markings translate into the organic tells of rooms and
///   their changes. The mark language is 12 marks (RULED, Kiro
///   Dec 1), big enough to notice on a SECOND pass through a room,
///   not the first.
/// - Items left on a floor are slowly digested by the room. Remains
///   do not digest; chalk marks do not digest.
/// - Load-in (RULED, Kiro Nov 24): a player's first-ever run is
///   NAKED; after that, they choose per match whether to bring gear
///   or go in naked. [carriedIn] is the gear they bring; empty means
///   naked.
/// - Mimic counterplay (RULED, Kiro Nov 30): hush-moss hides you a
///   bit, NOT long, NOT all creatures affected; the decoy figure is a
///   hologram of a generic character; the compass of roots points at
///   the mimic and shows the true mimic — rarest and hardest to
///   obtain of the three.
///
/// First-pass tuning (UNRULED — the spec's proposed values, flagged):
/// - Placement densities: pruning tool 1 per 15 rooms; light jar 1
///   per 20; chalk 1 per 10; remedy growth beginner 1 in 4 rooms,
///   intermediate 1 in 8; bait 1 per 20 rooms (beginner /
///   intermediate only); tablets 1 per 30 rooms (any band except the
///   heart); trap kits 1 per 25 rooms (intermediate / veteran only);
///   specimens 1 per 25 rooms (any band except the heart); root-rope
///   1 per 40 rooms (beginner / intermediate); hush-moss 1 per 30
///   rooms (any band except the heart); compass of roots 1 per 80
///   rooms (intermediate / veteran only); decoy figure 1 per 40
///   rooms (any band except the heart); sap-glue 1 per 30 rooms (any
///   band except the heart).
/// - Digestion clock: a dropped item digests after 5 minutes of
///   match time. Generated floor items do not digest (they are part
///   of the room's growth until taken).
/// - Room attention: +1 per cut, +2 per bare-hand harvest; an armed
///   hazard in a room at attention 3 fires on entry without a probe
///   succeeding first; attention decays by 1 per hidden-timer expiry
///   of that room.
/// - A spent pruning tool can be re-sharpened by spending one remedy
///   dose.
/// - Bare-hand harvesting works but raises the room's attention by 2
///   instead of 1.
/// - Remedy heal ticks over 30 seconds; taking damage during the
///   tick interrupts it (the dose is lost, the HP stays where it
///   was). The heal is all-or-nothing: 25 HP only when the 30
///   seconds complete.
/// - A full light jar burns for 10 minutes of match time.
/// - Marks are visible to every player who enters the room; a mark
///   can be erased by its author only.
/// - One bait restores a companion to full; a companion at zero is
///   cowering until fed.
/// - Tablet read time: 10 seconds of standing still. Specimen study
///   takes the same 10 seconds.
/// - Specimen detector: roughly 2 rooms' range, 5 minutes of match
///   time from the moment the specimen is taken.
/// - Hunter pause from bait or a decoy: 2 seconds (the ruled range
///   is 2–3 seconds; this engine takes the low end).
/// - Hush-moss affects sound-trackers (hunters, herders); it does
///   NOT affect the Extra (it watches, it does not listen), bosses,
///   or the Mannequin (it moves when unobserved — visual).
/// - The compass reveals a mimic within 4 rooms (the same range as
///   sigil detection); otherwise it points at the nearest room the
///   player has already visited.
/// - A tablet's mark is rolled when the tablet is taken, from the
///   marks that player has not yet learned (the game teaches what
///   you do not know).
/// - Remains attach to the nearest room of the same shell and band
///   in the new maze (nearest by Manhattan distance; ties break by
///   room order). When no room matches the shell and band, the
///   remains fall back to the nearest room of the same shell.
/// - A specimen's creature kind is rolled from all creature kinds
///   except the boss roster slot.
/// - The ancient-mark lexicon (the 12 marks and their meanings) is
///   itself a first-pass proposal.
/// - Each room carries 1–3 ancient marks, rolled at generation.
class ItemEngine {
  /// Build the engine for [maze] and the match's room engine
  /// [rooms]: roll fresh floor placement, place any [previousRemains]
  /// by room shape, and load [carriedIn] gear into the players'
  /// hotbars (empty means naked — the first-ever run, or a chosen
  /// naked run).
  ///
  /// [keycards] is the match's keycard engine; without it, keycard
  /// pickup reports [KeycardPickupResult.noEngine] and no card can
  /// be taken. [hazards] is the match's hazard engine; without it,
  /// trap kits cannot be set and hazard tells are unavailable.
  /// [random] is a test seam only: omit it and placement rolls fresh
  /// random, as ruled.
  ItemEngine({
    required this.maze,
    required this.rooms,
    this.keycards,
    this.hazards,
    this.matchId = '',
    List<Remains>? previousRemains,
    Map<String, List<Item>>? carriedIn,
    Random? random,
  }) : _random = random ?? Random() {
    _placeFloorItems();
    _placeRemains(previousRemains ?? const []);
    if (carriedIn != null) {
      for (final entry in carriedIn.entries) {
        final hotbar = _hotbarFor(entry.key);
        for (final item in entry.value) {
          if (!hotbar.add(item)) break;
        }
      }
    }
  }

  /// The maze this engine runs on.
  final Maze maze;

  /// The match's room engine, consulted for match time, hidden
  /// timers, and timer expiries.
  final RoomEngine rooms;

  /// The match's keycard engine, or null when no keycards can be
  /// taken through this engine.
  final KeycardEngine? keycards;

  /// The match's hazard engine, or null when trap kits cannot be
  /// set through this engine.
  final HazardEngine? hazards;

  /// The match id, carried into lore events for OmniMind.
  final String matchId;

  final Random _random;

  final Map<String, Hotbar> _hotbars = {};
  final Map<String, FloorItem> _floor = {};
  final Map<Vec3, Set<String>> _floorByRoom = {};
  final Set<Vec3> _remedyGrowth = {};
  final Set<Vec3> _harvested = {};
  final Map<Vec3, int> _attention = {};
  final Map<Vec3, List<AncientMark>> _markings = {};
  final List<ChalkMark> _marks = [];
  final Map<String, Set<AncientMark>> _learnedMarks = {};
  final Map<String, Set<CreatureKind>> _learnedCounters = {};
  final List<LoreEvent> _loreEvents = [];
  final List<Remains> _remains = [];
  final Map<String, CompanionState> _companions = {};
  final Map<String, Duration> _healStartedAt = {};
  final Map<String, Duration> _lightLitAt = {};
  final Map<String, Duration> _lightMinutes = {};
  final Map<String, Duration> _hushUntil = {};
  final Map<String, Duration> _baitRepelUntil = {};
  final Map<String, Duration> _hunterPauseUntil = {};
  final Map<String, TabletRead> _tabletReads = {};
  final Map<String, SpecimenStudy> _specimenStudies = {};
  final Map<String, Duration> _specimenTakenAt = {};
  final Set<Vec3> _tendrilCut = {};
  final Map<String, Decoy> _decoys = {};
  final Map<String, SapGlueSeal> _seals = {};
  final Map<String, Map<String, int>> _visits = {};
  int _processedEvents = 0;
  int _nextFloorId = 0;
  int _nextMarkId = 0;
  int _nextRemainsId = 0;

  // -- Queries ----------------------------------------------------

  /// The player's hotbar, created empty on first use (unless gear
  /// was carried in at construction).
  Hotbar hotbarFor(String playerId) => _hotbarFor(playerId);

  /// Floor items lying in the room at [position] (after the
  /// digestion sweep), or an empty list. Throws [ArgumentError]
  /// when the cell holds no room.
  List<FloorItem> floorItems(Vec3 position) {
    _requireRoom(position);
    _sweepDigested();
    final ids = _floorByRoom[position];
    if (ids == null) return const [];
    return ids.map((id) => _floor[id]!).toList(growable: false);
  }

  /// Every floor item in the maze (after the digestion sweep).
  List<FloorItem> get allFloorItems {
    _sweepDigested();
    return List.unmodifiable(_floor.values);
  }

  /// True when the room at [position] can grow remedy (beginner and
  /// intermediate only — nothing grows in the deep).
  bool remedyGrowsAt(Vec3 position) => _remedyGrowth.contains(position);

  /// True when the room's one remedy harvest per match is already
  /// spent.
  bool remedyHarvested(Vec3 position) => _harvested.contains(position);

  /// The room's attention: 0 at rest, +1 per cut, +2 per bare-hand
  /// harvest; decays by 1 per hidden-timer expiry of that room.
  int attentionAt(Vec3 position) {
    _sweepAttention();
    return _attention[position] ?? 0;
  }

  /// True when an armed hazard in the room fires on entry without a
  /// probe succeeding first: the room is at attention 3 or more
  /// (UNRULED tuning) and its hazard is live.
  bool hazardFiresUnprobed(Vec3 position) {
    _sweepAttention();
    if ((_attention[position] ?? 0) < 3) return false;
    if (hazards != null) return hazards!.isArmed(position);
    return rooms.roomState(position)?.hazardArmed ?? false;
  }

  /// The chalk marks written on the room's walls. Marks are visible
  /// to every player who enters the room (UNRULED tuning).
  List<ChalkMark> marksInRoom(Vec3 position) => _marks
      .where((m) => m.position == position)
      .toList(growable: false);

  /// The ancient marks carried in the room's architecture.
  List<AncientMark> markingsInRoom(Vec3 position) =>
      List.unmodifiable(_markings[position] ?? const []);

  /// True when the player can notice the room's ancient markings:
  /// they are big enough to notice on a SECOND pass through a room,
  /// not the first (RULED, Kiro Dec 1).
  bool canNoticeMarkings(String playerId, Vec3 position) =>
      (_visits[playerId]?[position.toString()] ?? 0) >= 2;

  /// The ancient marks the player can read in this room: present in
  /// the room's architecture, noticeable on this pass, and already
  /// learned. A player who has not learned a mark sees only
  /// decoration.
  List<AncientMark> readMarkings(String playerId, Vec3 position) {
    if (!canNoticeMarkings(playerId, position)) return const [];
    final learned = _learnedMarks[playerId] ?? const {};
    return (_markings[position] ?? const [])
        .where((m) => learned.contains(m))
        .toList(growable: false);
  }

  /// The marks the player has learned (permanent, across matches —
  /// the session carries them; this engine holds this match's view).
  Set<AncientMark> learnedMarks(String playerId) =>
      Set.unmodifiable(_learnedMarks[playerId] ?? const {});

  /// The creature counters the player has learned (permanent).
  Set<CreatureKind> learnedCounters(String playerId) =>
      Set.unmodifiable(_learnedCounters[playerId] ?? const {});

  /// Every lore event emitted so far, in the order they happened.
  /// One event per learning, exactly once.
  List<LoreEvent> get loreEvents => List.unmodifiable(_loreEvents);

  /// All remains in this match (never digest, never reset).
  List<Remains> get remains => List.unmodifiable(_remains);

  /// The remains lying in the room at [position], or null.
  Remains? remainsAt(Vec3 position) {
    for (final r in _remains) {
      if (r.position == position) return r;
    }
    return null;
  }

  /// The companion's fed state for [playerId]: full until it hits
  /// zero ([companionDown]), cowering until fed.
  CompanionState companionState(String playerId) =>
      _companions[playerId] ?? CompanionState.full;

  /// Light left in the player's jar: 0 when the jar is empty or the
  /// player carries no jar.
  Duration lightRemaining(String playerId) {
    final litAt = _lightLitAt[playerId];
    final minutes = _lightMinutes[playerId];
    if (litAt == null || minutes == null) return Duration.zero;
    final remaining = minutes - (rooms.elapsed - litAt);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// True when the player can read a room: their jar is lit. Without
  /// light, the player can still move and act, but cannot read a
  /// room.
  bool canReadRoom(String playerId) => lightRemaining(playerId) > Duration.zero;

  /// True while a remedy heal is ticking for [playerId].
  bool healing(String playerId) => _healStartedAt.containsKey(playerId);

  /// Match time the current heal completes, or null when no heal is
  /// ticking.
  Duration? healFinishesAt(String playerId) {
    final started = _healStartedAt[playerId];
    if (started == null) return null;
    return started + _healDuration;
  }

  /// True while hush-moss silences [playerId]'s steps.
  bool hushActive(String playerId) {
    final until = _hushUntil[playerId];
    if (until == null) return false;
    return rooms.elapsed < until;
  }

  /// Whether hush-moss affects [kind]: it silences sound-trackers
  /// (hunters, herders). It does NOT affect the Extra (it watches,
  /// it does not listen), bosses, or the Mannequin (visual) —
  /// UNRULED pick: hush-moss hides you a bit, NOT all creatures are
  /// affected (RULED, Kiro Nov 30).
  bool hushAffects(CreatureKind kind) {
    // The Extra watches, it does not listen; the Mannequin is visual.
    // Neither is fooled by silenced steps, even though the creature
    // engine classes the Extra as a herder and the Mannequin as a
    // hunter — hush-moss is about sound, not role.
    if (kind == CreatureKind.extra || kind == CreatureKind.mannequin) {
      return false;
    }
    switch (roleOf(kind)) {
      case CreatureRole.hunter:
      case CreatureRole.herder:
        return true;
      case CreatureRole.neither:
      case CreatureRole.boss:
        return false;
    }
  }

  /// True while bait repels herders from [playerId] (for the rest of
  /// the room's hidden-timer cycle when the bait was used).
  bool baitRepels(String playerId) {
    final until = _baitRepelUntil[playerId];
    if (until == null) return false;
    return rooms.elapsed < until;
  }

  /// True while hunters pause for [playerId] (2 seconds from a bait
  /// or decoy use).
  bool huntersPaused(String playerId) {
    final until = _hunterPauseUntil[playerId];
    if (until == null) return false;
    return rooms.elapsed < until;
  }

  /// True when a cut tendril makes the next probe in this room
  /// always succeed (UNRULED tuning).
  bool tendrilCutAt(Vec3 position) => _tendrilCut.contains(position);

  /// The decoy figure standing in the room at [position], or null.
  Decoy? decoyAt(Vec3 position) => _decoys[position.toString()];

  /// True when the door from [position] in [direction] is sealed shut
  /// with sap-glue (nothing passes, including the player).
  bool isDoorSealed(Vec3 position, Direction direction) {
    final now = rooms.elapsed;
    final key = _sealKey(position, direction);
    final seal = _seals[key];
    if (seal != null && now < seal.until) return true;
    final next = position + direction.offset;
    final backKey = _sealKey(next, direction.opposite);
    final back = _seals[backKey];
    return back != null && now < back.until;
  }

  // -- Placement --------------------------------------------------

  void _placeFloorItems() {
    for (final room in maze.rooms) {
      final band = room.bandName;
      // Remedy growth: beginner 1 in 4 rooms, intermediate 1 in 8.
      // Nothing grows in the deep (veteran, heart).
      if (band == 'beginner' && _random.nextInt(4) == 0) {
        _remedyGrowth.add(room.position);
      } else if (band == 'intermediate' && _random.nextInt(8) == 0) {
        _remedyGrowth.add(room.position);
      }
      _maybePlace(room, ItemKind.pruningTool, 15, (_) => 3);
      _maybePlace(room, ItemKind.light, 20, (_) => 1);
      _maybePlace(room, ItemKind.markingTool, 10, (_) => 6);
      if (band == 'beginner' || band == 'intermediate') {
        _maybePlace(room, ItemKind.bait, 20, (_) => 1);
        _maybePlace(room, ItemKind.rootRope, 40, (_) => 2);
      }
      if (band != 'heart') {
        _maybePlace(room, ItemKind.tablet, 30, (_) => 1);
        _maybePlace(room, ItemKind.specimen, 25, (_) => 1,
            detail: _rollSpecimenKind().name);
        _maybePlace(room, ItemKind.hushMoss, 30, (_) => 1);
        _maybePlace(room, ItemKind.decoyFigure, 40, (_) => 1);
        _maybePlace(room, ItemKind.sapGlue, 30, (_) => 1);
      }
      if (band == 'intermediate' || band == 'veteran') {
        _maybePlace(room, ItemKind.trapKit, 25, (_) => 1,
            detail: _rollTrapKitDetail());
        _maybePlace(room, ItemKind.compassOfRoots, 80, (_) => 3);
      }
      // Ancient markings: 1-3 marks per room, rolled at generation.
      final count = 1 + _random.nextInt(3);
      final marks = <AncientMark>{};
      while (marks.length < count) {
        marks.add(AncientMark.values[_random.nextInt(AncientMark.values.length)]);
      }
      _markings[room.position] = marks.toList(growable: false);
    }
  }

  void _maybePlace(
    MazeRoom room,
    ItemKind kind,
    int oneIn,
    int Function(MazeRoom) uses, {
    String? detail,
  }) {
    if (_random.nextInt(oneIn) != 0) return;
    _addFloorItem(Item(kind: kind, usesLeft: uses(room), detail: detail),
        room.position);
  }

  void _addFloorItem(Item item, Vec3 position, {Duration? droppedAt}) {
    final id = 'floor-${_nextFloorId++}';
    final floorItem = FloorItem(
      id: id,
      item: item,
      position: position,
      droppedAt: droppedAt,
    );
    _floor[id] = floorItem;
    _floorByRoom.putIfAbsent(position, () => <String>{}).add(id);
  }

  /// Roll a specimen's creature kind: any kind except the boss roster
  /// slot (UNRULED pick).
  CreatureKind _rollSpecimenKind() {
    final kinds = CreatureKind.values
        .where((k) => k != CreatureKind.boss)
        .toList(growable: false);
    return kinds[_random.nextInt(kinds.length)];
  }

  /// Roll a trap kit's sensor and kind. The sensor is rolled from
  /// motion / pressure / electrochemical (the item spec's three); the
  /// kind is rolled from spike / snare / lure (UNRULED pick — the
  /// spec does not say how the kind is chosen).
  String _rollTrapKitDetail() {
    const sensors = [
      TrapSensor.motion,
      TrapSensor.pressure,
      TrapSensor.electrochemical,
    ];
    final sensor = sensors[_random.nextInt(sensors.length)];
    final kind = TrapKind.values[_random.nextInt(TrapKind.values.length)];
    return '${sensor.name}/${kind.name}';
  }

  /// Parse a trap kit's `detail` back into its sensor and kind.
  static (TrapSensor, TrapKind) parseTrapKitDetail(String detail) {
    final parts = detail.split('/');
    return (
      TrapSensor.values.firstWhere((s) => s.name == parts[0]),
      TrapKind.values.firstWhere((k) => k.name == parts[1]),
    );
  }

  void _placeRemains(List<Remains> previous) {
    for (final old in previous) {
      final position = _nearestRoomOfShape(old.shell, old.band, old.position);
      if (position == null) continue;
      _remains.add(Remains(
        id: 'remains-${_nextRemainsId++}',
        deadPlayerId: old.deadPlayerId,
        shell: old.shell,
        band: old.band,
        position: position,
        gear: List.of(old.gear),
        sigil: old.sigil,
        fellAt: Duration.zero,
      ));
    }
  }

  /// The nearest room of the same shell and band to [near] (Manhattan
  /// distance; ties break by room order). Falls back to the nearest
  /// room of the same shell when no room matches the band (UNRULED
  /// pick — the fallback is not specified).
  Vec3? _nearestRoomOfShape(int shell, String band, Vec3 near) {
    Vec3? best;
    var bestDistance = 1 << 30;
    for (final room in maze.rooms) {
      if (room.shell != shell || room.bandName != band) continue;
      final distance = room.position.manhattanDistanceTo(near);
      if (distance < bestDistance) {
        bestDistance = distance;
        best = room.position;
      }
    }
    if (best != null) return best;
    for (final room in maze.rooms) {
      if (room.shell != shell) continue;
      final distance = room.position.manhattanDistanceTo(near);
      if (distance < bestDistance) {
        bestDistance = distance;
        best = room.position;
      }
    }
    return best;
  }

  // -- Hotbar, pickup, dropping -----------------------------------

  Hotbar _hotbarFor(String playerId) =>
      _hotbars.putIfAbsent(playerId, () => Hotbar());

  /// Pick up the floor item [floorItemId] in [position]: the item
  /// moves into the player's hotbar when a slot is free. A walked-over
  /// item stays on the floor when the hotbar is full (UNRULED
  /// tuning). A tablet's mark is rolled on pickup, from the marks
  /// that player has not yet learned (UNRULED reading — the game
  /// teaches what you do not know).
  PickUpOutcome pickUp(String playerId, Vec3 position, String floorItemId) {
    _requireRoom(position);
    _sweepDigested();
    final floorItem = _floor[floorItemId];
    if (floorItem == null || floorItem.position != position) {
      return const PickUpOutcome(result: PickUpResult.noSuchItem);
    }
    final hotbar = _hotbarFor(playerId);
    if (hotbar.isFull) {
      return const PickUpOutcome(result: PickUpResult.staysOnFloor);
    }
    var item = floorItem.item;
    if (item.kind == ItemKind.tablet) {
      item = item.copyWith(detail: _rollUnlearnedMark(playerId).name);
    }
    if (item.kind == ItemKind.specimen) {
      _specimenTakenAt['$playerId:${item.detail}'] = rooms.elapsed;
    }
    _removeFloorItem(floorItem);
    hotbar.add(item);
    return PickUpOutcome(result: PickUpResult.taken, item: item);
  }

  /// Walk over the room: auto-pickup, like the starter — every floor
  /// item is taken in order until the hotbar fills; the rest stay on
  /// the floor.
  WalkOverOutcome walkOver(String playerId, Vec3 position) {
    _requireRoom(position);
    final taken = <Item>[];
    final left = <FloorItem>[];
    for (final floorItem in floorItems(position)) {
      final outcome = pickUp(playerId, position, floorItem.id);
      if (outcome.result == PickUpResult.taken) {
        taken.add(outcome.item!);
      } else {
        left.add(floorItem);
      }
    }
    return WalkOverOutcome(taken: taken, left: left);
  }

  /// Take a keycard lying in [position]: asks the [KeycardEngine]
  /// for the card, and the hotbar for a slot. A walked-over card
  /// stays on the floor when the hotbar is full (UNRULED tuning).
  /// The card is only consumed from the keycard engine when it
  /// actually moves into the hotbar.
  KeycardPickup tryTakeKeycard(String playerId, Vec3 position, [KeyBand? band]) {
    _requireRoom(position);
    final engine = keycards;
    if (engine == null) {
      return const KeycardPickup(result: KeycardPickupResult.noEngine);
    }
    final inRoom = engine.keycardsInRoom(position);
    if (inRoom.isEmpty) {
      return const KeycardPickup(result: KeycardPickupResult.noCard);
    }
    if (band != null && !inRoom.contains(band)) {
      return const KeycardPickup(result: KeycardPickupResult.noCard);
    }
    final hotbar = _hotbarFor(playerId);
    if (hotbar.isFull) {
      return const KeycardPickup(result: KeycardPickupResult.staysOnFloor);
    }
    final card = engine.takeKeycard(position, band);
    if (card == null) {
      return const KeycardPickup(result: KeycardPickupResult.noCard);
    }
    hotbar.add(Item(
      kind: ItemKind.keycard,
      usesLeft: 1,
      detail: card.band.name,
    ));
    return KeycardPickup(result: KeycardPickupResult.taken, band: card.band);
  }

  /// Drop the item in [slot] into the room the player stands in.
  /// Dropping is deliberate — and dropped keycards are the generosity
  /// mechanic ("the generosity will be provided by players," Kiro
  /// Nov 23). The dropped item digests after 5 minutes of match time
  /// (UNRULED tuning). Returns the dropped item, or null when the
  /// slot was empty.
  Item? drop(String playerId, int slot, Vec3 position) {
    _requireRoom(position);
    final hotbar = _hotbarFor(playerId);
    final item = hotbar.take(slot);
    if (item == null) return null;
    _addFloorItem(item, position, droppedAt: rooms.elapsed);
    return item;
  }

  // -- Helpers ----------------------------------------------------

  void _requireRoom(Vec3 position) {
    if (maze.roomAt(position) == null) {
      throw ArgumentError.value(position, 'position', 'no room at this position');
    }
  }

  void _removeFloorItem(FloorItem floorItem) {
    _floor.remove(floorItem.id);
    _floorByRoom[floorItem.position]?.remove(floorItem.id);
  }

  AncientMark _rollUnlearnedMark(String playerId) {
    final learned = _learnedMarks[playerId] ?? const {};
    final unlearned = AncientMark.values
        .where((m) => !learned.contains(m))
        .toList(growable: false);
    if (unlearned.isEmpty) {
      return AncientMark.values[_random.nextInt(AncientMark.values.length)];
    }
    return unlearned[_random.nextInt(unlearned.length)];
  }

  /// Match time a remedy heal takes to complete (UNRULED: 30 seconds).
  static const Duration _healDuration = Duration(seconds: 30);

  /// Match time a full light jar burns (UNRULED: 10 minutes).
  static const Duration _lightBurn = Duration(minutes: 10);

  /// Match time a dropped item takes to digest (UNRULED: 5 minutes).
  static const Duration _digestAfter = Duration(minutes: 5);

  /// Seconds a hunter pauses for bait or a decoy (UNRULED pick from
  /// the ruled 2–3 seconds).
  static const int _hunterPauseSeconds = 2;

  /// Seconds a tablet read or specimen study takes standing still
  /// (UNRULED: 10 seconds).
  static const Duration _readDuration = Duration(seconds: 10);

  /// Rooms' range of a specimen's detector use (UNRULED: roughly 2).
  static const int _detectorRange = 2;

  /// Match time a specimen's detector use lasts from pickup
  /// (UNRULED: 5 minutes).
  static const Duration _detectorLife = Duration(minutes: 5);

  /// Range within which the compass of roots reveals a mimic
  /// (UNRULED: 4 rooms, the same range as sigil detection).
  static const int _compassMimicRange = 4;

  void _sweepAttention() {
    final events = rooms.elapsedEvents;
    while (_processedEvents < events.length) {
      final event = events[_processedEvents++];
      final current = _attention[event.position] ?? 0;
      if (current > 0) _attention[event.position] = current - 1;
    }
  }

  void _sweepDigested() {
    final now = rooms.elapsed;
    final digested = _floor.values
        .where((f) =>
            f.droppedAt != null && now - f.droppedAt! >= _digestAfter)
        .toList(growable: false);
    for (final floorItem in digested) {
      _removeFloorItem(floorItem);
    }
  }

  void _raiseAttention(Vec3 position, int by) {
    _attention[position] = (_attention[position] ?? 0) + by;
  }

  /// BFS distance in rooms through doors from [from] to [to], or null
  /// when unreachable.
  int? _bfsDistance(Vec3 from, Vec3 to) {
    if (from == to) return 0;
    final distance = <Vec3, int>{from: 0};
    final queue = <Vec3>[from];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      final room = maze.roomAt(current);
      if (room == null) continue;
      for (final direction in room.doors) {
        final next = current + direction.offset;
        if (!distance.containsKey(next) && maze.roomAt(next) != null) {
          distance[next] = distance[current]! + 1;
          if (next == to) return distance[next];
          queue.add(next);
        }
      }
    }
    return null;
  }

  String _sealKey(Vec3 position, Direction direction) =>
      '${position.toString()}:${direction.name}';

  // -- Pruning, harvesting, re-sharpening -------------------------

  /// Cut with the pruning tool in [slot]: one clean cut, removing
  /// one grown thing from the room. Each cut raises the room's
  /// attention by 1 (ruled). Returns what was cut; when there is
  /// nothing to cut, the cut is not spent.
  CutResult cut(
    String playerId,
    int slot,
    Vec3 position,
    CutTarget target, {
    String? graftId,
  }) {
    _requireRoom(position);
    final hotbar = _hotbarFor(playerId);
    final tool = hotbar[slot];
    if (tool == null || tool.kind != ItemKind.pruningTool) {
      return const CutResult(result: CutResultKind.noTool);
    }
    switch (target) {
      case CutTarget.remedyHarvest:
        if (!remedyGrowsAt(position) || remedyHarvested(position)) {
          return const CutResult(result: CutResultKind.nothingToCut);
        }
        _harvested.add(position);
        _raiseAttention(position, 1);
        final use = hotbar.spend(slot);
        final dose = _giveDose(playerId, position);
        return CutResult(
          result: CutResultKind.cut,
          remedyDose: dose,
          usesLeft: use.usesLeft,
        );
      case CutTarget.lightRefill:
        final lightSlot = hotbar.slotOfKind(ItemKind.light);
        if (lightSlot == null) {
          return const CutResult(result: CutResultKind.nothingToCut);
        }
        _raiseAttention(position, 1);
        final use = hotbar.spend(slot);
        _lightLitAt[playerId] = rooms.elapsed;
        _lightMinutes[playerId] = _lightBurn;
        return CutResult(
          result: CutResultKind.cut,
          usesLeft: use.usesLeft,
        );
      case CutTarget.hazardTendril:
        final room = maze.roomAt(position)!;
        if (!room.isHazard) {
          return const CutResult(result: CutResultKind.nothingToCut);
        }
        _tendrilCut.add(position);
        _raiseAttention(position, 1);
        final use = hotbar.spend(slot);
        return CutResult(
          result: CutResultKind.cut,
          usesLeft: use.usesLeft,
        );
      case CutTarget.graftStem:
        if (graftId == null) {
          throw ArgumentError.value(
            graftId,
            'graftId',
            'required when cutting a graft stem',
          );
        }
        _raiseAttention(position, 1);
        final use = hotbar.spend(slot);
        return CutResult(
          result: CutResultKind.cut,
          graftId: graftId,
          usesLeft: use.usesLeft,
        );
    }
  }

  /// Harvest remedy by bare hands: no tool needed, but the room
  /// notices being torn, not cut — attention rises by 2 instead of 1
  /// (UNRULED). One harvest per room per match; nothing grows in the
  /// deep. Returns the dose harvested, or null when nothing grows
  /// here or the room is already harvested.
  Item? harvestByHand(String playerId, Vec3 position) {
    _requireRoom(position);
    if (!remedyGrowsAt(position) || remedyHarvested(position)) {
      return null;
    }
    _harvested.add(position);
    _raiseAttention(position, 2);
    return _giveDose(playerId, position);
  }

  /// Re-sharpen a spent pruning tool by spending one remedy dose
  /// (UNRULED: the sap is the whetstone — the grown economy feeding
  /// itself). Returns true when the tool was re-sharpened to 3 cuts.
  bool resharpen(String playerId, int toolSlot, int remedySlot) {
    final hotbar = _hotbarFor(playerId);
    final tool = hotbar[toolSlot];
    final remedy = hotbar[remedySlot];
    if (tool == null ||
        tool.kind != ItemKind.pruningTool ||
        tool.usesLeft != 0) {
      return false;
    }
    if (remedy == null || remedy.kind != ItemKind.remedy) {
      return false;
    }
    hotbar.use(remedySlot);
    _hotbars[playerId]!._items[toolSlot] =
        tool.copyWith(usesLeft: 3);
    return true;
  }

  /// Give the player one remedy dose: into the hotbar when a slot is
  /// free (stacking onto a carried remedy when one is there), else
  /// onto the floor where they stand. Returns the dose.
  Item _giveDose(String playerId, Vec3 position) {
    final hotbar = _hotbarFor(playerId);
    final carried = hotbar.findKind(ItemKind.remedy);
    if (carried != null) {
      final slot = hotbar.slotOfKind(ItemKind.remedy)!;
      final stacked = carried.copyWith(usesLeft: carried.usesLeft + 1);
      _hotbars[playerId]!._items[slot] = stacked;
      return stacked;
    }
    final dose = const Item(kind: ItemKind.remedy, usesLeft: 1);
    if (hotbar.add(dose)) return dose;
    // Hotbar full: the dose stays on the floor where the player
    // stands.
    _addFloorItem(dose, position);
    return dose;
  }

  // -- Healing and light ------------------------------------------

  /// Start a remedy heal: one dose is spent now; 25 HP arrives only
  /// when the 30 seconds complete ([completeHeal]). Taking damage
  /// during the tick interrupts it ([interruptHeal]) — the dose is
  /// lost, the HP stays where it was (UNRULED tuning). Returns true
  /// when a heal started.
  bool startHeal(String playerId, int slot) {
    final hotbar = _hotbarFor(playerId);
    final remedy = hotbar[slot];
    if (remedy == null || remedy.kind != ItemKind.remedy) return false;
    if (_healStartedAt.containsKey(playerId)) return false;
    hotbar.use(slot);
    _healStartedAt[playerId] = rooms.elapsed;
    return true;
  }

  /// Complete a remedy heal: 25 HP when the 30 seconds have passed
  /// since [startHeal], or null when the heal is still ticking (or
  /// none is running). The caller applies the HP.
  int? completeHeal(String playerId) {
    final started = _healStartedAt[playerId];
    if (started == null) return null;
    if (rooms.elapsed - started < _healDuration) return null;
    _healStartedAt.remove(playerId);
    return 25;
  }

  /// Interrupt a ticking heal (moved? no — took damage): the dose is
  /// already spent, the HP stays where it was.
  void interruptHeal(String playerId) {
    _healStartedAt.remove(playerId);
  }

  /// Refill the glow-moss jar in [lightSlot] with one remedy dose
  /// from [remedySlot]: healing and seeing share one resource. A
  /// full jar burns for 10 minutes (UNRULED). Returns true when the
  /// jar was refilled.
  bool refillJar(String playerId, int lightSlot, int remedySlot) {
    final hotbar = _hotbarFor(playerId);
    final jar = hotbar[lightSlot];
    final remedy = hotbar[remedySlot];
    if (jar == null || jar.kind != ItemKind.light) return false;
    if (remedy == null || remedy.kind != ItemKind.remedy) return false;
    hotbar.use(remedySlot);
    _lightLitAt[playerId] = rooms.elapsed;
    _lightMinutes[playerId] = _lightBurn;
    return true;
  }

  /// Read the room's tells: the chalk marks on its walls, the
  /// hazard's sensor kind, and the ancient marks the player can
  /// notice. Returns null without light — the jar shows the tells
  /// darkness hides.
  RoomTells? readRoomTells(String playerId, Vec3 position) {
    _requireRoom(position);
    if (!canReadRoom(playerId)) return null;
    TrapSensor? sensor;
    if (hazards != null && hazards!.hazardKind(position) != null) {
      sensor = hazards!.sensorOf(position);
    }
    return RoomTells(
      position: position,
      marks: marksInRoom(position),
      hazardSensor: sensor,
      markings: canNoticeMarkings(playerId, position)
          ? markingsInRoom(position)
          : const [],
    );
  }

  // -- Chalk marks -------------------------------------------------

  /// Write a chalk mark on the room's wall: consumes one mark from
  /// the stick (6 per stick, ruled). Returns the written mark, or
  /// null when the slot holds no chalk.
  ChalkMark? writeMark(
    String playerId,
    int slot,
    Vec3 position,
    String text,
  ) {
    _requireRoom(position);
    final hotbar = _hotbarFor(playerId);
    final chalk = hotbar[slot];
    if (chalk == null || chalk.kind != ItemKind.markingTool) {
      return null;
    }
    hotbar.use(slot);
    final mark = ChalkMark(
      id: 'mark-${_nextMarkId++}',
      author: playerId,
      text: text,
      position: position,
    );
    _marks.add(mark);
    return mark;
  }

  /// Erase a chalk mark: only its author may erase it (UNRULED
  /// tuning). Returns true when a mark was erased.
  bool eraseMark(String playerId, Vec3 position, String markId) {
    final index = _marks.indexWhere(
      (m) => m.id == markId && m.position == position,
    );
    if (index < 0) return false;
    if (_marks[index].author != playerId) return false;
    _marks.removeAt(index);
    return true;
  }

  /// Record a visit: the session calls this when a player enters a
  /// room. Ancient markings become noticeable on the second pass,
  /// not the first (RULED, Kiro Dec 1).
  void noteVisit(String playerId, Vec3 position) {
    _requireRoom(position);
    final visits = _visits.putIfAbsent(playerId, () => {});
    final key = position.toString();
    visits[key] = (visits[key] ?? 0) + 1;
  }

  // -- Bait and companions -----------------------------------------

  /// Use bait on the creature in the room: herders eat it cleanly
  /// and leave the player alone for the rest of this room's
  /// hidden-timer cycle; hunters pause 2 seconds; a mimic takes the
  /// bait's form and becomes obvious. [position] is the room the
  /// bait is used in (needed for the herder repel's length).
  /// Returns what happened; the bait is spent except when there is
  /// nothing to bait.
  BaitOutcome useBait(
    String playerId,
    int slot, {
    CreatureKind? targetKind,
    Vec3? position,
  }) {
    if (position != null) _requireRoom(position);
    final hotbar = _hotbarFor(playerId);
    final bait = hotbar[slot];
    if (bait == null || bait.kind != ItemKind.bait) {
      return const BaitOutcome(result: BaitOutcomeKind.nothingToBait);
    }
    if (targetKind == null) {
      return const BaitOutcome(result: BaitOutcomeKind.nothingToBait);
    }
    if (targetKind == CreatureKind.extra) {
      hotbar.use(slot);
      return const BaitOutcome(result: BaitOutcomeKind.mimicRevealed);
    }
    switch (roleOf(targetKind)) {
      case CreatureRole.herder:
        hotbar.use(slot);
        final until = position == null
            ? rooms.elapsed
            : rooms.elapsed + rooms.timerRemaining(position);
        _baitRepelUntil[playerId] = until;
        return BaitOutcome(result: BaitOutcomeKind.herderRepelled, until: until);
      case CreatureRole.hunter:
        hotbar.use(slot);
        final until =
            rooms.elapsed + Duration(seconds: _hunterPauseSeconds);
        _hunterPauseUntil[playerId] = until;
        return BaitOutcome(result: BaitOutcomeKind.hunterPaused, until: until);
      case CreatureRole.neither:
      case CreatureRole.boss:
        return const BaitOutcome(result: BaitOutcomeKind.nothingToBait);
    }
  }

  /// Feed a companion one bait: the only way to heal a companion.
  /// One bait restores a companion to full (UNRULED tuning). Returns
  /// true when a bait was fed.
  bool feedCompanion(String playerId, int slot) {
    final hotbar = _hotbarFor(playerId);
    final bait = hotbar[slot];
    if (bait == null || bait.kind != ItemKind.bait) return false;
    hotbar.use(slot);
    _companions[playerId] = CompanionState.full;
    return true;
  }

  /// Mark the player's companion down at zero: it is cowering — it
  /// will not sense the Extra, and it will not warn of hazards —
  /// until fed (UNRULED tuning). The session calls this when the
  /// companion hits zero; the items engine does not own companions.
  void companionDown(String playerId) {
    _companions[playerId] = CompanionState.cowering;
  }

  // -- Trap kits ----------------------------------------------------

  /// Set a trap kit in the room: the kit's sensor and kind were
  /// rolled when the kit was found. The trap is set through the
  /// [HazardEngine] — this engine does not re-implement it. The kit
  /// is spent only when a trap is actually set.
  TrapKitOutcome useTrapKit(String playerId, int slot, Vec3 position) {
    _requireRoom(position);
    final hotbar = _hotbarFor(playerId);
    final kit = hotbar[slot];
    if (kit == null || kit.kind != ItemKind.trapKit) {
      return const TrapKitOutcome(result: TrapKitOutcomeKind.noKit);
    }
    final engine = hazards;
    if (engine == null) {
      return const TrapKitOutcome(
        result: TrapKitOutcomeKind.noHazardEngine,
      );
    }
    final (sensor, kind) = parseTrapKitDetail(kit.detail ?? 'motion/spike');
    final trap = engine.placeTrap(
      position,
      sensor: sensor,
      kind: kind,
      owner: playerId,
    );
    if (trap == null) {
      return const TrapKitOutcome(result: TrapKitOutcomeKind.roomOccupied);
    }
    hotbar.use(slot);
    return TrapKitOutcome(result: TrapKitOutcomeKind.placed, trap: trap);
  }

  /// Lift an armed placed trap back up: the kit returns to the
  /// lifter's hotbar (or the floor, when the hotbar is full). Anyone
  /// may lift an armed trap (the hazards engine's ruling).
  TrapLiftOutcome liftTrap(String playerId, Vec3 position) {
    _requireRoom(position);
    final engine = hazards;
    if (engine == null) {
      return const TrapLiftOutcome(result: TrapLiftResult.noHazardEngine);
    }
    final trap = engine.liftTrap(position);
    if (trap == null) {
      return const TrapLiftOutcome(result: TrapLiftResult.noTrap);
    }
    final kit = Item(
      kind: ItemKind.trapKit,
      usesLeft: 1,
      detail: '${trap.sensor.name}/${trap.kind.name}',
    );
    final hotbar = _hotbarFor(playerId);
    if (hotbar.add(kit)) {
      return TrapLiftOutcome(result: TrapLiftResult.lifted, kit: kit);
    }
    _addFloorItem(kit, position);
    return TrapLiftOutcome(result: TrapLiftResult.lifted, kit: kit);
  }

  // -- Tablets and specimens -----------------------------------------

  /// Start reading a tablet: 10 seconds of standing still
  /// (UNRULED: 10 seconds). Returns the read in progress, or null
  /// when the slot holds no readable tablet (empty, or already dark).
  TabletRead? startTabletRead(String playerId, int slot) {
    final hotbar = _hotbarFor(playerId);
    final tablet = hotbar[slot];
    if (tablet == null ||
        tablet.kind != ItemKind.tablet ||
        tablet.usesLeft <= 0 ||
        tablet.detail == null) {
      return null;
    }
    final mark =
        AncientMark.values.firstWhere((m) => m.name == tablet.detail);
    final read = TabletRead(
      playerId: playerId,
      slot: slot,
      mark: mark,
      startedAt: rooms.elapsed,
    );
    _tabletReads[playerId] = read;
    return read;
  }

  /// Complete a tablet read: the tablet goes dark, and the player
  /// learns the mark's meaning — permanently. Returns null when no
  /// read is in progress or the 10 seconds have not passed.
  TabletLearned? completeTabletRead(String playerId) {
    final read = _tabletReads[playerId];
    if (read == null) return null;
    if (rooms.elapsed - read.startedAt < _readDuration) return null;
    _tabletReads.remove(playerId);
    final hotbar = _hotbarFor(playerId);
    hotbar.spend(read.slot);
    final learned = _learnedMarks.putIfAbsent(playerId, () => {});
    final isNew = learned.add(read.mark);
    if (isNew) {
      _loreEvents.add(LoreEvent(
        kind: LoreKind.tablet,
        learnedId: read.mark.name,
        playerId: playerId,
        matchId: matchId,
        at: rooms.elapsed,
      ));
    }
    return TabletLearned(mark: read.mark, isNew: isNew);
  }

  /// Interrupt a tablet read (moved, or took damage): the tablet is
  /// not consumed — it can be read again.
  void cancelTabletRead(String playerId) {
    _tabletReads.remove(playerId);
  }

  /// Start studying a specimen: the same stillness as reading a
  /// tablet (10 seconds). Returns the study in progress, or null
  /// when the slot holds no specimen.
  SpecimenStudy? startSpecimenStudy(String playerId, int slot) {
    final hotbar = _hotbarFor(playerId);
    final specimen = hotbar[slot];
    if (specimen == null ||
        specimen.kind != ItemKind.specimen ||
        specimen.detail == null) {
      return null;
    }
    final kind = CreatureKind.values
        .firstWhere((k) => k.name == specimen.detail);
    final study = SpecimenStudy(
      playerId: playerId,
      slot: slot,
      creatureKind: kind,
      startedAt: rooms.elapsed,
    );
    _specimenStudies[playerId] = study;
    return study;
  }

  /// Complete a specimen study: the counter for the creature is
  /// learned permanently. Returns null when no study is in progress
  /// or the 10 seconds have not passed. The specimen stays in the
  /// hotbar — studying does not consume it.
  SpecimenLearned? completeSpecimenStudy(String playerId) {
    final study = _specimenStudies[playerId];
    if (study == null) return null;
    if (rooms.elapsed - study.startedAt < _readDuration) return null;
    _specimenStudies.remove(playerId);
    final learned = _learnedCounters.putIfAbsent(playerId, () => {});
    final isNew = learned.add(study.creatureKind);
    if (isNew) {
      _loreEvents.add(LoreEvent(
        kind: LoreKind.specimen,
        learnedId: study.creatureKind.name,
        playerId: playerId,
        matchId: matchId,
        at: rooms.elapsed,
      ));
    }
    return SpecimenLearned(creatureKind: study.creatureKind, isNew: isNew);
  }

  /// Interrupt a specimen study: the specimen is not consumed.
  void cancelSpecimenStudy(String playerId) {
    _specimenStudies.remove(playerId);
  }

  /// True when a specimen the player carries shivers: its creature
  /// is near (roughly 2 rooms, UNRULED) and the detector use has
  /// not dried out (5 minutes from pickup, UNRULED). [creaturePositions]
  /// are the positions of creatures of [kind] in the match (the
  /// session reads them from the creature engine).
  bool specimenDetects(
    String playerId,
    CreatureKind kind,
    Vec3 playerPosition,
    List<Vec3> creaturePositions,
  ) {
    final hotbar = _hotbarFor(playerId);
    final specimen = hotbar.findKind(ItemKind.specimen);
    if (specimen == null || specimen.detail != kind.name) return false;
    final takenAt = _specimenTakenAt['$playerId:${kind.name}'];
    if (takenAt == null) return false;
    if (rooms.elapsed - takenAt >= _detectorLife) return false;
    for (final creaturePosition in creaturePositions) {
      final distance = _bfsDistance(playerPosition, creaturePosition);
      if (distance != null && distance <= _detectorRange) return true;
    }
    return false;
  }

  // -- Remains ---------------------------------------------------------

  /// Record a death: the player's remains appear in the room where
  /// they fell — their hotbar items (gear), and their sigil when
  /// they carried one. Their chalk marks are already on the walls.
  /// Returns the remains.
  Remains recordDeath(
    String playerId,
    Vec3 position, {
    List<Item> gear = const [],
    Sigil? sigil,
  }) {
    _requireRoom(position);
    final room = maze.roomAt(position)!;
    final remains = Remains(
      id: 'remains-${_nextRemainsId++}',
      deadPlayerId: playerId,
      shell: room.shell,
      band: room.bandName,
      position: position,
      gear: List.of(gear),
      sigil: sigil,
      fellAt: rooms.elapsed,
    );
    _remains.add(remains);
    return remains;
  }

  /// Take gear from remains: free, but each piece needs a hotbar
  /// slot. Gear that does not fit stays in the remains. Returns the
  /// gear taken.
  List<Item> takeRemainsGear(String playerId, String remainsId) {
    final remains = _remains.firstWhere(
      (r) => r.id == remainsId,
      orElse: () => throw ArgumentError.value(
        remainsId,
        'remainsId',
        'no such remains',
      ),
    );
    final hotbar = _hotbarFor(playerId);
    final taken = <Item>[];
    final left = <Item>[];
    for (final item in remains.gear) {
      if (hotbar.add(item)) {
        taken.add(item);
      } else {
        left.add(item);
      }
    }
    final index = _remains.indexOf(remains);
    _remains[index] = Remains(
      id: remains.id,
      deadPlayerId: remains.deadPlayerId,
      shell: remains.shell,
      band: remains.band,
      position: remains.position,
      gear: left,
      sigil: remains.sigil,
      fellAt: remains.fellAt,
    );
    return taken;
  }

  /// Take the dead player's sigil from remains: it names the graft
  /// and the challenge. Taking it marks the taker — the
  /// Congregation notices (UNRULED). Returns the sigil, or null
  /// when these remains hold no sigil (or it was already taken).
  Sigil? takeRemainsSigil(String playerId, String remainsId) {
    final index = _remains.indexWhere((r) => r.id == remainsId);
    if (index < 0) {
      throw ArgumentError.value(remainsId, 'remainsId', 'no such remains');
    }
    final remains = _remains[index];
    final sigil = remains.sigil;
    if (sigil == null) return null;
    _remains[index] = Remains(
      id: remains.id,
      deadPlayerId: remains.deadPlayerId,
      shell: remains.shell,
      band: remains.band,
      position: remains.position,
      gear: remains.gear,
      sigil: null,
      fellAt: remains.fellAt,
    );
    // The taker is marked: the Congregation notices. The mark is the
    // session's to carry — this engine records only that the sigil
    // was taken by [playerId] (the return value is the signal).
    return sigil;
  }

  // -- Mimic counterplay: hush-moss, compass, decoy -------------------

  /// Press hush-moss over the mouth: the player's steps are silent
  /// for one hidden-timer cycle of [position]'s room — sound sensors
  /// do not fire, and hunters lose the trail for the cycle. Returns
  /// true when the moss was spent.
  bool useHushMoss(String playerId, int slot, Vec3 position) {
    _requireRoom(position);
    final hotbar = _hotbarFor(playerId);
    final moss = hotbar[slot];
    if (moss == null || moss.kind != ItemKind.hushMoss) return false;
    hotbar.use(slot);
    _hushUntil[playerId] =
        rooms.elapsed + rooms.timerRemaining(position);
    return true;
  }

  /// Consult the compass of roots: it leans toward the nearest room
  /// the player has already visited — a way back, not a way forward
  /// (it never points at the exit). When a mimic is near (within 4
  /// rooms, UNRULED), it points at the mimic instead, showing the
  /// true mimic (RULED, Kiro Nov 30). Consumes one of 3 uses.
  /// Returns null when the slot holds no compass.
  CompassReading? useCompass(
    String playerId,
    int slot, {
    required Vec3 from,
    required List<Vec3> visitedRooms,
    required List<Vec3> mimicPositions,
  }) {
    final hotbar = _hotbarFor(playerId);
    final compass = hotbar[slot];
    if (compass == null || compass.kind != ItemKind.compassOfRoots) {
      return null;
    }
    hotbar.use(slot);
    Vec3? nearestMimic;
    var nearestMimicDistance = 1 << 30;
    for (final mimic in mimicPositions) {
      final distance = _bfsDistance(from, mimic);
      if (distance != null &&
          distance <= _compassMimicRange &&
          distance < nearestMimicDistance) {
        nearestMimicDistance = distance;
        nearestMimic = mimic;
      }
    }
    if (nearestMimic != null) {
      return CompassReading(pointsAt: nearestMimic, isMimic: true);
    }
    Vec3? nearestVisited;
    var nearestVisitedDistance = 1 << 30;
    for (final visited in visitedRooms) {
      if (visited == from) continue;
      final distance = _bfsDistance(from, visited);
      if (distance != null && distance < nearestVisitedDistance) {
        nearestVisitedDistance = distance;
        nearestVisited = visited;
      }
    }
    return CompassReading(pointsAt: nearestVisited, isMimic: false);
  }

  /// Reach through a doorway with a root-rope: take an item from the
  /// adjacent room without entering it. Consumes one of 2 uses per
  /// rope. Returns what was taken (null when the adjacent room held
  /// nothing — the rope was not spent).
  RootRopeTake useRootRope(
    String playerId,
    int slot,
    Vec3 from,
    Direction direction,
  ) {
    _requireRoom(from);
    final room = maze.roomAt(from)!;
    if (!room.doors.contains(direction)) {
      return const RootRopeTake(taken: null, inHotbar: false);
    }
    final next = from + direction.offset;
    if (maze.roomAt(next) == null) {
      return const RootRopeTake(taken: null, inHotbar: false);
    }
    final items = floorItems(next);
    if (items.isEmpty) {
      return const RootRopeTake(taken: null, inHotbar: false);
    }
    final hotbar = _hotbarFor(playerId);
    final rope = hotbar[slot];
    if (rope == null || rope.kind != ItemKind.rootRope) {
      return const RootRopeTake(taken: null, inHotbar: false);
    }
    final floorItem = items.first;
    hotbar.use(slot);
    _removeFloorItem(floorItem);
    var item = floorItem.item;
    if (item.kind == ItemKind.tablet) {
      item = item.copyWith(detail: _rollUnlearnedMark(playerId).name);
    }
    if (item.kind == ItemKind.specimen) {
      _specimenTakenAt['$playerId:${item.detail}'] = rooms.elapsed;
    }
    if (hotbar.add(item)) {
      return RootRopeTake(taken: item, inHotbar: true);
    }
    _addFloorItem(item, from);
    return RootRopeTake(taken: item, inHotbar: false);
  }

  /// Leave a decoy figure in the room: a hologram of a generic
  /// character (RULED form, Kiro Nov 30). It draws the Extra away
  /// from the player, makes hunters pause 2–3 seconds on arrival,
  /// and a mimic in the room takes the hologram's form and becomes
  /// obvious. Returns the decoy left, or null when the slot holds no
  /// figure.
  Decoy? placeDecoy(String playerId, int slot, Vec3 position) {
    _requireRoom(position);
    final hotbar = _hotbarFor(playerId);
    final figure = hotbar[slot];
    if (figure == null || figure.kind != ItemKind.decoyFigure) {
      return null;
    }
    hotbar.use(slot);
    final decoy = Decoy(
      position: position,
      placedBy: playerId,
      placedAt: rooms.elapsed,
    );
    _decoys[position.toString()] = decoy;
    return decoy;
  }

  /// Seal one door shut with sap-glue: nothing passes, including the
  /// player, for one hidden-timer cycle of the sealing room. Returns
  /// the seal, or null when the slot holds no sap-glue (or the room
  /// has no door that way).
  SapGlueSeal? useSapGlue(
    String playerId,
    int slot,
    Vec3 position,
    Direction direction,
  ) {
    _requireRoom(position);
    final room = maze.roomAt(position)!;
    if (!room.doors.contains(direction)) return null;
    final hotbar = _hotbarFor(playerId);
    final glue = hotbar[slot];
    if (glue == null || glue.kind != ItemKind.sapGlue) return null;
    hotbar.use(slot);
    final seal = SapGlueSeal(
      position: position,
      direction: direction,
      sealedBy: playerId,
      until: rooms.elapsed + rooms.timerRemaining(position),
    );
    _seals[_sealKey(position, direction)] = seal;
    return seal;
  }
}
