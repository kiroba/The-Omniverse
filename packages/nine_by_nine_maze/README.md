# nine_by_nine_maze

Procedural maze generator for **9x9** — the strict-stack rebuild (Flutter/Dart
+ Python/Rust only; Unity was dropped Nov 29, 2026).

Pure Dart, no Flutter dependency. One call builds a fresh random maze:

```dart
final maze = MazeGenerator().generate(band: DifficultyBand.novice);
```

## What it builds

- **Master structure:** 13×13×13 = 2,197 positions, ~30% sparsity — **659 rooms**.
- **Fresh random every run:** a new random layout each run, no seed. The core
  loop never changes; only the map rolls new.
- **Guaranteed paths:** all eight corner spawns connect to the heart.
- **Difficulty shells:** S1–S2 beginner, S3–S4 intermediate, S5–S6 veteran,
  heart at the center. Shell is the Chebyshev distance from the center cell
  (S1 outermost, S6 innermost).
- **Heart:** four center rooms — one correct exit room, three decoys with
  quiet buttons.
- **Bosses:** one per band, at the band's inner edge (S2, S4, S6), placed off
  the guaranteed path where possible.
- **Secret rooms:** two per band. They unlock at the match midpoint — a
  runtime rule; the generator only designates them.
- **Hazards:** trap rooms, denser deeper in and denser in higher bands.
- **Difficulty bands:** Novice / Adept / Master / Ultimate, carried on the
  maze as data. Each band is a floor→ceiling range (Novice = beginner →
  novice); the dungeon climbs it as you descend. `difficultyT` on each room
  runs 0.0 at the outer shell to 1.0 at the heart.
- **Doors:** a room has a door exactly where a neighbor room exists.
- **Rotation is parked:** connections never move, interiors static.

## Layout (as placed in The-Omniverse)

```
packages/nine_by_nine_maze/
  pubspec.yaml
  lib/
    nine_by_nine_maze.dart   # barrel export
    src/
      vec3.dart      # integer 3D position
      difficulty.dart # DifficultyBand enum
      maze.dart      # MazeRoom / Maze model
      generator.dart # MazeGenerator
  test/
    generator_test.dart
    difficulty_test.dart
```

## Tests

```sh
dart test
```
