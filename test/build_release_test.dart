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
    // Stands in for flutter: a code that gets past the check ends here. It
    // counts its runs, and the first FAKE_NETWORK_FAILURES of them fail with
    // FAKE_NETWORK_ERROR, Flutter's summary of a Gradle download failure.
    bin = '${temp.path}/bin';
    Directory(bin).createSync();
    final flutter = File('$bin/flutter')
      ..writeAsStringSync(r'''
#!/bin/sh
echo "flutter $*"
runs=$(($(cat "$FAKE_FLUTTER_RUNS" 2>/dev/null || echo 0) + 1))
echo "$runs" > "$FAKE_FLUTTER_RUNS"
if [ "$runs" -le "${FAKE_NETWORK_FAILURES:-0}" ]; then
  echo "${FAKE_NETWORK_ERROR:-[!] Gradle threw an error while downloading artifacts from the network.}" >&2
  exit 1
fi
exit 7
''');
    Process.runSync('chmod', ['+x', flutter.path]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<ProcessResult> build(
    List<String> args, {
    String? root,
    Map<String, String> environment = const {},
  }) => Process.run(
    'bash',
    ['${root ?? '.'}/tool/build_release.sh', 'personal', ...args],
    environment: {
      'PAWISDOM_DEFINE_FILE': defines,
      'PATH': '$bin:${Platform.environment['PATH']}',
      'FAKE_FLUTTER_RUNS': '${temp.path}/runs',
      ...environment,
    },
  );

  /// How many times the stand-in flutter ran.
  int runs() {
    final file = File('${temp.path}/runs');
    return file.existsSync() ? int.parse(file.readAsStringSync().trim()) : 0;
  }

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

  group('after a network error', () {
    Future<ProcessResult> flaky(int failures, {String? error, String? waits}) =>
        build(
          ['--build-number', '${readMark() + 1}'],
          environment: {
            'FAKE_NETWORK_FAILURES': '$failures',
            'PAWISDOM_NETWORK_RETRY_WAITS': waits ?? '0 0',
            'FAKE_NETWORK_ERROR': ?error,
          },
        );

    test('builds again after each wait', () async {
      final result = await flaky(2);
      expect(runs(), 3);
      expect(result.exitCode, 7, reason: 'the third build ran');
      expect(result.stderr, contains('Building again in 0s (retry 1 of 2)'));
      expect(result.stderr, contains('Building again in 0s (retry 2 of 2)'));
    });

    test('builds again after a 429 from Gradle', () async {
      final result = await flaky(
        1,
        error: '> Received status code 429 from server: Too Many Requests',
      );
      expect(runs(), 2);
      expect(result.exitCode, 7);
    });

    test('stops when the waits run out', () async {
      final result = await flaky(5);
      expect(runs(), 3);
      expect(result.exitCode, 1);
      expect(
        result.stdout,
        contains('Gradle threw an error while downloading'),
      );
    });

    test('builds once when no waits are set', () async {
      final result = await flaky(1, waits: '');
      expect(runs(), 1);
      expect(result.exitCode, 1);
    });

    test('never builds again after another failure', () async {
      final result = await flaky(1, error: 'FAILURE: Build failed.');
      expect(runs(), 1);
      expect(result.exitCode, 1);
      expect(result.stderr, isNot(contains('Building again')));
    });

    test('refuses waits that are not whole seconds', () async {
      final result = await flaky(0, waits: '2m');
      expect(result.exitCode, 2);
      expect(result.stderr, contains('must list whole seconds'));
      expect(runs(), 0);
    });
  });
}
