/// A position inside the 13x13x13 cube: integer coordinates 0..12 on each axis.
///
/// Axis meaning: x runs east/west, y runs north/south, z runs up/down.
class Vec3 {
  const Vec3(this.x, this.y, this.z);

  final int x;
  final int y;
  final int z;

  /// The center cell of the cube.
  static const Vec3 center = Vec3(6, 6, 6);

  /// Chebyshev (max-axis) distance to [other].
  ///
  /// This is what defines the difficulty shells: a cell's shell is its
  /// Chebyshev distance from the center cell.
  int chebyshevDistanceTo(Vec3 other) {
    final dx = (x - other.x).abs();
    final dy = (y - other.y).abs();
    final dz = (z - other.z).abs();
    return dx > dy ? (dx > dz ? dx : dz) : (dy > dz ? dy : dz);
  }

  /// Manhattan (grid-step) distance to [other].
  int manhattanDistanceTo(Vec3 other) =>
      (x - other.x).abs() + (y - other.y).abs() + (z - other.z).abs();

  Vec3 operator +(Vec3 other) => Vec3(x + other.x, y + other.y, z + other.z);

  Vec3 operator -(Vec3 other) => Vec3(x - other.x, y - other.y, z - other.z);

  bool get inBounds => x >= 0 && x < 13 && y >= 0 && y < 13 && z >= 0 && z < 13;

  @override
  bool operator ==(Object other) =>
      other is Vec3 && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => '($x, $y, $z)';
}
