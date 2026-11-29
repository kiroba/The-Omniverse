import 'dart:math';

import 'maze.dart';
import 'vec3.dart';

/// Runtime state of one room in a match: its hidden timer, its secret
/// lock, and its hazard arming.
///
/// Snapshots are immutable: [RoomEngine.roomState] returns a fresh
/// snapshot, so a [RoomState] never changes under the caller.
class RoomState {
  const RoomState({
    required this.position,
    required this.timerRemaining,
    required this.secretUnlocked,
    required this.hazardArmed,
  });

  /// Grid position of the room this state describes.
  final Vec3 position;

  /// Time left on the room's hidden timer. When it reaches zero the
  /// engine records an elapsed event and re-rolls a fresh duration.
  final Duration timerRemaining;

  /// True once the room's secret lock has opened. Secret rooms start
  /// locked and open at the match midpoint; every other room is never
  /// locked, so it reports true from the start.
  final bool secretUnlocked;

  /// True while the room's trap is live. Hazard rooms start armed;
  /// every other room reports false. Arming is tracked only — there
  /// is no trigger or damage mechanic here.
  final bool hazardArmed;
}

/// One recorded timer expiry: which room's timer elapsed, and when in
/// the match it happened.
class RoomElapsedEvent {
  const RoomElapsedEvent({required this.position, required this.at});

  /// Grid position of the room whose timer expired.
  final Vec3 position;

  /// Match time at which the timer expired.
  final Duration at;
}

/// The room engine: per-room runtime state for one 9x9 match.
///
/// Built from a [Maze] (slice 1). It tracks, for every room, a hidden
/// timer that re-rolls on expiry; secret-room locks that open at the
/// match midpoint; and hazard arming. It never touches the maze itself:
/// positions, doors, and connections are fixed for the match.
///
/// Ruled:
/// - Fresh random every run: timers roll new each match, no seed.
/// - Rotation is PARKED: a timer expiring does NOT move, rotate, or
///   change any room's doors or position.
/// - Secret rooms start locked and unlock at the match midpoint.
///
/// First-pass tuning (UNRULED, revisit before playtest): hidden timer
/// ranges by shell band — S1-S2 4-7 min, S3-S4 2-4 min, S5-S6 60-120 s,
/// heart 30-60 s — and the default match length of 60 minutes.
class RoomEngine {
  /// Build the engine for [maze], rolling a fresh hidden timer for
  /// every room.
  ///
  /// [matchLength] is the match's nominal length; [matchMidpoint]
  /// defaults to half of it and is when secret rooms unlock. Both
  /// are first-pass tuning, unruled. [random] is a test seam only:
  /// omit it and timers roll fresh random, as ruled.
  RoomEngine({
    required this.maze,
    this.matchLength = const Duration(minutes: 60),
    Duration? matchMidpoint,
    Random? random,
  }) : matchMidpoint = matchMidpoint ?? matchLength ~/ 2,
       _random = random ?? Random() {
    if (matchLength <= Duration.zero) {
      throw ArgumentError.value(
        matchLength,
        'matchLength',
        'must be positive',
      );
    }
    if (this.matchMidpoint <= Duration.zero ||
        this.matchMidpoint > matchLength) {
      throw ArgumentError.value(
        this.matchMidpoint,
        'matchMidpoint',
        'must be within (0, matchLength]',
      );
    }
    for (final room in maze.rooms) {
      _clocks[room.position] = _RoomClock(
        remaining: _rollDuration(room.shell, _random),
        secretUnlocked: !room.isSecret,
        hazardArmed: room.isHazard,
      );
    }
  }

  /// The maze this engine runs.
  final Maze maze;

  /// Nominal match length.
  final Duration matchLength;

  /// Match time at which secret rooms unlock. Defaults to half of
  /// [matchLength].
  final Duration matchMidpoint;

  final Random _random;
  final Map<Vec3, _RoomClock> _clocks = {};
  final List<RoomElapsedEvent> _events = [];
  Duration _elapsed = Duration.zero;
  bool _secretsUnlocked = false;

  /// Match time elapsed so far.
  Duration get elapsed => _elapsed;

  /// True once match time has passed [matchMidpoint] and the secret
  /// rooms have unlocked.
  bool get secretsUnlocked => _secretsUnlocked;

  /// Every timer expiry recorded so far, in the order they fired.
  List<RoomElapsedEvent> get elapsedEvents =>
      List.unmodifiable(_events);

  /// Secret rooms that have unlocked. Empty until the match passes
  /// [matchMidpoint], then all of them.
  List<MazeRoom> get unlockedSecretRooms => maze.secretRooms
      .where((r) => _clocks[r.position]!.secretUnlocked)
      .toList(growable: false);

  /// Hazard rooms whose trap is live. All hazard rooms start armed.
  List<MazeRoom> get armedHazardRooms => maze.rooms
      .where((r) => r.isHazard && _clocks[r.position]!.hazardArmed)
      .toList(growable: false);

  /// Hidden timer range for a shell, as (min, max).
  ///
  /// First-pass tuning, UNRULED: S1-S2 4-7 min, S3-S4 2-4 min,
  /// S5-S6 60-120 s, heart 30-60 s.
  static (Duration, Duration) timerRangeForShell(int shell) {
    if (shell == 0) {
      return (const Duration(seconds: 30), const Duration(seconds: 60));
    }
    if (shell <= 2) {
      return (const Duration(minutes: 4), const Duration(minutes: 7));
    }
    if (shell <= 4) {
      return (const Duration(minutes: 2), const Duration(minutes: 4));
    }
    return (const Duration(seconds: 60), const Duration(seconds: 120));
  }

  /// Advance match time by [delta], counting every room's timer down.
  ///
  /// When a room's timer reaches zero the engine records an elapsed
  /// event and re-rolls a fresh random duration in the same band; a
  /// long tick can expire the same room more than once. Expiring a
  /// timer changes nothing else: no room moves, rotates, or gains or
  /// loses a door (rotation is parked). Passing [matchMidpoint]
  /// unlocks the secret rooms.
  void tick(Duration delta) {
    if (delta < Duration.zero) {
      throw ArgumentError.value(delta, 'delta', 'must not be negative');
    }
    if (delta == Duration.zero) return;
    for (final room in maze.rooms) {
      final clock = _clocks[room.position]!;
      var timeLeft = delta;
      var fireOffset = Duration.zero;
      while (timeLeft >= clock.remaining) {
        fireOffset += clock.remaining;
        _events.add(
          RoomElapsedEvent(
            position: room.position,
            at: _elapsed + fireOffset,
          ),
        );
        timeLeft -= clock.remaining;
        clock.remaining = _rollDuration(room.shell, _random);
      }
      clock.remaining -= timeLeft;
    }
    _elapsed += delta;
    if (!_secretsUnlocked && _elapsed >= matchMidpoint) {
      _secretsUnlocked = true;
      for (final room in maze.secretRooms) {
        _clocks[room.position]!.secretUnlocked = true;
      }
    }
  }

  /// Snapshot of the runtime state of the room at [position], or null
  /// when the cell holds no room.
  RoomState? roomState(Vec3 position) {
    final room = maze.roomAt(position);
    if (room == null) return null;
    final clock = _clocks[position]!;
    return RoomState(
      position: position,
      timerRemaining: clock.remaining,
      secretUnlocked: clock.secretUnlocked,
      hazardArmed: clock.hazardArmed,
    );
  }

  /// Time left on the room at [position]'s hidden timer.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  Duration timerRemaining(Vec3 position) {
    final state = roomState(position);
    if (state == null) {
      throw ArgumentError.value(
        position,
        'position',
        'no room at this position',
      );
    }
    return state.timerRemaining;
  }

  /// True when the room at [position]'s secret lock has opened.
  /// Non-secret rooms are never locked, so they report true.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  bool isSecretUnlocked(Vec3 position) {
    final state = roomState(position);
    if (state == null) {
      throw ArgumentError.value(
        position,
        'position',
        'no room at this position',
      );
    }
    return state.secretUnlocked;
  }

  /// True while the room at [position]'s trap is live. Only hazard
  /// rooms are armed.
  ///
  /// Throws [ArgumentError] when the cell holds no room.
  bool isHazardArmed(Vec3 position) {
    final state = roomState(position);
    if (state == null) {
      throw ArgumentError.value(
        position,
        'position',
        'no room at this position',
      );
    }
    return state.hazardArmed;
  }

  static Duration _rollDuration(int shell, Random random) {
    final (min, max) = timerRangeForShell(shell);
    final spanSeconds = max.inSeconds - min.inSeconds;
    return Duration(
      seconds: min.inSeconds + random.nextInt(spanSeconds + 1),
    );
  }
}

/// Mutable per-room clock kept inside the engine. [RoomState] is the
/// immutable snapshot handed to callers.
class _RoomClock {
  _RoomClock({
    required this.remaining,
    required this.secretUnlocked,
    required this.hazardArmed,
  });

  Duration remaining;
  bool secretUnlocked;
  bool hazardArmed;
}
