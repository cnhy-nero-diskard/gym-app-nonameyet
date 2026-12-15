import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/assist.dart';
import 'package:pawisdom/decisions.dart';
import 'package:pawisdom/interpretation.dart';

final gym = <Json>[
  {
    'id': 's1',
    'name': 'Tower A',
    'aliases': <String>[],
    'moves': [
      {'exercise': 'Lat pulldown', 'movement': 'pull'},
      {'exercise': 'Cable row', 'movement': 'pull'},
    ],
  },
];
final rules = <String, dynamic>{
  ...defaultRules,
  'revision': 3,
  'aliases': {'lpd': 'Lat pulldown', 'bp': 'Bench press'},
};

Json entryFor(String text) => {
  'revision': 1,
  'scope': null,
  'state': 'pending',
  'annotation': interpret(text, rules: rules, equipment: gym).toJson(),
};

Decision answer(Map<String, Answer> answers, [String model = 'jev-1.14.0']) =>
    Decision(answers, model);

void main() {
  test('classifies painful as during and no lingering aches as after', () {
    const text =
        'Cable lateral raise 5kg 10rps (painful but no lingering aches)';
    final line = lineDecision(text, entryFor(text)['annotation'])!;
    expect(line.phrases, ['painful', 'no lingering aches']);
    expect(line.names, isEmpty);
    final context = lineContext(
      line,
      answer({
        'observation_0': const YesNoAnswer(0.95),
        'kind_0': const ChoiceAnswer('during', 0.8),
        'observation_1': const YesNoAnswer(0.9),
        'kind_1': const ChoiceAnswer('after', 0.7),
      }),
    );
    expect(context, {
      'exercise': '',
      'effort': '',
      'during': 'painful',
      'after': 'no lingering aches',
      'model': 'jev-1.14.0',
    });
  });

  test('leaves a low-confidence phrase unclassified', () {
    const text = 'Bench press 10kg 12x12rps (easy, then hmm)';
    final line = lineDecision(text, entryFor(text)['annotation'])!;
    expect(line.phrases, ['easy', 'hmm']);
    final context = lineContext(
      line,
      answer({
        'observation_0': const YesNoAnswer(0.9),
        'kind_0': const ChoiceAnswer('effort'),
        'observation_1': const YesNoAnswer(0.4),
        'kind_1': const ChoiceAnswer('during', 0.9),
      }, 'gemini-3.1-flash-lite'),
    );
    expect(context['effort'], 'easy');
    expect(context['during'], '');
    expect(context['model'], 'gemini-3.1-flash-lite');
    final unsure = lineContext(
      line,
      answer({
        'observation_0': const YesNoAnswer(0.9),
        'kind_0': const ChoiceAnswer('effort', 0.3),
        'observation_1': const YesNoAnswer(0.1),
        'kind_1': const ChoiceAnswer('after', 0.9),
      }),
    );
    expect([unsure['effort'], unsure['during'], unsure['after']], ['', '', '']);
  });

  test('proposes only a known exercise, and only when the name is missing', () {
    const text = '12x10rps 40kg lat pulldown';
    final entry = entryFor(text);
    expect(entry['annotation']['exercise']['value'], isNull);
    final line = lineDecision(
      text,
      entry['annotation'],
      rules: rules,
      equipment: gym,
    )!;
    expect(line.names, ['Lat pulldown', 'Bench press', 'Cable row']);
    final exercise = line.request.questions.whereType<ChoiceQuestion>().last;
    expect(exercise.id, 'exercise');
    expect(exercise.options.keys, line.names);
    final confident = {
      for (final (i, _) in line.phrases.indexed) ...{
        'observation_$i': const YesNoAnswer(0.1),
        'kind_$i': const ChoiceAnswer('effort', 0.9),
      },
      'names_exercise': const YesNoAnswer(0.92),
      'exercise': const ChoiceAnswer('Lat pulldown', 0.8),
    };
    final context = lineContext(line, answer(confident));
    expect(context['exercise'], 'Lat pulldown');
    final applied = applyContext(entry, text, context);
    expect(applied['state'], 'suggested');
    expect(applied['annotation']['exercise'], {
      'value': 'Lat pulldown',
      'origin': 'inferred',
      'source': text,
    });
    final sets = (applied['annotation']['sets'] as List);
    expect(sets, hasLength(2));
    expect(sets.map((s) => s['weight']['value']), [40, 40]);

    final unsure = lineContext(
      line,
      answer({...confident, 'names_exercise': const YesNoAnswer(0.3)}),
    );
    expect(unsure['exercise'], '');
    expect(
      applyContext(entry, text, unsure)['annotation']['exercise']['value'],
      isNull,
    );

    const named = 'Bench press 10kg 12rps (easy)';
    final known = lineDecision(
      named,
      entryFor(named)['annotation'],
      rules: rules,
      equipment: gym,
    )!;
    expect(known.names, isEmpty);
    expect(
      known.request.questions.map((q) => q.id),
      isNot(contains('exercise')),
    );
  });

  test('a model answer leaves the parsed sets unchanged', () {
    const text = 'Plated seated row 26.3x28.8x31.3kg 12x12x10rps (easy)';
    final entry = entryFor(text);
    final before = jsonEncode(entry['annotation']['sets']);
    final line = lineDecision(text, entry['annotation'])!;
    final applied = applyContext(
      entry,
      text,
      lineContext(
        line,
        answer({
          'observation_0': const YesNoAnswer(0.9),
          'kind_0': const ChoiceAnswer('effort', 0.9),
        }),
      ),
    );
    expect(jsonEncode(applied['annotation']['sets']), before);
    expect(
      (applied['annotation']['sets'] as List).map(
        (s) => [s['weight']['value'], s['reps']['value']],
      ),
      [
        [26.3, 12],
        [28.8, 12],
        [31.3, 10],
      ],
    );
    expect(applied['annotation']['context']['effort'], 'easy');
  });

  test('a line with nothing to decide builds no request', () {
    const text = 'Bench press 10kg 12x12rps';
    expect(
      lineDecision(
        text,
        entryFor(text)['annotation'],
        rules: rules,
        equipment: gym,
      ),
      isNull,
    );
    const unnamed = '12x10rps 40kg';
    expect(lineDecision(unnamed, entryFor(unnamed)['annotation']), isNull);
    const activity = 'Elliptical 20 minutes';
    expect(lineDecision(activity, entryFor(activity)['annotation']), isNull);
  });

  test('the request holds only the line, its phrases and the options', () {
    const text =
        'Cable lateral raise 5kg 10rps (painful but no lingering aches)';
    final line = lineDecision(
      text,
      entryFor(text)['annotation'],
      rules: {...rules, 'uid': 'user-123', 'email': 'someone@example.test'},
      equipment: gym,
    )!;
    expect(line.request.state, {'note_line': text});
    final everything = jsonEncode([
      line.request.state,
      for (final q in line.request.questions)
        [q.id, q.instructions, if (q is ChoiceQuestion) q.options],
    ]);
    expect(everything, contains(r'\"painful\"'));
    expect(everything, contains(r'\"no lingering aches\"'));
    for (final private in [
      'user-123',
      'someone@example.test',
      'lpd',
      'Tower A',
      'revision',
      'warmup',
    ]) {
      expect(everything, isNot(contains(private)));
    }
  });
}
