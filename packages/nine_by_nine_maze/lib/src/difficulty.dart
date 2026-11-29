/// Difficulty bands for a 9x9 run.
///
/// A band is a range, not a flat number: a run set to a band starts at the
/// band's floor on the outer shells and climbs to the band's ceiling at the
/// heart. Each band runs from the previous band's ceiling to its own
/// (Novice = beginner -> novice, Adept = novice -> adept, and so on).
///
/// The band is set per run / per instance and holds for the entire run.
/// [hazardMultiplier] scales how trap-dense the maze is: higher bands are
/// more hostile at every shell.
enum DifficultyBand {
  novice('beginner', 'novice', 1.0),
  adept('novice', 'adept', 1.25),
  master('adept', 'master', 1.5),
  ultimate('master', 'ultimate', 1.75);

  const DifficultyBand(this.floorName, this.ceilingName, this.hazardMultiplier);

  /// Difficulty at the outer shells (the floor of the band).
  final String floorName;

  /// Difficulty at the heart (the ceiling of the band).
  final String ceilingName;

  /// Scales the base hazard rate of every shell.
  final double hazardMultiplier;
}
