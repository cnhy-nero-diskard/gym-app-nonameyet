import 'interpretation.dart';

String normalized(dynamic value) =>
    (value ?? '').toString().trim().toLowerCase();
bool same(dynamic a, dynamic b) => normalized(a) == normalized(b);

List<Json> routineRows(String source, List<Json> gym, String Function() newId) {
  final rows = <Json>[];
  for (final raw in source.split('\n')) {
    final line = raw
        .replaceFirst(RegExp(r'^\s*(?:[-*•]|\d+[.)])\s*'), '')
        .trim();
    if (line.isEmpty) continue;
    final parts = line.split('@');
    final name = parts.first.trim();
    final setup = parts
        .skip(1)
        .join('@')
        .split('/')
        .map((s) => s.trim())
        .toList();
    final matches = gym
        .where(
          (s) => setup.first.isNotEmpty
              ? [s['name'], ...s['aliases']].any((v) => same(v, setup.first))
              : (s['moves'] as List).any((m) => same(m['exercise'], name)),
        )
        .toList();
    final station = matches.length == 1 ? matches.single : null;
    rows.add({
      'id': newId(),
      'exercise': name,
      'station': station?['name'] ?? setup.first,
      'attachment': setup.length > 1 ? setup[1] : '',
      'movement': station == null
          ? ''
          : (station['moves'] as List)
                    .where((m) => same(m['exercise'], name))
                    .firstOrNull?['movement'] ??
                '',
    });
  }
  return rows;
}

List<Json> remainingItems(List<Json> items, Map<String, Json> annotations) {
  final performed = annotations.entries
      .where((e) => (e.value['annotation']['sets'] as List).isNotEmpty)
      .toList();
  final left = <Json>[];
  for (final item in items) {
    final match = performed.indexWhere((e) {
      final a = e.value['annotation'];
      return same(a['exercise']['value'], item['exercise']) &&
          (normalized(item['station']).isEmpty ||
              same(a['station']['value'], item['station'])) &&
          (normalized(item['attachment']).isEmpty ||
              same(a['attachment']['value'], item['attachment']));
    });
    if (match < 0) {
      left.add(item);
    } else {
      performed.removeAt(match);
    }
  }
  return left;
}

Json? suggestNext(List<Json> left, String station, List busy) {
  final open = left.where((r) => !busy.contains(r['station']));
  return open.where((i) => same(i['station'], station)).firstOrNull ??
      open.firstOrNull;
}

void attachChosenSetup(Map<String, Json> annotations, Json? item) {
  if (item == null) return;
  for (final entry in annotations.values) {
    final a = entry['annotation'];
    if (entry['state'] == 'reviewed' ||
        !same(a['exercise']['value'], item['exercise'])) {
      continue;
    }
    for (final field in ['station', 'attachment']) {
      if (a[field]['value'] == null && normalized(item[field]).isNotEmpty) {
        a[field] = Fact(
          item[field],
          'selected',
          'Selected routine setup',
        ).toJson();
      }
    }
  }
}

List<Json> swapOptions(Json item, List<Json> gym, List<String> busy) {
  final options = <Json>[];
  for (final s in gym) {
    if (busy.contains(s['name']) || same(s['name'], item['station'])) continue;
    for (final move in s['moves']) {
      if (normalized(item['movement']).isNotEmpty &&
          normalized(move['movement']).isNotEmpty &&
          !same(item['movement'], move['movement'])) {
        continue;
      }
      options.add({
        'id': '${s['id']}/${options.length}',
        'exercise': move['exercise'],
        'station': s['name'],
        'movement': move['movement'],
      });
    }
  }
  return options;
}

Json? applySwap(
  Json item,
  String? selected,
  List<Json> available,
  List<String> busy,
) {
  final allowed = available
      .where((s) => s['id'] == selected && !busy.contains(s['station']))
      .firstOrNull;
  if (allowed == null) return null;
  return {
    'id': item['id'],
    'exercise': allowed['exercise'],
    'station': allowed['station'],
    'movement': allowed['movement'],
    'attachment': '',
    'replaces': item['exercise'],
  };
}
