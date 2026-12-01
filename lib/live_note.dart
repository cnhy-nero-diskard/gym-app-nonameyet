import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'journal_store.dart';
import 'rest_timer.dart';
import 'training_context.dart';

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
  List<Fields> observations = [];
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
            observations = List<Fields>.from(data['observations'] ?? []);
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
    'observations': observations,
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

  Future<void> addContext() async {
    final item = await showDialog<Fields>(
      context: context,
      builder: (_) => ObservationForm(lines: lines),
    );
    if (!mounted || item == null) return;
    observations = [...observations, item];
    change(note.text);
  }

  void finish() {
    final activities = manualActivities(note.text);
    final standalone =
        activities.length == 1 &&
        lines.where((l) => l['text'].toString().trim().isNotEmpty).length == 1;
    unawaited(
      RestTimer.clear(widget.store.owner.id, sessionId).catchError(showProblem),
    );
    final batch = FirebaseFirestore.instance.batch();
    batch.set(widget.store.sessions.doc(sessionId), {
      ...draft,
      'source': standalone ? 'Manual activity' : 'Workout note',
      'kind': standalone ? 'activity' : 'workout',
      'activities': activities,
      'date': Timestamp.now(),
      'original': note.text,
    });
    batch.delete(widget.store.draft);
    final previous = note.text;
    final previousId = sessionId;
    final previousStart = started;
    final previousLines = lines;
    final previousObservations = observations;
    unawaited(
      batch.commit().catchError((Object e) {
        if (!mounted) return;
        if (note.text.isEmpty) {
          note.text = previous;
          sessionId = previousId;
          started = previousStart;
          lines = previousLines;
          observations = previousObservations;
        }
        showProblem(e);
      }),
    );
    setState(() {
      editing = true;
      note.clear();
      lines = [];
      observations = [];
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
        if (ready)
          RestTimer(
            key: ValueKey(sessionId),
            owner: widget.store.owner.id,
            session: sessionId,
            onStart: () => change(note.text),
          ),
        for (final observation in observations)
          Text(observationText(observation)),
        TextButton(
          onPressed: ready ? addContext : null,
          child: const Text('Add training context'),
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
