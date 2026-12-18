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

  tearDown(() {
    messenger.setMockMethodCallHandler(RestTimer.channel, null);
    messenger.setMockMethodCallHandler(updatesChannel, null);
  });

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

  testWidgets(
    'unknown status refreshes safely on mount and session replacement',
    (tester) async {
      final reads = <Completer<Map<String, dynamic>?>>[];
      final session = ValueNotifier('first');
      var status = RestStatus.unknown;
      messenger.setMockMethodCallHandler(RestTimer.channel, (call) async {
        expect(call.method, 'read');
        final read = Completer<Map<String, dynamic>?>();
        reads.add(read);
        return read.future;
      });
      messenger.setMockMethodCallHandler(updatesChannel, (call) async {
        if (call.method == 'startup') return false;
        if (call.method == 'state') {
          return {'installed': 8, 'attempt': 0, 'skip': 0};
        }
        return null;
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final key = GlobalKey<UpdateState>();
      await tester.pumpWidget(
        MaterialApp(
          home: UpdateHost(
            key: key,
            checks: Checks(enabled: true, reader: (_) async => null),
            child: Scaffold(
              appBar: AppBar(actions: const [UpdateSettings()]),
              body: Builder(
                builder: (context) {
                  final update = UpdateHost.of(context)!;
                  return ValueListenableBuilder<String>(
                    valueListenable: session,
                    builder: (context, value, _) => RestTimer(
                      key: ValueKey(value),
                      owner: 'project/account',
                      session: value,
                      onStart: () {},
                      onStatus: (value) {
                        status = value;
                        update.refresh();
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(status, RestStatus.unknown);
      expect(reads, hasLength(1));
      expect(find.byTooltip('Settings'), findsOneWidget);

      reads.first.complete(_state(0));
      await tester.pump();
      await tester.pump();
      expect(status, RestStatus.idle);

      session.value = 'replacement';
      await tester.pump();
      expect(status, RestStatus.unknown);
      expect(reads, hasLength(2));
      expect(tester.takeException(), isNull);

      reads.last.complete(_state(0));
      await tester.pump();
      await tester.pump();
      expect(status, RestStatus.idle);
      expect(tester.takeException(), isNull);
      session.dispose();
    },
  );
}
