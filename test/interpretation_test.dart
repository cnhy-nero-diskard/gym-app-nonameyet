import 'package:fitness_journal/interpretation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('expands explicit, repeated, inferred and defaulted sets', () {
    List<List<Object?>> values(String s) =>
        interpret(s).sets
            .map((r) => <Object?>[r.weight.value, r.unit.value, r.reps.value])
            .toList();
    expect(values('Plated seated row 26.3x28.8x31.3kg 12x12x10rps'), [
      [26.3, 'kg', 12],
      [28.8, 'kg', 12],
      [31.3, 'kg', 10],
    ]);
    expect(values('12.5kg 12x10rps'), [
      [12.5, 'kg', 12],
      [12.5, 'kg', 10],
    ]);
    expect(values('57.9kgx57.9kg 12rps'), List.filled(2, [57.9, 'kg', 12]));
    expect(values('12rps 10kg'), List.filled(3, [10, 'kg', 12]));
    expect(interpret('12rps 10kg').setCount.origin, 'rule');
    expect(values('Leg press plated 20x15x15 95x115x115lbs'), [
      [95, 'lb', 20],
      [115, 'lb', 15],
      [115, 'lb', 15],
    ]);
    expect(values('4.5x6.8 12x8rps'), [
      [4.5, null, 12],
      [6.8, null, 8],
    ]);
    expect(
      interpret('25x30x35kg').sets.every((s) => s.reps.value == null),
      isTrue,
    );
    expect(
      interpret('40x50x65lbs l14x10x8rps').sets.first.reps.origin,
      'inferred',
    );
    expect(
      interpret('Bench press 10kg 12x12rps (nowhere close to 1 rep with 20kg)')
          .sets
          .length,
      2,
    );
    expect(
      interpret('Cable curl 5kg 10rps painful but no lingering aches').comment,
      contains('no lingering aches'),
    );
  });
  test('limits heading to matching rows in one session', () {
    final a = interpret(
      'Cable lateral raise 5kg',
      sessionTower: 'Cable tower A',
    );
    final b = interpret('Cable lateral raise cable tower B wrist handles 9kg');
    expect(a.station.origin, 'session');
    expect(b.station.value, 'cable tower B');
    expect(b.attachment.value, 'wrist handles');
    expect(interpret('Cable raise 9kg').station.value, isNull);
    expect(
      interpret('Bench press 9kg', sessionTower: 'Cable tower A').station.value,
      isNull,
    );
    expect(
      interpret(
        'row 2 sets 10kg 12rps',
        rules: {
          ...defaultRules,
          'aliases': {'row': 'Seated row'},
        },
      ).sets.length,
      2,
    );
  });
}
