import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'interpretation.dart';
import 'journal_store.dart';
import 'model.dart';
import 'review.dart';

DateTime? noteDate(String input) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(input)) return null;
  final d = DateTime.tryParse(input);
  return d != null && d.toIso8601String().startsWith(input) ? d : null;
}

List<Json> stageSessions(
  String source,
  String Function() newId,
  Json rules, {
  List<Json> equipment = const [],
}) {
  final result = <Json>[];
  for (final block in source.trim().split(
    RegExp(r'\n\s*\n|\n(?=\d{4}-\d{2}-\d{2}\s*\n)'),
  )) {
    if (block.trim().isEmpty) continue;
    final rows = block.trim().split('\n');
    final date = noteDate(rows.first.trim());
    final lines = [
      for (final row in rows.skip(date == null ? 0 : 1))
        {'id': newId(), 'revision': 1, 'text': row},
    ];
    result.add({
      'id': newId(),
      'date': date?.toIso8601String().substring(0, 10) ?? '',
      'approved': true,
      'original': block,
      'lines': lines,
      'annotations': annotateLines(lines, rules, {}, equipment: equipment),
    });
  }
  return result;
}

class HistoricalImport extends StatefulWidget {
  const HistoricalImport({super.key, required this.store});
  final JournalStore store;
  @override
  State<HistoricalImport> createState() => _HistoricalImportState();
}

class _HistoricalImportState extends State<HistoricalImport> {
  final source = TextEditingController();
  List<Json> sessions = [];
  Json rules = defaultRules;
  List<Json> equipment = [];
  bool ready = false, saving = false, saved = false;
  String? error;
  String batchId = '';
  DocumentReference<Json> get stage =>
      widget.store.owner.collection('state').doc('noteImport');
  String newId() => widget.store.sessions.doc().id;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final docs = await Future.wait([
        stage.get(),
        widget.store.owner.collection('settings').doc('rules').get(),
        widget.store.owner.collection('settings').doc('gym').get(),
      ]);
      if (!mounted) return;
      final old = docs[0].data() ?? {};
      setState(() {
        rules = {...defaultRules, ...?docs[1].data()};
        equipment = List<Json>.from(docs[2].data()?['stations'] ?? []);
        batchId = old['id'] ?? newId();
        source.text = old['source'] ?? '';
        sessions = List<Json>.from(old['sessions'] ?? []);
        saved = old['saved'] ?? false;
        ready = true;
      });
    } catch (e) {
      if (mounted) setState(() => error = 'Could not load import: $e');
    }
  }

  Json get state => {
    'id': batchId,
    'source': source.text,
    'sessions': sessions,
    'saved': saved,
  };
  void persist() {
    unawaited(
      widget.store.writer.set(stage, state).catchError((Object e) {
        if (mounted) setState(() => error = 'Could not save preview: $e');
      }),
    );
  }

  void preview() {
    if (source.text.trim().isEmpty) return;
    setState(() {
      sessions = stageSessions(source.text, newId, rules, equipment: equipment);
      error = null;
    });
    persist();
    unawaited(modelReview());
  }

  Future<void> modelReview() async {
    for (final session in [...sessions]) {
      for (final line in List<Json>.from(session['lines'])) {
        if (!mounted || saved || saving || !sessions.contains(session)) return;
        final entry = readAnnotations(session['annotations'])[line['id']];
        if (entry == null || !['pending', 'retry'].contains(entry['state'])) {
          continue;
        }
        Json result;
        try {
          result = await contextualize(line, entry, rules, equipment);
        } catch (_) {
          result = {...entry, 'state': 'retry'};
        }
        if (!mounted || saved || saving || !sessions.contains(session)) return;
        if (acceptsModel(
          readAnnotations(session['annotations'])[line['id']],
          entry,
        )) {
          setState(() => session['annotations'][line['id']] = result);
          persist();
        }
      }
    }
  }

  void boundaries(int sessionIndex, int rowIndex) {
    final session = sessions[sessionIndex];
    final lines = List<Json>.from(session['lines']);
    if (rowIndex == 0) {
      final previous = sessions[sessionIndex - 1];
      previous['lines'] = [...previous['lines'], ...lines];
      previous['original'] =
          "${previous['original']}\n\n${session['original']}";
      previous['annotations'] = annotateLines(
        List<Json>.from(previous['lines']),
        rules,
        {
          ...readAnnotations(previous['annotations']),
          ...readAnnotations(session['annotations']),
        },
        equipment: equipment,
      );
      sessions.removeAt(sessionIndex);
    } else {
      final right = lines.sublist(rowIndex);
      final old = readAnnotations(session['annotations']);
      session['lines'] = lines.sublist(0, rowIndex);
      session['original'] = (session['lines'] as List)
          .map((l) => l['text'])
          .join('\n');
      session['annotations'] = annotateLines(
        List<Json>.from(session['lines']),
        rules,
        old,
        equipment: equipment,
      );
      sessions.insert(sessionIndex + 1, {
        'id': newId(),
        'date': '',
        'approved': true,
        'lines': right,
        'original': right.map((l) => l['text']).join('\n'),
        'annotations': annotateLines(right, rules, old, equipment: equipment),
      });
    }
    setState(() {});
    persist();
  }

  Future<void> correct(Json session, Json line) async {
    final id = line['id'];
    final entry = session['annotations'][id] as Json;
    final next = await correctAnnotation(context, entry['annotation']);
    if (!mounted || next == null) return;
    setState(
      () => session['annotations'][id] = {
        ...entry,
        'state': 'reviewed',
        'annotation': next['annotation'],
      },
    );
    final alias = next['alias'] as String?;
    if (alias != null && alias.isNotEmpty) {
      rules = {
        ...rules,
        'revision': rules['revision'] + 1,
        'aliases': {
          ...rules['aliases'],
          alias.toLowerCase(): next['annotation']['exercise']['value'],
        },
      };
      unawaited(
        widget.store.writer.set(
          widget.store.owner.collection('settings').doc('rules'),
          rules,
        ),
      );
    }
    persist();
  }

  Future<void> approve() async {
    final selected = sessions.where((s) => s['approved'] == true).toList();
    if (selected.isEmpty || saving) return;
    if (selected.any((s) => s['date'] != '' && noteDate(s['date']) == null)) {
      setState(() => error = 'Use a valid YYYY-MM-DD date or leave it blank.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.store.writer.set(stage, state);
      for (final s in selected) {
        final date = noteDate(s['date']);
        await widget.store.writer.set(widget.store.sessions.doc(s['id']), {
          ...s,
          'date': date == null ? null : Timestamp.fromDate(date),
          'source': 'Historical note',
          'kind': 'workout',
          'batchId': batchId,
          'sourceOrder': sessions.indexOf(s) + 1,
          'sourceNote': source.text,
          'activities': manualActivities(
            s['original'],
            usualWarmup: rules['warmupMinutes'],
          ),
        });
      }
      await widget.store.writer.set(stage, {...state, 'saved': true});
      if (mounted) setState(() => saved = true);
    } catch (e) {
      if (mounted) {
        setState(() => error = 'Save interrupted. Retry this batch. $e');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import workout notes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null) Text(error!),
          if (!ready && error == null) const LinearProgressIndicator(),
          if (ready && sessions.isEmpty) ...[
            TextField(
              controller: source,
              minLines: 6,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Paste workout notes',
                hintText: 'Separate sessions with a blank line',
              ),
            ),
            FilledButton(
              onPressed: preview,
              child: const Text('Preview sessions'),
            ),
          ] else if (saved) ...[
            Text(
              '${sessions.where((s) => s['approved'] == true).length} sessions saved',
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  sessions = [];
                  saved = false;
                  source.clear();
                  batchId = newId();
                });
                persist();
              },
              child: const Text('Start another import'),
            ),
          ] else if (ready) ...[
            for (final (index, s) in sessions.indexed)
              Card(
                key: ValueKey(s['id']),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CheckboxListTile(
                        value: s['approved'],
                        title: Text('Session ${index + 1}'),
                        onChanged: saving
                            ? null
                            : (v) {
                                setState(() => s['approved'] = v);
                                persist();
                              },
                      ),
                      TextFormField(
                        initialValue: s['date'],
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Date · blank for undated',
                          hintText: 'YYYY-MM-DD',
                        ),
                        onChanged: (v) {
                          s['date'] = v.trim();
                          persist();
                        },
                      ),
                      for (final (i, l) in List<Json>.from(
                        s['lines'],
                      ).indexed) ...[
                        SelectableText(l['text']),
                        if (s['annotations'][l['id']] case final Json entry)
                          ListTile(
                            title: Text(
                              entry['annotation']['exercise']['value'] ??
                                  'Open exercise',
                            ),
                            subtitle: Text(
                              [
                                    setSummary(entry['annotation']),
                                    ...entry['annotation']['review'],
                                    previewText(entry['annotation']),
                                  ]
                                  .whereType<String>()
                                  .where((v) => v.isNotEmpty)
                                  .join('\n'),
                            ),
                            trailing: IconButton(
                              tooltip: 'Review row',
                              onPressed: saving ? null : () => correct(s, l),
                              icon: const Icon(Icons.edit),
                            ),
                          ),
                        if (i > 0 || index > 0)
                          TextButton(
                            onPressed: saving
                                ? null
                                : () => boundaries(index, i),
                            child: Text(
                              i == 0
                                  ? 'Merge with previous session'
                                  : 'Split session here',
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            if (saving) const LinearProgressIndicator(),
            FilledButton(
              onPressed: saving ? null : approve,
              child: const Text('Approve selected sessions'),
            ),
            TextButton(
              onPressed: saving ? null : modelReview,
              child: const Text('Retry model review'),
            ),
            TextButton(
              onPressed: saving
                  ? null
                  : () {
                      setState(() => sessions = []);
                      persist();
                    },
              child: const Text('Edit pasted source'),
            ),
          ],
        ],
      ),
    );
  }
}
