import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/decisions.dart';
import 'package:pawisdom/gemini.dart';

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

void main() {
  test('builds one required property per question', () {
    final schema = GeminiDecider.schema(request).toJson();
    expect(schema['type'], 'OBJECT');
    final properties = schema['properties'] as Map;
    expect(properties.keys, ['observation_0', 'kind_0']);
    expect((properties['observation_0'] as Map)['type'], 'BOOLEAN');
    expect((properties['kind_0'] as Map)['type'], 'STRING');
    expect((properties['kind_0'] as Map)['enum'], [
      'effort',
      'during',
      'after',
    ]);
    expect((schema['required'] as List).toSet(), {'observation_0', 'kind_0'});
  });

  test('the prompt holds only the state and the questions', () async {
    String? sent;
    Schema? sentSchema;
    await GeminiDecider(
      generate: (prompt, schema) async {
        sent = prompt;
        sentSchema = schema;
        return '{"observation_0": true, "kind_0": "during"}';
      },
    ).decide(request);
    final body = jsonDecode(sent!) as Map;
    expect(body.keys, ['state', 'questions']);
    expect(body['state'], request.state);
    expect((body['questions'] as Map).keys, ['observation_0', 'kind_0']);
    expect(sentSchema, isNotNull);
  });

  test('maps valid JSON to a decision', () async {
    final decision = await GeminiDecider(
      generate: (_, _) async => '{"observation_0": true, "kind_0": "during"}',
    ).decide(request);
    expect(decision.model, 'gemini-3.1-flash-lite');
    final kind = decision.answers['kind_0'] as ChoiceAnswer;
    expect(kind.choice, 'during');
    expect(kind.confidence, isNull);
    expect((decision.answers['observation_0'] as YesNoAnswer).probability, 1);
    validateDecision(request, decision);
    final no = await GeminiDecider(
      generate: (_, _) async => '{"observation_0": false, "kind_0": "after"}',
    ).decide(request);
    expect((no.answers['observation_0'] as YesNoAnswer).probability, 0);
  });

  test('rejects invalid JSON, unknown values and generator errors', () async {
    for (final text in [
      'not json',
      null,
      '[]',
      '{"observation_0": true}',
      '{"observation_0": true, "kind_0": "pain"}',
      '{"observation_0": "yes", "kind_0": "during"}',
    ]) {
      await expectLater(
        GeminiDecider(generate: (_, _) async => text).decide(request),
        throwsA(isA<FormatException>()),
      );
    }
    await expectLater(
      GeminiDecider(
        generate: (_, _) => Future.error(StateError('App Check rejected')),
      ).decide(request),
      throwsStateError,
    );
  });
}
