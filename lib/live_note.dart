import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'updates/settings.dart';

import 'package:material_ui/material_ui.dart';

import 'finish_confirmation.dart';
import 'journal_store.dart';
import 'interpretation.dart';
import 'review.dart';
import 'model.dart';
import 'guidance.dart';
import 'routine.dart';
import 'swap.dart';
import 'plan_panel.dart';
import 'rest_timer.dart';
import 'training_context.dart';
import 'connection/generation.dart';

class LiveNote extends StatefulWidget {
  const LiveNote({super.key, required this.store});
  final JournalStore store;

  @override
  State<LiveNote> createState() => _LiveNoteState();
}

class _LiveNoteState extends State<LiveNote> with WidgetsBindingObserver {
  final note = TextEditingController();
  late final StreamSubscription<DocumentSnapshot<Fields>> subscription;
  late String sessionId;
  DateTime started = DateTime.now();
  List<Fields> lines = [];
  List<Fields> observations = [];
  Map<String, Json> annotations = {};
  Json rules = defaultRules;
  List<Json> equipment = [];
  List<Json> items = [];
  String? activeId;
  List<String> busy = [];
  Json? get active => items.where((i) => i['id'] == activeId).firstOrNull;
  late final StreamSubscription<DocumentSnapshot<Fields>> gymSubscription;
  late final historyStream = widget.store.sessions.snapshots();
  void updateItem(Json item) {
    items = [
      for (final row in items)
        if (row['id'] == item['id']) item else row,
    ];
    savePlan();
  }

  void startRest() {
    final current = active;
    if (current == null || current['targets'] == null) {
      savePlan();
      return;
    }
    final cursor = current['cursor'] as int? ?? 0;
    updateItem({
      ...current,
      'cursor': (cursor + 1).clamp(0, (current['targets'] as List).length),
      'hardProposal': false,
    });
  }

  void savePlan() {
    editing = true;
    setState(() {});
    unawaited(
      writer
          .set(widget.store.draft, draft, SetOptions(merge: true))
          .catchError(showProblem),
    );
  }

  Writer get writer => widget.store.writer;

  /// Closes when disconnect begins: nothing started under it writes after.
  Generation get generation => widget.store.generation;

  Future<void> chooseRoutine() async {
    final chosen = await Navigator.push<List<Json>>(
      context,
      MaterialPageRoute(
        builder: (_) => RoutineEditor(store: widget.store, gym: equipment),
      ),
    );
    if (!mounted || chosen == null || chosen.isEmpty) return;
    items = chosen;
    activeId = chosen.first['id'];
    busy = [];
    savePlan();
  }

  Timer? debounce;
  late final StreamSubscription<QuerySnapshot<Fields>> pendingSubscription;

  /// Finishes a saved session's pending interpretations once per generation.
  Future<void> finishPreviews(QueryDocumentSnapshot<Fields> doc) async {
    final owner = generation;
    final claim = 'finished/${doc.id}';
    if (!owner.claim(claim)) return;
    final data = doc.data();
    final entries = readAnnotations(data['annotations']);
    try {
      for (final line in List<Fields>.from(data['lines'] ?? [])) {
        final entry = entries[line['id']];
        if (!mounted || !owner.isOpen) return;
        if (entry == null || !['pending', 'retry'].contains(entry['state'])) {
          continue;
        }
        Json result;
        try {
          result = await contextualize(
            line,
            entry,
            Map<String, dynamic>.from(data['interpretationRules'] ?? rules),
            equipment,
          );
        } catch (_) {
          result = {...entry, 'state': 'retry'};
        }
        // A result from a closed generation is dropped; the line stays
        // pending and the next generation retries it.
        if (!mounted || !owner.isOpen) return;
        await updateFinishedAnnotation(
          writer,
          doc.reference,
          line['id'],
          entry,
          result,
        );
      }
      if (mounted) {
        await writer.update(doc.reference, {'awaitingModel': false});
      }
    } on GenerationClosed {
      return;
    } catch (e) {
      if (mounted) showProblem(e);
    } finally {
      owner.unclaim(claim);
    }
  }

  void schedulePreview() {
    debounce?.cancel();
    final owner = generation;
    if (!owner.isOpen) return;
    debounce = Timer(const Duration(milliseconds: 800), () async {
      for (final line in [...lines]) {
        if (!mounted || !owner.isOpen) return;
        if (annotations[line['id']]?['state'] == 'pending') await preview(line);
      }
    });
  }

  Future<void> preview(Json line) async {
    final id = line['id'] as String;
    final entry = annotations[id];
    if (entry == null) return;
    final owner = generation;
    final session = sessionId;
    final key = 'draft/$session/$id/${line['revision']}';
    if (!owner.claim(key)) return;
    Json result;
    try {
      result = await contextualize(line, entry, rules, equipment);
    } catch (_) {
      result = {...entry, 'state': 'retry'};
    } finally {
      owner.unclaim(key);
    }
    // Dropped after disconnect began: the annotation stays pending for retry.
    if (!mounted || !owner.isOpen) return;
    if (sessionId != session) return;
    if (!acceptsModel(annotations[id], entry)) return;
    setState(() => annotations[id] = result);
    unawaited(
      writer
          .update(widget.store.draft, {'annotations.$id': result})
          .catchError(showProblem),
    );
  }

  late final StreamSubscription<DocumentSnapshot<Fields>> rulesSubscription;
  DocumentReference<Fields> get rulesRef =>
      widget.store.owner.collection('settings').doc('rules');
  bool ready = false;
  bool editing = false;
  bool pending = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    sessionId = widget.store.sessions.doc().id;
    pendingSubscription = widget.store.sessions
        .where('awaitingModel', isEqualTo: true)
        .snapshots(includeMetadataChanges: true)
        .listen((snapshot) {
          if (snapshot.metadata.isFromCache || !mounted) return;
          if (!generation.isOpen) return;
          for (final doc in snapshot.docs) {
            if (!doc.metadata.hasPendingWrites) unawaited(finishPreviews(doc));
          }
        }, onError: showProblem);
    gymSubscription = widget.store.owner
        .collection('settings')
        .doc('gym')
        .snapshots()
        .listen((s) {
          if (mounted) {
            setState(
              () => equipment = List<Json>.from(s.data()?['stations'] ?? []),
            );
          }
        }, onError: showProblem);
    rulesSubscription = rulesRef.snapshots().listen((s) {
      if (mounted) setState(() => rules = {...defaultRules, ...?s.data()});
    }, onError: showProblem);
    subscription = widget.store.draft
        .snapshots(includeMetadataChanges: true)
        .listen((doc) {
          if (!mounted) return;
          final data = doc.data();
          if (!editing && data != null) {
            final restoredSession = data['id'] as String;
            if (sessionId != restoredSession) {
              sessionId = restoredSession;
              restStatus = RestStatus.unknown;
            }
            items = List<Json>.from(data['items'] ?? []);
            activeId = data['activeId'];
            busy = List<String>.from(data['busy'] ?? []);
            started = (data['started'] as Timestamp).toDate();
            lines = List<Fields>.from(data['lines']);
            observations = List<Fields>.from(data['observations'] ?? []);
            annotations = annotateLines(
              lines,
              rules,
              readAnnotations(data['annotations']),
            );
            if (annotations.values.any((v) => v['state'] == 'pending')) {
              schedulePreview();
            }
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
    if (error is GenerationClosed) return;
    if (mounted) {
      setState(() => problem = 'Could not save or load this note: $error');
    }
  }

  UpdateState? updates;
  bool get logging =>
      !ready ||
      pending ||
      problem != null ||
      note.text.trim().isNotEmpty ||
      items.isNotEmpty ||
      observations.isNotEmpty ||
      restBlocksUpdates(restStatus) ||
      saving;

  RestStatus restStatus = RestStatus.unknown;
  bool saving = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    updates = UpdateHost.of(context);
    updates?.workout = () => logging;
  }

  @override
  void dispose() {
    updates?.workout = null;
    debounce?.cancel();
    pendingSubscription.cancel();
    gymSubscription.cancel();
    rulesSubscription.cancel();
    subscription.cancel();
    note.dispose();
    super.dispose();
  }

  Fields get draft => {
    'id': sessionId,
    'items': items,
    'activeId': activeId,
    'busy': busy,
    'started': Timestamp.fromDate(started),
    'lines': lines,
    'observations': observations,
  };

  Future<void> configureRules() async {
    final next = await editRules(context, rules);
    if (next == null || !mounted) return;
    setState(() => rules = next);
    unawaited(writer.set(rulesRef, next).catchError(showProblem));
  }

  Future<void> correct(String id) async {
    final current = annotations[id]!;
    final next = await correctAnnotation(context, current['annotation']);
    if (!mounted ||
        next == null ||
        annotations[id]?['revision'] != current['revision']) {
      return;
    }
    final value = {
      ...current,
      'state': 'reviewed',
      'annotation': next['annotation'],
    };
    setState(() => annotations[id] = value);
    unawaited(
      writer
          .update(widget.store.draft, {'annotations.$id': value})
          .catchError(showProblem),
    );
    final alias = next['alias'] as String?;
    if (alias != null && alias.trim().isNotEmpty) {
      final updated = {
        ...rules,
        'revision': (rules['revision'] ?? 0) + 1,
        'aliases': {
          ...rules['aliases'],
          alias.toLowerCase(): next['annotation']['exercise']['value'],
        },
      };
      unawaited(writer.set(rulesRef, updated).catchError(showProblem));
    }
  }

  void change(String source) {
    lines = reviseLines(lines, source, () => widget.store.sessions.doc().id);
    final old = annotations;
    annotations = annotateLines(
      lines,
      rules,
      annotations,
      equipment: equipment,
    );
    attachChosenSetup(
      Map.fromEntries(
        annotations.entries.where((e) => !identical(old[e.key], e.value)),
      ),
      active,
    );
    schedulePreview();
    setState(() {
      editing = true;
      problem = null;
    });
    unawaited(
      writer
          .set(widget.store.draft, {
            ...draft,
            'annotations': annotations,
          }, SetOptions(mergeFields: [...draft.keys, 'annotations']))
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

  bool confirming = false;
  Route<bool>? finishConfirmationRoute;

  Future<void> confirmFinish() async {
    if (confirming) return;
    setState(() => confirming = true);
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<bool>(
      context: context,
      builder: (_) => const FinishConfirmation(),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    );
    finishConfirmationRoute = route;
    WidgetsBinding.instance.addObserver(this);
    try {
      final confirmed = await navigator.push(route);
      if (mounted && confirmed == true && note.text.trim().isNotEmpty) {
        finish();
      }
    } finally {
      WidgetsBinding.instance.removeObserver(this);
      if (identical(finishConfirmationRoute, route)) {
        finishConfirmationRoute = null;
      }
      if (mounted) setState(() => confirming = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden &&
        state != AppLifecycleState.paused) {
      return;
    }
    final route = finishConfirmationRoute;
    final navigator = route?.navigator;
    if (route != null && route.isActive && navigator != null) {
      navigator.removeRoute(route, false);
    }
  }

  void finish() {
    FocusManager.instance.primaryFocus?.unfocus();
    final activities = manualActivities(
      note.text,
      usualWarmup: rules['warmupMinutes'],
    );
    final standalone =
        activities.length == 1 &&
        lines.where((l) => l['text'].toString().trim().isNotEmpty).length == 1;
    unawaited(
      RestTimer.clear(widget.store.localKey, sessionId).catchError(showProblem),
    );
    final finished = <String, dynamic>{
      ...draft,
      'annotations': annotations,
      'awaitingModel': annotations.values.any(
        (a) => ['pending', 'retry'].contains(a['state']),
      ),
      'interpretationRules': rules,
      'source': standalone ? 'Manual activity' : 'Workout note',
      'kind': standalone ? 'activity' : 'workout',
      'activities': activities,
      'date': Timestamp.now(),
      'original': note.text,
    };
    saving = true;
    restStatus = RestStatus.unknown;
    final finishedRef = widget.store.sessions.doc(sessionId);
    final previous = note.text;
    final previousId = sessionId;
    final previousStart = started;
    final previousLines = lines;
    final previousObservations = observations;
    final previousAnnotations = annotations;
    final previousItems = items, previousBusy = busy, previousActive = activeId;
    unawaited(
      writer
          .commit(
            (batch) => batch
              ..set(finishedRef, finished)
              ..delete(widget.store.draft),
          )
          .whenComplete(() {
            if (mounted) setState(() => saving = false);
          })
          .catchError((Object e) {
            if (!mounted) return;
            if (note.text.isEmpty) {
              note.text = previous;
              sessionId = previousId;
              started = previousStart;
              lines = previousLines;
              observations = previousObservations;
              annotations = previousAnnotations;
              items = previousItems;
              busy = previousBusy;
              activeId = previousActive;
            }
            showProblem(e);
          }),
    );
    setState(() {
      editing = true;
      note.clear();
      lines = [];
      observations = [];
      annotations = {};
      items = [];
      activeId = null;
      busy = [];
      started = DateTime.now();
      sessionId = widget.store.sessions.doc().id;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Workout finished')));
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) updates?.refresh();
    });
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (ready)
          TextButton.icon(
            onPressed: chooseRoutine,
            icon: const Icon(Icons.list_alt),
            label: Text(items.isEmpty ? 'Choose routine' : 'Change routine'),
          ),
        if (items.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            children: [
              for (final item in items)
                ChoiceChip(
                  label: Text(
                    "${remainingItems(items, annotations).contains(item) ? '' : '✓ '}${item['exercise']}",
                  ),
                  selected: item['id'] == activeId,
                  onSelected: (_) {
                    activeId = item['id'];
                    savePlan();
                  },
                ),
            ],
          ),
          if (suggestNext(
                remainingItems(items, annotations),
                active?['station'] ?? '',
                busy,
              )
              case final Json next)
            TextButton(
              onPressed: () {
                activeId = next['id'];
                savePlan();
              },
              child: Text("Next · ${next['exercise']}"),
            ),
        ],
        if (active case final Json item)
          TextButton(
            onPressed: () async {
              final result = await chooseSwap(context, item, equipment, busy, (
                value,
              ) {
                busy = value;
                savePlan();
              });
              if (result == null || !mounted) return;
              items = [
                for (final row in items)
                  if (row['id'] == item['id']) result else row,
              ];
              savePlan();
            },
            child: const Text('Swap exercise'),
          ),
        if (active case final Json current)
          StreamBuilder(
            stream: historyStream,
            builder: (context, snapshot) => PlanPanel(
              key: ValueKey(current['id']),
              item: current,
              gym: equipment,
              store: widget.store,
              records: [
                for (final d in snapshot.data?.docs ?? [])
                  {...d.data(), 'id': d.id},
              ],
              onChange: updateItem,
            ),
          ),
        if (ready)
          RestTimer(
            key: ValueKey(sessionId),
            owner: widget.store.localKey,
            session: sessionId,
            onStart: startRest,
            onStatus: (value) {
              restStatus = value;
              updates?.refresh();
            },
          ),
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
        for (final observation in observations)
          Text(observationText(observation)),
        TextButton(
          onPressed: ready ? addContext : null,
          child: const Text('Add training context'),
        ),
        for (final entry in annotations.entries) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              entry.value['annotation']['exercise']['value'] ??
                  'Unresolved exercise',
            ),
            subtitle: Text(
              [
                setSummary(entry.value['annotation']),
                ...entry.value['annotation']['review'],
                entry.value['annotation']['comment'],
                previewText(entry.value['annotation']),
                if (entry.value['state'] == 'pending') 'Interpretation pending',
                if (entry.value['state'] == 'reviewed') 'Reviewed',
              ].whereType<String>().where((s) => s.isNotEmpty).join('\n'),
            ),
            trailing: IconButton(
              tooltip: 'Correct interpretation',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => correct(entry.key),
            ),
          ),
          if (entry.value['state'] == 'retry')
            TextButton(
              onPressed: () =>
                  preview(lines.firstWhere((l) => l['id'] == entry.key)),
              child: const Text('Retry interpretation'),
            ),
        ],
        TextButton(
          onPressed: configureRules,
          child: const Text('Personal shorthand'),
        ),
        if (pending) const Text('Saved on this device · waiting to sync'),
        FilledButton(
          onPressed: ready && !confirming && note.text.trim().isNotEmpty
              ? confirmFinish
              : null,
          child: const Text('Finish'),
        ),
      ],
    );
  }
}
