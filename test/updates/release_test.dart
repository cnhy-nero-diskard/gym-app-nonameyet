import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pawisdom/updates/release.dart';

void main() {
  Map<String, dynamic> entry(int code) => {
    'draft': false,
    'prerelease': false,
    'tag_name': 'v1.2.3',
    'body': '*notes*',
    'assets': [
      for (final suffix in ['', '.sha256'])
        {'name': 'pawisdom-1.2.3+$code-public.apk$suffix', 'state': 'uploaded'},
    ],
  };
  Future<Release?> read(Object data, {int status = 200}) => discover(
    8,
    client: MockClient((request) async {
      expect(request.url.host, 'api.github.com');
      expect(request.headers.containsKey('authorization'), isFalse);
      return http.Response(jsonEncode(data), status);
    }),
  );
  test(
    'only complete stable pairs above installed code, ordered numerically',
    () async {
      final ignored = [
        entry(7),
        entry(8),
        entry(11)..['draft'] = true,
        entry(12)..['prerelease'] = true,
        entry(13)..['tag_name'] = 'v1.2.3-beta',
        entry(14)..['tag_name'] = 'v1.2.4',
        entry(15)
          ..['assets'] = [entry(15)['assets'][0], entry(16)['assets'][1]],
        entry(2100000001),
      ];
      expect(await read(ignored), isNull);
      final best = await read([entry(10), ...ignored, entry(9)]);
      expect(best?.code, 10);
      expect(best?.notes, '*notes*');
      expect(best?.asset().pathSegments.last, best?.apk);
    },
  );
  test('distinguish unavailable, malformed and rate limited', () async {
    for (final status in [403, 429]) {
      await expectLater(read([], status: status), throwsA(isA<RateLimited>()));
    }
    for (final data in [
      {},
      [null],
      [entry(9)..['assets'] = false],
    ]) {
      await expectLater(read(data), throwsFormatException);
    }
    await expectLater(
      discover(
        8,
        client: MockClient((_) async => throw http.ClientException('offline')),
      ),
      throwsA(isA<http.ClientException>()),
    );
  });
}
