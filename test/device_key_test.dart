import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/journal_store.dart';

void main() {
  test('keys device state by project and account', () {
    expect(deviceKey('demo-pawisdom-a', 'uid'), 'demo-pawisdom-a/uid');
  });

  test('the same UID in two projects gets two keys', () {
    expect(
      deviceKey('demo-pawisdom-a', 'uid'),
      isNot(deviceKey('demo-pawisdom-b', 'uid')),
    );
  });

  test('every valid project ID gives a key native code accepts', () {
    // Mirrors Connection.owner in Connection.kt.
    final native = RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]/[^/]+$');
    for (final project in ['demo-pawisdom-a', 'abcdef', 'a' * 30]) {
      expect(
        native.hasMatch(deviceKey(project, 'uid')),
        isTrue,
        reason: project,
      );
    }
    // A personal build's key, the UID alone, is refused.
    expect(native.hasMatch('uid'), isFalse);
    expect(native.hasMatch('demo-pawisdom-a/uid/extra'), isFalse);
  });
}
