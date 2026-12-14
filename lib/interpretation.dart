typedef Json = Map<String, dynamic>;

class Fact<T> {
  const Fact(this.value, this.origin, this.source);
  final T? value;
  final String origin;
  final String source;
  Json toJson() => {'value': value, 'origin': origin, 'source': source};
}

class RecordedSet {
  const RecordedSet(this.weight, this.unit, this.reps);
  final Fact<num> weight;
  final Fact<String> unit;
  final Fact<int> reps;
  Json toJson() => {
    'weight': weight.toJson(),
    'unit': unit.toJson(),
    'reps': reps.toJson(),
  };
}

class Annotation {
  const Annotation({
    required this.exercise,
    required this.station,
    required this.attachment,
    required this.setCount,
    required this.sets,
    required this.comment,
    required this.review,
    required this.ruleRevision,
  });
  final Fact<String> exercise, station, attachment;
  final Fact<int> setCount;
  final List<RecordedSet> sets;
  final String comment;
  final List<String> review;
  final int ruleRevision;
  Json toJson() => {
    'exercise': exercise.toJson(),
    'station': station.toJson(),
    'attachment': attachment.toJson(),
    'setCount': setCount.toJson(),
    'sets': sets.map((s) => s.toJson()).toList(),
    'comment': comment,
    'review': review,
    'ruleRevision': ruleRevision,
  };
}

const defaultRules = <String, dynamic>{
  'sets': 3,
  'warmupMinutes': 20,
  'revision': 0,
  'aliases': <String, String>{},
};
final towerPattern = RegExp(
  r'\b(?:cable\s+)?tower\s+[a-z0-9]+\b',
  caseSensitive: false,
);
final _sequence = RegExp(
  r'(?<![a-z\d.])l?\d+(?:\.\d+)?(?:\s*(?:kgs?|lbs?|reps?|rps))?(?:\s*[x×]\s*\d+(?:\.\d+)?(?:\s*(?:kgs?|lbs?|reps?|rps))?)*',
  caseSensitive: false,
);
final _number = RegExp(r'\d+(?:\.\d+)?');
final _unit = RegExp(r'kg|lb', caseSensitive: false);
final _reps = RegExp(r'rps|reps?', caseSensitive: false);
final _count = RegExp(r'\b(\d+)\s*sets?\b', caseSensitive: false);
String? towerHeading(String text) {
  final m = towerPattern.firstMatch(text.trim());
  if (m == null ||
      text.trim().replaceAll(RegExp(r'[:.]$'), '').toLowerCase() !=
          m[0]!.toLowerCase()) {
    return null;
  }
  return m[0];
}

class _Values {
  _Values(this.token, this.origin)
    : numbers = _number.allMatches(token).map((m) => num.parse(m[0]!)).toList();
  final String token, origin;
  final List<num> numbers;
  num? at(int i) => numbers.length == 1
      ? numbers.first
      : i < numbers.length
      ? numbers[i]
      : null;
}

Annotation interpret(
  String source, {
  Json rules = defaultRules,
  String? sessionTower,
  List<Json> equipment = const [],
}) {
  final activity = manualActivities(
    source,
    usualWarmup: rules['warmupMinutes'],
  );
  if (activity.isNotEmpty &&
      !RegExp(r'\b(?:kg|lb)|rps', caseSensitive: false).hasMatch(source)) {
    final labels = activity.map((a) => a['label']).join(' / ');
    final summary = activity
        .map(
          (a) =>
              "${a['label']} · ${a['minutes'] ?? '?'} min (${a['durationOrigin']})",
        )
        .join(', ');
    return Annotation(
      exercise: Fact(labels, 'explicit', source),
      station: const Fact(null, 'unknown', ''),
      attachment: const Fact(null, 'unknown', ''),
      setCount: const Fact(0, 'explicit', 'activity'),
      sets: [],
      comment: summary,
      review: [],
      ruleRevision: rules['revision'] ?? 0,
    );
  }
  final split = source.indexOf('(');
  final base = (split < 0 ? source : source.substring(0, split)).trim();
  var comment = split < 0 ? '' : source.substring(split).trim();
  final countMatch = _count.firstMatch(base);
  final explicitCount = int.tryParse(countMatch?[1] ?? '');
  var body = base.replaceAll(_count, '').trim();
  final tower = towerPattern.firstMatch(body)?[0];
  String? station = tower, attachment;
  for (final item in equipment) {
    final names = [
      item['name'],
      ...?(item['aliases'] as List?),
    ].whereType<String>();
    if (names.any(
      (name) =>
          name.isNotEmpty && body.toLowerCase().contains(name.toLowerCase()),
    )) {
      station = item['name'];
    }
    for (final handle
        in (item['attachments'] as List? ?? []).whereType<String>()) {
      if (body.toLowerCase().contains(handle.toLowerCase())) {
        attachment = handle;
      }
    }
  }
  attachment ??= RegExp(
    r'\b(?:wrist handles?|rope|straight bar)\b',
    caseSensitive: false,
  ).firstMatch(body)?[0];
  if (tower != null) body = body.replaceFirst(tower, '');
  if (attachment != null) {
    body = body.replaceFirst(
      RegExp(RegExp.escape(attachment), caseSensitive: false),
      '',
    );
  }
  final tokens = _sequence.allMatches(body).toList();
  if (tokens.isNotEmpty) {
    final tail = body.substring(tokens.last.end).trim();
    if (tail.isNotEmpty) {
      comment = [tail, comment].where((v) => v.isNotEmpty).join(' ');
    }
  }
  String name = (tokens.isEmpty ? body : body.substring(0, tokens.first.start))
      .trim()
      .replaceFirst(RegExp(r'[\s,;:@-]+$'), '');
  final alias = (rules['aliases'] as Map? ?? {})[name.toLowerCase()] as String?;
  final exercise = Fact(
    alias ?? (name.isEmpty ? null : name),
    alias == null ? (name.isEmpty ? 'unknown' : 'explicit') : 'rule',
    name,
  );
  final scoped =
      station == null &&
      sessionTower != null &&
      RegExp(
        r'cable',
        caseSensitive: false,
      ).hasMatch('${exercise.value} $source');
  final warnings = <String>[];
  _Values? loads, reps;
  final bare = <String>[];
  for (final m in tokens) {
    final t = m[0]!;
    if (_reps.hasMatch(t)) {
      if (reps != null) warnings.add('Conflicting rep values');
      reps = _Values(t, t.startsWith('l') ? 'inferred' : 'explicit');
    } else if (_unit.hasMatch(t)) {
      if (loads != null) warnings.add('Conflicting load values');
      loads = _Values(t, 'explicit');
    } else {
      bare.add(t);
    }
  }
  for (final token in bare) {
    if (loads == null) {
      loads = _Values(token, 'explicit');
    } else if (reps == null) {
      reps = _Values(token, 'inferred');
    } else {
      warnings.add('Review $token');
    }
  }
  final length = [
    loads?.numbers.length ?? 0,
    reps?.numbers.length ?? 0,
  ].reduce((a, b) => a > b ? a : b);
  final count =
      explicitCount ?? (length > 1 ? length : rules['sets'] as int? ?? 3);
  if (count < 1 ||
      count > 100 ||
      [loads, reps].any(
        (s) => s != null && s.numbers.length > 1 && s.numbers.length != count,
      )) {
    warnings.add('Review set count and sequences');
  }
  final setCount = Fact(
    count,
    explicitCount != null
        ? 'explicit'
        : length > 1
        ? 'sequence'
        : 'rule',
    countMatch?[0] ?? (length > 1 ? 'sequence length' : 'personal set count'),
  );
  final loadUnits = _unit
      .allMatches(loads?.token ?? '')
      .map((m) => m[0]!.toLowerCase())
      .toList();
  final defaultUnit = rules['unit'] as String?;
  final setList = <RecordedSet>[];
  if (tokens.isNotEmpty) {
    for (int i = 0; i < count.clamp(0, 100); i++) {
      final weight = loads?.at(i);
      final unit = loadUnits.length <= 1
          ? loadUnits.firstOrNull
          : loadUnits.length == loads?.numbers.length
          ? loadUnits.elementAtOrNull(i)
          : null;
      final resolvedUnit = unit ?? (loadUnits.isEmpty ? defaultUnit : null);
      final rawReps = reps?.at(i) ?? rules['reps'] as int?;
      final rep = rawReps != null && rawReps % 1 == 0 && rawReps >= 0
          ? rawReps.toInt()
          : null;
      setList.add(
        RecordedSet(
          Fact(
            weight,
            weight == null ? 'unknown' : loads!.origin,
            loads?.token ?? '',
          ),
          Fact(
            resolvedUnit,
            unit != null
                ? 'explicit'
                : resolvedUnit != null
                ? 'rule'
                : 'unknown',
            unit ?? defaultUnit ?? '',
          ),
          Fact(
            rep,
            rep == null ? 'unknown' : reps?.origin ?? 'rule',
            reps?.token ?? 'personal rep default',
          ),
        ),
      );
    }
    if (setList.any((s) => s.unit.value == null)) {
      warnings.add('Weight unit open');
    }
    if (setList.any((s) => s.weight.value == null)) warnings.add('Weight open');
    if (setList.any((s) => s.reps.value == null)) warnings.add('Reps open');
    if (reps?.origin == 'inferred') {
      warnings.add('Confirm reps from "${reps!.token}"');
    }
    if (station == null && !scoped && source.toLowerCase().contains('cable')) {
      warnings.add('Check which tower was used');
    }
  }
  return Annotation(
    exercise: exercise,
    station: Fact(
      station ?? (scoped ? sessionTower : null),
      station != null
          ? 'explicit'
          : scoped
          ? 'session'
          : 'unknown',
      station ?? (scoped ? sessionTower : ''),
    ),
    attachment: Fact(
      attachment,
      attachment == null ? 'unknown' : 'explicit',
      attachment ?? '',
    ),
    setCount: setCount,
    sets: setList,
    comment: comment,
    review: warnings,
    ruleRevision: rules['revision'] as int? ?? 0,
  );
}

Map<String, Json> annotateLines(
  List<Json> lines,
  Json rules,
  Map<String, Json> previous, {
  List<Json> equipment = const [],
}) {
  final result = <String, Json>{};
  String? tower;
  for (final line in lines) {
    final text = line['text'] as String;
    final heading = towerHeading(text);
    if (heading != null) {
      tower = heading;
      continue;
    }
    if (text.trim().isEmpty) continue;
    final id = line['id'] as String;
    final old = previous[id];
    if (old != null &&
        old['revision'] == line['revision'] &&
        (old['scope'] == tower || old['state'] == 'reviewed')) {
      result[id] = old;
    } else {
      result[id] = {
        'revision': line['revision'],
        'scope': tower,
        'state': 'pending',
        'annotation': interpret(
          text,
          rules: rules,
          sessionTower: tower,
          equipment: equipment,
        ).toJson(),
      };
    }
  }
  return result;
}

Map<String, Json> readAnnotations(dynamic data) => {
  for (final entry in (data as Map? ?? {}).entries)
    entry.key as String: Map<String, dynamic>.from(entry.value as Map),
};

List<Json> manualActivities(String text, {int? usualWarmup}) {
  final matches = <Json>[];
  final activities = RegExp(
    r'\b(elliptical|treadmill|pickleball|running|walking|cycling|rowing|swimming|basketball|tennis)\b',
    caseSensitive: false,
  );
  final minutes = RegExp(
    r'(\d+(?:\.\d+)?)\s*(?:minutes?|mins?)\b',
    caseSensitive: false,
  );
  for (final part in text.split(
    RegExp(r'\n|\s+and\s+|[;,]', caseSensitive: false),
  )) {
    final activity = activities.firstMatch(part);
    final time = minutes.firstMatch(part);
    if (activity == null && time == null) continue;
    final warmup = RegExp(r'warm[ -]?up', caseSensitive: false).hasMatch(part);
    final label = activity?[0] ?? part.replaceFirst(minutes, '').trim();
    if (label.isEmpty) continue;
    matches.add({
      'label': label,
      'minutes': time == null
          ? (warmup ? usualWarmup : null)
          : num.parse(time[1]!),
      'original': part.trim(),
      'durationOrigin': time != null
          ? 'explicit'
          : warmup && usualWarmup != null
          ? 'rule'
          : 'unknown',
    });
  }
  return matches;
}

const maxObservationPhrases = 6;
const maxPhraseLength = 160;
final _phraseBreak = RegExp(
  r'[,;()\[\]]|\.(?!\d)|\b(?:but|though|although|then)\b',
  caseSensitive: false,
);

/// Splits a line's comment into the verbatim phrases a model may classify.
List<String> observationPhrases(String comment) => [
  for (final part in comment.split(_phraseBreak))
    if (part.trim().isNotEmpty)
      part.trim().length > maxPhraseLength
          ? part.trim().substring(0, maxPhraseLength).trim()
          : part.trim(),
].take(maxObservationPhrases).toList();
