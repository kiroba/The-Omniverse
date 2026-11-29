import 'dart:convert';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

/// The tile layers of a Tiled map: the `zN-tiles` child of each group.
List<Map<String, dynamic>> _tileLayers(Map<String, dynamic> map) {
  final groups = (map['layers'] as List).cast<Map<String, dynamic>>();
  return [
    for (final group in groups)
      ...((group['layers'] as List).cast<Map<String, dynamic>>())
          .where((l) => l['type'] == 'tilelayer'),
  ];
}

/// The object layers of a Tiled map: the `zN-rooms` child of each group.
List<Map<String, dynamic>> _objectLayers(Map<String, dynamic> map) {
  final groups = (map['layers'] as List).cast<Map<String, dynamic>>();
  return [
    for (final group in groups)
      ...((group['layers'] as List).cast<Map<String, dynamic>>())
          .where((l) => l['type'] == 'objectgroup'),
  ];
}

/// Every room object in the map, flattened across layers.
List<Map<String, dynamic>> _roomObjects(Map<String, dynamic> map) => [
      for (final layer in _objectLayers(map))
        ...((layer['objects'] as List).cast<Map<String, dynamic>>()),
    ];

/// A Tiled object's properties as a name -> value map.
Map<String, dynamic> _props(Map<String, dynamic> object) => {
      for (final p
          in (object['properties'] as List).cast<Map<String, dynamic>>())
        p['name'] as String: p['value'],
    };

/// GID the exporter assigns a room type (mirrors lib/src/tiled.dart).
int _expectedGid(MazeRoom room) {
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

void main() {
  group('TiledExport', () {
    test('export parses as JSON and has 13 layers, one per z-level', () {
      final maze = MazeGenerator().generate();
      final keycards = KeycardEngine(maze: maze);
      final text = jsonEncode(maze.toTiledJson(keycards: keycards));
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      expect(decoded['type'], 'map');
      expect(decoded['orientation'], 'orthogonal');
      expect(decoded['width'], 13);
      expect(decoded['height'], 13);
      final layers = (decoded['layers'] as List).cast<Map<String, dynamic>>();
      expect(layers.length, 13);
      for (var z = 0; z < 13; z++) {
        expect(layers[z]['type'], 'group');
        expect(layers[z]['name'], 'z$z');
        final children =
            (layers[z]['layers'] as List).cast<Map<String, dynamic>>();
        expect(children.length, 2);
        expect(children[0]['type'], 'tilelayer');
        expect(children[0]['name'], 'z$z-tiles');
        expect(children[1]['type'], 'objectgroup');
        expect(children[1]['name'], 'z$z-rooms');
      }
      // The tileset the manifest declares.
      final tilesets =
          (decoded['tilesets'] as List).cast<Map<String, dynamic>>();
      expect(tilesets.length, 1);
      expect(tilesets.first['name'], 'cube_tiles');
      expect(tilesets.first['image'], 'assets/tiles/cube_rooms.png');
      expect(tilesets.first['firstgid'], 1);
    });

    test('tile layers are 13x13 and GIDs match room types', () {
      final maze = MazeGenerator().generate();
      final exported = maze.toTiledJson();
      final tileLayers = _tileLayers(exported);
      expect(tileLayers.length, 13);
      var nonEmpty = 0;
      for (var z = 0; z < 13; z++) {
        final data = (tileLayers[z]['data'] as List).cast<int>();
        expect(data.length, 169);
        for (var row = 0; row < 13; row++) {
          for (var x = 0; x < 13; x++) {
            // Row 0 is maze y 12: north is up on screen.
            final room = maze.roomAt(Vec3(x, 12 - row, z));
            final gid = data[row * 13 + x];
            if (room == null) {
              expect(gid, 0);
            } else {
              nonEmpty++;
              expect(gid, _expectedGid(room));
            }
          }
        }
      }
      expect(nonEmpty, maze.rooms.length);
    });

    test('one object per room with type, doors, exit and secret flags', () {
      final maze = MazeGenerator().generate();
      final exported = maze.toTiledJson();
      final objects = _roomObjects(exported);
      expect(objects.length, maze.rooms.length);
      var exits = 0;
      var secrets = 0;
      for (final object in objects) {
        final props = _props(object);
        final room = maze.roomAt(
          Vec3(props['x'] as int, props['y'] as int, props['z'] as int),
        )!;
        expect(props['type'], room.type.name);
        expect(props['shell'], room.shell);
        expect(props['band'], room.bandName);
        expect(
          (props['doors'] as String).split(',').where((d) => d.isNotEmpty),
          unorderedEquals(room.doors.map((d) => d.name)),
        );
        expect(props['isExit'], room.isExit);
        expect(props['isSecret'], room.isSecret);
        if (room.isExit) {
          exits++;
          expect(room.isHeart, isTrue);
        }
        if (room.isSecret) secrets++;
        // Object pixel position matches its grid position, north up.
        expect(object['x'], room.position.x * 64);
        expect(object['y'], (12 - room.position.y) * 64);
      }
      expect(exits, 1);
      expect(secrets, maze.secretRooms.length);
      expect(secrets, 6);
    });

    test('doors are symmetric across neighbors, up/down included', () {
      final maze = MazeGenerator().generate();
      final exported = maze.toTiledJson();
      final byPosition = <String, Map<String, dynamic>>{
        for (final object in _roomObjects(exported))
          '${_props(object)['x']},${_props(object)['y']},${_props(object)['z']}':
              _props(object),
      };
      const opposite = {
        'north': 'south',
        'south': 'north',
        'east': 'west',
        'west': 'east',
        'up': 'down',
        'down': 'up',
      };
      const offset = {
        'north': (0, 1, 0),
        'south': (0, -1, 0),
        'east': (1, 0, 0),
        'west': (-1, 0, 0),
        'up': (0, 0, 1),
        'down': (0, 0, -1),
      };
      var verticalDoors = 0;
      for (final entry in byPosition.entries) {
        final parts = entry.key.split(',').map(int.parse).toList();
        final doors = (entry.value['doors'] as String)
            .split(',')
            .where((d) => d.isNotEmpty);
        for (final door in doors) {
          if (door == 'up' || door == 'down') verticalDoors++;
          final (dx, dy, dz) = offset[door]!;
          final neighborKey =
              '${parts[0] + dx},${parts[1] + dy},${parts[2] + dz}';
          final neighborDoors =
              (byPosition[neighborKey]!['doors'] as String).split(',');
          expect(
            neighborDoors,
            contains(opposite[door]),
            reason: '$door from ${entry.key} has no ${opposite[door]} back',
          );
        }
      }
      expect(verticalDoors, greaterThan(0));
    });

    test('locked doors carry their band; keycard counts match placement',
        () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final exported = maze.toTiledJson(keycards: engine);
      final objects = _roomObjects(exported);
      var lockedSeen = 0;
      // Each locked door listed once, from its outer side.
      final outerDoors = <LockedDoor>{};
      final cardsSeen = <String, int>{};
      for (final object in objects) {
        final props = _props(object);
        final room = maze.roomAt(
          Vec3(props['x'] as int, props['y'] as int, props['z'] as int),
        )!;
        final locked = (props['lockedDoors'] as String)
            .split(',')
            .where((s) => s.isNotEmpty);
        final cards =
            (props['keycards'] as String).split(',').where((s) => s.isNotEmpty);
        for (final entry in locked) {
          lockedSeen++;
          final parts = entry.split(':');
          expect(parts.length, 2);
          expect(parts[1], isIn(['intermediate', 'veteran']));
          final direction =
              Direction.values.firstWhere((d) => d.name == parts[0]);
          expect(room.doors, contains(direction));
          expect(
            engine.doorKeyBand(room.position, direction)!.name,
            parts[1],
          );
          final neighbor =
              maze.roomAt(room.position + direction.offset)!;
          if (room.shell < neighbor.shell) {
            outerDoors.add(
              LockedDoor(
                position: room.position,
                direction: direction,
                band: KeyBand.values.byName(parts[1]),
              ),
            );
          }
        }
        for (final card in cards) {
          cardsSeen[card] = (cardsSeen[card] ?? 0) + 1;
        }
      }
      // A lock is symmetric, so it appears once per side of the door.
      expect(lockedSeen, engine.lockedDoors.length * 2);
      expect(outerDoors, unorderedEquals(engine.lockedDoors));
      for (final band in KeyBand.values) {
        expect(cardsSeen[band.name] ?? 0, engine.keycardsPlaced(band));
      }
      expect(
        cardsSeen.values.fold(0, (a, b) => a + b),
        engine.lockedDoors.length,
      );
    });

    test('without a keycard engine, lock and keycard properties are omitted',
        () {
      final maze = MazeGenerator().generate();
      final exported = maze.toTiledJson();
      for (final object in _roomObjects(exported)) {
        final names = {
          for (final p in (object['properties'] as List)
              .cast<Map<String, dynamic>>())
            p['name'] as String,
        };
        expect(names, isNot(contains('lockedDoors')));
        expect(names, isNot(contains('keycards')));
      }
    });

    test('the export is deterministic for one maze', () {
      final maze = MazeGenerator().generate();
      final engine = KeycardEngine(maze: maze);
      final first = jsonEncode(maze.toTiledJson(keycards: engine));
      final second = jsonEncode(maze.toTiledJson(keycards: engine));
      expect(first, second);
    });
  });
}
