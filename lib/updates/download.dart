import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'checks.dart';
import 'release.dart';

class Download {
  Download(this.release, {http.Client? client, this.limit = 256 * 1024 * 1024})
    : _client = client ?? http.Client();
  final Release release;
  final http.Client _client;
  final int limit;
  final _abort = Completer<void>();
  bool get cancelled => _abort.isCompleted;
  void cancel() {
    if (!cancelled) _abort.complete();
    _client.close();
  }

  void _active() {
    if (cancelled) throw http.RequestAbortedException();
  }

  Stream<List<int>> _read(
    Uri uri,
    int max,
    void Function(int, int?)? progress,
  ) async* {
    for (var hops = 0; hops <= 3; hops++) {
      _active();
      final request = http.AbortableRequest(
        'GET',
        uri,
        abortTrigger: _abort.future,
      )..followRedirects = false;
      final response = await _client.send(request).timeout(requestTimeout);
      if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
        await response.stream.listen(null).cancel();
        final next = Uri.parse(response.headers['location'] ?? '');
        if (next.scheme != 'https' ||
            next.userInfo.isNotEmpty ||
            next.port != 443 ||
            !const {
              'release-assets.githubusercontent.com',
              'objects.githubusercontent.com',
            }.contains(next.host)) {
          throw const FormatException();
        }
        uri = next;
        continue;
      }
      final total = response.contentLength;
      if (response.statusCode != 200 || (total != null && total > max)) {
        throw const FormatException();
      }
      var bytes = 0;
      await for (final chunk in response.stream.timeout(requestTimeout)) {
        _active();
        bytes += chunk.length;
        if (bytes > max) throw const FormatException();
        progress?.call(bytes, total);
        yield chunk;
      }
      if (bytes == 0 || (total != null && bytes != total)) {
        throw const FormatException();
      }
      return;
    }
    throw const FormatException();
  }

  Future<File> fetch(void Function(int, int?) progress, {File? target}) async {
    File? file;
    try {
      file =
          target ??
          File((await updatesChannel.invokeMethod<String>('target'))!);
      final line = await _read(
        release.asset(checksum: true),
        1024,
        null,
      ).transform(utf8.decoder).join();
      final pattern = RegExp(
        '^([a-fA-F0-9]{64}) [ *]${RegExp.escape(release.apk)}'
        r'\r?\n?$',
      );
      final expected = pattern.firstMatch(line)?[1]?.toLowerCase();
      if (expected == null) throw const FormatException();
      final sink = await file.open(mode: FileMode.write);
      try {
        await for (final chunk in _read(release.asset(), limit, progress)) {
          await sink.writeFrom(chunk);
        }
      } finally {
        await sink.close();
      }
      _active();
      final digest = await sha256.bind(file.openRead()).single;
      if (digest.toString() != expected) throw const FormatException();
      _active();
      return file;
    } catch (_) {
      if (file != null && await file.exists()) await file.delete();
      rethrow;
    } finally {
      _client.close();
    }
  }
}
