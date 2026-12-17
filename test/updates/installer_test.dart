import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/updates/checks.dart';
import 'package:pawisdom/updates/installer.dart';
import 'package:pawisdom/updates/release.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(
    () => TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    ),
  );
  final calls = <String>[];
  Future<InstallOutcome> attempt({
    bool consent = true,
    bool grant = true,
    bool valid = true,
    bool busy = false,
  }) {
    calls.clear();
    var safe = true;
    messenger.setMockMethodCallHandler(updatesChannel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'allowed':
          return false;
        case 'permission':
          return grant;
        case 'verify':
          safe = !busy;
          return valid;
        case 'install':
          return null;
        default:
          fail(call.method);
      }
    });
    return install(
      const Release('1.2.3', 12, ''),
      safe: () => safe,
      explain: () async => consent,
    );
  }

  tearDown(() => messenger.setMockMethodCallHandler(updatesChannel, null));
  test(
    'cancel rationale or deny permission without repeated prompts',
    () async {
      expect(await attempt(consent: false), InstallOutcome.denied);
      expect(calls, ['allowed']);
      expect(await attempt(grant: false), InstallOutcome.denied);
      expect(calls, ['allowed', 'permission']);
    },
  );
  test(
    'revalidate and recheck workout after settings before launching',
    () async {
      expect(await attempt(valid: false), InstallOutcome.invalid);
      expect(calls, ['allowed', 'permission', 'verify']);
      expect(await attempt(busy: true), InstallOutcome.deferred);
      expect(calls, ['allowed', 'permission', 'verify']);
    },
  );
  test(
    'return from installer including cancellation never implies success',
    () async {
      expect(await attempt(), InstallOutcome.returned);
      expect(calls, ['allowed', 'permission', 'verify', 'install']);
    },
  );

  testWidgets('permission result can arrive before resume', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final outcome = attempt();
    await tester.pump();
    expect(calls, ['allowed', 'permission']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(await outcome, InstallOutcome.returned);
  });
}
