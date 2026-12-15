import 'package:cloud_firestore/cloud_firestore.dart';

import 'ai_settings.dart';
import 'assist.dart';
import 'decisions.dart';
import 'gemini.dart';
import 'interpretation.dart';
import 'jev.dart';
import 'connection/generation.dart';

/// Answers AI-assisted decisions: Jev with the signed-in account's key, then
/// Gemini through Firebase AI Logic. Emulator builds use Jev only, because the
/// demo project cannot reach AI Logic. Tests replace it with a fake.
Decider decider = FallbackDecider(
  JevDecider(accountKeySource()),
  const bool.fromEnvironment('USE_FIREBASE_EMULATORS') ? null : GeminiDecider(),
);

Future<Decision> _decide(DecisionRequest request) async {
  try {
    final decision = await decider.decide(request);
    validateDecision(request, decision);
    return decision;
  } on DecisionUnavailable {
    rethrow;
  } catch (e) {
    throw DecisionUnavailable([e]);
  }
}

bool acceptsModel(Json? current, Json requested) =>
    current != null &&
    current['revision'] == requested['revision'] &&
    current['scope'] == requested['scope'] &&
    current['state'] != 'reviewed' &&
    current['annotation']['ruleRevision'] ==
        requested['annotation']['ruleRevision'];

/// Completes a line's interpretation. Throws [DecisionUnavailable] when a
/// model was needed and none answered, so callers mark the line `retry`.
Future<Json> contextualize(
  Json line,
  Json entry,
  Json rules,
  List<Json> equipment,
) async {
  final text = line['text'] as String;
  final request = lineDecision(
    text,
    entry['annotation'],
    rules: rules,
    equipment: equipment,
  );
  if (request == null) return applyContext(entry, text, {...emptyContext});
  final decision = await _decide(request.request);
  return applyContext(entry, text, lineContext(request, decision));
}

/// Picks a substitute from [available], or null when none clearly fits.
/// Throws [DecisionUnavailable] when no model answers.
Future<Json?> suggestSubstitute(Json item, List<Json> available) async {
  final swap = swapDecision(item, available);
  return swapCandidate(swap, await _decide(swap.request));
}

Future<void> updateFinishedAnnotation(
  Writer writer,
  DocumentReference<Json> session,
  String lineId,
  Json request,
  Json result,
) async {
  await writer.transaction((transaction) async {
    final snapshot = await transaction.get(session);
    final current = readAnnotations(snapshot.data()?['annotations'])[lineId];
    if (acceptsModel(current, request)) {
      transaction.update(session, {'annotations.$lineId': result});
    }
  });
}

String previewText(Json a) {
  final context = a['context'] as Map? ?? {};
  return [
    for (final key in ['effort', 'during', 'after'])
      if ((context[key] ?? '').isNotEmpty) '$key · ${context[key]}',
    if ((context['model'] ?? '').isNotEmpty) 'via ${context['model']}',
  ].join('\n');
}
