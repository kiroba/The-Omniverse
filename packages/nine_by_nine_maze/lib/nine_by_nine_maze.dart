/// Procedural maze generator for 9x9 (strict-stack rebuild).
///
/// Pure Dart, no Flutter dependency. Every [MazeGenerator.generate] call
/// builds a fresh random 13x13x13 cube maze: ~660 rooms at ~30% sparsity,
/// guaranteed paths from all eight corners to the heart, concentric
/// difficulty shells, one boss per band, secret rooms, and hazard rooms
/// scaled by the run's difficulty band.
library;

export 'src/creature.dart';
export 'src/difficulty.dart';
export 'src/generator.dart';
export 'src/graft.dart';
export 'src/hazard.dart';
export 'src/item.dart';
export 'src/keycard.dart';
export 'src/maze.dart';
export 'src/mesh.dart';
export 'src/player.dart';
export 'src/portal.dart';
export 'src/room_engine.dart';
export 'src/tiled.dart';
export 'src/vec3.dart';
