import 'package:material_ui/material_ui.dart';

import 'guidance.dart';
import 'history.dart';
import 'interpretation.dart';
import 'journal_store.dart';
import 'progress.dart';

class HistoryProgress extends StatelessWidget {
  const HistoryProgress({
    super.key,
    required this.store,
    required this.records,
  });
  final JournalStore store;
  final List<Json> records;

  @override
  Widget build(BuildContext context) {
    final setups = <String, Json>{};
    for (final doc in records) {
      for (final entry in readAnnotations(doc['annotations']).values) {
        final a = entry['annotation'];
        final setup = {
          for (final key in ['exercise', 'station', 'attachment'])
            key: a[key]['value'],
        };
        if (normalized(setup['station']).isEmpty) continue;
        setups[setup.values.map(normalized).join('|')] = setup;
      }
    }
    final readings = records
        .where((r) => r['kind'] == 'weight' && r['date'] != null)
        .toList();
    void open(String id) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SessionDetail(store: store, id: id),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Body weight', style: Theme.of(context).textTheme.titleLarge),
        if (readings.isEmpty) const Text('No dated weigh-ins yet.'),
        if (readings.length > 1)
          SizedBox(
            height: 88,
            child: CustomPaint(
              painter: _WeightTrend(
                readings,
                Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        if (readings.length > 1)
          Text(
            'Change · ${nice(kilograms(readings.first['weight'], readings.first['unit']) - kilograms(readings.last['weight'], readings.last['unit']))} kg',
          ),
        for (final r in readings)
          ListTile(
            title: Text(
              '${kilograms(r['weight'], r['unit']).toStringAsFixed(2)} kg',
            ),
            subtitle: Text(dateLabel(r['date'])),
            onTap: () => open(r['id']),
          ),
        Text('Lifting progress', style: Theme.of(context).textTheme.titleLarge),
        for (final setup in setups.values)
          if (comparableResults(records, setup) case final results
              when results.isNotEmpty)
            ExpansionTile(
              title: Text(setup['exercise']),
              subtitle: Text(
                [
                  setup['station'],
                  setup['attachment'],
                ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
              ),
              children: [
                for (final (index, r) in results.indexed)
                  ListTile(
                    title: Text(targetsText(r['sets'])),
                    subtitle: Text(
                      [
                            dateLabel(r['date']),
                            r['context'],
                            if (index + 1 < results.length)
                              ...repChanges(
                                r['sets'],
                                results[index + 1]['sets'],
                              ),
                          ]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join('\n'),
                    ),
                    onTap: () => open(r['session']),
                  ),
              ],
            ),
        if (!setups.values.any((s) => comparableResults(records, s).isNotEmpty))
          const Text('No dated lifts with resolved sets and setup yet.'),
      ],
    );
  }
}

class _WeightTrend extends CustomPainter {
  _WeightTrend(this.readings, this.color);
  final List<Json> readings;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final values = [
      for (final r in readings) kilograms(r['weight'], r['unit']),
    ];
    final low = values.reduce((a, b) => a < b ? a : b),
        high = values.reduce((a, b) => a > b ? a : b);
    final start = readings.last['date'].millisecondsSinceEpoch as int;
    final duration = readings.first['date'].millisecondsSinceEpoch - start;
    final line = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (final (i, r) in readings.indexed) {
      final x =
          6 +
          (size.width - 12) *
              (duration == 0
                  ? 0.5
                  : (r['date'].millisecondsSinceEpoch - start) / duration);
      final y =
          size.height -
          8 -
          (size.height - 16) *
              (high == low ? 0.5 : (values[i] - low) / (high - low));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      canvas.drawCircle(Offset(x, y), 2.5, Paint()..color = color);
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_WeightTrend old) =>
      old.readings != readings || old.color != color;
}
