import 'dart:math' as math;

/// Pure Dart 2D vector helper with zero Flutter or dart:ui imports.
class Vec2 {
  final double x;
  final double y;

  const Vec2(this.x, this.y);

  double get magnitude => math.sqrt(x * x + y * y);

  Vec2 operator +(Vec2 other) => Vec2(x + other.x, y + other.y);
  Vec2 operator -(Vec2 other) => Vec2(x - other.x, y - other.y);
  Vec2 operator *(double scalar) => Vec2(x * scalar, y * scalar);
}

/// Mutable sub-pixel kinematic state of the player ship.
class ShipState {
  double x;
  double y;
  double vx;
  double vy;

  /// Heading angle in radians.
  double rotation;

  /// Angular velocity in radians per second.
  double angularVelocity;

  ShipState({
    this.x = 0.0,
    this.y = 0.0,
    this.vx = 0.0,
    this.vy = 0.0,
    this.rotation = 0.0,
    this.angularVelocity = 0.0,
  });

  double get speed => math.sqrt(vx * vx + vy * vy);

  double get rotationDegrees {
    final deg = (rotation * 180.0 / math.pi) % 360.0;
    return deg < 0 ? deg + 360.0 : deg;
  }

  ShipState copy() => ShipState(
        x: x,
        y: y,
        vx: vx,
        vy: vy,
        rotation: rotation,
        angularVelocity: angularVelocity,
      );
}

/// Gravitational singularity well exerting radial attraction on the ship.
class GravityWell {
  final String id;
  final double x;
  final double y;
  final double mass;
  final double gravitationalConstant;
  final double softening;
  final double proximityRadius;

  const GravityWell({
    required this.id,
    required this.x,
    required this.y,
    required this.mass,
    this.gravitationalConstant = 1.0,
    this.softening = 400.0,
    this.proximityRadius = 90.0,
  });

  /// Radial gravitational acceleration vector toward this singularity:
  /// a_grav = (G * M / (r^2 + epsilon)) * r_hat
  Vec2 accelerationAt(double px, double py) {
    final dx = x - px;
    final dy = y - py;
    final r2 = dx * dx + dy * dy;
    final r = math.sqrt(r2);
    if (r == 0.0) return const Vec2(0.0, 0.0);
    final mag = (gravitationalConstant * mass) / (r2 + softening);
    return Vec2((dx / r) * mag, (dy / r) * mag);
  }

  bool containsPoint(double px, double py) {
    final dx = x - px;
    final dy = y - py;
    return (dx * dx + dy * dy) <= (proximityRadius * proximityRadius);
  }
}

/// Pure Dart projectile entity spawned by SHIP_FIRE actions.
class Projectile {
  final String id;
  double x;
  double y;
  final double vx;
  final double vy;
  final double angle;
  double remainingLifeSeconds;

  Projectile({
    required this.id,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.angle,
    this.remainingLifeSeconds = 2.0,
  });
}

/// Control inputs sampled for a single simulation tick.
class VectorDeepSpaceInput {
  final bool thrusting;

  /// -1.0 = counter-clockwise, 0.0 = none, +1.0 = clockwise.
  final double turnDirection;
  final bool firing;

  const VectorDeepSpaceInput({
    this.thrusting = false,
    this.turnDirection = 0.0,
    this.firing = false,
  });
}

/// Deterministic events emitted by a single 60 Hz physics tick.
class PhysicsStepEvents {
  final bool didThrust;
  final Projectile? firedProjectile;
  final List<GravityWell> enteredWells;

  const PhysicsStepEvents({
    this.didThrust = false,
    this.firedProjectile,
    this.enteredWells = const <GravityWell>[],
  });
}

/// Pure Dart 60 Hz zero-G inertial physics engine for Anti-Gravity (AGY).
///
/// Strictly contains zero Flutter and zero `dart:ui` imports so simulation
/// logic remains deterministic and unit-testable in standalone Dart VMs.
class VectorDeepSpaceEngine {
  static const double fixedHz = 60.0;
  static const double fixedDt = 1.0 / fixedHz;
  static const double defaultDrag = 0.98;

  final double arenaWidth;
  final double arenaHeight;
  final double thrustPower;
  final double angularTorque;
  final double angularDamping;
  final double dragCoefficient;
  final double projectileSpeed;
  final double fireCooldownSeconds;

  final ShipState ship;
  final List<GravityWell> gravityWells;
  final List<Projectile> projectiles = <Projectile>[];

  final Set<String> _insideWellIds = <String>{};
  double _accumulator = 0.0;
  double _fireCooldownRemaining = 0.0;
  int _projectileCounter = 0;
  int _tickCount = 0;

  VectorDeepSpaceEngine({
    this.arenaWidth = 800.0,
    this.arenaHeight = 600.0,
    this.thrustPower = 14.0,
    this.angularTorque = 18.0,
    this.angularDamping = 0.88,
    this.dragCoefficient = defaultDrag,
    this.projectileSpeed = 480.0,
    this.fireCooldownSeconds = 0.16,
    ShipState? initialShip,
    List<GravityWell>? gravityWells,
  })  : ship = initialShip ?? ShipState(x: 200.0, y: 300.0),
        gravityWells = gravityWells ??
            const <GravityWell>[
              GravityWell(
                id: 'singularity_alpha',
                x: 400.0,
                y: 300.0,
                mass: 180000.0,
                softening: 600.0,
                proximityRadius: 95.0,
              ),
            ];

  int get tickCount => _tickCount;

  /// Advances the simulation using a fixed 60 Hz accumulator for frame-rate
  /// independent determinism.
  List<PhysicsStepEvents> advance(double elapsedSeconds, VectorDeepSpaceInput input) {
    final clamped = elapsedSeconds.clamp(0.0, 0.25);
    _accumulator += clamped;
    final emitted = <PhysicsStepEvents>[];
    while (_accumulator >= fixedDt) {
      _accumulator -= fixedDt;
      emitted.add(step(input));
    }
    return emitted;
  }

  /// Executes exactly one deterministic 60 Hz physics tick.
  PhysicsStepEvents step(VectorDeepSpaceInput input) {
    _tickCount++;

    // 1. Rotational torque and angular momentum dampening.
    if (input.turnDirection != 0.0) {
      ship.angularVelocity += input.turnDirection.clamp(-1.0, 1.0) * angularTorque * fixedDt * 60.0;
    }
    ship.angularVelocity *= angularDamping;
    ship.rotation += ship.angularVelocity * fixedDt;

    // 2. Linear thrust along current heading.
    var didThrust = false;
    if (input.thrusting) {
      ship.vx += math.cos(ship.rotation) * thrustPower;
      ship.vy += math.sin(ship.rotation) * thrustPower;
      didThrust = true;
    }

    // 3. Gravitational singularity field attraction.
    final entered = <GravityWell>[];
    for (final well in gravityWells) {
      final grav = well.accelerationAt(ship.x, ship.y);
      ship.vx += grav.x;
      ship.vy += grav.y;

      final isInside = well.containsPoint(ship.x, ship.y);
      if (isInside && !_insideWellIds.contains(well.id)) {
        _insideWellIds.add(well.id);
        entered.add(well);
      } else if (!isInside) {
        _insideWellIds.remove(well.id);
      }
    }

    // 4. Inertial velocity drag (0.98 per tick).
    ship.vx *= dragCoefficient;
    ship.vy *= dragCoefficient;

    // 5. Sub-pixel position integration with toroidal wraparound.
    ship.x = _wrap(ship.x + ship.vx * fixedDt, arenaWidth);
    ship.y = _wrap(ship.y + ship.vy * fixedDt, arenaHeight);

    // 6. Projectile cooldown and firing.
    if (_fireCooldownRemaining > 0.0) {
      _fireCooldownRemaining = math.max(0.0, _fireCooldownRemaining - fixedDt);
    }

    Projectile? fired;
    if (input.firing && _fireCooldownRemaining == 0.0) {
      _projectileCounter++;
      final id = 'proj_${_tickCount}_$_projectileCounter';
      final cosA = math.cos(ship.rotation);
      final sinA = math.sin(ship.rotation);
      fired = Projectile(
        id: id,
        x: ship.x + cosA * 18.0,
        y: ship.y + sinA * 18.0,
        vx: ship.vx + cosA * projectileSpeed,
        vy: ship.vy + sinA * projectileSpeed,
        angle: ship.rotation,
      );
      projectiles.add(fired);
      _fireCooldownRemaining = fireCooldownSeconds;
    }

    // 7. Update active projectiles.
    for (var i = projectiles.length - 1; i >= 0; i--) {
      final p = projectiles[i];
      p.x = _wrap(p.x + p.vx * fixedDt, arenaWidth);
      p.y = _wrap(p.y + p.vy * fixedDt, arenaHeight);
      p.remainingLifeSeconds -= fixedDt;
      if (p.remainingLifeSeconds <= 0.0) {
        projectiles.removeAt(i);
      }
    }

    return PhysicsStepEvents(
      didThrust: didThrust,
      firedProjectile: fired,
      enteredWells: entered,
    );
  }

  static double _wrap(double value, double extent) {
    if (extent <= 0.0) return value;
    var wrapped = value % extent;
    if (wrapped < 0.0) wrapped += extent;
    return wrapped;
  }
}
