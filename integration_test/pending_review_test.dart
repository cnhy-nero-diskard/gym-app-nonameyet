import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:pawisdom/connection/services.dart';
import 'package:pawisdom/decisions.dart';
import 'package:pawisdom/interpretation.dart';
import 'package:pawisdom/journal_store.dart';
import 'package:pawisdom/live_note.dart';
import 'package:pawisdom/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for Jev and Gemini, so the suite needs no key or live model.
class FakeDecider implements Decider {
  @override
  Future<Decision> decide(DecisionRequest request) async {
    expect(request.state, {'note_line': 'Bench press 10kg 12rps (easy)'});
    return const Decision({
      'observation_0': YesNoAnswer(0.95),
      'kind_0': ChoiceAnswer('effort', 0.9),
    }, 'fake-decider');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  decider = FakeDecider();
  testWidgets(
    'resumes an offline finished interpretation when the journal reopens',
    (t) async {
      await connectEmulators();
      final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
      final store = JournalStore(user.uid);
      final session = store.sessions.doc();
      final lines = <Json>[
        {'id': 'line', 'revision': 1, 'text': 'Bench press 10kg 12rps (easy)'},
      ];
      final entries = annotateLines(lines, defaultRules, {});
      await FirebaseFirestore.instance.disableNetwork();
      final queued = session.set({
        'id': session.id,
        'original': lines.first['text'],
        'lines': lines,
        'date': Timestamp.now(),
        'source': 'Workout note',
        'annotations': entries,
        'interpretationRules': defaultRules,
        'awaitingModel': true,
      });
      try {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(body: LiveNote(store: store)),
          ),
        );
        await t.pumpAndSettle();
        final cached = await session.get(
          const GetOptions(source: Source.cache),
        );
        expect(cached.data()!['awaitingModel'], true);
      } finally {
        await FirebaseFirestore.instance.enableNetwork();
      }
      await queued;
      final finished = await session
          .snapshots()
          .firstWhere((d) => d.data()?['awaitingModel'] == false)
          .timeout(const Duration(seconds: 80));
      expect(finished.data()!['original'], lines.first['text']);
      final reviewed = finished.data()!['annotations']['line'];
      expect(reviewed['state'], 'suggested');
      expect(reviewed['annotation']['sets'].length, 3);
      expect(reviewed['annotation']['exercise']['value'], 'Bench press');
      expect(reviewed['annotation']['context']['effort'], 'easy');
      expect(reviewed['annotation']['context']['model'], 'fake-decider');
    },
  );
}
