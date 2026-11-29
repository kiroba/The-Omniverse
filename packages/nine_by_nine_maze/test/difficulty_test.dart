import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

void main() {
  group('DifficultyBand', () {
    test('each band runs from the previous band ceiling to its own', () {
      expect(DifficultyBand.novice.floorName, 'beginner');
      expect(DifficultyBand.novice.ceilingName, 'novice');
      expect(DifficultyBand.adept.floorName, 'novice');
      expect(DifficultyBand.adept.ceilingName, 'adept');
      expect(DifficultyBand.master.floorName, 'adept');
      expect(DifficultyBand.master.ceilingName, 'master');
      expect(DifficultyBand.ultimate.floorName, 'master');
      expect(DifficultyBand.ultimate.ceilingName, 'ultimate');
    });

    test('hazard multipliers rise with the band', () {
      expect(
        DifficultyBand.novice.hazardMultiplier,
        lessThan(DifficultyBand.adept.hazardMultiplier),
      );
      expect(
        DifficultyBand.adept.hazardMultiplier,
        lessThan(DifficultyBand.master.hazardMultiplier),
      );
      expect(
        DifficultyBand.master.hazardMultiplier,
        lessThan(DifficultyBand.ultimate.hazardMultiplier),
      );
    });

    test('the maze carries the band it was generated under', () {
      for (final band in DifficultyBand.values) {
        final maze = MazeGenerator().generate(band: band);
        expect(maze.band, band);
      }
    });
  });
}
