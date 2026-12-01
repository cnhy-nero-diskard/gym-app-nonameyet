import 'package:material_ui/material_ui.dart';

import 'interpretation.dart';

String setSummary(Json a) => (a['sets'] as List? ?? [])
    .map(
      (s) =>
          "${s['weight']['value'] ?? '?'} ${s['unit']['value'] ?? '?'} × ${s['reps']['value'] ?? '?'}",
    )
    .join('  ·  ');

Future<Json?> editRules(BuildContext context, Json current) {
  var sets = '${current['sets'] ?? 3}',
      reps = '${current['reps'] ?? ''}',
      warmup = '${current['warmupMinutes'] ?? 20}';
  var unit = current['unit'] ?? '';
  var aliases = (current['aliases'] as Map? ?? {}).entries
      .map((e) => '${e.key} = ${e.value}')
      .join('\n');
  String? error;
  return showDialog<Json>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: const Text('Personal shorthand'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: sets,
              decoration: const InputDecoration(labelText: 'Default sets'),
              onChanged: (v) => sets = v,
            ),
            TextFormField(
              initialValue: reps,
              decoration: const InputDecoration(
                labelText: 'Default reps (optional)',
              ),
              onChanged: (v) => reps = v,
            ),
            TextFormField(
              initialValue: unit,
              decoration: const InputDecoration(
                labelText: 'Default unit (kg, lb or blank)',
              ),
              onChanged: (v) => unit = v.trim().toLowerCase(),
            ),
            TextFormField(
              initialValue: warmup,
              decoration: const InputDecoration(
                labelText: 'Usual warm-up minutes',
              ),
              onChanged: (v) => warmup = v,
            ),
            TextFormField(
              initialValue: aliases,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Aliases',
                hintText: 'nickname = exercise, one per line',
              ),
              onChanged: (v) => aliases = v,
            ),
            if (error != null) Text(error!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final count = int.tryParse(sets),
                  rep = int.tryParse(reps),
                  minutes = int.tryParse(warmup);
              final names = <String, String>{};
              for (final row
                  in aliases.split('\n').where((s) => s.trim().isNotEmpty)) {
                final parts = row.split('=').map((s) => s.trim()).toList();
                if (parts.length != 2 || parts.any((s) => s.isEmpty)) {
                  update(
                    () => error = 'Enter each alias as nickname = exercise.',
                  );
                  return;
                }
                names[parts[0].toLowerCase()] = parts[1];
              }
              if (count == null ||
                  count < 1 ||
                  count > 100 ||
                  (reps.isNotEmpty && (rep == null || rep < 1)) ||
                  minutes == null ||
                  minutes <= 0 ||
                  !['', 'kg', 'lb'].contains(unit)) {
                update(
                  () => error = 'Check the set count, reps, unit and duration.',
                );
                return;
              }
              Navigator.pop(c, <String, dynamic>{
                'sets': count,
                'reps': rep,
                'unit': unit == '' ? null : unit,
                'warmupMinutes': minutes,
                'aliases': names,
                'revision': (current['revision'] ?? 0) + 1,
              });
            },
            child: const Text('Save rules'),
          ),
        ],
      ),
    ),
  );
}

Future<Json?> correctAnnotation(BuildContext context, Json original) {
  final name = original['exercise']['value'] as String? ?? '';
  var exercise = name,
      station = original['station']['value'] as String? ?? '',
      handle = original['attachment']['value'] as String? ?? '';
  var saveAlias = false;
  final reported = Map<String, dynamic>.from(original['context'] ?? {});
  var comment = original['comment'] as String? ?? '';
  var values = (original['sets'] as List)
      .map(
        (s) =>
            "${s['weight']['value'] ?? '?'} ${s['unit']['value'] ?? '?'} × ${s['reps']['value'] ?? '?'}",
      )
      .join('\n');
  String? error;
  Json reviewed(Object? value) => {
    'value': value,
    'source': 'Reviewed by user',
    'origin': value == null ? 'unknown' : 'confirmed',
  };
  return showDialog<Json>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: const Text('Review interpretation'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: exercise,
              decoration: const InputDecoration(labelText: 'Exercise'),
              onChanged: (v) => exercise = v.trim(),
            ),
            TextFormField(
              initialValue: station,
              decoration: const InputDecoration(labelText: 'Station or setup'),
              onChanged: (v) => station = v.trim(),
            ),
            TextFormField(
              initialValue: handle,
              decoration: const InputDecoration(labelText: 'Attachment'),
              onChanged: (v) => handle = v.trim(),
            ),
            TextFormField(
              initialValue: values,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Sets · weight unit × reps',
                hintText: '20 kg × 12',
              ),
              onChanged: (v) => values = v,
            ),
            TextFormField(
              initialValue: comment,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Comment'),
              onChanged: (v) => comment = v,
            ),
            for (final field in ['effort', 'during', 'after'])
              TextFormField(
                initialValue: reported[field] ?? '',
                decoration: InputDecoration(
                  labelText: {
                    'effort': 'Effort',
                    'during': 'During exercise',
                    'after': 'After exercise',
                  }[field],
                ),
                onChanged: (v) => reported[field] = v.trim(),
              ),
            CheckboxListTile(
              value: saveAlias,
              onChanged: (v) => update(() => saveAlias = v!),
              title: const Text('Save exercise name as an alias'),
            ),
            if (error != null) Text(error!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final sets = <Json>[];
              for (final row
                  in values.split('\n').where((s) => s.trim().isNotEmpty)) {
                final m = RegExp(
                  r'^\s*(\d+(?:\.\d+)?|\?)\s*(kg|lb|\?)\s*[x×]\s*(\d+|\?)\s*$',
                  caseSensitive: false,
                ).firstMatch(row);
                if (m == null) {
                  update(
                    () => error = 'Use weight unit × reps on each line. Use ? for an open field.',
                  );
                  return;
                }
                sets.add({
                  'weight': reviewed(num.tryParse(m[1]!)),
                  'unit': reviewed(m[2] == '?' ? null : m[2]!.toLowerCase()),
                  'reps': reviewed(int.tryParse(m[3]!)),
                });
              }
              final corrected = {
                ...original,
                'exercise': reviewed(exercise.isEmpty ? null : exercise),
                'station': reviewed(station.isEmpty ? null : station),
                'attachment': reviewed(handle.isEmpty ? null : handle),
                'sets': sets,
                'setCount': reviewed(sets.length),
                'context': reported,
                'comment': comment,
                'review': <String>[],
              };
              Navigator.pop(c, <String, dynamic>{
                'annotation': corrected,
                'alias': saveAlias ? original['exercise']['source'] : null,
              });
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    ),
  );
}
