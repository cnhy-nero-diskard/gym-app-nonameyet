/// The decision contract that every model answers.
///
/// Local code builds every question and every option; a model only picks.
library;

sealed class Question {
  const Question(this.id, this.instructions);

  /// The question's name in a request and its answer.
  final String id;
  final String instructions;
}

/// Pick one of [options], keyed by option name with an optional description.
class ChoiceQuestion extends Question {
  const ChoiceQuestion(super.id, super.instructions, this.options);
  final Map<String, String?> options;
}

/// Answer yes or no; models return the probability of yes.
class YesNoQuestion extends Question {
  const YesNoQuestion(super.id, super.instructions);
}

class DecisionRequest {
  const DecisionRequest(this.state, this.questions);

  /// The content every question refers to.
  final Map<String, String> state;
  final List<Question> questions;
}

sealed class Answer {
  const Answer();
}

class ChoiceAnswer extends Answer {
  const ChoiceAnswer(this.choice, [this.confidence]);
  final String choice;

  /// Null when the model does not report one.
  final double? confidence;
}

class YesNoAnswer extends Answer {
  const YesNoAnswer(this.probability);
  final double probability;
}

class Decision {
  const Decision(this.answers, this.model, {this.inputTokens});
  final Map<String, Answer> answers;

  /// The versioned model that answered.
  final String model;
  final int? inputTokens;
}

abstract interface class Decider {
  Future<Decision> decide(DecisionRequest request);
}

/// The account has no key for this decider, so it was not called.
class MissingKey implements Exception {
  const MissingKey();
  @override
  String toString() => 'MissingKey: no key for the signed-in account';
}

/// An answer that does not match the questions asked.
class InvalidDecision implements Exception {
  const InvalidDecision(this.message);
  final String message;
  @override
  String toString() => 'InvalidDecision: $message';
}

/// Neither model produced a valid answer; the decision stays retryable.
class DecisionUnavailable implements Exception {
  const DecisionUnavailable(this.causes);
  final List<Object> causes;
  @override
  String toString() => 'DecisionUnavailable: ${causes.join('; ')}';
}

bool _unit(double? v) => v == null || (v.isFinite && v >= 0 && v <= 1);

/// Throws [InvalidDecision] unless [decision] answers every question in
/// [request] with the right type, an offered option and probabilities in 0–1.
void validateDecision(DecisionRequest request, Decision decision) {
  if (decision.model.trim().isEmpty) {
    throw const InvalidDecision('missing model');
  }
  for (final question in request.questions) {
    final answer = decision.answers[question.id];
    switch ((question, answer)) {
      case (ChoiceQuestion q, ChoiceAnswer a):
        if (!q.options.containsKey(a.choice)) {
          throw InvalidDecision('${q.id}: "${a.choice}" was not offered');
        }
        if (!_unit(a.confidence)) {
          throw InvalidDecision('${q.id}: confidence out of range');
        }
      case (YesNoQuestion q, YesNoAnswer a):
        if (!_unit(a.probability)) {
          throw InvalidDecision('${q.id}: probability out of range');
        }
      case (final q, null):
        throw InvalidDecision('${q.id}: missing answer');
      case (final q, _):
        throw InvalidDecision('${q.id}: wrong answer type');
    }
  }
}

/// Asks [primary] and, when it has no key, fails or answers invalidly, asks
/// [fallback]. A valid low-confidence answer is kept.
class FallbackDecider implements Decider {
  const FallbackDecider(this.primary, [this.fallback]);
  final Decider primary;
  final Decider? fallback;

  @override
  Future<Decision> decide(DecisionRequest request) async {
    final causes = <Object>[];
    for (final decider in [primary, ?fallback]) {
      try {
        final decision = await decider.decide(request);
        validateDecision(request, decision);
        return decision;
      } catch (e) {
        causes.add(e);
      }
    }
    throw DecisionUnavailable(causes);
  }
}
