import 'package:cloud_firestore/cloud_firestore.dart';

import 'guidance.dart';
import 'interpretation.dart';

double kilograms(num load, String unit) =>
    unit == 'lb' ? load * 0.45359237 : load.toDouble();
String nice(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
String targetsText(List sets) => sets
    .map((s) => "${nice(s['weight'])} ${s['unit']} × ${s['reps']}")
    .join('  ·  ');

List<Json> comparableResults(List<Json> records, Json item) {
  if (normalized(item['station']).isEmpty) return [];
  final rows = <Json>[];
  String stationKey(dynamic v) =>
      normalized(v).replaceFirst(RegExp(r'^cable (?=tower )'), '');
  for (final doc in records) {
    if (doc['date'] is! Timestamp || doc['removed'] == true) continue;
    for (final entry in readAnnotations(doc['annotations']).entries) {
      final a = entry.value['annotation'] as Json;
      if (!same(a['exercise']['value'], item['exercise']) ||
          stationKey(a['station']['value']) != stationKey(item['station']) ||
          !same(a['attachment']['value'], item['attachment'])) {
        continue;
      }
      if (a['exercise']['origin'] == 'inferred' ||
          ![
            'explicit',
            'session',
            'selected',
            'confirmed',
          ].contains(a['station']['origin']) ||
          a['attachment']['origin'] == 'inferred' ||
          (a['review'] as List).isNotEmpty) {
        continue;
      }
      final sets = <Json>[];
      for (final s in a['sets']) {
        if (s['weight']['value'] is! num ||
            s['reps']['value'] is! int ||
            !['kg', 'lb'].contains(s['unit']['value']) ||
            [
              'weight',
              'unit',
              'reps',
            ].any((f) => s[f]['origin'] == 'inferred')) {
          break;
        }
        sets.add({
          'weight': s['weight']['value'],
          'unit': s['unit']['value'],
          'reps': s['reps']['value'],
        });
      }
      if (sets.isEmpty || sets.length != a['sets'].length) continue;
      final obs = (doc['observations'] as List? ?? []).where(
        (o) =>
            o['lineId'] == null ||
            o['lineId'] == '' ||
            o['lineId'] == entry.key,
      );
      final recovery = records
          .where((d) => d['kind'] == 'recovery' && d['parent'] == doc['id'])
          .map((d) => d['original']);
      final context = [
        a['comment'],
        a['context']?['effort'],
        for (final o in obs) ...[o['effort'], o['note']],
        ...recovery,
      ].whereType<String>().where((v) => v.isNotEmpty).join(' · ');
      rows.add({
        'session': doc['id'],
        'date': doc['date'],
        'sets': sets,
        'context': context,
        'exercise': a['exercise']['value'],
        'station': a['station']['value'],
        'attachment': a['attachment']['value'],
      });
    }
  }
  rows.sort((a, b) => (b['date'] as Timestamp).compareTo(a['date']));
  return rows;
}

Json progression(List<Json> history, Json? station) {
  if (history.isEmpty) {
    return {
      'targets': <Json>[],
      'reason': 'No dated, resolved sets for this setup.',
    };
  }
  final last = history.first;
  final past = List<Json>.from(last['sets']);
  final targets = [for (final s in past) Map<String, dynamic>.from(s)];
  final context = normalized(last['context']);
  final room = RegExp(r'\b(easy|comfortable|room left|reps? in reserve)\b')
      .hasMatch(context);
  final caution = RegExp(
    r'\b(hard|pain\w*|sore\w*|ache\w*|failed|not easy|no room)\b',
  ).hasMatch(context);
  if (!room || caution) {
    return {
      'targets': targets,
      'reason': caution
          ? 'Repeat the last sets given the recorded effort or recovery.'
          : 'Repeat the last sets until effort supports an increase.',
    };
  }
  final step = station?['increment'];
  final loadReady =
      step is num &&
      step > 0 &&
      history.length >= 2 &&
      past.every((s) => s['reps'] >= 12) &&
      (history[1]['sets'] as List).every((s) => s['reps'] >= 12);
  if (loadReady) {
    final s = targets.first;
    final incrementKg = kilograms(step, station!['unit']);
    s['weight'] =
        s['weight'] +
        (s['unit'] == 'lb' ? incrementKg / 0.45359237 : incrementKg);
    return {
      'targets': targets,
      'increase': true,
      'reason': 'The last two sessions reached 12 reps per set and the latest felt manageable. Try one machine increment on set 1.',
    };
  }
  targets.last['reps'] += 1;
  return {
    'targets': targets,
    'increase': true,
    'reason': 'The last comparable session had room left. Try one more rep on the final set.',
  };
}

List<Json>? easeRemaining(List<Json> targets, int index) {
  if (index < 0 || index >= targets.length || targets[index]['reps'] <= 1) {
    return null;
  }
  return [
    for (final (i, s) in targets.indexed)
      if (i == index) {...s, 'reps': s['reps'] - 1} else {...s},
  ];
}

List<String> repChanges(List current, List earlier) {
  final out = <String>[];
  final oldByLoad = <int, List<int>>{};
  int key(dynamic s) => (kilograms(s['weight'], s['unit']) * 1000).round();
  for (final s in earlier) {
    oldByLoad.putIfAbsent(key(s), () => []).add(s['reps']);
  }
  for (final (i, s) in current.indexed) {
    final baseline = oldByLoad[key(s)];
    if (baseline == null || baseline.isEmpty) continue;
    final delta = (s['reps'] as int) - baseline.removeAt(0);
    if (delta != 0) {
      out.add(
        "Set ${i + 1} · ${delta > 0 ? '+' : ''}$delta reps at ${nice(s['weight'])} ${s['unit']}",
      );
    }
  }
  return out;
}
