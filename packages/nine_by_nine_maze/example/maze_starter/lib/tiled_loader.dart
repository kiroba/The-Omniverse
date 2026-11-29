/// Load a 9x9 maze back from the Tiled JSON the engine exports.
///
/// Pure Dart — no Flutter import. Reads the format
/// [TiledExport.toTiledJson] writes: 13 group layers (`z0` .. `z12`),
/// each holding an object layer (`zN-rooms`) with one object per room.
/// Per-room properties carry grid position, type, shell, band,
/// difficulty, door set, and exit/secret flags.
///
/// The loader rebuilds the [Maze] only. Live state is NOT carried
/// across: the caller builds a fresh [RoomEngine] and [KeycardEngine]
/// on the loaded maze, which re-derive timers, locks, and keycard
/// placement from the maze itself — the same way a freshly generated
/// maze works. The export's `lockedDoors` / `keycards` properties are
/// static metadata from the export run and are read but not used to
/// build state; they describe where locks and cards were in the maze
/// that was exported, not where they are in this run.
///
/// Two things the export does not carry:
/// - `guaranteedPath`: the carved corner-to-heart spine is not in the
///   export, so a loaded maze reports an empty guaranteed path. Nothing
///   at runtime reads it (connectivity goes through doors), so this
///   loses no behaviour.
/// - Timers: the export is a static snapshot; room timers are runtime
///   behaviour and roll fresh on load.
///
/// Throws [FormatException] on malformed input: missing layers, unknown
/// room types or door names, or a room count with no exit (or more
/// than one).
library;

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';

/// Rebuild a [Maze] from a decoded Tiled JSON map (the result of
/// `jsonDecode` on a `maze9x9.json` file).
Maze mazeFromTiledJson(Map<String, Object?> json) {
  final layers = json['layers'];
  if (layers is! List) {
    throw const FormatException('Tiled JSON has no layers list');
  }
  final band = _bandFrom(json);
  final rooms = <MazeRoom>[];
  for (final layer in layers) {
    rooms.addAll(_roomsInLayer(layer));
  }
  if (rooms.isEmpty) {
    throw const FormatException('Tiled JSON holds no rooms');
  }
  final exits = rooms.where((r) => r.isExit).length;
  if (exits != 1) {
    throw FormatException(
      'Tiled JSON must hold exactly one exit room, found $exits',
    );
  }
  return Maze(rooms: rooms, band: band, guaranteedPath: const {});
}

DifficultyBand _bandFrom(Map<String, Object?> json) {
  final properties = json['properties'];
  if (properties is List) {
    for (final property in properties) {
      if (property is Map<String, Object?> &&
          property['name'] == 'maze_band') {
        final value = property['value'];
        if (value is String) {
          return DifficultyBand.values.firstWhere(
            (b) => b.name == value,
            orElse: () => DifficultyBand.novice,
          );
        }
      }
    }
  }
  return DifficultyBand.novice;
}

List<MazeRoom> _roomsInLayer(Object? layer) {
  if (layer is! Map<String, Object?>) {
    throw const FormatException('Tiled JSON layer is not an object');
  }
  final rooms = <MazeRoom>[];
  final type = layer['type'];
  if (type == 'group') {
    final sublayers = layer['layers'];
    if (sublayers is! List) {
      throw const FormatException('Tiled group layer has no layers list');
    }
    for (final sub in sublayers) {
      rooms.addAll(_roomsInLayer(sub));
    }
    return rooms;
  }
  if (type != 'objectgroup') return rooms;
  final objects = layer['objects'];
  if (objects is! List) {
    throw const FormatException('Tiled object layer has no objects list');
  }
  for (final object in objects) {
    rooms.add(_roomFromObject(object));
  }
  return rooms;
}

MazeRoom _roomFromObject(Object? object) {
  if (object is! Map<String, Object?>) {
    throw const FormatException('Tiled room object is not an object');
  }
  final properties = _propertiesOf(object);
  int intProp(String name) {
    final value = properties[name];
    if (value is int) return value;
    if (value is num) return value.toInt();
    throw FormatException('Tiled room is missing int property "$name"');
  }

  final x = intProp('x');
  final y = intProp('y');
  final z = intProp('z');
  final typeName = properties['type'];
  if (typeName is! String) {
    throw const FormatException('Tiled room is missing string "type"');
  }
  final type = RoomType.values.firstWhere(
    (t) => t.name == typeName,
    orElse: () => throw FormatException('Unknown room type "$typeName"'),
  );
  final doorsValue = properties['doors'];
  if (doorsValue is! String) {
    throw const FormatException('Tiled room is missing string "doors"');
  }
  final doors = <Direction>{
    for (final name in doorsValue.split(','))
      if (name.isNotEmpty)
        Direction.values.firstWhere(
          (d) => d.name == name,
          orElse: () => throw FormatException('Unknown door "$name"'),
        ),
  };
  final isExit = properties['isExit'] == true;
  return MazeRoom(
    position: Vec3(x, y, z),
    shell: intProp('shell'),
    type: type,
    doors: doors,
    isExit: isExit,
    difficultyT: (properties['difficultyT'] as num?)?.toDouble() ?? 0.0,
  );
}

Map<String, Object?> _propertiesOf(Map<String, Object?> object) {
  final properties = object['properties'];
  if (properties is! List) {
    throw const FormatException('Tiled room object has no properties');
  }
  final out = <String, Object?>{};
  for (final property in properties) {
    if (property is Map<String, Object?>) {
      final name = property['name'];
      if (name is String) out[name] = property['value'];
    }
  }
  return out;
}
