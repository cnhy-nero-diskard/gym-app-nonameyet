import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:pawisdom/connection/services.dart';
import 'package:pawisdom/journal_store.dart';
import 'package:pawisdom/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'import, choose a station, rest, log actual sets and revisit recovery',
    (t) async {
      await connectEmulators();
      final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
      final store = JournalStore(user.uid);
      await store.owner.collection('settings').doc('gym').set({
        'stations': [
          {
            'id': 'b',
            'name': 'Tower B',
            'aliases': [],
            'attachments': ['wrist handles'],
            'increment': 2.5,
            'unit': 'kg',
            'moves': [
              {'exercise': 'Cable row', 'movement': 'pull'},
            ],
          },
        ],
      });
      await t.pumpWidget(MaterialApp(home: JournalHome(uid: user.uid)));
      await t.pumpAndSettle();
      Future<void> press(Finder f, {double delta = 220}) async {
        if (f.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            f,
            delta,
            scrollable: find.byType(Scrollable).hitTestable().first,
          );
        }
        await t.ensureVisible(f.first);
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      Future<void> text(String label, {double delta = 220}) =>
          press(find.text(label), delta: delta);
      await press(find.byIcon(Icons.history));
      await press(find.byTooltip('Import workout notes'));
      await t.enterText(
        find.byType(TextField).first,
        '2026-09-01\nCable row tower B wrist handles 10kg 12rps (easy)',
      );
      await text('Preview sessions');
      await text('Approve selected sessions');
      expect(find.text('1 sessions saved'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await press(find.byIcon(Icons.edit_note));
      await text('Choose routine');
      await t.enterText(
        find.byType(TextField).first,
        'Bench press\nCable row @ Tower B / wrist handles',
      );
      await text('Review exercises');
      await text('Save and use routine');
      await text('Cable row');
      await text('Accept target');
      await text('Rest');
      expect(find.textContaining('Set 2 ·'), findsOneWidget);
      await text('Hard');
      await text('Accept revision');
      final note = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Workout note',
      );
      await t.ensureVisible(note);
      await t.enterText(note, 'Cable row 10kg 9x8rps');
      await t.pumpAndSettle();
      await text('Finish');
      await text('Finish workout');
      await press(find.byIcon(Icons.history));
      await text('Cable row 10kg 9x8rps');
      expect(find.textContaining('10 kg × 9'), findsWidgets);
      await text('Add recovery note');
      await t.enterText(find.byType(TextField).last, 'Soreness the next day');
      await text('Save');
      expect(find.text('Soreness the next day'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await text('Soreness the next day');
      await text('Open linked workout');
      expect(find.text('Cable row 10kg 9x8rps'), findsOneWidget);
      final saved = await store.sessions
          .where('source', isEqualTo: 'Workout note')
          .get(const GetOptions(source: Source.server));
      final data = saved.docs.single.data();
      final a = (data['annotations'] as Map).values.single['annotation'];
      expect(a['sets'].map((s) => s['reps']['value']).toList(), [9, 8]);
      expect(a['station']['value'], 'Tower B');
      expect(a['attachment']['value'], 'wrist handles');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );
}
