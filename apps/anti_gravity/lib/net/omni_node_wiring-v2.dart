import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Operating mode for [OmniNodeClient].
enum OmniNodeMode {
  /// Delegates signed event persistence to the local Omni-Node daemon on 127.0.0.1:5000.
  delegate,

  /// Persists signed event envelopes locally to the offline WAL store.
  standalone,
}

/// Pluggable cryptographic signer callback (e.g. StargateIdentity Ed25519).
typedef EnvelopeSigner = Future<String> Function(Map<String, dynamic> unsignedEnvelope);

/// Canonical JSON encoder matching Python `json.dumps(obj, sort_keys=True, separators=(',', ':'))`.
String canonicalJson(Object? value) {
  final out = StringBuffer();
  _writeCanonical(value, out);
  return out.toString();
}

void _writeCanonical(Object? value, StringBuffer out) {
  if (value == null) {
    out.write('null');
  } else if (value is bool) {
    out.write(value ? 'true' : 'false');
  } else if (value is int) {
    out.write(value.toString());
  } else if (value is double) {
    if (value.isNaN) {
      out.write('NaN');
    } else if (value.isInfinite) {
      out.write(value > 0 ? 'Infinity' : '-Infinity');
    } else {
      out.write(_formatFloat(value));
    }
  } else if (value is String) {
    _writeCanonicalString(value, out);
  } else if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    out.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) out.write(',');
      _writeCanonicalString(keys[i], out);
      out.write(':');
      _writeCanonical(value[keys[i]], out);
    }
    out.write('}');
  } else if (value is Iterable) {
    out.write('[');
    var first = true;
    for (final item in value) {
      if (!first) out.write(',');
      first = false;
      _writeCanonical(item, out);
    }
    out.write(']');
  } else {
    throw ArgumentError('Unsupported canonical JSON value: ${value.runtimeType}');
  }
}

String _formatFloat(double d) {
  final s = d.toString();
  if (s.contains('e')) return _normalizeExp(s);
  if (d.abs() >= 1e16) return _normalizeExp(d.toStringAsExponential());
  return s;
}

String _normalizeExp(String expStr) {
  final parts = expStr.split('e');
  var mantissa = parts[0];
  if (mantissa.endsWith('.0')) {
    mantissa = mantissa.substring(0, mantissa.length - 2);
  }
  var exp = parts[1];
  final sign = exp.startsWith('-') ? '-' : '+';
  exp = exp.replaceAll(RegExp(r'^[+-]'), '');
  if (exp.length < 2) exp = '0$exp';
  return '${mantissa}e$sign$exp';
}

void _writeCanonicalString(String s, StringBuffer out) {
  out.write('"');
  for (final rune in s.runes) {
    switch (rune) {
      case 0x22:
        out.write(r'\"');
      case 0x5C:
        out.write(r'\\');
      case 0x0A:
        out.write(r'\n');
      case 0x0D:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      case 0x08:
        out.write(r'\b');
      case 0x0C:
        out.write(r'\f');
      default:
        if (rune < 0x20 || (rune >= 0x7F && rune <= 0xFFFF)) {
          out.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
        } else if (rune > 0xFFFF) {
          final v = rune - 0x10000;
          final hi = 0xD800 + (v >> 10);
          final lo = 0xDC00 + (v & 0x3FF);
          out.write('\\u${hi.toRadixString(16)}\\u${lo.toRadixString(16)}');
        } else {
          out.writeCharCode(rune);
        }
    }
  }
  out.write('"');
}

/// Pure-Dart SHA-256 digest helper with zero external package dependencies.
class PureSha256 {
  static final Uint32List _hInit = _computeInitialHashes();
  static final Uint32List _kRound = _computeRoundConstants();

  static List<int> _firstPrimes(int count) {
    final primes = <int>[];
    var candidate = 2;
    while (primes.length < count) {
      var isPrime = true;
      for (var d = 2; d * d <= candidate; d++) {
        if (candidate % d == 0) {
          isPrime = false;
          break;
        }
      }
      if (isPrime) primes.add(candidate);
      candidate++;
    }
    return primes;
  }

  static Uint32List _computeInitialHashes() {
    final primes = _firstPrimes(8);
    final out = Uint32List(8);
    for (var i = 0; i < 8; i++) {
      final frac = math.sqrt(primes[i]) % 1.0;
      out[i] = (frac * 4294967296.0).floor() & 0xFFFFFFFF;
    }
    return out;
  }

  static Uint32List _computeRoundConstants() {
    final primes = _firstPrimes(64);
    final out = Uint32List(64);
    for (var i = 0; i < 64; i++) {
      final cubeRoot = math.pow(primes[i].toDouble(), 1.0 / 3.0).toDouble();
      final frac = cubeRoot - cubeRoot.floorToDouble();
      out[i] = (frac * 4294967296.0).floor() & 0xFFFFFFFF;
    }
    return out;
  }

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xFFFFFFFF;

  static Uint8List digest(List<int> input) {
    final bitLen = input.length * 8;
    final zeroPad = (55 - input.length) % 64;
    final paddedLen = input.length + 1 + (zeroPad < 0 ? zeroPad + 64 : zeroPad) + 8;
    final padded = Uint8List(paddedLen);
    padded.setRange(0, input.length, input);
    padded[input.length] = 0x80;

    final bd = ByteData.sublistView(padded);
    final hiBits = (bitLen ~/ 0x100000000) & 0xFFFFFFFF;
    final loBits = bitLen & 0xFFFFFFFF;
    bd.setUint32(paddedLen - 8, hiBits);
    bd.setUint32(paddedLen - 4, loBits);

    final h = Uint32List.fromList(_hInit);
    final w = Uint32List(64);

    for (var offset = 0; offset < paddedLen; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      var a = h[0], b = h[1], c = h[2], d = h[3];
      var e = h[4], f = h[5], g = h[6], hh = h[7];

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final temp1 = (hh + s1 + ch + _kRound[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xFFFFFFFF;

        hh = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h[0] = (h[0] + a) & 0xFFFFFFFF;
      h[1] = (h[1] + b) & 0xFFFFFFFF;
      h[2] = (h[2] + c) & 0xFFFFFFFF;
      h[3] = (h[3] + d) & 0xFFFFFFFF;
      h[4] = (h[4] + e) & 0xFFFFFFFF;
      h[5] = (h[5] + f) & 0xFFFFFFFF;
      h[6] = (h[6] + g) & 0xFFFFFFFF;
      h[7] = (h[7] + hh) & 0xFFFFFFFF;
    }

    final out = Uint8List(32);
    final outBd = ByteData.sublistView(out);
    for (var i = 0; i < 8; i++) {
      outBd.setUint32(i * 4, h[i]);
    }
    return out;
  }

  static String hex(List<int> input) {
    final bytes = digest(input);
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Signed, hash-chained Anti-Gravity event envelope.
class SignedEventEnvelope {
  final String eventId;
  final String action;
  final String appContext;
  final String authorPubkey;
  final String previousHash;
  final int tsMs;
  final Map<String, dynamic> payload;
  final String signature;
  bool synced;
  String? hubEventId;

  SignedEventEnvelope({
    required this.eventId,
    required this.action,
    required this.appContext,
    required this.authorPubkey,
    required this.previousHash,
    required this.tsMs,
    required this.payload,
    required this.signature,
    this.synced = false,
    this.hubEventId,
  });

  Map<String, dynamic> toUnsignedStruct() => <String, dynamic>{
        'action': action,
        'app_context': appContext,
        'author_pubkey': authorPubkey,
        'payload': payload,
        'previous_hash': previousHash,
        'ts': tsMs,
      };

  Map<String, dynamic> toJson() => <String, dynamic>{
        'event_id': eventId,
        'action': action,
        'app_context': appContext,
        'author_pubkey': authorPubkey,
        'previous_hash': previousHash,
        'ts': tsMs,
        'payload': payload,
        'signature': signature,
        'synced': synced,
        if (hubEventId != null) 'hub_event_id': hubEventId,
      };

  factory SignedEventEnvelope.fromJson(Map<String, dynamic> json) => SignedEventEnvelope(
        eventId: json['event_id'] as String,
        action: json['action'] as String,
        appContext: json['app_context'] as String,
        authorPubkey: json['author_pubkey'] as String,
        previousHash: json['previous_hash'] as String,
        tsMs: (json['ts'] as num).toInt(),
        payload: Map<String, dynamic>.from(json['payload'] as Map),
        signature: json['signature'] as String,
        synced: json['synced'] == true,
        hubEventId: json['hub_event_id'] as String?,
      );
}

/// Result of dispatching or flushing an event envelope.
class EventDispatchResult {
  final SignedEventEnvelope envelope;
  final bool deliveredToDaemon;
  final bool persistedToWal;
  final OmniNodeMode effectiveMode;
  final String? detail;

  const EventDispatchResult({
    required this.envelope,
    required this.deliveredToDaemon,
    required this.persistedToWal,
    required this.effectiveMode,
    this.detail,
  });
}

/// Pluggable byte/line persistence backend for [LocalWalStore].
abstract class WalStorageBackend {
  List<String> readLines();
  void appendLine(String line);
  void overwriteLines(List<String> lines);
}

/// File-backed crash-safe JSONL WAL storage.
class FileWalStorageBackend implements WalStorageBackend {
  final String path;
  FileWalStorageBackend(this.path);

  @override
  List<String> readLines() {
    final file = File(path);
    if (!file.existsSync()) return const <String>[];
    return file.readAsLinesSync();
  }

  @override
  void appendLine(String line) {
    final file = File(path);
    if (!file.parent.existsSync()) {
      file.parent.createSync(recursive: true);
    }
    file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  }

  @override
  void overwriteLines(List<String> lines) {
    final file = File(path);
    if (!file.parent.existsSync()) {
      file.parent.createSync(recursive: true);
    }
    final tmp = File('$path.tmp');
    final buffer = StringBuffer();
    for (final line in lines) {
      buffer.writeln(line);
    }
    tmp.writeAsStringSync(buffer.toString(), flush: true);
    tmp.renameSync(path);
  }
}

/// In-memory JSONL WAL storage backend for isolated/sandboxed unit testing.
class MemoryWalStorageBackend implements WalStorageBackend {
  final List<String> lines = <String>[];

  @override
  List<String> readLines() => List<String>.unmodifiable(lines);

  @override
  void appendLine(String line) => lines.add(line);

  @override
  void overwriteLines(List<String> newLines) {
    lines
      ..clear()
      ..addAll(newLines);
  }
}

/// Crash-safe local Write-Ahead Log (WAL) store for offline failover.
///
/// Stores signed envelopes in order with hash-chain continuity. When [walFilePath]
/// or [backend] is provided, appends atomic JSONL records and recovers intact
/// lines on startup.
class LocalWalStore {
  final String? walFilePath;
  final WalStorageBackend? _backend;
  final List<SignedEventEnvelope> _entries = <SignedEventEnvelope>[];

  LocalWalStore({this.walFilePath, WalStorageBackend? backend})
      : _backend = backend ?? (walFilePath != null ? FileWalStorageBackend(walFilePath) : null) {
    _recoverFromBackend();
  }

  List<SignedEventEnvelope> get allEntries => List<SignedEventEnvelope>.unmodifiable(_entries);

  List<SignedEventEnvelope> get pendingEntries =>
      List<SignedEventEnvelope>.unmodifiable(_entries.where((e) => !e.synced));

  int get pendingCount => _entries.where((e) => !e.synced).length;

  String get lastEventId =>
      _entries.isEmpty ? OmniNodeClient.genesisHash : _entries.last.eventId;

  void append(SignedEventEnvelope envelope) {
    _entries.add(envelope);
    _backend?.appendLine(jsonEncode(envelope.toJson()));
  }

  void markSynced(String eventId, {String? hubEventId}) {
    for (final entry in _entries) {
      if (entry.eventId == eventId) {
        entry.synced = true;
        entry.hubEventId = hubEventId;
        break;
      }
    }
    _backend?.overwriteLines(_entries.map((e) => jsonEncode(e.toJson())).toList());
  }

  void _recoverFromBackend() {
    final backend = _backend;
    if (backend == null) return;

    for (final line in backend.readLines()) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          _entries.add(SignedEventEnvelope.fromJson(decoded));
        }
      } catch (_) {
        // Ignore truncated trailing WAL line from an abrupt process crash.
      }
    }
  }
}

/// Anti-Gravity Omni-Node client (`omni_node_wiring-v2.dart`).
///
/// Communicates with the local Omni-Node daemon over strict loopback IPC
/// (`127.0.0.1:5000`) when in [OmniNodeMode.delegate], and automatically fails
/// over to [LocalWalStore] persistence when offline or in [OmniNodeMode.standalone].
class OmniNodeClient {
  static const String genesisHash =
      '0x0000000000000000000000000000000000000000000000000000000000000000';
  static const int maxPayloadBytes = 5 * 1024 * 1024;

  final String appContext;
  OmniNodeMode mode;
  final String host;
  final int ipcPort;
  final int telemetryPort;
  final String? bearerToken;
  final Duration timeout;
  final Duration failoverCooldown;
  final String authorPubkey;
  final LocalWalStore walStore;
  final EnvelopeSigner _signer;

  OmniNodeMode _lastEffectiveMode;
  String? _lastStatusMessage;
  String _lastHash;
  DateTime? _lastDaemonFailureAt;

  OmniNodeClient({
    this.appContext = 'anti_gravity',
    this.mode = OmniNodeMode.delegate,
    this.host = '127.0.0.1',
    this.ipcPort = 5000,
    this.telemetryPort = 9100,
    this.bearerToken,
    this.timeout = const Duration(milliseconds: 1200),
    this.failoverCooldown = const Duration(seconds: 5),
    String? authorPubkey,
    LocalWalStore? walStore,
    EnvelopeSigner? signer,
  })  : authorPubkey = authorPubkey ?? _defaultAuthorPubkey(appContext),
        walStore = walStore ?? LocalWalStore(),
        _signer = signer ?? _defaultSha256Signer,
        _lastEffectiveMode = mode,
        _lastHash = genesisHash {
    if (appContext.trim().isEmpty) {
      throw ArgumentError('appContext must not be empty');
    }
    if (!isLoopbackHost(host)) {
      throw ArgumentError('OmniNodeClient requires a loopback host (127.0.0.1 / localhost / ::1); got $host');
    }
    if (this.walStore.allEntries.isNotEmpty) {
      _lastHash = this.walStore.lastEventId;
    }
  }

  OmniNodeMode get effectiveMode => _lastEffectiveMode;
  String? get lastStatusMessage => _lastStatusMessage;
  int get pendingWalCount => walStore.pendingCount;
  String get lastHash => _lastHash;

  static bool isLoopbackHost(String h) =>
      h == '127.0.0.1' || h == 'localhost' || h == '::1';

  static String _defaultAuthorPubkey(String context) =>
      PureSha256.hex(utf8.encode('stargate:$context'));

  static Future<String> _defaultSha256Signer(Map<String, dynamic> unsignedEnvelope) async {
    final canonical = canonicalJson(unsignedEnvelope);
    return PureSha256.hex(utf8.encode(canonical));
  }

  /// Dispatches a signed `SHIP_THRUST` envelope.
  Future<EventDispatchResult> dispatchShipThrust({
    required double x,
    required double y,
    required double vx,
    required double vy,
    required double rotation,
    double? timestamp,
    int? tsMs,
  }) {
    final resolvedTsMs = tsMs ?? DateTime.now().millisecondsSinceEpoch;
    return appendEvent(
      'SHIP_THRUST',
      <String, dynamic>{
        'x': x,
        'y': y,
        'vx': vx,
        'vy': vy,
        'rotation': rotation,
        'timestamp': timestamp ?? (resolvedTsMs / 1000.0),
      },
      tsMs: resolvedTsMs,
    );
  }

  /// Dispatches a signed `SHIP_FIRE` envelope.
  Future<EventDispatchResult> dispatchShipFire({
    required String projectileId,
    required double originX,
    required double originY,
    required double vectorAngle,
    int? tsMs,
  }) =>
      appendEvent(
        'SHIP_FIRE',
        <String, dynamic>{
          'projectile_id': projectileId,
          'origin_x': originX,
          'origin_y': originY,
          'vector_angle': vectorAngle,
        },
        tsMs: tsMs,
      );

  /// Dispatches a signed `GRAVITY_WELL_ENTER` envelope.
  Future<EventDispatchResult> dispatchGravityWellEnter({
    required String singularityId,
    required double proximityRadius,
    int? tsMs,
  }) =>
      appendEvent(
        'GRAVITY_WELL_ENTER',
        <String, dynamic>{
          'singularity_id': singularityId,
          'proximity_radius': proximityRadius,
        },
        tsMs: tsMs,
      );

  /// Signs, hash-chains, and dispatches an event envelope with offline WAL failover.
  Future<EventDispatchResult> appendEvent(
    String action,
    Map<String, dynamic> payload, {
    int? tsMs,
  }) async {
    final resolvedTsMs = tsMs ?? DateTime.now().millisecondsSinceEpoch;
    final isolatedPayload = <String, dynamic>{
      ...payload,
      'app_context': appContext,
    };

    final unsigned = <String, dynamic>{
      'action': action,
      'app_context': appContext,
      'author_pubkey': authorPubkey,
      'payload': isolatedPayload,
      'previous_hash': _lastHash,
      'ts': resolvedTsMs,
    };

    final eventId = '0x${PureSha256.hex(utf8.encode(canonicalJson(unsigned)))}';
    final signature = await _signer(unsigned);

    final envelope = SignedEventEnvelope(
      eventId: eventId,
      action: action,
      appContext: appContext,
      authorPubkey: authorPubkey,
      previousHash: _lastHash,
      tsMs: resolvedTsMs,
      payload: isolatedPayload,
      signature: signature,
    );
    _lastHash = eventId;

    if (mode == OmniNodeMode.standalone) {
      walStore.append(envelope);
      _lastEffectiveMode = OmniNodeMode.standalone;
      _lastStatusMessage = 'Standalone WAL';
      return EventDispatchResult(
        envelope: envelope,
        deliveredToDaemon: false,
        persistedToWal: true,
        effectiveMode: OmniNodeMode.standalone,
        detail: 'Persisted in standalone WAL',
      );
    }

    final inCooldown = _lastDaemonFailureAt != null &&
        DateTime.now().difference(_lastDaemonFailureAt!) < failoverCooldown;

    final String? ipcError;
    if (inCooldown) {
      ipcError = 'Daemon offline (failover cooldown active)';
    } else {
      ipcError = await _postToLoopbackDaemon(envelope);
    }

    if (ipcError == null) {
      _lastDaemonFailureAt = null;
      envelope.synced = true;
      _lastEffectiveMode = OmniNodeMode.delegate;
      _lastStatusMessage = 'Delegate (:$ipcPort)';
      return EventDispatchResult(
        envelope: envelope,
        deliveredToDaemon: true,
        persistedToWal: false,
        effectiveMode: OmniNodeMode.delegate,
      );
    }

    // Failover resilience: persist signed envelope locally without crashing.
    _lastDaemonFailureAt ??= DateTime.now();
    walStore.append(envelope);
    _lastEffectiveMode = OmniNodeMode.standalone;
    _lastStatusMessage = 'Standalone (Daemon offline: $ipcError)';
    return EventDispatchResult(
      envelope: envelope,
      deliveredToDaemon: false,
      persistedToWal: true,
      effectiveMode: OmniNodeMode.standalone,
      detail: ipcError,
    );
  }

  /// Replays pending offline WAL envelopes to the local daemon in order.
  Future<int> flushWal() async {
    if (mode == OmniNodeMode.standalone) return 0;
    _lastDaemonFailureAt = null;
    var flushed = 0;
    for (final entry in walStore.pendingEntries) {
      final err = await _postToLoopbackDaemon(entry);
      if (err != null) {
        _lastDaemonFailureAt = DateTime.now();
        _lastEffectiveMode = OmniNodeMode.standalone;
        _lastStatusMessage = 'Standalone (WAL flush paused: $err)';
        break;
      }
      walStore.markSynced(entry.eventId, hubEventId: entry.hubEventId);
      flushed++;
      _lastEffectiveMode = OmniNodeMode.delegate;
      _lastStatusMessage = 'Delegate (:$ipcPort)';
    }
    return flushed;
  }

  Future<String?> _postToLoopbackDaemon(SignedEventEnvelope envelope) async {
    final body = <String, dynamic>{
      'action': envelope.action,
      'app_context': envelope.appContext,
      'payload': <String, dynamic>{
        ...envelope.payload,
        'app_event_id': envelope.eventId,
        'app_author_pubkey': envelope.authorPubkey,
        'app_previous_hash': envelope.previousHash,
        'app_signature': envelope.signature,
        'app_ts': envelope.tsMs,
      },
      'ts': envelope.tsMs,
    };

    final encoded = utf8.encode(jsonEncode(body));
    if (encoded.length > maxPayloadBytes) {
      return 'Payload exceeds 5 MB IPC cap';
    }

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final uri = Uri(scheme: 'http', host: host, port: ipcPort, path: '/api/events/append');
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.hostHeader, '$host:$ipcPort');
      if (bearerToken != null && bearerToken!.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
      }
      // Explicitly set Content-Length so daemon never sees chunked empty bodies.
      req.contentLength = encoded.length;
      req.add(encoded);

      final res = await req.close().timeout(timeout);
      final responseText = await res.transform(utf8.decoder).join().timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return 'HTTP ${res.statusCode}';
      }
      if (responseText.trim().isNotEmpty) {
        final decoded = jsonDecode(responseText);
        if (decoded is Map<String, dynamic>) {
          final status = decoded['status']?.toString().toUpperCase();
          if (status == 'ERROR') {
            return decoded['message']?.toString() ?? 'Daemon returned ERROR';
          }
          envelope.hubEventId = decoded['event_id']?.toString();
        }
      }
      return null;
    } on SocketException catch (e) {
      return e.message;
    } on TimeoutException {
      return 'IPC timeout';
    } on HttpException catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    } finally {
      client.close(force: true);
    }
  }
}
