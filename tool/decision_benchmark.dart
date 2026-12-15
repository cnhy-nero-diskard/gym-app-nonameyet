// Measures Jev on the three representative notes.
//
// Put {"TYPESAFE_API_KEY": "..."} in the git-ignored typesafe.local.json at the
// repository root, then run `dart run tool/decision_benchmark.dart`. The app
// never reads that file; each account saves its own key in AI settings.
import 'dart:convert';
import 'dart:io';

import 'package:pawisdom/assist.dart';
import 'package:pawisdom/interpretation.dart';
import 'package:pawisdom/jev.dart';

const notes = [
  'Plated seated row 26.3x28.8x31.3kg 12x12x10rps (easy)',
  'Bench press 10kg 12x12rps (nowhere close to 1 rep with 20kg)',
  'Cable lateral raise 5kg 10rps (painful but no lingering aches)',
];

/// Jev's published price per million input tokens; output is free.
const dollarsPerMillionInput = 0.042;

Future<void> main() async {
  final file = File('typesafe.local.json');
  String? key;
  if (file.existsSync()) {
    try {
      final value =
          (jsonDecode(file.readAsStringSync()) as Map)['TYPESAFE_API_KEY'];
      if (value is String && value.trim().isNotEmpty) key = value.trim();
    } on FormatException {
      key = null;
    }
  }
  if (key == null) {
    stderr.writeln(
      'No Jev key: create typesafe.local.json in the repository root with '
      '{"TYPESAFE_API_KEY": "<your TypeSafe API key>"}. Git ignores that file.',
    );
    exitCode = 2;
    return;
  }
  final jev = JevDecider(() async => key);
  var tokens = 0;
  for (final text in notes) {
    final annotation = interpret(text).toJson();
    final line = lineDecision(text, annotation);
    if (line == null) {
      stdout.writeln(jsonEncode({'note': text, 'request': false}));
      continue;
    }
    final clock = Stopwatch()..start();
    final decision = await jev.decide(line.request);
    final seconds = clock.elapsedMilliseconds / 1000;
    tokens += decision.inputTokens ?? 0;
    stdout.writeln(
      jsonEncode({
        'note': text,
        'seconds': seconds,
        'model': decision.model,
        'inputTokens': decision.inputTokens,
        'phrases': line.phrases,
        'context': lineContext(line, decision),
      }),
    );
  }
  stdout.writeln(
    jsonEncode({
      'totalInputTokens': tokens,
      'estimatedDollars': tokens * dollarsPerMillionInput / 1e6,
    }),
  );
}
