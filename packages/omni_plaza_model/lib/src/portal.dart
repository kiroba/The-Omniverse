import 'address.dart';
import 'frontage.dart';
import 'wiring.dart';

enum PortalKind {
  /// In-house game mounted inside the Plaza (ruled: embed in-app, in-house only).
  inApp,

  /// Travel to a separate world (9x9 is a cabinet door that links out).
  linkOut,

  /// A linked outside app, shown as a permanent portal.
  external,

  /// Reserved for apps Kiro creates that OmniMind runs.
  seed,

  /// Hub Link. A labelled stub in S3: carries no identity or data.
  hubLink,
}

/// A portal. `target` is opaque here; launching belongs to S3.3/S3.5.
class PortalRecord {
  final String id;
  final PlazaAddress? address;
  final String target;
  final PortalKind kind;
  final String label;
  final bool inHouse;
  final WiringStatus status;

  PortalRecord({
    required this.id,
    required this.address,
    required this.target,
    required this.kind,
    required this.label,
    required this.inHouse,
    this.status = WiringStatus.wired,
  }) {
    if (id.isEmpty || target.isEmpty)
      throw ArgumentError('Portal id and target are required');
    if (kind == PortalKind.inApp && !inHouse) {
      throw ArgumentError('inApp portals are in-house only');
    }
    if (kind == PortalKind.external && inHouse) {
      throw ArgumentError('external portals are outside apps');
    }
    if (kind == PortalKind.hubLink) {
      if (status != WiringStatus.notWiredYet) {
        throw ArgumentError(
            'Hub Link is a stub in S3: status must be notWiredYet');
      }
    } else if (address == null) {
      throw ArgumentError('Only Hub Link may have no address');
    }
  }

  /// What the UI shows.
  String get displayLabel =>
      status == WiringStatus.wired ? label : '$label: $notWiredYet';

  /// Brawler cabinet inside the Arcade.
  static final PortalRecord brawler = PortalRecord(
    id: 'plaza_brawler',
    address: Frontage.arcade.address,
    target: 'inhouse:plaza_brawler',
    kind: PortalKind.inApp,
    label: 'Plaza Brawler',
    inHouse: true,
  );

  /// 9x9 cabinet door: links out to the separate 9x9 world.
  static final PortalRecord nineByNine = PortalRecord(
    id: 'nine_by_nine',
    address: Frontage.arcade.address,
    target: 'world:9x9',
    kind: PortalKind.linkOut,
    label: '9x9',
    inHouse: true,
  );

  /// Hub Link stub.
  static final PortalRecord hubLink = PortalRecord(
    id: 'hub_link',
    address: null,
    target: 'hub:link',
    kind: PortalKind.hubLink,
    label: 'Hub Link',
    inHouse: true,
    status: WiringStatus.notWiredYet,
  );

  /// The S3.1 seed set.
  static final List<PortalRecord> s3 =
      List.unmodifiable([brawler, nineByNine, hubLink]);
}
