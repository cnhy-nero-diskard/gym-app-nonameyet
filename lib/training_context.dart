import 'package:material_ui/material_ui.dart';

import 'journal_store.dart';

List<Fields> manualActivities(String text) {
  final matches = <Fields>[];
  final activities = RegExp(
    r'\b(elliptical|treadmill|pickleball|running|walking|cycling|rowing|swimming|basketball|tennis)\b',
    caseSensitive: false,
  );
  final minutes = RegExp(
    r'(\d+(?:\.\d+)?)\s*(?:minutes?|mins?)\b',
    caseSensitive: false,
  );
  for (final part in text.split(
    RegExp(r'\n|\s+and\s+|[;,]', caseSensitive: false),
  )) {
    final activity = activities.firstMatch(part);
    final time = minutes.firstMatch(part);
    if (activity == null && time == null) continue;
    final label = activity?[0] ?? part.replaceFirst(minutes, '').trim();
    if (label.isEmpty) continue;
    matches.add({
      'label': label,
      'minutes': time == null ? null : num.parse(time[1]!),
      'original': part.trim(),
    });
  }
  return matches;
}

class ObservationForm extends StatefulWidget {
  const ObservationForm({super.key, required this.lines});
  final List<Fields> lines;

  @override
  State<ObservationForm> createState() => _ObservationFormState();
}

class _ObservationFormState extends State<ObservationForm> {
  String? line;
  String when = 'After workout';
  String effort = '';
  String before = '';
  String after = '';
  String note = '';

  Fields? reading(String value) {
    final text = value.trim();
    if (text.isEmpty) return null;
    final bpm = RegExp(
      r'^(\d+)\s*(?:bpm)?$',
      caseSensitive: false,
    ).firstMatch(text);
    return bpm == null ? {'zone': text} : {'bpm': int.parse(bpm[1]!)};
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Training context'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: line ?? '',
              decoration: const InputDecoration(labelText: 'Attach to'),
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: '', child: Text('Workout')),
                for (final item in widget.lines.where(
                  (l) => l['text'].toString().isNotEmpty,
                ))
                  DropdownMenuItem(
                    value: item['id'] as String,
                    child: Text(item['text'], overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => line = v,
            ),
            DropdownButtonFormField<String>(
              initialValue: when,
              items: [
                for (final value in [
                  'Before workout',
                  'During workout',
                  'After workout',
                ])
                  DropdownMenuItem(value: value, child: Text(value)),
              ],
              onChanged: (v) => when = v!,
            ),
            TextField(
              decoration: const InputDecoration(labelText: 'Effort'),
              onChanged: (v) => effort = v,
            ),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Before · BPM or zone',
              ),
              onChanged: (v) => before = v,
            ),
            TextField(
              decoration: const InputDecoration(
                labelText: 'After · BPM or zone',
              ),
              onChanged: (v) => after = v,
            ),
            TextField(
              decoration: const InputDecoration(labelText: 'Observation'),
              maxLines: null,
              onChanged: (v) => note = v,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if ([effort, before, after, note].every((v) => v.trim().isEmpty)) {
              return;
            }
            Navigator.pop(context, <String, dynamic>{
              'lineId': line,
              'when': when,
              'reportedAt': DateTime.now().toIso8601String(),
              'effort': effort.trim(),
              'before': reading(before),
              'after': reading(after),
              'note': note.trim(),
              'lineText': widget.lines
                  .where((l) => l['id'] == line)
                  .firstOrNull?['text'],
            });
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}

String observationText(Fields fields) {
  String rate(Map value) =>
      value.containsKey('bpm') ? '${value['bpm']} BPM' : value['zone'];
  return [
    fields['when'],
    fields['lineText'],
    fields['effort'],
    if (fields['before'] != null) 'Before: ${rate(fields['before'])}',
    if (fields['after'] != null) 'After: ${rate(fields['after'])}',
    fields['note'],
  ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
}
