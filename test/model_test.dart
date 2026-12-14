import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/decisions.dart';
import 'package:pawisdom/interpretation.dart';
import 'package:pawisdom/model.dart';

class FakeDecider implements Decider {
  FakeDecider(this.answer);
  final Future<Decision> Function(DecisionRequest) answer;
  final requests = <DecisionRequest>[];
  @override
  Future<Decision> decide(DecisionRequest request) {
    requests.add(request);
    return answer(request);
  }
}

Json entryFor(String text) => annotateLines(
  [
    {'id': 'l', 'revision': 1, 'text': text},
  ],
  defaultRules,
  {},
)['l']!;

void main() {
  test('a decided line is suggested with the answering model', () async {
    const text =
        'Cable lateral raise 5kg 10rps (painful but no lingering aches)';
    final fake = FakeDecider(
      (_) async => const Decision({
        'observation_0': YesNoAnswer(0.9),
        'kind_0': ChoiceAnswer('during', 0.8),
        'observation_1': YesNoAnswer(0.9),
        'kind_1': ChoiceAnswer('after', 0.8),
      }, 'jev-1.14.0'),
    );
    decider = fake;
    final entry = entryFor(text);
    final result = await contextualize(
      {'id': 'l', 'revision': 1, 'text': text},
      entry,
      defaultRules,
      const [],
    );
    expect(fake.requests, hasLength(1));
    expect(result['state'], 'suggested');
    expect(result['annotation']['sets'], entry['annotation']['sets']);
    final context = result['annotation']['context'];
    expect(context['model'], 'jev-1.14.0');
    expect(
      previewText(result['annotation']),
      'during · painful\nafter · no lingering aches\nvia jev-1.14.0',
    );
  });

  test('a line with nothing to decide makes no request', () async {
    const text = 'Bench press 10kg 12x12rps';
    final fake = FakeDecider((_) => Future.error(StateError('offline')));
    decider = fake;
    final result = await contextualize(
      {'id': 'l', 'revision': 1, 'text': text},
      entryFor(text),
      defaultRules,
      const [],
    );
    expect(fake.requests, isEmpty);
    expect(result['state'], 'suggested');
    expect(previewText(result['annotation']), '');
  });

  test('an unanswered or invalid decision propagates as unavailable', () async {
    const text = 'Bench press 10kg 12x12rps (easy)';
    for (final fake in [
      FakeDecider((_) => Future.error(StateError('offline'))),
      FakeDecider(
        (_) async => const Decision({
          'observation_0': YesNoAnswer(0.9),
          'kind_0': ChoiceAnswer('invented'),
        }, 'jev-1.14.0'),
      ),
    ]) {
      decider = fake;
      await expectLater(
        contextualize(
          {'id': 'l', 'revision': 1, 'text': text},
          entryFor(text),
          defaultRules,
          const [],
        ),
        throwsA(isA<DecisionUnavailable>()),
      );
    }
  });
}
