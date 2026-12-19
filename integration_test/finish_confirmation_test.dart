import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/connection/services.dart';
import 'package:pawisdom/finish_confirmation.dart';
import 'package:pawisdom/journal_store.dart';
import 'package:pawisdom/live_note.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('only an explicit confirmation saves a workout or activity', (
    t,
  ) async {
    await connectEmulators();
    final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
    final store = JournalStore(user.uid);
    const server = GetOptions(source: Source.server);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Workout')),
          body: LiveNote(store: store),
        ),
      ),
    );
    await t.pumpAndSettle();

    final note = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Workout note',
    );
    Future<void> reveal(Finder finder, [double delta = 220]) async {
      if (finder.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          finder,
          delta,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
      }
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
    }

    Future<void> press(String label) async {
      final button = find.text(label);
      await reveal(button);
      await t.tap(button);
      await t.pumpAndSettle();
    }

    await press('Choose routine');
    await t.enterText(find.byType(TextField).first, 'Bench press\nCable row');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await press('Review exercises');
    await press('Save and use routine');
    await press('Cable row');
    const workout = 'Bench press 20kg 8rps';
    await reveal(note);
    await t.enterText(note, workout);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    // Let the debounced interpretation finish before comparing whole drafts.
    Future<Map<String, dynamic>> settledDraft() async {
      for (var attempt = 0; attempt < 50; attempt++) {
        final data = (await store.draft.get(server)).data()!;
        final annotations = data['annotations'] as Map;
        if (annotations.values.single['state'] != 'pending') return data;
        await t.pump(const Duration(milliseconds: 100));
      }
      fail('Draft interpretation did not settle');
    }

    Future<Map<String, dynamic>> settledDraftWithLine(String text) async {
      for (var attempt = 0; attempt < 50; attempt++) {
        final data = (await store.draft.get(server)).data()!;
        final lines = data['lines'] as List;
        final matches = lines.where((line) => line['text'] == text);
        if (matches.isNotEmpty) {
          final annotations = data['annotations'] as Map;
          final annotation = annotations[matches.first['id']] as Map?;
          if (annotation != null && annotation['state'] != 'pending') {
            return data;
          }
        }
        await t.pump(const Duration(milliseconds: 100));
      }
      fail('Draft line "$text" did not settle');
    }

    final draft = await settledDraft();
    expect(draft['items'], hasLength(2));
    expect(draft['activeId'], draft['items'][1]['id']);

    final finishBeforeFirstFrame = find.text('Finish');
    await reveal(finishBeforeFirstFrame);
    await t.tap(finishBeforeFirstFrame);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
    expect(find.byType(FinishConfirmation), findsNothing);
    expect(t.widget<TextField>(note).controller!.text, workout);
    expect((await store.draft.get(server)).data(), draft);
    expect((await store.sessions.get(server)).docs, isEmpty);

    for (final dismissal in ['expiry', 'back', 'background']) {
      await press('Finish');
      expect(find.byType(FinishConfirmation), findsOneWidget);
      switch (dismissal) {
        case 'expiry':
          await t.pump(const Duration(seconds: 5));
        case 'back':
          await t.binding.handlePopRoute();
        case 'background':
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await t.pumpAndSettle();
      expect(find.byType(FinishConfirmation), findsNothing);
      await reveal(note, -220);
      expect(t.widget<TextField>(note).controller!.text, workout);
      final active = find.widgetWithText(ChoiceChip, 'Cable row');
      await reveal(active, -220);
      expect(t.widget<ChoiceChip>(active).selected, isTrue);
      expect(find.byType(ChoiceChip), findsNWidgets(2));
      expect((await store.draft.get(server)).data(), draft);
      expect((await store.sessions.get(server)).docs, isEmpty);
    }

    final finish = find.text('Finish');
    await reveal(finish);
    final point = t.getCenter(finish);
    await t.tapAt(point);
    await t.tapAt(point);
    await t.pumpAndSettle();
    expect(
      find.byType(FinishConfirmation, skipOffstage: false),
      findsOneWidget,
    );
    await t.pump(kDoubleTapTimeout);
    await press('Finish workout');
    expect((await store.sessions.get(server)).docs.single['original'], workout);
    expect((await store.draft.get(server)).exists, isFalse);

    await reveal(note, -220);
    expect(t.widget<TextField>(note).controller!.text, isEmpty);
    const activity = 'pickleball 75 min';
    await t.enterText(note, activity);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    final activityDraft = await settledDraftWithLine(activity);
    await press('Finish');
    await press('Continue workout');
    expect(find.byType(FinishConfirmation), findsNothing);
    expect((await store.sessions.get(server)).size, 1);
    expect((await store.draft.get(server)).data(), activityDraft);

    await press('Finish');
    expect(find.byType(FinishConfirmation), findsOneWidget);
    expect((await store.sessions.get(server)).size, 1);
    expect((await store.draft.get(server)).data(), activityDraft);
    await t.pump(kDoubleTapTimeout);
    await press('Finish workout');
    final saved = (await store.sessions.get(server)).docs;
    expect(saved, hasLength(2));
    expect(
      saved.singleWhere((s) => s['kind'] == 'activity')['original'],
      activity,
    );
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
  });
}
