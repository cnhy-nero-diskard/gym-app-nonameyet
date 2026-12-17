import 'dart:convert';

import 'package:http/http.dart' as http;

const _repository = 'cnhy-nero-diskard/pawisdom';
const requestTimeout = Duration(seconds: 15);

class Release {
  const Release(this.version, this.code, this.notes);
  final String version;
  final int code;
  final String notes;
  String get apk => 'pawisdom-$version+$code-public.apk';

  // Construct both URLs from validated fields. Never follow a URL from JSON.
  Uri asset({bool checksum = false}) => Uri.https(
    'github.com',
    '/$_repository/releases/download/v$version/$apk${checksum ? '.sha256' : ''}',
  );

  static final _stable = RegExp(r'^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$');
  static final _apk = RegExp(
    r'^pawisdom-([0-9.]+)\+([1-9]\d{0,9})-public\.apk$',
  );

  static Release? parse(Object? entry) {
    if (entry case {
      'draft': bool draft,
      'prerelease': bool preview,
      'tag_name': String tag,
    }) {
      if (draft || preview || !_stable.hasMatch(tag)) return null;
      if (entry case {'assets': List assets, 'body': String? notes}) {
        final names = <String>[];
        for (final asset in assets) {
          if (asset case {'name': String name, 'state': String state}) {
            if (state == 'uploaded') names.add(name);
          } else {
            throw const FormatException();
          }
        }
        final matches = names.map(_apk.firstMatch).nonNulls.toList();
        if (matches.length != 1) return null;
        final match = matches.single;
        final code = int.parse(match[2]!);
        if (code > 2100000000 || 'v${match[1]}' != tag) return null;
        final release = Release(tag.substring(1), code, notes ?? '');
        if (names.where((n) => n == '${release.apk}.sha256').length == 1) {
          return release;
        }
        return null;
      }
    }
    throw const FormatException();
  }
}

class RateLimited implements Exception {}

Future<Release?> discover(int installed, {http.Client? client}) async {
  final api = client ?? http.Client();
  try {
    Release? best;
    for (var page = 1; ; page++) {
      final request =
          http.Request(
              'GET',
              Uri.https('api.github.com', '/repos/$_repository/releases', {
                'per_page': '100',
                'page': '$page',
              }),
            )
            ..followRedirects = false
            ..headers['User-Agent'] = 'Pawisdom';
      final response = await api.send(request).timeout(requestTimeout);
      if ([403, 429].contains(response.statusCode)) throw RateLimited();
      if (response.statusCode != 200) throw const FormatException();
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(requestTimeout)) {
        if (chunk.length + bytes.length > 8 * 1024 * 1024) {
          throw const FormatException();
        }
        bytes.addAll(chunk);
      }
      final entries = jsonDecode(utf8.decode(bytes));
      if (entries is! List) throw const FormatException();

      for (final entry in entries) {
        final release = Release.parse(entry);
        if (release != null && release.code > (best?.code ?? installed)) {
          best = release;
        }
      }
      if (!(response.headers['link'] ?? '').contains('rel="next"')) return best;
    }
  } finally {
    if (client == null) api.close();
  }
}
