import 'package:fitness_journal/account.dart';
import 'package:fitness_journal/journal_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('switches between returning and new accounts', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SignIn()));
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Use existing account'), findsOneWidget);
    await tester.tap(find.text('Use existing account'));
    await tester.pumpAndSettle();
    expect(find.text('Create an account'), findsOneWidget);
  });

  test(
    'editing and inserting preserve unrelated line identities and revisions',
    () {
      int next = 0;
      String newId() => 'line${next++}';
      final initial = reviseLines([], 'Curl\nRow\nPress', newId);
      final edited = reviseLines(initial, 'Curl\nRow 10kg\nPress', newId);
      expect(edited[1]['id'], initial[1]['id']);
      expect(edited[1]['revision'], 2);
      final inserted = reviseLines(
        edited,
        'Curl\nWarm-up\nRow 10kg\nPress',
        newId,
      );
      expect(inserted[2], edited[1]);
      expect(inserted.last, initial.last);
      expect(inserted[1]['id'], isNot(initial[1]['id']));
    },
  );
}
