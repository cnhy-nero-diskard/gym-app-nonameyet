import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/record.dart';
import 'package:pawisdom/connection/startup.dart';
import 'package:pawisdom/main.dart' show AuthGate;
import 'package:pawisdom/updates/checks.dart';
import 'package:pawisdom/updates/release.dart';
import 'package:pawisdom/updates/settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late int now;
  const release = Release('1.2.3', 9, 'release notes remain available');

  Checks checks() => Checks(
    enabled: true,
    now: () => DateTime.fromMillisecondsSinceEpoch(now),
    reader: (_) async => release,
  );

  setUp(() {
    now = DateTime.now().millisecondsSinceEpoch;
    messenger.setMockMethodCallHandler(updatesChannel, (call) async {
      if (call.method == 'startup') return false;
      if (call.method == 'state') {
        return {'installed': 8, 'attempt': now, 'skip': 0};
      }
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(updatesChannel, null));

  Future<void> manualCheck(WidgetTester tester) async {
    final menu = find.byType(PopupMenuButton<String>);
    expect(menu, findsOneWidget);
    final button = tester.widget<PopupMenuButton<String>>(menu);
    final items = button.itemBuilder(tester.element(menu));
    expect(
      items.whereType<PopupMenuItem<String>>().any(
        (item) => item.value == 'check',
      ),
      isTrue,
    );
    button.onSelected!('check');
    await tester.pump();
    await tester.pump();
    expect(find.text(release.notes), findsOneWidget);
  }

  testWidgets('updates stay reachable during a stalled Firebase connection', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final connecting = Completer<void>();
    final record = ConnectionRecord.connect(
      null,
      const ClientConfig(
        projectId: 'test-project',
        projectNumber: '123456789',
        appId: '1:123456789:android:abcdef',
        apiKey: 'test-key',
      ),
    ).markJournalOpened();
    await tester.pumpWidget(
      MaterialApp(
        home: UpdateHost(
          checks: checks(),
          child: Startup(
            journal: (_) => const SizedBox.shrink(),
            load: () async => Saved(record),
            save: (_) async {},
            connect: (_) => connecting.future,
            pickFile: () async => null,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await manualCheck(tester);
  });

  testWidgets('updates stay reachable before the first auth event', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final auth = StreamController<User?>();
    addTearDown(auth.close);
    await tester.pumpWidget(
      MaterialApp(
        home: UpdateHost(
          checks: checks(),
          child: AuthGate(authState: auth.stream),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await manualCheck(tester);
  });
}
