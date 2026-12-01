import 'package:material_ui/material_ui.dart';

import 'guidance.dart';
import 'history.dart';
import 'interpretation.dart';
import 'journal_store.dart';
import 'progress.dart';

class PlanPanel extends StatelessWidget {
  const PlanPanel({
    super.key,
    required this.item,
    required this.store,
    required this.records,
    required this.gym,
    required this.onChange,
  });
  final Json item;
  final JournalStore store;
  final List<Json> records, gym;
  final void Function(Json) onChange;

  Future<void> starting(BuildContext context) async {
    var text = '';
    String? error;
    final sets = await showDialog<List<Json>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Starting targets'),
          content: TextField(
            maxLines: null,
            decoration: InputDecoration(
              labelText: 'One set per line',
              hintText: '10 kg × 12',
              errorText: error,
            ),
            onChanged: (v) => text = v,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final values = <Json>[];
                for (final row in text.trim().split('\n')) {
                  final m = RegExp(
                    r'^\s*(\d+(?:\.\d+)?)\s*(kg|lb)\s*[x×]\s*(\d+)\s*$',
                    caseSensitive: false,
                  ).firstMatch(row);
                  if (m == null || int.parse(m[3]!) < 1) {
                    update(() => error = 'Use weight, kg or lb, × and reps.');
                    return;
                  }
                  values.add({
                    'weight': num.parse(m[1]!),
                    'unit': m[2]!.toLowerCase(),
                    'reps': int.parse(m[3]!),
                  });
                }
                Navigator.pop(c, values);
              },
              child: const Text('Use starting targets'),
            ),
          ],
        ),
      ),
    );
    if (sets != null) onChange({...item, 'targets': sets, 'cursor': 0});
  }

  @override
  Widget build(BuildContext context) {
    final history = comparableResults(records, item);
    final station = gym
        .where((s) => same(s['name'], item['station']))
        .firstOrNull;
    final proposal = progression(history, station);
    final targets = List<Json>.from(item['targets'] ?? []);
    final cursor = item['cursor'] as int? ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                item['exercise'],
                item['station'],
                item['attachment'],
              ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (history.isNotEmpty) ...[
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SessionDetail(
                      store: store,
                      id: history.first['session'],
                    ),
                  ),
                ),
                child: Text('Last time · ${dateLabel(history.first['date'])}'),
              ),
              Text(targetsText(history.first['sets'])),
              if (history.first['context'] != '')
                Text(history.first['context']),
            ],
            if (targets.isEmpty) ...[
              Text(proposal['reason']),
              if (history.isEmpty)
                OutlinedButton(
                  onPressed: () => starting(context),
                  child: const Text('Enter starting targets'),
                )
              else
                Wrap(
                  spacing: 8,
                  children: [
                    if (proposal['increase'] == true)
                      FilledButton(
                        onPressed: () => onChange({
                          ...item,
                          'targets': proposal['targets'],
                          'cursor': 0,
                        }),
                        child: const Text('Accept target'),
                      ),
                    OutlinedButton(
                      onPressed: () => onChange({
                        ...item,
                        'targets': history.first['sets'],
                        'repeat': true,
                        'cursor': 0,
                      }),
                      child: const Text('Repeat last time'),
                    ),
                  ],
                ),
              if (proposal['increase'] == true)
                Text('Proposed · ${targetsText(proposal['targets'])}'),
            ] else ...[
              Text('Plan · ${targets.length} sets · ${targetsText(targets)}'),
              Text(
                cursor < targets.length
                    ? 'Set ${cursor + 1} · ${targetsText([targets[cursor]])}'
                    : 'All planned sets reached',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (cursor > 0 &&
                  cursor < targets.length &&
                  item['hardProposal'] != true)
                TextButton(
                  onPressed: () => onChange({...item, 'hardProposal': true}),
                  child: const Text('Hard'),
                ),
              if (item['hardProposal'] == true)
                if (easeRemaining(targets, cursor)
                    case final List<Json> revised) ...[
                  Text(
                    'The last set felt hard. Try one fewer rep on set ${cursor + 1}.',
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () =>
                            onChange({...item, 'hardProposal': false}),
                        child: const Text('Keep target'),
                      ),
                      TextButton(
                        onPressed: () => onChange({
                          ...item,
                          'targets': revised,
                          'hardProposal': false,
                        }),
                        child: const Text('Accept revision'),
                      ),
                    ],
                  ),
                ],
            ],
          ],
        ),
      ),
    );
  }
}
