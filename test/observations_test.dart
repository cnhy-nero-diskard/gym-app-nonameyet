import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/interpretation.dart';

void main() {
  test('splits contrasting observations into verbatim phrases', () {
    expect(observationPhrases('(painful but no lingering aches)'), [
      'painful',
      'no lingering aches',
    ]);
    expect(observationPhrases('(easy)'), ['easy']);
    expect(observationPhrases('(nowhere close to 1 rep with 20kg)'), [
      'nowhere close to 1 rep with 20kg',
    ]);
  });

  test('keeps "and" and decimals inside a phrase', () {
    expect(observationPhrases('heavy and slow'), ['heavy and slow']);
    expect(observationPhrases('2.5kg jump, felt fine'), [
      '2.5kg jump',
      'felt fine',
    ]);
    expect(observationPhrases('tough. Then easier; though sore although ok'), [
      'tough',
      'easier',
      'sore',
      'ok',
    ]);
  });

  test('returns nothing for an empty comment', () {
    expect(observationPhrases(''), isEmpty);
    expect(observationPhrases('  ( )  '), isEmpty);
  });

  test('limits the number and length of phrases', () {
    final phrases = observationPhrases(
      List.generate(9, (i) => 'phrase $i').join(', '),
    );
    expect(phrases, hasLength(maxObservationPhrases));
    expect(phrases.first, 'phrase 0');
    final long = observationPhrases('x' * 400).single;
    expect(long.length, maxPhraseLength);
  });
}
