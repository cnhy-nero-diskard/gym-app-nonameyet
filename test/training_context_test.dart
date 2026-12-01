import 'package:fitness_journal/interpretation.dart';
import 'package:fitness_journal/training_context.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps each reported activity duration and its source', () {
    final rows = manualActivities(
      '15 minutes treadmill and 15 minutes elliptical\nRow 20kg 12rps',
    );
    expect(rows.map((r) => r['minutes']), [15, 15]);
    expect(rows.map((r) => r['label']), ['treadmill', 'elliptical']);
    expect(manualActivities('pickleball 75 min').single['minutes'], 75);
  });

  test('preserves heart rate timing and representation', () {
    final result = observationText({
      'when': 'During workout',
      'effort': 'Hard',
      'before': {'zone': 'Zone 2'},
      'after': {'bpm': 145},
      'note': 'No lingering aches',
    });
    expect(result, contains('Before: Zone 2 · After: 145 BPM'));
    expect(result, contains('No lingering aches'));
  });
}
