/// 9x9 Strict-Stack Starter — minimal playable slice of the
/// nine_by_nine_maze engine.
///
/// 2D layer-slice view (one z-layer at a time, north up), movement
/// through doors, layer switching via up/down doors, locked-door
/// scanning with keycards, keycard pickup, secret rooms hidden until
/// the midpoint, and the ROOM_ESCAPED / KEYCARD_FOUND telemetry hooks.
///
/// Slice 3 adds a 3D room view of the current room (flutter_scene,
/// one room, flat-shaded): the [RoomView] below the layer grid, driven
/// by a [PlayerController] that mirrors the session's moves. The
/// session stays the authority on movement rules; the controller is
/// the camera's pose source only.
library;

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:nine_by_nine_maze/nine_by_nine_maze.dart'
    hide MoveOutcome, MoveResult;

import 'maze_session.dart';
import 'room_renderer.dart';
import 'tiled_loader.dart';

void main() {
  runApp(const MazeStarterApp());
}

/// The starter app. Pumps a fresh random maze on start.
class MazeStarterApp extends StatelessWidget {
  const MazeStarterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '9x9 Strict-Stack Starter',
      theme: ThemeData.dark(),
      home: const MazeStarterPage(),
    );
  }
}

/// One screen: the current layer's rooms, the player's position, the
/// room details, and the movement / scan controls.
class MazeStarterPage extends StatefulWidget {
  const MazeStarterPage({super.key});

  @override
  State<MazeStarterPage> createState() => _MazeStarterPageState();
}

class _MazeStarterPageState extends State<MazeStarterPage> {
  late MazeSession _session;
  // Camera pose for the 3D room view. Shares the session's maze and
  // keycard engine, and starts at the same corner; mirrored moves
  // (see _move) keep it in step. The session stays the authority on
  // movement rules — the controller never decides a move here.
  late PlayerController _controller;
  int _layer = 0;
  String _status = 'Fresh maze. Find the exit.';
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _newMaze();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _session.tick(const Duration(seconds: 1)));
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  void _newMaze() {
    setState(() {
      _session = MazeSession.generate();
      _controller = PlayerController(
        maze: _session.maze,
        keycards: _session.keycards,
      );
      _layer = _session.position.z;
      _status = 'Fresh maze. Find the exit.';
    });
  }

  Future<void> _loadSampleMap() async {
    try {
      final text = await rootBundle.loadString(
        'assets/maps/maze9x9.json',
      );
      final maze = mazeFromTiledJson(
        jsonDecode(text) as Map<String, Object?>,
      );
      setState(() {
        _session = MazeSession(maze: maze);
        _controller = PlayerController(
          maze: _session.maze,
          keycards: _session.keycards,
        );
        _layer = _session.position.z;
        _status = 'Sample map loaded (preview only — the runtime maze '
            'is always fresh random).';
      });
    } on FormatException catch (e) {
      setState(() => _status = 'Sample map failed to load: $e');
    }
  }

  void _move(Direction direction) {
    setState(() {
      final outcome = _session.move(direction);
      // Mirror only moves the session actually made: the session owns
      // the rules (locks, secrets, escape); the controller just keeps
      // the camera's pose in step.
      if (outcome.result == MoveResult.moved ||
          outcome.result == MoveResult.escaped) {
        _controller.move(direction);
      }
      _layer = _session.position.z;
      _status = switch (outcome.result) {
        MoveResult.moved => 'Moved ${direction.name}.',
        MoveResult.escaped => 'ROOM_ESCAPED — you reached the exit.',
        MoveResult.noDoor => 'No door ${direction.name}.',
        MoveResult.locked =>
          'Locked — needs a ${outcome.lockedBand!.name} keycard.',
        MoveResult.secretLocked => 'That room is still sealed.',
      };
    });
  }

  void _scan(Direction direction, KeyBand band) {
    setState(() {
      final result = _session.scan(direction, band);
      _status = switch (result) {
        ScanResult.opened => 'Door opened (${band.name} card used).',
        ScanResult.wrongBand => 'Wrong band — nothing used.',
        ScanResult.noCard => 'You carry no ${band.name} card.',
        ScanResult.notLocked => 'That door is not locked.',
        ScanResult.noDoor => 'No door there.',
      };
    });
  }

  /// Turn the 3D camera's facing left or right around the horizontal
  /// ring. A starter choice: when facing straight up or down a turn
  /// leaves the facing unchanged.
  void _turn({required bool left}) {
    const ring = [
      Direction.north,
      Direction.east,
      Direction.south,
      Direction.west,
    ];
    final index = ring.indexOf(_controller.facing);
    if (index < 0) return;
    setState(() {
      _controller.turn(ring[(index + (left ? 3 : 1)) % ring.length]);
    });
  }

  void _toggleViewMode() {
    setState(() => _controller.toggleViewMode());
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final current = session.currentRoom;
    return Scaffold(
      appBar: AppBar(
        title: const Text('9x9 Strict-Stack Starter'),
        actions: [
          IconButton(
            onPressed: _newMaze,
            icon: const Icon(Icons.refresh),
            tooltip: 'New maze',
          ),
          IconButton(
            onPressed: _loadSampleMap,
            icon: const Icon(Icons.map),
            tooltip: 'Load sample map',
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _LayerBar(
              layer: _layer,
              onLayer: (z) => setState(() => _layer = z),
            ),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 1,
              child: _LayerGrid(
                session: session,
                layer: _layer,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '3D room view (slice 3: one room, flat-shaded)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            AspectRatio(
              aspectRatio: 1,
              child: RoomView(
                room: current,
                controller: _controller,
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _DirButton(label: '⟲', onTap: () => _turn(left: true)),
                ElevatedButton(
                  onPressed: _toggleViewMode,
                  child: Text(
                    _controller.viewMode == ViewMode.firstPerson
                        ? 'View: First-person'
                        : 'View: Third-person',
                  ),
                ),
                _DirButton(label: '⟳', onTap: () => _turn(left: false)),
              ],
            ),
            const SizedBox(height: 8),
            Text(_status, style: const TextStyle(fontSize: 15)),
            const SizedBox(height: 8),
            _RoomDetails(session: session),
            const SizedBox(height: 8),
            _MovePad(
              onMove: _move,
              onScan: _scan,
              lockedBands: {
                for (final d in current.doors)
                  if (session.keycards.doorKeyBand(current.position, d) !=
                      null)
                    d: session.keycards.doorKeyBand(current.position, d)!,
              },
              carried: session.carried,
            ),
            const SizedBox(height: 8),
            Text(
              'Band: ${session.maze.band.name}  •  '
              'Elapsed: ${_formatElapsed(session.elapsed)}  •  '
              'Secrets: ${session.secretsUnlocked ? 'open' : 'sealed'}  •  '
              'Carried: ${_carriedText(session.carried)}',
            ),
            if (session.escaped)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Escaped. (Slice 1: reaching the exit counts — the '
                  'heart holdout is not implemented yet.)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _carriedText(Map<KeyBand, int> carried) {
    if (carried.isEmpty) return 'none';
    return carried.entries.map((e) => '${e.key.name} x${e.value}').join(', ');
  }

  static String _formatElapsed(Duration elapsed) {
    final minutes = elapsed.inMinutes;
    final seconds = elapsed.inSeconds % 60;
    return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
  }
}

/// Layer selector: z0 .. z12.
class _LayerBar extends StatelessWidget {
  const _LayerBar({required this.layer, required this.onLayer});

  final int layer;
  final ValueChanged<int> onLayer;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: layer > 0 ? () => onLayer(layer - 1) : null,
          icon: const Icon(Icons.arrow_downward),
          tooltip: 'Layer down',
        ),
        Expanded(
          child: Center(child: Text('Layer z$layer of 12')),
        ),
        IconButton(
          onPressed: layer < Maze.size - 1 ? () => onLayer(layer + 1) : null,
          icon: const Icon(Icons.arrow_upward),
          tooltip: 'Layer up',
        ),
      ],
    );
  }
}

/// The 13x13 room grid for one layer, north up (row 0 shows y 12).
class _LayerGrid extends StatelessWidget {
  const _LayerGrid({required this.session, required this.layer});

  final MazeSession session;
  final int layer;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: Maze.size,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: Maze.size * Maze.size,
      itemBuilder: (context, index) {
        // Row 0 is north (y 12); x runs left to right.
        final x = index % Maze.size;
        final y = Maze.size - 1 - (index ~/ Maze.size);
        final position = Vec3(x, y, layer);
        final room = session.maze.roomAt(position);
        final isPlayer = session.position == position;
        if (room == null || !session.isRoomVisible(position)) {
          return Container(color: Colors.black26);
        }
        final hasCard =
            session.keycards.keycardsInRoom(position).isNotEmpty;
        final hasLocked = room.doors.any(
          (d) => session.keycards.isDoorLocked(position, d),
        );
        return Container(
          decoration: BoxDecoration(
            color: _roomColor(room),
            border: isPlayer
                ? Border.all(color: Colors.white, width: 3)
                : null,
          ),
          child: Stack(
            children: [
              if (hasCard)
                const Align(
                  alignment: Alignment.topLeft,
                  child: _Dot(color: Colors.amber),
                ),
              if (hasLocked)
                const Align(
                  alignment: Alignment.topRight,
                  child: _Dot(color: Colors.red),
                ),
              if (isPlayer)
                const Center(child: _Dot(color: Colors.white, size: 10)),
            ],
          ),
        );
      },
    );
  }

  static Color _roomColor(MazeRoom room) {
    return switch (room.type) {
      RoomType.normal => Colors.grey.shade800,
      RoomType.hazard => Colors.orange.shade800,
      RoomType.secret => Colors.purple.shade700,
      RoomType.boss => Colors.red.shade900,
      RoomType.heart => room.isExit
          ? Colors.green.shade600
          : Colors.teal.shade800,
    };
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, this.size = 6});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      margin: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Current-room details: position, type, doors with lock state.
class _RoomDetails extends StatelessWidget {
  const _RoomDetails({required this.session});

  final MazeSession session;

  @override
  Widget build(BuildContext context) {
    final room = session.currentRoom;
    final doorText = room.doors.map((d) {
      final band = session.keycards.doorKeyBand(room.position, d);
      return band == null ? d.name : '${d.name} (locked: ${band.name})';
    }).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Room ${room.position} — ${room.type.name}'
          '${room.isExit ? ' — EXIT' : ''}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        Text('Shell ${room.shell} (${room.bandName})'),
        Text('Doors: $doorText'),
      ],
    );
  }
}

/// Movement pad (N/S/E/W + up/down) and scan buttons for the locked
/// doors of the current room.
class _MovePad extends StatelessWidget {
  const _MovePad({
    required this.onMove,
    required this.onScan,
    required this.lockedBands,
    required this.carried,
  });

  final ValueChanged<Direction> onMove;
  final void Function(Direction, KeyBand) onScan;

  /// Locked doors of the current room, by direction, with the band
  /// each one needs.
  final Map<Direction, KeyBand> lockedBands;
  final Map<KeyBand, int> carried;

  @override
  Widget build(BuildContext context) {
    final lockedDirections = lockedBands.keys.toList(growable: false);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _DirButton(label: 'N', onTap: () => onMove(Direction.north)),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _DirButton(label: 'W', onTap: () => onMove(Direction.west)),
            _DirButton(label: 'S', onTap: () => onMove(Direction.south)),
            _DirButton(label: 'E', onTap: () => onMove(Direction.east)),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _DirButton(label: 'Up', onTap: () => onMove(Direction.up)),
            _DirButton(label: 'Down', onTap: () => onMove(Direction.down)),
          ],
        ),
        if (lockedDirections.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final direction in lockedDirections)
                ElevatedButton(
                  onPressed: (carried[lockedBands[direction]] ?? 0) > 0
                      ? () => onScan(direction, lockedBands[direction]!)
                      : null,
                  child: Text(
                    'Scan ${direction.name} '
                    '(${lockedBands[direction]!.name})',
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _DirButton extends StatelessWidget {
  const _DirButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(4),
      child: ElevatedButton(onPressed: onTap, child: Text(label)),
    );
  }
}
