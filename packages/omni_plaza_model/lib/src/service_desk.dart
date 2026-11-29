import 'wiring.dart';

/// The service-desk column at the centre of every level. A landmark, not a
/// frontage: it has no address and never rotates. Its services are UNKNOWN
/// (Kiro to rule), so it carries only an id, its level and a label.
class ServiceDeskColumn {
  static const String id = 'service_desk';
  static const String label = 'Service Desk';

  final int level;
  const ServiceDeskColumn._(this.level);

  factory ServiceDeskColumn.forLevel(int level) {
    if (level < 0) throw ArgumentError.value(level, 'level', 'must be >= 0');
    return ServiceDeskColumn._(level);
  }

  /// Always false. Ruled: the service desk does not rotate.
  bool get rotates => false;

  /// Always false: the column sits at the centre, off every avenue.
  bool get addressable => false;

  WiringStatus get servicesStatus => WiringStatus.notWiredYet;
  String get servicesLabel => notWiredYet;
}
