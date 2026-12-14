/// Builds decision requests from locally parsed values and maps answers back.
///
/// Pure Dart, so unit tests and the benchmark use it without Flutter. Every
/// option a model can pick is produced here; a model never writes a value.
library;

import 'decisions.dart';
import 'interpretation.dart';

/// A yes/no companion must reach this probability before its choice is used.
const observationThreshold = 0.7;

/// A choice's confidence, when the model reports one, must reach this.
const confidenceThreshold = 0.5;

const maxContextLength = 160;

const observationKinds = {
  'effort': 'How hard or easy the exercise felt overall',
  'during': 'A sensation or pain felt while doing the exercise',
  'after':
      'How the user felt after the exercise, such as lingering aches '
      'or recovery',
};

/// The user's known exercise names: alias targets and gym moves.
List<String> knownExercises(Json rules, List<Json> equipment) {
  final seen = <String>{};
  return [
    for (final name in [
      ...(rules['aliases'] as Map? ?? {}).values,
      for (final station in equipment)
        for (final move in station['moves'] as List? ?? [])
          if (move is Map) move['exercise'],
    ])
      if (name is String &&
          name.trim().isNotEmpty &&
          seen.add(name.trim().toLowerCase()))
        name.trim(),
  ].take(255).toList();
}

/// What a line asks a model, and the options its answers refer to.
class LineDecision {
  const LineDecision(this.request, this.phrases, this.names);
  final DecisionRequest request;
  final List<String> phrases;

  /// Known exercise names offered because the local parser found no name.
  final List<String> names;
}

/// Returns null when the line has nothing for a model to decide.
LineDecision? lineDecision(
  String text,
  Json annotation, {
  Json rules = defaultRules,
  List<Json> equipment = const [],
}) {
  final activity = annotation['setCount']?['source'] == 'activity';
  final phrases = activity
      ? const <String>[]
      : observationPhrases(annotation['comment'] as String? ?? '');
  final names = annotation['exercise']?['value'] == null
      ? knownExercises(rules, equipment)
      : const <String>[];
  if (phrases.isEmpty && names.isEmpty) return null;
  return LineDecision(
    DecisionRequest(
      {'note_line': text},
      [
        for (final (i, phrase) in phrases.indexed) ...[
          YesNoQuestion(
            'observation_$i',
            'Does the phrase "$phrase" in this workout note line report how '
                'hard the exercise felt, a sensation during the exercise, or how '
                'the user felt afterwards? Answer no for anything else, such as '
                'weights, reps, plans or equipment.',
          ),
          ChoiceQuestion(
            'kind_$i',
            'What does the phrase "$phrase" in this workout note line report?',
            observationKinds,
          ),
        ],
        if (names.isNotEmpty) ...[
          YesNoQuestion(
            'names_exercise',
            'Does this workout note line name or clearly describe one of '
                'these exercises: ${names.join(', ')}?',
          ),
          ChoiceQuestion(
            'exercise',
            'Which exercise does this note line name?',
            {for (final name in names) name: null},
          ),
        ],
      ],
    ),
    phrases,
    names,
  );
}

/// The choice for [choiceId] when its companion [yesNoId] clears the
/// thresholds, otherwise null.
String? acceptedChoice(Decision decision, String yesNoId, String choiceId) {
  final yes = decision.answers[yesNoId];
  final choice = decision.answers[choiceId];
  if (yes is! YesNoAnswer || choice is! ChoiceAnswer) return null;
  if (yes.probability < observationThreshold) return null;
  final confidence = choice.confidence;
  if (confidence != null && confidence < confidenceThreshold) return null;
  return choice.choice;
}

String _cap(String s) =>
    s.length > maxContextLength ? s.substring(0, maxContextLength) : s;

/// Maps a decision into `{exercise, effort, during, after, model}`.
/// Phrases that are not accepted stay only in the comment.
Json lineContext(LineDecision line, Decision decision) {
  final byKind = {for (final kind in observationKinds.keys) kind: <String>[]};
  for (final (i, phrase) in line.phrases.indexed) {
    final kind = acceptedChoice(decision, 'observation_$i', 'kind_$i');
    if (kind != null) byKind[kind]!.add(phrase);
  }
  final name = line.names.isEmpty
      ? null
      : acceptedChoice(decision, 'names_exercise', 'exercise');
  return {
    'exercise': line.names.contains(name) ? name : '',
    for (final MapEntry(:key, :value) in byKind.entries)
      key: _cap(value.join('; ')),
    'model': decision.model,
  };
}

/// Context for a line that needed no request.
const emptyContext = {'exercise': '', 'effort': '', 'during': '', 'after': ''};

/// Returns [entry] as `suggested` with [context]. Only an unresolved exercise
/// can change, and only to a proposed known name; sets stay as parsed.
Json applyContext(Json entry, String text, Json context) {
  final a = Map<String, dynamic>.from(entry['annotation']);
  final proposed = context['exercise'];
  if (a['exercise']['value'] == null &&
      proposed is String &&
      proposed.isNotEmpty) {
    a['exercise'] = Fact(proposed, 'inferred', text).toJson();
  }
  a['context'] = context;
  return {...entry, 'state': 'suggested', 'annotation': a};
}

/// What a swap asks a model, and the options its answer refers to.
class SwapDecision {
  const SwapDecision(this.request, this.item, this.options);
  final DecisionRequest request;
  final Json item;
  final List<Json> options;
}

String describeOption(Json option) {
  final movement = (option['movement'] as String? ?? '').trim();
  return '${option['exercise']} on ${option['station']}'
      '${movement.isEmpty ? '' : ' (movement: $movement)'}';
}

SwapDecision swapDecision(Json item, List<Json> available) {
  final options = {
    for (final o in available) o['id'] as String: describeOption(o),
  };
  return SwapDecision(
    DecisionRequest(
      {
        'planned_exercise': '${item['exercise'] ?? ''}',
        'movement': '${item['movement'] ?? ''}',
      },
      [
        YesNoQuestion(
          'fits',
          'Does any of these options train the same movement or muscle '
              'group as the planned exercise: ${options.values.join('; ')}?',
        ),
        ChoiceQuestion(
          'replacement',
          'Which option best replaces the planned exercise?',
          options,
        ),
      ],
    ),
    item,
    available,
  );
}

/// `{id, reason, model}` for an accepted offered option, otherwise null.
/// The reason is written on the device, never by the model.
Json? swapCandidate(SwapDecision swap, Decision decision) {
  final id = acceptedChoice(decision, 'fits', 'replacement');
  final option = swap.options.where((o) => o['id'] == id).firstOrNull;
  if (option == null) return null;
  final movement = (option['movement'] as String? ?? '').trim();
  return {
    'id': id,
    'reason':
        '${option['exercise']} on ${option['station']} is free and trains '
        '${movement.isEmpty ? 'a similar movement' : 'the same $movement movement'} '
        'as ${swap.item['exercise']}.',
    'model': decision.model,
  };
}
