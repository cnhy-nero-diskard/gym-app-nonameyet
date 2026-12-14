import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/decisions.dart';
import 'package:pawisdom/jev.dart';

typedef Handler = Future<void> Function(HttpRequest request, String body);

class Loopback {
  Loopback._(this.server);
  final HttpServer server;
  final requests = <(HttpRequest, String)>[];
  late Handler handler;

  static Future<Loopback> start() async {
    final loopback = Loopback._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    loopback.server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      loopback.requests.add((request, body));
      await loopback.handler(request, body);
    });
    return loopback;
  }

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');
}

Future<void> reply(HttpRequest r, int status, [Object? body]) async {
  r.response.statusCode = status;
  if (body != null) r.response.write(jsonEncode(body));
  await r.response.close();
}

const request = DecisionRequest(
  {'note_line': 'Cable lateral raise 5kg 10rps (painful)'},
  [
    YesNoQuestion('observation_0', 'Is "painful" an observation?'),
    ChoiceQuestion('kind_0', 'What does "painful" report?', {
      'effort': 'How hard it felt',
      'during': 'A sensation during the exercise',
      'after': 'How the user felt afterwards',
    }),
  ],
);

const answered = {
  'model': 'jev-1.14.0',
  'answers': {
    'observation_0': {'type': 'noul', 'noul': 0.93},
    'kind_0': {
      'type': 'choice',
      'choice': 'during',
      'confidence': 0.7,
      'probabilities': {'effort': 0.1, 'during': 0.8, 'after': 0.1},
    },
  },
  'usage': {'input_tokens': 120, 'output_tokens': 12},
};

void main() {
  late Loopback jev;
  setUp(() async => jev = await Loopback.start());
  tearDown(() => jev.server.close(force: true));

  JevDecider decider({
    String? key = 'tsk-secret',
    Duration budget = const Duration(seconds: 10),
    Duration attempt = const Duration(seconds: 5),
  }) => JevDecider(
    () async => key,
    base: jev.base,
    budget: budget,
    attemptTimeout: attempt,
  );

  test(
    'sends the pinned model, state and questions with a bearer key',
    () async {
      jev.handler = (r, _) => reply(r, 200, answered);
      final decision = await decider().decide(request);
      final (sent, body) = jev.requests.single;
      expect(sent.method, 'POST');
      expect(sent.uri.path, '/v1/systemone');
      expect(sent.headers.value('authorization'), 'Bearer tsk-secret');
      expect(jsonDecode(body), {
        'model': 'jev-1.14.0',
        'state': {'note_line': 'Cable lateral raise 5kg 10rps (painful)'},
        'questions': {
          'observation_0': {
            'type': 'noul',
            'instructions': 'Is "painful" an observation?',
          },
          'kind_0': {
            'type': 'choice',
            'instructions': 'What does "painful" report?',
            'criteria': {
              'effort': 'How hard it felt',
              'during': 'A sensation during the exercise',
              'after': 'How the user felt afterwards',
            },
          },
        },
      });
      expect(body, isNot(contains('tsk-secret')));
      expect(decision.model, 'jev-1.14.0');
      expect(decision.inputTokens, 120);
      expect(
        (decision.answers['observation_0'] as YesNoAnswer).probability,
        0.93,
      );
      final kind = decision.answers['kind_0'] as ChoiceAnswer;
      expect(kind.choice, 'during');
      expect(kind.confidence, 0.7);
    },
  );

  test('retries a 429 after retry-after-ms', () async {
    var calls = 0;
    jev.handler = (r, _) async {
      if (calls++ == 0) {
        r.response.headers.set('retry-after-ms', '20');
        return reply(r, 429);
      }
      return reply(r, 200, answered);
    };
    final clock = Stopwatch()..start();
    final decision = await decider().decide(request);
    expect(decision.model, 'jev-1.14.0');
    expect(jev.requests, hasLength(2));
    expect(clock.elapsed, lessThan(const Duration(milliseconds: 450)));
  });

  test('does not retry a 401', () async {
    jev.handler = (r, _) => reply(r, 401, {'detail': 'bad key'});
    await expectLater(
      decider().decide(request),
      throwsA(isA<JevFailure>().having((e) => e.status, 'status', 401)),
    );
    expect(jev.requests, hasLength(1));
  });

  test('gives up when the budget is exhausted', () async {
    jev.handler = (r, _) async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await reply(r, 529);
    };
    final clock = Stopwatch()..start();
    await expectLater(
      decider(
        budget: const Duration(milliseconds: 600),
        attempt: const Duration(milliseconds: 250),
      ).decide(request),
      throwsA(anyOf(isA<TimeoutException>(), isA<JevFailure>())),
    );
    expect(clock.elapsed, lessThan(const Duration(milliseconds: 1500)));
  });

  test('rejects a malformed body', () async {
    for (final body in [
      {'answers': {}},
      {
        'model': 'jev-1.14.0',
        'answers': {
          'kind_0': {'type': 'choice'},
        },
      },
      ['not', 'an', 'object'],
    ]) {
      jev.handler = (r, _) => reply(r, 200, body);
      await expectLater(
        decider().decide(request),
        throwsA(isA<FormatException>()),
      );
    }
  });

  test('fails without connecting when the account has no key', () async {
    jev.handler = (r, _) => reply(r, 200, answered);
    for (final key in [null, '', '  ']) {
      await expectLater(
        decider(key: key).decide(request),
        throwsA(isA<MissingKey>()),
      );
    }
    expect(jev.requests, isEmpty);
  });

  test('refuses plain http except on loopback', () {
    expect(
      () => JevDecider(
        () async => 'k',
        base: Uri.parse('http://api.typesafe.ai'),
      ),
      throwsArgumentError,
    );
    expect(JevDecider(() async => 'k').base.scheme, 'https');
  });

  test('checks a key with GET /v1/models', () async {
    for (final (status, result) in [
      (200, KeyCheck.accepted),
      (401, KeyCheck.rejected),
      (403, KeyCheck.rejected),
      (429, KeyCheck.unchecked),
      (503, KeyCheck.unchecked),
    ]) {
      jev.handler = (r, _) => reply(r, status, {'models': []});
      expect(await decider().checkKey('tsk-new'), result);
    }
    final (sent, _) = jev.requests.last;
    expect(sent.method, 'GET');
    expect(sent.uri.path, '/v1/models');
    expect(sent.headers.value('authorization'), 'Bearer tsk-new');
    final offline = decider();
    await jev.server.close(force: true);
    expect(await offline.checkKey('tsk-new'), KeyCheck.unchecked);
  });
}
