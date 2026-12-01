import 'package:fitness_journal/weights.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('previews mapped rows, open units, invalid values and overlaps', () {
    final first = csvRows(
      'Date,Weight,Unit,Note\r\n2026-01-01,70,kg,"local, export"\r\n2026-01-02,154,lb,\r\n2026-01-03,71,,\r\n2026-01-04,no,kg,\r\n2026-02-30,70,kg,',
    );
    final preview = weightPreview(first, 0, 1, 2, -1, '', {});
    expect(preview.where((r) => r['problem'] == null).length, 2);
    expect(preview[2]['problem'], 'Review unit');
    expect(preview[3]['problem'], 'Invalid weight');
    expect(preview[4]['problem'], 'Review timestamp');
    final again = weightPreview(
      csvRows('Date,Weight (kg)\n2026-01-01,70.0\n2026-01-06,71'),
      0,
      1,
      -1,
      -1,
      'kg',
      {preview.first['id']},
    );
    expect(again.map((r) => r['duplicate']), [true, false]);
  });
}
