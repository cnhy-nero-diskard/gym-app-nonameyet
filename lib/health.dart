import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'interpretation.dart';
import 'journal_store.dart';
import 'connection/services.dart';

String connectedId(String origin, String sourceId) =>
    'health_${base64Url.encode(utf8.encode(jsonEncode([origin, sourceId]))).replaceAll('=', '')}';

class ConnectedWorkouts extends ChangeNotifier {
  ConnectedWorkouts(this.store);
  final JournalStore store;
  static const channel = MethodChannel('fitness_journal/health');
  bool enabled = false,
      available = false,
      exercise = false,
      heart = false,
      working = false,
      closed = false;
  int generation = 0;
  String? message;

  Future<T?> invoke<T>(String method, [Json extra = const {}]) =>
      channel.invokeMethod<T>(method, {'owner': store.owner.id, ...extra});
  void changed() {
    if (!closed) notifyListeners();
  }

  @override
  void dispose() {
    closed = true;
    generation++;
    super.dispose();
  }

  Future<void> status() async {
    try {
      final s = await invoke<Map>('status') ?? {};
      if (closed) return;
      available = s['available'] == true;
      enabled = s['enabled'] == true;
      exercise = s['exercise'] == true;
      heart = s['heart'] == true;
    } on PlatformException catch (e) {
      message = e.message;
      available = false;
    }
    changed();
  }

  Future<void> toggle(bool value) async {
    generation++;
    if (!value) {
      enabled = false;
      changed();
    }
    try {
      if (value) {
        await invoke('requestExercise');
        await status();
        if (closed || !exercise) {
          message = 'Exercise access unavailable. Manual logging is available.';
          changed();
          return;
        }
      }
      await invoke('enable', {'value': value});
      await status();
      if (value && !closed) await refresh();
    } on PlatformException catch (e) {
      message = e.message;
      changed();
    }
  }

  Future<void> allowHeart() async {
    try {
      await invoke('requestHeart');
      await status();
      await refresh();
    } on PlatformException catch (e) {
      message = e.message;
      changed();
    }
  }

  Future<void> refresh() async {
    if (working || closed) return;
    final version = generation;
    working = true;
    changed();
    try {
      await status();
      if (!enabled ||
          !exercise ||
          !available ||
          version != generation ||
          closed) {
        return;
      }
      final rows = await invoke<List>('read') ?? [];
      for (final raw in rows) {
        if (version != generation || closed || !enabled) return;
        await save(Map<String, dynamic>.from(raw as Map), version);
      }
      if (!closed && version == generation) {
        message = 'Refreshed ${rows.length} connected workouts.';
      }
    } catch (e) {
      if (!closed) {
        message = 'Refresh unavailable. Manual logging is available. $e';
      }
    } finally {
      working = false;
      changed();
    }
  }

  Future<void> save(Json row, int version) async {
    final ref = store.sessions.doc(connectedId(row['origin'], row['sourceId']));
    final samples = List<Map>.from(row['samples'] ?? []);
    await services.firestore.runTransaction((t) async {
      final current = (await t.get(ref)).data() ?? {};
      if (current['removed'] == true ||
          closed ||
          version != generation ||
          !enabled) {
        return;
      }
      final data = <String, dynamic>{
        'kind': 'connected',
        'source': 'Health Connect',
        'origin': row['origin'],
        'sourceId': row['sourceId'],
        'date': Timestamp.fromMillisecondsSinceEpoch(row['start']),
        'end': Timestamp.fromMillisecondsSinceEpoch(row['end']),
        'exerciseType': row['type'],
        'sourceTitle': row['title'],
        'activity': row['activity'],
        'durationSeconds': ((row['end'] - row['start']) / 1000).round(),
      };
      data['label'] = current['editedLabel'] ?? row['title'] ?? row['activity'];
      if (row['heartPermitted'] == true) {
        const size = 2500;
        final count = (samples.length / size).ceil();
        final old = current['chunks'] as int? ?? 0;
        for (var i = 0; i < count; i++) {
          t.set(ref.collection('pulse').doc('$i'), {
            'samples': samples.sublist(
              i * size,
              ((i + 1) * size).clamp(0, samples.length),
            ),
          });
        }
        for (var i = count; i < old; i++) {
          t.delete(ref.collection('pulse').doc('$i'));
        }
        data['chunks'] = count;
        data['sampleCount'] = samples.length;
        if (samples.isNotEmpty) {
          final bpm = samples.map((s) => s['bpm'] as int);
          data['heartSummary'] =
              '${bpm.reduce((a, b) => a < b ? a : b)}–${bpm.reduce((a, b) => a > b ? a : b)} BPM';
        } else {
          data['heartSummary'] = null;
        }
      }
      t.set(ref, data, SetOptions(merge: true));
    });
  }
}

Future<void> removeConnected(JournalStore store, String id) async {
  final ref = store.sessions.doc(id);
  await services.firestore.runTransaction((t) async {
    final data = (await t.get(ref)).data();
    if (data == null) return;
    for (var i = 0; i < (data['chunks'] as int? ?? 0); i++) {
      t.delete(ref.collection('pulse').doc('$i'));
    }
    t.set(ref, {
      'kind': 'connected',
      'removed': true,
      'origin': data['origin'],
      'sourceId': data['sourceId'],
    });
  });
}

class HealthSettings extends StatelessWidget {
  const HealthSettings({super.key, required this.connection});
  final ConnectedWorkouts connection;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connected workouts')),
    body: ListenableBuilder(
      listenable: connection,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Import completed Health Connect workouts into your private Firebase-backed history.',
          ),
          SwitchListTile(
            title: const Text('Import connected workouts'),
            value: connection.enabled,
            onChanged: connection.available || connection.enabled
                ? connection.toggle
                : null,
          ),
          if (!connection.available)
            const Text(
              'Health Connect unavailable. You can still log activities in Today.',
            ),
          if (connection.available && !connection.exercise)
            const Text('Exercise read access has not been granted.'),
          if (connection.enabled) ...[
            if (!connection.heart)
              TextButton(
                onPressed: connection.allowHeart,
                child: const Text('Allow optional heart-rate reads'),
              )
            else
              const Text('Heart-rate access enabled'),
            FilledButton(
              onPressed: connection.working ? null : connection.refresh,
              child: const Text('Refresh workouts'),
            ),
          ],
          if (connection.working) const LinearProgressIndicator(),
          if (connection.message != null) Text(connection.message!),
        ],
      ),
    ),
  );
}
