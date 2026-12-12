/// 9x9 mesh slice: match lifecycle, sync surface, and hostless convergence.
///
/// Authority: mesh-spec.md. Ruled Dec 1: hostless convergence; fallbacks are
/// catch-up + pause only. Deterministic merge and relay mode are PARKED and
/// deliberately not implemented here. Transport (BLE/Wi-Fi/LAN/etc.) is the
/// node's business; this file is pure Dart plain data + deterministic logic.
///
/// Spec conflict resolved: the spec names match.dart/match_sync.dart and a
/// Match owning every engine incl. PortalEngine. The local working copy has
/// no portal.dart (portals merged on main Dec 9, PR #147, not synced here),
/// and the task forbids modifying existing engine files. So this slice is
/// one mesh.dart holding lifecycle + sync + convergence, and engine state
/// crosses as plain snapshot maps rather than owned engine objects.
library;

import 'dart:convert';
import 'dart:math';

import 'difficulty.dart';
import 'vec3.dart';

// ---------------------------------------------------------------- modes

/// The four modes. Mode sets team shape; never allegiance (fluid, ruled).
enum MatchMode { solo, duos, trios, teams4 }

/// UNRULED first-pass tuning (spec §3.1/§4): team size caps.
int matchPlayerCap(MatchMode mode) => switch (mode) {
      MatchMode.solo => 1,
      MatchMode.duos => 2,
      MatchMode.trios => 3,
      MatchMode.teams4 => 12, // 4 teams of up to 3.
    };

/// UNRULED: tick rate 4 Hz; events sync immediately (spec §3.5).
const Duration meshTickInterval = Duration(milliseconds: 250);

/// A player in the match. Team is advisory starting shape, not a lock.
class MatchPlayer {
  MatchPlayer({
    required this.id,
    this.team = 0,
    required this.position,
    this.hp = 100,
    this.escaped = false,
    this.alive = true,
    List<String>? gear,
    this.keycardsCarried = 0,
  }) : gear = gear ?? <String>[];

  final String id;
  final int team;
  Vec3 position;
  int hp;
  bool escaped;
  bool alive;

  /// Gear ids carried. Return wager re-enters with ALL GEAR INTACT (ruled).
  final List<String> gear;

  /// Carried keycard count syncs; placement never does (spec §3.5).
  int keycardsCarried;

  bool returnOffered = false;
  bool returnWagered = false;
  bool wagerLost = false;

  /// Per-player result: escaped / died / wagerLost / stillIn.
  String get result {
    if (wagerLost) return 'wagerLost';
    if (escaped && !returnWagered) return 'escaped';
    if (!alive) return 'died';
    return 'stillIn';
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'team': team,
        'position': [position.x, position.y, position.z],
        'hp': hp,
        'escaped': escaped,
        'alive': alive,
        'gear': List<String>.of(gear),
        'keycardsCarried': keycardsCarried,
        'returnOffered': returnOffered,
        'returnWagered': returnWagered,
        'wagerLost': wagerLost,
      };

  factory MatchPlayer.fromJson(Map<String, Object?> j) {
    final p = (j['position'] as List).cast<num>();
    final player = MatchPlayer(
      id: j['id'] as String,
      team: (j['team'] as num?)?.toInt() ?? 0,
      position: Vec3(p[0].toInt(), p[1].toInt(), p[2].toInt()),
      hp: (j['hp'] as num?)?.toInt() ?? 100,
      escaped: j['escaped'] as bool? ?? false,
      alive: j['alive'] as bool? ?? true,
      gear: ((j['gear'] as List?) ?? const []).cast<String>().toList(),
      keycardsCarried: (j['keycardsCarried'] as num?)?.toInt() ?? 0,
    );
    player.returnOffered = j['returnOffered'] as bool? ?? false;
    player.returnWagered = j['returnWagered'] as bool? ?? false;
    player.wagerLost = j['wagerLost'] as bool? ?? false;
    return player;
  }
}

// ------------------------------------------------------- slider bracket

/// UNRULED (spec §3.4): slider has 4 stops, one per band; players group
/// within one stop; instance runs the higher stop.
bool slidersCanGroup(DifficultyBand a, DifficultyBand b) =>
    (a.index - b.index).abs() <= 1;

DifficultyBand instanceBandFor(Iterable<DifficultyBand> sliders) {
  var best = DifficultyBand.novice;
  for (final s in sliders) {
    if (s.index > best.index) best = s;
  }
  return best;
}

// ---------------------------------------------------------------- match

/// One match: lifecycle + players + shared clock. Band is per run/instance,
/// set once, holds for everyone (ruled Nov 29). Friendly fire is ON: there
/// is deliberately no alliance mechanic to switch it off.
class Match {
  Match({
    required this.matchId,
    required this.mode,
    required this.band,
    this.matchLength = const Duration(minutes: 60),
    Random? random,
  }) : _random = random ?? Random();

  final String matchId;
  final MatchMode mode;
  final DifficultyBand band;

  /// UNRULED: default 60-minute match length (spec §3.2 sketch).
  final Duration matchLength;
  final Random _random;

  final Map<String, MatchPlayer> _players = {};
  Duration elapsed = Duration.zero;
  bool secretsUnlocked = false;

  Map<String, MatchPlayer> get players => Map.unmodifiable(_players);

  void addPlayer(MatchPlayer player) {
    if (_players.length >= matchPlayerCap(mode)) {
      throw StateError('match is full for $mode');
    }
    if (_players.containsKey(player.id)) {
      throw ArgumentError('duplicate player ${player.id}');
    }
    _players[player.id] = player;
  }

  /// Advance shared clock. Secrets unlock at match midpoint (spec §3.5).
  /// Engine ticking itself stays with each engine; this is the match clock
  /// every client derives identically from the event log.
  void tick(Duration delta) {
    if (delta.isNegative) throw ArgumentError('negative tick');
    elapsed += delta;
    if (elapsed * 2 >= matchLength) secretsUnlocked = true;
  }

  /// Over only when EVERY player has left (escaped, not wagered back in)
  /// or died. No early end, no last-man cutoff (ruled).
  bool get isOver =>
      _players.isNotEmpty &&
      _players.values.every((p) => !p.alive || (p.escaped && !p.returnWagered));

  /// Escape via heart holdout; offer of return is automatic (ruled).
  void markEscaped(String playerId) {
    final p = _require(playerId);
    p.escaped = true;
    p.returnWagered = false;
    offerReturn(playerId);
  }

  void offerReturn(String playerId) => _require(playerId).returnOffered = true;

  /// Decline: keep the escape and leave.
  void declineReturn(String playerId) {
    final p = _require(playerId);
    p.returnOffered = false;
  }

  /// Accept: re-enter near nearest unescaped player, gear intact, escape
  /// wagered (ruled). UNRULED tuning: within 3 rooms (Manhattan), never a
  /// hazard/boss room; candidate rooms are supplied by the caller (the
  /// maze-owning layer), re-entry room is not guaranteed safe.
  ReturnWager acceptReturn(
    String playerId, {
    required List<Vec3> candidateRooms,
    Set<Vec3> hazardRooms = const {},
    Set<Vec3> bossRooms = const {},
  }) {
    final p = _require(playerId);
    if (!p.escaped || !p.returnOffered) {
      throw StateError('no return on offer for $playerId');
    }
    final anchors = _players.values
        .where((o) => o.id != playerId && o.alive && !o.escaped)
        .toList();
    if (anchors.isEmpty) throw StateError('nobody left to return to');
    anchors.sort((a, b) => a.position
        .manhattanDistanceTo(p.position)
        .compareTo(b.position.manhattanDistanceTo(p.position)));
    // Nearest unescaped player to the escapee's last position is the anchor;
    // UNRULED tie-break: first by id for determinism across clients.
    final nearestDist =
        anchors.first.position.manhattanDistanceTo(p.position);
    final tied = anchors
        .where((a) => a.position.manhattanDistanceTo(p.position) == nearestDist)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final anchor = tied.first;
    final ok = candidateRooms
        .where((r) =>
            r.manhattanDistanceTo(anchor.position) <= 3 &&
            !hazardRooms.contains(r) &&
            !bossRooms.contains(r))
        .toList()
      ..sort((a, b) => a.toString().compareTo(b.toString()));
    if (ok.isEmpty) throw StateError('no legal re-entry room');
    final reentry = ok[_random.nextInt(ok.length)];
    p.position = reentry;
    p.escaped = false;
    p.returnOffered = false;
    p.returnWagered = true;
    return ReturnWager(playerId: playerId, reentry: reentry, wagered: true);
  }

  /// Death. Dying on a wagered return forfeits the escape (ruled).
  void markDied(String playerId) {
    final p = _require(playerId);
    p.alive = false;
    p.hp = 0;
    if (p.returnWagered) {
      p.wagerLost = true;
      p.returnWagered = false;
      p.escaped = false;
    }
  }

  MatchPlayer _require(String id) {
    final p = _players[id];
    if (p == null) throw ArgumentError('unknown player $id');
    return p;
  }
}

/// An escapee's return: wager, re-entry, stakes.
class ReturnWager {
  const ReturnWager(
      {required this.playerId, required this.reentry, required this.wagered});
  final String playerId;
  final Vec3 reentry;
  final bool wagered;

  /// UNRULED: wagered return XP weight +4 (vs +3 escape return, spec §3.3).
  int get xpWeight => wagered ? 4 : 3;
}

// ------------------------------------------------------------ sync data

List<Map<String, Object?>> _mapList(Object? v) => ((v as List?) ?? const [])
    .map((e) => (e as Map).cast<String, Object?>())
    .toList();

/// Serializable match state for transport. Plain data only. Room timer
/// countdowns are NEVER included (hidden, ruled) — only elapsed + events.
/// Keycard placement is never included; carried counts ride on players.
class MatchSnapshot {
  const MatchSnapshot({
    required this.matchId,
    required this.mode,
    required this.band,
    required this.elapsedSeconds,
    required this.players,
    this.doors = const [],
    this.creatures = const [],
    this.hazards = const [],
    this.portals = const [],
    this.secretsUnlocked = false,
    this.logLength = 0,
    this.lastEventId,
  });

  final String matchId;
  final String mode;
  final String band;
  final int elapsedSeconds;
  final List<Map<String, Object?>> players;
  final List<Map<String, Object?>> doors;
  final List<Map<String, Object?>> creatures;
  final List<Map<String, Object?>> hazards;
  final List<Map<String, Object?>> portals;
  final bool secretsUnlocked;

  /// Log position this snapshot covers; catch-up replays only after it.
  final int logLength;
  final String? lastEventId;

  Map<String, Object?> toJson() => {
        'matchId': matchId,
        'mode': mode,
        'band': band,
        'elapsedSeconds': elapsedSeconds,
        'players': players,
        'doors': doors,
        'creatures': creatures,
        'hazards': hazards,
        'portals': portals,
        'secretsUnlocked': secretsUnlocked,
        'logLength': logLength,
        'lastEventId': lastEventId,
      };

  factory MatchSnapshot.fromJson(Map<String, Object?> j) => MatchSnapshot(
        matchId: j['matchId'] as String,
        mode: j['mode'] as String,
        band: j['band'] as String,
        elapsedSeconds: (j['elapsedSeconds'] as num).toInt(),
        players: _mapList(j['players']),
        doors: _mapList(j['doors']),
        creatures: _mapList(j['creatures']),
        hazards: _mapList(j['hazards']),
        portals: _mapList(j['portals']),
        secretsUnlocked: j['secretsUnlocked'] as bool? ?? false,
        logLength: (j['logLength'] as num?)?.toInt() ?? 0,
        lastEventId: j['lastEventId'] as String?,
      );
}

/// Signs an event's canonical form. Real key material lives in the node's
/// signed-envelope layer; the engine only carries + verifies via callback.
typedef EventSigner = String Function(String canonical);
typedef EventVerifier = bool Function(MatchEvent event);

/// One signed match event. Deterministic order: (lamport, authorId,
/// authorSeq) — every client sorting the same set gets the same log.
class MatchEvent {
  const MatchEvent({
    required this.id,
    required this.lamport,
    required this.authorId,
    required this.authorSeq,
    required this.atSeconds,
    required this.type,
    this.playerId,
    this.detail = const {},
    required this.signature,
  });

  final String id;
  final int lamport;
  final String authorId;
  final int authorSeq;
  final int atSeconds;
  final String type;
  final String? playerId;
  final Map<String, Object?> detail;
  final String signature;

  String get canonical => [
        id,
        lamport,
        authorId,
        authorSeq,
        atSeconds,
        type,
        playerId ?? '',
        jsonEncode(detail),
      ].join('|');

  static int compare(MatchEvent a, MatchEvent b) {
    var c = a.lamport.compareTo(b.lamport);
    if (c != 0) return c;
    c = a.authorId.compareTo(b.authorId);
    if (c != 0) return c;
    return a.authorSeq.compareTo(b.authorSeq);
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'lamport': lamport,
        'authorId': authorId,
        'authorSeq': authorSeq,
        'atSeconds': atSeconds,
        'type': type,
        'playerId': playerId,
        'detail': detail,
        'signature': signature,
      };

  factory MatchEvent.fromJson(Map<String, Object?> j) => MatchEvent(
        id: j['id'] as String,
        lamport: (j['lamport'] as num).toInt(),
        authorId: j['authorId'] as String,
        authorSeq: (j['authorSeq'] as num).toInt(),
        atSeconds: (j['atSeconds'] as num).toInt(),
        type: j['type'] as String,
        playerId: j['playerId'] as String?,
        detail: (j['detail'] as Map?)?.cast<String, Object?>() ?? const {},
        signature: j['signature'] as String,
      );
}

// ------------------------------------------------- hostless convergence

/// Every client runs the engines and converges on this signed event log.
/// No host. Forged/unverifiable events are dropped. Same-tick contention:
/// first in log order wins (spec §3.6 analysis, adopted as the rule).
class EventLog {
  EventLog({required this.localAuthorId, EventVerifier? verifier})
      : _verifier = verifier;

  final String localAuthorId;
  final EventVerifier? _verifier;
  final Map<String, MatchEvent> _byId = {};
  int _lamport = 0;
  int _authorSeq = 0;

  int get length => _byId.length;
  int get lamport => _lamport;

  /// Events in deterministic log order.
  List<MatchEvent> get events =>
      _byId.values.toList()..sort(MatchEvent.compare);

  String? get lastEventId => events.isEmpty ? null : events.last.id;

  /// Author + sign a local event. UNRULED: event id is authorId:authorSeq.
  MatchEvent appendLocal({
    required String type,
    required int atSeconds,
    String? playerId,
    Map<String, Object?> detail = const {},
    required EventSigner signer,
  }) {
    _lamport++;
    _authorSeq++;
    final unsigned = MatchEvent(
      id: '$localAuthorId:$_authorSeq',
      lamport: _lamport,
      authorId: localAuthorId,
      authorSeq: _authorSeq,
      atSeconds: atSeconds,
      type: type,
      playerId: playerId,
      detail: detail,
      signature: '',
    );
    final signed = MatchEvent(
      id: unsigned.id,
      lamport: unsigned.lamport,
      authorId: unsigned.authorId,
      authorSeq: unsigned.authorSeq,
      atSeconds: atSeconds,
      type: type,
      playerId: playerId,
      detail: detail,
      signature: signer(unsigned.canonical),
    );
    _byId[signed.id] = signed;
    return signed;
  }

  /// Ingest a remote event. Returns false if duplicate or unverifiable
  /// (forged events drop; signed-envelope law).
  bool ingest(MatchEvent event) {
    if (_byId.containsKey(event.id)) return false;
    final verifier = _verifier;
    if (verifier != null && !verifier(event)) return false;
    _byId[event.id] = event;
    if (event.lamport > _lamport) _lamport = event.lamport;
    return true;
  }

  int ingestAll(Iterable<MatchEvent> remote) =>
      remote.where(ingest).length;

  /// Events after [snapshot]'s log position — the catch-up tail.
  List<MatchEvent> eventsAfter(MatchSnapshot snapshot) {
    final ordered = events;
    if (snapshot.lastEventId == null) {
      return ordered.skip(snapshot.logLength).toList();
    }
    final idx = ordered.indexWhere((e) => e.id == snapshot.lastEventId);
    if (idx < 0) return ordered; // Unknown anchor: replay all (safe side).
    return ordered.skip(idx + 1).toList();
  }

  /// Same-tick contention on [resourceKey] in detail: first claim in log
  /// order wins; later claims on the same resource lose. Deterministic on
  /// every client. Returns winning event id per resource.
  Map<String, String> resolveClaims({String resourceKey = 'resource'}) {
    final winners = <String, String>{};
    for (final e in events) {
      final r = e.detail[resourceKey];
      if (r is String) winners.putIfAbsent(r, () => e.id);
    }
    return winners;
  }

  /// UNRULED: snapshot every N events for log compaction (spec §3.6).
  static const int snapshotEveryEvents = 100;
  bool get snapshotDue => length > 0 && length % snapshotEveryEvents == 0;
}

/// Fallback 1 — catch-up (ruled): dropped peer takes latest snapshot and
/// replays only the log after it.
class CatchUp {
  const CatchUp({required this.snapshot, required this.tail});
  final MatchSnapshot snapshot;
  final List<MatchEvent> tail;

  static CatchUp build(EventLog source, MatchSnapshot snapshot) =>
      CatchUp(snapshot: snapshot, tail: source.eventsAfter(snapshot));

  /// Apply to a rejoining peer's log; returns events newly ingested.
  int applyTo(EventLog peer) => peer.ingestAll(tail);
}

/// Fallback 2 — pause (ruled): split/collapse pauses the match until the
/// mesh heals; longest log wins. Nobody merges, nobody relays.
class MeshSession {
  MeshSession(this.log);
  EventLog log;
  bool paused = false;
  String? pauseReason;

  void onSplit() {
    paused = true;
    pauseReason = 'split';
  }

  void onCollapse() {
    paused = true;
    pauseReason = 'collapse';
  }

  /// Heal: adopt the longest log among [candidates] (including own).
  /// UNRULED tie-break: lexicographically smallest author id, so every
  /// client picks the same winner. Returns the winning log.
  EventLog heal(Iterable<EventLog> candidates) {
    final all = [log, ...candidates];
    all.sort((a, b) {
      final c = b.length.compareTo(a.length);
      return c != 0 ? c : a.localAuthorId.compareTo(b.localAuthorId);
    });
    log = all.first;
    paused = false;
    pauseReason = null;
    return log;
  }
}

// -------------------------------------------------------- solo hybrid

/// A trace left in a solo instance: chalk mark or remains (ruled: solo
/// starts separate, traces only).
class TraceRecord {
  const TraceRecord(
      {required this.kind, required this.room, required this.authorId, this.detail = const {}});
  final String kind; // 'chalk' | 'remains'
  final Vec3 room;
  final String authorId;
  final Map<String, Object?> detail;

  Map<String, Object?> toJson() => {
        'kind': kind,
        'room': [room.x, room.y, room.z],
        'authorId': authorId,
        'detail': detail,
      };
}

/// UNRULED v1 echo capability set (spec: "limited capabilities for v1").
enum EchoCapability { beSeen, leaveTrace, assistMark }

/// The other player on real-life crossing: fuzzy warped Halo, limited
/// assistance until merge completes and they are a full Halo again.
class EchoPlayer {
  const EchoPlayer({required this.id, required this.position});
  final String id;
  final Vec3 position;
  Set<EchoCapability> get capabilities => EchoCapability.values.toSet();
  bool get isFullHalo => false;
}

/// World state one solo instance contributes to a subtractive merge.
class SoloWorldState {
  SoloWorldState({
    Set<String>? itemsPresent,
    Set<String>? itemsTaken,
    Set<String>? hazardsTriggered,
    List<TraceRecord>? traces,
  })  : itemsPresent = itemsPresent ?? {},
        itemsTaken = itemsTaken ?? {},
        hazardsTriggered = hazardsTriggered ?? {},
        traces = traces ?? [];

  final Set<String> itemsPresent;
  final Set<String> itemsTaken;
  final Set<String> hazardsTriggered;
  final List<TraceRecord> traces;

  SoloWorldState copy() => SoloWorldState(
        itemsPresent: {...itemsPresent},
        itemsTaken: {...itemsTaken},
        hazardsTriggered: {...hazardsTriggered},
        traces: [...traces],
      );
}

class ConvergenceResult {
  const ConvergenceResult({
    required this.newSeed,
    required this.world,
    required this.incomplete,
    required this.stamp,
  });

  /// A new seed is born, a new maze is made (ruled).
  final int newSeed;
  final SoloWorldState world;

  /// Separation mid-merge: completes with 'incomplete' stamp (ruled).
  final bool incomplete;
  final String stamp;
}

/// Solo hybrid (ruled Dec 1): separate starts, traces; crossing overlaps
/// as echo; >=1 minute together converges; subtractive merge; separation
/// mid-merge stamps incomplete and pre-merge snapshot recovers (anomaly).
class SoloHybrid {
  SoloHybrid({required this.localPlayerId, required SoloWorldState world})
      : world = world;

  final String localPlayerId;
  SoloWorldState world;
  EchoPlayer? echo;
  Duration togetherFor = Duration.zero;
  bool merging = false;
  SoloWorldState? _preMergeSnapshot;

  /// Ruled commit trigger: together at least a minute.
  static const Duration convergenceAfter = Duration(minutes: 1);

  /// Matched at the start = same seed, same maze; no hybrid needed.
  static bool matchedAtStart(int seedA, int seedB) => seedA == seedB;

  void onCrossing(EchoPlayer other) => echo = other;

  void onSeparated() {
    echo = null;
    togetherFor = Duration.zero;
  }

  /// Advance proximity clock; true once convergence may commit.
  bool tickTogether(Duration delta) {
    if (echo == null) return false;
    togetherFor += delta;
    return togetherFor >= convergenceAfter;
  }

  bool get canConverge => echo != null && togetherFor >= convergenceAfter;

  /// Begin merge: snapshot original state first (anomaly recovery base).
  void beginMerge() {
    if (!canConverge) throw StateError('not together long enough');
    _preMergeSnapshot = world.copy();
    merging = true;
  }

  /// Subtractive merge (ruled): used/taken never reappears; triggered
  /// hazards stay triggered unless Trap Master present (he re-arms).
  /// UNRULED: new seed = hash of both player ids + both item counts,
  /// deterministic so both clients derive the same maze.
  ConvergenceResult completeMerge(
    SoloWorldState other, {
    required String otherPlayerId,
    bool trapMasterPresent = false,
    bool separatedMidMerge = false,
  }) {
    if (!merging) throw StateError('merge not begun');
    final taken = {...world.itemsTaken, ...other.itemsTaken};
    final present = {...world.itemsPresent, ...other.itemsPresent}
      ..removeAll(taken);
    var triggered = {...world.hazardsTriggered, ...other.hazardsTriggered};
    if (trapMasterPresent) triggered = {};
    final merged = SoloWorldState(
      itemsPresent: present,
      itemsTaken: taken,
      hazardsTriggered: triggered,
      traces: [...world.traces, ...other.traces],
    );
    final ids = [localPlayerId, otherPlayerId]..sort();
    final seed = Object.hash(ids[0], ids[1], taken.length, present.length);
    merging = false;
    echo = null; // Echo becomes a full Halo as merge completes.
    world = merged;
    return ConvergenceResult(
      newSeed: seed,
      world: merged,
      incomplete: separatedMidMerge,
      stamp: separatedMidMerge ? 'incomplete' : 'converged',
    );
  }

  /// Anomaly recovery: original pre-merge snapshot is used to recover.
  SoloWorldState recoverFromAnomaly() {
    final snap = _preMergeSnapshot;
    if (snap == null) throw StateError('no pre-merge snapshot');
    world = snap.copy();
    merging = false;
    return world;
  }
}
