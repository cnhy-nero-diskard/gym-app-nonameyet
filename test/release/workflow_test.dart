import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

/// A workflow as plain maps and lists. YAML 1.1 readers turn the `on` key
/// into `true`, so it is normalised back to 'on'.
Map<String, Object?> workflow(String name) {
  Object? plain(Object? node) => switch (node) {
    YamlMap map => {
      for (final entry in map.entries)
        (entry.key == true ? 'on' : '${entry.key}'): plain(entry.value),
    },
    YamlList list => [for (final item in list) plain(item)],
    _ => node,
  };
  final text = File('.github/workflows/$name').readAsStringSync();
  return plain(loadYaml(text)) as Map<String, Object?>;
}

Map<String, Object?> jobsOf(Map<String, Object?> flow) =>
    (flow['jobs'] as Map).cast<String, Object?>();

List<Map<String, Object?>> stepsOf(Object? job) => [
  for (final step in ((job as Map)['steps'] as List? ?? const []))
    (step as Map).cast<String, Object?>(),
];

void main() {
  group('PR, main and nightly checks', () {
    for (final name in ['ci.yml', 'android.yml']) {
      test('$name has read-only access and no secrets', () {
        final flow = workflow(name);
        expect(flow['permissions'], {'contents': 'read'});
        expect(
          (flow['on'] as Map).keys,
          isNot(contains('pull_request_target')),
        );
        for (final MapEntry(key: id, value: job) in jobsOf(flow).entries) {
          job as Map;
          expect(
            job['permissions'],
            isNull,
            reason: '$id keeps read-only access',
          );
          expect(job['environment'], isNull, reason: '$id uses no environment');
        }
        final text = File('.github/workflows/$name').readAsStringSync();
        expect(text, isNot(contains('secrets.')));
        expect(text, isNot(contains('github.token')));
      });
    }
  });

  group('release workflow', () {
    late Map<String, Object?> flow;
    late Map<String, Object?> jobs;
    setUp(() {
      flow = workflow('release.yml');
      jobs = jobsOf(flow);
    });

    test('runs only for stable tag pushes, one release at a time', () {
      expect(flow['on'], {
        'push': {
          'tags': ['v[0-9]+.[0-9]+.[0-9]+'],
        },
      });
      expect(flow['concurrency'], {
        'group': 'release',
        'cancel-in-progress': false,
      });
    });

    test('jobs run in order: eligibility, signing, startup, publication', () {
      expect(jobs.keys, ['eligibility', 'sign', 'smoke', 'publish']);
      List<Object?> needs(String id) => switch ((jobs[id] as Map)['needs']) {
        final String one => [one],
        final List<Object?> many => many,
        _ => const [],
      };
      expect(needs('eligibility'), isEmpty);
      expect(needs('sign'), ['eligibility']);
      expect(needs('smoke'), unorderedEquals(['eligibility', 'sign']));
      expect(
        needs('publish'),
        unorderedEquals(['eligibility', 'sign', 'smoke']),
      );
    });

    test(
      'grants no access by default and write access only to publication',
      () {
        expect(flow['permissions'], <String, Object?>{});
        expect(
          {
            for (final MapEntry(key: id, value: job) in jobs.entries)
              id: (job as Map)['permissions'],
          },
          {
            'eligibility': {'contents': 'read'},
            'sign': {'contents': 'read'},
            'smoke': {'contents': 'read'},
            'publish': {'contents': 'write'},
          },
        );
      },
    );

    test('only the approved signing job sees signing secrets', () {
      for (final MapEntry(key: id, value: job) in jobs.entries) {
        job as Map;
        final text = jsonEncode(job);
        if (id == 'sign') {
          expect(job['environment'], 'release');
          expect(text, contains('secrets.PAWISDOM_KEYSTORE_BASE64'));
        } else {
          expect(job['environment'], isNull, reason: id);
          expect(text, isNot(contains('secrets.')), reason: id);
        }
      }
      // Secrets reach only the build step, which removes them afterwards.
      final steps = stepsOf(jobs['sign']);
      final withSecrets = [
        for (final step in steps)
          if (jsonEncode(step).contains('secrets.')) step['name'],
      ];
      expect(withSecrets, ['Build, sign and check']);
      final cleanup = steps.firstWhere(
        (step) => step['name'] == 'Remove signing inputs',
      );
      expect(cleanup['if'], 'always()');
      expect(
        steps.indexOf(cleanup),
        lessThan(
          steps.indexWhere(
            (step) => '${step['uses']}'.startsWith('actions/upload-artifact@'),
          ),
        ),
      );
    });

    test('eligibility checks release protections before the tag', () {
      final names = [
        for (final step in stepsOf(jobs['eligibility'])) step['name'],
      ];
      expect(
        names.indexOf('Check release protections'),
        allOf(isNonNegative, lessThan(names.indexOf('Check the tag'))),
      );
    });

    test('pins every action to a commit and keeps no credentials', () {
      for (final MapEntry(key: id, value: job) in jobs.entries) {
        for (final step in stepsOf(job)) {
          final uses = step['uses'] as String?;
          if (uses == null) continue;
          expect(uses, matches(RegExp(r'^[\w.-]+/[\w.-]+@[0-9a-f]{40}$')));
          if (uses.startsWith('actions/checkout@')) {
            expect(
              (step['with'] as Map)['persist-credentials'],
              false,
              reason: id,
            );
          }
        }
      }
    });

    test('the signing job uses no caches', () {
      for (final step in stepsOf(jobs['sign'])) {
        final options = (step['with'] as Map?) ?? const {};
        expect(
          options.keys,
          isNot(contains('cache')),
          reason: '${step['uses']}',
        );
      }
    });
  });
}
