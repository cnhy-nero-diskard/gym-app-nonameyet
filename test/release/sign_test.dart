@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

// Test fixtures only: no real key or password.
const storePassword = 'fixture-store-password';
const keyPassword = 'fixture-key-password';
const keyAlias = 'pawisdom';
final keystore = utf8.encode('fixture keystore bytes');

/// Stands in for tool/build_release.sh: records what it was given, then
/// behaves as FAKE_BUILD says.
const fakeBuild = r'''#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd -P)"
record="$RECORD"
mkdir -p "$record"
echo "$*" > "$record/args"
mode() { python3 -I -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
props="${PAWISDOM_KEY_PROPERTIES:-}"
echo "$props" > "$record/properties-path"
cp "$props" "$record/key.properties"
cp "$(dirname "$props")/release.jks" "$record/release.jks"
printf '%s %s %s\n' "$(mode "$(dirname "$props")")" "$(mode "$props")" \
  "$(mode "$(dirname "$props")/release.jks")" > "$record/modes"
env | sed -n 's/^\(PAWISDOM_[A-Z_]*\)=.*/\1/p' | sort > "$record/env"
write() { # name contents
  mkdir -p "$root/build/release"
  printf '%s' "$2" > "$root/build/release/$1"
  (cd "$root/build/release" && shasum -a 256 "$1" > "$1.sha256")
}
case "$FAKE_BUILD" in
  fail) echo "flutter build failed" >&2; exit 1 ;;
  ok) write "pawisdom-0.2.0+6-public.apk" "signed apk"
      write "pawisdom-0.2.0+6-personal.apk" "personal apk"
      echo stray > "$root/build/release/notes.txt" ;;
  other-version) write "pawisdom-0.2.1+6-public.apk" "signed apk" ;;
  bad-checksum) write "pawisdom-0.2.0+6-public.apk" "signed apk"
      echo "0000  pawisdom-0.2.0+6-public.apk" > "$root/build/release/pawisdom-0.2.0+6-public.apk.sha256" ;;
esac
''';

/// The file's SHA-256, as shasum prints it.
String sha256Of(String path) =>
    (Process.runSync('shasum', ['-a', '256', path]).stdout as String).split(
      ' ',
    )[0];

void main() {
  late Directory temp;
  late Directory root;
  late Directory runner;
  late String out;
  late File outputs;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('sign_release');
    root = Directory('${temp.path}/repo')..createSync();
    runner = Directory('${temp.path}/runner')..createSync();
    Directory('${root.path}/tool').createSync();
    File('tool/sign_release.sh').copySync('${root.path}/tool/sign_release.sh');
    File('${root.path}/tool/build_release.sh').writeAsStringSync(fakeBuild);
    Process.runSync('chmod', [
      '+x',
      '${root.path}/tool/sign_release.sh',
      '${root.path}/tool/build_release.sh',
    ]);
    out = '${temp.path}/assets';
    outputs = File('${temp.path}/outputs');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Map<String, String> secrets({String? without}) => {
    'PAWISDOM_KEYSTORE_BASE64': base64.encode(keystore),
    'PAWISDOM_STORE_PASSWORD': storePassword,
    'PAWISDOM_KEY_ALIAS': keyAlias,
    'PAWISDOM_KEY_PASSWORD': keyPassword,
  }..remove(without);

  Future<ProcessResult> sign(
    String mode, {
    Map<String, String>? environment,
    String version = '0.2.0',
    String code = '6',
  }) async {
    final result = await Process.run(
      'bash',
      ['${root.path}/tool/sign_release.sh', version, code, out, outputs.path],
      environment: {
        ...(environment ?? secrets()),
        'RUNNER_TEMP': runner.path,
        'RECORD': '${temp.path}/record',
        'FAKE_BUILD': mode,
      },
    );
    final printed = '${result.stdout}${result.stderr}';
    for (final secret in [
      storePassword,
      keyPassword,
      base64.encode(keystore),
    ]) {
      expect(
        printed,
        isNot(contains(secret)),
        reason: 'secrets stay unprinted',
      );
    }
    return result;
  }

  String recorded(String name) =>
      File('${temp.path}/record/$name').readAsStringSync();

  void expectNoSigningInputs() =>
      expect(runner.listSync(), isEmpty, reason: 'signing inputs are removed');

  test('builds with temporary signing inputs, then removes them', () async {
    final result = await sign('ok');
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(
      recorded('args').trim(),
      'public --build-name 0.2.0 --build-number 6',
    );
    expect(
      recorded('properties-path').trim(),
      startsWith('${runner.path}/pawisdom-signing.'),
    );
    expect(
      recorded('key.properties'),
      'storeFile=release.jks\n'
      'storePassword=$storePassword\n'
      'keyAlias=$keyAlias\n'
      'keyPassword=$keyPassword\n',
    );
    expect(File('${temp.path}/record/release.jks').readAsBytesSync(), keystore);
    expect(recorded('modes').trim(), '0o700 0o600 0o600');
    expect(
      recorded('env').trim(),
      'PAWISDOM_KEY_PROPERTIES',
      reason: 'the build sees no secret variables',
    );
    expectNoSigningInputs();
  });

  test('the artifact holds only the checked pair and its digest', () async {
    final result = await sign('ok');
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    const name = 'pawisdom-0.2.0+6-public.apk';
    final files = Directory(out).listSync().map((f) => f.uri.pathSegments.last);
    expect(files, unorderedEquals([name, '$name.sha256']));
    final digest = sha256Of('$out/$name');
    expect(File('$out/$name.sha256').readAsStringSync(), '$digest  $name\n');
    expect(readOutputs(outputs), {'digest': digest, 'apk': name});
  });

  test('removes signing inputs after a failed build', () async {
    final result = await sign('fail');
    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('flutter build failed'));
    expectNoSigningInputs();
    expect(Directory(out).existsSync(), isFalse);
    expect(readOutputs(outputs), isEmpty);
  });

  test('refuses an APK that carries another version', () async {
    final result = await sign('other-version');
    expect(result.exitCode, 1);
    expect(
      result.stderr,
      contains("didn't produce pawisdom-0.2.0+6-public.apk"),
    );
    expectNoSigningInputs();
    expect(Directory(out).existsSync(), isFalse);
  });

  test('refuses a checksum that does not match the APK', () async {
    final result = await sign('bad-checksum');
    expect(result.exitCode, 1);
    expect(result.stderr, contains("doesn't match the APK"));
    expectNoSigningInputs();
    expect(Directory(out).existsSync(), isFalse);
  });

  for (final name in [
    'PAWISDOM_KEYSTORE_BASE64',
    'PAWISDOM_STORE_PASSWORD',
    'PAWISDOM_KEY_ALIAS',
    'PAWISDOM_KEY_PASSWORD',
  ]) {
    test('refuses to start without $name', () async {
      final result = await sign('ok', environment: secrets(without: name));
      expect(result.exitCode, 1);
      expect(result.stderr, contains('$name is not set'));
      expect(Directory('${temp.path}/record').existsSync(), isFalse);
      expectNoSigningInputs();
    });
  }

  test('refuses a keystore that is not base64', () async {
    final result = await sign(
      'ok',
      environment: {...secrets(), 'PAWISDOM_KEYSTORE_BASE64': 'not base64!'},
    );
    expect(result.exitCode, 1);
    expect(result.stderr, contains('not valid base64'));
    expect(Directory('${temp.path}/record').existsSync(), isFalse);
    expectNoSigningInputs();
  });

  test('refuses a password key.properties cannot hold', () async {
    final result = await sign(
      'ok',
      environment: {...secrets(), 'PAWISDOM_KEY_PASSWORD': r'back\slash'},
    );
    expect(result.exitCode, 1);
    expect(result.stderr, contains('PAWISDOM_KEY_PASSWORD has a backslash'));
    expectNoSigningInputs();
  });

  test('refuses an existing asset folder', () async {
    Directory(out).createSync();
    File('$out/leftover.apk').writeAsStringSync('old');
    final result = await sign('ok');
    expect(result.exitCode, 1);
    expect(result.stderr, contains('already exists'));
    expect(Directory('${temp.path}/record').existsSync(), isFalse);
  });

  for (final (version, code) in [
    ('0.2.0-rc.1', '6'),
    ('v0.2.0', '6'),
    ('0.2.0', '0'),
    ('0.2.0', '2100000001'),
  ]) {
    test('refuses version $version with code $code', () async {
      final result = await sign('ok', version: version, code: code);
      expect(result.exitCode, 2);
      expect(Directory('${temp.path}/record').existsSync(), isFalse);
    });
  }
}
