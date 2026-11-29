import 'dart:math';

import 'difficulty.dart';
import 'maze.dart';
import 'vec3.dart';

/// Procedural generator for a 9x9 maze.
///
/// Every call to [generate] builds a FRESH RANDOM maze: a new random layout
/// each run, no seed. The core loop never changes — same paths and reasons —
/// only the map, the items and the enemies roll new.
///
/// Rules (all ruled):
/// - Master structure is 13x13x13 (2,197 positions), ~30% sparsity.
/// - Every corner spawns a player and has a GUARANTEED path to the heart.
/// - Concentric difficulty shells: S1-S2 beginner, S3-S4 intermediate,
///   S5-S6 veteran, heart at the center.
/// - The heart is four rooms: one correct exit room, three decoy rooms
///   with quiet buttons.
/// - One boss per band, at the band's inner edge, off the guaranteed path
///   where possible. Secret rooms likewise.
/// - Rotation is PARKED: connections never move, interiors static. This
///   generator builds a static maze; nothing here rotates.
class MazeGenerator {
  /// Master structure side length.
  static const int size = 13;

  /// Total positions in the cube (13^3).
  static const int totalPositions = 2197;

  /// Target room count: 30% of all positions, rounded.
  static const int targetRoomCount = 659;

  /// The four heart rooms: the 2x2 square around the center on the
  /// middle layer (z = 6).
  static const List<Vec3> heartCells = [
    Vec3(6, 6, 6),
    Vec3(7, 6, 6),
    Vec3(6, 7, 6),
    Vec3(7, 7, 6),
  ];

  /// Secret rooms per band (beginner / intermediate / veteran).
  static const int secretsPerBand = 2;

  /// Base hazard rate per shell band, before the difficulty multiplier.
  static const Map<String, double> _baseHazardRate = {
    'beginner': 0.08,
    'intermediate': 0.18,
    'veteran': 0.30,
  };

  /// Hard cap on hazard rate after the difficulty multiplier.
  static const double _maxHazardRate = 0.60;

  /// Generate a fresh random maze under [band].
  Maze generate({DifficultyBand band = DifficultyBand.novice}) {
    final random = Random();
    final rooms = <Vec3>{...heartCells};
    final pathCells = <Vec3>{...heartCells};

    // 1. Carve a guaranteed path from every corner to its nearest
    //    heart room. These eight paths form the maze's spine.
    for (final corner in Maze.cornerPositions) {
      final target = _nearestHeartRoom(corner);
      _carvePath(corner, target, rooms, pathCells, random);
    }

    // 2. Grow the maze out from the spine until it holds the target
    //    room count. Growth fill (only cells adjacent to an existing
    //    room) guarantees every room connects back to the heart.
    _growToTarget(rooms, random);

    // 3. Assign room types.
    final exitCell = heartCells[random.nextInt(heartCells.length)];
    final bossCells = _placeBosses(rooms, pathCells, random);
    final secretCells = _placeSecrets(rooms, pathCells, bossCells, random);
    final hazardCells = _placeHazards(
      rooms,
      bossCells,
      secretCells,
      band,
      random,
    );

    // 4. Build room objects with doors to existing neighbors only.
    final mazeRooms = rooms.map((position) {
      final shell = _shellOf(position);
      final type = _typeOf(
        position,
        exitCell: exitCell,
        bossCells: bossCells,
        secretCells: secretCells,
        hazardCells: hazardCells,
      );
      return MazeRoom(
        position: position,
        shell: shell,
        type: type,
        doors: _doorsOf(position, rooms),
        isExit: position == exitCell,
        difficultyT: shell == 0 ? 1.0 : (shell - 1) / 5,
      );
    }).toList(growable: false);

    final maze = Maze(
      rooms: mazeRooms,
      band: band,
      guaranteedPath: pathCells,
    );

    // 5. Prove the guarantee: every corner reaches the exit room.
    for (final corner in Maze.cornerPositions) {
      if (!maze.isConnected(corner, exitCell)) {
        throw StateError('generated maze has no path from $corner to heart');
      }
    }
    return maze;
  }

  /// Shell number of [position]: 0 = heart, 1 = outermost (S1) ..
  /// 6 = innermost (S6). Derived from the Chebyshev distance to the
  /// center cell, flipped so S1 is the outer shell.
  static int _shellOf(Vec3 position) {
    if (heartCells.contains(position)) return 0;
    return 7 - position.chebyshevDistanceTo(Vec3.center);
  }

  /// Band name of a shell number.
  static String _bandNameOfShell(int shell) {
    if (shell == 0) return 'heart';
    if (shell <= 2) return 'beginner';
    if (shell <= 4) return 'intermediate';
    return 'veteran';
  }

  static Vec3 _nearestHeartRoom(Vec3 from) {
    var best = heartCells.first;
    var bestDistance = from.manhattanDistanceTo(best);
    for (final cell in heartCells.skip(1)) {
      final distance = from.manhattanDistanceTo(cell);
      if (distance < bestDistance) {
        best = cell;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Carve a winding path from [from] to [to], marking cells as rooms.
  ///
  /// Each step moves one cell toward the target along a random axis, with
  /// an occasional lateral jog (bounded, so the walk always terminates).
  static void _carvePath(
    Vec3 from,
    Vec3 to,
    Set<Vec3> rooms,
    Set<Vec3> pathCells,
    Random random,
  ) {
    var current = from;
    rooms.add(current);
    pathCells.add(current);
    var lateralJogsLeft = 6;
    var guard = 0;
    while (current != to && guard++ < 500) {
      final dx = to.x - current.x;
      final dy = to.y - current.y;
      final dz = to.z - current.z;
      final axes = <Vec3>[
        if (dx != 0) Vec3(dx.sign, 0, 0),
        if (dy != 0) Vec3(0, dy.sign, 0),
        if (dz != 0) Vec3(0, 0, dz.sign),
      ];
      Vec3 step;
      if (lateralJogsLeft > 0 && random.nextDouble() < 0.2) {
        // A sideways jog: same Manhattan distance to the target, new shape.
        final lateral = <Vec3>[
          const Vec3(1, 0, 0),
          const Vec3(-1, 0, 0),
          const Vec3(0, 1, 0),
          const Vec3(0, -1, 0),
          const Vec3(0, 0, 1),
          const Vec3(0, 0, -1),
        ]..shuffle(random);
        final candidate =
            lateral.map((d) => current + d).firstWhere(
                  (p) =>
                      p.inBounds &&
                      p.manhattanDistanceTo(to) ==
                          current.manhattanDistanceTo(to),
                  orElse: () => current,
                );
        if (candidate == current) {
          step = axes[random.nextInt(axes.length)];
        } else {
          lateralJogsLeft--;
          step = candidate - current;
        }
      } else {
        step = axes[random.nextInt(axes.length)];
      }
      current = current + step;
      rooms.add(current);
      pathCells.add(current);
    }
  }

  /// Grow [rooms] by adding random cells adjacent to existing rooms until
  /// the target count is reached. Adjacent-only growth keeps the whole
  /// maze one connected component.
  static void _growToTarget(Set<Vec3> rooms, Random random) {
    const directions = Direction.values;
    while (rooms.length < targetRoomCount) {
      final frontier = <Vec3>{};
      for (final room in rooms) {
        for (final direction in directions) {
          final neighbor = room + direction.offset;
          if (neighbor.inBounds && !rooms.contains(neighbor)) {
            frontier.add(neighbor);
          }
        }
      }
      if (frontier.isEmpty) break; // Grid full; cannot happen at 30%.
      final frontierList = frontier.toList(growable: false);
      rooms.add(frontierList[random.nextInt(frontierList.length)]);
    }
  }

  /// One boss per band, at the band's inner edge: beginner boss in S2,
  /// intermediate in S4, veteran in S6. Prefers rooms off the guaranteed
  /// path (boss rooms are stumbled upon, not on the spine).
  static Set<Vec3> _placeBosses(
    Set<Vec3> rooms,
    Set<Vec3> pathCells,
    Random random,
  ) {
    const innerEdgeShells = [2, 4, 6];
    final bosses = <Vec3>{};
    for (final shell in innerEdgeShells) {
      final inShell =
          rooms.where((p) => _shellOf(p) == shell).toList(growable: false);
      final offPath =
          inShell.where((p) => !pathCells.contains(p)).toList(growable: false);
      final pool = offPath.isNotEmpty ? offPath : inShell;
      bosses.add(pool[random.nextInt(pool.length)]);
    }
    return bosses;
  }

  /// Secret rooms: [secretsPerBand] per band, off the guaranteed path
  /// where possible, never a boss, corner, or heart room.
  static Set<Vec3> _placeSecrets(
    Set<Vec3> rooms,
    Set<Vec3> pathCells,
    Set<Vec3> bossCells,
    Random random,
  ) {
    final secrets = <Vec3>{};
    const bandShells = {
      'beginner': [1, 2],
      'intermediate': [3, 4],
      'veteran': [5, 6],
    };
    for (final shells in bandShells.values) {
      final candidates = rooms
          .where(
            (p) =>
                shells.contains(_shellOf(p)) &&
                !bossCells.contains(p) &&
                !heartCells.contains(p) &&
                !Maze.cornerPositions.contains(p),
          )
          .toList(growable: false);
      final offPath =
          candidates.where((p) => !pathCells.contains(p)).toList();
      final pool = offPath.isNotEmpty ? offPath : candidates;
      pool.shuffle(random);
      secrets.addAll(pool.take(secretsPerBand));
    }
    return secrets;
  }

  /// Hazard rooms: base rate by shell band, scaled by the run's difficulty
  /// band, capped. Never on a heart, boss, secret, or corner room.
  static Set<Vec3> _placeHazards(
    Set<Vec3> rooms,
    Set<Vec3> bossCells,
    Set<Vec3> secretCells,
    DifficultyBand band,
    Random random,
  ) {
    final hazards = <Vec3>{};
    for (final position in rooms) {
      if (heartCells.contains(position) ||
          bossCells.contains(position) ||
          secretCells.contains(position) ||
          Maze.cornerPositions.contains(position)) {
        continue;
      }
      final shell = _shellOf(position);
      final bandName = _bandNameOfShell(shell);
      final rate = (_baseHazardRate[bandName]! * band.hazardMultiplier)
          .clamp(0.0, _maxHazardRate);
      if (random.nextDouble() < rate) hazards.add(position);
    }
    return hazards;
  }

  static RoomType _typeOf(
    Vec3 position, {
    required Vec3 exitCell,
    required Set<Vec3> bossCells,
    required Set<Vec3> secretCells,
    required Set<Vec3> hazardCells,
  }) {
    if (heartCells.contains(position)) return RoomType.heart;
    if (bossCells.contains(position)) return RoomType.boss;
    if (secretCells.contains(position)) return RoomType.secret;
    if (hazardCells.contains(position)) return RoomType.hazard;
    return RoomType.normal;
  }

  static Set<Direction> _doorsOf(Vec3 position, Set<Vec3> rooms) {
    final doors = <Direction>{};
    for (final direction in Direction.values) {
      if (rooms.contains(position + direction.offset)) {
        doors.add(direction);
      }
    }
    return doors;
  }
}
