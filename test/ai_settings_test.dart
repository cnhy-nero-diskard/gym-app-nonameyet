import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/ai_settings.dart';

void main() {
  test('the key source reads only the signed-in account', () async {
    final keys = {'owner': 'tsk-owner-key', 'other': 'tsk-other-key'};
    final read = <String>[];
    String? uid = 'owner';
    final source = accountKeySource(
      currentUid: () => uid,
      read: (u) async {
        read.add(u);
        return keys[u];
      },
    );
    expect(await source(), 'tsk-owner-key');
    uid = 'other';
    expect(await source(), 'tsk-other-key');
    uid = 'third';
    expect(await source(), isNull);
    uid = null;
    expect(await source(), isNull);
    expect(read, ['owner', 'other', 'third']);
  });

  test('masks all but the last four characters', () {
    expect(maskKey('tsk-1234567890abcd'), '••••abcd');
    expect(maskKey('  tsk-xyz9  '), '••••xyz9');
    expect(maskKey('abcd'), '••••');
    expect(maskKey('ab'), '••••');
    expect(maskKey('tsk-1234567890abcd'), isNot(contains('tsk')));
  });
}
