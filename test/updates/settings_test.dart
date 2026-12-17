import 'dart:async';
import 'dart:io';

import 'package:pawisdom/updates/download.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/updates/checks.dart';
import 'package:pawisdom/updates/settings.dart';
import 'package:pawisdom/updates/release.dart';

class _Transfer extends Download {
  _Transfer(super.release);
  final finish = Completer<File>();
  @override
  Future<File> fetch(void Function(int, int?) progress, {File? target}) =>
      finish.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<String, int> prefs;
  late DateTime now;
  late int calls;
  Checks checks({bool enabled = true}) => Checks(
    enabled: enabled,
    now: () => now,
    reader: (code) async {
      calls++;
      expect(code, 8);
      return const Release('1.2.3', 9, '**plain notes**');
    },
  );
  setUp(() {
    calls = 0;
    now = DateTime.utc(2026);
    prefs = {'installed': 8, 'attempt': 0, 'skip': 0};
    messenger.setMockMethodCallHandler(updatesChannel, (call) async {
      if (call.method == 'startup') return false;
      if (call.method == 'state') return prefs;
      prefs[call.method] = call.arguments;
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(updatesChannel, null));
  test('private builds never request updates', () async {
    final c = checks(enabled: false);
    await c.check();
    await c.check(manual: true);
    expect(calls, 0);
    expect(prefs['attempt'], 0);
  });
  test(
    'coalesce, persist, respect rollback and allow exact 24 hours',
    () async {
      final c = checks();
      await Future.wait([c.check(), c.check(), c.check(manual: true)]);
      expect(calls, 1);
      final start = now;
      now = start.subtract(const Duration(days: 2));
      await checks().check();
      now = start.add(const Duration(hours: 24, milliseconds: -1));
      await checks().check();
      expect(calls, 1);
      await c.check(manual: true);
      expect(calls, 2);
      now = now.add(const Duration(milliseconds: 1));
      await checks().check();
      expect(calls, 3);
    },
  );
  Future<UpdateState> launch(
    WidgetTester tester, {
    bool busy = false,
    bool edit = false,
    Download Function(Release) create = Download.new,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final key = GlobalKey<UpdateState>();
    await tester.pumpWidget(
      MaterialApp(
        home: UpdateHost(
          key: key,
          createDownload: create,
          checks: checks(),
          child: Scaffold(
            appBar: AppBar(actions: const [UpdateSettings()]),
            body: TextField(autofocus: edit),
          ),
        ),
      ),
    );
    key.currentState!.workout = () => busy;
    await tester.pumpAndSettle();
    return key.currentState!;
  }

  final notes = find.text('**plain notes**');
  testWidgets(
    'Later lasts until next eligible launch, Skip persists but Settings bypasses',
    (tester) async {
      await launch(tester);
      expect(notes, findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      await launch(tester);
      expect(notes, findsNothing);
      now = now.add(const Duration(days: 1));
      await launch(tester);
      await tester.tap(find.text('Skip this version'));
      await tester.pumpAndSettle();
      now = now.add(const Duration(days: 1));
      await launch(tester);
      expect(notes, findsNothing);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(notes, findsOneWidget);
    },
  );
  testWidgets('wait for a workout to finish', (tester) async {
    final state = await launch(tester, busy: true);
    expect(notes, findsNothing);
    state.workout = () => false;
    state.refresh();
    await tester.pumpAndSettle();
    expect(notes, findsOneWidget);
  });
  testWidgets('defer during editing', (tester) async {
    await launch(tester, edit: true);
    await tester.enterText(find.byType(TextField), 'unsaved');
    expect(notes, findsNothing);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(notes, findsOneWidget);
  });

  testWidgets(
    'workout beginning during download defers installation until explicit resume',
    (tester) async {
      late _Transfer job;
      final state = await launch(tester, create: (r) => job = _Transfer(r));
      final actions = <String>[];
      messenger.setMockMethodCallHandler(updatesChannel, (call) async {
        actions.add(call.method);
        return call.method == 'install' ? null : true;
      });
      await tester.tap(find.text('Download'));
      await tester.pump(const Duration(milliseconds: 500));
      state.workout = () => true;
      job.finish.complete(File('fixture'));
      await tester.pumpAndSettle();
      expect(actions, ['verify']);
      expect(find.text('Install'), findsNothing);
      state.workout = () => false;
      state.refresh();
      await tester.pumpAndSettle();
      expect(actions, ['verify']);
      await tester.tap(find.text('Install'));
      await tester.pumpAndSettle();
      expect(actions, ['verify', 'allowed', 'verify', 'install']);
    },
  );
}
