import 'dart:math';

import 'difficulty.dart';
import 'hazard.dart';
import 'maze.dart';
import 'room_engine.dart';
import 'vec3.dart';

/// The creature roster. Every creature is one of these kinds; behaviour
/// is driven by the kind plus the herder/hunter split (§3.2).
///
/// Source: `creatures-spec.md` §3.1. The mimic family (§3.1.1) is seven
/// separate enum values, not one `mimic` entry — the separate `mimic`
/// entry was removed by correction (Kiro, Nov 30 ~22:48).
enum CreatureKind {
  /// A doorway that is a creature. It looks like a door, opens like a
  /// door, and eats what walks through it.
  threshold,

  /// Grabs a player and deposits them deeper instead of killing.
  usher,

  /// The second Usher variant: delivers its player near the
  /// Undertaker instead of merely deeper.
  pallbearer,

  /// Portals the player into a room full of Nightmares.
  undertaker,

  /// Per-player adaptive entities (see §3.4). One kind, many faces.
  nightmare,

  /// Frozen except during room shifts, when it moves.
  passenger,

  /// Mimics a player's figure — and their behaviour. Companions sense
  /// the wrongness as a stat check on the companion's senses (RULED,
  /// Kiro Nov 30 ~22:56), not automatically.
  extra,

  /// The more deadly version of the Extra. Disguise is perfect, moves
  /// are perfect; the ONLY tell is how close it gets to you, in a
  /// creepy uncanny way. Takes a team of 2-3 to kill; always deep.
  fetch,

  /// Changes form frequently — companion, player, creature. Always
  /// stays a safe distance away: it lures, never closes. Does NOT
  /// attack. Killing it drops valuable loot.
  changeling,

  /// Mimics a TEAM if one is formed; if not, takes on the form of a
  /// player. Always travels in packs of 4. Very weak, low health —
  /// but fast, cunning, elusive. Tell: uses items, but wrongly used.
  doppelganger,

  /// Always takes on the form of a boss. Not as strong as a real boss
  /// — a decoy for the real boss. True form is only ever seen in
  /// death. Full stage sequence, see [DoubleState].
  theDouble,

  /// Moves only when unobserved, freezes when looked at. Looks like
  /// you — only a mannequin version. Many of them. Seeing one
  /// triggers horde mode.
  mannequin,

  /// Does the player's last game actions. Perfectly mimicking the
  /// player — it replays what that player did in their last game.
  samesies,

  /// Fused dead holdouts haunting the heart rooms, growing stronger
  /// the longer a hold lasts.
  congregation,

  /// A cold light that drifts through the outer shells, drawing
  /// players after it — toward hazard rooms, toward the deep.
  /// UNRULED proposal (Kiro, Nov 30: more variations).
  lantern,

  /// A fused mass of voices that hums the room's hidden timer aloud.
  /// Hearing it tells you the timer — and calls hunters. UNRULED
  /// proposal.
  choir,

  /// Drinks light: a room with a Siphon burns a glow-moss jar twice
  /// as fast. It does not attack; it makes the dark heavier. UNRULED
  /// proposal.
  siphon,

  /// A boss (see §3.5). One per band; the kind names the boss's
  /// roster slot, not a shared behaviour.
  boss,
}

/// Which side of the ecology a creature sits on (spec §3.2).
enum CreatureRole {
  /// Outer shells (S1-S4). Moves, pressures, processes players.
  herder,

  /// Deep (S5-S6, heart). Hunts and kills.
  hunter,

  /// Transports or feeds, does not fight: Usher, Pallbearer,
  /// Undertaker, Changeling (does not attack), Siphon (feeds on
  /// light, not on players).
  neither,

  /// Bosses are their own class (§3.5).
  boss,
}

/// Runtime state of a creature in the match.
enum CreatureState {
  /// Doing nothing in particular.
  idle,

  /// Moving toward a player, not yet attacking.
  stalking,

  /// Actively hunting a player.
  hunting,

  /// A boss that has left its room and is moving toward players.
  lurking,

  /// A boss hunting a graft thief (or everybody, after an escape
  /// with a stolen graft).
  frenzied,

  /// An Usher that has deposited a player, waiting for its room's
  /// hidden timer to expire before it can grab again; a Congregation
  /// waiting for a heart hold to begin.
  dormant,

  /// An Usher that had its grab broken by a standing-still player:
  /// stunned for one hidden-timer cycle of its room (RULED, Kiro
  /// Dec 1).
  stunned,
}

/// The herder/hunter role of a kind (spec §3.2).
///
/// The role assignment is UNRULED first-pass tuning (proposed):
/// Threshold, Passenger, Extra, Lantern, and Choir are herders;
/// Usher, Pallbearer, and Siphon are neither; Nightmare and
/// Congregation are hunters; bosses are their own class. The mimic
/// family is not assigned in the spec, so this engine assigns it:
/// Fetch, Doppelganger, Mannequin, Samesies, and the Double are
/// hunters (they close and strike); Changeling is neither (it does
/// not attack).
/// Kiro can re-assign any of these.
CreatureRole roleOf(CreatureKind kind) {
  switch (kind) {
    case CreatureKind.threshold:
    case CreatureKind.passenger:
    case CreatureKind.extra:
    case CreatureKind.lantern:
    case CreatureKind.choir:
      return CreatureRole.herder;
    case CreatureKind.nightmare:
    case CreatureKind.congregation:
    case CreatureKind.fetch:
    case CreatureKind.doppelganger:
    case CreatureKind.mannequin:
    case CreatureKind.samesies:
    case CreatureKind.theDouble:
      return CreatureRole.hunter;
    case CreatureKind.usher:
    case CreatureKind.pallbearer:
    case CreatureKind.undertaker:
    case CreatureKind.changeling:
    case CreatureKind.siphon:
      return CreatureRole.neither;
    case CreatureKind.boss:
      return CreatureRole.boss;
  }
}

/// One creature in the match.
class Creature {
  Creature({
    required this.id,
    required this.kind,
    required this.position,
    required this.hp,
    required this.maxHp,
    this.state = CreatureState.idle,
  });

  /// Stable within the match; `kind-index`.
  final String id;
  final CreatureKind kind;

  /// Grid position of the room the creature is in.
  Vec3 position;

  /// Current health, out of [maxHp]. The engine never owns player
  /// health — creature health it does own, but damage to creatures
  /// is still reported through [CreatureEngine.damageCreature] so
  /// the session sees every transition.
  int hp;

  /// Health at full. Stage bars for the Double are tracked in
  /// [DoubleState], not here.
  final int maxHp;

  CreatureState state;

  /// The creature's ecological role (§3.2).
  CreatureRole get role => roleOf(kind);

  @override
  bool operator ==(Object other) => other is Creature && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Creature($id $kind at $position, $hp/$maxHp $state)';
}

/// One trait from the shared nightmare trait pool (spec §3.4).
///
/// The pool holds 8 traits — RULED (Kiro, Dec 1). A nightmare draws
/// 2-3. Traits are learned only by surviving.
enum NightmareTrait {
  /// It wears a face the player knows.
  familiarFace,

  /// It only moves when unobserved.
  stillness,

  /// It counts the player's steps aloud, and gets faster.
  counting,

  /// It repeats the player's last action a beat later.
  echo,

  /// It is quiet in exactly the way a held breath is quiet.
  heldBreath,

  /// It knows the player's habits: it waits where the player
  /// usually goes, not where they are.
  habit,

  /// It gets stronger the longer the player looks at it.
  gaze,

  /// It hums the room's hidden timer.
  humming,
}

/// Which way a player usually turns. One of the three tracked habits
/// (spec §3.4): turn bias, pace, testing vs barging.
enum TurnDirection {
  left,
  right,
  straight,
}

/// Whether a player runs or walks. One of the three tracked habits.
enum MovePace {
  run,
  walk,
}

/// A snapshot of one player's tracked habits (spec §3.4).
///
/// The match tracks exactly three habits (UNRULED first-pass tuning):
/// turn bias, pace, and testing vs barging. The `habit` nightmare
/// trait is drawn only when the match has recorded at least 10 moves.
class PlayerHabits {
  const PlayerHabits({
    required this.playerId,
    required this.moves,
    required this.leftTurns,
    required this.rightTurns,
    required this.runs,
    required this.walks,
    required this.tests,
    required this.barges,
  });

  final String playerId;

  /// Moves recorded for this player. The `habit` trait is drawn only
  /// once this reaches 10.
  final int moves;
  final int leftTurns;
  final int rightTurns;
  final int runs;
  final int walks;

  /// Rooms entered after probing first.
  final int tests;

  /// Rooms entered without probing.
  final int barges;

  /// The player's turn bias: left, right, or balanced.
  String get turnBias {
    if (leftTurns > rightTurns) return 'left';
    if (rightTurns > leftTurns) return 'right';
    return 'balanced';
  }

  /// The player's pace bias: runner, walker, or mixed.
  String get paceBias {
    if (runs > walks) return 'runner';
    if (walks > runs) return 'walker';
    return 'mixed';
  }

  /// The player's approach bias: tester, barger, or mixed.
  String get approachBias {
    if (tests > barges) return 'tester';
    if (barges > tests) return 'barger';
    return 'mixed';
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerHabits &&
      other.playerId == playerId &&
      other.moves == moves &&
      other.leftTurns == leftTurns &&
      other.rightTurns == rightTurns &&
      other.runs == runs &&
      other.walks == walks &&
      other.tests == tests &&
      other.barges == barges;

  @override
  int get hashCode => Object.hash(
    playerId,
    moves,
    leftTurns,
    rightTurns,
    runs,
    walks,
    tests,
    barges,
  );

  @override
  String toString() =>
      'PlayerHabits($playerId: $moves moves, turn $turnBias, '
      'pace $paceBias, approach $approachBias)';
}

/// A nightmare assembled for one player: traits + the player's
/// identity seed + the habits the match has tracked (spec §3.4).
///
/// Seeded by the player's identity (ruled): the same player, in a
/// different run, meets a nightmare assembled from the same seed —
/// similar in kind, never the same first encounter twice. The seed is
/// the player's stable identity (their Halo / account id), never the
/// match seed (there is no match seed — every run is fresh random).
/// No item or ability counters a nightmare directly; the only counter
/// is to break the habit it is tuned to.
class Nightmare {
  const Nightmare({
    required this.playerId,
    required this.traits,
    required this.seed,
    required this.habits,
  });

  final String playerId;

  /// 2-3 traits, drawn from the shared pool.
  final List<NightmareTrait> traits;

  /// From the player's identity, not the match.
  final int seed;

  /// The habits the match had tracked when this nightmare was
  /// assembled; the `habit` trait, when drawn, uses them.
  final PlayerHabits habits;

  @override
  bool operator ==(Object other) =>
      other is Nightmare &&
      other.playerId == playerId &&
      other.seed == seed &&
      _listEquals(other.traits, traits);

  @override
  int get hashCode => Object.hash(playerId, seed, Object.hashAll(traits));

  @override
  String toString() => 'Nightmare($playerId: $traits)';

  static bool _listEquals(List<NightmareTrait> a, List<NightmareTrait> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A mark left on a player by a herder that took or led them away
/// (RULED, Kiro Dec 1, spec §3.2).
///
/// A mark can inflict sanity loss — and decreased sanity lets a
/// player see things like portals. Sanity itself is a later system:
/// its scale, what a mark costs, the threshold at which portals
/// become visible, recovery, and what else sanity affects are all
/// open. This engine exposes the mark and leaves the sanity side
/// open, flagged.
class PlayerMark {
  const PlayerMark({
    required this.playerId,
    required this.sourceCreatureId,
    required this.markedAt,
  });

  /// The marked player.
  final String playerId;

  /// The creature that marked them.
  final String sourceCreatureId;

  /// Match time at which the mark was laid.
  final Duration markedAt;

  @override
  bool operator ==(Object other) =>
      other is PlayerMark &&
      other.playerId == playerId &&
      other.sourceCreatureId == sourceCreatureId &&
      other.markedAt == markedAt;

  @override
  int get hashCode => Object.hash(playerId, sourceCreatureId, markedAt);

  @override
  String toString() =>
      'PlayerMark($playerId by $sourceCreatureId at $markedAt)';
}

/// Which boss this is. The three ruled picks plus the UNRULED
/// proposals (§3.5) and the rare tier (§3.5.1).
enum BossIdentity {
  /// Beginner (S2), RULED. Unique ability: Prune.
  gardener,

  /// Intermediate (S4), RULED. Unique ability: Unmap.
  cartographer,

  /// Veteran (S6), RULED. Unique ability: Wake.
  undertakersTwin,

  /// Beginner (S2), UNRULED proposal. Unique ability: Birth.
  midwife,

  /// Intermediate (S4), UNRULED proposal. Unique ability: Catalogue.
  taxonomist,

  /// Veteran (S6), UNRULED proposal. Unique ability: Seal.
  anchorite,

  /// A boss, band UNRULED (RULED, Kiro Dec 1). Re-arms hazards,
  /// places new traps, learns ALL player behaviours, guards the
  /// portal gem.
  trapMaster,

  /// Rare boss, UNRULED proposal (§3.5.1). Unique ability: Bloom.
  rootmother,

  /// Rare boss, UNRULED proposal (§3.5.1). Unique ability: Survey.
  paleSurveyor,
}

/// The band a boss belongs to. A boss's graft level is set by its
/// band — beginner 3, intermediate 2, veteran 1 (RULED, Kiro Dec 1).
enum BossBand {
  beginner,
  intermediate,
  veteran;

  /// The band of a room in [shell]: S1-S2 beginner, S3-S4
  /// intermediate, S5-S6 veteran.
  static BossBand bandForShell(int shell) {
    if (shell <= 2) return BossBand.beginner;
    if (shell <= 4) return BossBand.intermediate;
    return BossBand.veteran;
  }
}

/// A boss's unique ability: one no other monster has (§3.5).
enum BossAbility {
  /// Gardener: severs one of the player's carried items (not
  /// keycards) and plants it in the room as bait.
  prune,

  /// Cartographer: for one hidden-timer cycle, the player's learned
  /// marks go dark (chalk marks unreadable).
  unmap,

  /// Undertaker's Twin: wakes every Passenger in the maze at once.
  wake,

  /// Midwife: spawns 2 minions at once, faster than the normal
  /// minion rule.
  birth,

  /// Taxonomist: steals one of the player's learned specimen
  /// counters for the match; the player must re-study to get it back.
  catalogue,

  /// Anchorite: locks every door of its room for one hidden-timer
  /// cycle — the room becomes a cell.
  seal,

  /// Rootmother: the room itself grows — every door in the room
  /// becomes a Threshold for one hidden-timer cycle.
  bloom,

  /// Pale Surveyor: reveals the player's position to every hunter
  /// in the maze for one hidden-timer cycle.
  survey,

  /// Trap Master: re-arms hazards, places new traps where players
  /// frequent, learns all player behaviours, guards the portal gem.
  trapMastery,
}

/// The unique ability of a boss identity.
BossAbility abilityFor(BossIdentity identity) {
  switch (identity) {
    case BossIdentity.gardener:
      return BossAbility.prune;
    case BossIdentity.cartographer:
      return BossAbility.unmap;
    case BossIdentity.undertakersTwin:
      return BossAbility.wake;
    case BossIdentity.midwife:
      return BossAbility.birth;
    case BossIdentity.taxonomist:
      return BossAbility.catalogue;
    case BossIdentity.anchorite:
      return BossAbility.seal;
    case BossIdentity.trapMaster:
      return BossAbility.trapMastery;
    case BossIdentity.rootmother:
      return BossAbility.bloom;
    case BossIdentity.paleSurveyor:
      return BossAbility.survey;
  }
}

/// A boss's runtime state.
enum BossState {
  /// Waiting inside its (secret) room; cannot be reached before the
  /// match midpoint.
  waiting,

  /// Has left its room and is moving one room per tick toward the
  /// nearest player.
  lurking,

  /// Hunting a graft thief (or everybody, after an escape with a
  /// stolen graft).
  frenzied,

  /// Dead.
  dead,
}

/// One boss in the match: its identity, its room, its state.
class Boss {
  Boss({
    required this.identity,
    required this.band,
    required this.roomPosition,
    required this.creatureId,
    this.relicDrop,
  }) : ability = abilityFor(identity),
       state = BossState.waiting,
       minionIds = [];

  /// Which boss this is.
  final BossIdentity identity;

  /// Null for the Trap Master (band UNRULED) and for rare bosses,
  /// which sit in a secret room of any band.
  final BossBand? band;

  /// The room the boss waits in.
  final Vec3 roomPosition;

  /// The [Creature] id of the boss itself.
  final String creatureId;

  /// The boss's unique ability.
  final BossAbility ability;

  /// The relic this boss drops on defeat. Set only for rare bosses
  /// (§3.5.1); band bosses and the Trap Master drop grafts, not
  /// relics.
  final Relic? relicDrop;

  /// Runtime state.
  BossState state;

  /// Creature ids of this boss's live minions.
  final List<String> minionIds;

  @override
  String toString() =>
      'Boss($identity, ${band ?? 'no band'}, $roomPosition, $state)';
}

/// A relic: gear that persists across matches and carries a perk,
/// won only by defeating a rare boss (§3.5.1, UNRULED proposals).
enum Relic {
  /// Opens one locked door per match without a card.
  rootKey,

  /// A lantern that never goes dark (light without sap).
  undyingLantern,

  /// Carry a graft's challenge without the graft — the sigil earns
  /// without the smell.
  graftCharm,
}

/// The kind of XP event the creature engine emits (spec §3.7).
///
/// Creature kills pay +2 x base rate; companion kills cost -2 x base
/// rate (working sign table). Escaping with a stolen graft pays more
/// than the clean kill take (ruled). The XP engine itself is a later
/// slice — this spec only names the events. The graft-side events
/// (`graftStolen`, `graftTakenClean`, `escapedWithGraft`) are emitted
/// by the graft engine ([GraftEngine.xpEvents]); this engine emits
/// the creature-side ones. The session reads both lists.
enum XpEventKind {
  creatureKilled,
  companionKilled,
  graftStolen,
  graftTakenClean,
  bossKilled,
  escapedWithGraft,
}

/// One named XP event, following the hazard engine's `hits` list
/// pattern: the session reads [CreatureEngine.xpEvents].
class XpEvent {
  const XpEvent({
    required this.kind,
    required this.playerId,
    required this.at,
    this.detail,
  });

  final XpEventKind kind;

  /// The player the event is credited to.
  final String playerId;

  /// Match time at which the event happened.
  final Duration at;

  /// Free-form detail: the creature id killed, the graft id taken,
  /// the relic dropped.
  final String? detail;

  @override
  bool operator ==(Object other) =>
      other is XpEvent &&
      other.kind == kind &&
      other.playerId == playerId &&
      other.at == at &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, playerId, at, detail);

  @override
  String toString() =>
      'XpEvent($kind, $playerId at $at${detail == null ? '' : ', $detail'})';
}

/// The result of [CreatureEngine.recordKill].
class KillResult {
  const KillResult({required this.event, this.relic});

  /// The XP event emitted for the kill.
  final XpEvent event;

  /// The relic dropped, set only when a rare boss was killed.
  final Relic? relic;
}

/// What happened when a player entered a room (spec §3.1 sketch).
///
/// Damage and displacement are reported here; the caller applies
/// them. This engine never owns player health.
enum EncounterKind {
  /// Nothing in the room reacted to the player.
  none,

  /// An Usher grabbed the player. [CreatureEncounter.destination]
  /// is the deposit room; [CreatureEncounter.canBreakFree] is true —
  /// standing still breaks the grab (RULED, Kiro Dec 1). Resolve with
  /// [CreatureEngine.resolveUsherGrab].
  usherGrab,

  /// A Pallbearer grabbed the player. No break-free: it is the
  /// rarer, crueller variant.
  pallbearerGrab,

  /// The Undertaker portalled the player into the nightmare room.
  /// [CreatureEncounter.destination] is the nightmare room.
  undertakerPortal,

  /// The player entered the nightmare room. [CreatureEncounter]
  /// carries the assembled [Nightmare].
  nightmareRoom,

  /// A boss attacked the player in its room.
  bossAttack,

  /// A hunter attacked the player.
  hunterAttack,

  /// A herder shoved the player: displacement + small damage.
  /// [CreatureEncounter.shoveDirection] is where the player is
  /// pushed; the caller moves them.
  herderShove,

  /// A Fetch struck: its perfect disguise held until it was close
  /// enough, and the closeness was the warning.
  fetchStrike,

  /// An Extra, still disguised, misdirected the player. See
  /// [CreatureEncounter.misdirection].
  extraMimic,

  /// A Changeling lured the player from a safe distance. It does
  /// NOT attack.
  changelingLure,

  /// A Doppelganger attacked. Tell: it used an item wrongly.
  doppelgangerAttack,

  /// An encounter with the Double, in its current stage and form.
  doubleEncounter,

  /// The player saw a Mannequin: horde mode triggers — the seer is
  /// targeted by ALL of them. See [CreatureEngine.hordeTargets].
  mannequinSeen,

  /// A Samesies replayed the player's last game actions. See
  /// [CreatureEncounter.replayedActions].
  samesiesReplay,

  /// A Lantern drew the player after it. [CreatureEncounter]
  /// carries the hazard room it lures toward.
  lanternLure,

  /// A Choir hummed the room's hidden timer aloud. The timer is
  /// revealed — and hunters are called to the room.
  choirHum,

  /// A Siphon drank the room's light. A glow-moss jar burns twice
  /// as fast here; the caller applies the drain.
  siphonDrain,

  /// A Congregation attacked during a heart hold.
  congregationAttack,
}

/// Which way an Extra misdirects a player (RULED, Kiro Nov 30): they
/// MISLEAD you — randomly either away from anything useful (wastes
/// your time) or toward enemies and traps.
enum Misdirection {
  /// Away from anything useful.
  awayFromUseful,

  /// Toward enemies and traps.
  towardDanger,
}

/// How a mimic-induced panic plays out. The panic signature is
/// player-dependent (RULED, Kiro Nov 30): the randomness depends on
/// the player the mimic wears.
enum PanicStyle {
  /// Randomly shooting at things.
  shootWildly,

  /// Running away.
  flee,

  /// Freezing in place.
  freeze,
}

/// One encounter outcome: what happened when a player entered a room.
class CreatureEncounter {
  const CreatureEncounter({
    required this.kind,
    this.creatureId,
    this.damage = 0,
    this.destination,
    this.canBreakFree = false,
    this.description = '',
    this.nightmare,
    this.misdirection,
    this.replayedActions,
    this.timerRevealed,
    this.doubleStage,
    this.shoveDirection,
    this.lureTarget,
    this.drainFactor,
  });

  /// What happened.
  final EncounterKind kind;

  /// The creature involved, or null when no creature was involved.
  final String? creatureId;

  /// Damage in HP, out of 100. Reported, not applied — the caller
  /// applies it to the player's HP.
  final int damage;

  /// Where the player is deposited (Usher / Pallbearer / Undertaker),
  /// or null when the encounter does not move the player.
  final Vec3? destination;

  /// True only for an Usher grab: standing still breaks it.
  final bool canBreakFree;

  /// Human-readable description of what happened.
  final String description;

  /// The nightmare assembled for the player. Set only for
  /// [EncounterKind.nightmareRoom].
  final Nightmare? nightmare;

  /// Which way an Extra misdirected the player. Set only for
  /// [EncounterKind.extraMimic].
  final Misdirection? misdirection;

  /// The actions a Samesies replayed. Set only for
  /// [EncounterKind.samesiesReplay].
  final List<String>? replayedActions;

  /// The hidden timer a Choir hummed aloud. Set only for
  /// [EncounterKind.choirHum].
  final Duration? timerRevealed;

  /// The Double's stage and form. Set only for
  /// [EncounterKind.doubleEncounter].
  final DoubleState? doubleStage;

  /// Where a herder shoved the player. Set only for
  /// [EncounterKind.herderShove].
  final Direction? shoveDirection;

  /// The room a Lantern lures the player toward. Set only for
  /// [EncounterKind.lanternLure].
  final Vec3? lureTarget;

  /// Light-drain multiplier. Set only for [EncounterKind.siphonDrain]
  /// (2.0: a glow-moss jar burns twice as fast).
  final double? drainFactor;

  @override
  String toString() =>
      'CreatureEncounter($kind${creatureId == null ? '' : ', $creatureId'}'
      '${damage == 0 ? '' : ', $damage HP'}'
      '${destination == null ? '' : ', -> $destination'})';
}

/// The Double's stage state (spec §3.1.1, FULL SEQUENCE, MAPPED Kiro
/// Nov 30 ~23:11-23:12).
///
/// One shared encounter bar, but FRESH per stage: each stage gets its
/// own new health bar, and each successive bar is smaller. Modelled
/// here as cumulative damage against the shared bar: stage 1 runs
/// 0-1/4 of the bar, stage 2 runs 1/4-1/2, stage 3 runs 1/2-3/4,
/// stage 4 runs 3/4 to the end, and each stage's bar is smaller than
/// the last (stage N max = base x (5-N)/4). The Double dies when
/// cumulative damage reaches the shared bar.
class DoubleState {
  const DoubleState({
    required this.stage,
    required this.stageHp,
    required this.stageMaxHp,
    required this.form,
    required this.topDamagePlayerId,
    required this.cumulativeDamage,
  });

  /// Current stage, 1-4.
  final int stage;

  /// Health left in the current stage's fresh bar.
  final int stageHp;

  /// The current stage bar's maximum (smaller each stage).
  final int stageMaxHp;

  /// What the Double currently looks like: `boss:<identity>` for
  /// stages 1-2, `player (Usher swap)` for stage 3, and
  /// `player:<playerId>` for stage 4 (the player who did the most
  /// damage — personal, knows their moves).
  final String form;

  /// The player who has dealt the most damage so far, or null when
  /// nobody has hit it yet.
  final String? topDamagePlayerId;

  /// Total damage dealt across the whole encounter, against the
  /// shared bar.
  final int cumulativeDamage;

  @override
  bool operator ==(Object other) =>
      other is DoubleState &&
      other.stage == stage &&
      other.stageHp == stageHp &&
      other.stageMaxHp == stageMaxHp &&
      other.form == form &&
      other.topDamagePlayerId == topDamagePlayerId &&
      other.cumulativeDamage == cumulativeDamage;

  @override
  int get hashCode => Object.hash(
    stage,
    stageHp,
    stageMaxHp,
    form,
    topDamagePlayerId,
    cumulativeDamage,
  );

  @override
  String toString() =>
      'DoubleState(stage $stage, $stageHp/$stageMaxHp, $form)';
}

/// The result of resolving an Usher grab.
class GrabResolution {
  const GrabResolution({
    required this.brokeFree,
    this.destination,
    required this.stunned,
  });

  /// True when the player stood still and broke the grab (RULED,
  /// Kiro Dec 1).
  final bool brokeFree;

  /// Where the player is deposited when the grab holds; null when
  /// the player broke free.
  final Vec3? destination;

  /// True when the Usher was stunned by the break-free: stunned for
  /// one hidden-timer cycle of its room.
  final bool stunned;
}

/// The result of a Double Usher-swap attempt (spec §3.1.1, form 3).
class DoubleSwapResult {
  const DoubleSwapResult({
    required this.swapped,
    this.destination,
    required this.damageTaken,
  });

  /// True when the swap succeeded: the Double is in the group and
  /// the player is gone deeper.
  final bool swapped;

  /// Where the swapped-out player is deposited (1-2 shells deeper);
  /// null when the swap failed.
  final Vec3? destination;

  /// Damage the Double took when the swap failed (players spotted
  /// it, it takes damage and runs). Zero on success.
  final int damageTaken;
}

/// The result of dealing damage to a creature.
class DamageResult {
  const DamageResult({
    required this.creatureId,
    required this.hpRemaining,
    required this.died,
    this.doubleStage,
    this.doubleStageChanged = false,
  });

  final String creatureId;

  /// Health left. For the Double this is the current stage bar's
  /// remainder.
  final int hpRemaining;

  /// True when the creature reached 0 HP. The creature stays in the
  /// engine at 0 HP until the session calls [CreatureEngine.recordKill]
  /// — damage never removes a creature on its own, so the kill and
  /// its XP event stay in one place.
  final bool died;

  /// The Double's stage after the damage, or null for other kinds.
  final DoubleState? doubleStage;

  /// True when the damage moved the Double to a new stage.
  final bool doubleStageChanged;
}

/// The result of a boss using its unique ability (§3.5).
class BossAbilityUse {
  const BossAbilityUse({
    required this.bossCreatureId,
    required this.ability,
    this.targetPlayerId,
    required this.description,
    this.expiresAt,
    this.minionsSpawned = const [],
    this.counterStolen,
  });

  /// The boss that used the ability.
  final String bossCreatureId;

  /// Which unique ability fired.
  final BossAbility ability;

  /// The player targeted, when the ability targets one.
  final String? targetPlayerId;

  /// Human-readable description of the effect.
  final String description;

  /// Match time at which a timed effect (Unmap, Seal, Bloom,
  /// Survey) expires; null for instant effects.
  final Duration? expiresAt;

  /// Minions spawned by Birth (2 at once, faster than the normal
  /// minion rule).
  final List<Creature> minionsSpawned;

  /// The learned counter Catalogue stole, when one was named.
  final String? counterStolen;
}

/// What a graft smells like to the ecosystem (spec §3.6.4).
///
/// Sight grafts draw the Extra; Movement grafts draw the Threshold;
/// Resistance grafts draw hunters first within 3 rooms (RULED, Kiro
/// Dec 1). The graft engine owns the family; this engine only needs
/// the attraction, so the session translates family to attraction
/// when it calls [CreatureEngine.noteGraftCarrier].
class GraftSmell {
  const GraftSmell({this.attractedKind, this.drawsHunters = false});

  /// The kind this graft draws (Extra for Sight, Threshold for
  /// Movement), or null when no single kind is drawn (Resistance).
  final CreatureKind? attractedKind;

  /// True when the graft draws hunters first (Resistance).
  final bool drawsHunters;

  @override
  bool operator ==(Object other) =>
      other is GraftSmell &&
      other.attractedKind == attractedKind &&
      other.drawsHunters == drawsHunters;

  @override
  int get hashCode => Object.hash(attractedKind, drawsHunters);
}

/// Mutable per-player habit counts kept inside the engine.
/// [PlayerHabits] is the immutable snapshot handed to callers.
class _MutableHabits {
  int moves = 0;
  int leftTurns = 0;
  int rightTurns = 0;
  int runs = 0;
  int walks = 0;
  int tests = 0;
  int barges = 0;

  PlayerHabits snapshot(String playerId) => PlayerHabits(
    playerId: playerId,
    moves: moves,
    leftTurns: leftTurns,
    rightTurns: rightTurns,
    runs: runs,
    walks: walks,
    tests: tests,
    barges: barges,
  );
}

/// Mutable Double encounter state kept inside the engine.
/// [DoubleState] is the immutable snapshot handed to callers.
class _MutableDouble {
  _MutableDouble({
    required this.baseHp,
    required this.firstBoss,
    required this.secondBoss,
  });

  /// The shared encounter bar's maximum.
  final int baseHp;

  /// The boss form 1 mimics.
  final BossIdentity firstBoss;

  /// The boss form 2 mimics (a different random boss).
  final BossIdentity secondBoss;

  /// Total damage dealt across the encounter.
  int cumulativeDamage = 0;

  /// Damage dealt per player, for the top-damage player.
  final Map<String, int> damageByPlayer = {};

  /// Set when a failed Usher swap forces the Double into the
  /// top-damage player's form early.
  String? formOverride;

  /// Stage from cumulative damage: 1 + floor(cumulative / (base/4)),
  /// clamped to 4.
  int get stage {
    final quarter = baseHp ~/ 4;
    final stage = 1 + (cumulativeDamage ~/ quarter);
    return stage > 4 ? 4 : stage;
  }

  /// The current stage bar's maximum: smaller each stage.
  int get stageMaxHp => baseHp * (5 - stage) ~/ 4;

  /// Health left in the current stage's fresh bar.
  int get stageHp {
    final quarter = baseHp ~/ 4;
    final stageStart = (stage - 1) * quarter;
    final remaining = stageMaxHp - (cumulativeDamage - stageStart);
    return remaining < 0 ? 0 : remaining;
  }

  /// The player who has dealt the most damage so far.
  String? get topDamagePlayerId {
    if (damageByPlayer.isEmpty) return null;
    var best = damageByPlayer.entries.first;
    for (final entry in damageByPlayer.entries.skip(1)) {
      if (entry.value > best.value) best = entry;
    }
    return best.key;
  }

  /// What the Double currently looks like.
  String get form {
    if (formOverride != null) return formOverride!;
    switch (stage) {
      case 1:
        return 'boss:${firstBoss.name}';
      case 2:
        return 'boss:${secondBoss.name}';
      case 3:
        return 'player (Usher swap)';
      case 4:
        final top = topDamagePlayerId;
        return top == null ? 'player (unknown)' : 'player:$top';
    }
    return 'boss:${firstBoss.name}';
  }

  DoubleState snapshot() => DoubleState(
    stage: stage,
    stageHp: stageHp,
    stageMaxHp: stageMaxHp,
    form: form,
    topDamagePlayerId: topDamagePlayerId,
    cumulativeDamage: cumulativeDamage,
  );
}

/// The creature engine: spawning, movement, and encounters for one
/// 9x9 match.
///
/// Built from a [Maze] (slice 1) and the match's [RoomEngine]. It
/// never touches the maze itself: positions, doors, and connections
/// are fixed for the match. It is independent of [RoomEngine] and
/// [KeycardEngine] the way they are independent of each other: a
/// match runs one of each, and the creature engine asks the maze for
/// rooms and the room engine for match time. It asks the [HazardEngine]
/// to re-arm hazards and place traps — it never re-implements
/// re-arming: [HazardEngine.rearm] is the only re-arming in the game
/// (RULED, Kiro Dec 1), and the Trap Master is the only caller.
///
/// The engine never owns player health: damage and displacement are
/// reported in [CreatureEncounter] and applied by the caller. It does
/// own creature health, through [damageCreature] and [recordKill].
///
/// Ruled:
/// - Herder/hunter split (§3.2): herders drift toward the nearest
///   player one room per hidden-timer expiry of their own room;
///   hunters move toward the nearest player every tick.
/// - Transport chain (§3.3): Usher deposits 1-2 shells deeper, then
///   dormant until its room's timer expires; Pallbearer deposits
///   adjacent to the Undertaker's room, no break-free; Undertaker
///   portals into the nightmare room; surviving spits the player out
///   1 shell deeper than entry.
/// - Usher break-free (RULED, Kiro Dec 1): standing still breaks the
///   grab; breaking free stuns the Usher for one hidden-timer cycle
///   of its room.
/// - Nightmares (§3.4): seeded by player identity, 8-trait pool
///   (RULED, Kiro Dec 1), 2-3 traits, tuned by exactly 3 tracked
///   habits; the `habit` trait draws only at 10+ moves.
/// - Bosses (§3.5): one per band in the generator's boss rooms
///   (S2/S4/S6); secret rooms unlock at the match midpoint; the boss
///   waits inside until then. Picks RULED (Kiro, Nov 30): Gardener
///   (S2, Prune), Cartographer (S4, Unmap), Undertaker's Twin (S6,
///   Wake).
/// - Trap Master (RULED, Kiro Dec 1): a boss; re-arms hazards, places
///   new traps where players frequent, learns ALL player behaviours,
///   guards the portal gem.
/// - Graft families, smell-by-family, heightened negatives, levels by
///   band (RULED, Kiro Dec 1).
/// - Marking (RULED, Kiro Dec 1): herders can mark a player they
///   take or lead away; a mark can inflict sanity loss. Sanity itself
///   is a later system — the mark is exposed, the sanity scale/cost/
///   threshold are open.
///
/// First-pass tuning (UNRULED — the spec's proposed values, flagged):
/// - Herder/hunter assignment per kind (the mimic family's assignment
///   is this engine's, see [roleOf]).
/// - Spawn counts (§3.2): 1 Threshold per 40 rooms, 1 Usher per 60,
///   1 Pallbearer per match, 1 Undertaker per match, Passengers 1 per
///   50 rooms, Extras 1 per match per player, Congregation 1 per
///   heart room (4 total), Lanterns 1 per 60 rooms, Choirs 1 per
///   match, Siphons 1 per 40 rooms. Mimic counts not in the spec:
///   Fetch 1 per match, Changeling 1 per match, Doppelganger 1 pack
///   of 4 per match, the Double 1 per match, Mannequins 8 per match,
///   Samesies 1 per match per player (like the Extra).
/// - Hunter outward migration: 5% per minute per hunter after 75% of
///   match length, one shell outward.
/// - Boss lurking start: 80% of `matchLength` (60% after any theft).
/// - Boss minions: at most 2, hunter kinds only, while lurking or
///   frenzied. Minion kinds: Fetch and Samesies (the hunter mimics
///   that work solo — Nightmares are room-bound, Congregations are
///   heart-bound, Doppelgangers travel in packs of 4, Mannequins need
///   a seer trigger).
/// - Graft smell radius: hunters target grafted players first within
///   3 rooms.
/// - Damage table: herder shove 5 HP, hunter attack 15 HP, boss
///   attack 25 HP, Fetch strike 20 HP, Doppelganger attack 5 HP,
///   Congregation attack 15 HP; boss enhanced shared abilities deal
///   2x (a boss's shove is a throw, a boss's grab is a drag).
/// - Boss health 300 HP (rare bosses 400 HP); the Double's shared
///   bar 100 HP. Other kinds: see [baseHpFor].
/// - The Trap Master spawns every match, in a random secret room
///   (band UNRULED, room UNRULED).
/// - Escape frenzy minion cap 6 (vs 2 normally) — "spamming minions".
/// - A failed Double Usher swap costs the Double 10 damage.
class CreatureEngine {
  /// Build the engine for [maze] and the match's room engine [rooms]:
  /// spawn the roster per §3.2, place one boss per band boss room,
  /// roll the boss-pool picks, roll the rare boss, place the Trap
  /// Master, and designate the nightmare room.
  ///
  /// [hazards] is the match's hazard engine. Pass it when the Trap
  /// Master should actually re-arm hazards and place traps; without
  /// it the Trap Master still tracks visits and learnings, but
  /// re-arming and placement are no-ops. [random] is a test seam
  /// only: omit it and spawns roll fresh random, as ruled.
  CreatureEngine({
    required this.maze,
    required this.rooms,
    this.hazards,
    Random? random,
  }) : _random = random ?? Random() {
    _spawnRoster();
    _placeBosses();
    _rollRareBoss();
    _placeTrapMaster();
    _nightmareRoom = _pickNightmareRoom();
  }

  /// The maze this engine runs.
  final Maze maze;

  /// The match's room engine, consulted for match time, hidden-timer
  /// expiries, and the midpoint unlock.
  final RoomEngine rooms;

  /// The match's hazard engine, used only by the Trap Master to
  /// re-arm hazards ([HazardEngine.rearm]) and place new traps
  /// ([HazardEngine.placeTrap]). Null when no hazard engine was
  /// passed.
  final HazardEngine? hazards;

  final Random _random;

  final Map<String, Creature> _creatures = {};
  final Map<String, Vec3> _playerPositions = {};
  final Map<Vec3, int> _visitCounts = {};
  final Map<String, _MutableHabits> _habits = {};
  final List<PlayerMark> _marks = [];
  final List<Boss> _bosses = [];
  Boss? _rareBoss;
  Boss? _trapMaster;
  late final Vec3 _nightmareRoom;

  // Per-variant state, keyed by creature id.
  final Map<String, String> _extraMimickedPlayer = {};
  final Set<String> _extraRevealed = {};
  final Map<String, _MutableDouble> _doubles = {};
  final Map<String, bool> _mannequinObserved = {};
  final Map<String, String> _changelingForms = {};
  final Map<String, String> _doppelgangerPacks = {};
  final Map<String, String> _doppelgangerTargets = {};
  final Map<String, String> _samesiesPlayer = {};
  final Map<String, List<String>> _playerActions = {};
  final Set<String> _hordeTargets = {};

  // Usher dormancy / stun, keyed by creature id, in match time.
  final Map<String, Duration> _usherDormantUntil = {};
  final Map<String, Duration> _usherStunEndsAt = {};
  final Map<String, Vec3> _pendingGrabs = {};

  // Boss timed effects, in match time.
  final Map<String, Duration> _unmappedUntil = {};
  final Map<Vec3, Duration> _sealedUntil = {};
  final Map<Vec3, Duration> _bloomUntil = {};
  String? _surveyedPlayer;
  Duration? _surveyExpiresAt;
  final Map<String, List<String>> _cataloguedCounters = {};
  bool _passengersWoken = false;
  Duration? _heartHoldStartedAt;

  // Theft / frenzy state.
  bool _theftAlerted = false;
  final Map<String, String> _frenziedBossThief = {};
  String? _escapeFrenzyBossId;
  bool _bossTargetsEveryone = false;

  // Graft smell: which players carry grafts and what they draw.
  final Map<String, GraftSmell> _graftCarriers = {};

  // Choir call: hunters converge on this room for one tick.
  Vec3? _choirLurePosition;

  int _lastEventIndex = 0;
  final List<XpEvent> _xpEvents = [];
  final Map<CreatureKind, int> _counters = {};

  /// Herder shove damage in HP (UNRULED first-pass tuning).
  static const int herderShoveDamage = 5;

  /// Hunter attack damage in HP (UNRULED first-pass tuning).
  static const int hunterAttackDamage = 15;

  /// Boss attack damage in HP (UNRULED first-pass tuning).
  static const int bossAttackDamage = 25;

  /// Fetch strike damage in HP (UNRULED first-pass tuning).
  static const int fetchStrikeDamage = 20;

  /// Doppelganger attack damage in HP — very weak (UNRULED tuning).
  static const int doppelgangerAttackDamage = 5;

  /// Congregation attack damage in HP (UNRULED first-pass tuning).
  static const int congregationAttackDamage = 15;

  /// Boss enhanced shared abilities deal 2x (a boss's shove is a
  /// throw, a boss's grab is a drag — ruled as enhanced, factor
  /// UNRULED first-pass tuning).
  static const int bossEnhancedMultiplier = 2;

  /// A herder shove as dealt by a boss (a throw).
  static const int bossShoveDamage =
      herderShoveDamage * bossEnhancedMultiplier;

  /// Full health of a creature kind (UNRULED first-pass tuning).
  static int baseHpFor(CreatureKind kind) {
    switch (kind) {
      case CreatureKind.threshold:
        return 40;
      case CreatureKind.usher:
        return 60;
      case CreatureKind.pallbearer:
        return 60;
      case CreatureKind.undertaker:
        return 100;
      case CreatureKind.nightmare:
        return 80;
      case CreatureKind.passenger:
        return 30;
      case CreatureKind.extra:
        return 80;
      case CreatureKind.fetch:
        return 150;
      case CreatureKind.changeling:
        return 50;
      case CreatureKind.doppelganger:
        return 20;
      case CreatureKind.theDouble:
        return 100;
      case CreatureKind.mannequin:
        return 40;
      case CreatureKind.samesies:
        return 60;
      case CreatureKind.congregation:
        return 120;
      case CreatureKind.lantern:
        return 30;
      case CreatureKind.choir:
        return 30;
      case CreatureKind.siphon:
        return 40;
      case CreatureKind.boss:
        return 300;
    }
  }

  /// Creatures currently in the match.
  List<Creature> get creatures => List.unmodifiable(_creatures.values);

  /// The creature with [id], or null when there is none.
  Creature? creatureById(String id) => _creatures[id];

  /// The band bosses: one per band (Gardener / Cartographer /
  /// Undertaker's Twin or their pool alternates). The rare boss and
  /// the Trap Master are separate — see [rareBoss] and [trapMaster].
  List<Boss> get bosses => List.unmodifiable(_bosses);

  /// The rare boss, when one was rolled for this match (roughly 1 in
  /// 8 matches, Adept+ only — UNRULED proposals, §3.5.1). Null when
  /// no rare boss rolled.
  Boss? get rareBoss => _rareBoss;

  /// The Trap Master (RULED, Kiro Dec 1). A boss with no band.
  Boss? get trapMaster => _trapMaster;

  /// The nightmare room: one room, flagged at generation by this
  /// engine — a deep room (shell 5-6 where one exists). The
  /// Undertaker portals players here; nightmares exist only here.
  /// Which room is designated is this engine's choice; the spec does
  /// not say how it is picked.
  Vec3 get nightmareRoom => _nightmareRoom;

  /// Every XP event recorded so far, in the order they happened.
  /// Creature-side events only; the graft engine emits the graft-side
  /// ones.
  List<XpEvent> get xpEvents => List.unmodifiable(_xpEvents);

  /// Marks herders have laid on players (RULED, Kiro Dec 1). Sanity
  /// itself is a later system — the mark is exposed, its sanity cost
  /// is open.
  List<PlayerMark> get marks => List.unmodifiable(_marks);

  /// Marks on [playerId].
  List<PlayerMark> marksFor(String playerId) =>
      _marks.where((m) => m.playerId == playerId).toList(growable: false);

  /// Players the Mannequin horde is targeting: the seer, or all
  /// seers when 2+ players have seen one.
  Set<String> get hordeTargets => Set.unmodifiable(_hordeTargets);

  /// True once any graft has been stolen in this match: theft alerts
  /// ALL bosses (ruled) — lurking begins at 60% of match length
  /// instead of 80% (UNRULED tuning).
  bool get theftAlerted => _theftAlerted;

  /// True while a boss targets EVERYBODY after a thief escaped with
  /// a stolen graft (§3.6.1).
  bool get bossTargetsEveryone => _bossTargetsEveryone;

  /// True while the Trap Master lives: he guards the portal gem —
  /// kill him to access portals (§3.5, `portals-spec.md` §3.5).
  bool get portalGemGuarded =>
      _trapMaster != null && _trapMaster!.state != BossState.dead;

  /// Whether [playerId] can access the portal gem. False while the
  /// Trap Master lives; true once he is dead. The portals slice will
  /// gate portal access on this.
  bool canAccessPortalGem(String playerId) => !portalGemGuarded;

  /// What the Trap Master has learned: per-player habits for EVERY
  /// player (he is the only enemy that learns all player behaviours
  /// — §3.5). Same map as [habitsTracked]; the Trap Master reads all
  /// of it, unlike nightmares, which are per-player.
  Map<String, PlayerHabits> get trapMasterLearnings => habitsTracked;

  /// The habits the match has tracked, per player (spec §3.4).
  /// Whether the session shows this to the player at all, or only
  /// after they have survived one nightmare room, is UNRULED.
  Map<String, PlayerHabits> get habitsTracked => Map.unmodifiable({
    for (final entry in _habits.entries)
      entry.key: entry.value.snapshot(entry.key),
  });

  /// The habits tracked for [playerId], or null when nothing has been
  /// recorded for them yet.
  PlayerHabits? habitsFor(String playerId) =>
      _habits[playerId]?.snapshot(playerId);

  /// How often each room has been entered, for the Trap Master's
  /// "places most players frequent" placement.
  Map<Vec3, int> get visitCounts => Map.unmodifiable(_visitCounts);

  /// Players carrying grafts and what they draw, as the session
  /// reported them via [noteGraftCarrier].
  Map<String, GraftSmell> get graftCarriers =>
      Map.unmodifiable(_graftCarriers);

  /// The player the Pale Surveyor revealed to every hunter, or null
  /// when no Survey is active.
  String? get surveyedPlayer =>
      _surveyedPlayer != null &&
              _surveyExpiresAt != null &&
              rooms.elapsed < _surveyExpiresAt!
          ? _surveyedPlayer
          : null;

  /// True while [playerId]'s learned marks are dark under the
  /// Cartographer's Unmap.
  bool isUnmapped(String playerId) {
    final until = _unmappedUntil[playerId];
    return until != null && rooms.elapsed < until;
  }

  /// True while every door of the room at [position] is locked under
  /// the Anchorite's Seal.
  bool isSealed(Vec3 position) {
    final until = _sealedUntil[position];
    return until != null && rooms.elapsed < until;
  }

  /// True while every door in the room at [position] has become a
  /// Threshold under the Rootmother's Bloom.
  bool isBloomed(Vec3 position) {
    final until = _bloomUntil[position];
    return until != null && rooms.elapsed < until;
  }

  /// The Congregation's strength multiplier during a heart hold:
  /// 1.0 + 0.1 per minute the hold has lasted (UNRULED first-pass
  /// tuning). 1.0 when no hold is running.
  double get congregationPower {
    final started = _heartHoldStartedAt;
    if (started == null) return 1.0;
    final minutes = (rooms.elapsed - started).inMinutes;
    return 1.0 + 0.1 * minutes;
  }

  /// The Double's stage state, or null when [id] is not a Double.
  DoubleState? doubleState(String id) => _doubles[id]?.snapshot();

  /// The player an Extra mimics and whether it has burst into its
  /// true form, or null when [id] is not an Extra.
  /// Returns (mimickedPlayerId, disguised).
  (String, bool)? extraInfo(String id) {
    final mimicked = _extraMimickedPlayer[id];
    if (mimicked == null) return null;
    return (mimicked, !_extraRevealed.contains(id));
  }

  /// The form a Changeling currently wears, or null when [id] is not
  /// a Changeling. Forms: `companion`, `player:<id>`,
  /// `creature:<kind>`.
  String? changelingForm(String id) => _changelingForms[id];

  /// The pack id a Doppelganger belongs to, or null when [id] is not
  /// a Doppelganger. Doppelgangers always travel in packs of 4.
  String? doppelgangerPack(String id) => _doppelgangerPacks[id];

  /// What a Doppelganger mimics — `team` when a team is formed, else
  /// `player:<id>` — or null when [id] is not a Doppelganger.
  String? doppelgangerTarget(String id) => _doppelgangerTargets[id];

  /// The player a Samesies replays, or null when [id] is not a
  /// Samesies.
  String? samesiesPlayer(String id) => _samesiesPlayer[id];

  /// True when the Mannequin with [id] is currently observed (and so
  /// frozen). Mannequins move only when unobserved.
  bool mannequinObserved(String id) => _mannequinObserved[id] ?? false;

  /// The boss waiting in the room at [position], or null. Covers band
  /// bosses, the rare boss, and the Trap Master.
  Boss? bossAt(Vec3 position) {
    for (final boss in _bosses) {
      if (boss.roomPosition == position) return boss;
    }
    if (_rareBoss != null && _rareBoss!.roomPosition == position) {
      return _rareBoss;
    }
    if (_trapMaster != null && _trapMaster!.roomPosition == position) {
      return _trapMaster;
    }
    return null;
  }

  /// The boss whose creature id is [creatureId], or null.
  Boss? bossByCreatureId(String creatureId) {
    for (final boss in _bosses) {
      if (boss.creatureId == creatureId) return boss;
    }
    if (_rareBoss != null && _rareBoss!.creatureId == creatureId) {
      return _rareBoss;
    }
    if (_trapMaster != null && _trapMaster!.creatureId == creatureId) {
      return _trapMaster;
    }
    return null;
  }

  // ------------------------------------------------------------------
  // Spawning
  // ------------------------------------------------------------------

  void _spawnRoster() {
    final roomCount = maze.rooms.length;
    final occupied = <Vec3>{};

    Vec3? takeRoom(bool Function(MazeRoom) test) {
      final pool = maze.rooms
          .where(test)
          .where((r) => !occupied.contains(r.position))
          .toList(growable: false);
      if (pool.isEmpty) return null;
      final position = pool[_random.nextInt(pool.length)].position;
      occupied.add(position);
      return position;
    }

    // Spawn counts are UNRULED first-pass tuning (spec §3.2).
    final thresholds = roomCount ~/ 40;
    for (var i = 0; i < thresholds; i++) {
      final position = takeRoom((r) => r.shell >= 1 && r.shell <= 4);
      if (position != null) _spawn(CreatureKind.threshold, position);
    }
    final ushers = roomCount ~/ 60;
    for (var i = 0; i < ushers; i++) {
      final position = takeRoom((r) => r.shell >= 1 && r.shell <= 4);
      if (position != null) _spawn(CreatureKind.usher, position);
    }
    final pallbearerRoom = takeRoom((r) => r.shell >= 2 && r.shell <= 4);
    if (pallbearerRoom != null) {
      _spawn(CreatureKind.pallbearer, pallbearerRoom);
    }
    final undertakerRoom = takeRoom((r) => r.shell >= 4 && r.shell <= 6);
    if (undertakerRoom != null) {
      _spawn(CreatureKind.undertaker, undertakerRoom);
    }
    final passengers = roomCount ~/ 50;
    for (var i = 0; i < passengers; i++) {
      final position = takeRoom((r) => r.shell >= 1 && r.shell <= 6);
      if (position != null) _spawn(CreatureKind.passenger, position);
    }
    for (final heart in maze.heartRooms) {
      // Congregation: 1 per heart room, dormant until a hold begins.
      if (!occupied.contains(heart.position)) {
        occupied.add(heart.position);
        final creature = _spawn(CreatureKind.congregation, heart.position);
        creature.state = CreatureState.dormant;
      }
    }
    final lanterns = roomCount ~/ 60;
    for (var i = 0; i < lanterns; i++) {
      final position = takeRoom((r) => r.shell >= 1 && r.shell <= 3);
      if (position != null) _spawn(CreatureKind.lantern, position);
    }
    final choirRoom = takeRoom((r) => r.shell >= 1 && r.shell <= 3);
    if (choirRoom != null) _spawn(CreatureKind.choir, choirRoom);
    final siphons = roomCount ~/ 40;
    for (var i = 0; i < siphons; i++) {
      final position = takeRoom((r) => r.shell >= 1 && r.shell <= 4);
      if (position != null) _spawn(CreatureKind.siphon, position);
    }
    // Mimic family counts (UNRULED — the spec gives no counts):
    // Fetch 1 per match, Changeling 1 per match, Doppelganger 1 pack
    // of 4 per match, the Double 1 per match, Mannequins 8 per match.
    // Extras and Samesies spawn lazily, 1 per player (see
    // [_ensurePlayerMimics]).
    final fetchRoom = takeRoom((r) => r.shell >= 5);
    if (fetchRoom != null) _spawn(CreatureKind.fetch, fetchRoom);
    final changelingRoom = takeRoom((r) => r.shell >= 3);
    if (changelingRoom != null) {
      final creature = _spawn(CreatureKind.changeling, changelingRoom);
      _changelingForms[creature.id] = _rollChangelingForm();
    }
    final packId = 'pack-0';
    for (var i = 0; i < 4; i++) {
      final position = takeRoom((r) => r.shell >= 4);
      if (position == null) break;
      final creature = _spawn(CreatureKind.doppelganger, position);
      _doppelgangerPacks[creature.id] = packId;
      _doppelgangerTargets[creature.id] = _playerPositions.isEmpty
          ? 'player:unknown'
          : 'team';
    }
    final doubleRoom = takeRoom((r) => r.shell >= 5);
    if (doubleRoom != null) _spawn(CreatureKind.theDouble, doubleRoom);
    for (var i = 0; i < 8; i++) {
      final position = takeRoom((r) => r.shell >= 3);
      if (position == null) break;
      final creature = _spawn(CreatureKind.mannequin, position);
      _mannequinObserved[creature.id] = false;
    }
  }

  void _placeBosses() {
    for (final room in maze.bossRooms) {
      final band = BossBand.bandForShell(room.shell);
      final identity = _rollBossPick(band);
      final creature = _spawn(CreatureKind.boss, room.position);
      _bosses.add(
        Boss(
          identity: identity,
          band: band,
          roomPosition: room.position,
          creatureId: creature.id,
        ),
      );
    }
  }

  /// Boss-pool rotation (UNRULED, §3.5): each band has a pool of two
  /// bosses (the ruled pick + the proposal); the match rolls one per
  /// band per run. One boss per band per match still holds.
  BossIdentity _rollBossPick(BossBand band) {
    final ruled = switch (band) {
      BossBand.beginner => BossIdentity.gardener,
      BossBand.intermediate => BossIdentity.cartographer,
      BossBand.veteran => BossIdentity.undertakersTwin,
    };
    final proposal = switch (band) {
      BossBand.beginner => BossIdentity.midwife,
      BossBand.intermediate => BossIdentity.taxonomist,
      BossBand.veteran => BossIdentity.anchorite,
    };
    return _random.nextBool() ? ruled : proposal;
  }

  /// Rare-boss roll (UNRULED proposals, §3.5.1): roughly 1 in 8
  /// matches, rolled at generation, in addition to the band boss, in
  /// a secret room of any band, Adept difficulty or higher.
  void _rollRareBoss() {
    if (maze.band.index < DifficultyBand.adept.index) return;
    if (_random.nextDouble() >= 1 / 8) return;
    if (maze.secretRooms.isEmpty) return;
    final room =
        maze.secretRooms[_random.nextInt(maze.secretRooms.length)];
    final identity = _random.nextBool()
        ? BossIdentity.rootmother
        : BossIdentity.paleSurveyor;
    final relic = Relic.values[_random.nextInt(Relic.values.length)];
    final creature = _spawn(CreatureKind.boss, room.position);
    _rareBoss = Boss(
      identity: identity,
      band: null,
      roomPosition: room.position,
      creatureId: creature.id,
      relicDrop: relic,
    );
  }

  /// The Trap Master spawns every match, in a random secret room.
  /// Band UNRULED (no band assigned yet); the room choice is this
  /// engine's — Kiro can rule both.
  void _placeTrapMaster() {
    final pool = maze.secretRooms.isNotEmpty
        ? maze.secretRooms
        : maze.rooms.where((r) => r.shell >= 4).toList(growable: false);
    if (pool.isEmpty) return;
    final room = pool[_random.nextInt(pool.length)];
    final creature = _spawn(CreatureKind.boss, room.position);
    _trapMaster = Boss(
      identity: BossIdentity.trapMaster,
      band: null,
      roomPosition: room.position,
      creatureId: creature.id,
    );
  }

  /// The nightmare room: a deep room (shell 5-6 where one exists),
  /// rolled at generation. Nightmares exist only here (§3.4).
  Vec3 _pickNightmareRoom() {
    final deep = maze.rooms
        .where((r) => r.shell >= 5)
        .toList(growable: false);
    final pool = deep.isNotEmpty ? deep : maze.rooms;
    return pool[_random.nextInt(pool.length)].position;
  }

  /// Spawn one creature of [kind] at [position] and register its
  /// per-variant state. Used by the roster spawn and by
  /// [spawnCreature] (the session's test seam and later slices).
  Creature _spawn(CreatureKind kind, Vec3 position, {String? id}) {
    final index = _counters[kind] ?? 0;
    _counters[kind] = index + 1;
    final creatureId = id ?? '${kind.name}-$index';
    final hp = baseHpFor(kind);
    final creature = Creature(
      id: creatureId,
      kind: kind,
      position: position,
      hp: hp,
      maxHp: hp,
    );
    _creatures[creatureId] = creature;
    if (kind == CreatureKind.theDouble) {
      final bosses = BossIdentity.values
          .where((b) => b != BossIdentity.trapMaster)
          .toList(growable: false)
        ..shuffle(_random);
      _doubles[creatureId] = _MutableDouble(
        baseHp: hp,
        firstBoss: bosses[0],
        secondBoss: bosses[1],
      );
    }
    if (kind == CreatureKind.mannequin) {
      _mannequinObserved[creatureId] = false;
    }
    return creature;
  }

  /// Spawn a creature of [kind] at [position] — the session's seam
  /// for placing creatures (and the tests' seam for deterministic
  /// encounters). [mimickedPlayerId] names the player an Extra or a
  /// Samesies mimics; omit it and the first known player is used.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  Creature spawnCreature(
    CreatureKind kind,
    Vec3 position, {
    int? hp,
    String? id,
    String? mimickedPlayerId,
  }) {
    _requireRoom(position);
    final creature = _spawn(kind, position, id: id);
    if (hp != null) creature.hp = hp;
    if (kind == CreatureKind.extra) {
      _extraMimickedPlayer[creature.id] =
          mimickedPlayerId ?? _firstKnownPlayer() ?? '';
    }
    if (kind == CreatureKind.samesies) {
      _samesiesPlayer[creature.id] =
          mimickedPlayerId ?? _firstKnownPlayer() ?? '';
    }
    if (kind == CreatureKind.changeling) {
      _changelingForms[creature.id] = _rollChangelingForm();
    }
    return creature;
  }

  String? _firstKnownPlayer() =>
      _playerPositions.isEmpty ? null : _playerPositions.keys.first;

  /// Extras mimic *a* player — 1 per match per player (§3.2). A
  /// Samesies replays a player — 1 per match per player (this
  /// engine's count, UNRULED). Both spawn lazily, deep, when a new
  /// player is first seen.
  void _ensurePlayerMimics(String playerId) {
    // Doppelgangers mimic a TEAM when one is formed, else a player.
    final doppelTarget = _playerPositions.length > 1
        ? 'team'
        : 'player:${_playerPositions.keys.first}';
    for (final id in _doppelgangerTargets.keys) {
      _doppelgangerTargets[id] = doppelTarget;
    }
    final hasExtra = _extraMimickedPlayer.values.contains(playerId);
    if (!hasExtra) {
      final room = _randomRoomAtShell(5, 6);
      if (room != null) {
        final creature = _spawn(CreatureKind.extra, room);
        _extraMimickedPlayer[creature.id] = playerId;
      }
    }
    final hasSamesies = _samesiesPlayer.values.contains(playerId);
    if (!hasSamesies) {
      final room = _randomRoomAtShell(4, 6);
      if (room != null) {
        final creature = _spawn(CreatureKind.samesies, room);
        _samesiesPlayer[creature.id] = playerId;
      }
    }
  }

  Vec3? _randomRoomAtShell(int minShell, int maxShell) {
    final pool = maze.rooms
        .where((r) => r.shell >= minShell && r.shell <= maxShell)
        .toList(growable: false);
    if (pool.isEmpty) return null;
    return pool[_random.nextInt(pool.length)].position;
  }

  String _rollChangelingForm() {
    final roll = _random.nextInt(3);
    if (roll == 0) return 'companion';
    if (roll == 1) {
      final player = _firstKnownPlayer();
      return player == null ? 'companion' : 'player:$player';
    }
    final kind = CreatureKind.values[_random.nextInt(
      CreatureKind.values.length,
    )];
    return 'creature:${kind.name}';
  }

  // ------------------------------------------------------------------
  // Tick: movement, migration, lurking, the Trap Master
  // ------------------------------------------------------------------

  /// Advance creature behaviour by [delta] (movement, migration,
  /// boss lurking, nightmare adaptation). Called from the session tick,
  /// alongside [RoomEngine.tick].
  ///
  /// Match time itself comes from [rooms]: this engine reads
  /// [RoomEngine.elapsed] and never keeps its own clock.
  void tick(Duration delta) {
    if (delta < Duration.zero) {
      throw ArgumentError.value(delta, 'delta', 'must not be negative');
    }
    if (delta == Duration.zero) return;

    // Herder / Passenger / Changeling movement runs on the hidden
    // timer: one step per expiry of the creature's own room.
    final events = rooms.elapsedEvents;
    for (var i = _lastEventIndex; i < events.length; i++) {
      _onRoomTimerExpired(events[i].position);
    }
    _lastEventIndex = events.length;

    // Hunters move toward the nearest player every tick. After 75%
    // of matchLength each hunter has a per-tick chance to step one
    // shell outward instead (UNRULED tuning: 5% per minute).
    final migrationThreshold =
        rooms.matchLength * 3 ~/ 4;
    final minutes = delta.inMilliseconds / 60000.0;
    for (final creature in List.of(_creatures.values)) {
      if (creature.role != CreatureRole.hunter) continue;
      if (creature.kind == CreatureKind.congregation) continue;
      if (creature.kind == CreatureKind.mannequin) continue;
      if (creature.hp <= 0) continue;
      if (rooms.elapsed > migrationThreshold &&
          _random.nextDouble() < 0.05 * minutes) {
        _stepOutward(creature);
        continue;
      }
      final target = _targetFor(creature);
      if (target != null) _stepToward(creature, target);
    }

    // Mannequins move only when unobserved, toward the nearest horde
    // target (or the nearest player when nobody has seen one yet).
    for (final creature in List.of(_creatures.values)) {
      if (creature.kind != CreatureKind.mannequin) continue;
      if (creature.hp <= 0) continue;
      if (mannequinObserved(creature.id)) {
        creature.state = CreatureState.idle;
        continue;
      }
      final target = _hordeTargets.isNotEmpty
          ? _nearestPlayerPosition(creature.position, _hordeTargets)
          : _nearestPlayerPosition(creature.position);
      if (target != null) {
        creature.state = CreatureState.stalking;
        _stepToward(creature, target);
      }
    }

    // Congregations hunt while a heart hold runs, growing stronger
    // the longer it lasts.
    if (_heartHoldStartedAt != null) {
      for (final creature in List.of(_creatures.values)) {
        if (creature.kind != CreatureKind.congregation) continue;
        if (creature.hp <= 0) continue;
        final target = _nearestPlayerPosition(creature.position);
        if (target != null) {
          creature.state = CreatureState.hunting;
          _stepToward(creature, target);
        }
      }
    }

    // Passengers woken by the Undertaker's Twin move now, once.
    if (_passengersWoken) {
      for (final creature in List.of(_creatures.values)) {
        if (creature.kind != CreatureKind.passenger) continue;
        if (creature.hp <= 0) continue;
        final target = _nearestPlayerPosition(creature.position);
        if (target != null) _stepToward(creature, target);
      }
      _passengersWoken = false;
    }

    _tickBosses();
    _tickTrapMaster();

    // A Choir's call lasts one tick.
    _choirLurePosition = null;
  }

  /// One hidden-timer expiry: herders in that room drift one room
  /// toward their target; Passengers move (a room shift); Changelings
  /// change form.
  void _onRoomTimerExpired(Vec3 roomPosition) {
    for (final creature in List.of(_creatures.values)) {
      if (creature.position != roomPosition) continue;
      if (creature.hp <= 0) continue;
      switch (creature.kind) {
        case CreatureKind.passenger:
          final target = _nearestPlayerPosition(creature.position);
          if (target != null) _stepToward(creature, target);
        case CreatureKind.changeling:
          _changelingForms[creature.id] = _rollChangelingForm();
        case CreatureKind.threshold:
        case CreatureKind.extra:
        case CreatureKind.lantern:
        case CreatureKind.choir:
          // Herder movement: one room per hidden-timer expiry of its
          // own room (slow, readable).
          final target = _targetFor(creature);
          if (target != null) _stepToward(creature, target);
        case CreatureKind.usher:
        case CreatureKind.pallbearer:
        case CreatureKind.undertaker:
        case CreatureKind.nightmare:
        case CreatureKind.fetch:
        case CreatureKind.doppelganger:
        case CreatureKind.theDouble:
        case CreatureKind.mannequin:
        case CreatureKind.samesies:
        case CreatureKind.congregation:
        case CreatureKind.siphon:
        case CreatureKind.boss:
          break;
      }
    }
  }

  /// Boss lurking and minions (§3.5).
  ///
  /// Lurking begins at 80% of [RoomEngine.matchLength] — or 60% after
  /// any theft (UNRULED tuning). A lurking or frenzied boss moves one
  /// room per tick toward the nearest player (its thief while
  /// frenzied) and spawns at most 2 minions, hunter kinds only.
  void _tickBosses() {
    final lurkAt = _theftAlerted
        ? rooms.matchLength * 3 ~/ 5
        : rooms.matchLength * 4 ~/ 5;
    final allBosses = [
      ..._bosses,
      if (_rareBoss != null) _rareBoss!,
      if (_trapMaster != null) _trapMaster!,
    ];
    for (final boss in allBosses) {
      final creature = _creatures[boss.creatureId];
      if (creature == null || creature.hp <= 0) continue;
      if (boss.state == BossState.dead) continue;
      if (boss.state == BossState.waiting) {
        if (rooms.elapsed >= lurkAt &&
            rooms.elapsed >= rooms.matchMidpoint) {
          boss.state = BossState.lurking;
          creature.state = CreatureState.lurking;
        } else {
          continue;
        }
      }
      // Frenzied bosses hunt their thief; escape-frenzy bosses hunt
      // everybody (nearest player); lurking bosses hunt the nearest
      // player.
      Vec3? target;
      final thief = _frenziedBossThief[boss.creatureId];
      if (thief != null && _playerPositions.containsKey(thief)) {
        target = _playerPositions[thief];
      } else {
        target = _nearestPlayerPosition(creature.position);
      }
      if (target != null) _stepToward(creature, target);
      // Minions: at most 2, hunter kinds only, while lurking or
      // frenzied. Escape frenzy spams: cap 6 (UNRULED tuning).
      final cap = boss.creatureId == _escapeFrenzyBossId ? 6 : 2;
      boss.minionIds.removeWhere((id) => !_creatures.containsKey(id));
      if (boss.minionIds.length < cap) {
        final minion = _spawnMinion(boss);
        if (minion != null) boss.minionIds.add(minion.id);
      }
    }
  }

  /// Spawn one minion for [boss] in the boss's room: a hunter kind
  /// that works solo (Fetch or Samesies — see the class doc).
  Creature? _spawnMinion(Boss boss) {
    final creature = _creatures[boss.creatureId];
    if (creature == null) return null;
    final kind = _random.nextBool()
        ? CreatureKind.fetch
        : CreatureKind.samesies;
    final minion = _spawn(kind, creature.position);
    if (kind == CreatureKind.samesies) {
      _samesiesPlayer[minion.id] = _firstKnownPlayer() ?? '';
    }
    return minion;
  }

  /// The Trap Master's turn: re-arm one spent hazard and, where
  /// players frequent, place one new trap (§3.5).
  ///
  /// Re-arming goes ONLY through [HazardEngine.rearm] — this engine
  /// never re-implements it. Placement goes through
  /// [HazardEngine.placeTrap] with a rolled sensor and kind. One
  /// re-arm and one placement per tick (UNRULED tuning). A room
  /// counts as frequented at 3+ visits (UNRULED tuning).
  void _tickTrapMaster() {
    final master = _trapMaster;
    final engine = hazards;
    if (master == null || engine == null) return;
    if (master.state == BossState.dead) return;
    final masterCreature = _creatures[master.creatureId];
    if (masterCreature == null) return;

    // Re-arm the spent hazard nearest the Trap Master.
    final spent = maze.rooms
        .where((r) => r.isHazard && !engine.isArmed(r.position))
        .toList(growable: false);
    if (spent.isNotEmpty) {
      spent.sort(
        (a, b) => a.position.manhattanDistanceTo(masterCreature.position)
            .compareTo(
              b.position.manhattanDistanceTo(masterCreature.position),
            ),
      );
      engine.rearm(spent.first.position);
    }

    // Place a new trap in the most-frequented room that has none.
    final candidates = _visitCounts.entries
        .where((e) => e.value >= 3)
        .where((e) => engine.placedTrapAt(e.key) == null)
        .toList(growable: false);
    if (candidates.isNotEmpty) {
      candidates.sort((a, b) => b.value.compareTo(a.value));
      final position = candidates.first.key;
      engine.placeTrap(
        position,
        sensor: TrapSensor.values[_random.nextInt(TrapSensor.values.length)],
        kind: TrapKind.values[_random.nextInt(TrapKind.values.length)],
        owner: 'trap-master',
      );
    }
  }

  /// The room a creature is hunting toward: the surveyed player while
  /// a Survey runs, the Choir's call while one is live, a grafted
  /// player first (hunters within 3 rooms; herders prefer grafted
  /// players outright), else the nearest known player.
  Vec3? _targetFor(Creature creature) {
    final surveyed = surveyedPlayer;
    if (surveyed != null && _playerPositions.containsKey(surveyed)) {
      return _playerPositions[surveyed];
    }
    if (creature.role == CreatureRole.hunter &&
        _choirLurePosition != null) {
      return _choirLurePosition;
    }
    if (creature.role == CreatureRole.hunter) {
      // Graft smell: a grafted player is targeted first by hunters
      // within 3 rooms (UNRULED tuning: 3-room radius).
      Vec3? best;
      var bestDistance = 1 << 30;
      for (final entry in _graftCarriers.entries) {
        final smell = entry.value;
        if (!smell.drawsHunters) continue;
        final position = _playerPositions[entry.key];
        if (position == null) continue;
        final distance = _bfsDistance(creature.position, position);
        if (distance != null && distance <= 3 && distance < bestDistance) {
          best = position;
          bestDistance = distance;
        }
      }
      if (best != null) return best;
    }
    if (creature.role == CreatureRole.herder) {
      // Herders drift toward grafted players instead of away.
      Vec3? best;
      var bestDistance = 1 << 30;
      for (final playerId in _graftCarriers.keys) {
        final position = _playerPositions[playerId];
        if (position == null) continue;
        final distance = _bfsDistance(creature.position, position);
        if (distance != null && distance < bestDistance) {
          best = position;
          bestDistance = distance;
        }
      }
      if (best != null) return best;
    }
    // A kind drawn by a graft (Extra by Sight, Threshold by
    // Movement) prefers its grafted player.
    for (final entry in _graftCarriers.entries) {
      if (entry.value.attractedKind != creature.kind) continue;
      final position = _playerPositions[entry.key];
      if (position != null) return position;
    }
    return _nearestPlayerPosition(creature.position);
  }

  /// The nearest known player position to [from], optionally
  /// restricted to [playerIds]. Ranked by BFS distance through
  /// doors; unreachable players rank by Manhattan distance.
  Vec3? _nearestPlayerPosition(Vec3 from, [Set<String>? playerIds]) {
    Vec3? best;
    var bestDistance = 1 << 30;
    for (final entry in _playerPositions.entries) {
      if (playerIds != null && !playerIds.contains(entry.key)) continue;
      final bfs = _bfsDistance(from, entry.value);
      final distance = bfs ?? 1000000 + entry.value.manhattanDistanceTo(from);
      if (distance < bestDistance) {
        best = entry.value;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Move [creature] one room toward [target] along the shortest
  /// door path. Stays put when already there or when no door path
  /// exists.
  void _stepToward(Creature creature, Vec3 target) {
    if (creature.position == target) return;
    final next = _nextStep(creature.position, target);
    if (next != null) creature.position = next;
  }

  /// Move [creature] one shell outward: to a neighbouring room with
  /// a shell number one lower (shell 1 is outermost). Stays put when
  /// no outward neighbour exists.
  void _stepOutward(Creature creature) {
    final room = maze.roomAt(creature.position);
    if (room == null) return;
    final outward = <Vec3>[];
    for (final direction in room.doors) {
      final next = creature.position + direction.offset;
      final neighbour = maze.roomAt(next);
      if (neighbour != null && neighbour.shell == room.shell - 1) {
        outward.add(next);
      }
    }
    if (outward.isEmpty) return;
    creature.position = outward[_random.nextInt(outward.length)];
  }

  /// The first step of the shortest door path from [from] to [to],
  /// or null when already there or unreachable.
  Vec3? _nextStep(Vec3 from, Vec3 to) {
    if (from == to) return null;
    final previous = <Vec3, Vec3>{};
    final queue = <Vec3>[from];
    final seen = <Vec3>{from};
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      if (current == to) break;
      final room = maze.roomAt(current);
      if (room == null) continue;
      for (final direction in room.doors) {
        final next = current + direction.offset;
        if (!seen.contains(next) && maze.roomAt(next) != null) {
          seen.add(next);
          previous[next] = current;
          queue.add(next);
        }
      }
    }
    if (!seen.contains(to)) return null;
    var step = to;
    while (previous[step] != from) {
      step = previous[step]!;
    }
    return step;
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

  /// Rooms in a shell band, for deposit targets.
  List<Vec3> _roomsInShells(int minShell, int maxShell) => maze.rooms
      .where((r) => r.shell >= minShell && r.shell <= maxShell)
      .map((r) => r.position)
      .toList(growable: false);

  // ------------------------------------------------------------------
  // Encounters
  // ------------------------------------------------------------------

  /// Resolve a player entering the room at [position]: encounters
  /// with the creatures there (grab, deposit, portal, mimic, attack).
  /// Returns the encounter outcome; damage and displacement are
  /// applied by the caller.
  ///
  /// Priority when several creatures share the room: Undertaker,
  /// Pallbearer, Usher, boss, nightmare room, hunter, Fetch,
  /// Congregation (during a hold), Extra, Changeling, Lantern, Choir,
  /// Siphon, then a Threshold's shove. One encounter per entry — the
  /// most dangerous present creature acts.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  CreatureEncounter enterRoom(Vec3 position, {required String playerId}) {
    _requireRoom(position);
    _playerPositions[playerId] = position;
    _visitCounts[position] = (_visitCounts[position] ?? 0) + 1;
    _ensurePlayerMimics(playerId);

    final room = maze.roomAt(position)!;

    // The nightmare room: the Undertaker's portal leads here, and
    // nightmares exist only here (§3.4).
    if (position == _nightmareRoom) {
      final nightmare = assembleNightmare(playerId);
      _spawnNightmareFor(playerId);
      return CreatureEncounter(
        kind: EncounterKind.nightmareRoom,
        description:
            'The room is full of nightmares — assembled for $playerId.',
        nightmare: nightmare,
      );
    }

    final here = _creatures.values
        .where((c) => c.position == position && c.hp > 0)
        .toList(growable: false);
    if (here.isEmpty) {
      return const CreatureEncounter(
        kind: EncounterKind.none,
        description: 'No creature reacted.',
      );
    }

    Creature? pick(CreatureKind kind) {
      for (final creature in here) {
        if (creature.kind == kind) return creature;
      }
      return null;
    }

    final undertaker = pick(CreatureKind.undertaker);
    if (undertaker != null) {
      return CreatureEncounter(
        kind: EncounterKind.undertakerPortal,
        creatureId: undertaker.id,
        destination: _nightmareRoom,
        description:
            'The Undertaker portals $playerId into the nightmare room.',
      );
    }
    final pallbearer = pick(CreatureKind.pallbearer);
    if (pallbearer != null) {
      final destination = _roomAdjacentToUndertaker();
      _mark(playerId, pallbearer.id);
      return CreatureEncounter(
        kind: EncounterKind.pallbearerGrab,
        creatureId: pallbearer.id,
        destination: destination,
        description:
            'The Pallbearer grabs $playerId and delivers them near the '
            'Undertaker. There is no breaking free.',
      );
    }
    final usher = pick(CreatureKind.usher);
    if (usher != null && !_usherUnavailable(usher.id)) {
      final destination = _randomDeeperRoom(room.shell, 1, 2);
      _pendingGrabs[usher.id] = destination;
      _usherDormantUntil[usher.id] =
          rooms.elapsed + rooms.timerRemaining(usher.position);
      usher.state = CreatureState.dormant;
      _mark(playerId, usher.id);
      return CreatureEncounter(
        kind: EncounterKind.usherGrab,
        creatureId: usher.id,
        destination: destination,
        canBreakFree: true,
        description:
            'The Usher grabs $playerId. Standing still breaks the grab.',
      );
    }
    final boss = pick(CreatureKind.boss);
    if (boss != null) {
      return CreatureEncounter(
        kind: EncounterKind.bossAttack,
        creatureId: boss.id,
        damage: bossAttackDamage,
        description: 'The boss attacks $playerId.',
      );
    }
    final hunter = here
        .where((c) => c.role == CreatureRole.hunter)
        .where(
          (c) =>
              c.kind != CreatureKind.fetch &&
              c.kind != CreatureKind.congregation,
        )
        .firstOrNull;
    if (hunter != null) {
      if (hunter.kind == CreatureKind.doppelganger) {
        return CreatureEncounter(
          kind: EncounterKind.doppelgangerAttack,
          creatureId: hunter.id,
          damage: doppelgangerAttackDamage,
          description:
              'A Doppelganger attacks — and uses an item wrongly. That '
              'misuse is the tell.',
        );
      }
      if (hunter.kind == CreatureKind.theDouble) {
        return CreatureEncounter(
          kind: EncounterKind.doubleEncounter,
          creatureId: hunter.id,
          doubleStage: _doubles[hunter.id]?.snapshot(),
          description: 'The Double wears a boss\'s face. It is not the boss.',
        );
      }
      if (hunter.kind == CreatureKind.mannequin) {
        _hordeTargets.add(playerId);
        return CreatureEncounter(
          kind: EncounterKind.mannequinSeen,
          creatureId: hunter.id,
          description:
              'A Mannequin, wearing $playerId\'s face. Horde mode: ALL of '
              'them target the seer now.',
        );
      }
      if (hunter.kind == CreatureKind.samesies) {
        return CreatureEncounter(
          kind: EncounterKind.samesiesReplay,
          creatureId: hunter.id,
          replayedActions: samesiesReplay(playerId),
          description:
              'A Samesies replays $playerId\'s last game actions.',
        );
      }
      return CreatureEncounter(
        kind: EncounterKind.hunterAttack,
        creatureId: hunter.id,
        damage: hunterAttackDamage,
        description: 'A hunter attacks $playerId.',
      );
    }
    final fetch = pick(CreatureKind.fetch);
    if (fetch != null) {
      return CreatureEncounter(
        kind: EncounterKind.fetchStrike,
        creatureId: fetch.id,
        damage: fetchStrikeDamage,
        description:
            'The Fetch strikes — its disguise was perfect, its moves '
            'were perfect. The only tell was how close it got.',
      );
    }
    final congregation = pick(CreatureKind.congregation);
    if (congregation != null && _heartHoldStartedAt != null) {
      return CreatureEncounter(
        kind: EncounterKind.congregationAttack,
        creatureId: congregation.id,
        damage: congregationAttackDamage,
        description: 'The Congregation attacks during the hold.',
      );
    }
    // The mimic and lure kinds react before a generic herder shove:
    // an Extra, Lantern, or Choir IS a herder, so the generic shove
    // below must not swallow their encounters. A Passenger is a
    // herder too, but it is frozen — it never shoves.
    final extra = pick(CreatureKind.extra);
    if (extra != null && !_extraRevealed.contains(extra.id)) {
      final misdirection = _random.nextBool()
          ? Misdirection.awayFromUseful
          : Misdirection.towardDanger;
      _mark(playerId, extra.id);
      return CreatureEncounter(
        kind: EncounterKind.extraMimic,
        creatureId: extra.id,
        misdirection: misdirection,
        description:
            'An Extra, wearing a familiar figure, misleads $playerId '
            '($misdirection).',
      );
    }
    final changeling = pick(CreatureKind.changeling);
    if (changeling != null) {
      return CreatureEncounter(
        kind: EncounterKind.changelingLure,
        creatureId: changeling.id,
        description:
            'A Changeling lures from a safe distance — it never closes, '
            'and it does not attack.',
      );
    }
    final lantern = pick(CreatureKind.lantern);
    if (lantern != null) {
      final hazardRoom = _nearestHazardRoom(position);
      return CreatureEncounter(
        kind: EncounterKind.lanternLure,
        creatureId: lantern.id,
        lureTarget: hazardRoom,
        description:
            'A cold light drifts on — drawing $playerId after it, toward '
            'the deep.',
      );
    }
    final choir = pick(CreatureKind.choir);
    if (choir != null) {
      _choirLurePosition = position;
      return CreatureEncounter(
        kind: EncounterKind.choirHum,
        creatureId: choir.id,
        timerRevealed: rooms.timerRemaining(position),
        description:
            'The Choir hums the room\'s hidden timer aloud — and calls '
            'the hunters.',
      );
    }
    final siphon = pick(CreatureKind.siphon);
    if (siphon != null) {
      return CreatureEncounter(
        kind: EncounterKind.siphonDrain,
        creatureId: siphon.id,
        drainFactor: 2.0,
        description: 'A Siphon drinks the light. The dark gets heavier.',
      );
    }
    final threshold = pick(CreatureKind.threshold);
    if (threshold != null) {
      final shove = room.doors.isEmpty
          ? null
          : room.doors.elementAt(_random.nextInt(room.doors.length));
      return CreatureEncounter(
        kind: EncounterKind.herderShove,
        creatureId: threshold.id,
        damage: herderShoveDamage,
        shoveDirection: shove,
        description: 'A herder shoves $playerId — displacement, not a kill.',
      );
    }
    return const CreatureEncounter(
      kind: EncounterKind.none,
      description: 'No creature reacted.',
    );
  }

  /// True when the creature with [id] is in the same room as
  /// [position].
  bool sharesRoom(String id, Vec3 position) {
    final creature = _creatures[id];
    return creature != null && creature.position == position;
  }

  /// Report a player's position without an encounter — the session
  /// calls this on every player move so hunters can track them.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  void reportPlayerPosition(String playerId, Vec3 position) {
    _requireRoom(position);
    _playerPositions[playerId] = position;
    _visitCounts[position] = (_visitCounts[position] ?? 0) + 1;
    _ensurePlayerMimics(playerId);
  }

  /// Record one player move for habit tracking (§3.4): which way the
  /// player turned, whether they ran or walked, whether they tested
  /// the room before entering or barged in. The match tracks exactly
  /// three habits (UNRULED first-pass tuning).
  void recordMove(
    String playerId, {
    required TurnDirection turn,
    required MovePace pace,
    required bool testedRoom,
  }) {
    final habits = _habits.putIfAbsent(playerId, () => _MutableHabits());
    habits.moves++;
    if (turn == TurnDirection.left) habits.leftTurns++;
    if (turn == TurnDirection.right) habits.rightTurns++;
    if (pace == MovePace.run) {
      habits.runs++;
    } else {
      habits.walks++;
    }
    if (testedRoom) {
      habits.tests++;
    } else {
      habits.barges++;
    }
  }

  /// Record one action a player took in their last game, for the
  /// Samesies to replay. Keeps the last 20 actions per player.
  void recordPlayerAction(String playerId, String action) {
    final actions = _playerActions.putIfAbsent(playerId, () => []);
    actions.add(action);
    while (actions.length > 20) {
      actions.removeAt(0);
    }
  }

  /// The actions a Samesies replays for [playerId]: what that player
  /// did in their last game.
  List<String> samesiesReplay(String playerId) =>
      List.unmodifiable(_playerActions[playerId] ?? const []);

  /// Assemble the nightmare for [playerId] (§3.4): 2-3 traits drawn
  /// from the shared 8-trait pool, seeded by the player's identity.
  /// The `habit` trait is drawn only when the match has recorded at
  /// least 10 moves for the player.
  Nightmare assembleNightmare(String playerId) {
    final seed = _identitySeed(playerId);
    final rng = Random(seed);
    final habits =
        _habits[playerId]?.snapshot(playerId) ??
        PlayerHabits(
          playerId: playerId,
          moves: 0,
          leftTurns: 0,
          rightTurns: 0,
          runs: 0,
          walks: 0,
          tests: 0,
          barges: 0,
        );
    final pool = NightmareTrait.values.toList(growable: true);
    if (habits.moves < 10) pool.remove(NightmareTrait.habit);
    pool.shuffle(rng);
    final count = 2 + rng.nextInt(2);
    return Nightmare(
      playerId: playerId,
      traits: pool.take(count).toList(growable: false),
      seed: seed,
      habits: habits,
    );
  }

  /// A deterministic seed from a player's stable identity (their Halo
  /// / account id), never the match seed. FNV-1a over the code units:
  /// [String.hashCode] is not stable across runs, so the engine does
  /// not use it.
  static int _identitySeed(String playerId) {
    var hash = 0x811c9dc5;
    for (final unit in playerId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }

  /// Resolve an Usher grab: the player either stood still and broke
  /// free — stunning the Usher for one hidden-timer cycle of its room
  /// (RULED, Kiro Dec 1) — or is deposited in the grab's destination.
  ///
  /// Throws [ArgumentError] when [creatureId] is not an Usher, and
  /// [StateError] when no grab is pending for it.
  GrabResolution resolveUsherGrab(
    String creatureId,
    String playerId, {
    required bool stoodStill,
  }) {
    final usher = _creatures[creatureId];
    if (usher == null || usher.kind != CreatureKind.usher) {
      throw ArgumentError.value(
        creatureId,
        'creatureId',
        'not an Usher',
      );
    }
    final destination = _pendingGrabs[creatureId];
    if (destination == null) {
      throw StateError('no Usher grab pending for $creatureId');
    }
    _pendingGrabs.remove(creatureId);
    if (stoodStill) {
      _usherStunEndsAt[creatureId] =
          rooms.elapsed + rooms.timerRemaining(usher.position);
      _usherDormantUntil.remove(creatureId);
      usher.state = CreatureState.stunned;
      return const GrabResolution(
        brokeFree: true,
        destination: null,
        stunned: true,
      );
    }
    return GrabResolution(
      brokeFree: false,
      destination: destination,
      stunned: false,
    );
  }

  /// Surviving the nightmare room spits the player out closer to the
  /// core (ruled): a random room 1 shell deeper than where they
  /// entered.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  Vec3 surviveNightmareRoom(String playerId, Vec3 entryPosition) {
    _requireRoom(entryPosition);
    final entry = maze.roomAt(entryPosition)!;
    final targetShell = entry.shell + 1 > 6 ? 6 : entry.shell + 1;
    final pool = _roomsInShells(targetShell, targetShell)
        .where((p) => p != entryPosition)
        .toList(growable: false);
    if (pool.isEmpty) return entryPosition;
    return pool[_random.nextInt(pool.length)];
  }

  bool _usherUnavailable(String usherId) {
    final dormantUntil = _usherDormantUntil[usherId];
    if (dormantUntil != null) {
      if (rooms.elapsed < dormantUntil) return true;
      _usherDormantUntil.remove(usherId);
      final usher = _creatures[usherId];
      if (usher != null && usher.state == CreatureState.dormant) {
        usher.state = CreatureState.idle;
      }
    }
    final stunEnds = _usherStunEndsAt[usherId];
    if (stunEnds != null) {
      if (rooms.elapsed < stunEnds) return true;
      _usherStunEndsAt.remove(usherId);
      final usher = _creatures[usherId];
      if (usher != null && usher.state == CreatureState.stunned) {
        usher.state = CreatureState.idle;
      }
    }
    return false;
  }

  /// True while the Usher with [id] is stunned from a broken grab.
  bool usherStunned(String id) {
    final stunEnds = _usherStunEndsAt[id];
    return stunEnds != null && rooms.elapsed < stunEnds;
  }

  /// True while the Usher with [id] is dormant after a deposit.
  bool usherDormant(String id) {
    final dormantUntil = _usherDormantUntil[id];
    return dormantUntil != null && rooms.elapsed < dormantUntil;
  }

  /// A random room 1-[minDeeper] to [maxDeeper] shells deeper than
  /// [shell] (deeper = larger shell number; clamped at shell 6).
  Vec3 _randomDeeperRoom(int shell, int minDeeper, int maxDeeper) {
    final deeper = minDeeper + _random.nextInt(maxDeeper - minDeeper + 1);
    final targetShell = shell + deeper > 6 ? 6 : shell + deeper;
    final pool = _roomsInShells(targetShell, targetShell);
    if (pool.isEmpty) return _nightmareRoom;
    return pool[_random.nextInt(pool.length)];
  }

  /// A room adjacent to the Undertaker's room, for the Pallbearer's
  /// deposit. Falls back to the Undertaker's room itself when it has
  /// no neighbouring rooms (it always has at least one door in
  /// practice — the maze is connected).
  Vec3 _roomAdjacentToUndertaker() {
    final undertaker = _creatures.values
        .where((c) => c.kind == CreatureKind.undertaker)
        .firstOrNull;
    if (undertaker == null) return _nightmareRoom;
    final room = maze.roomAt(undertaker.position);
    if (room == null) return undertaker.position;
    final neighbours = <Vec3>[];
    for (final direction in room.doors) {
      final next = undertaker.position + direction.offset;
      if (maze.roomAt(next) != null) neighbours.add(next);
    }
    if (neighbours.isEmpty) return undertaker.position;
    return neighbours[_random.nextInt(neighbours.length)];
  }

  Vec3? _nearestHazardRoom(Vec3 from) {
    Vec3? best;
    var bestDistance = 1 << 30;
    for (final room in maze.rooms.where((r) => r.isHazard)) {
      final distance = _bfsDistance(from, room.position);
      final ranked = distance ?? 1000000 + room.position.manhattanDistanceTo(from);
      if (ranked < bestDistance) {
        best = room.position;
        bestDistance = ranked;
      }
    }
    return best;
  }

  void _spawnNightmareFor(String playerId) {
    final id = 'nightmare-$playerId';
    if (_creatures.containsKey(id)) return;
    final creature = _spawn(CreatureKind.nightmare, _nightmareRoom, id: id);
    creature.state = CreatureState.hunting;
  }

  void _mark(String playerId, String sourceCreatureId) {
    _marks.add(
      PlayerMark(
        playerId: playerId,
        sourceCreatureId: sourceCreatureId,
        markedAt: rooms.elapsed,
      ),
    );
  }

  // ------------------------------------------------------------------
  // Mimic family behaviours
  // ------------------------------------------------------------------

  /// The Extra bursts into its true form to strike (spec §3.1.1).
  /// Returns true when the Extra was disguised and is now revealed.
  bool burstReveal(String extraId) {
    final creature = _creatures[extraId];
    if (creature == null || creature.kind != CreatureKind.extra) {
      throw ArgumentError.value(extraId, 'extraId', 'not an Extra');
    }
    if (_extraRevealed.contains(extraId)) return false;
    _extraRevealed.add(extraId);
    creature.state = CreatureState.hunting;
    return true;
  }

  /// Roll an Extra's misdirection for a player: away from anything
  /// useful, or toward enemies and traps (RULED, Kiro Nov 30).
  Misdirection misdirect(String extraId) {
    final creature = _creatures[extraId];
    if (creature == null || creature.kind != CreatureKind.extra) {
      throw ArgumentError.value(extraId, 'extraId', 'not an Extra');
    }
    return _random.nextBool()
        ? Misdirection.awayFromUseful
        : Misdirection.towardDanger;
  }

  /// The panic an Extra induces in [playerId]: randomly shooting at
  /// things and running away. The panic signature is player-dependent
  /// (RULED, Kiro Nov 30) — derived from the player's identity seed,
  /// so the same player panics the same way.
  PanicStyle panicFor(String playerId) {
    final seed = _identitySeed(playerId);
    return PanicStyle.values[seed % PanicStyle.values.length];
  }

  /// Whether a companion senses a mimic: a stat check on the
  /// companion's senses, not automatic (RULED, Kiro Nov 30 ~22:56).
  /// The engine rolls the check; [companionSense] is the companion's
  /// sense stat (0-100) and [difficulty] the check's difficulty
  /// (default 50). Returns true when the companion senses the
  /// wrongness.
  bool companionSensesMimic({
    required int companionSense,
    int difficulty = 50,
  }) {
    if (companionSense < 0 || companionSense > 100) {
      throw ArgumentError.value(
        companionSense,
        'companionSense',
        'must be within 0-100',
      );
    }
    if (difficulty < 0 || difficulty > 100) {
      throw ArgumentError.value(
        difficulty,
        'difficulty',
        'must be within 0-100',
      );
    }
    return _random.nextInt(100) < companionSense - difficulty + 50;
  }

  /// Mark the Mannequin with [id] as observed (frozen) or unobserved
  /// (free to move). Mannequins move only when unobserved.
  void observeMannequin(String id, bool observed) {
    final creature = _creatures[id];
    if (creature == null || creature.kind != CreatureKind.mannequin) {
      throw ArgumentError.value(id, 'id', 'not a Mannequin');
    }
    _mannequinObserved[id] = observed;
    if (observed) creature.state = CreatureState.idle;
  }

  /// Change a Changeling's form now (it also changes form whenever
  /// its room's hidden timer expires). Returns the new form.
  String changeChangelingForm(String id) {
    final creature = _creatures[id];
    if (creature == null || creature.kind != CreatureKind.changeling) {
      throw ArgumentError.value(id, 'id', 'not a Changeling');
    }
    final form = _rollChangelingForm();
    _changelingForms[id] = form;
    return form;
  }

  /// Attempt the Double's Usher swap (spec §3.1.1, form 3): the
  /// Double brings in the Usher to take a real player away and swaps
  /// places with them. The session decides whether the swap succeeds
  /// (the players' spotting is the session's business); this method
  /// resolves the outcome.
  ///
  /// On success the Double is in the group and the player is gone
  /// deeper (1-2 shells). On failure the players spot it, it takes
  /// 10 damage (UNRULED tuning) and runs, and the fight picks back up
  /// as the player who did the most damage (form 4).
  DoubleSwapResult attemptDoubleSwap(
    String doubleId,
    String playerId, {
    required bool swapSucceeds,
  }) {
    final state = _doubles[doubleId];
    final creature = _creatures[doubleId];
    if (state == null || creature == null) {
      throw ArgumentError.value(doubleId, 'doubleId', 'not a Double');
    }
    if (swapSucceeds) {
      state.formOverride = 'player (swapped in)';
      final shell = maze.roomAt(creature.position)?.shell ?? 5;
      final destination = _randomDeeperRoom(shell, 1, 2);
      return DoubleSwapResult(
        swapped: true,
        destination: destination,
        damageTaken: 0,
      );
    }
    const damage = 10;
    state.cumulativeDamage += damage;
    state.damageByPlayer[playerId] =
        (state.damageByPlayer[playerId] ?? 0) + damage;
    final top = state.topDamagePlayerId;
    state.formOverride = top == null ? 'player (unknown)' : 'player:$top';
    return const DoubleSwapResult(
      swapped: false,
      destination: null,
      damageTaken: damage,
    );
  }

  // ------------------------------------------------------------------
  // Bosses
  // ------------------------------------------------------------------

  /// Note that a graft was stolen: theft alerts ALL bosses (ruled) —
  /// lurking begins at 60% of match length instead of 80% (UNRULED
  /// tuning). The session calls this when the graft engine records a
  /// theft; see [frenzyBoss] for the boss whose graft was stolen.
  void noteGraftTheft() {
    _theftAlerted = true;
  }

  /// The boss whose graft was stolen abandons everything and hunts
  /// the thief (§3.6.1): set [bossCreatureId] frenzied, hunting
  /// [thiefId].
  void frenzyBoss(String bossCreatureId, String thiefId) {
    final boss = bossByCreatureId(bossCreatureId);
    if (boss == null) {
      throw ArgumentError.value(
        bossCreatureId,
        'bossCreatureId',
        'not a boss',
      );
    }
    boss.state = BossState.frenzied;
    final creature = _creatures[bossCreatureId];
    if (creature != null) creature.state = CreatureState.frenzied;
    _frenziedBossThief[bossCreatureId] = thiefId;
  }

  /// The thief escaped with a stolen graft: the boss targets
  /// EVERYBODY, spamming minions until all players are dead or
  /// escaped (§3.6.1). Effects are permanent for the rest of the
  /// match.
  void noteEscapeWithGraft(String bossCreatureId) {
    final boss = bossByCreatureId(bossCreatureId);
    if (boss == null) {
      throw ArgumentError.value(
        bossCreatureId,
        'bossCreatureId',
        'not a boss',
      );
    }
    boss.state = BossState.frenzied;
    final creature = _creatures[bossCreatureId];
    if (creature != null) creature.state = CreatureState.frenzied;
    _escapeFrenzyBossId = bossCreatureId;
    _bossTargetsEveryone = true;
    _frenziedBossThief.remove(bossCreatureId);
  }

  /// A boss uses its unique ability (§3.5). Timed effects (Unmap,
  /// Seal, Bloom, Survey) run for one hidden-timer cycle of the
  /// relevant room (UNRULED first-pass tuning: the cycle is the
  /// target room's current timer).
  ///
  /// Throws [ArgumentError] when [bossCreatureId] is not a live boss.
  BossAbilityUse useUniqueAbility(
    String bossCreatureId, {
    String? targetPlayerId,
    String? counter,
  }) {
    final boss = bossByCreatureId(bossCreatureId);
    if (boss == null || boss.state == BossState.dead) {
      throw ArgumentError.value(
        bossCreatureId,
        'bossCreatureId',
        'not a live boss',
      );
    }
    switch (boss.ability) {
      case BossAbility.prune:
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          targetPlayerId: targetPlayerId,
          description:
              'Prune: severs one of ${targetPlayerId ?? 'the player'}\'s '
              'carried items (not keycards) and plants it in the room '
              'as bait. The caller picks the item.',
        );
      case BossAbility.unmap:
        final until = rooms.elapsed +
            rooms.timerRemaining(
              _playerPositions[targetPlayerId] ?? boss.roomPosition,
            );
        if (targetPlayerId != null) _unmappedUntil[targetPlayerId] = until;
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          targetPlayerId: targetPlayerId,
          description:
              'Unmap: ${targetPlayerId ?? 'the player'}\'s learned marks '
              'go dark for one hidden-timer cycle.',
          expiresAt: until,
        );
      case BossAbility.wake:
        // Wakes every Passenger in the maze at once: they move on the
        // next tick (see [tick]).
        _passengersWoken = true;
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          description: 'Wake: every Passenger in the maze wakes and moves.',
        );
      case BossAbility.birth:
        final minions = <Creature>[];
        for (var i = 0; i < 2; i++) {
          final minion = _spawnMinion(boss);
          if (minion != null) {
            boss.minionIds.add(minion.id);
            minions.add(minion);
          }
        }
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          description: 'Birth: spawns 2 minions at once.',
          minionsSpawned: minions,
        );
      case BossAbility.catalogue:
        final stolen = counter ?? 'specimen-counter';
        if (targetPlayerId != null) {
          _cataloguedCounters
              .putIfAbsent(targetPlayerId, () => [])
              .add(stolen);
        }
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          targetPlayerId: targetPlayerId,
          description:
              'Catalogue: steals ${targetPlayerId ?? 'the player'}\'s '
              'learned counter "$stolen" for the match.',
          counterStolen: stolen,
        );
      case BossAbility.seal:
        final until =
            rooms.elapsed + rooms.timerRemaining(boss.roomPosition);
        _sealedUntil[boss.roomPosition] = until;
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          description:
              'Seal: locks every door of the boss room for one '
              'hidden-timer cycle — the room becomes a cell.',
          expiresAt: until,
        );
      case BossAbility.bloom:
        final until =
            rooms.elapsed + rooms.timerRemaining(boss.roomPosition);
        _bloomUntil[boss.roomPosition] = until;
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          description:
              'Bloom: the room itself grows — every door in the room '
              'becomes a Threshold for one hidden-timer cycle.',
          expiresAt: until,
        );
      case BossAbility.survey:
        final until = rooms.elapsed +
            rooms.timerRemaining(
              _playerPositions[targetPlayerId] ?? boss.roomPosition,
            );
        _surveyedPlayer = targetPlayerId;
        _surveyExpiresAt = until;
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          targetPlayerId: targetPlayerId,
          description:
              'Survey: reveals ${targetPlayerId ?? 'the player'}\'s '
              'position to every hunter for one hidden-timer cycle.',
          expiresAt: until,
        );
      case BossAbility.trapMastery:
        // The Trap Master's abilities are passive — re-arm and place
        // run on tick. Using it now forces one immediate sweep.
        _tickTrapMaster();
        return BossAbilityUse(
          bossCreatureId: bossCreatureId,
          ability: boss.ability,
          description:
              'Trap Mastery: re-arms a spent hazard and places a new '
              'trap where players frequent.',
        );
    }
  }

  /// Counters Catalogue has stolen from [playerId].
  List<String> cataloguedCountersFor(String playerId) =>
      List.unmodifiable(_cataloguedCounters[playerId] ?? const []);

  /// Begin a heart hold: the Congregations wake and hunt, growing
  /// stronger the longer the hold lasts.
  void beginHeartHold() {
    _heartHoldStartedAt = rooms.elapsed;
    for (final creature in _creatures.values) {
      if (creature.kind == CreatureKind.congregation) {
        creature.state = CreatureState.hunting;
      }
    }
  }

  /// True while a heart hold is running.
  bool get heartHoldActive => _heartHoldStartedAt != null;

  // ------------------------------------------------------------------
  // Damage and kills
  // ------------------------------------------------------------------

  /// Deal [amount] damage to the creature with [id]. For the Double
  /// this drives the stage machine (fresh bar per stage, each
  /// successive bar smaller); [dealerId] tracks the top-damage
  /// player. Damage never removes a creature: at 0 HP the creature
  /// stays until the session calls [recordKill]. Returns the result,
  /// including the Double's stage after the damage.
  ///
  /// Throws [ArgumentError] when there is no such creature or when
  /// [amount] is negative.
  DamageResult damageCreature(
    String id,
    int amount, {
    String? dealerId,
  }) {
    final creature = _creatures[id];
    if (creature == null) {
      throw ArgumentError.value(id, 'id', 'no such creature');
    }
    if (amount < 0) {
      throw ArgumentError.value(amount, 'amount', 'must not be negative');
    }
    final doubleState = _doubles[id];
    if (doubleState != null) {
      final beforeStage = doubleState.stage;
      doubleState.cumulativeDamage += amount;
      if (dealerId != null) {
        doubleState.damageByPlayer[dealerId] =
            (doubleState.damageByPlayer[dealerId] ?? 0) + amount;
      }
      final died = doubleState.cumulativeDamage >= doubleState.baseHp;
      if (died) creature.hp = 0;
      final snapshot = doubleState.snapshot();
      return DamageResult(
        creatureId: id,
        hpRemaining: snapshot.stageHp,
        died: died,
        doubleStage: snapshot,
        doubleStageChanged: snapshot.stage != beforeStage,
      );
    }
    creature.hp = creature.hp - amount < 0 ? 0 : creature.hp - amount;
    return DamageResult(
      creatureId: id,
      hpRemaining: creature.hp,
      died: creature.hp <= 0,
    );
  }

  /// Record the kill of the creature with [id] by [killerId]: remove
  /// the creature, mark its boss dead when it was one (lifting the
  /// portal-gem guard when the Trap Master falls), and emit the XP
  /// event ([XpEventKind.creatureKilled], [XpEventKind.companionKilled]
  /// when [companionKill] is true, [XpEventKind.bossKilled] for a
  /// boss). Returns the event and, for a rare boss, the relic dropped.
  ///
  /// Graft state on a boss kill (inert / charged) is the graft
  /// engine's business — see `GraftEngine.resolveBossKill`.
  ///
  /// Throws [ArgumentError] when there is no such creature.
  KillResult recordKill(
    String id, {
    required String killerId,
    bool companionKill = false,
  }) {
    final creature = _creatures.remove(id);
    if (creature == null) {
      throw ArgumentError.value(id, 'id', 'no such creature');
    }
    _doubles.remove(id);
    _extraMimickedPlayer.remove(id);
    _extraRevealed.remove(id);
    _mannequinObserved.remove(id);
    _changelingForms.remove(id);
    _doppelgangerPacks.remove(id);
    _doppelgangerTargets.remove(id);
    _samesiesPlayer.remove(id);
    final boss = bossByCreatureId(id);
    Relic? relic;
    XpEventKind kind;
    String? detail = id;
    if (boss != null) {
      boss.state = BossState.dead;
      creature.state = CreatureState.idle;
      kind = XpEventKind.bossKilled;
      if (boss == _rareBoss) relic = boss.relicDrop;
      if (relic != null) detail = '$id relic:${relic.name}';
    } else if (companionKill) {
      kind = XpEventKind.companionKilled;
    } else {
      kind = XpEventKind.creatureKilled;
    }
    final event = XpEvent(
      kind: kind,
      playerId: killerId,
      at: rooms.elapsed,
      detail: detail,
    );
    _xpEvents.add(event);
    return KillResult(event: event, relic: relic);
  }

  // ------------------------------------------------------------------
  // Graft smell
  // ------------------------------------------------------------------

  /// Report that [playerId] carries a graft: what it draws
  /// ([GraftSmell.attractedKind] — Extra for Sight, Threshold for
  /// Movement) and whether it draws hunters first
  /// ([GraftSmell.drawsHunters] — Resistance). The session translates
  /// the graft family to the smell; see `GraftEngine`.
  void noteGraftCarrier(String playerId, GraftSmell smell) {
    _graftCarriers[playerId] = smell;
  }

  /// Report that [playerId] no longer carries a graft (it faded on
  /// leaving, or was lost).
  void clearGraftCarrier(String playerId) {
    _graftCarriers.remove(playerId);
  }

  void _requireRoom(Vec3 position) {
    if (maze.roomAt(position) == null) {
      throw ArgumentError.value(
        position,
        'position',
        'no room at this position',
      );
    }
  }
}
