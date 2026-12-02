import 'dart:convert';

/// Canonical JSON: object keys sorted, no whitespace, integers only (no
/// floats, so bytes never drift), UTF-8. Same bytes in, same bytes out:
/// that is what lets a recipe be hash-anchored on the mesh lane.
String canonicalJson(Object? value) {
  final b = StringBuffer();
  _write(b, value);
  return b.toString();
}

List<int> canonicalJsonBytes(Object? value) =>
    utf8.encode(canonicalJson(value));

void _write(StringBuffer b, Object? v) {
  if (v == null || v is bool || v is int || v is String) {
    b.write(jsonEncode(v));
  } else if (v is List) {
    b.write('[');
    for (var i = 0; i < v.length; i++) {
      if (i > 0) b.write(',');
      _write(b, v[i]);
    }
    b.write(']');
  } else if (v is Map) {
    final keys = v.keys.map((k) {
      if (k is! String)
        throw ArgumentError('Canonical JSON keys must be strings');
      return k;
    }).toList()
      ..sort();
    b.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) b.write(',');
      b.write(jsonEncode(keys[i]));
      b.write(':');
      _write(b, v[keys[i]]);
    }
    b.write('}');
  } else {
    throw ArgumentError(
        'Canonical JSON takes null, bool, int, String, List, Map; got ${v.runtimeType}');
  }
}
