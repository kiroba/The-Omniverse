import 'halo.dart';

/// A local player on this device. Display name only: no other PII.
class LocalPlayer {
  final String id;
  final String displayName;
  final HaloRecipe halo;

  LocalPlayer(
      {required this.id, required this.displayName, required this.halo}) {
    if (id.isEmpty) throw ArgumentError('Player id is required');
    if (displayName.trim().isEmpty)
      throw ArgumentError('Display name is required');
  }
}

/// Up to five players on one device, no network presence (ruled).
/// Exactly-5 vs up-to-5 is UNKNOWN; this takes 1..5 and rejects a 6th.
class LocalPlayers {
  static const int maxPlayers = 5;

  final List<LocalPlayer> _players;

  LocalPlayers(List<LocalPlayer> players) : _players = [] {
    if (players.isEmpty) throw ArgumentError('At least one local player');
    players.forEach(add);
  }

  List<LocalPlayer> get players => List.unmodifiable(_players);
  int get length => _players.length;
  bool get isFull => _players.length >= maxPlayers;

  void add(LocalPlayer p) {
    if (isFull)
      throw StateError('A device holds at most $maxPlayers local players');
    if (_players.any((x) => x.id == p.id))
      throw ArgumentError('Duplicate player id ${p.id}');
    _players.add(p);
  }

  /// Removing the last player is refused: a Plaza session needs one.
  void remove(String id) {
    if (_players.length == 1 && _players.first.id == id) {
      throw StateError('At least one local player');
    }
    _players.removeWhere((x) => x.id == id);
  }
}
