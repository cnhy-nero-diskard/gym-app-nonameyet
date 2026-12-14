import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'decisions.dart';

/// Pinned so that new releases cannot silently change answers.
const jevModel = 'jev-1.14.0';
final jevBase = Uri.parse('https://api.typesafe.ai');

/// Returns the signed-in account's Jev key, or null when it has none.
typedef KeySource = Future<String?> Function();

enum KeyCheck { accepted, rejected, unchecked }

/// Jev rejected the request or stayed unavailable within the retry budget.
class JevFailure implements Exception {
  const JevFailure(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() =>
      'JevFailure: $message${status == null ? '' : ' ($status)'}';
}

bool _retryable(int status) => status == 408 || status == 429 || status >= 500;

/// Asks Jev by TypeSafe AI over HTTPS with the current account's key.
class JevDecider implements Decider {
  JevDecider(
    this.keySource, {
    Uri? base,
    this.attemptTimeout = const Duration(seconds: 5),
    this.budget = const Duration(seconds: 10),
    this.maxRetries = 2,
    Random? random,
  }) : base = _secure(base ?? jevBase),
       _random = random ?? Random();

  final KeySource keySource;
  final Uri base;
  final Duration attemptTimeout, budget;
  final int maxRetries;
  final Random _random;

  static Uri _secure(Uri base) {
    final loopback = ['localhost', '127.0.0.1', '::1'].contains(base.host);
    if (base.scheme == 'https' || (base.scheme == 'http' && loopback)) {
      return base;
    }
    throw ArgumentError.value(base, 'base', 'Jev requires HTTPS');
  }

  /// 500 ms × 2ⁿ, capped at 5 s, plus up to 25 % jitter.
  Duration backoff(int retry) {
    final ms = min(500 * pow(2, retry), 5000).toDouble();
    return Duration(
      milliseconds: (ms * (1 + 0.25 * _random.nextDouble())).round(),
    );
  }

  static Duration? retryAfter(HttpHeaders headers) {
    final ms = double.tryParse(headers.value('retry-after-ms') ?? '');
    if (ms != null && ms >= 0) return Duration(milliseconds: ms.round());
    final s = int.tryParse(headers.value(HttpHeaders.retryAfterHeader) ?? '');
    if (s != null && s >= 0) return Duration(seconds: s);
    return null;
  }

  static Map<String, Object?> requestBody(DecisionRequest request) => {
    'model': jevModel,
    'state': request.state,
    'questions': {
      for (final q in request.questions)
        q.id: switch (q) {
          ChoiceQuestion(:final options) => {
            'type': 'choice',
            'instructions': q.instructions,
            'criteria': options,
          },
          YesNoQuestion() => {'type': 'noul', 'instructions': q.instructions},
        },
    },
  };

  static double? _number(Object? v) => v is num ? v.toDouble() : null;

  static Decision parse(Object? body) {
    if (body is! Map || body['model'] is! String || body['answers'] is! Map) {
      throw const FormatException('Malformed Jev response');
    }
    final answers = <String, Answer>{};
    for (final MapEntry(:key, :value) in (body['answers'] as Map).entries) {
      if (key is! String || value is! Map) {
        throw const FormatException('Malformed Jev answer');
      }
      answers[key] = switch (value['type']) {
        'choice' when value['choice'] is String => ChoiceAnswer(
          value['choice'],
          _number(value['confidence']),
        ),
        'noul' when value['noul'] is num => YesNoAnswer(
          _number(value['noul'])!,
        ),
        _ => throw FormatException('Malformed Jev answer for $key'),
      };
    }
    final tokens = (body['usage'] as Map?)?['input_tokens'];
    return Decision(
      answers,
      body['model'],
      inputTokens: tokens is int ? tokens : null,
    );
  }

  @override
  Future<Decision> decide(DecisionRequest request) async {
    final key = (await keySource())?.trim();
    if (key == null || key.isEmpty) throw const MissingKey();
    final payload = utf8.encode(jsonEncode(requestBody(request)));
    final clock = Stopwatch()..start();
    Duration left() => budget - clock.elapsed;
    for (var attempt = 0; ; attempt++) {
      if (left() <= Duration.zero) throw const JevFailure('Budget exhausted');
      final timeout = left() < attemptTimeout ? left() : attemptTimeout;
      final client = HttpClient()..connectionTimeout = timeout;
      Duration? wait;
      Object failure;
      try {
        final (status, headers, text) = await () async {
          final req = await client.postUrl(base.resolve('/v1/systemone'));
          req.headers.contentType = ContentType.json;
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
          req.add(payload);
          final res = await req.close();
          return (
            res.statusCode,
            res.headers,
            await utf8.decoder.bind(res).join(),
          );
        }().timeout(timeout);
        if (status == 200) return parse(jsonDecode(text));
        failure = JevFailure('Request failed', status);
        if (!_retryable(status)) throw failure;
        wait = retryAfter(headers);
      } on IOException catch (e) {
        failure = e;
      } on TimeoutException catch (e) {
        failure = e;
      } finally {
        client.close(force: true);
      }
      if (attempt >= maxRetries) throw failure;
      wait ??= backoff(attempt);
      if (wait >= left()) throw failure;
      await Future<void>.delayed(wait);
    }
  }

  /// Checks [key] with `GET /v1/models` before it is saved.
  Future<KeyCheck> checkKey(String key) async {
    final client = HttpClient()..connectionTimeout = attemptTimeout;
    try {
      final status = await () async {
        final req = await client.getUrl(base.resolve('/v1/models'));
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${key.trim()}',
        );
        final res = await req.close();
        await res.drain<void>();
        return res.statusCode;
      }().timeout(attemptTimeout);
      return switch (status) {
        200 => KeyCheck.accepted,
        401 || 403 => KeyCheck.rejected,
        _ => KeyCheck.unchecked,
      };
    } catch (_) {
      return KeyCheck.unchecked;
    } finally {
      client.close(force: true);
    }
  }
}
