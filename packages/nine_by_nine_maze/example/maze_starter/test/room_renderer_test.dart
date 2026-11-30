/// Tests for [roomBoxes] and [roomCamera]: box counts, positions,
/// extents, and names per door set, floor colors per room type, the
/// deferred vertical doors, and the FPS/TPS camera poses.
///
/// Pure — no GPU, no [SceneView]. [buildRoomNodes] is deliberately NOT
/// tested here: [CuboidGeometry] uploads GPU buffers at construction,
/// so it cannot run under `flutter test`; it adds no layout of its own
/// beyond mapping [roomBoxes] to nodes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:maze_starter/room_renderer.dart';
import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';

MazeRoom _room({
  Set<Direction> doors = const {},
  RoomType type = RoomType.normal,
  bool isExit = false,
}) {
  return MazeRoom(
    position: const Vec3(6, 6, 6),
    shell: 3,
    type: type,
    doors: doors,
    isExit: isExit,
    difficultyT: 0.5,
  );
}

Map<String, RoomBox> _byName(List<RoomBox> boxes) {
  return {for (final box in boxes) box.name: box};
}

/// Compares a float32-stored vector against expected doubles: exact
/// equality fails on float32 rounding (e.g. -0.05 stores as
/// -0.05000000074505806), so each component gets a 1e-6 tolerance.
void _expectVec(List<double> actual, List<double> expected) {
  expect(actual, hasLength(expected.length));
  for (var i = 0; i < expected.length; i++) {
    expect(actual[i], closeTo(expected[i], 1e-6));
  }
}

/// One room at corner (0,0,0), so a [PlayerController] can spawn on it.
Maze _oneRoomMaze() {
  return Maze(
    rooms: [
      MazeRoom(
        position: const Vec3(0, 0, 0),
        shell: 6,
        type: RoomType.normal,
        doors: {},
        isExit: false,
        difficultyT: 0.0,
      ),
    ],
    band: DifficultyBand.novice,
    guaranteedPath: const {},
  );
}

void main() {
  group('roomBoxes', () {
    test('a room with no doors is sealed: 6 boxes', () {
      final boxes = roomBoxes(_room());
      final byName = _byName(boxes);
      expect(byName.keys, {
        'floor',
        'ceiling',
        'wall-north',
        'wall-south',
        'wall-east',
        'wall-west',
      });
      final floor = byName['floor']!;
      _expectVec([floor.center.x, floor.center.y, floor.center.z], [0, -0.05, 0]);
      _expectVec([floor.extents.x, floor.extents.y, floor.extents.z], [1, 0.1, 1]);
      final ceiling = byName['ceiling']!;
      _expectVec([ceiling.center.x, ceiling.center.y, ceiling.center.z], [0, 1.05, 0]);
      final north = byName['wall-north']!;
      _expectVec([north.center.x, north.center.y, north.center.z], [0, 0.5, -0.5]);
      _expectVec([north.extents.x, north.extents.y, north.extents.z], [1, 1, 0.1]);
      final east = byName['wall-east']!;
      _expectVec([east.center.x, east.center.y, east.center.z], [0.5, 0.5, 0]);
      _expectVec([east.extents.x, east.extents.y, east.extents.z], [0.1, 1, 1]);
    });

    test('a room with four doors has gaps: 14 boxes', () {
      final boxes = roomBoxes(
        _room(
          doors: {
            Direction.north,
            Direction.south,
            Direction.east,
            Direction.west,
          },
        ),
      );
      final byName = _byName(boxes);
      expect(boxes, hasLength(14));
      // Solid wall names are gone; each wall is two flanks + a lintel.
      for (final wall in ['north', 'south', 'east', 'west']) {
        expect(byName.containsKey('wall-$wall'), isFalse);
        expect(byName.containsKey('wall-$wall-lintel'), isTrue);
      }
      // North door: flanks along x at z = -0.5, lintel above the gap.
      final flankWest = byName['wall-north-flank-west']!;
      _expectVec([flankWest.center.x, flankWest.center.y, flankWest.center.z], [-0.35, 0.5, -0.5]);
      _expectVec([flankWest.extents.x, flankWest.extents.y, flankWest.extents.z], [0.3, 1, 0.1]);
      final flankEast = byName['wall-north-flank-east']!;
      _expectVec([flankEast.center.x, flankEast.center.y, flankEast.center.z], [0.35, 0.5, -0.5]);
      final lintel = byName['wall-north-lintel']!;
      _expectVec([lintel.center.x, lintel.center.y, lintel.center.z], [0, 0.85, -0.5]);
      _expectVec([lintel.extents.x, lintel.extents.y, lintel.extents.z], [0.4, 0.3, 0.1]);
      // East door: flanks along z at x = +0.5.
      final flankNorth = byName['wall-east-flank-north']!;
      _expectVec([flankNorth.center.x, flankNorth.center.y, flankNorth.center.z], [0.5, 0.5, -0.35]);
      final flankSouth = byName['wall-east-flank-south']!;
      _expectVec([flankSouth.center.x, flankSouth.center.y, flankSouth.center.z], [0.5, 0.5, 0.35]);
      final eastLintel = byName['wall-east-lintel']!;
      _expectVec(
        [eastLintel.center.x, eastLintel.center.y, eastLintel.center.z],
        [0.5, 0.85, 0],
      );
    });

    test('a room with one door leaves the other walls solid', () {
      final boxes = roomBoxes(_room(doors: {Direction.south}));
      final byName = _byName(boxes);
      expect(boxes, hasLength(8));
      expect(byName.containsKey('wall-north'), isTrue);
      expect(byName.containsKey('wall-east'), isTrue);
      expect(byName.containsKey('wall-west'), isTrue);
      expect(byName.containsKey('wall-south'), isFalse);
      final lintel = byName['wall-south-lintel']!;
      _expectVec([lintel.center.x, lintel.center.y, lintel.center.z], [0, 0.85, 0.5]);
    });

    test('up/down doors render solid in slice 3 (deferred)', () {
      final boxes = roomBoxes(
        _room(doors: {Direction.up, Direction.down}),
      );
      final byName = _byName(boxes);
      expect(boxes, hasLength(6));
      expect(byName.containsKey('floor'), isTrue);
      expect(byName.containsKey('ceiling'), isTrue);
    });

    test('floor color follows the room type', () {
      // Float32-stored colors need per-component tolerances, not
      // record equality.
      void expectFloorColor(MazeRoom room, List<double> expected) {
        final floor = _byName(roomBoxes(room))['floor']!;
        final color = floor.color;
        _expectVec([color.x, color.y, color.z, color.w], expected);
      }

      expectFloorColor(_room(), [0.35, 0.35, 0.38, 1]);
      expectFloorColor(
        _room(type: RoomType.heart, isExit: true),
        [0.15, 0.6, 0.25, 1],
      );
      expectFloorColor(_room(type: RoomType.heart), [0.15, 0.45, 0.45, 1]);
    });
  });

  group('roomCamera', () {
    // Camera vectors are stored float32, so tolerances must allow
    // float32 rounding (1e-6), not double precision (1e-9).
    test('first-person looks along facing from eye height', () {
      final controller = PlayerController(maze: _oneRoomMaze());
      expect(controller.facing, Direction.north);
      final camera = roomCamera(controller);
      expect(camera.position.x, closeTo(0, 1e-6));
      expect(camera.position.y, closeTo(0.6, 1e-6));
      expect(camera.position.z, closeTo(0, 1e-6));
      // Facing north: maze +y maps to scene -z.
      expect(camera.target.x, closeTo(0, 1e-6));
      expect(camera.target.y, closeTo(0.6, 1e-6));
      expect(camera.target.z, closeTo(-1, 1e-6));

      controller.turn(Direction.east);
      final east = roomCamera(controller);
      expect(east.target.x, closeTo(1, 1e-6));
      expect(east.target.z, closeTo(0, 1e-6));
    });

    test('third-person sits behind and above the player', () {
      final controller = PlayerController(maze: _oneRoomMaze());
      controller.toggleViewMode();
      final camera = roomCamera(controller);
      // Behind (scene +z, opposite the north facing) and above.
      expect(camera.position.x, closeTo(0, 1e-6));
      expect(camera.position.y, closeTo(0.25, 1e-6));
      expect(camera.position.z, closeTo(0.35, 1e-6));
      expect(camera.target.x, closeTo(0, 1e-6));
      expect(camera.target.y, closeTo(0, 1e-6));
      expect(camera.target.z, closeTo(-0.2, 1e-6));
    });
  });
}
