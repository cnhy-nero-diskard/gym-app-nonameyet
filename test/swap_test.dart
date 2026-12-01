import 'package:flutter_test/flutter_test.dart';
import 'package:fitness_journal/guidance.dart';
import 'package:fitness_journal/interpretation.dart';

void main() {
  test('swaps one intended movement and records the performed setup', () {
    final item = {
      'id': 'r1',
      'exercise': 'Cable row',
      'movement': 'pull',
      'station': 'A',
    };
    final gym = <Json>[
      for (final name in ['A', 'B', 'C'])
        {
          'id': name,
          'name': name,
          'moves': [
            {'exercise': 'Seated row', 'movement': 'pull'},
            {'exercise': 'Press', 'movement': 'push'},
          ],
        },
    ];
    final options = swapOptions(item, gym, ['A', 'B']);
    expect(options.single['station'], 'C');
    expect(applySwap(item, 'unknown', options, []), isNull);
    expect(applySwap(item, options.single['id'], options, ['C']), isNull);
    final chosen = applySwap(item, options.single['id'], options, ['A', 'B'])!;
    expect(chosen['id'], 'r1');
    final log = annotateLines(
      [
        {'id': 'l', 'revision': 1, 'text': 'Seated row 15kg 12rps'},
      ],
      defaultRules,
      {},
    );
    attachChosenSetup(log, chosen);
    expect(remainingItems([chosen], log), isEmpty);
    expect(log['l']!['annotation']['station']['value'], 'C');
  });
}
