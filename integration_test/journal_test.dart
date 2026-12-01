import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fitness_journal/account.dart';
import 'package:fitness_journal/import_notes.dart';
import 'package:fitness_journal/journal_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'reviews dated and undated source and retries the same approved batch',
    (tester) async {
      await connectFirebase();
      await FirebaseAuth.instance.signInAnonymously();
      final store = JournalStore(FirebaseAuth.instance.currentUser!.uid);
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            home: HistoricalImport(key: UniqueKey(), store: store),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> press(String label) async {
        final target = find.text(label);
        if (target.evaluate().isEmpty ||
            target.hitTestable().evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            target,
            250,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await open();
      const source =
          '2026-10-01\nCable tower A\nCable row 20kg 12rps\n\nBench press 10kg 8rps';
      await tester.enterText(find.byType(TextField).first, source);
      await press('Preview sessions');
      await press('Approve selected sessions');
      expect(find.text('2 sessions saved'), findsOneWidget);
      final sessions = await store.sessions.get(
        const GetOptions(source: Source.server),
      );
      expect(sessions.size, 2);
      final undated = sessions.docs.singleWhere(
        (d) => d.data()['date'] == null,
      );
      expect(undated.data()['sourceOrder'], 2);
      expect(undated.data()['sourceNote'], source);
      final originalIds = sessions.docs.map((s) => s.id).toSet();
      await store.owner.collection('state').doc('noteImport').update({
        'saved': false,
      });
      await open();
      await press('Approve selected sessions');
      final retried = await store.sessions.get(
        const GetOptions(source: Source.server),
      );
      expect(retried.docs.map((s) => s.id).toSet(), originalIds);
    },
  );
}
