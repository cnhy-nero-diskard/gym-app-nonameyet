import 'package:fitness_journal/progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compares reps for matching loads and retains mixed weight units', () {
    final before = [
      {'weight': 10, 'unit': 'kg', 'reps': 10},
      {'weight': 20, 'unit': 'kg', 'reps': 8},
    ];
    final after = [
      {'weight': 10, 'unit': 'kg', 'reps': 12},
      {'weight': 30, 'unit': 'kg', 'reps': 7},
    ];
    expect(repChanges(after, before), ['Set 1 · +2 reps at 10 kg']);
    expect(kilograms(154.32358, 'lb'), closeTo(kilograms(70, 'kg'), .001));
  });
}
