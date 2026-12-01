import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'journal_store.dart';
import 'training_context.dart';

String dateLabel(dynamic timestamp) {
  if (timestamp is! Timestamp) return 'Undated';
  final d = timestamp.toDate().toLocal();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class History extends StatelessWidget {
  const History({super.key, required this.store});
  final JournalStore store;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: store.sessions.snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Unable to load history.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.requireData.docs.toList()
          ..sort((a, b) {
            final first =
                (a.data()['date'] as Timestamp?)?.microsecondsSinceEpoch ?? -1;
            final second =
                (b.data()['date'] as Timestamp?)?.microsecondsSinceEpoch ?? -1;
            return second.compareTo(first);
          });
        if (docs.isEmpty) {
          return const Center(child: Text('No finished workouts yet.'));
        }
        return ListView(
          children: [
            for (final doc in docs)
              ListTile(
                title: Text(
                  doc.data()['label'] ?? doc.data()['original'] ?? 'Workout',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  "${dateLabel(doc.data()['date'])} · ${doc.data()['source']}${doc.metadata.hasPendingWrites ? ' · waiting to sync' : ''}",
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SessionDetail(store: store, id: doc.id),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class SessionDetail extends StatelessWidget {
  const SessionDetail({super.key, required this.store, required this.id});
  final JournalStore store;
  final String id;

  Future<void> recovery(BuildContext context) async {
    var note = '';
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Recovery note'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Soreness or recovery'),
          maxLines: null,
          onChanged: (s) => note = s,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (note.trim().isNotEmpty) Navigator.pop(c, note.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (value == null || !context.mounted) return;
    unawaited(
      store.sessions
          .doc()
          .set({
            'kind': 'recovery',
            'source': 'Recovery note',
            'parent': id,
            'date': Timestamp.now(),
            'original': value,
          })
          .catchError((Object e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Could not save recovery: $e')),
              );
            }
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Record detail')),
      body: StreamBuilder(
        stream: store.sessions.doc(id).snapshots(),
        builder: (context, snapshot) {
          final data = snapshot.data?.data();
          if (snapshot.hasError) {
            return const Text('Unable to load this record.');
          }
          if (data == null) {
            return const Center(child: Text('Record unavailable'));
          }
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text("${dateLabel(data['date'])} · ${data['source']}"),
              SelectableText(data['original'] ?? ''),
              for (final a in data['activities'] ?? [])
                Text(
                  "${a['label']}${a['minutes'] == null ? '' : ' · ${a['minutes']} min'}",
                ),
              for (final o in data['observations'] ?? [])
                Text(observationText(Map<String, dynamic>.from(o))),
              if (data['parent'] != null)
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          SessionDetail(store: store, id: data['parent']),
                    ),
                  ),
                  child: const Text('Open linked workout'),
                ),
              if (['workout', 'activity', null].contains(data['kind'])) ...[
                TextButton(
                  onPressed: () => recovery(context),
                  child: const Text('Add recovery note'),
                ),
                StreamBuilder(
                  stream: store.sessions
                      .where('parent', isEqualTo: id)
                      .snapshots(),
                  builder: (context, linked) => Column(
                    children: [
                      for (final r in linked.data?.docs ?? [])
                        ListTile(
                          title: Text(r.data()['original']),
                          subtitle: Text(
                            'Recovery · ${dateLabel(r.data()['date'])}',
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
