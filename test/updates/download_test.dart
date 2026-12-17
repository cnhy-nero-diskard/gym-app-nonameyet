import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pawisdom/updates/download.dart';
import 'package:pawisdom/updates/release.dart';

void main() {
  const release = Release('1.0.0', 9, '');
  final bytes = utf8.encode('test');
  final line = '${sha256.convert(bytes)}  ${release.apk}\n';
  late File target;
  setUp(() {
    target = File('${Directory.systemTemp.createTempSync().path}/test.apk');
  });
  tearDown(() => target.parent.deleteSync(recursive: true));
  Download job({
    String? checksum,
    String? redirect,
    int limit = 4,
    bool interrupted = false,
  }) {
    return Download(
      release,
      limit: limit,
      client: MockClient.streaming((req, _) async {
        if (req.url == release.asset(checksum: true)) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(checksum ?? line)),
            200,
          );
        }
        if (redirect != null && req.url == release.asset()) {
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {'location': redirect},
          );
        }
        return http.StreamedResponse(
          Stream.fromIterable([bytes.sublist(0, 2), bytes.sublist(2)]),
          200,
          contentLength: interrupted ? 6 : null,
        );
      }),
    );
  }

  test('streams an expected GitHub redirect with progress', () async {
    final progress = <int>[];
    await job(redirect: 'https://release-assets.githubusercontent.com/asset')
        .fetch((n, _) => progress.add(n), target: target);
    expect(progress, [2, 4]);
    expect(target.readAsBytesSync(), bytes);
  });
  test('untrusted redirects, interrupted or oversized data and invalid checksums leave no file', () async {
    for (final download in [
      job(
        redirect: 'https://release-assets.githubusercontent.com.example.org/',
      ),
      job(redirect: 'http://objects.githubusercontent.com/'),
      job(interrupted: true, limit: 8),
      job(limit: 3),
      job(checksum: '$line$line'),
      job(checksum: line.replaceAll(release.apk, 'other.apk')),
      job(checksum: '${"0" * 64}  ${release.apk}'),
    ]) {
      await expectLater(
        download.fetch((_, _) {}, target: target),
        throwsFormatException,
      );
      expect(target.existsSync(), isFalse);
    }
  });
  test('cancel midstream discards partial file', () async {
    final download = job();
    await expectLater(
      download.fetch((_, _) => download.cancel(), target: target),
      throwsA(isA<http.RequestAbortedException>()),
    );
    expect(target.existsSync(), isFalse);
  });
}
