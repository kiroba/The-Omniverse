import 'dart:math';

import 'difficulty.dart';
import 'maze.dart';
import 'room_engine.dart';
import 'vec3.dart';

/// What a hazard room contains. Assigned at generation from the room's
/// hazard flag; a hazard room has exactly one kind, rolled fresh every
/// run (the same fresh-random rule as the maze itself).
///
/// The kind is NOT shown to the player — it is read from the room's
/// architecture: spike pits in the floor, a glint across a doorway, a
/// door that sits wrong in its frame. This is the room-testing skill:
/// the player probes before committing.
enum HazardKind {
  /// Floor spikes. Trigger: stepping in (pressure).
  spikes,

  /// A beam across a doorway or the room. Trigger: crossing it
  /// (motion).
  laser,

  /// A door that is not a door: entering it hurts, and the room does
  /// not change. Trigger: using it (pressure, disguised as a door).
  falseDoor,

  /// The room closes in: floor rises, walls lean. Trigger: lingering
  /// — staying in the room while its hidden timer beats. The tell is
  /// the architecture visibly closing. UNRULED proposal (Kiro,
  /// Nov 30: more variations).
  crush,

  /// A cloud of spores hanging in the room. Trigger: breathing
  /// (electrochemical). Damage over time while inside, not one hit.
  /// UNRULED proposal.
  sporeCloud,

  /// Root snare under the floor: holds the player in place until cut
  /// free (pruning tool) or the room's timer expires. No damage — the
  /// danger is being held while something else arrives. UNRULED
  /// proposal.
  snare,

  /// A pool of digestive fluid on the floor. Trigger: stepping in
  /// (pressure). Damage plus slowed movement while inside. UNRULED
  /// proposal.
  digestivePool,
}

/// How a hazard (or a placed trap) notices the player.
///
/// Borrowed from the Cube (1997) sensor variety, remixed: the sensor
/// is the thing a careful player learns to read.
enum TrapSensor {
  /// Fires on movement through the room.
  motion,

  /// Fires on weight / stepping in.
  pressure,

  /// Fires on the player's own signals — heartbeat, breath, the
  /// Halo's glow. The hardest to read, the hardest to fool.
  electrochemical,

  /// Fires on noise: running, a trap firing nearby, a companion's
  /// cry. UNRULED proposal (Kiro, Nov 30: more variations).
  sound,

  /// Fires on body heat — or the Halo's glow. Light makes it
  /// readier. UNRULED proposal.
  heat,

  /// Fires on smell: remedy sap on the player, a graft's scent, bait
  /// carried openly. The 9x9 smells what you carry. UNRULED proposal.
  scent,
}

/// What is behind a false door.
///
/// Behind a false door is a wall — the player falls into a trap, or
/// is crushed, or is cut in half. Like the movie. Which of the three
/// a given false door carries is rolled per door at generation
/// (RULED, Kiro Dec 1), so no door is predictable.
enum FalseDoorOutcome {
  /// The player falls into a trap behind the wall.
  fallIn,

  /// The wall crushes the player.
  crush,

  /// The wall cuts the player in half.
  cutInHalf,
}

/// What a player-placed trap does. A kit's kind is rolled when the kit
/// is found, like its sensor. UNRULED proposals (Kiro, Nov 30: more
/// trap variations).
enum TrapKind {
  /// The classic: damage on trigger, flat table by sensor (§3.5).
  spike,

  /// No damage — holds the creature or player in place until cut free
  /// or the room's timer expires.
  snare,

  /// No damage — draws creatures into the room. Herders come cleanly;
  /// hunters come to investigate (and pause 2-3 seconds on arrival,
  /// like bait).
  lure,
}

/// Who walks into a hazard.
///
/// Hazards fire on creatures too: herders and hunters trip them the
/// same way players do. Bosses do not.
enum HazardEntrant {
  /// A player entering the room.
  player,

  /// A herder creature. Herders trip hazards like players.
  herder,

  /// A hunter creature. Hunters trip hazards like players.
  hunter,

  /// A boss creature. Bosses never trip hazards.
  boss,
}

/// One hazard firing: what fired, where, how hard.
class HazardHit {
  const HazardHit({
    required this.position,
    required this.kind,
    required this.sensor,
    required this.damage,
    required this.entrant,
    this.falseDoorOutcome,
    this.held = false,
  });

  /// Grid position of the room that fired.
  final Vec3 position;

  /// The kind that fired.
  final HazardKind kind;

  /// The sensor that fired it.
  final TrapSensor sensor;

  /// Damage in HP, out of 100 — already scaled by the run's
  /// difficulty band.
  final int damage;

  /// Who tripped it.
  final HazardEntrant entrant;

  /// Which of the three false-door outcomes fired. Set only when
  /// [kind] is [HazardKind.falseDoor]; null otherwise.
  final FalseDoorOutcome? falseDoorOutcome;

  /// True when the hit holds the entrant in place (a snare). The
  /// hold itself is the session's business: cut free with a pruning
  /// tool, or wait out the room's hidden timer. The engine does not
  /// track held entrants.
  final bool held;

  @override
  bool operator ==(Object other) =>
      other is HazardHit &&
      other.position == position &&
      other.kind == kind &&
      other.sensor == sensor &&
      other.damage == damage &&
      other.entrant == entrant &&
      other.falseDoorOutcome == falseDoorOutcome &&
      other.held == held;

  @override
  int get hashCode => Object.hash(
    position,
    kind,
    sensor,
    damage,
    entrant,
    falseDoorOutcome,
    held,
  );

  @override
  String toString() =>
      'HazardHit($position $kind, $damage HP, $entrant'
      '${falseDoorOutcome == null ? '' : ', $falseDoorOutcome'}'
      '${held ? ', held' : ''})';
}

/// A player-placed trap: one kit, one trap.
class PlacedTrap {
  const PlacedTrap({
    required this.position,
    required this.sensor,
    required this.kind,
    required this.owner,
  });

  /// The room it sits in.
  final Vec3 position;

  /// The sensor the kit was built with.
  final TrapSensor sensor;

  /// The kind the kit was built with.
  final TrapKind kind;

  /// Player id; traps do not hurt their owner.
  final String owner;

  @override
  bool operator ==(Object other) =>
      other is PlacedTrap &&
      other.position == position &&
      other.sensor == sensor &&
      other.kind == kind &&
      other.owner == owner;

  @override
  int get hashCode => Object.hash(position, sensor, kind, owner);

  @override
  String toString() => 'PlacedTrap($position $kind, $sensor, $owner)';
}

/// One placed trap firing: what fired, where, how hard.
class PlacedTrapHit {
  const PlacedTrapHit({
    required this.position,
    required this.kind,
    required this.sensor,
    required this.damage,
    required this.entrant,
    this.held = false,
  });

  /// Grid position of the room that fired.
  final Vec3 position;

  /// The kind that fired.
  final TrapKind kind;

  /// The sensor that fired it.
  final TrapSensor sensor;

  /// Damage in HP, out of 100. Flat table by sensor — placed-trap
  /// damage does not scale with the difficulty band.
  final int damage;

  /// Who tripped it.
  final HazardEntrant entrant;

  /// True when the hit holds the entrant in place (a snare trap).
  final bool held;

  @override
  bool operator ==(Object other) =>
      other is PlacedTrapHit &&
      other.position == position &&
      other.kind == kind &&
      other.sensor == sensor &&
      other.damage == damage &&
      other.entrant == entrant &&
      other.held == held;

  @override
  int get hashCode =>
      Object.hash(position, kind, sensor, damage, entrant, held);

  @override
  String toString() =>
      'PlacedTrapHit($position $kind, $damage HP, $entrant'
      '${held ? ', held' : ''})';
}

/// Runtime state of one room's hazard side: its kind, its sensor, and
/// whether it is live.
///
/// Snapshots are immutable: [HazardEngine.hazardState] returns a fresh
/// snapshot, so a [HazardState] never changes under the caller.
class HazardState {
  const HazardState({
    required this.position,
    required this.kind,
    required this.sensor,
    required this.armed,
    required this.falseDoorOutcome,
    required this.placedTrap,
  });

  /// Grid position of the room this state describes.
  final Vec3 position;

  /// The hazard kind of the room, or null when the room holds no
  /// room hazard.
  final HazardKind? kind;

  /// The sensor of the room's hazard, or null when the room holds no
  /// room hazard.
  final TrapSensor? sensor;

  /// True while the room's hazard is live: a hazard room whose trap
  /// has not fired (or has been re-armed). A spent hazard reports
  /// false; the room stays a hazard room, but is inert until the Trap
  /// Master re-arms it.
  final bool armed;

  /// Which false-door outcome this room carries, or null when the
  /// room's hazard is not a false door.
  final FalseDoorOutcome? falseDoorOutcome;

  /// The placed trap sitting in this room, or null when there is
  /// none.
  final PlacedTrap? placedTrap;
}

/// The hazard engine: arming / trigger / damage mechanics on top of the
/// room engine, for one 9x9 match.
///
/// Built from a [Maze] (slice 1) and the match's [RoomEngine]. It never
/// touches the maze itself: positions, doors, and connections are fixed
/// for the match. It is independent of [RoomEngine] the way
/// [KeycardEngine] is: a match runs one of each, and the hazard engine
/// asks the room engine whether a room is hazard-armed rather than
/// re-implementing arming.
///
/// Arming, read carefully: [RoomEngine] tracks arming but exposes no
/// disarm, so the hazard engine keeps its own fired/spent state
/// ([_fired], [_spent]) and consults [RoomEngine.isHazardArmed] for the
/// arming side. A hazard is live while the room engine says armed and
/// this engine has not spent it. Nothing here re-arms on its own.
///
/// Ruled:
/// - Damage: spikes 15 HP, laser 20 HP, false door 25 HP (Kiro,
///   Nov 30), scaled by difficulty band — Novice x1, Adept x1.25,
///   Master x1.5, Ultimate x2 (Kiro, Dec 1).
/// - Hazards are SINGLE-USE: a fired hazard is spent for the match.
///   Hazards are NOT rearmed by themselves (Kiro, Dec 1) — only the
///   Trap Master re-arms them. [rearm] is the entry point the creature
///   engine will call; nothing in this engine calls it, and no timer
///   expiry re-arms anything.
/// - False doors: behind one is a wall — the player falls into a trap,
///   or is crushed, or is cut in half (Kiro, Dec 1). Which of the
///   three a given false door carries is rolled per door at generation.
/// - Hazards fire on creatures too: herders and hunters trip them the
///   same way players do. Bosses do not. (Table row UNRULED in the
///   spec; implemented as written.)
/// - Trap kits are gear: one kit = one trap; the trap travels with its
///   room; liftable if unused.
///
/// First-pass tuning (UNRULED — the spec's proposed values, flagged):
/// - The four new hazard kinds (crush, spore cloud, snare, digestive
///   pool) and the three new sensors (sound, heat, scent).
/// - Damage for the new kinds, by the placed-trap sensor table:
///   crush (motion) 20, spore cloud (electrochemical) 25, snare 0
///   (holds, no damage), digestive pool (pressure) 15.
/// - The electrochemical sensor is reserved for veteran-band hazards
///   (shell 5-6) and boss-room traps; it never appears in beginner
///   rooms. So spore cloud only rolls in veteran rooms.
/// - Placed-trap kinds (spike / snare / lure) and the sensor-to-damage
///   table: motion 20, pressure 15, electrochemical 25, sound 15,
///   heat 20, scent 25 — flat, no band scaling.
/// - One armed placed trap per room; anyone may lift an armed trap.
/// - A placed trap digests after 10 minutes of match time if never
///   triggered.
/// - Probe success: always succeeds when the player has already
///   learned that sensor's tell from a tablet; otherwise a coin flip
///   weighted by shell depth — 50% at shell 1, minus 5 points per
///   shell deeper (25% at shell 6).
/// - Damage rounding: (base x multiplier) rounded to the nearest whole
///   HP, halves away from zero (Dart's [double.round]).
class HazardEngine {
  /// Build the engine for [maze] and the match's room engine [rooms]:
  /// roll a fresh hazard kind for every hazard room and a fresh
  /// false-door outcome for every false-door room.
  ///
  /// [random] is a test seam only: omit it and kinds roll fresh
  /// random, as ruled.
  HazardEngine({
    required this.maze,
    required this.rooms,
    Random? random,
  }) : _random = random ?? Random() {
    for (final room in maze.rooms) {
      if (!room.isHazard) continue;
      final kind = _rollKind(room.shell);
      _kinds[room.position] = kind;
      if (kind == HazardKind.falseDoor) {
        _falseDoorOutcomes[room.position] =
            FalseDoorOutcome
                .values[_random.nextInt(FalseDoorOutcome.values.length)];
      }
    }
  }

  /// The maze this engine runs.
  final Maze maze;

  /// The match's room engine, consulted for hazard arming.
  final RoomEngine rooms;

  final Random _random;
  final Map<Vec3, HazardKind> _kinds = {};
  final Map<Vec3, FalseDoorOutcome> _falseDoorOutcomes = {};
  final Set<Vec3> _fired = {};
  final Set<Vec3> _spent = {};
  final Map<Vec3, PlacedTrap> _traps = {};
  final Map<Vec3, Duration> _trapPlacedAt = {};
  final List<HazardHit> _hits = [];

  /// The difficulty-band damage multiplier for [band]: Novice x1,
  /// Adept x1.25, Master x1.5, Ultimate x2 (RULED, Kiro Dec 1).
  ///
  /// This is NOT [DifficultyBand.hazardMultiplier] (1.0 / 1.25 / 1.5 /
  /// 1.75) — that scales how trap-dense the maze is, not how hard
  /// traps hit.
  static double damageMultiplierFor(DifficultyBand band) {
    switch (band) {
      case DifficultyBand.novice:
        return 1.0;
      case DifficultyBand.adept:
        return 1.25;
      case DifficultyBand.master:
        return 1.5;
      case DifficultyBand.ultimate:
        return 2.0;
    }
  }

  /// The sensor a hazard of [kind] fires on. Fixed per kind (spec
  /// §3.2).
  static TrapSensor sensorForKind(HazardKind kind) {
    switch (kind) {
      case HazardKind.spikes:
        return TrapSensor.pressure;
      case HazardKind.laser:
        return TrapSensor.motion;
      case HazardKind.falseDoor:
        return TrapSensor.pressure;
      case HazardKind.crush:
        return TrapSensor.motion;
      case HazardKind.sporeCloud:
        return TrapSensor.electrochemical;
      case HazardKind.snare:
        return TrapSensor.pressure;
      case HazardKind.digestivePool:
        return TrapSensor.pressure;
    }
  }

  /// Base (Novice-band) damage of a hazard of [kind], in HP.
  ///
  /// RULED (Kiro, Nov 30): spikes 15, laser 20, false door 25. The
  /// new kinds are UNRULED first-pass tuning, taken from the
  /// placed-trap sensor table: crush (motion) 20, spore cloud
  /// (electrochemical) 25, snare 0 (holds, no damage), digestive pool
  /// (pressure) 15.
  static int baseDamageForKind(HazardKind kind) {
    switch (kind) {
      case HazardKind.spikes:
        return 15;
      case HazardKind.laser:
        return 20;
      case HazardKind.falseDoor:
        return 25;
      case HazardKind.crush:
        return 20;
      case HazardKind.sporeCloud:
        return 25;
      case HazardKind.snare:
        return 0;
      case HazardKind.digestivePool:
        return 15;
    }
  }

  /// Damage of a hazard of [kind] at the run's difficulty band: the
  /// base damage scaled by [damageMultiplierFor], rounded to the
  /// nearest whole HP.
  int damageForKind(HazardKind kind) =>
      (baseDamageForKind(kind) * damageMultiplierFor(maze.band)).round();

  /// Flat damage of a placed trap firing on [sensor], in HP. No band
  /// scaling (spec §3.5 calls this a flat table): motion 20, pressure
  /// 15, electrochemical 25, sound 15, heat 20, scent 25.
  static int sensorDamage(TrapSensor sensor) {
    switch (sensor) {
      case TrapSensor.motion:
        return 20;
      case TrapSensor.pressure:
        return 15;
      case TrapSensor.electrochemical:
        return 25;
      case TrapSensor.sound:
        return 15;
      case TrapSensor.heat:
        return 20;
      case TrapSensor.scent:
        return 25;
    }
  }

  /// Every hazard firing recorded so far, in the order they fired.
  /// Room hazards and failed probes land here; placed-trap firings do
  /// not (they have their own hit type, returned by
  /// [tripPlacedTrap]).
  List<HazardHit> get hits => List.unmodifiable(_hits);

  /// Hazard rooms whose trap is live.
  List<MazeRoom> get armedHazardRooms => maze.rooms
      .where((r) => r.isHazard && isArmed(r.position))
      .toList(growable: false);

  /// Placed traps currently set (digested traps are swept first).
  List<PlacedTrap> get placedTraps {
    _sweepDigested();
    return List.unmodifiable(_traps.values);
  }

  /// The hazard kind of the room at [position], or null when the room
  /// holds no hazard. An empty cell also reports null.
  HazardKind? hazardKind(Vec3 position) => _kinds[position];

  /// The sensor of the room at [position]'s hazard.
  ///
  /// Throws [ArgumentError] when the room holds no hazard.
  TrapSensor sensorOf(Vec3 position) {
    final kind = _kinds[position];
    if (kind == null) {
      throw ArgumentError.value(
        position,
        'position',
        'no hazard in this room',
      );
    }
    return sensorForKind(kind);
  }

  /// Which false-door outcome the room at [position] carries, or null
  /// when the room's hazard is not a false door.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  FalseDoorOutcome? falseDoorOutcomeOf(Vec3 position) {
    _requireRoom(position);
    return _falseDoorOutcomes[position];
  }

  /// True while the hazard in the room at [position] is live: the room
  /// engine says armed and this engine has not spent it. A fired
  /// hazard reports false; the room stays a hazard room, but is inert
  /// until the Trap Master re-arms it.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  bool isArmed(Vec3 position) {
    _requireRoom(position);
    final room = maze.roomAt(position)!;
    return room.isHazard &&
        rooms.isHazardArmed(position) &&
        !_spent.contains(position);
  }

  /// Snapshot of the hazard state of the room at [position], or null
  /// when the cell holds no room.
  HazardState? hazardState(Vec3 position) {
    final room = maze.roomAt(position);
    if (room == null) return null;
    _sweepDigested();
    return HazardState(
      position: position,
      kind: _kinds[position],
      sensor: _kinds[position] == null
          ? null
          : sensorForKind(_kinds[position]!),
      armed: isArmed(position),
      falseDoorOutcome: _falseDoorOutcomes[position],
      placedTrap: _traps[position],
    );
  }

  /// Resolve an entrant entering the room at [position].
  ///
  /// Returns the hit, or null when nothing fired: the room holds no
  /// live hazard, the entrant is a boss (bosses never trip hazards),
  /// or the hazard only fires on lingering (crush — see [linger]).
  /// Firing spends a single-use hazard, except damage-over-time kinds
  /// (spore cloud, digestive pool), whose firing runs until the
  /// entrant leaves — see [leaveRoom]. Damage is reported in the hit;
  /// the caller applies it to the entrant's HP. This engine never owns
  /// health.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  HazardHit? enterRoom(
    Vec3 position, {
    HazardEntrant entrant = HazardEntrant.player,
  }) {
    _requireRoom(position);
    if (entrant == HazardEntrant.boss) return null;
    if (!isArmed(position)) return null;
    final kind = _kinds[position]!;
    // Crush fires on lingering, not on entry.
    if (kind == HazardKind.crush) return null;
    return _fire(position, kind, entrant);
  }

  /// Resolve an entrant lingering in the room at [position] — staying
  /// in the room while its hidden timer beats.
  ///
  /// Crush fires here (and only here). Damage-over-time kinds (spore
  /// cloud, digestive pool) fire one more tick per call while the
  /// entrant stays inside. Entry kinds (spikes, laser, false door,
  /// snare) never fire on lingering: they fire on entry or not at all.
  /// Returns the hit, or null when nothing fired.
  ///
  /// The session calls this when a room's hidden timer expires while
  /// an entrant is inside it ([RoomEngine.elapsedEvents] is the
  /// signal); how often the session ticks a lingering entrant is the
  /// session's choice.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  HazardHit? linger(
    Vec3 position, {
    HazardEntrant entrant = HazardEntrant.player,
  }) {
    _requireRoom(position);
    if (entrant == HazardEntrant.boss) return null;
    if (!isArmed(position)) return null;
    final kind = _kinds[position]!;
    switch (kind) {
      case HazardKind.crush:
      case HazardKind.sporeCloud:
      case HazardKind.digestivePool:
        return _fire(position, kind, entrant);
      case HazardKind.spikes:
      case HazardKind.laser:
      case HazardKind.falseDoor:
      case HazardKind.snare:
        return null;
    }
  }

  /// Report that an entrant left the room at [position].
  ///
  /// Ends a damage-over-time firing: a spore cloud or digestive pool
  /// that fired while the entrant was inside is spent once they leave.
  /// A no-op for hazards that never fired, and for entry kinds (they
  /// spend on firing, not on leaving).
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  void leaveRoom(Vec3 position) {
    _requireRoom(position);
    final kind = _kinds[position];
    if (kind == null) return;
    if (!_fired.contains(position)) return;
    switch (kind) {
      case HazardKind.sporeCloud:
      case HazardKind.digestivePool:
        _spent.add(position);
      case HazardKind.spikes:
      case HazardKind.laser:
      case HazardKind.falseDoor:
      case HazardKind.crush:
      case HazardKind.snare:
        break;
    }
  }

  /// Probe the room at [position] without entering it.
  ///
  /// Returns the sensor when the probe succeeds — the player learns
  /// the sensor's tell without setting anything off, and the hazard
  /// stays armed. Returns null when the probe fails — and a failed
  /// probe fires the hazard and spends it (the hit lands in [hits]).
  /// Null also means the room holds no live hazard (nothing to
  /// learn).
  ///
  /// [learnedTell] is true when the player has already learned that
  /// sensor's tell from a tablet: the probe always succeeds then.
  /// Otherwise the probe is a coin flip weighted by shell depth (see
  /// the class doc). What a probe costs — a bait, a chalk mark, a
  /// companion's nerve — is the caller's business; this engine only
  /// resolves it.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  TrapSensor? probe(Vec3 position, {bool learnedTell = false}) {
    _requireRoom(position);
    if (!isArmed(position)) return null;
    final kind = _kinds[position]!;
    final sensor = sensorForKind(kind);
    if (learnedTell) return sensor;
    final room = maze.roomAt(position)!;
    // UNRULED first-pass tuning: 50% at shell 1, minus 5 points per
    // shell deeper (25% at shell 6).
    final chance = 0.5 - 0.05 * (room.shell - 1);
    if (_random.nextDouble() < chance) return sensor;
    // A failed probe fires the hazard — and spends it outright. No
    // entrant is inside to keep a damage-over-time firing going, so
    // unlike an entry firing there is no leave to wait for.
    _fire(position, kind, HazardEntrant.player);
    _spent.add(position);
    return null;
  }

  /// Re-arm the hazard in the room at [position].
  ///
  /// This is the entry point the creature engine will call when the
  /// Trap Master re-arms a hazard: the ONLY re-arming in the game
  /// (RULED, Kiro Dec 1 — hazards are never rearmed by themselves).
  /// Nothing in this engine calls it, and no timer expiry re-arms
  /// anything. Returns true when a spent hazard was re-armed, false
  /// when the room holds no spent hazard.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  bool rearm(Vec3 position) {
    _requireRoom(position);
    if (!_spent.contains(position)) return false;
    _spent.remove(position);
    _fired.remove(position);
    return true;
  }

  /// Set a placed trap in the room at [position] — the room the
  /// placing player stands in. The trap's sensor and kind are fixed
  /// by the kit (rolled when the kit was found, by the items slice).
  ///
  /// Returns the placed trap, or null when the room already holds an
  /// armed placed trap (one armed placed trap per room — UNRULED
  /// first-pass tuning). A placed trap is attached to the room, not
  /// the cell: rotation is parked today, so rooms do not move; when
  /// rotation un-parks, the trap moves with its room.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  PlacedTrap? placeTrap(
    Vec3 position, {
    required TrapSensor sensor,
    required TrapKind kind,
    required String owner,
  }) {
    _requireRoom(position);
    _sweepDigested();
    if (_traps.containsKey(position)) return null;
    final trap = PlacedTrap(
      position: position,
      sensor: sensor,
      kind: kind,
      owner: owner,
    );
    _traps[position] = trap;
    _trapPlacedAt[position] = rooms.elapsed;
    return trap;
  }

  /// The placed trap sitting in the room at [position], or null when
  /// there is none (or it has digested away).
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  PlacedTrap? placedTrapAt(Vec3 position) {
    _requireRoom(position);
    _sweepDigested();
    return _traps[position];
  }

  /// Lift the armed placed trap in the room at [position] back up —
  /// the kit returns to the lifter's inventory (the caller's job).
  /// A fired trap is spent and cannot be lifted; a digested trap is
  /// already gone.
  ///
  /// Anyone may lift an armed trap (UNRULED — the spec leaves
  /// owner-only vs anyone open; this engine picks anyone).
  ///
  /// Returns the lifted trap, or null when the room holds no armed
  /// placed trap.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  PlacedTrap? liftTrap(Vec3 position) {
    _requireRoom(position);
    _sweepDigested();
    final trap = _traps.remove(position);
    _trapPlacedAt.remove(position);
    return trap;
  }

  /// Resolve an entrant entering a room holding an armed placed trap.
  ///
  /// Returns the hit, or null when nothing fired: no armed trap in
  /// the room, the entrant owns the trap (traps do not hurt their
  /// owner), or the entrant is a boss. A spike trap deals the flat
  /// sensor-table damage; a snare trap holds instead of hurting; a
  /// lure trap fires to draw creatures in (no damage, no hold — the
  /// caller moves the creatures). A fired trap is spent and cannot be
  /// lifted.
  ///
  /// [entrantId] is the entering player's id when the entrant is a
  /// player; creatures pass null (they never own a trap).
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  PlacedTrapHit? tripPlacedTrap(
    Vec3 position, {
    HazardEntrant entrant = HazardEntrant.player,
    String? entrantId,
  }) {
    _requireRoom(position);
    _sweepDigested();
    final trap = _traps[position];
    if (trap == null) return null;
    if (entrant == HazardEntrant.boss) return null;
    if (entrantId != null && entrantId == trap.owner) return null;
    _traps.remove(position);
    _trapPlacedAt.remove(position);
    final damage = trap.kind == TrapKind.spike
        ? sensorDamage(trap.sensor)
        : 0;
    return PlacedTrapHit(
      position: position,
      kind: trap.kind,
      sensor: trap.sensor,
      damage: damage,
      entrant: entrant,
      held: trap.kind == TrapKind.snare,
    );
  }

  /// Fire the room hazard at [position] for [entrant] and record it.
  ///
  /// Entry kinds and crush spend on firing; damage-over-time kinds
  /// (spore cloud, digestive pool) spend only when the entrant leaves
  /// ([leaveRoom]).
  HazardHit _fire(Vec3 position, HazardKind kind, HazardEntrant entrant) {
    final hit = HazardHit(
      position: position,
      kind: kind,
      sensor: sensorForKind(kind),
      damage: damageForKind(kind),
      entrant: entrant,
      falseDoorOutcome: kind == HazardKind.falseDoor
          ? _falseDoorOutcomes[position]
          : null,
      held: kind == HazardKind.snare,
    );
    _hits.add(hit);
    _fired.add(position);
    switch (kind) {
      case HazardKind.spikes:
      case HazardKind.laser:
      case HazardKind.falseDoor:
      case HazardKind.crush:
      case HazardKind.snare:
        _spent.add(position);
      case HazardKind.sporeCloud:
      case HazardKind.digestivePool:
        break;
    }
    return hit;
  }

  /// Roll a hazard kind for a room in [shell].
  ///
  /// UNRULED first-pass tuning: uniform among the eligible kinds. The
  /// electrochemical sensor is reserved for veteran-band hazards, so
  /// spore cloud only rolls in shell 5-6 rooms.
  HazardKind _rollKind(int shell) {
    final eligible = HazardKind.values
        .where((k) => k != HazardKind.sporeCloud || shell >= 5)
        .toList(growable: false);
    return eligible[_random.nextInt(eligible.length)];
  }

  /// Drop placed traps that have digested: a trap left in a room is
  /// slowly digested like any item on a floor — UNRULED first-pass
  /// tuning: after 10 minutes of match time if never triggered.
  void _sweepDigested() {
    const digestion = Duration(minutes: 10);
    final digested = _trapPlacedAt.entries
        .where((e) => rooms.elapsed - e.value >= digestion)
        .map((e) => e.key)
        .toList(growable: false);
    for (final position in digested) {
      _traps.remove(position);
      _trapPlacedAt.remove(position);
    }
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
