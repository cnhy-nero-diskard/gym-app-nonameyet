import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/connection/generation.dart';
import 'package:pawisdom/connection/record.dart';
import 'package:pawisdom/connection/session.dart';

import 'fixtures.dart';

/// A disconnect with scripted pending writes, record storage and restart.
class Harness {
  final events = <String>[];
  final saved = <ConnectionRecord>[];
  Completer<void> pending = Completer<void>();
  Object? saveError;
  Object? restartError;

  late final ConnectionSession session = ConnectionSession(
    record: ConnectionRecord.connect(null, fixtureConfig),
    timeout: const Duration(milliseconds: 50),
    waitForPendingWrites: () {
      events.add(
        'wait (generation ${session.generation.number} '
        '${session.generation.isOpen ? 'open' : 'closed'})',
      );
      return pending.future;
    },
    save: (record) async {
      events.add('save ${record.phase.name}');
      if (saveError case final error?) throw error;
      saved.add(record);
    },
    restart: () async {
      events.add('restart');
      if (restartError case final error?) throw error;
    },
  );
}

/// Model work that writes its result only through its generation.
class Work {
  Work(this.generation, this.writes);
  final Generation generation;
  final List<String> writes;
  final answer = Completer<String>();

  Future<void> run() async {
    final result = await answer.future;
    try {
      await generation.guard(() async => writes.add(result));
    } on GenerationClosed {
      // Dropped: the annotation stays pending for the next generation.
    }
  }
}

void main() {
  group('generation', () {
    test('runs writes while open and refuses them once closed', () async {
      final generation = Generation.first();
      final ran = <int>[];
      await generation.guard(() async => ran.add(1));
      generation.close();
      await expectLater(
        generation.guard(() async => ran.add(2)),
        throwsA(isA<GenerationClosed>()),
      );
      expect(ran, [1]);
      expect(generation.check, throwsA(isA<GenerationClosed>()));
    });

    test('closing is irreversible; a kept connection gets a new one', () {
      final first = Generation.first();
      expect(first.next, throwsStateError);
      first.close();
      final second = first.next();
      expect(second.number, 2);
      expect(second.isOpen, isTrue);
      expect(first.isOpen, isFalse);
      first.close();
      expect(first.isOpen, isFalse);
    });

    test('claims run each piece of work once per generation', () {
      final first = Generation.first();
      expect(first.claim('draft/s/line/1'), isTrue);
      expect(first.claim('draft/s/line/1'), isFalse);
      expect(first.claim('draft/s/line/2'), isTrue);
      first.unclaim('draft/s/line/1');
      expect(first.claim('draft/s/line/1'), isTrue);
      first.close();
      expect(first.claim('draft/s/other/1'), isFalse);
      final second = first.next();
      expect(second.claim('draft/s/line/1'), isTrue);
      expect(second.claim('draft/s/line/1'), isFalse);
    });
  });

  group('disconnect', () {
    test(
      'closes writers before waiting, then saves the phase and restarts',
      () async {
        final h = Harness();
        final first = h.session.generation;
        final stages = <DisconnectStage>[];
        h.session.addListener(() => stages.add(h.session.stage));
        h.pending.complete();
        expect(await h.session.disconnect(), isTrue);
        expect(first.isOpen, isFalse);
        expect(h.events, [
          'wait (generation 1 closed)',
          'save disconnecting',
          'restart',
        ]);
        expect(h.saved.single.phase, ConnectionPhase.disconnecting);
        expect(h.saved.single.config, fixtureConfig);
        expect(h.session.record.phase, ConnectionPhase.disconnecting);
        expect(stages, [
          DisconnectStage.quiescing,
          DisconnectStage.disconnecting,
        ]);
        expect(h.session.closed, isTrue);
      },
    );

    test(
      'pending offline writes keep the connection under a new generation',
      () async {
        final h = Harness();
        final first = h.session.generation;
        expect(await h.session.disconnect(), isFalse);
        expect(h.session.stage, DisconnectStage.kept);
        expect(h.session.message, contains('have not synced'));
        expect(h.session.closed, isFalse);
        expect(first.isOpen, isFalse);
        expect(h.session.generation.number, 2);
        expect(h.session.generation.isOpen, isTrue);
        expect(h.saved, isEmpty);
        expect(h.events, ['wait (generation 1 closed)']);
        expect(h.session.record.phase, ConnectionPhase.connected);
        h.session.dismiss();
        expect(h.session.stage, DisconnectStage.none);
        expect(h.session.message, isNull);
      },
    );

    test('a delayed result after a timed-out disconnect, then a second '
        'disconnect, writes nothing stale and runs nothing twice', () async {
      final h = Harness();
      final writes = <String>[];
      final first = h.session.generation;
      expect(first.claim('draft/s/line/1'), isTrue);
      final stale = Work(first, writes);
      final staleRun = stale.run();

      expect(await h.session.disconnect(), isFalse);
      final second = h.session.generation;
      expect(second.number, 2);

      // The kept connection resumes the pending line once.
      expect(second.claim('draft/s/line/1'), isTrue);
      expect(second.claim('draft/s/line/1'), isFalse);
      final fresh = Work(second, writes);
      final freshRun = fresh.run();

      stale.answer.complete('stale');
      await staleRun;
      expect(writes, isEmpty);

      fresh.answer.complete('fresh');
      await freshRun;
      expect(writes, ['fresh']);

      // Writes synced: the second disconnect succeeds.
      final late = Work(second, writes);
      final lateRun = late.run();
      h.pending.complete();
      expect(await h.session.disconnect(), isTrue);
      expect(second.isOpen, isFalse);
      late.answer.complete('late');
      await lateRun;
      expect(writes, ['fresh']);
      expect(second.claim('draft/s/line/2'), isFalse);
      expect(h.events.where((e) => e == 'restart'), hasLength(1));
      expect(h.saved, hasLength(1));
    });

    test('a second disconnect while one runs does nothing', () async {
      final h = Harness();
      final running = h.session.disconnect();
      expect(await h.session.disconnect(), isFalse);
      h.pending.complete();
      expect(await running, isTrue);
      expect(h.events.where((e) => e.startsWith('wait')), hasLength(1));
    });

    test('a failed save keeps the connection', () async {
      final h = Harness()..saveError = Exception('disk full');
      h.pending.complete();
      expect(await h.session.disconnect(), isFalse);
      expect(h.session.stage, DisconnectStage.kept);
      expect(h.session.generation.number, 2);
      expect(h.session.record.phase, ConnectionPhase.connected);
      expect(h.events.contains('restart'), isFalse);
    });

    test('a failed restart asks the user to reopen', () async {
      final h = Harness()..restartError = Exception('no activity');
      h.pending.complete();
      expect(await h.session.disconnect(), isTrue);
      expect(h.session.stage, DisconnectStage.disconnecting);
      expect(h.session.message, contains('reopen'));
    });
  });
}
