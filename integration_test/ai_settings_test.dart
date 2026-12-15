import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:pawisdom/connection/services.dart';
import 'package:pawisdom/ai_settings.dart';
import 'package:pawisdom/jev.dart';
import 'package:pawisdom/journal_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('saves, masks, rejects and removes an account Jev key', (
    t,
  ) async {
    await connectEmulators();
    final owner = (await FirebaseAuth.instance.signInAnonymously()).user!;
    var check = KeyCheck.accepted;
    final checked = <String>[];

    Future<void> open(String uid) async {
      await t.pumpWidget(
        MaterialApp(
          home: AiSettings(
            key: UniqueKey(),
            store: JournalStore(uid),
            checkKey: (key) async {
              checked.add(key);
              return check;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> enter(String key) async {
      await t.enterText(find.byType(TextField), key);
      await t.tap(find.byType(FilledButton));
      await t.pumpAndSettle();
    }

    await open(owner.uid);
    expect(find.text('No key saved'), findsOneWidget);

    // Save a working key.
    await enter('tsk-working-key-abcd');
    expect(checked.last, 'tsk-working-key-abcd');
    expect(find.text('Key saved.'), findsOneWidget);
    expect(find.text('••••abcd'), findsOneWidget);
    expect(find.textContaining('tsk-working'), findsNothing);
    expect(await readJevKey(owner.uid), 'tsk-working-key-abcd');
    expect(await accountKeySource()(), 'tsk-working-key-abcd');

    // Rejected key.
    check = KeyCheck.rejected;
    await enter('tsk-rejected-key-wxyz');
    expect(
      find.text('Jev rejected this key. Nothing was saved.'),
      findsOneWidget,
    );
    expect(find.text('••••abcd'), findsOneWidget);
    expect(await readJevKey(owner.uid), 'tsk-working-key-abcd');

    // Jev unreachable while saving.
    check = KeyCheck.unchecked;
    await enter('tsk-unchecked-key-9876');
    expect(
      find.text('Key saved, but Jev could not be reached to check it.'),
      findsOneWidget,
    );
    expect(find.text('••••9876'), findsOneWidget);
    expect(await readJevKey(owner.uid), 'tsk-unchecked-key-9876');

    // Remove the key.
    await t.tap(find.text('Remove key'));
    await t.pumpAndSettle();
    expect(find.text('No key saved'), findsOneWidget);
    expect(await readJevKey(owner.uid), isNull);
    expect(await accountKeySource()(), isNull);

    // Another account on the same device.
    check = KeyCheck.accepted;
    await enter('tsk-owner-again-1111');
    await aiSettings(owner.uid).get(const GetOptions(source: Source.server));
    await FirebaseAuth.instance.signOut();
    final other = (await FirebaseAuth.instance.signInAnonymously()).user!;
    expect(other.uid, isNot(owner.uid));
    await open(other.uid);
    expect(find.text('No key saved'), findsOneWidget);
    expect(await accountKeySource()(), isNull);
    await expectLater(
      aiSettings(owner.uid).get(const GetOptions(source: Source.server)),
      throwsA(
        isA<FirebaseException>().having(
          (e) => e.code,
          'code',
          'permission-denied',
        ),
      ),
    );
  });
}
