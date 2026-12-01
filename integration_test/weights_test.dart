import 'package:firebase_auth/firebase_auth.dart';
import 'package:fitness_journal/account.dart';
import 'package:fitness_journal/journal_store.dart';
import 'package:fitness_journal/weights.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('overlapping CSV previews save only new valid readings', (
    t,
  ) async {
    await connectFirebase();
    final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
    final store = JournalStore(user.uid);
    Future<void> import(String data, int expected) async {
      await t.pumpWidget(
        MaterialApp(
          home: WeightImport(key: UniqueKey(), store: store),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, data);
      await t.tap(find.text('Preview CSV'));
      await t.pumpAndSettle();
      final save = find.text('Save $expected valid readings');
      await t.scrollUntilVisible(
        save,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(save);
      await t.pumpAndSettle();
      expect(find.text('Saved $expected new weigh-ins.'), findsOneWidget);
    }

    await import(
      'Date,Weight,Unit\n2026-01-01,70,kg\n2026-01-02,154.3,lb\n2026-01-03,71,\n2026-01-04,invalid,kg',
      2,
    );
    await import('Date,Weight,Unit\n2026-01-01,70,kg\n2026-01-05,69,kg', 1);
    final saved = await store.sessions.where('kind', isEqualTo: 'weight').get();
    expect(saved.size, 3);
    expect(saved.docs.where((r) => r.data()['unit'] == 'lb').length, 1);
  });
}
