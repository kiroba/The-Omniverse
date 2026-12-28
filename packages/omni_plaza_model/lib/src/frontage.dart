import 'address.dart';

enum FrontageKind { shop, portal, seedPortal, empty }

/// The storefront at an address. A fixed frontage never rotates.
class Frontage {
  final PlazaAddress address;
  final FrontageKind kind;
  final List<String> variants;
  final bool fixed;

  Frontage({
    required this.address,
    required this.kind,
    required List<String> variants,
    this.fixed = false,
  }) : variants = List.unmodifiable(variants) {
    if (this.variants.isEmpty)
      throw ArgumentError('A frontage needs at least one variant');
    if (this.variants.toSet().length != this.variants.length) {
      throw ArgumentError('Frontage variants must be unique');
    }
  }

  /// Whether this frontage can rotate. RULED Nov 24, 2026: the permanent
  /// set never rotates (ground level, the OmniMind-run first apps, the
  /// desk). So a fixed frontage and every Level 0 frontage hold still.
  bool get rotates => !fixed && address.level != 0;

  /// The Arcade: L0 / Games / R1, fixed (ruled: the Arcade does not rotate).
  /// Side `left` is provisional.
  static final Frontage arcade = Frontage(
    address:
        PlazaAddress(level: 0, avenue: 'games', ring: 1, side: PlazaSide.left),
    kind: FrontageKind.portal,
    variants: const ['arcade'],
    fixed: true,
  );
}

/// One visit. Variants are chosen once, from the seed, when the visit
/// starts, and held until the visit ends. There is no clock, no timer and
/// no setter: the only way to re-pick is a new Visit.
class Visit {
  final int seed;
  final Map<PlazaAddress, String> _choices;

  Visit._(this.seed, this._choices);

  factory Visit.start(int seed, Iterable<Frontage> frontages) {
    final choices = <PlazaAddress, String>{};
    for (final f in frontages) {
      if (choices.containsKey(f.address)) {
        throw ArgumentError('Two frontages at ${f.address}');
      }
      choices[f.address] = pick(seed, f);
    }
    return Visit._(seed, Map.unmodifiable(choices));
  }

  /// Read-only view of every choice made at the start of the visit.
  Map<PlazaAddress, String> get choices => _choices;

  String variantAt(PlazaAddress a) =>
      _choices[a] ??
      (throw ArgumentError.value(
          a.canonical, 'address', 'no frontage in this visit'));

  /// Deterministic pick: (seed, address) -> variant. A recipe, never stored.
  static String pick(int seed, Frontage f) {
    if (!f.rotates || f.variants.length == 1) return f.variants.first;
    return f
        .variants[_fnv1a('$seed|${f.address.canonical}') % f.variants.length];
  }

  static int _fnv1a(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (((h << 24) & 0xffffffff) + h * 0x193) & 0xffffffff;
    }
    return h;
  }
}
