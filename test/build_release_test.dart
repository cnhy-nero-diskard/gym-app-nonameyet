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

  Future<ProcessResult> build(List<String> args, {String? root}) => Process.run(
    'bash',
    ['${root ?? '.'}/tool/build_release.sh', 'personal', ...args],
    environment: {
      'PAWISDOM_DEFINE_FILE': defines,
      'PATH': '$bin:${Platform.environment['PATH']}',
    },
  );

  /// A copy of the script in its own root, with [version] in pubspec.yaml and
  /// the current mark, so a test of pubspec's code doesn't depend on the
  /// version this repository is at.
  String sandbox(String version) {
    final root = '${temp.path}/root';
    Directory('$root/tool').createSync(recursive: true);
    Directory('$root/android').createSync();
    File('tool/build_release.sh').copySync('$root/tool/build_release.sh');
    File('android/personal-high-water-mark')
        .copySync('$root/android/personal-high-water-mark');
    File('$root/pubspec.yaml')
        .writeAsStringSync('name: pawisdom\nversion: $version\n');
    return root;
  }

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
    final result = await build([], root: sandbox('0.1.0+${readMark()}'));
    expect(result.exitCode, 1);
    expect(result.stderr, contains('at or below the personal high-water'));
    expect(result.stdout, isNot(contains('flutter build')));
  });

  test('builds with a pubspec code above the mark', () async {
    final result = await build([], root: sandbox('0.2.0+${readMark() + 1}'));
    expect(result.stdout, contains('flutter build apk --release'));
    expect(result.exitCode, 7, reason: 'the stand-in flutter ran');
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
