import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitness_journal/interpretation.dart';
import 'package:fitness_journal/progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('requires the same resolved setup and uses only recorded sets for increases', () {
    final item = {
      'exercise': 'Cable raise',
      'station': 'Tower B',
      'attachment': 'wrist handles',
    };
    Json session(String id, String note, int t) => {
      'id': id,
      'date': Timestamp(t, 0),
      'annotations': annotateLines(
        [
          {'id': 'line', 'revision': 1, 'text': note},
        ],
        defaultRules,
        {},
      ),
    };
    final records = [
      session('old', 'Cable raise tower B wrist handles 10kg 12rps (easy)', 1),
      session(
        'latest',
        'Cable raise tower B wrist handles 10kg 13rps (easy)',
        2,
      ),
      session('other', 'Cable raise tower A wrist handles 40kg 15rps', 3),
      session('unknown', 'Cable raise 45kg 15rps', 4),
      session('rope', 'Cable raise tower B rope 40kg 15rps', 5),
    ];
    final rows = comparableResults(records, item);
    expect(rows.map((r) => r['session']), ['latest', 'old']);
    final next = progression(rows, {'increment': 2.5, 'unit': 'kg'});
    expect(next['targets'][0]['weight'], 12.5);
    expect(rows.first['sets'][0]['weight'], 10);
    final rep = progression(rows, null);
    expect(rep['targets'].last['reps'], 14);
    final withRecovery = comparableResults([
      ...records,
      {'kind': 'recovery', 'parent': 'latest', 'original': 'soreness'},
    ], item);
    expect(progression(withRecovery, null)['increase'], isNull);
    expect(comparableResults(records, {...item, 'station': ''}), isEmpty);
    final eased = easeRemaining(List<Json>.from(next['targets']), 1)!;
    expect(eased[0], next['targets'][0]);
    expect(eased[1]['reps'], 12);
    expect(eased[2], next['targets'][2]);
  });
}
