# 9x9 Strict-Stack Starter

A minimal playable slice of the `nine_by_nine_maze` engine — the
starter for the `tpl_puzzle_9x9_strict_stack` template. Pure
Dart/Flutter. No JavaScript, no Phaser, no other engine.

## What it does

- Generates a fresh random 13×13×13 maze from the template defaults
  (Novice band, 60-minute match, midpoint at 30 minutes) and runs
  `RoomEngine` + `KeycardEngine` live on it.
- Renders a **2D layer-slice view** — one z-layer at a time, north up.
  Rooms are coloured rectangles by type (the `cube_rooms.png`
  spritesheet the template declares does not exist yet; the starter
  renders from object data until the art lands).
- Movement through doors (N/S/E/W buttons, plus Up/Down to switch
  layers), locked doors that need the right band's keycard (scan to
  open, card consumed), keycard pickup (automatic on entering a room),
  secret rooms hidden until the midpoint, and the `ROOM_ESCAPED` /
  `KEYCARD_FOUND` telemetry hooks (in-memory list, nothing is sent).
- Loads the sample `maze9x9.json` as a preview/debug alternative
  (map button in the app bar). The runtime maze is always fresh random
  from the engine — the sample map is never the game's maze.

## What it does NOT do (slice 1 scope)

- No 3D rendering (the renderer slice is gated on the Nov 30
  flutter_scene spike).
- No heart holdout: reaching the exit room counts as escaping here.
  The holdout needs the runtime shape and is explicitly out.
- No creatures, items beyond keycards, modes, XP, or win rules beyond
  reaching the exit.
- No `.omnimod` packaging (the OmniStudio module owns export).
- Timers are hidden (ruled): the UI shows match elapsed time only,
  never a room's remaining time.

## Structure

- `lib/maze_session.dart` — pure-Dart session: position, movement,
  scanning, keycard pickup, secret hiding, telemetry hooks. No Flutter
  import; testable with plain `dart test` / `flutter test`.
- `lib/tiled_loader.dart` — pure-Dart Tiled JSON → `Maze` loader for
  the sample map. Rebuilds the maze only; live state (timers, locks,
  keycard placement) is re-derived by fresh engines on load.
- `lib/main.dart` — the Flutter UI: layer grid, room details, move
  pad, scan buttons.
- `assets/maps/maze9x9.json` — bundled copy of the generated sample
  map (band novice, 659 rooms, 1 exit). The canonical copy lives at
  the repo root under `assets/maps/maze9x9.json`.

## Run it

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

## Starter choices (documented, not rulings)

- Spawn is the first corner room.
- Keycards are picked up automatically on entering a room.
- Reaching the exit counts as escaping (no holdout in slice 1).
- Telemetry is an in-memory event list, not a backend.
