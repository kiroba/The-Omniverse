/// 9x9 room renderer (slice 3) — one room at a time in flutter_scene.
///
/// The renderer takes a [MazeRoom] and a [PlayerController] and nothing
/// else: no room-engine timers, no keycard state, no hazards. It renders
/// the room the player stands in, flat-shaded with [UnlitMaterial]
/// (no lights, no textures, no PBR), and the camera follows the
/// controller's pose and view mode.
///
/// Coordinate mapping (a slice-3 choice, documented here): the maze is
/// Z-up with x east and y north; flutter_scene / vector_math is Y-up.
/// A maze position (x, y, z) maps to scene (x, z, -y) — east stays +x,
/// north becomes -z (forward), up becomes +y. The same mapping turns a
/// maze [Direction] into a scene facing vector.
///
/// Deferred, explicitly (not guessed): vertical doors (up/down) render
/// as solid floor / ceiling. A hatch shape for them is a later slice.
///
/// The room is built centered on the scene origin, one grid cell = 1
/// scene unit. The player stands at the room center; the camera is
/// computed from the controller each frame, while the room's nodes are
/// rebuilt only when the room changes.
///
/// Testability split (learned the hard way): [CuboidGeometry]
/// uploads GPU buffers at construction, so [buildRoomNodes] needs a
/// live GPU and cannot run under `flutter test`. The layout itself is
/// pure data — [roomBoxes] — and that is the tested surface; the
/// widget calls [buildRoomNodes], which is just [roomBoxes] mapped to
/// nodes.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_scene/scene.dart';
import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// One grid cell is one scene unit.
const double kRoomSize = 1.0;

/// Wall thickness, in scene units.
const double kWallThickness = 0.1;

/// Wall (and room) height, in scene units.
const double kWallHeight = 1.0;

/// Doorway width, in scene units.
const double kDoorWidth = 0.4;

/// Doorway height, in scene units. The lintel fills the rest.
const double kDoorHeight = 0.7;

/// Camera height above the floor in first-person view.
const double kEyeHeight = 0.6;

/// Vertical field of view for the room camera.
const double kRoomFovDegrees = 70;

/// One box of a room's layout: pure data — name, center, extents, and
/// flat color. No geometry, no GPU: [roomBoxes] is headlessly testable.
class RoomBox {
  const RoomBox({
    required this.name,
    required this.center,
    required this.extents,
    required this.color,
  });

  /// Stable name, e.g. `floor`, `wall-north-flank-west`,
  /// `wall-east-lintel`.
  final String name;

  /// Box center in scene space (room centered on the origin).
  final vm.Vector3 center;

  /// Box size in scene space.
  final vm.Vector3 extents;

  /// Flat linear-RGBA color for the box's [UnlitMaterial].
  final vm.Vector4 color;
}

/// Flat floor color per room type (linear RGBA; [UnlitMaterial] takes
/// the color as-is, so these are the colors on screen).
vm.Vector4 _floorColor(MazeRoom room) {
  return switch (room.type) {
    RoomType.normal => vm.Vector4(0.35, 0.35, 0.38, 1),
    RoomType.hazard => vm.Vector4(0.8, 0.35, 0.1, 1),
    RoomType.secret => vm.Vector4(0.45, 0.2, 0.6, 1),
    RoomType.boss => vm.Vector4(0.6, 0.1, 0.1, 1),
    RoomType.heart => room.isExit
        ? vm.Vector4(0.15, 0.6, 0.25, 1)
        : vm.Vector4(0.15, 0.45, 0.45, 1),
  };
}

/// Flat color for walls and ceiling.
final vm.Vector4 _wallColor = vm.Vector4(0.22, 0.22, 0.25, 1);
final vm.Vector4 _ceilingColor = vm.Vector4(0.12, 0.12, 0.14, 1);

/// Maps a maze-space offset (x east, y north, z up) to scene space
/// (x east, y up, z south): (x, y, z) -> (x, z, -y).
vm.Vector3 _toScene(vm.Vector3 mazeOffset) =>
    vm.Vector3(mazeOffset.x, mazeOffset.z, -mazeOffset.y);

/// The pure layout of one room, centered on the scene origin.
///
/// Floor and ceiling are thin boxes; each of the four walls is one
/// solid box, or — where the room has a door — two flanking boxes plus
/// a lintel, leaving a doorway gap. Up/down doors are NOT rendered
/// (solid floor/ceiling; deferred, see the file doc comment).
List<RoomBox> roomBoxes(MazeRoom room) {
  final boxes = <RoomBox>[
    RoomBox(
      name: 'floor',
      center: vm.Vector3(0, -kWallThickness / 2, 0),
      extents: vm.Vector3(kRoomSize, kWallThickness, kRoomSize),
      color: _floorColor(room),
    ),
    RoomBox(
      name: 'ceiling',
      center: vm.Vector3(0, kWallHeight + kWallThickness / 2, 0),
      extents: vm.Vector3(kRoomSize, kWallThickness, kRoomSize),
      color: _ceilingColor,
    ),
  ];

  for (final direction in [
    Direction.north,
    Direction.south,
    Direction.east,
    Direction.west,
  ]) {
    boxes.addAll(_wallBoxes(room, direction));
  }
  return boxes;
}

/// The wall boxes for one horizontal direction: one solid box, or two
/// flanks plus a lintel when the room has a door that way.
List<RoomBox> _wallBoxes(MazeRoom room, Direction direction) {
  final hasDoor = room.doors.contains(direction);

  // The wall runs along the scene axis perpendicular to its facing:
  // north/south walls run along x at z = -/+0.5; east/west walls run
  // along z at x = +/-0.5.
  final isNorthSouth =
      direction == Direction.north || direction == Direction.south;
  final sign = (direction == Direction.north || direction == Direction.west)
      ? -1.0
      : 1.0;
  final wallOffset = sign * kRoomSize / 2;

  RoomBox box(String name, double along, double y, double alongSize,
      double height) {
    return RoomBox(
      name: name,
      center: isNorthSouth
          ? vm.Vector3(along, y, wallOffset)
          : vm.Vector3(wallOffset, y, along),
      extents: isNorthSouth
          ? vm.Vector3(alongSize, height, kWallThickness)
          : vm.Vector3(kWallThickness, height, alongSize),
      color: _wallColor,
    );
  }

  final wall = direction == Direction.north
      ? 'wall-north'
      : direction == Direction.south
      ? 'wall-south'
      : direction == Direction.east
      ? 'wall-east'
      : 'wall-west';
  final flankA = isNorthSouth ? '$wall-flank-west' : '$wall-flank-north';
  final flankB = isNorthSouth ? '$wall-flank-east' : '$wall-flank-south';

  if (!hasDoor) {
    return [box(wall, 0, kWallHeight / 2, kRoomSize, kWallHeight)];
  }

  final flankLength = (kRoomSize - kDoorWidth) / 2;
  final flankCenter = kDoorWidth / 2 + flankLength / 2;
  return [
    box(flankA, -flankCenter, kWallHeight / 2, flankLength, kWallHeight),
    box(flankB, flankCenter, kWallHeight / 2, flankLength, kWallHeight),
    box(
      '$wall-lintel',
      0,
      kDoorHeight + (kWallHeight - kDoorHeight) / 2,
      kDoorWidth,
      kWallHeight - kDoorHeight,
    ),
  ];
}

/// Builds the scene nodes for one room: [roomBoxes] mapped to nodes.
///
/// Needs a live GPU — [CuboidGeometry] uploads buffers at
/// construction — so this cannot run under `flutter test`. The tested
/// surface is [roomBoxes]; this function adds no layout of its own.
List<Node> buildRoomNodes(MazeRoom room) {
  return roomBoxes(room)
      .map(
        (box) => Node(
          name: box.name,
          localTransform: vm.Matrix4.translationValues(
            box.center.x,
            box.center.y,
            box.center.z,
          ),
          mesh: Mesh(
            CuboidGeometry(box.extents),
            UnlitMaterial()..baseColorFactor = box.color,
          ),
        ),
      )
      .toList(growable: false);
}

/// The scene-space facing vector for a maze [Direction].
vm.Vector3 facingVector(Direction direction) {
  final offset = direction.offset;
  return _toScene(vm.Vector3(
    offset.x.toDouble(),
    offset.y.toDouble(),
    offset.z.toDouble(),
  ));
}

/// The room camera for [controller]'s current pose and view mode.
///
/// The room is rendered centered on the scene origin, so the player
/// stands at the origin and the camera is relative to it. First-person:
/// the eye is the player's eyes, looking along the facing vector.
/// Third-person: the eye sits behind and above the player, looking at
/// them — the offsets are kept small on purpose (a slice-3 choice) so
/// the eye stays inside the one rendered room instead of clipping
/// through its back wall.
PerspectiveCamera roomCamera(PlayerController controller) {
  final facing = facingVector(controller.facing);
  return switch (controller.viewMode) {
    ViewMode.firstPerson => PerspectiveCamera(
      position: vm.Vector3(0, kEyeHeight, 0),
      target: vm.Vector3(0, kEyeHeight, 0) + facing,
      up: vm.Vector3(0, 1, 0),
      fovRadiansY: kRoomFovDegrees * vm.degrees2Radians,
    ),
    ViewMode.thirdPerson => PerspectiveCamera(
      position: facing * -0.35 + vm.Vector3(0, 0.25, 0),
      target: facing * 0.2,
      up: vm.Vector3(0, 1, 0),
      fovRadiansY: kRoomFovDegrees * vm.degrees2Radians,
    ),
  };
}

/// The 3D view of one room: a [SceneView] over the nodes from
/// [buildRoomNodes], with the camera from [roomCamera].
///
/// The scene is built once the engine's static resources are ready;
/// until then a spinner shows, and when the device cannot initialise
/// them at all (no Flutter GPU) a plain message shows instead of a
/// crash — so the starter still pumps in tests and on GPU-less
/// devices. The room's nodes rebuild when [room] changes; the camera
/// is computed from [controller] every frame.
class RoomView extends StatefulWidget {
  const RoomView({super.key, required this.room, required this.controller});

  /// The room to render.
  final MazeRoom room;

  /// The player's pose and view mode. The session stays the authority
  /// on movement; the controller mirrors it for the camera.
  final PlayerController controller;

  @override
  State<RoomView> createState() => _RoomViewState();
}

class _RoomViewState extends State<RoomView> {
  Scene? _scene;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _buildScene();
  }

  @override
  void didUpdateWidget(RoomView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.room, widget.room)) {
      _buildScene();
    }
  }

  Future<void> _buildScene() async {
    try {
      await Scene.initializeStaticResources();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) return;
    final scene = Scene();
    scene.addAll(buildRoomNodes(widget.room));
    setState(() => _scene = scene);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Center(
        child: Text('3D view unavailable on this device.'),
      );
    }
    final scene = _scene;
    if (scene == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return SceneView(
      scene,
      cameraBuilder: (_) => roomCamera(widget.controller),
      loadingBuilder: (context, progress) =>
          const Center(child: CircularProgressIndicator()),
      errorBuilder: (context, error, retry) =>
          const Center(child: Text('3D view failed to load.')),
    );
  }
}
