import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'game/vector_deep_space_physics.dart';
import 'net/omni_node_wiring-v2.dart';

export 'game/vector_deep_space_physics.dart';
export 'net/omni_node_wiring-v2.dart';

/// Neon palette defined by the Anti-Gravity (AGY) engine specification.
abstract final class VectorSpaceColors {
  static const Color background = Color(0xFF050816);
  static const Color shipCyan = Color(0xFF38BDF8);
  static const Color gravityPurple = Color(0xFFA855F7);
  static const Color thrusterTeal = Color(0xFF00FFCC);
  static const Color gridLine = Color(0x2238BDF8);
  static const Color hudSurface = Color(0xCC0B1120);
}

/// 60 Hz tick-driven pure Flutter/Dart render widget for Anti-Gravity (AGY).
class VectorDeepSpaceWidget extends StatefulWidget {
  final OmniNodeClient? nodeClient;
  final VectorDeepSpaceEngine? engine;
  final ui.Image? shipSpriteFallback;

  const VectorDeepSpaceWidget({
    super.key,
    this.nodeClient,
    this.engine,
    this.shipSpriteFallback,
  });

  @override
  State<VectorDeepSpaceWidget> createState() => _VectorDeepSpaceWidgetState();
}

class _VectorDeepSpaceWidgetState extends State<VectorDeepSpaceWidget>
    with SingleTickerProviderStateMixin {
  late final VectorDeepSpaceEngine _engine;
  late final OmniNodeClient _nodeClient;
  late final Ticker _ticker;
  final FocusNode _focusNode = FocusNode();

  Duration? _lastElapsed;
  bool _thrusting = false;
  bool _turningLeft = false;
  bool _turningRight = false;
  bool _firing = false;
  int _thrustTelemetryCooldownTicks = 0;

  @override
  void initState() {
    super.initState();
    _engine = widget.engine ?? VectorDeepSpaceEngine();
    _nodeClient = widget.nodeClient ?? OmniNodeClient(appContext: 'anti_gravity');
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    final dt = prev == null
        ? VectorDeepSpaceEngine.fixedDt
        : (elapsed - prev).inMicroseconds / 1e6;

    final turn = (_turningRight ? 1.0 : 0.0) - (_turningLeft ? 1.0 : 0.0);
    final input = VectorDeepSpaceInput(
      thrusting: _thrusting,
      turnDirection: turn,
      firing: _firing,
    );

    final stepEvents = _engine.advance(dt, input);
    if (stepEvents.isNotEmpty) {
      for (final step in stepEvents) {
        _dispatchStepTelemetry(step);
      }
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _dispatchStepTelemetry(PhysicsStepEvents step) {
    if (step.didThrust) {
      if (_thrustTelemetryCooldownTicks == 0) {
        _thrustTelemetryCooldownTicks = 15;
        unawaited(_nodeClient.dispatchShipThrust(
          x: _engine.ship.x,
          y: _engine.ship.y,
          vx: _engine.ship.vx,
          vy: _engine.ship.vy,
          rotation: _engine.ship.rotation,
        ));
      } else {
        _thrustTelemetryCooldownTicks--;
      }
    } else {
      _thrustTelemetryCooldownTicks = 0;
    }

    final proj = step.firedProjectile;
    if (proj != null) {
      unawaited(_nodeClient.dispatchShipFire(
        projectileId: proj.id,
        originX: proj.x,
        originY: proj.y,
        vectorAngle: proj.angle,
      ));
    }

    for (final well in step.enteredWells) {
      unawaited(_nodeClient.dispatchGravityWellEnter(
        singularityId: well.id,
        proximityRadius: well.proximityRadius,
      ));
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    final pressed = event is KeyDownEvent || event is KeyRepeatEvent;
    final released = event is KeyUpEvent;
    if (!pressed && !released) return KeyEventResult.ignored;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyW || key == LogicalKeyboardKey.arrowUp) {
      _thrusting = pressed;
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyA || key == LogicalKeyboardKey.arrowLeft) {
      _turningLeft = pressed;
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyD || key == LogicalKeyboardKey.arrowRight) {
      _turningRight = pressed;
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      _firing = pressed;
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _modeLabel() {
    switch (_nodeClient.effectiveMode) {
      case OmniNodeMode.delegate:
        return 'Delegate';
      case OmniNodeMode.standalone:
        return 'Standalone';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: GestureDetector(
        onTap: () => _focusNode.requestFocus(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: VectorDeepSpacePainter(
                engine: _engine,
                isThrusting: _thrusting,
                activeModeLabel: _modeLabel(),
                pendingWalCount: _nodeClient.pendingWalCount,
                shipSpriteFallback: widget.shipSpriteFallback,
              ),
              isComplex: true,
              willChange: true,
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: _TouchControlsBar(
                onLeftChanged: (v) => setState(() => _turningLeft = v),
                onRightChanged: (v) => setState(() => _turningRight = v),
                onThrustChanged: (v) => setState(() => _thrusting = v),
                onFireChanged: (v) => setState(() => _firing = v),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Procedural neon vector renderer and honest telemetry HUD painter.
class VectorDeepSpacePainter extends CustomPainter {
  final VectorDeepSpaceEngine engine;
  final bool isThrusting;
  final String activeModeLabel;
  final int pendingWalCount;
  final ui.Image? shipSpriteFallback;

  const VectorDeepSpacePainter({
    required this.engine,
    required this.isThrusting,
    required this.activeModeLabel,
    required this.pendingWalCount,
    this.shipSpriteFallback,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = VectorSpaceColors.background;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final scaleX = engine.arenaWidth > 0 ? size.width / engine.arenaWidth : 1.0;
    final scaleY = engine.arenaHeight > 0 ? size.height / engine.arenaHeight : 1.0;

    _paintGrid(canvas, size);
    _paintGravityWells(canvas, scaleX, scaleY);
    _paintProjectiles(canvas, scaleX, scaleY);
    _paintShip(canvas, scaleX, scaleY);
    _paintTelemetryHud(canvas);
  }

  void _paintGrid(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = VectorSpaceColors.gridLine
      ..strokeWidth = 1.0;
    const step = 48.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  void _paintGravityWells(Canvas canvas, double scaleX, double scaleY) {
    final corePaint = Paint()
      ..color = VectorSpaceColors.gravityPurple
      ..style = PaintingStyle.fill;
    final ringPaint = Paint()
      ..color = VectorSpaceColors.gravityPurple.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (final well in engine.gravityWells) {
      final center = Offset(well.x * scaleX, well.y * scaleY);
      final rx = well.proximityRadius * ((scaleX + scaleY) * 0.5);
      canvas.drawCircle(center, 10.0, corePaint);
      canvas.drawCircle(center, rx, ringPaint);
      canvas.drawCircle(center, rx * 0.55, ringPaint);
    }
  }

  void _paintProjectiles(Canvas canvas, double scaleX, double scaleY) {
    final projPaint = Paint()
      ..color = VectorSpaceColors.thrusterTeal
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    for (final p in engine.projectiles) {
      final pos = Offset(p.x * scaleX, p.y * scaleY);
      final tail = Offset(
        pos.dx - math.cos(p.angle) * 10.0,
        pos.dy - math.sin(p.angle) * 10.0,
      );
      canvas.drawLine(tail, pos, projPaint);
    }
  }

  void _paintShip(Canvas canvas, double scaleX, double scaleY) {
    final ship = engine.ship;
    final center = Offset(ship.x * scaleX, ship.y * scaleY);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(ship.rotation);

    if (shipSpriteFallback != null) {
      final img = shipSpriteFallback!;
      paintImage(
        canvas: canvas,
        rect: const Rect.fromLTWH(-16, -16, 32, 32),
        image: img,
        fit: BoxFit.contain,
      );
    } else {
      final hullPaint = Paint()
        ..color = VectorSpaceColors.shipCyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round;

      final hull = Path()
        ..moveTo(16.0, 0.0)
        ..lineTo(-12.0, -10.0)
        ..lineTo(-6.0, 0.0)
        ..lineTo(-12.0, 10.0)
        ..close();
      canvas.drawPath(hull, hullPaint);

      if (isThrusting) {
        final plumePaint = Paint()
          ..color = VectorSpaceColors.thrusterTeal
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0;
        final plume = Path()
          ..moveTo(-8.0, -4.0)
          ..lineTo(-20.0, 0.0)
          ..lineTo(-8.0, 4.0);
        canvas.drawPath(plume, plumePaint);
      }
    }

    canvas.restore();
  }

  void _paintTelemetryHud(Canvas canvas) {
    final hudRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(12, 12, 310, 108),
      const Radius.circular(8),
    );
    canvas.drawRRect(hudRect, Paint()..color = VectorSpaceColors.hudSurface);
    canvas.drawRRect(
      hudRect,
      Paint()
        ..color = VectorSpaceColors.shipCyan.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    final velText = engine.ship.speed.toStringAsFixed(1);
    final degText = engine.ship.rotationDegrees.toStringAsFixed(1);
    final lines = <String>[
      'AGY VECTOR DEEP SPACE · appContext: anti_gravity',
      'Velocity: $velText px/s   Heading: $degText deg',
      'OmniNode Mode: $activeModeLabel   WAL Pending: $pendingWalCount',
      'P2P Mesh Sync: Not wired yet',
      'Multiplayer Lobbies: Not wired yet',
    ];

    final painter = TextPainter(
      text: TextSpan(
        text: lines.join('\n'),
        style: const TextStyle(
          color: VectorSpaceColors.thrusterTeal,
          fontSize: 12,
          height: 1.4,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 294);

    painter.paint(canvas, const Offset(20, 20));
  }

  @override
  bool shouldRepaint(covariant VectorDeepSpacePainter oldDelegate) => true;
}

class _TouchControlsBar extends StatelessWidget {
  final ValueChanged<bool> onLeftChanged;
  final ValueChanged<bool> onRightChanged;
  final ValueChanged<bool> onThrustChanged;
  final ValueChanged<bool> onFireChanged;

  const _TouchControlsBar({
    required this.onLeftChanged,
    required this.onRightChanged,
    required this.onThrustChanged,
    required this.onFireChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            _HoldButton(label: 'ROT -', onChanged: onLeftChanged),
            const SizedBox(width: 8),
            _HoldButton(label: 'ROT +', onChanged: onRightChanged),
          ],
        ),
        Row(
          children: [
            _HoldButton(label: 'THRUST', onChanged: onThrustChanged),
            const SizedBox(width: 8),
            _HoldButton(label: 'FIRE', onChanged: onFireChanged),
          ],
        ),
      ],
    );
  }
}

class _HoldButton extends StatelessWidget {
  final String label;
  final ValueChanged<bool> onChanged;

  const _HoldButton({required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => onChanged(true),
      onPointerUp: (_) => onChanged(false),
      onPointerCancel: (_) => onChanged(false),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: VectorSpaceColors.hudSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: VectorSpaceColors.shipCyan),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: VectorSpaceColors.shipCyan,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
