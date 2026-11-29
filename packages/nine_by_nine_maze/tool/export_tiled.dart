/// Export a fresh 9x9 maze as Tiled JSON for the PUZZLE_VAULT template.
///
/// Usage:
///   dart run tool/export_tiled.dart [--band novice|adept|master|ultimate]
///                                   [--out path]
///
/// Rolls a fresh random maze (fresh random every run, no seed — as ruled)
/// plus its keycard engine, and writes the Tiled map the template's
/// manifest declares (`assets/maps/maze9x9.json`). Default output is
/// `maze9x9.json` in the current directory.
import 'dart:convert';
import 'dart:io';

import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';

void main(List<String> args) {
  var band = DifficultyBand.novice;
  var outPath = 'maze9x9.json';
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--band' && i + 1 < args.length) {
      band = DifficultyBand.values.byName(args[++i]);
    } else if (args[i] == '--out' && i + 1 < args.length) {
      outPath = args[++i];
    } else {
      stderr.writeln(
        'usage: dart run tool/export_tiled.dart '
        '[--band novice|adept|master|ultimate] [--out path]',
      );
      exit(64);
    }
  }
  final maze = MazeGenerator().generate(band: band);
  final keycards = KeycardEngine(maze: maze);
  final json = jsonEncode(maze.toTiledJson(keycards: keycards));
  File(outPath).writeAsStringSync(json);
  stdout.writeln(
    'wrote $outPath (${maze.rooms.length} rooms, band ${band.name})',
  );
}
