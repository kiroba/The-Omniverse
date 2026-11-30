/// Tests for [mazeFromTiledJson]: synthetic maps, a generate ->
/// export -> load round-trip, the real sample map, and malformed input.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:maze_starter/tiled_loader.dart';
import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';

/// A minimal two-room Tiled map in the exporter's shape: one group
/// layer holding one object layer with two room objects.
Map<String, Object?> _syntheticMap() {
  Map<String, Object?> room({
    required int x,
    required int y,
    required int z,
    required String type,
    required String doors,
    required bool isExit,
  }) {
    return {
      'id': x + y * 10 + z * 100,
      'name': 'room-$x-$y-$z',
      'type': type,
      'x': x * 64,
      'y': (13 - 1 - y) * 64,
      'width': 64,
      'height': 64,
      'rotation': 0,
      'visible': true,
      'properties': [
        {'name': 'x', 'type': 'int', 'value': x},
        {'name': 'y', 'type': 'int', 'value': y},
        {'name': 'z', 'type': 'int', 'value': z},
        {'name': 'type', 'type': 'string', 'value': type},
        {'name': 'shell', 'type': 'int', 'value': 3},
        {'name': 'band', 'type': 'string', 'value': 'intermediate'},
        {'name': 'difficultyT', 'type': 'float', 'value': 0.5},
        {'name': 'doors', 'type': 'string', 'value': doors},
        {'name': 'isExit', 'type': 'bool', 'value': isExit},
        {'name': 'isSecret', 'type': 'bool', 'value': false},
      ],
    };
  }

  return {
    'type': 'map',
    'width': 13,
    'height': 13,
    'properties': [
      {'name': 'maze_band', 'type': 'string', 'value': 'adept'},
    ],
    'layers': [
      {
        'id': 1,
        'type': 'group',
        'name': 'z0',
        'layers': [
          {
            'id': 2,
            'type': 'objectgroup',
            'name': 'z0-rooms',
            'objects': [
              room(
                x: 0,
                y: 0,
                z: 0,
                type: 'normal',
                doors: 'east',
                isExit: false,
              ),
              room(
                x: 1,
                y: 0,
                z: 0,
                type: 'heart',
                doors: 'west',
                isExit: true,
              ),
            ],
          },
        ],
      },
    ],
  };
}

void main() {
  test('a synthetic map loads with rooms, doors, and the exit', () {
    final maze = mazeFromTiledJson(_syntheticMap());
    expect(maze.band, DifficultyBand.adept);
    expect(maze.rooms.length, 2);
    expect(maze.exitRoom.position, const Vec3(1, 0, 0));
    expect(
      maze.roomAt(const Vec3(0, 0, 0))!.doors,
      {Direction.east},
    );
    expect(
      maze.roomAt(const Vec3(1, 0, 0))!.doors,
      {Direction.west},
    );
    expect(maze.roomAt(const Vec3(1, 0, 0))!.type, RoomType.heart);
  });

  test('generate -> export -> load round-trips the maze', () {
    final original = MazeGenerator().generate(band: DifficultyBand.master);
    final keycards = KeycardEngine(maze: original, random: Random(7));
    final json = original.toTiledJson(keycards: keycards);
    final loaded = mazeFromTiledJson(
      jsonDecode(jsonEncode(json)) as Map<String, Object?>,
    );
    expect(loaded.band, DifficultyBand.master);
    expect(loaded.rooms.length, original.rooms.length);
    expect(loaded.exitRoom.position, original.exitRoom.position);
    // Every room keeps its position, type, and door set.
    for (final room in original.rooms) {
      final back = loaded.roomAt(room.position);
      expect(back, isNotNull, reason: 'missing room ${room.position}');
      expect(back!.type, room.type);
      expect(back.doors, room.doors);
      expect(back.isExit, room.isExit);
      expect(back.shell, room.shell);
    }
    // The loaded maze plays: engines build on it and corners connect.
    final rooms = RoomEngine(maze: loaded);
    final cards = KeycardEngine(maze: loaded, random: Random(7));
    expect(rooms.maze.rooms.length, original.rooms.length);
    expect(cards.lockedDoors, isNotEmpty);
    expect(
      loaded.isConnected(
        loaded.corners.first.position,
        loaded.exitRoom.position,
      ),
      isTrue,
    );
  });

  test('the real sample map loads: 659 rooms, one exit', () {
    // flutter test runs with the package root as the working
    // directory, so the bundled sample map is at assets/... .
    final file = File('assets/maps/maze9x9.json');
    expect(file.existsSync(), isTrue);
    final maze = mazeFromTiledJson(
      jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
    );
    expect(maze.rooms.length, 659);
    expect(maze.band, DifficultyBand.novice);
    expect(maze.heartRooms.length, 4);
    expect(maze.bossRooms.length, 3);
    expect(maze.secretRooms.length, 6);
    expect(
      maze.isConnected(
        maze.corners.first.position,
        maze.exitRoom.position,
      ),
      isTrue,
    );
  });

  test('missing layers throws FormatException', () {
    expect(() => mazeFromTiledJson({}), throwsFormatException);
    expect(
      () => mazeFromTiledJson({'layers': 'nope'}),
      throwsFormatException,
    );
  });

  test('a map with no exit throws FormatException', () {
    final map = _syntheticMap();
    // Flip the only exit off.
    final layers = map['layers'] as List;
    final group = layers.first as Map<String, Object?>;
    final sublayers = group['layers'] as List;
    final objectLayer = sublayers.first as Map<String, Object?>;
    final objects = objectLayer['objects'] as List;
    final exit = objects.last as Map<String, Object?>;
    final properties = exit['properties'] as List;
    for (final property in properties) {
      final p = property as Map<String, Object?>;
      if (p['name'] == 'isExit') p['value'] = false;
    }
    expect(() => mazeFromTiledJson(map), throwsFormatException);
  });

  test('an unknown room type throws FormatException', () {
    final map = _syntheticMap();
    final layers = map['layers'] as List;
    final group = layers.first as Map<String, Object?>;
    final sublayers = group['layers'] as List;
    final objectLayer = sublayers.first as Map<String, Object?>;
    final objects = objectLayer['objects'] as List;
    final room = objects.first as Map<String, Object?>;
    final properties = room['properties'] as List;
    for (final property in properties) {
      final p = property as Map<String, Object?>;
      if (p['name'] == 'type') p['value'] = 'mystery';
    }
    expect(() => mazeFromTiledJson(map), throwsFormatException);
  });
}
