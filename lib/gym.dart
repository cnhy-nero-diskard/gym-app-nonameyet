import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'interpretation.dart';
import 'journal_store.dart';

List<String> commaList(String text) => text
    .split(',')
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toSet()
    .toList();

Future<Json?> editStation(BuildContext context, Json station) {
  var name = station['name'] as String? ?? '';
  var aliases = (station['aliases'] as List? ?? []).join(', ');
  var handles = (station['attachments'] as List? ?? []).join(', ');
  var moves = (station['moves'] as List? ?? [])
      .map((v) => "${v['exercise']} | ${v['movement']}")
      .join('\n');
  var increment = "${station['increment'] ?? ''}",
      unit = station['unit'] as String? ?? 'kg';
  String? error;
  return showDialog<Json>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: Text(station['name'] == null ? 'Add station' : 'Edit station'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: name,
              decoration: const InputDecoration(labelText: 'Station name'),
              onChanged: (v) => name = v.trim(),
            ),
            TextFormField(
              initialValue: aliases,
              decoration: const InputDecoration(
                labelText: 'Aliases, comma separated',
              ),
              onChanged: (v) => aliases = v,
            ),
            TextFormField(
              initialValue: handles,
              decoration: const InputDecoration(
                labelText: 'Attachments, comma separated',
              ),
              onChanged: (v) => handles = v,
            ),
            TextFormField(
              initialValue: moves,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Exercises at this station',
                hintText:
                    'Leg curl | knee flexion\nLeg extension | knee extension',
              ),
              onChanged: (v) => moves = v,
            ),
            TextFormField(
              initialValue: increment,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Known weight increment (optional)',
              ),
              onChanged: (v) => increment = v.trim(),
            ),
            DropdownButtonFormField(
              initialValue: unit,
              items: [
                for (final u in ['kg', 'lb'])
                  DropdownMenuItem(value: u, child: Text(u)),
              ],
              onChanged: (v) => unit = v!,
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
              final step = double.tryParse(increment);
              if (name.isEmpty ||
                  (increment.isNotEmpty &&
                      (step == null || !step.isFinite || step <= 0))) {
                update(
                  () => error = 'Enter a station name and a positive increment, or leave the increment blank.',
                );
                return;
              }
              final exercises = <Json>[];
              for (final row
                  in moves.split('\n').where((s) => s.trim().isNotEmpty)) {
                final parts = row.split('|').map((s) => s.trim()).toList();
                if (parts.first.isEmpty) {
                  update(() => error = 'Enter an exercise name on each line.');
                  return;
                }
                exercises.add({
                  'exercise': parts.first,
                  'movement': parts.length > 1 ? parts[1] : '',
                });
              }
              Navigator.pop(c, <String, dynamic>{
                ...station,
                'name': name,
                'aliases': commaList(aliases),
                'attachments': commaList(handles),
                'moves': exercises,
                'increment': step,
                'unit': unit,
              });
            },
            child: const Text('Save station'),
          ),
        ],
      ),
    ),
  );
}

class GymProfile extends StatefulWidget {
  const GymProfile({super.key, required this.store});
  final JournalStore store;
  @override
  State<GymProfile> createState() => _GymProfileState();
}

class _GymProfileState extends State<GymProfile> {
  late final ref = widget.store.owner.collection('settings').doc('gym');
  Future<void> edit(List<Json> stations, Json? old) async {
    final s = await editStation(
      context,
      old ?? {'id': widget.store.sessions.doc().id},
    );
    if (s == null || !mounted) return;
    if (stations.any(
      (other) =>
          other['id'] != s['id'] &&
          other['name'].toLowerCase() == s['name'].toLowerCase(),
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That station name already exists.')),
      );
      return;
    }
    final next = [
      for (final existing in stations)
        if (existing['id'] != s['id']) existing else s,
      if (old == null) s,
    ];
    unawaited(
      widget.store.writer.set(ref, {'stations': next}).catchError((Object e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Could not save station: $e')));
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gym equipment')),
    body: StreamBuilder(
      stream: ref.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Unable to load gym equipment.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final stations = List<Json>.from(
          snapshot.data?.data()?['stations'] ?? [],
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final s in stations)
              ListTile(
                title: Text(s['name']),
                subtitle: Text(
                  [
                    ...s['attachments'],
                    for (final m in s['moves']) m['exercise'],
                    if (s['increment'] != null)
                      "+${s['increment']} ${s['unit']}",
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => edit(stations, s),
              ),
            OutlinedButton.icon(
              onPressed: () => edit(stations, null),
              icon: const Icon(Icons.add),
              label: const Text('Add station'),
            ),
          ],
        );
      },
    ),
  );
}
