import 'difficulty.dart';
import 'vec3.dart';

/// The six orthogonal directions a door can face.
enum Direction {
  north(Vec3(0, 1, 0)),
  south(Vec3(0, -1, 0)),
  east(Vec3(1, 0, 0)),
  west(Vec3(-1, 0, 0)),
  up(Vec3(0, 0, 1)),
  down(Vec3(0, 0, -1));

  const Direction(this.offset);

  /// Grid step for this direction.
  final Vec3 offset;

  /// The direction facing back the way this one faces.
  Direction get opposite {
    switch (this) {
      case Direction.north:
        return Direction.south;
      case Direction.south:
        return Direction.north;
      case Direction.east:
        return Direction.west;
      case Direction.west:
        return Direction.east;
      case Direction.up:
        return Direction.down;
      case Direction.down:
        return Direction.up;
    }
  }
}

/// What kind of room this is.
enum RoomType {
  /// An ordinary room.
  normal,

  /// A room with a trap (spikes, lasers, false doors).
  hazard,

  /// A hidden room. Secret rooms unlock at the match midpoint (a runtime
  /// rule); the generator only designates which rooms are secret.
  secret,

  /// A boss room. One per band, at the band's inner edge.
  boss,

  /// One of the four center rooms. Exactly one heart room is the exit.
  heart,
}

/// A single room in the maze.
class MazeRoom {
  MazeRoom({
    required this.position,
    required this.shell,
    required this.type,
    required this.doors,
    required this.isExit,
    required this.difficultyT,
  });

  /// Grid position, 0..12 on each axis.
  final Vec3 position;

  /// Difficulty shell: 0 = heart, 1 = outermost .. 6 = innermost.
  /// Shell is the Chebyshev distance from the center cell, with the four
  /// heart rooms forced to shell 0.
  final int shell;

  final RoomType type;

  /// Doors to existing neighbor rooms only. A door exists exactly when the
  /// neighbor cell in that direction holds a room.
  final Set<Direction> doors;

  /// True only for the one correct heart room (the exit). The other three
  /// heart rooms are decoys with quiet buttons.
  final bool isExit;

  /// Difficulty climb at this room: 0.0 at the outermost shell, 1.0 at the
  /// heart. Linear in shell.
  final double difficultyT;

  /// Band name for this room's shell: beginner (S1-S2), intermediate
  /// (S3-S4), veteran (S5-S6), heart.
  String get bandName {
    if (shell == 0) return 'heart';
    if (shell <= 2) return 'beginner';
    if (shell <= 4) return 'intermediate';
    return 'veteran';
  }

  bool get isHeart => type == RoomType.heart;
  bool get isBoss => type == RoomType.boss;
  bool get isSecret => type == RoomType.secret;
  bool get isHazard => type == RoomType.hazard;
}

/// A generated 9x9 maze: the rooms plus the data that describes the run.
class Maze {
  Maze({
    required this.rooms,
    required this.band,
    required this.guaranteedPath,
  }) : _byPosition = {for (final r in rooms) r.position: r};

  /// Master structure side length. Always 13.
  static const int size = 13;

  /// All rooms in the maze.
  final List<MazeRoom> rooms;

  /// The difficulty band this run was generated under.
  final DifficultyBand band;

  /// Positions carved by the guaranteed corner-to-heart paths. Rooms on
  /// this set form the maze's spine; secret and boss rooms are placed
  /// off it where possible.
  final Set<Vec3> guaranteedPath;

  final Map<Vec3, MazeRoom> _byPosition;

  /// The room at [position], or null when the cell is empty.
  MazeRoom? roomAt(Vec3 position) => _byPosition[position];

  /// The eight corner spawn rooms.
  List<MazeRoom> get corners => _corners
      .map((c) => _byPosition[c])
      .whereType<MazeRoom>()
      .toList(growable: false);

  /// The four heart rooms.
  List<MazeRoom> get heartRooms =>
      rooms.where((r) => r.type == RoomType.heart).toList(growable: false);

  /// The one correct exit room.
  MazeRoom get exitRoom => rooms.firstWhere((r) => r.isExit);

  /// Boss rooms, one per band.
  List<MazeRoom> get bossRooms =>
      rooms.where((r) => r.type == RoomType.boss).toList(growable: false);

  /// Secret rooms.
  List<MazeRoom> get secretRooms =>
      rooms.where((r) => r.type == RoomType.secret).toList(growable: false);

  /// True when a door path exists from [from] to [to] through rooms.
  bool isConnected(Vec3 from, Vec3 to) {
    if (!_byPosition.containsKey(from) || !_byPosition.containsKey(to)) {
      return false;
    }
    final seen = <Vec3>{from};
    final queue = <Vec3>[from];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      if (current == to) return true;
      for (final direction in _byPosition[current]!.doors) {
        final next = current + direction.offset;
        if (!seen.contains(next) && _byPosition.containsKey(next)) {
          seen.add(next);
          queue.add(next);
        }
      }
    }
    return false;
  }

  /// All eight corners of the 13x13x13 cube.
  static const List<Vec3> _corners = [
    Vec3(0, 0, 0),
    Vec3(12, 0, 0),
    Vec3(0, 12, 0),
    Vec3(12, 12, 0),
    Vec3(0, 0, 12),
    Vec3(12, 0, 12),
    Vec3(0, 12, 12),
    Vec3(12, 12, 12),
  ];

  /// The eight corner positions (spawn points).
  static List<Vec3> get cornerPositions => List.unmodifiable(_corners);
}
