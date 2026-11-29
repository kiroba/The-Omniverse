import 'keycard.dart';
import 'maze.dart';
import 'vec3.dart';

/// Tiled JSON export of a 9x9 maze, for the PUZZLE_VAULT
/// "Cube Escape 9x9" template (TILED_JSON tilemap `maze_9x9`).
///
/// Shape (export-time generation, shape A from the recon):
/// - 13 top-level group layers, one per z-level (`z0` .. `z12`). Each
///   holds one tile layer (`zN-tiles`, 13x13 GIDs, row 0 = maze y 12 so
///   north is up on screen) and one object layer (`zN-rooms`, one object
///   per room carrying that room's data).
/// - Tile GIDs come from the `cube_tiles` spritesheet (64x64 frames):
///   0 empty, 1 normal, 2 hazard, 3 secret, 4 boss, 5 heart exit,
///   6 heart decoy.
/// - Per room, the object layer carries: grid position, room type,
///   shell, band, difficultyT, door set (N/S/E/W in-layer, up/down
///   switch layers), exit/secret flags, and — when a [KeycardEngine] is
///   passed — locked doors with the band they need and keycards lying
///   in the room.
///
/// The export is a static snapshot: room-engine timers and live state
/// are runtime behaviour and do not cross (shape A is metadata only).
/// The spritesheet itself (`assets/tiles/cube_rooms.png`) does not exist
/// yet; the export references it by the path the manifest declares.
extension TiledExport on Maze {
  /// Serialize this maze to a Tiled JSON map (a decoded JSON map; pass
  /// it through `jsonEncode` to get the file text).
  ///
  /// Pass the match's [KeycardEngine] in [keycards] to include locked
  /// doors and keycard positions; without it those properties are
  /// omitted entirely.
  Map<String, Object?> toTiledJson({KeycardEngine? keycards}) {
    var nextLayerId = 1;
    var nextObjectId = 1;
    final layers = <Map<String, Object?>>[];
    for (var z = 0; z < Maze.size; z++) {
      final tileData = List<int>.filled(Maze.size * Maze.size, 0);
      final objects = <Map<String, Object?>>[];
      for (var y = 0; y < Maze.size; y++) {
        for (var x = 0; x < Maze.size; x++) {
          final room = roomAt(Vec3(x, y, z));
          if (room == null) continue;
          tileData[(Maze.size - 1 - y) * Maze.size + x] = _gidOf(room);
          objects.add(_roomObject(room, keycards, nextObjectId++));
        }
      }
      layers.add({
        'id': nextLayerId++,
        'type': 'group',
        'name': 'z$z',
        'visible': true,
        'opacity': 1,
        'x': 0,
        'y': 0,
        'layers': [
          {
            'id': nextLayerId++,
            'type': 'tilelayer',
            'name': 'z$z-tiles',
            'width': Maze.size,
            'height': Maze.size,
            'visible': true,
            'opacity': 1,
            'x': 0,
            'y': 0,
            'data': tileData,
          },
          {
            'id': nextLayerId++,
            'type': 'objectgroup',
            'name': 'z$z-rooms',
            'width': Maze.size,
            'height': Maze.size,
            'visible': true,
            'opacity': 1,
            'x': 0,
            'y': 0,
            'draworder': 'topdown',
            'objects': objects,
          },
        ],
      });
    }
    return {
      'compressionlevel': -1,
      'height': Maze.size,
      'width': Maze.size,
      'tileheight': 64,
      'tilewidth': 64,
      'orientation': 'orthogonal',
      'renderorder': 'right-down',
      'type': 'map',
      'version': '1.10',
      'tiledversion': '1.11.0',
      'nextlayerid': nextLayerId,
      'nextobjectid': nextObjectId,
      'properties': [
        {'name': 'maze_band', 'type': 'string', 'value': band.name},
        {'name': 'room_count', 'type': 'int', 'value': rooms.length},
        {
          'name': 'exporter',
          'type': 'string',
          'value': 'nine_by_nine_maze TiledExport',
        },
      ],
      'tilesets': [
        {
          'columns': 6,
          'firstgid': 1,
          'image': 'assets/tiles/cube_rooms.png',
          'imageheight': 64,
          'imagewidth': 384,
          'margin': 0,
          'name': 'cube_tiles',
          'spacing': 0,
          'tilecount': 6,
          'tileheight': 64,
          'tilewidth': 64,
          'tiles': [
            {'id': 0, 'type': 'normal'},
            {'id': 1, 'type': 'hazard'},
            {'id': 2, 'type': 'secret'},
            {'id': 3, 'type': 'boss'},
            {'id': 4, 'type': 'heart-exit'},
            {'id': 5, 'type': 'heart-decoy'},
          ],
        },
      ],
      'layers': layers,
    };
  }
}

/// Tile GID for a room: 0 is empty (no room); heart exit and heart
/// decoy get different GIDs so the scene can tell them apart.
int _gidOf(MazeRoom room) {
  switch (room.type) {
    case RoomType.normal:
      return 1;
    case RoomType.hazard:
      return 2;
    case RoomType.secret:
      return 3;
    case RoomType.boss:
      return 4;
    case RoomType.heart:
      return room.isExit ? 5 : 6;
  }
}

/// One room as a Tiled object: pixel position (origin top-left, north
/// up, matching the tile layer's row flip) plus a property list carrying
/// everything the scene needs to play the room.
Map<String, Object?> _roomObject(
  MazeRoom room,
  KeycardEngine? keycards,
  int id,
) {
  final doors = Direction.values
      .where((d) => room.doors.contains(d))
      .map((d) => d.name)
      .join(',');
  final properties = <Map<String, Object?>>[
    {'name': 'x', 'type': 'int', 'value': room.position.x},
    {'name': 'y', 'type': 'int', 'value': room.position.y},
    {'name': 'z', 'type': 'int', 'value': room.position.z},
    {'name': 'type', 'type': 'string', 'value': room.type.name},
    {'name': 'shell', 'type': 'int', 'value': room.shell},
    {'name': 'band', 'type': 'string', 'value': room.bandName},
    {'name': 'difficultyT', 'type': 'float', 'value': room.difficultyT},
    {'name': 'doors', 'type': 'string', 'value': doors},
    {'name': 'isExit', 'type': 'bool', 'value': room.isExit},
    {'name': 'isSecret', 'type': 'bool', 'value': room.isSecret},
  ];
  if (keycards != null) {
    final state = keycards.keycardState(room.position)!;
    final locked = state.lockedDoors
        .map(
          (d) =>
              '${d.name}:${keycards.doorKeyBand(room.position, d)!.name}',
        )
        .join(',');
    final cards = state.keycards.map((b) => b.name).join(',');
    properties.addAll([
      {'name': 'lockedDoors', 'type': 'string', 'value': locked},
      {'name': 'keycards', 'type': 'string', 'value': cards},
    ]);
  }
  return {
    'id': id,
    'name': 'room-${room.position.x}-${room.position.y}-${room.position.z}',
    'type': room.type.name,
    'x': room.position.x * 64,
    'y': (Maze.size - 1 - room.position.y) * 64,
    'width': 64,
    'height': 64,
    'rotation': 0,
    'visible': true,
    'properties': properties,
  };
}
