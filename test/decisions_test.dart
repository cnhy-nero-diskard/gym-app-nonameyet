import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/decisions.dart';

class _Fake implements Decider {
  _Fake(this.answer);
  final Future<Decision> Function() answer;
  int calls = 0;
  @override
  Future<Decision> decide(DecisionRequest request) {
    calls++;
    return answer();
  }
}

const request = DecisionRequest(
  {'note_line': 'Bench press 10kg 12rps (easy)'},
  [
    YesNoQuestion('observation_0', 'Is "easy" an observation?'),
    ChoiceQuestion('kind_0', 'What does "easy" report?', {
      'effort': null,
      'during': null,
      'after': null,
    }),
  ],
);

Decision answer(String model, {String kind = 'effort', double p = 0.9}) =>
    Decision({
      'observation_0': YesNoAnswer(p),
      'kind_0': ChoiceAnswer(kind, 0.8),
    }, model);

void main() {
  test('a valid primary answer skips the fallback', () async {
    final fallback = _Fake(() async => answer('fallback'));
    final decision = await FallbackDecider(
      _Fake(() async => answer('jev-1.14.0')),
      fallback,
    ).decide(request);
    expect(decision.model, 'jev-1.14.0');
    expect(fallback.calls, 0);
  });

  test('a primary with no key, or one that fails, uses the fallback', () async {
    for (final primary in [
      _Fake(() => Future.error(const MissingKey())),
      _Fake(() => Future.error(StateError('offline'))),
    ]) {
      final decision = await FallbackDecider(
        primary,
        _Fake(() async => answer('gemini-3.1-flash-lite')),
      ).decide(request);
      expect(decision.model, 'gemini-3.1-flash-lite');
    }
  });

  test('an invalid primary answer uses the fallback', () async {
    for (final invalid in [
      Decision({'kind_0': const ChoiceAnswer('effort', 0.8)}, 'jev-1.14.0'),
      answer('jev-1.14.0', kind: 'other'),
      answer('jev-1.14.0', p: 1.2),
      answer('jev-1.14.0', p: -0.1),
      Decision({
        'observation_0': const ChoiceAnswer('effort'),
        'kind_0': const ChoiceAnswer('effort'),
      }, 'jev-1.14.0'),
    ]) {
      final fallback = _Fake(() async => answer('gemini-3.1-flash-lite'));
      final decision = await FallbackDecider(
        _Fake(() async => invalid),
        fallback,
      ).decide(request);
      expect(decision.model, 'gemini-3.1-flash-lite');
      expect(fallback.calls, 1);
    }
  });

  test('a low-confidence answer is still valid', () async {
    final fallback = _Fake(() async => answer('fallback'));
    final decision = await FallbackDecider(
      _Fake(() async => answer('jev-1.14.0', p: 0.1)),
      fallback,
    ).decide(request);
    expect(decision.model, 'jev-1.14.0');
    expect(fallback.calls, 0);
  });

  test('two failures raise DecisionUnavailable', () async {
    await expectLater(
      FallbackDecider(
        _Fake(() => Future.error(const MissingKey())),
        _Fake(() async => answer('gemini', kind: 'nope')),
      ).decide(request),
      throwsA(isA<DecisionUnavailable>()),
    );
    await expectLater(
      FallbackDecider(_Fake(() => Future.error(StateError('offline'))))
          .decide(request),
      throwsA(isA<DecisionUnavailable>()),
    );
  });
}
