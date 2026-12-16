@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// tool/check_apk.sh reads the signer from apksigner's output, whose format
/// changed in build-tools 37. These tests run it against a stand-in SDK whose
/// apksigner prints a given output, so they don't depend on the build-tools
/// installed here.
void main() {
  final script = File('tool/check_apk.sh').absolute.path;
  const release =
      '42a704863f141c4604d2da5ba096312692c47db4c27fb45dbe725d67bd189ed7';
  const other =
      '7b2475a74dd7d5f1c8d5a1a2f3e4d5c6b7a8f9e0d1c2b3a4f5e6d7c8b9a0f1e2';
  late Directory temp;
  late String apk;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('check_apk');
    final tools = Directory('${temp.path}/sdk/build-tools/99.0.0')
      ..createSync(recursive: true);
    // apksigner prints the file named by FAKE_APKSIGNER_OUTPUT.
    File('${tools.path}/apksigner')
        .writeAsStringSync('#!/bin/sh\ncat "\$FAKE_APKSIGNER_OUTPUT"\n');
    File('${tools.path}/aapt2')
        .writeAsStringSync('#!/bin/sh\necho dev.diskard.pawisdom\n');
    Process.runSync('chmod', [
      '+x',
      '${tools.path}/apksigner',
      '${tools.path}/aapt2',
    ]);
    apk = '${temp.path}/pawisdom-0.2.1+7-public.apk';
    Process.runSync('python3', [
      '-I',
      '-c',
      'import sys, zipfile\n'
          'with zipfile.ZipFile(sys.argv[1], "w") as apk:\n'
          '    apk.writestr("classes.dex", "plain")',
      apk,
    ]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<ProcessResult> check(String apksignerOutput) {
    final output = File('${temp.path}/apksigner.txt')
      ..writeAsStringSync(apksignerOutput);
    return Process.run(
      'bash',
      [script, apk, '--public', '--cert', release],
      environment: {
        'ANDROID_HOME': '${temp.path}/sdk',
        'ANDROID_SDK_ROOT': '${temp.path}/sdk',
        'FAKE_APKSIGNER_OUTPUT': output.path,
      },
    );
  }

  /// Up to build-tools 36: one "Signer #1" block.
  String numbered(String digest, {String dn = 'CN=Pawisdom'}) =>
      '''
Verifies
Verified using v2 scheme (APK Signature Scheme v2): true
Number of signers: 1
Signer #1 certificate DN: $dn
Signer #1 certificate SHA-256 digest: $digest
Signer #1 certificate SHA-1 digest: 95b718ce2f34
Signer #1 public key SHA-256 digest: a6df9505f465
''';

  /// From build-tools 37: a block per signature scheme.
  String perScheme(
    Map<String, String> digests, {
    String dn = 'CN=Pawisdom',
    int signers = 1,
  }) =>
      'Verifies\n'
      'Verified using v2 scheme (APK Signature Scheme v2): true\n'
      'Verified using v3.2 scheme (APK Signature Scheme v3.2): false\n'
      'Number of signers: $signers\n'
      '${[for (final MapEntry(:key, :value) in digests.entries) '$key Signer: certificate DN: $dn\n'
            '$key Signer: certificate SHA-256 digest: $value\n'
            '$key Signer: public key SHA-256 digest: a6df9505f465\n'].join()}';

  const signed =
      'ok    signed by the release certificate '
      '42A704863F141C4604D2DA5BA096312692C47DB4C27FB45DBE725D67BD189ED7';

  test('reads the build-tools 36 signer block', () async {
    final result = await check(numbered(release));
    expect(result.stdout, contains('$signed (CN=Pawisdom)'));
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  test('reads the build-tools 37 per-scheme signer block', () async {
    final result = await check(perScheme({'V2': release}));
    expect(result.stdout, contains('$signed (CN=Pawisdom)'));
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  test('accepts several schemes naming the same certificate', () async {
    final result = await check(perScheme({'V2': release, 'V3': release}));
    expect(result.stdout, contains(signed));
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  test('ignores a source stamp certificate', () async {
    final result = await check(
      '${perScheme({'V2': release})}'
      'Source Stamp Signer: certificate DN: CN=Stamp\n'
      'Source Stamp Signer: certificate SHA-256 digest: $other\n',
    );
    expect(result.stdout, contains(signed));
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  test('refuses another key in the build-tools 37 format', () async {
    final result = await check(perScheme({'V2': other}));
    expect(result.exitCode, 1);
    expect(
      result.stdout,
      contains('FAIL  signer does not match the release certificate'),
    );
    expect(result.stdout, contains('actual   ${other.toUpperCase()}'));
  });

  test('refuses a debug key in the build-tools 37 format', () async {
    final result = await check(
      perScheme({'V2': release}, dn: 'C=US, O=Android, CN=Android Debug'),
    );
    expect(result.exitCode, 1);
    expect(
      result.stdout,
      contains('FAIL  signed with an Android debug certificate'),
    );
  });

  test('refuses schemes that name different certificates', () async {
    final result = await check(perScheme({'V2': release, 'V3': other}));
    expect(result.exitCode, 1);
    expect(
      result.stdout,
      contains('FAIL  the signature schemes name different certificates'),
    );
  });

  test('refuses more than one signer', () async {
    final result = await check(perScheme({'V2': release}, signers: 2));
    expect(result.exitCode, 1);
    expect(result.stdout, contains('FAIL  expected exactly one signer'));
  });

  test('fails closed on output it cannot read', () async {
    final result = await check(
      'Verifies\nNumber of signers: 1\n'
      'Signer one, cert fingerprint: $release\n',
    );
    expect(result.exitCode, 1);
    expect(
      result.stdout,
      contains(
        'FAIL  apksigner printed no signer certificate this check can '
        'read',
      ),
    );
    expect(result.stdout, contains('      Signer one, cert fingerprint'));
  });
}
