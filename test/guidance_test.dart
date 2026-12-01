import 'package:fitness_journal/guidance.dart';
import 'package:fitness_journal/interpretation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('selects independent equipment variants and suggests unfinished same-station work', () {
    final gym = <Json>[
      {
        'name': 'Tower A',
        'aliases': ['Left'],
        'moves': [
          {'exercise': 'Curl', 'movement': 'flexion'},
        ],
        'attachments': ['Wrist handles'],
      },
      {
        'name': 'Tower B',
        'aliases': ['Right'],
        'moves': [
          {'exercise': 'Curl', 'movement': 'flexion'},
        ],
        'attachments': ['Rope'],
      },
      {
        'name': 'Leg station',
        'aliases': [],
        'moves': [
          {'exercise': 'Leg curls', 'movement': 'knee flexion'},
          {'exercise': 'Leg extensions', 'movement': 'knee extension'},
        ],
        'attachments': [],
      },
    ];
    var n = 0;
    final items = routineRows(
      'Curl @ Left / Wrist handles\nLeg curls\nLeg extensions\nCurl @ Right / Rope',
      gym,
      () => 'i${n++}',
    );
    expect(items.first['station'], 'Tower A');
    expect(items.last['attachment'], 'Rope');
    final annotations = annotateLines(
      [
        {'id': 'l', 'revision': 1, 'text': 'Leg extensions 20kg 8rps'},
      ],
      defaultRules,
      {},
    );
    attachChosenSetup(annotations, items[2]);
    final left = remainingItems(items, annotations);
    expect(left.map((r) => r['exercise']), ['Curl', 'Leg curls', 'Curl']);
    expect(suggestNext(left, 'Leg station', [])!['exercise'], 'Leg curls');
    final variants = routineRows('Curl @ Right / Rope', gym, () => 'v');
    expect(variants.single['station'], 'Tower B');
    expect(suggestNext(left, 'Leg station', ['Leg station']), items.first);
  });
}
