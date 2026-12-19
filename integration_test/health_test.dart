import 'package:firebase_auth/firebase_auth.dart';
import 'package:pawisdom/connection/services.dart';
import 'package:pawisdom/health.dart';
import 'package:pawisdom/journal_store.dart';
import 'package:pawisdom/live_note.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'imports permitted device records and preserves manual logging without access',
    (t) async {
      await connectEmulators();
      final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
      final store = JournalStore(user.uid);
      final connection = ConnectedWorkouts(store);
      await connection.status();
      expect(connection.enabled, isFalse);
      if (const bool.fromEnvironment('EXPECT_UNAVAILABLE')) {
        expect(connection.available, isFalse);
      }
      const fixture = String.fromEnvironment('HEALTH_FIXTURE_ORIGIN');
      if (fixture.isNotEmpty) {
        expect(connection.available, isTrue);
        // Use a dedicated test device with a synthetic workout and exercise permission.
        expect(connection.exercise, isTrue);
        await connection.toggle(true);
        final imported = (await store.sessions.get()).docs
            .where((r) => r.data()['origin'] == fixture)
            .single;
        expect(imported.data()['end'], isNotNull);
        expect(imported.data()['durationSeconds'], 3600);
        expect(imported.data()['sampleCount'], isNull);
        await imported.reference.update({
          'editedLabel': 'Pickleball',
          'label': 'Pickleball',
        });
        await connection.refresh();
        expect((await imported.reference.get()).data()!['label'], 'Pickleball');
        expect((await store.sessions.get()).size, 1);
        if (const bool.fromEnvironment('CHECK_HEART')) {
          await connection.allowHeart();
          final withHeart = (await imported.reference.get()).data()!;
          expect(withHeart['sampleCount'], 1);
          expect(withHeart['heartSummary'], '118–118 BPM');
        }
        await removeConnected(store, imported.id);
        await connection.refresh();
        final removed = (await imported.reference.get()).data()!;
        expect(removed['removed'], true);
        expect(removed.containsKey('label'), false);
        expect((await imported.reference.collection('pulse').get()).size, 0);
        await connection.toggle(false);
        await connection.refresh();
        expect(connection.enabled, false);
      }
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: LiveNote(store: store)),
        ),
      );
      await t.pumpAndSettle();
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Workout note',
      );
      await t.enterText(field, 'pickleball 75 min');
      await t.pumpAndSettle();
      final finish = find.text('Finish');
      await t.scrollUntilVisible(
        finish,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(finish);
      await t.pumpAndSettle();
      await t.tap(find.text('Finish workout'));
      await t.pumpAndSettle();
      final manual =
          (await store.sessions.where('kind', isEqualTo: 'activity').get())
              .docs
              .single
              .data();
      expect(manual['activities'][0]['minutes'], 75);
      connection.dispose();
    },
  );
}
