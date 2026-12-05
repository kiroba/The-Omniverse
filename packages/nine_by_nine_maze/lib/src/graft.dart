import 'dart:math';

import 'creature.dart';
import 'maze.dart';
import 'room_engine.dart';
import 'vec3.dart';

/// A graft family: what the graft assists (RULED, Kiro Dec 1,
/// spec §3.6.4). Three families, three grafts each.
enum GraftFamily {
  /// Help the player read the maze.
  sight,

  /// Help the player move through the maze.
  movement,

  /// Help the player survive the maze.
  resistance,
}

/// An ability as a graft: found in the world, carried for one match,
/// faded on leaving — unless it is the secret ability (§3.6.3).
class Graft {
  const Graft({
    required this.id,
    required this.name,
    required this.family,
    required this.level,
    required this.challenge,
  });

  /// Stable id, e.g. `farseeing`.
  final String id;

  /// Display name, e.g. `Farseeing`.
  final String name;

  /// Which family it belongs to (RULED, Kiro Dec 1).
  final GraftFamily family;

  /// 1-3. Lower level = harder to steal AND to kill for. Level is
  /// take-difficulty, not power — all grafts are equal in strength
  /// (flat, lateral). Set by band: beginner 3, intermediate 2,
  /// veteran 1 (RULED, Kiro Dec 1).
  final int level;

  /// What completes it (earns a sigil).
  final String challenge;

  /// The graft level for a room in [shell]: beginner (S1-S2) 3,
  /// intermediate (S3-S4) 2, veteran (S5-S6) 1.
  static int levelForShell(int shell) {
    if (shell <= 2) return 3;
    if (shell <= 4) return 2;
    return 1;
  }

  @override
  bool operator ==(Object other) =>
      other is Graft &&
      other.id == id &&
      other.name == name &&
      other.family == family &&
      other.level == level &&
      other.challenge == challenge;

  @override
  int get hashCode => Object.hash(id, name, family, level, challenge);

  @override
  String toString() => 'Graft($name, $family, level $level)';
}

/// The graft catalogue (RULED, Kiro Dec 1, spec §3.6.4): three
/// families, three grafts each. Levels here are the catalogue's
/// nominal levels; a boss's graft takes the level of its band
/// ([Graft.levelForShell]).
class GraftCatalogue {
  // Sight — help the player read the maze.
  /// Chalk marks are readable one room further away.
  static const Graft farseeing = Graft(
    id: 'farseeing',
    name: 'Farseeing',
    family: GraftFamily.sight,
    level: 2,
    challenge: 'Read 5 chalk marks',
  );

  /// The room's hidden timer can be heard as a hum one room away
  /// (the Choir's song, learned).
  static const Graft keenEar = Graft(
    id: 'keen-ear',
    name: 'Keen Ear',
    family: GraftFamily.sight,
    level: 2,
    challenge: 'Hear 3 hidden timers',
  );

  /// A tablet teaches two marks at once.
  static const Graft deepRead = Graft(
    id: 'deep-read',
    name: 'Deep Read',
    family: GraftFamily.sight,
    level: 2,
    challenge: 'Learn 4 marks from tablets',
  );

  // Movement — help the player move through the maze.
  /// Steps do not trip pressure sensors the player has already
  /// probed.
  static const Graft softStep = Graft(
    id: 'soft-step',
    name: 'Soft Step',
    family: GraftFamily.movement,
    level: 2,
    challenge: 'Cross 5 probed pressure sensors silently',
  );

  /// One extra room of movement per hidden-timer cycle.
  static const Graft longStride = Graft(
    id: 'long-stride',
    name: 'Long Stride',
    family: GraftFamily.movement,
    level: 2,
    challenge: 'Move 10 extra rooms',
  );

  /// Moving does not raise room attention.
  static const Graft lightStep = Graft(
    id: 'light-step',
    name: 'Light Step',
    family: GraftFamily.movement,
    level: 2,
    challenge: 'Move through 8 rooms without raising attention',
  );

  // Resistance — help the player survive the maze.
  /// The first hazard hit per match does half damage.
  static const Graft thickSkin = Graft(
    id: 'thick-skin',
    name: 'Thick Skin',
    family: GraftFamily.resistance,
    level: 2,
    challenge: 'Survive a hazard hit',
  );

  /// Spore-cloud rooms do not damage the bearer.
  static const Graft deepBreath = Graft(
    id: 'deep-breath',
    name: 'Deep Breath',
    family: GraftFamily.resistance,
    level: 2,
    challenge: 'Cross 3 spore-cloud rooms unharmed',
  );

  /// Panic passes twice as fast.
  static const Graft steadyHeart = Graft(
    id: 'steady-heart',
    name: 'Steady Heart',
    family: GraftFamily.resistance,
    level: 2,
    challenge: 'Recover from panic 3 times',
  );

  /// All nine grafts.
  static const List<Graft> all = [
    farseeing,
    keenEar,
    deepRead,
    softStep,
    longStride,
    lightStep,
    thickSkin,
    deepBreath,
    steadyHeart,
  ];

  /// The graft with [id], or null.
  static Graft? byId(String id) {
    for (final graft in all) {
      if (graft.id == id) return graft;
    }
    return null;
  }
}

/// A sigil: a permanent mark earned by completing a graft's challenge
/// while carrying it. Detects a nearby ability at ~4 rooms' range —
/// except boss-room abilities, which sigils cannot detect.
class Sigil {
  const Sigil({required this.graftId, required this.earnedAt});

  final String graftId;
  final DateTime earnedAt;

  @override
  bool operator ==(Object other) =>
      other is Sigil &&
      other.graftId == graftId &&
      other.earnedAt == earnedAt;

  @override
  int get hashCode => Object.hash(graftId, earnedAt);

  @override
  String toString() => 'Sigil($graftId at $earnedAt)';
}

/// What happens when a graft is taken from a boss.
enum GraftTake {
  /// Killed the boss for it: clean listed abilities.
  cleanKill,

  /// Stole it while the boss lives: HEIGHTENED abilities carrying
  /// NEGATIVES; the boss drops everything and hunts the thief; the
  /// environment grows more hostile while the boss lives.
  stolen,
}

/// The state of a stolen graft.
enum StolenGraftState {
  /// The thief still holds it and the boss still lives.
  live,

  /// Others killed the boss: the frenzy ends, the graft goes INERT.
  inert,

  /// The thief killed their own boss: the graft is CHARGED — 2x —
  /// and the charge also hits all enemy NPCs.
  charged,

  /// The thief escaped with it: effects permanent for the rest of
  /// the match; the boss targets EVERYBODY, spamming minions until
  /// all players are dead or escaped.
  escapedWith,
}

/// A graft a player carries for this match.
class CarriedGraft {
  CarriedGraft({
    required this.graft,
    required this.take,
    this.stolenState,
  }) : completions = 0,
       charged = false;

  /// The graft carried.
  final Graft graft;

  /// How it was taken: clean kill or steal.
  final GraftTake take;

  /// The state of the steal, or null for a clean kill.
  StolenGraftState? stolenState;

  /// Challenge completions toward the sigil so far.
  int completions;

  /// True once a stolen graft is CHARGED (2x) — the thief killed
  /// their own boss. The charge also hits all enemy NPCs.
  bool charged;

  /// True while the graft is heightened: stolen and still live (or
  /// charged — the charge is the heightened state at 2x, with the
  /// negatives still on).
  bool get heightened =>
      take == GraftTake.stolen &&
      (stolenState == StolenGraftState.live ||
          stolenState == StolenGraftState.charged);

  /// True when the graft is inert: others killed the boss, so the
  /// frenzy ended and the heightened effects and negatives both
  /// switched off.
  bool get inert => stolenState == StolenGraftState.inert;

  /// Challenge completions needed to earn the sigil: one normally,
  /// two for a heightened graft (RULED, Kiro Dec 1 — a heightened
  /// graft's challenge is harder).
  int get completionsRequired => heightened ? 2 : 1;

  /// True when the sigil is earned: completions reached the required
  /// count.
  bool get sigilEarned => completions >= completionsRequired;

  @override
  String toString() =>
      'CarriedGraft(${graft.name}, $take'
      '${stolenState == null ? '' : ', $stolenState'}'
      '${charged ? ', CHARGED' : ''}, $completions/$completionsRequired)';
}

/// The three negatives a heightened (stolen) graft carries (RULED,
/// Kiro Dec 1): louder to every sensor, room attention rises twice as
/// fast, sigil takes two completions instead of one.
class HeightenedNegatives {
  const HeightenedNegatives();

  /// The bearer is louder to every sensor (the ecosystem hears its
  /// own tissue).
  bool get louderToEverySensor => true;

  /// Room attention rises twice as fast.
  double get attentionRateMultiplier => 2.0;

  /// The sigil takes two completions instead of one.
  int get sigilCompletionsRequired => 2;
}

/// How much more hostile the environment gets while a stolen graft
/// is live in a band (UNRULED proposed effect, §3.6.1).
class StealHostility {
  const StealHostility({
    required this.band,
    this.extraHunterSpawnsPerCycle = 1,
    this.hazardPointsBonus = 10,
  });

  /// The band name (`beginner`, `intermediate`, `veteran`).
  final String band;

  /// Extra hunter spawns per hidden-timer cycle in the thief's band.
  final int extraHunterSpawnsPerCycle;

  /// Hazard-rate bonus points in the thief's band.
  final int hazardPointsBonus;

  @override
  bool operator ==(Object other) =>
      other is StealHostility &&
      other.band == band &&
      other.extraHunterSpawnsPerCycle == extraHunterSpawnsPerCycle &&
      other.hazardPointsBonus == hazardPointsBonus;

  @override
  int get hashCode =>
      Object.hash(band, extraHunterSpawnsPerCycle, hazardPointsBonus);

  @override
  String toString() =>
      'StealHostility($band: +$extraHunterSpawnsPerCycle hunters/cycle, '
      '+$hazardPointsBonus hazard points)';
}

/// A graft found in the world, grown in a room like a remedy.
class FoundGraft {
  const FoundGraft({
    required this.graft,
    required this.position,
    required this.foundBy,
    this.giftedTo,
  });

  /// The graft found.
  final Graft graft;

  /// The room it grows in.
  final Vec3 position;

  /// The player who found it.
  final String foundBy;

  /// The player it was led-to as a gift, or null when not gifted.
  final String? giftedTo;

  @override
  bool operator ==(Object other) =>
      other is FoundGraft &&
      other.graft == graft &&
      other.position == position &&
      other.foundBy == foundBy &&
      other.giftedTo == giftedTo;

  @override
  int get hashCode => Object.hash(graft, position, foundBy, giftedTo);

  @override
  String toString() => 'FoundGraft(${graft.name} at $position by $foundBy)';
}

/// The trophy a player takes out of the game (§3.6.2): a kept graft
/// with a VISIBLE AURA, the first trophy a player can take out and
/// WEAR (cross-game, in the Plaza). On exit the charge COOLS DOWN.
/// The Plaza-side wearing and the OmniMind store perks are not this
/// engine's business.
class Trophy {
  const Trophy({
    required this.graftId,
    required this.take,
    required this.aura,
    required this.chargeCooled,
  });

  /// The graft kept.
  final String graftId;

  /// How it was taken.
  final GraftTake take;

  /// The visible aura's description.
  final String aura;

  /// True once the charge has cooled down on exit. A charged graft
  /// cools on exit; a clean graft never had a charge.
  final bool chargeCooled;

  @override
  bool operator ==(Object other) =>
      other is Trophy &&
      other.graftId == graftId &&
      other.take == take &&
      other.aura == aura &&
      other.chargeCooled == chargeCooled;

  @override
  int get hashCode => Object.hash(graftId, take, aura, chargeCooled);

  @override
  String toString() => 'Trophy($graftId, $take, "$aura")';
}

/// One of the secret ability's slight enhancements (UNRULED
/// first-pass tuning, §3.6.3): the secret ability is one of three,
/// rolled per round.
enum SecretEnhancement {
  /// Trap sensor tells read one room further away.
  trapSensorFarther,

  /// Locked doors show their band without scanning.
  lockedDoorsShowBand,

  /// Chalk marks last one extra match.
  chalkMarksLastLonger,
}

/// The secret ability (§3.6.3): randomly generated into a random boss
/// room, randomly per round. It CAN be kept permanently and is not
/// game-breaking — slight enhancements only. It is never announced —
/// it is a rumour.
class SecretAbility {
  const SecretAbility({
    required this.enhancement,
    required this.bossRoom,
  });

  /// Which slight enhancement this round's secret ability is.
  final SecretEnhancement enhancement;

  /// The boss room it was generated into.
  final Vec3 bossRoom;

  @override
  bool operator ==(Object other) =>
      other is SecretAbility &&
      other.enhancement == enhancement &&
      other.bossRoom == bossRoom;

  @override
  int get hashCode => Object.hash(enhancement, bossRoom);

  @override
  String toString() => 'SecretAbility($enhancement in $bossRoom)';
}

/// The result of resolving a boss kill against a stolen graft
/// (§3.6.1).
class BossKillOutcome {
  const BossKillOutcome({
    required this.frenzyEnded,
    this.graftBecame,
    required this.event,
  });

  /// True when the kill ended a frenzy (others killed the boss).
  final bool frenzyEnded;

  /// What the stolen graft became: [StolenGraftState.inert] when
  /// others killed the boss, [StolenGraftState.charged] when the
  /// thief killed their own boss; null when no stolen graft was
  /// involved.
  final StolenGraftState? graftBecame;

  /// The XP event emitted for the kill.
  final XpEvent event;
}

/// The graft engine: the steal/kill economy, sigils, the charged-aura
/// trophy, and the secret ability (spec §3.6).
///
/// Built from a [Maze] (for the secret ability's boss room and sigil
/// detection) and, optionally, the match's [RoomEngine] for XP event
/// timestamps. It never touches the maze itself.
///
/// The session wires this engine to the [CreatureEngine]: when a
/// graft is stolen it calls `creatures.noteGraftTheft()` and
/// `creatures.frenzyBoss(bossCreatureId, thiefId)`; when a thief
/// escapes it calls `creatures.noteEscapeWithGraft(bossCreatureId)`;
/// when a player takes a graft it calls
/// `creatures.noteGraftCarrier(playerId, smell)` with the smell from
/// [smellFor]. The engines stay independent — the session does the
/// wiring.
///
/// Ruled:
/// - One graft per match, found in the world to unlock. A second
///   found graft cannot be taken, but can be led-to as a gift.
/// - Fades on leaving; the sigil stays.
/// - Sigil detection ~4 rooms (BFS through doors); boss-room
///   abilities are invisible to sigils.
/// - All grafts equal in strength; level is take-difficulty.
/// - Graft smell by family (RULED, Kiro Dec 1): Sight draws the
///   Extra, Movement draws the Threshold, Resistance draws hunters
///   first within 3 rooms.
/// - Heightened negatives (RULED, Kiro Dec 1): louder to every
///   sensor, attention rises twice as fast, sigil takes two
///   completions.
/// - Levels by band (RULED, Kiro Dec 1): beginner 3, intermediate 2,
///   veteran 1.
/// - Escaping with a stolen graft is worth MORE than the clean kill
///   take (ruled — XP weight, §3.7).
///
/// First-pass tuning (UNRULED — the spec's proposed values, flagged):
/// - Steal hostility: +1 hunter spawn per hidden-timer cycle in the
///   thief's band, +10 hazard points in that band.
/// - Theft alerts ALL bosses: lurking begins at 60% instead of 80%
///   (modelled on the creature engine; see [theftAlerted]).
/// - The three secret-ability enhancements, rolled per round.
class GraftEngine {
  /// Build the engine for [maze]: roll the secret ability (one of
  /// three enhancements, into a random boss room).
  ///
  /// [rooms] is the match's room engine, used only for XP event
  /// timestamps; omit it and events stamp [Duration.zero].
  /// [random] is a test seam only.
  GraftEngine({required this.maze, this.rooms, Random? random})
    : _random = random ?? Random() {
    if (maze.bossRooms.isNotEmpty) {
      _secretAbility = SecretAbility(
        enhancement: SecretEnhancement.values[_random.nextInt(
          SecretEnhancement.values.length,
        )],
        bossRoom: maze
            .bossRooms[_random.nextInt(maze.bossRooms.length)]
            .position,
      );
    }
  }

  /// The maze this engine runs.
  final Maze maze;

  /// The match's room engine, or null when no clock was passed.
  final RoomEngine? rooms;

  final Random _random;
  SecretAbility? _secretAbility;

  final Map<String, CarriedGraft> _carried = {};
  final Map<String, List<Sigil>> _sigils = {};
  final List<FoundGraft> _found = [];
  final List<XpEvent> _xpEvents = [];
  final Map<String, StealHostility> _hostility = {};
  final Map<String, String> _stolenFromBoss = {};
  bool _theftAlerted = false;
  bool _bossTargetsEveryone = false;

  /// The secret ability for this round: one of three slight
  /// enhancements, in a random boss room. Null when the maze has no
  /// boss rooms. Never announced — it is a rumour.
  SecretAbility? get secretAbility => _secretAbility;

  /// Every XP event recorded so far, in the order they happened.
  /// Graft-side events only; the creature engine emits the
  /// creature-side ones.
  List<XpEvent> get xpEvents => List.unmodifiable(_xpEvents);

  /// True once any graft has been stolen in this match.
  bool get theftAlerted => _theftAlerted;

  /// True while a boss targets EVERYBODY after a thief escaped with
  /// a stolen graft.
  bool get bossTargetsEveryone => _bossTargetsEveryone;

  /// The hostility the steal economy adds per band while a stolen
  /// graft is live there (UNRULED proposed effect).
  Map<String, StealHostility> get hostilityByBand =>
      Map.unmodifiable(_hostility);

  /// Grafts found in the world so far.
  List<FoundGraft> get foundGrafts => List.unmodifiable(_found);

  /// The graft [playerId] carries, or null.
  CarriedGraft? carriedGraft(String playerId) => _carried[playerId];

  /// The sigils [playerId] has earned (permanent marks).
  List<Sigil> sigilsFor(String playerId) =>
      List.unmodifiable(_sigils[playerId] ?? const []);

  /// The smell a graft of [family] carries, for the creature engine
  /// (RULED, Kiro Dec 1): Sight draws the Extra, Movement draws the
  /// Threshold, Resistance draws hunters first within 3 rooms.
  static GraftSmell smellFor(GraftFamily family) {
    switch (family) {
      case GraftFamily.sight:
        return const GraftSmell(attractedKind: CreatureKind.extra);
      case GraftFamily.movement:
        return const GraftSmell(attractedKind: CreatureKind.threshold);
      case GraftFamily.resistance:
        return const GraftSmell(drawsHunters: true);
    }
  }

  /// Record a graft found in the world, grown in the room at
  /// [position] (like a remedy). Returns the found record.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  FoundGraft findGraft(
    String playerId,
    Graft graft,
    Vec3 position,
  ) {
    if (maze.roomAt(position) == null) {
      throw ArgumentError.value(
        position,
        'position',
        'no room at this position',
      );
    }
    final found = FoundGraft(
      graft: graft,
      position: position,
      foundBy: playerId,
    );
    _found.add(found);
    return found;
  }

  /// Take a found graft. One graft per match: returns null when the
  /// player already carries one, or when the graft was not found
  /// (or was already taken). A second found graft cannot be taken —
  /// but see [giftGraft].
  ///
  /// [take] is [GraftTake.cleanKill] for a boss killed for its graft
  /// (listed abilities, less XP) or [GraftTake.stolen] for a graft
  /// stolen while the boss lives (heightened + negatives, more XP,
  /// the boss hunts the thief). For a steal, pass [bossCreatureId]
  /// and [bossShell] (the boss's room shell, for the hostility band);
  /// the session then wires the creature engine
  /// (`noteGraftTheft`, `frenzyBoss`).
  CarriedGraft? takeGraft(
    String playerId,
    String graftId, {
    required GraftTake take,
    String? bossCreatureId,
    int? bossShell,
  }) {
    if (_carried.containsKey(playerId)) return null;
    final index = _found.indexWhere((f) => f.graft.id == graftId);
    if (index < 0) return null;
    final found = _found.removeAt(index);
    final carried = CarriedGraft(
      graft: found.graft,
      take: take,
      stolenState: take == GraftTake.stolen
          ? StolenGraftState.live
          : null,
    );
    _carried[playerId] = carried;
    final now = rooms?.elapsed ?? Duration.zero;
    if (take == GraftTake.stolen) {
      _theftAlerted = true;
      if (bossCreatureId != null) {
        _stolenFromBoss[playerId] = bossCreatureId;
      }
      if (bossShell != null) {
        final band = BossBand.bandForShell(bossShell).name;
        _hostility[band] = StealHostility(band: band);
      }
      _xpEvents.add(
        XpEvent(
          kind: XpEventKind.graftStolen,
          playerId: playerId,
          at: now,
          detail: graftId,
        ),
      );
    } else {
      _xpEvents.add(
        XpEvent(
          kind: XpEventKind.graftTakenClean,
          playerId: playerId,
          at: now,
          detail: graftId,
        ),
      );
    }
    return carried;
  }

  /// Lead a second found graft to another player as a gift. The
  /// finder cannot take it themselves (one graft per match), but they
  /// can lead another player to it; the recipient then takes it with
  /// [takeGraft]. Returns the updated found record, or null when the
  /// graft was not found or was already taken.
  FoundGraft? giftGraft(
    String fromPlayerId,
    String toPlayerId,
    String graftId,
  ) {
    final index = _found.indexWhere((f) => f.graft.id == graftId);
    if (index < 0) return null;
    final found = _found[index];
    final gifted = FoundGraft(
      graft: found.graft,
      position: found.position,
      foundBy: found.foundBy,
      giftedTo: toPlayerId,
    );
    _found[index] = gifted;
    return gifted;
  }

  /// Complete one challenge step toward the carried graft's sigil.
  /// Returns the earned [Sigil] when the completions reach the
  /// required count (one normally, two for a heightened graft), or
  /// null when more completions are needed. Returns null when the
  /// player carries no graft.
  Sigil? completeChallenge(String playerId) {
    final carried = _carried[playerId];
    if (carried == null) return null;
    carried.completions++;
    if (!carried.sigilEarned) return null;
    final sigil = Sigil(
      graftId: carried.graft.id,
      earnedAt: DateTime.now(),
    );
    _sigils.putIfAbsent(playerId, () => []).add(sigil);
    return sigil;
  }

  /// Resolve a boss kill against a stolen graft (§3.6.1). The
  /// session calls this when a boss dies; the creature engine's
  /// [CreatureEngine.recordKill] handles the creature and its own XP
  /// event.
  ///
  /// - The thief killed their own boss: the stolen graft becomes
  ///   CHARGED — 2x — and the charge also hits all enemy NPCs.
  /// - Others killed the boss: the frenzy ends, the stolen graft goes
  ///   INERT (heightened effects and negatives both switch off).
  /// - No stolen graft from this boss: nothing changes here.
  ///
  /// [bossShell] is the killed boss's room shell; the steal hostility
  /// for that band ends with the boss. Omit it and hostility is left
  /// untouched.
  BossKillOutcome resolveBossKill({
    required String bossCreatureId,
    required String killerId,
    int? bossShell,
  }) {
    String? thiefId;
    for (final entry in _stolenFromBoss.entries) {
      if (entry.value == bossCreatureId) thiefId = entry.key;
    }
    final now = rooms?.elapsed ?? Duration.zero;
    if (thiefId == null) {
      return BossKillOutcome(
        frenzyEnded: false,
        graftBecame: null,
        event: XpEvent(
          kind: XpEventKind.bossKilled,
          playerId: killerId,
          at: now,
          detail: bossCreatureId,
        ),
      );
    }
    final carried = _carried[thiefId];
    if (killerId == thiefId) {
      // Thief kills own boss: CHARGED 2x.
      if (carried != null) {
        carried.stolenState = StolenGraftState.charged;
        carried.charged = true;
      }
      if (bossShell != null) {
        _hostility.remove(BossBand.bandForShell(bossShell).name);
      }
      return BossKillOutcome(
        frenzyEnded: true,
        graftBecame: StolenGraftState.charged,
        event: XpEvent(
          kind: XpEventKind.bossKilled,
          playerId: killerId,
          at: now,
          detail: '$bossCreatureId charged:${carried?.graft.id}',
        ),
      );
    }
    // Others killed the boss: frenzy ends, graft goes INERT.
    if (carried != null) {
      carried.stolenState = StolenGraftState.inert;
      carried.charged = false;
    }
    _stolenFromBoss.remove(thiefId);
    if (bossShell != null) {
      _hostility.remove(BossBand.bandForShell(bossShell).name);
    }
    return BossKillOutcome(
      frenzyEnded: true,
      graftBecame: StolenGraftState.inert,
      event: XpEvent(
        kind: XpEventKind.bossKilled,
        playerId: killerId,
        at: now,
        detail: '$bossCreatureId inert:${carried?.graft.id}',
      ),
    );
  }

  /// Escape with a stolen graft (§3.6.1): effects permanent for the
  /// rest of the match; the boss targets EVERYBODY, spamming minions
  /// until all players are dead or escaped. Escaping with a stolen
  /// graft is worth MORE than the clean kill take (ruled — XP
  /// weight). The session also calls
  /// `creatures.noteEscapeWithGraft(bossCreatureId)`.
  ///
  /// Returns the [XpEventKind.escapedWithGraft] event, or null when
  /// the player holds no live stolen graft.
  XpEvent? escapeWithGraft(String playerId) {
    final carried = _carried[playerId];
    if (carried == null ||
        carried.take != GraftTake.stolen ||
        carried.stolenState != StolenGraftState.live) {
      return null;
    }
    carried.stolenState = StolenGraftState.escapedWith;
    _bossTargetsEveryone = true;
    final event = XpEvent(
      kind: XpEventKind.escapedWithGraft,
      playerId: playerId,
      at: rooms?.elapsed ?? Duration.zero,
      detail: carried.graft.id,
    );
    _xpEvents.add(event);
    return event;
  }

  /// The player leaves the labyrinth: the graft FADES. The sigil
  /// stays. A charged graft cools down on exit and becomes a [Trophy]
  /// — a kept graft with a VISIBLE AURA, the first trophy a player
  /// can take out of the game and WEAR. Returns the trophy when the
  /// player leaves with a charged graft, or null otherwise (a clean
  /// or inert graft leaves nothing behind).
  Trophy? fadeOnExit(String playerId) {
    final carried = _carried.remove(playerId);
    if (carried == null) return null;
    _stolenFromBoss.remove(playerId);
    if (!carried.charged) return null;
    carried.charged = false;
    return Trophy(
      graftId: carried.graft.id,
      take: carried.take,
      aura:
          'A visible ${carried.graft.name} aura — ${carried.graft.family.name} '
          'light, worn in the Plaza.',
      chargeCooled: true,
    );
  }

  /// True when [playerId]'s sigils detect a graft at [graftPosition]
  /// from [from]: within ~4 rooms (BFS steps through doors). A
  /// player with no sigils detects nothing; boss-room abilities are
  /// invisible to sigils (ruled).
  ///
  /// [inBossRoom] is true when the graft grows in a boss room.
  bool sigilDetects({
    required String playerId,
    required Vec3 from,
    required Vec3 graftPosition,
    required bool inBossRoom,
  }) {
    if (inBossRoom) return false;
    if ((_sigils[playerId] ?? const []).isEmpty) return false;
    final distance = _bfsDistance(from, graftPosition);
    return distance != null && distance <= 4;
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
}
