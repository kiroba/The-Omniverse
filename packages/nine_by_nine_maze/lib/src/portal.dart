import 'dart:math';

import 'difficulty.dart';
import 'vec3.dart';

/// What a portal's exit room holds. The gamble is RULED (Kiro,
/// Nov 30): the player does not know which before stepping through.
/// The odds are UNRULED first-pass tuning (see [PortalEngine.safeChance]).
enum PortalExitKind {
  /// No hazard, no creature — a breather past the locked door.
  safe,

  /// A room full of Nightmares — past the door, but into a fight.
  nightmare,
}

/// One portal: an entrance room and an exit room that touch through
/// the maze's thin tissue. One-way: the entrance takes you to the
/// exit, and the exit does not take you back (proposed, UNRULED).
///
/// The destination stays hidden until the portal is used: [exit] and
/// [exitKind] read null while the portal is live, and reveal only
/// after stepping through (RULED, Kiro Nov 30 / Dec 1: no control
/// where you end up).
class Portal {
  Portal({
    required this.entrance,
    required Vec3 exit,
    required PortalExitKind exitKind,
  })  : _exit = exit,
        _exitKind = exitKind;

  /// The room the portal is found in.
  final Vec3 entrance;

  final Vec3 _exit;
  final PortalExitKind _exitKind;
  bool _used = false;

  /// True once stepped through. A used portal is dark; it cannot be
  /// used again (proposed, UNRULED).
  bool get used => _used;

  /// True while the portal can still be stepped through.
  bool get isLive => !_used;

  /// The exit room — hidden (null) until the portal is used.
  Vec3? get exit => _used ? _exit : null;

  /// What the exit room holds — hidden (null) until the portal is used.
  PortalExitKind? get exitKind => _used ? _exitKind : null;
}

/// The outcome of stepping through a portal. The caller applies
/// [hpCost], spends [portalGemsSpent] from the player's inventory,
/// and moves the player to [exit].
class PortalUseResult {
  const PortalUseResult({
    required this.exit,
    required this.exitKind,
    required this.hpCost,
    required this.portalGemsSpent,
  });

  /// The room the player lands in.
  final Vec3 exit;

  /// Whether that room is a breather or a fight — revealed only now.
  final PortalExitKind exitKind;

  /// HP the passage takes (RULED: 10, 15 at Ultimate).
  final int hpCost;

  /// Portal gems spent (RULED: one).
  final int portalGemsSpent;
}

/// The portal engine: the alternate way through for one match.
///
/// Portals are the escape valve for soft-lock pressure (Kiro,
/// Nov 30): found in the architecture, never summoned or aimed, and
/// never free. Stepping through costs one portal gem plus HP —
/// 10 HP, 15 at Ultimate (RULED, Kiro Dec 1). The portal gem is
/// really rare, guarded by the Trap Master, with a very, very rare
/// find outside him (RULED, Kiro Dec 1); this engine only spends
/// the gem, it does not place it.
///
/// Placement (count, entrance/exit rules, visibility) is UNRULED
/// first-pass tuning in the spec, so this slice takes placed portals
/// via [addPortal] and owns the gamble, the cost, and the darkening.
class PortalEngine {
  PortalEngine({required this.band, Random? random})
      : _random = random ?? Random();

  /// The run's difficulty band; sets the HP cost and the odds.
  final DifficultyBand band;

  final Random _random;
  final List<Portal> _portals = [];

  /// HP cost of stepping through (RULED, Kiro Dec 1).
  int get hpCost => band == DifficultyBand.ultimate ? 15 : 10;

  /// Portal gems one passage spends (RULED, Kiro Dec 1).
  static const int portalGemCost = 1;

  /// Chance the exit is a safe room. UNRULED first-pass tuning:
  /// 2 in 3 safe at Novice/Adept, 1 in 2 at Master, 1 in 3 at
  /// Ultimate — at Ultimate the gamble is at its worst.
  double get safeChance => switch (band) {
        DifficultyBand.novice || DifficultyBand.adept => 2 / 3,
        DifficultyBand.master => 1 / 2,
        DifficultyBand.ultimate => 1 / 3,
      };

  /// Portals in this match, in placement order.
  List<Portal> get portals => List.unmodifiable(_portals);

  /// Place a portal from [entrance] to [exit]. When [exitKind] is
  /// omitted the gamble is rolled now, at [safeChance], and stays
  /// hidden until use; pass it only to force an outcome (tests,
  /// scripted rooms).
  Portal addPortal({
    required Vec3 entrance,
    required Vec3 exit,
    PortalExitKind? exitKind,
  }) {
    final portal = Portal(
      entrance: entrance,
      exit: exit,
      exitKind: exitKind ??
          (_random.nextDouble() < safeChance
              ? PortalExitKind.safe
              : PortalExitKind.nightmare),
    );
    _portals.add(portal);
    return portal;
  }

  /// The portal whose entrance is the room at [position], or null.
  Portal? portalAt(Vec3 position) {
    for (final portal in _portals) {
      if (portal.entrance == position) return portal;
    }
    return null;
  }

  /// True while the portal at [position] is live (unused).
  bool isLive(Vec3 position) => portalAt(position)?.isLive ?? false;

  /// Step through the portal at [position].
  ///
  /// Returns null — nothing spent, portal stays live — when there is
  /// no live portal there, the player holds fewer than
  /// [portalGemCost] portal gems, or [currentHp] cannot cover
  /// [hpCost] and leave the player standing. On success the portal
  /// goes dark and the destination is revealed in the result.
  PortalUseResult? usePortal(
    Vec3 position, {
    required int portalGems,
    required int currentHp,
  }) {
    final portal = portalAt(position);
    if (portal == null || !portal.isLive) return null;
    if (portalGems < portalGemCost) return null;
    if (currentHp <= hpCost) return null;
    portal._used = true;
    return PortalUseResult(
      exit: portal._exit,
      exitKind: portal._exitKind,
      hpCost: hpCost,
      portalGemsSpent: portalGemCost,
    );
  }
}
