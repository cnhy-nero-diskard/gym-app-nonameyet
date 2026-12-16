@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The mark as tool/build_release.sh reads it.
int readMark() => int.parse(
  File('android/personal-high-water-mark')
      .readAsLinesSync()
      .where((line) => !line.trimLeft().startsWith('#'))
      .join()
      .trim(),
);

void main() {
  late Directory temp;
  late String defines;
  late String bin;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('build_release');
    defines = '${temp.path}/defines.json';
    File(defines).writeAsStringSync('{}');
    // Stands in for flutter: a code that gets past the check ends here.
    bin = '${temp.path}/bin';
    Directory(bin).createSync();
    final flutter = File('$bin/flutter')
      ..writeAsStringSync('#!/bin/sh\necho "flutter \$*"\nexit 7\n');
    Process.runSync('chmod', ['+x', flutter.path]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<ProcessResult> build(List<String> args) => Process.run(
    'bash',
    ['tool/build_release.sh', 'personal', ...args],
    environment: {
      'PAWISDOM_DEFINE_FILE': defines,
      'PATH': '$bin:${Platform.environment['PATH']}',
    },
  );

  test('the mark covers every personal code issued so far', () {
    expect(readMark(), greaterThanOrEqualTo(3));
  });

  for (final (name, offset) in [('equal', 0), ('lower', -1)]) {
    test('refuses a personal code $name to the mark', () async {
      final code = readMark() + offset;
      final result = await build(['--build-number', '$code']);
      expect(result.exitCode, 1);
      expect(result.stderr, contains('at or below the personal high-water'));
      expect(result.stdout, isNot(contains('flutter build')));
    });
  }

  test('refuses the pubspec code when no build number is given', () async {
    final result = await build([]);
    expect(result.exitCode, 1);
    expect(result.stderr, contains('at or below the personal high-water'));
    expect(result.stdout, isNot(contains('flutter build')));
  });

  test('refuses an equal code given as --build-number=', () async {
    final result = await build(['--build-number=${readMark()}']);
    expect(result.exitCode, 1);
    expect(result.stdout, isNot(contains('flutter build')));
  });

  test('builds a personal code above the mark', () async {
    final result = await build(['--build-number', '${readMark() + 1}']);
    expect(result.stdout, contains('flutter build apk --release'));
    expect(result.exitCode, 7, reason: 'the stand-in flutter ran');
  });
}
