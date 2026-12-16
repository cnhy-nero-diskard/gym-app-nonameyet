@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Test fixtures only: these values follow Firebase's formats and belong to
// no real project.
final fixtureKey = 'AIza${'F' * 35}';
const fixtureAppId = '1:123456789012:android:0123456789abcdef';

/// Whether tool/check_apk.sh can find apksigner and aapt2 here.
bool get hasBuildTools {
  final home = Platform.environment['HOME'];
  final sdks = [
    Platform.environment['ANDROID_HOME'],
    Platform.environment['ANDROID_SDK_ROOT'],
    if (home != null) ...['$home/Library/Android/sdk', '$home/Android/Sdk'],
  ];
  for (final sdk in sdks.nonNulls) {
    final tools = Directory('$sdk/build-tools');
    if (tools.existsSync() &&
        tools.listSync().any(
          (dir) => File('${dir.path}/apksigner').existsSync(),
        )) {
      return true;
    }
  }
  return false;
}

void main() {
  late Directory temp;
  late String bin;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('smoke_public_apk');
    // Records any device access; the gate must stop before it.
    bin = '${temp.path}/bin';
    Directory(bin).createSync();
    final adb = File('$bin/adb')
      ..writeAsStringSync(
        '#!/bin/sh\necho "adb \$*" >> "${temp.path}/adb-calls"\nexit 1\n',
      );
    Process.runSync('chmod', ['+x', adb.path]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  /// An archive shaped like a personal build: it carries Firebase client
  /// configuration among its entries.
  String personalApk(String name) {
    final path = '${temp.path}/$name';
    final result = Process.runSync('python3', [
      '-I',
      '-c',
      '''
import json, sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as apk:
    apk.writestr("AndroidManifest.xml", "not a binary manifest")
    apk.writestr("assets/flutter_assets/firebase.json",
                 json.dumps({"apiKey": sys.argv[2], "appId": sys.argv[3]}))
''',
      path,
      fixtureKey,
      fixtureAppId,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return path;
  }

  Future<ProcessResult> smoke(String apk) => Process.run(
    'bash',
    ['tool/smoke_public_apk.sh', apk],
    environment: {'PATH': '$bin:${Platform.environment['PATH']}'},
  );

  test(
    'a personal artifact fails the public gate before any device is used',
    () async {
      final result = await smoke(personalApk('pawisdom-0.2.0+6-public.apk'));
      expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
      expect(
        result.stdout,
        contains(
          'FAIL  Google API key pattern (AIza…) found in: '
          'assets/flutter_assets/firebase.json',
        ),
      );
      expect(
        result.stdout,
        contains(
          'FAIL  Firebase Android app ID pattern found in: '
          'assets/flutter_assets/firebase.json',
        ),
      );
      expect(result.stderr, contains('The public gate refused'));
      expect('${result.stdout}${result.stderr}', isNot(contains(fixtureKey)));
      expect(File('${temp.path}/adb-calls').existsSync(), isFalse);
    },
    skip: hasBuildTools ? false : 'needs Android build-tools',
  );

  test('refuses a file not named as a public release APK', () async {
    final result = await smoke(personalApk('pawisdom-0.2.0+6-personal.apk'));
    expect(result.exitCode, 1);
    expect(result.stderr, contains('is not named like a public release APK'));
    expect(result.stdout, isNot(contains('Public gate')));
    expect(File('${temp.path}/adb-calls').existsSync(), isFalse);
  });

  test('needs an APK', () async {
    final result = await smoke('${temp.path}/missing.apk');
    expect(result.exitCode, 2);
  });
}
