import 'package:nine_by_nine_maze/nine_by_nine_maze.dart';
import 'package:test/test.dart';

String sign(String c) => 'sig:$c';
bool verify(MatchEvent e) => e.signature == 'sig:${e.canonical}';

MatchPlayer p(String id, Vec3 pos, {int team = 0}) =>
    MatchPlayer(id: id, team: team, position: pos, gear: ['rope']);

void main() {
  group('modes and caps', () {
    test('caps per mode', () {
      expect(matchPlayerCap(MatchMode.solo), 1);
      expect(matchPlayerCap(MatchMode.duos), 2);
      expect(matchPlayerCap(MatchMode.trios), 3);
      expect(matchPlayerCap(MatchMode.teams4), 12);
    });
    test('full match rejects extra player', () {
      final m = Match(matchId: 'm1', mode: MatchMode.duos, band: DifficultyBand.novice);
      m.addPlayer(p('a', const Vec3(0, 0, 0)));
      m.addPlayer(p('b', const Vec3(12, 12, 12)));
      expect(() => m.addPlayer(p('c', const Vec3(1, 1, 1))), throwsStateError);
    });
  });

  group('slider bracket', () {
    test('within one stop groups, instance runs higher', () {
      expect(slidersCanGroup(DifficultyBand.novice, DifficultyBand.adept), isTrue);
      expect(slidersCanGroup(DifficultyBand.novice, DifficultyBand.master), isFalse);
      expect(instanceBandFor([DifficultyBand.adept, DifficultyBand.novice]),
          DifficultyBand.adept);
    });
  });

  group('lifecycle', () {
    test('secrets unlock at midpoint; not over until all left or died', () {
      final m = Match(
          matchId: 'm2',
          mode: MatchMode.duos,
          band: DifficultyBand.adept,
          matchLength: const Duration(minutes: 60));
      m.addPlayer(p('a', const Vec3(0, 0, 0)));
      m.addPlayer(p('b', const Vec3(12, 0, 0)));
      m.tick(const Duration(minutes: 29));
      expect(m.secretsUnlocked, isFalse);
      m.tick(const Duration(minutes: 1));
      expect(m.secretsUnlocked, isTrue);
      m.markEscaped('a');
      expect(m.isOver, isFalse); // b still in: no early end
      m.declineReturn('a');
      m.markDied('b');
      expect(m.isOver, isTrue);
      expect(m.players['a']!.result, 'escaped');
      expect(m.players['b']!.result, 'died');
    });

    test('return wager: re-enter near nearest, gear intact, death forfeits', () {
      final m = Match(matchId: 'm3', mode: MatchMode.duos, band: DifficultyBand.master);
      m.addPlayer(p('a', const Vec3(6, 6, 6)));
      m.addPlayer(p('b', const Vec3(6, 6, 8)));
      m.markEscaped('a');
      expect(m.players['a']!.returnOffered, isTrue);
      final w = m.acceptReturn('a',
          candidateRooms: const [Vec3(6, 6, 9), Vec3(6, 7, 8)],
          hazardRooms: {const Vec3(6, 6, 9)});
      expect(w.wagered, isTrue);
      expect(w.xpWeight, 4);
      expect(m.players['a']!.gear, ['rope']);
      expect(m.players['a']!.escaped, isFalse);
      m.markDied('a');
      expect(m.players['a']!.result, 'wagerLost');
    });

    test('acceptReturn without offer throws', () {
      final m = Match(matchId: 'm4', mode: MatchMode.solo, band: DifficultyBand.novice);
      m.addPlayer(p('a', const Vec3(0, 0, 0)));
      expect(
          () => m.acceptReturn('a', candidateRooms: const [Vec3(1, 1, 1)]),
          throwsStateError);
    });
  });

  group('snapshot sync surface', () {
    test('json round trip, no timer countdown fields', () {
      const s = MatchSnapshot(
        matchId: 'm5',
        mode: 'duos',
        band: 'adept',
        elapsedSeconds: 600,
        players: [
          {'id': 'a', 'keycardsCarried': 2}
        ],
        doors: [
          {'room': '1,2,3', 'locked': false}
        ],
        secretsUnlocked: true,
        logLength: 42,
        lastEventId: 'a:7',
      );
      final back = MatchSnapshot.fromJson(s.toJson());
      expect(back.logLength, 42);
      expect(back.lastEventId, 'a:7');
      expect(back.players.single['keycardsCarried'], 2);
      expect(s.toJson().keys, isNot(contains('timerRemaining')));
      expect(s.toJson().keys, isNot(contains('keycardPlacement')));
    });
    test('player json round trip', () {
      final a = p('a', const Vec3(1, 2, 3))..keycardsCarried = 2;
      final back = MatchPlayer.fromJson(a.toJson());
      expect(back.position, const Vec3(1, 2, 3));
      expect(back.gear, ['rope']);
      expect(back.keycardsCarried, 2);
    });
  });

  group('hostless convergence', () {
    test('deterministic order regardless of ingest order; dedupe', () {
      final a = EventLog(localAuthorId: 'a', verifier: verify);
      final b = EventLog(localAuthorId: 'b', verifier: verify);
      final e1 = a.appendLocal(type: 'moved', atSeconds: 1, signer: sign);
      final e2 = b.appendLocal(type: 'moved', atSeconds: 1, signer: sign);
      final e3 = a.appendLocal(type: 'scanned', atSeconds: 2, signer: sign);
      final c1 = EventLog(localAuthorId: 'c', verifier: verify)
        ..ingestAll([e3, e2, e1]);
      final c2 = EventLog(localAuthorId: 'd', verifier: verify)
        ..ingestAll([e1, e2, e3, e1]);
      expect(c1.events.map((e) => e.id), c2.events.map((e) => e.id));
      expect(c2.length, 3);
    });

    test('forged event dropped', () {
      final log = EventLog(localAuthorId: 'a', verifier: verify);
      const forged = MatchEvent(
          id: 'x:1',
          lamport: 1,
          authorId: 'x',
          authorSeq: 1,
          atSeconds: 0,
          type: 'escaped',
          signature: 'nope');
      expect(log.ingest(forged), isFalse);
      expect(log.length, 0);
    });

    test('same-tick claim: first in log order wins', () {
      final a = EventLog(localAuthorId: 'a', verifier: verify);
      final b = EventLog(localAuthorId: 'b', verifier: verify);
      final grabB = b.appendLocal(
          type: 'grabbed', atSeconds: 5, detail: {'resource': 'card1'}, signer: sign);
      final grabA = a.appendLocal(
          type: 'grabbed', atSeconds: 5, detail: {'resource': 'card1'}, signer: sign);
      final merged = EventLog(localAuthorId: 'c', verifier: verify)
        ..ingestAll([grabB, grabA]);
      // Same lamport: lower author id first in log order.
      expect(merged.resolveClaims()['card1'], grabA.id);
    });

    test('event json round trip', () {
      final a = EventLog(localAuthorId: 'a');
      final e = a.appendLocal(
          type: 'portalUsed', atSeconds: 9, playerId: 'a', signer: sign);
      final back = MatchEvent.fromJson(e.toJson());
      expect(back.canonical, e.canonical);
      expect(verify(back), isTrue);
    });
  });

  group('fallbacks', () {
    test('catch-up replays only tail after snapshot', () {
      final src = EventLog(localAuthorId: 'a', verifier: verify);
      final evts = [
        for (var i = 0; i < 5; i++)
          src.appendLocal(type: 'moved', atSeconds: i, signer: sign)
      ];
      final snap = MatchSnapshot(
          matchId: 'm',
          mode: 'duos',
          band: 'novice',
          elapsedSeconds: 3,
          players: const [],
          logLength: 3,
          lastEventId: evts[2].id);
      final peer = EventLog(localAuthorId: 'b', verifier: verify)
        ..ingestAll(evts.take(3));
      final cu = CatchUp.build(src, snap);
      expect(cu.tail.length, 2);
      expect(cu.applyTo(peer), 2);
      expect(peer.length, 5);
    });

    test('pause on split/collapse, heal longest log wins', () {
      final short = EventLog(localAuthorId: 'a')
        ..appendLocal(type: 'moved', atSeconds: 0, signer: sign);
      final long = EventLog(localAuthorId: 'b');
      for (var i = 0; i < 3; i++) {
        long.appendLocal(type: 'moved', atSeconds: i, signer: sign);
      }
      final session = MeshSession(short)..onSplit();
      expect(session.paused, isTrue);
      final winner = session.heal([long]);
      expect(winner.length, 3);
      expect(session.paused, isFalse);
      session.onCollapse();
      expect(session.pauseReason, 'collapse');
    });
  });

  group('solo hybrid', () {
    SoloHybrid hybrid() => SoloHybrid(
          localPlayerId: 'a',
          world: SoloWorldState(
            itemsPresent: {'gem', 'rope'},
            itemsTaken: {'chalk'},
            hazardsTriggered: {'h1'},
            traces: const [
              TraceRecord(kind: 'chalk', room: Vec3(1, 1, 1), authorId: 'a')
            ],
          ),
        );

    test('echo limited, convergence needs a full minute together', () {
      final h = hybrid();
      h.onCrossing(const EchoPlayer(id: 'b', position: Vec3(2, 2, 2)));
      expect(h.echo!.isFullHalo, isFalse);
      expect(h.tickTogether(const Duration(seconds: 59)), isFalse);
      expect(h.canConverge, isFalse);
      expect(h.tickTogether(const Duration(seconds: 1)), isTrue);
      expect(h.canConverge, isTrue);
    });

    test('subtractive merge: taken never reappears, hazards stay triggered', () {
      final h = hybrid();
      h.onCrossing(const EchoPlayer(id: 'b', position: Vec3(2, 2, 2)));
      h.tickTogether(const Duration(minutes: 1));
      h.beginMerge();
      final r = h.completeMerge(
        SoloWorldState(
            itemsPresent: {'chalk', 'key'},
            itemsTaken: {'gem'},
            hazardsTriggered: {'h2'}),
        otherPlayerId: 'b',
      );
      expect(r.incomplete, isFalse);
      expect(r.world.itemsPresent, {'rope', 'key'});
      expect(r.world.hazardsTriggered, {'h1', 'h2'});
      expect(h.echo, isNull);
    });

    test('trap master present re-arms; separation stamps incomplete; anomaly recovers', () {
      final h = hybrid();
      h.onCrossing(const EchoPlayer(id: 'b', position: Vec3(2, 2, 2)));
      h.tickTogether(const Duration(minutes: 2));
      h.beginMerge();
      final r = h.completeMerge(SoloWorldState(),
          otherPlayerId: 'b', trapMasterPresent: true, separatedMidMerge: true);
      expect(r.stamp, 'incomplete');
      expect(r.world.hazardsTriggered, isEmpty);
      final recovered = h.recoverFromAnomaly();
      expect(recovered.itemsPresent, {'gem', 'rope'});
      expect(recovered.hazardsTriggered, {'h1'});
    });

    test('matched at start means same seed', () {
      expect(SoloHybrid.matchedAtStart(7, 7), isTrue);
      expect(SoloHybrid.matchedAtStart(7, 8), isFalse);
    });
  });
}
