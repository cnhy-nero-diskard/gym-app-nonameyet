import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/rest_timer.dart';
import 'package:pawisdom/updates/checks.dart';
import 'package:pawisdom/updates/settings.dart';

Map<String, dynamic> _state(int deadline) => {
  'seconds': 90,
  'deadline': deadline,
  'alerts': true,
  'exact': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(RestTimer.channel, null));

  testWidgets('a restored empty draft stays unsafe until rest expires', (
    tester,
  ) async {
    final delayedRead = Completer<Map<String, dynamic>?>();
    var now = 100000;
    var status = RestStatus.unknown;
    messenger.setMockMethodCallHandler(RestTimer.channel, (call) async {
      expect(call.method, 'read');
      return delayedRead.future;
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final key = GlobalKey<UpdateState>();
    await tester.pumpWidget(
      MaterialApp(
        home: UpdateHost(
          key: key,
          checks: Checks(enabled: false),
          child: Scaffold(
            body: RestTimer(
              owner: 'project/account',
              session: 'restored-session',
              onStart: () {},
              now: () => now,
              onStatus: (value) => status = value,
            ),
          ),
        ),
      ),
    );
    final update = key.currentState!;
    // The restored draft is empty and ready; only an authoritative idle rest
    // status can make it safe for an update prompt or installer handoff.
    update.workout = () => restBlocksUpdates(status);
    expect(status, RestStatus.unknown);
    expect(update.safe, isFalse);

    delayedRead.complete(_state(now + 1000));
    await tester.pump();
    await tester.pump();
    expect(status, RestStatus.running);
    expect(update.safe, isFalse);

    now += 1000;
    await tester.pump(const Duration(milliseconds: 250));
    expect(status, RestStatus.idle);
    expect(update.safe, isTrue);
  });

  testWidgets('a failed rest read stays unsafe until retry succeeds', (
    tester,
  ) async {
    var reads = 0;
    var status = RestStatus.unknown;
    messenger.setMockMethodCallHandler(RestTimer.channel, (call) async {
      expect(call.method, 'read');
      if (reads++ == 0) throw PlatformException(code: 'offline');
      return _state(0);
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final key = GlobalKey<UpdateState>();
    await tester.pumpWidget(
      MaterialApp(
        home: UpdateHost(
          key: key,
          checks: Checks(enabled: false),
          child: Scaffold(
            body: RestTimer(
              owner: 'project/account',
              session: 'restored-session',
              onStart: () {},
              onStatus: (value) => status = value,
            ),
          ),
        ),
      ),
    );
    final update = key.currentState!..workout = () => restBlocksUpdates(status);
    await tester.pumpAndSettle();
    expect(status, RestStatus.unavailable);
    expect(update.safe, isFalse);
    expect(find.text('Retry rest timer'), findsOneWidget);

    await tester.tap(find.text('Retry rest timer'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(status, RestStatus.idle);
    expect(update.safe, isTrue);
  });
}
