import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fitness_journal/account.dart';
import 'package:fitness_journal/history.dart';
import 'package:fitness_journal/journal_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'keeps cached private history and source detail scoped to each account',
    (t) async {
      await connectFirebase();
      final stores = <JournalStore>[];
      final suffix = DateTime.now().microsecondsSinceEpoch;
      for (final name in ['first', 'second']) {
        final auth = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: '$name-$suffix@example.test',
          password: 'fixture-$suffix',
        );
        final store = JournalStore(auth.user!.uid);
        stores.add(store);
        await store.sessions.doc('record').set({
          'kind': 'workout',
          'source': 'Historical note',
          'original': '$name private note',
          'date': null,
          'sourceOrder': 1,
        });
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: History(key: ValueKey(store.owner.id), store: store),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('$name private note'), findsOneWidget);
        await t.tap(find.text('$name private note'));
        await t.pumpAndSettle();
        expect(find.text('Undated · Historical note'), findsOneWidget);
        expect(find.text('Source session 1'), findsOneWidget);
        await t.pageBack();
        await t.pumpAndSettle();
      }
      await FirebaseFirestore.instance.disableNetwork();
      try {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: History(key: UniqueKey(), store: stores.last),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('first private note'), findsNothing);
        expect(find.text('second private note'), findsOneWidget);
      } finally {
        await FirebaseFirestore.instance.enableNetwork();
      }
    },
  );
}
