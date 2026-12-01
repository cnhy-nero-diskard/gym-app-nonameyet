import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'journal_store.dart';

class LiveNote extends StatefulWidget {
  const LiveNote({super.key, required this.store});
  final JournalStore store;

  @override
  State<LiveNote> createState() => _LiveNoteState();
}

class _LiveNoteState extends State<LiveNote> {
  final note = TextEditingController();
  late final StreamSubscription<DocumentSnapshot<Fields>> subscription;
  late String sessionId;
  DateTime started = DateTime.now();
  List<Fields> lines = [];
  bool ready = false;
  bool editing = false;
  bool pending = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    sessionId = widget.store.sessions.doc().id;
    subscription = widget.store.draft
        .snapshots(includeMetadataChanges: true)
        .listen((doc) {
          if (!mounted) return;
          final data = doc.data();
          if (!editing && data != null) {
            sessionId = data['id'];
            started = (data['started'] as Timestamp).toDate();
            lines = List<Fields>.from(data['lines']);
            final source = lines.map((line) => line['text']).join('\n');
            if (note.text != source) note.text = source;
          }
          setState(() {
            ready = true;
            pending = doc.metadata.hasPendingWrites;
          });
        }, onError: (Object e) => showProblem(e));
  }

  void showProblem(Object error) {
    if (mounted) {
      setState(() => problem = 'Could not save or load this note: $error');
    }
  }

  @override
  void dispose() {
    subscription.cancel();
    note.dispose();
    super.dispose();
  }

  Fields get draft => {
    'id': sessionId,
    'started': Timestamp.fromDate(started),
    'lines': lines,
  };

  void change(String source) {
    lines = reviseLines(lines, source, () => widget.store.sessions.doc().id);
    setState(() {
      editing = true;
      problem = null;
    });
    unawaited(
      widget.store.draft
          .set(draft, SetOptions(merge: true))
          .catchError(showProblem),
    );
  }

  void finish() {
    final batch = FirebaseFirestore.instance.batch();
    batch.set(widget.store.sessions.doc(sessionId), {
      ...draft,
      'source': 'Workout note',
      'date': Timestamp.now(),
      'original': note.text,
    });
    batch.delete(widget.store.draft);
    final previous = note.text;
    final previousId = sessionId;
    final previousStart = started;
    final previousLines = lines;
    unawaited(
      batch.commit().catchError((Object e) {
        if (!mounted) return;
        if (note.text.isEmpty) {
          note.text = previous;
          sessionId = previousId;
          started = previousStart;
          lines = previousLines;
        }
        showProblem(e);
      }),
    );
    setState(() {
      editing = true;
      note.clear();
      lines = [];
      started = DateTime.now();
      sessionId = widget.store.sessions.doc().id;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Workout finished')));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (problem != null) Text(problem!),
        if (!ready) const LinearProgressIndicator(),
        TextField(
          controller: note,
          enabled: ready,
          minLines: 5,
          maxLines: null,
          onChanged: change,
          decoration: const InputDecoration(
            labelText: 'Workout note',
            hintText: 'One line per finished exercise',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        if (pending) const Text('Saved on this device · waiting to sync'),
        FilledButton(
          onPressed: ready && note.text.trim().isNotEmpty ? finish : null,
          child: const Text('Finish'),
        ),
      ],
    );
  }
}
