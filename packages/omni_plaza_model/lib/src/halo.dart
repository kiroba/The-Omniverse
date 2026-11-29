import 'dart:convert';

import 'canonical_json.dart';
import 'wiring.dart';

enum SlotType { choice, color, slider }

/// One customization slot. Integers only, so canonical JSON stays exact.
class CustomizationSlot {
  final String id;
  final SlotType type;

  /// For [SlotType.choice].
  final List<String> choices;

  /// For [SlotType.slider]: inclusive range. Colours are ARGB 0..0xFFFFFFFF.
  final int min;
  final int max;
  final Object defaultValue;

  CustomizationSlot.choice(this.id, List<String> choices,
      {String? defaultValue})
      : type = SlotType.choice,
        choices = List.unmodifiable(choices),
        min = 0,
        max = 0,
        defaultValue = defaultValue ?? (choices.isEmpty ? '' : choices.first) {
    if (this.choices.isEmpty)
      throw ArgumentError('Choice slot $id needs choices');
    if (!accepts(this.defaultValue)) throw ArgumentError('Bad default for $id');
  }

  CustomizationSlot.color(this.id, {int defaultValue = 0xFFFFFFFF})
      : type = SlotType.color,
        choices = const [],
        min = 0,
        max = 0xFFFFFFFF,
        defaultValue = defaultValue {
    if (!accepts(this.defaultValue)) throw ArgumentError('Bad default for $id');
  }

  CustomizationSlot.slider(this.id, this.min, this.max, {int? defaultValue})
      : type = SlotType.slider,
        choices = const [],
        defaultValue = defaultValue ?? min {
    if (min > max) throw ArgumentError('Slider $id: min > max');
    if (!accepts(this.defaultValue)) throw ArgumentError('Bad default for $id');
  }

  bool accepts(Object? v) {
    switch (type) {
      case SlotType.choice:
        return v is String && choices.contains(v);
      case SlotType.color:
      case SlotType.slider:
        return v is int && v >= min && v <= max;
    }
  }
}

/// The defined Halo and its customization catalog (create-a-character).
/// Data only: no meshes, no textures.
class HaloSpec {
  final String baseModelId;
  final int version;
  final List<CustomizationSlot> slots;

  HaloSpec(
      {required this.baseModelId,
      required this.version,
      required List<CustomizationSlot> slots})
      : slots = List.unmodifiable(slots) {
    if (baseModelId.isEmpty) throw ArgumentError('baseModelId is required');
    if (version < 1) throw ArgumentError('version must be >= 1');
    if (this.slots.map((s) => s.id).toSet().length != this.slots.length) {
      throw ArgumentError('Slot ids must be unique');
    }
  }

  /// S3 default Halo. The slot list is UNKNOWN (Kiro to rule), so it ships
  /// with no slots rather than invented ones.
  static final HaloSpec s3Default =
      HaloSpec(baseModelId: 'halo_base', version: 1, slots: const []);

  WiringStatus get slotsStatus =>
      slots.isEmpty ? WiringStatus.notWiredYet : WiringStatus.wired;

  CustomizationSlot? slot(String id) {
    for (final s in slots) {
      if (s.id == id) return s;
    }
    return null;
  }
}

/// A player's Halo as a §12 variant recipe: base + seed + parameters.
/// Never a stored asset. Its canonical JSON is what rides the mesh lane
/// (ruled Nov 29: Halo customization IS a §12 variant).
class HaloRecipe {
  static const String recipeKind = 'halo_variant';

  /// Ruled: Halo variants ride the mesh lane.
  static const String lane = 'mesh';

  final String baseModelId;
  final int specVersion;

  /// Optional §12 seed for OmniMind extrapolation. Omitted from JSON when null.
  final int? seed;
  final Map<String, Object> values;

  HaloRecipe._(
      this.baseModelId, this.specVersion, this.seed, Map<String, Object> values)
      : values = Map.unmodifiable(values);

  /// Builds a recipe and rejects any value the spec does not allow.
  factory HaloRecipe(HaloSpec spec,
      {Map<String, Object> values = const {}, int? seed}) {
    for (final e in values.entries) {
      final s = spec.slot(e.key);
      if (s == null)
        throw ArgumentError.value(
            e.key, 'slot', 'not in ${spec.baseModelId} v${spec.version}');
      if (!s.accepts(e.value))
        throw ArgumentError.value(e.value, e.key, 'out of range');
    }
    return HaloRecipe._(spec.baseModelId, spec.version, seed, values);
  }

  /// Value for a slot, falling back to the slot default.
  Object valueFor(CustomizationSlot s) => values[s.id] ?? s.defaultValue;

  Map<String, Object?> toJson() => {
        'kind': recipeKind,
        'lane': lane,
        'base': baseModelId,
        'v': specVersion,
        if (seed != null) 'seed': seed,
        'params': values,
      };

  String toCanonicalJson() => canonicalJson(toJson());

  /// Parses and re-validates against [spec]. Unknown kinds, other bases or
  /// versions, unknown slots and out-of-range values are rejected.
  factory HaloRecipe.fromCanonicalJson(String s, HaloSpec spec) {
    final j = jsonDecode(s);
    if (j is! Map<String, dynamic>)
      throw const FormatException('Halo recipe must be an object');
    if (j['kind'] != recipeKind) throw FormatException('Not a halo recipe', s);
    if (j['lane'] != lane) throw FormatException('Wrong lane', s);
    if (j['base'] != spec.baseModelId || j['v'] != spec.version) {
      throw FormatException('Recipe is for another Halo spec', s);
    }
    final params = j['params'];
    if (params is! Map<String, dynamic>)
      throw FormatException('params must be an object', s);
    final seed = j['seed'];
    if (seed != null && seed is! int)
      throw FormatException('seed must be an int', s);
    return HaloRecipe(spec,
        values: params.map((k, v) => MapEntry(k, v as Object)),
        seed: seed as int?);
  }
}
