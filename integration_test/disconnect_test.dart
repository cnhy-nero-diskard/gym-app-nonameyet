import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/record.dart';
import 'package:pawisdom/connection/services.dart';
import 'package:pawisdom/connection/session.dart';
import 'package:pawisdom/decisions.dart';
import 'package:pawisdom/interpretation.dart';
import 'package:pawisdom/journal_store.dart';
import 'package:pawisdom/main.dart';
import 'package:pawisdom/model.dart';

const line = 'Bench press 10kg 12rps (easy)';

/// Holds every model answer until the test releases it.
class HeldDecider implements Decider {
  final calls = <Completer<Decision>>[];

  @override
  Future<Decision> decide(DecisionRequest request) {
    final call = Completer<Decision>();
    calls.add(call);
    return call.future;
  }

  void answer(int call, String model) => calls[call].complete(
    Decision({
      'observation_0': const YesNoAnswer(0.95),
      'kind_0': const ChoiceAnswer('effort', 0.9),
    }, model),
  );
}

// Emulator mode never reads it; the session only needs a connected record.
final record = ConnectionRecord.connect(
  null,
  ClientConfig(
    projectId: 'demo-fitness-journal',
    projectNumber: '123456789',
    appId: '1:123456789:android:abcdef',
    apiKey: 'AIza${'D' * 35}',
  ),
).markJournalOpened();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late HeldDecider held;
  late ConnectionSession session;
  late List<ConnectionRecord> saved;
  late int restarts;
  late JournalStore store;

  setUp(() async {
    await connectEmulators();
    await FirebaseAuth.instance.signOut();
    final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
    store = JournalStore(user.uid);
    held = HeldDecider();
    decider = held;
    saved = [];
    restarts = 0;
    session = ConnectionSession(
      record: record,
      save: (r) async => saved.add(r),
      waitForPendingWrites: () => services.firestore.waitForPendingWrites(),
      restart: () async => restarts++,
      timeout: const Duration(seconds: 2),
    );
  });

  tearDown(() => services.firestore.enableNetwork());

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(
      MaterialApp(
        home: ConnectionScope(session: session, child: const AuthGate()),
      ),
    );
    await settle(t, () => find.byType(JournalHome).evaluate().isNotEmpty);
  }

  /// The note field, once the draft has loaded and it accepts input.
  Future<void> type(WidgetTester t, String text) async {
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Workout note',
    );
    await settle(
      t,
      () =>
          field.evaluate().isNotEmpty &&
          t.widget<TextField>(field).enabled == true,
    );
    await t.enterText(field, text);
  }

  Future<void> disconnect(WidgetTester t) async {
    await t.tap(find.byTooltip('Disconnect project'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await settle(
      t,
      () =>
          session.stage == DisconnectStage.kept ||
          session.stage == DisconnectStage.disconnecting,
    );
  }

  Future<Json?> draftAnnotation() async {
    final draft = await store.draft.get(const GetOptions(source: Source.cache));
    final annotations = Map<String, dynamic>.from(
      draft.data()?['annotations'] ?? {},
    );
    return annotations.isEmpty ? null : annotations.values.single;
  }

  testWidgets('a delayed model answer after a kept disconnect writes nothing, '
      'and a second disconnect runs nothing twice', (t) async {
    await open(t);
    await services.firestore.disableNetwork();
    await type(t, line);
    await settle(t, () => held.calls.length == 1);
    final first = session.generation;

    await disconnect(t);
    expect(session.stage, DisconnectStage.kept);
    expect(first.isOpen, isFalse);
    expect(session.generation.number, 2);
    await settle(
      t,
      () => find
          .textContaining('this account’s changes synced')
          .evaluate()
          .isNotEmpty,
    );
    expect(saved, isEmpty);

    // The kept connection resumes the pending line once.
    await settle(t, () => held.calls.length == 2);
    held.answer(0, 'stale-model');
    await pumpFor(t, const Duration(seconds: 1));
    expect((await draftAnnotation())!['state'], 'pending');

    held.answer(1, 'fresh-model');
    await settle(
      t,
      () => find.textContaining('via fresh-model').evaluate().isNotEmpty,
    );
    final fresh = (await draftAnnotation())!;
    expect(fresh['annotation']['context']['model'], 'fresh-model');

    // Still offline: the second disconnect keeps the connection again.
    await disconnect(t);
    expect(session.stage, DisconnectStage.kept);
    expect(session.generation.number, 3);
    await pumpFor(t, const Duration(seconds: 2));
    expect(held.calls, hasLength(2));

    await services.firestore.enableNetwork();
    await services.firestore.waitForPendingWrites();
    await disconnect(t);
    expect(session.stage, DisconnectStage.disconnecting);
    expect(saved.single.phase, ConnectionPhase.disconnecting);
    expect(restarts, 1);
    expect(find.byType(JournalHome), findsNothing);
    final server = await store.draft.get(
      const GetOptions(source: Source.server),
    );
    final annotation = Map<String, dynamic>.from(server.data()!['annotations'])
        .values
        .single;
    expect(annotation['annotation']['context']['model'], 'fresh-model');
  });

  testWidgets(
    'a debounced preview cancelled by disconnect never asks a model',
    (t) async {
      await open(t);
      await type(t, line);
      await t.pump(const Duration(milliseconds: 100));
      // Inside the 800 ms debounce, so the preview timer is still waiting.
      unawaited(session.disconnect());
      await settle(t, () => session.stage == DisconnectStage.disconnecting);
      await pumpFor(t, const Duration(seconds: 2));
      expect(held.calls, isEmpty);
      final server = await store.draft.get(
        const GetOptions(source: Source.server),
      );
      expect(
        Map<String, dynamic>.from(server.data()!['annotations']).values.single,
        containsPair('state', 'pending'),
      );
    },
  );

  testWidgets('a finished session listener racing disconnect resumes once', (
    t,
  ) async {
    final finished = store.sessions.doc();
    final lines = <Json>[
      {'id': 'line', 'revision': 1, 'text': line},
    ];
    await finished.set({
      'id': finished.id,
      'original': line,
      'lines': lines,
      'date': Timestamp.now(),
      'source': 'Workout note',
      'annotations': annotateLines(lines, defaultRules, {}),
      'interpretationRules': defaultRules,
      'awaitingModel': true,
    });
    await open(t);
    await settle(t, () => held.calls.length == 1);

    // An unrelated offline edit keeps the disconnect from settling.
    await services.firestore.disableNetwork();
    unawaited(
      store.writer.set(store.owner.collection('settings').doc('gym'), {
        'stations': [],
      }),
    );
    await disconnect(t);
    expect(session.stage, DisconnectStage.kept);
    held.answer(0, 'stale-model');
    await pumpFor(t, const Duration(seconds: 1));
    var cached = await finished.get(const GetOptions(source: Source.cache));
    expect(cached.data()!['awaitingModel'], isTrue);
    expect(cached.data()!['annotations']['line']['state'], 'pending');

    // Offline, the kept journal ignores cached snapshots; online, it resumes.
    expect(held.calls, hasLength(1));
    await services.firestore.enableNetwork();
    await settle(t, () => held.calls.length == 2);
    held.answer(1, 'fresh-model');
    final done = await finished
        .snapshots()
        .firstWhere((d) => d.data()?['awaitingModel'] == false)
        .timeout(const Duration(seconds: 30));
    expect(
      done.data()!['annotations']['line']['annotation']['context']['model'],
      'fresh-model',
    );
    await pumpFor(t, const Duration(seconds: 2));
    expect(held.calls, hasLength(2));
  });

  testWidgets(
    'an old signed-out account queue survives disconnect and recovers',
    (t) async {
      await services.auth.signOut();
      final emailA =
          'legacy-${DateTime.now().microsecondsSinceEpoch}@example.com';
      final accountA = await services.auth.createUserWithEmailAndPassword(
        email: emailA,
        password: 'demo-password-1',
      );
      final uidA = accountA.user!.uid;
      final ref = services.firestore
          .collection('users')
          .doc(uidA)
          .collection('state')
          .doc('legacy-recovery');

      await services.firestore.disableNetwork();
      final localWrite = ref.snapshots().firstWhere(
        (snapshot) => snapshot.data()?['draft'] == 'legacy offline draft',
      );
      final pendingWrite = ref.set({'draft': 'legacy offline draft'});
      expect(
        (await localWrite.timeout(const Duration(seconds: 10))).data(),
        containsPair('draft', 'legacy offline draft'),
      );

      // Simulate a pre-migration build that signed out without a write barrier.
      await services.auth.signOut();
      await services.auth.signInAnonymously();
      final migrated = ConnectionRecord.migrate(
        null,
        record.config!,
      ).completeMigration();
      session = ConnectionSession(
        record: migrated,
        save: (r) async => saved.add(r),
        waitForPendingWrites: () => services.firestore.waitForPendingWrites(),
        restart: () async => restarts++,
        timeout: const Duration(seconds: 3),
      );

      expect(await session.disconnect(), isTrue);
      expect(session.record.phase, ConnectionPhase.disconnecting);
      expect(session.record.persistenceSafetyEstablished, isFalse);
      expect(saved.single.phase, ConnectionPhase.disconnecting);

      // Cleanup signs out the active account but deliberately retains Firestore
      // persistence; the queued mutation remains associated with account A.
      await services.auth.signOut();
      final disconnected = session.record.finishDisconnect();
      expect(disconnected.persistenceSafetyEstablished, isFalse);
      await services.firestore.enableNetwork();
      await services.auth.signInWithEmailAndPassword(
        email: emailA,
        password: 'demo-password-1',
      );
      await services.firestore.waitForPendingWrites().timeout(
        const Duration(seconds: 30),
      );
      await pendingWrite.timeout(const Duration(seconds: 30));
      expect(
        (await ref.get(const GetOptions(source: Source.server))).data(),
        containsPair('draft', 'legacy offline draft'),
      );

      final reconnected = ConnectionRecord.connect(
        disconnected,
        record.config!,
      ).markJournalOpened();
      expect(reconnected.persistenceSafetyEstablished, isFalse);
      session = ConnectionSession(
        record: reconnected,
        save: (r) async => saved.add(r),
        waitForPendingWrites: () => services.firestore.waitForPendingWrites(),
        restart: () async => restarts++,
        timeout: const Duration(seconds: 3),
      );
      expect(await session.disconnect(), isTrue);
      expect(session.record.phase, ConnectionPhase.disconnecting);
      expect(session.record.persistenceSafetyEstablished, isFalse);
    },
  );
}

/// Pumps frames until [done] holds. Progress indicators never settle, so this
/// replaces pumpAndSettle while a disconnect runs.
Future<void> settle(
  WidgetTester t,
  bool Function() done, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final clock = Stopwatch()..start();
  while (!done()) {
    if (clock.elapsed > timeout) fail('Timed out waiting for the app');
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> pumpFor(WidgetTester t, Duration duration) async {
  final clock = Stopwatch()..start();
  while (clock.elapsed < duration) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
