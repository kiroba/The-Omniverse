import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../lib/game/vector_deep_space_physics.dart';
import '../lib/net/omni_node_wiring-v2.dart';

int _passed = 0;
int _failed = 0;

void _expect(bool condition, String message) {
  if (!condition) {
    throw AssertionError('Assertion failed: $message');
  }
}

void _expectEqual(Object? actual, Object? expected, String message) {
  if (actual != expected) {
    throw AssertionError('$message\n  expected: $expected\n  actual:   $actual');
  }
}

void _expectNear(double actual, double expected, double eps, String message) {
  if ((actual - expected).abs() > eps) {
    throw AssertionError('$message (expected $expected ± $eps, got $actual)');
  }
}

Future<void> _test(String name, FutureOr<void> Function() body) async {
  try {
    await body();
    _passed++;
    stdout.writeln('PASS: $name');
  } catch (e, st) {
    _failed++;
    stderr.writeln('FAIL: $name\n  $e\n$st');
  }
}

Future<void> main() async {
  await _test('Pure Dart & Zero-JS compliance check on game and net layers', () {
    final gameSrc = File('apps/anti_gravity/lib/game/vector_deep_space_physics.dart').readAsStringSync();
    final netSrc = File('apps/anti_gravity/lib/net/omni_node_wiring-v2.dart').readAsStringSync();
    final uiSrc = File('apps/anti_gravity/lib/vector_deep_space_flutter_engine.dart').readAsStringSync();

    _expect(!RegExp(r'''import\s+['"]package:flutter''').hasMatch(gameSrc), 'lib/game must not import flutter');
    _expect(!RegExp(r'''import\s+['"]dart:ui''').hasMatch(gameSrc), 'lib/game must not import dart:ui');
    _expect(!RegExp(r'''import\s+['"]package:flutter''').hasMatch(netSrc), 'lib/net must not import flutter');
    _expect(!RegExp(r'''import\s+['"]dart:ui''').hasMatch(netSrc), 'lib/net must not import dart:ui');

    for (final src in [gameSrc, netSrc, uiSrc]) {
      _expect(!src.contains('webview'), 'No webview allowed');
      _expect(!src.contains('Phaser'), 'No Phaser allowed');
      _expect(!src.contains('dart:js'), 'No dart:js allowed');
    }
  });

  await _test('PureSha256 matches FIPS 180-4 test vectors', () {
    _expectEqual(
      PureSha256.hex(utf8.encode('')),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      'SHA-256 empty string',
    );
    _expectEqual(
      PureSha256.hex(utf8.encode('abc')),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      'SHA-256 abc',
    );
    _expectEqual(
      PureSha256.hex(utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      'SHA-256 448-bit',
    );
  });

  await _test('Canonical JSON and SHA-256 event id match omni_core_ui Python parity vector', () {
    const pub = '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8';
    const tsMs = 1793042651190;
    const prev = '0x0000000000000000000000000000000000000000000000000000000000000000';
    final struct = <String, dynamic>{
      'action': 'KICKBACK_POST',
      'author_pubkey': pub,
      'payload': <String, dynamic>{
        'text': 'h\u00e9llo KickBack \u{1F600}',
        'kind': 'post',
        'n': 2,
      },
      'previous_hash': prev,
      'ts': tsMs,
    };
    final encoded = canonicalJson(struct);
    _expectEqual(
      encoded,
      r'{"action":"KICKBACK_POST","author_pubkey":"03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8","payload":{"kind":"post","n":2,"text":"h\u00e9llo KickBack \ud83d\ude00"},"previous_hash":"0x0000000000000000000000000000000000000000000000000000000000000000","ts":1793042651190}',
      'Canonical JSON parity',
    );
    _expectEqual(
      '0x${PureSha256.hex(utf8.encode(encoded))}',
      '0x132870265f26f459f00a3efca42d557a1c5210ac0dc4c69582af6d3f6570f596',
      'Canonical event_id parity',
    );
  });

  await _test('Zero-G physics: thrust, 0.98 drag, and gravity well radial acceleration', () {
    final engine = VectorDeepSpaceEngine(
      arenaWidth: 1000.0,
      arenaHeight: 1000.0,
      thrustPower: 10.0,
      dragCoefficient: 0.98,
      initialShip: ShipState(x: 100.0, y: 100.0, rotation: 0.0),
      gravityWells: const [],
    );

    final s1 = engine.step(const VectorDeepSpaceInput(thrusting: true));
    _expect(s1.didThrust, 'didThrust should be true');
    _expectNear(engine.ship.vx, 10.0 * 0.98, 1e-9, 'vx after thrust + 0.98 drag');
    _expectNear(engine.ship.vy, 0.0, 1e-9, 'vy remains 0 along rotation=0');

    final s2 = engine.step(const VectorDeepSpaceInput(thrusting: false));
    _expect(!s2.didThrust, 'didThrust should be false');
    _expectNear(engine.ship.vx, 10.0 * 0.98 * 0.98, 1e-9, 'vx decays by 0.98 per tick');

    // Verify gravitational singularity acceleration: a_grav = G*M/(r^2 + eps) * r_hat
    final gravEngine = VectorDeepSpaceEngine(
      arenaWidth: 1000.0,
      arenaHeight: 1000.0,
      dragCoefficient: 1.0,
      initialShip: ShipState(x: 300.0, y: 300.0),
      gravityWells: const [
        GravityWell(
          id: 'well_1',
          x: 400.0,
          y: 300.0,
          mass: 10000.0,
          gravitationalConstant: 1.0,
          softening: 0.0,
          proximityRadius: 120.0,
        ),
      ],
    );
    final gravStep = gravEngine.step(const VectorDeepSpaceInput());
    _expectNear(gravEngine.ship.vx, 1.0, 1e-9, 'a_grav = 10000 / 100^2 = 1.0');
    _expect(gravStep.enteredWells.length == 1 && gravStep.enteredWells.first.id == 'well_1',
        'GRAVITY_WELL_ENTER fires once on entry');

    final secondInside = gravEngine.step(const VectorDeepSpaceInput());
    _expect(secondInside.enteredWells.isEmpty, 'GRAVITY_WELL_ENTER does not re-fire while inside');
  });

  await _test('Deterministic 60 Hz accumulator matches manual step count', () {
    final a = VectorDeepSpaceEngine(gravityWells: const []);
    final b = VectorDeepSpaceEngine(gravityWells: const []);
    const input = VectorDeepSpaceInput(thrusting: true, turnDirection: 0.5, firing: true);

    a.advance(0.1, input); // 6 ticks at 1/60s (0.1 / (1/60) = 6.0)
    for (var i = 0; i < 6; i++) {
      b.step(input);
    }

    _expect(a.tickCount == 6 && b.tickCount == 6, 'Both ran 6 ticks');
    _expectNear(a.ship.x, b.ship.x, 1e-9, 'x parity');
    _expectNear(a.ship.y, b.ship.y, 1e-9, 'y parity');
    _expectNear(a.ship.rotation, b.ship.rotation, 1e-9, 'rotation parity');
    _expect(a.projectiles.length == b.projectiles.length, 'projectile count parity');
  });

  await _test('OmniNodeClient offline failover writes crash-safe WAL and replays on reconnect', () async {
    final walBackend = MemoryWalStorageBackend();
    // Test offline failover against an unreachable local loopback port.
    const unusedPort = 59997;

    final client = OmniNodeClient(
      appContext: 'anti_gravity',
      mode: OmniNodeMode.delegate,
      ipcPort: unusedPort,
      bearerToken: 'test-token-256',
      timeout: const Duration(milliseconds: 250),
      walStore: LocalWalStore(backend: walBackend),
    );

    final r1 = await client.dispatchShipThrust(
      x: 10.0,
      y: 20.0,
      vx: 1.5,
      vy: -0.5,
      rotation: math.pi / 4,
      tsMs: 1700000000100,
    );
    _expect(!r1.deliveredToDaemon, 'Offline daemon cannot deliver');
    _expect(r1.persistedToWal, 'Offline failover must persist to WAL');
    _expect(r1.effectiveMode == OmniNodeMode.standalone, 'Mode reports Standalone on failover');
    _expect(r1.envelope.appContext == 'anti_gravity', 'appContext isolated to anti_gravity');
    _expect(r1.envelope.previousHash == OmniNodeClient.genesisHash, 'First event chains from genesis');

    final r2 = await client.dispatchShipFire(
      projectileId: 'proj_1',
      originX: 12.0,
      originY: 22.0,
      vectorAngle: 0.78,
      tsMs: 1700000000200,
    );
    _expect(r2.envelope.previousHash == r1.envelope.eventId, 'Second event chains from first event_id');
    _expect(client.pendingWalCount == 2, 'Two events pending in WAL');

    // Append a simulated truncated crash line to the WAL stream and verify recovery skips it cleanly.
    walBackend.appendLine('{"corrupted_truncated_line":');
    final recoveredWal = LocalWalStore(backend: walBackend);
    _expect(recoveredWal.pendingCount == 2, 'WAL recovery preserves 2 valid records and ignores crash tail');

    // Start a real loopback HTTP daemon server on 127.0.0.1 and flush WAL!
    final received = <Map<String, dynamic>>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest req) async {
      final auth = req.headers.value(HttpHeaders.authorizationHeader);
      final lenHeader = req.headers.value(HttpHeaders.contentLengthHeader);
      final bodyStr = await utf8.decoder.bind(req).join();
      if (auth != 'Bearer test-token-256' || lenHeader == null) {
        req.response.statusCode = HttpStatus.unauthorized;
        await req.response.close();
        return;
      }
      received.add(jsonDecode(bodyStr) as Map<String, dynamic>);
      req.response.statusCode = HttpStatus.ok;
      req.response.write(jsonEncode({'status': 'SUCCESS', 'event_id': 'hub_${received.length}'}));
      await req.response.close();
    });

    try {
      final onlineClient = OmniNodeClient(
        appContext: 'anti_gravity',
        mode: OmniNodeMode.delegate,
        ipcPort: server.port,
        bearerToken: 'test-token-256',
        timeout: const Duration(milliseconds: 500),
        walStore: recoveredWal,
      );

      final flushed = await onlineClient.flushWal();
      _expect(flushed == 2, 'Flushed both offline WAL events to loopback daemon');
      _expect(onlineClient.pendingWalCount == 0, 'Pending WAL count is 0 after flush');

      final r3 = await onlineClient.dispatchGravityWellEnter(
        singularityId: 'singularity_alpha',
        proximityRadius: 95.0,
        tsMs: 1700000000300,
      );
      _expect(r3.deliveredToDaemon, 'Live delegate dispatch succeeded');
      _expect(r3.effectiveMode == OmniNodeMode.delegate, 'Mode reports Delegate when daemon reachable');
      _expect(received.length == 3, 'Loopback server received 3 signed event envelopes');
      _expect(received[0]['action'] == 'SHIP_THRUST', 'First action is SHIP_THRUST');
      _expect(received[1]['action'] == 'SHIP_FIRE', 'Second action is SHIP_FIRE');
      _expect(received[2]['action'] == 'GRAVITY_WELL_ENTER', 'Third action is GRAVITY_WELL_ENTER');
      _expect(received[2]['app_context'] == 'anti_gravity', 'app_context preserved on wire');
    } finally {
      await server.close(force: true);
    }
  });

  stdout.writeln('\nSummary: $_passed passed, $_failed failed');
  if (_failed > 0) exitCode = 1;
}
