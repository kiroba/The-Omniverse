// The nine tests from S3.1 Model Spec (draft) 2026-11-29, section 4.
import 'dart:io';

import 'package:omni_plaza_model/omni_plaza_model.dart';
import 'package:test/test.dart';

HaloSpec fixtureSpec() =>
    HaloSpec(baseModelId: 'halo_test', version: 2, slots: [
      CustomizationSlot.choice('hair', ['short', 'long', 'none']),
      CustomizationSlot.color('primary', defaultValue: 0xFF3366CC),
      CustomizationSlot.slider('height', 0, 100, defaultValue: 50),
    ]);

LocalPlayer player(int n) => LocalPlayer(
    id: 'p$n', displayName: 'Player $n', halo: HaloRecipe(HaloSpec.s3Default));

void main() {
  test(
      '1. addresses round-trip through the canonical string; bad strings rejected',
      () {
    final layout = PlazaLayout(levelCount: 3, ringCount: 4);
    var count = 0;
    for (final a in layout.allAddresses()) {
      expect(PlazaAddress.parse(a.canonical), a);
      expect(PlazaAddress.parse(a.canonical).canonical, a.canonical);
      count++;
    }
    expect(count, 3 * 12 * 4 * 2);
    expect(
        PlazaAddress.parse('L0/games/R1/left').canonical, 'L0/games/R1/left');
    for (final bad in [
      '',
      'L0/games/R1',
      'L-1/games/R1/left',
      'L0/games/R0/left',
      'L01/games/R1/left',
      'L0/Games/R1/left',
      'L0/games/R1/up',
      'l0/games/r1/left',
      ' L0/games/R1/left',
      'L0/games/R1/left/',
      'L0//R1/left',
    ]) {
      expect(() => PlazaAddress.parse(bad), throwsFormatException, reason: bad);
    }
    final s3 = PlazaLayout.s3;
    expect(s3.contains(PlazaAddress.parse('L0/games/R1/right')), isTrue);
    expect(s3.contains(PlazaAddress.parse('L1/games/R1/left')), isFalse);
    expect(s3.contains(PlazaAddress.parse('L0/games/R2/left')), isFalse);
    expect(s3.contains(PlazaAddress.parse('L0/bakery/R1/left')), isFalse);
    expect(() => s3.check(PlazaAddress.parse('L1/games/R1/left')),
        throwsArgumentError);
  });

  test('2. exactly 12 avenues per level, stable ids and order', () {
    final t = AvenueTable.s3;
    for (var level = 0; level < 5; level++) {
      final avs = t.forLevel(level);
      expect(avs.length, 12);
      // Dec 26, 2026: the 11 placeholders got their Nov 30 names. `games`
      // is unchanged; avenue_02..avenue_12 map 1:1 by index (legacyIds).
      expect(avs.map((a) => a.id).toList(), [
        'games',
        'social',
        'video',
        'market',
        'creator',
        'events',
        'skills',
        'companions',
        'music',
        'items',
        'worlds',
        'style',
      ]);
      expect(avs.map((a) => a.index).toList(), List.generate(12, (i) => i));
    }
    expect(t.byId('games').label, 'Games Ave');
    for (var n = 2; n <= 12; n++) {
      final legacy = 'avenue_${n.toString().padLeft(2, '0')}';
      expect(t.byIdOrLegacy(legacy).index, n - 1, reason: legacy);
      expect(t.has(legacy), isFalse, reason: 'legacy ids are not members');
    }
    expect(() => t.avenues.add(t.avenues.first), throwsUnsupportedError);
    expect(() => AvenueTable(t.avenues.take(11).toList()), throwsArgumentError);
  });

  test('3. the Arcade resolves to L0/Games/R1 and is fixed', () {
    final a = Frontage.arcade;
    expect(a.address.level, 0);
    expect(a.address.avenue, AvenueTable.gamesId);
    expect(a.address.ring, 1);
    expect(a.address.canonical, startsWith('L0/games/R1/'));
    expect(a.fixed, isTrue);
    expect(PlazaLayout.s3.contains(a.address), isTrue);
  });

  test(
      '4. variants hold within a visit, re-pick on a new visit; fixed things never change',
      () {
    final layout = PlazaLayout(levelCount: 2, ringCount: 3);
    final frontages = [
      Frontage.arcade,
      for (final addr in layout.allAddresses())
        if (addr != Frontage.arcade.address)
          Frontage(
              address: addr,
              kind: FrontageKind.shop,
              variants: ['a', 'b', 'c', 'd', 'e']),
    ];
    final v1 = Visit.start(42, frontages);
    final v1again = Visit.start(42, frontages);
    for (final f in frontages) {
      final first = v1.variantAt(f.address);
      for (var i = 0; i < 3; i++) {
        expect(v1.variantAt(f.address), first);
      }
      expect(v1again.variantAt(f.address), first,
          reason: 'same seed, same pick');
    }
    var differs = false;
    for (var seed = 43; seed < 53 && !differs; seed++) {
      final v2 = Visit.start(seed, frontages);
      differs = frontages
          .any((f) => v2.variantAt(f.address) != v1.variantAt(f.address));
    }
    expect(differs, isTrue, reason: 'a new visit re-picks');
    for (var seed = 0; seed < 200; seed++) {
      expect(Visit.start(seed, frontages).variantAt(Frontage.arcade.address),
          'arcade');
    }
    final desk = ServiceDeskColumn.forLevel(0);
    expect(desk.rotates, isFalse);
    expect(desk.addressable, isFalse);
    expect(desk.servicesLabel, notWiredYet);
  });

  test('5. no API changes a variant mid-visit', () {
    final f = Frontage(
        address: PlazaAddress.parse('L0/avenue_02/R1/left'),
        kind: FrontageKind.shop,
        variants: ['a', 'b']);
    final v = Visit.start(7, [Frontage.arcade, f]);
    expect(() => v.choices[f.address] = 'b', throwsUnsupportedError);
    expect(() => v.choices.remove(f.address), throwsUnsupportedError);
    expect(() => v.choices.clear(), throwsUnsupportedError);
    expect(() => f.variants.add('c'), throwsUnsupportedError);
    // The only way to re-pick is Visit.start; the old visit is untouched.
    final before = v.variantAt(f.address);
    Visit.start(8, [Frontage.arcade, f]);
    expect(v.variantAt(f.address), before);
    expect(() => Visit.start(1, [Frontage.arcade, Frontage.arcade]),
        throwsArgumentError);
  });

  test(
      '6. portal records validate kinds; Brawler inApp, 9x9 linkOut, Hub Link stub',
      () {
    expect(PortalRecord.brawler.kind, PortalKind.inApp);
    expect(PortalRecord.brawler.inHouse, isTrue);
    expect(PortalRecord.brawler.address, Frontage.arcade.address);
    expect(PortalRecord.nineByNine.kind, PortalKind.linkOut);
    expect(PortalRecord.nineByNine.target, 'world:9x9');
    expect(PortalRecord.hubLink.kind, PortalKind.hubLink);
    expect(PortalRecord.hubLink.status, WiringStatus.notWiredYet);
    expect(PortalRecord.hubLink.displayLabel, 'Hub Link: Not wired yet');
    expect(PortalRecord.s3.length, 3);
    final addr = Frontage.arcade.address;
    expect(
        () => PortalRecord(
            id: 'x',
            address: addr,
            target: 't',
            kind: PortalKind.inApp,
            label: 'X',
            inHouse: false),
        throwsArgumentError,
        reason: 'inApp is in-house only');
    expect(
        () => PortalRecord(
            id: 'x',
            address: null,
            target: 't',
            kind: PortalKind.linkOut,
            label: 'X',
            inHouse: true),
        throwsArgumentError,
        reason: 'only Hub Link may lack an address');
    expect(
        () => PortalRecord(
            id: 'h',
            address: null,
            target: 'hub',
            kind: PortalKind.hubLink,
            label: 'H',
            inHouse: true),
        throwsArgumentError,
        reason: 'Hub Link must stay a stub');
    expect(
        () => PortalRecord(
            id: 'e',
            address: addr,
            target: 't',
            kind: PortalKind.external,
            label: 'E',
            inHouse: true),
        throwsArgumentError,
        reason: 'external means an outside app');
  });

  test(
      '7. HaloRecipe rejects out-of-range values; canonical JSON round-trips byte for byte',
      () {
    final spec = fixtureSpec();
    final r = HaloRecipe(spec,
        values: {'hair': 'long', 'primary': 0xFF00FF00, 'height': 72}, seed: 9);
    final json = r.toCanonicalJson();
    expect(json,
        '{"base":"halo_test","kind":"halo_variant","lane":"mesh","params":{"hair":"long","height":72,"primary":4278255360},"seed":9,"v":2}');
    final back = HaloRecipe.fromCanonicalJson(json, spec);
    expect(back.toCanonicalJson(), json);
    expect(canonicalJsonBytes(back.toJson()), canonicalJsonBytes(r.toJson()));
    expect(HaloRecipe(spec).toCanonicalJson(),
        '{"base":"halo_test","kind":"halo_variant","lane":"mesh","params":{},"v":2}');
    expect(back.valueFor(spec.slot('height')!), 72);
    expect(HaloRecipe(spec).valueFor(spec.slot('height')!), 50);
    expect(() => HaloRecipe(spec, values: {'hair': 'mohawk'}),
        throwsArgumentError);
    expect(
        () => HaloRecipe(spec, values: {'height': 101}), throwsArgumentError);
    expect(() => HaloRecipe(spec, values: {'height': -1}), throwsArgumentError);
    expect(() => HaloRecipe(spec, values: {'primary': 0x100000000}),
        throwsArgumentError);
    expect(
        () => HaloRecipe(spec, values: {'wings': 'yes'}), throwsArgumentError);
    expect(
        () => HaloRecipe.fromCanonicalJson(
            json.replaceAll('"v":2', '"v":1'), spec),
        throwsFormatException);
    expect(
        () => HaloRecipe.fromCanonicalJson(json.replaceAll('72', '172'), spec),
        throwsArgumentError);
    expect(() => canonicalJson({'x': 1.5}), throwsArgumentError,
        reason: 'no floats');
    expect(HaloSpec.s3Default.slotsStatus, WiringStatus.notWiredYet);
    // A recipe, not an asset: only base, version, seed and params.
    expect(r.toJson().keys.toSet(),
        {'kind', 'lane', 'base', 'v', 'seed', 'params'});
  });

  test('8. LocalPlayers takes 1 to 5 and rejects a 6th', () {
    expect(() => LocalPlayers([]), throwsArgumentError);
    for (var n = 1; n <= 5; n++) {
      expect(LocalPlayers([for (var i = 1; i <= n; i++) player(i)]).length, n);
    }
    final five = LocalPlayers([for (var i = 1; i <= 5; i++) player(i)]);
    expect(five.isFull, isTrue);
    expect(() => five.add(player(6)), throwsStateError);
    expect(() => LocalPlayers([for (var i = 1; i <= 6; i++) player(i)]),
        throwsStateError);
    final one = LocalPlayers([player(1)]);
    expect(() => one.add(player(1)), throwsArgumentError);
    expect(() => one.remove('p1'), throwsStateError);
  });

  test('9. purity: no Flutter or dart:ui imports, no runtime dependencies', () {
    final libFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(libFiles, isNotEmpty);
    final banned = RegExp(
        r'''import\s+['"](package:flutter|dart:ui|package:flutter_scene)''');
    for (final f in libFiles) {
      expect(banned.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
        RegExp(r'^dependencies:', multiLine: true).hasMatch(pubspec), isFalse,
        reason: 'no runtime dependencies');
    expect(pubspec.contains('flutter'), isTrue,
        reason: 'only the comment saying flutter_scene is not a dependency');
    expect(RegExp(r'^\s+flutter', multiLine: true).hasMatch(pubspec), isFalse);
  });
}
