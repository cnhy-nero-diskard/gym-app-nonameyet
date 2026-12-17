@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'fake_github.dart';
import 'fixtures.dart';

void main() {
  late FakeGitHub github;

  setUp(() async {
    github = FakeGitHub();
    await github.start();
    github.protect();
  });
  tearDown(() => github.close());

  Future<ProcessResult> protections({
    String tag = 'v0.2.0',
    bool workflowToken = false,
    Map<String, String>? environment,
  }) => Process.run('python3', [
    '-I',
    releaseScript,
    'protections',
    '--tag',
    tag,
    if (workflowToken) '--workflow-token',
  ], environment: environment ?? github.environment);

  void expectUnprotected(ProcessResult result, String problem) {
    expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('FAIL  $problem'));
    expect(result.stdout, contains('nothing is signed or published'));
  }

  Map<String, Object?> release() => github.environments['release']!;

  test('passes with the documented environment and tag rulesets', () async {
    final result = await protections();
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(
      result.stdout,
      contains('ok    the release environment allows only release tags'),
    );
    expect(result.stdout, isNot(contains('reviewer')));
    expect(
      result.stdout,
      contains('restrict creating, updating and deleting v0.2.0'),
    );
    expect(result.stdout, contains('ok    published releases are immutable'));
    expect(
      result.stdout,
      contains('verify the ruleset bypass lists in GitHub UI'),
    );
    expect(github.writes, isEmpty, reason: 'the check only reads');
  });

  test('an API that refuses the request fails closed', () async {
    // The fake requires the token, like a private repository would.
    final result = await protections(
      environment: {...github.environment, 'GITHUB_TOKEN': ''},
    );
    expect(result.exitCode, 1);
    expect(result.stdout, contains("the release environment can't be read"));
  });

  group('release gate', () {
    test('a missing environment and rulesets show at once', () async {
      github.environments.clear();
      github.rulesets.clear();
      final result = await protections();
      expectUnprotected(result, "the release environment doesn't exist");
      expect(
        result.stdout,
        contains(
          'FAIL  no active tag ruleset restricts creation or update or '
          'deletion for v0.2.0',
        ),
      );
    });

    test(
      'no reviewer is needed: the owner-created tag is the approval',
      () async {
        expect(
          release()['protection_rules'],
          isNot(contains(containsPair('type', 'required_reviewers'))),
        );
        final result = await protections();
        expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      },
    );

    test('an owner who keeps a reviewer still passes', () async {
      release()['protection_rules'] = [
        {
          'type': 'required_reviewers',
          'reviewers': [
            {
              'type': 'User',
              'reviewer': {'login': 'owner'},
            },
          ],
        },
        {'type': 'branch_policy'},
      ];
      final result = await protections();
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    });

    test('deployments from every branch', () async {
      release()['deployment_branch_policy'] = null;
      expectUnprotected(
        await protections(),
        "the release environment isn't limited to selected tags",
      );
    });

    test('deployments from protected branches', () async {
      release()['deployment_branch_policy'] = {
        'protected_branches': true,
        'custom_branch_policies': false,
      };
      expectUnprotected(
        await protections(),
        "the release environment isn't limited to selected tags",
      );
    });

    test('a branch among the deployment rules', () async {
      github.deploymentPolicies['release']!.add({
        'id': 2,
        'name': 'main',
        'type': 'branch',
      });
      expectUnprotected(
        await protections(),
        'the release environment also deploys from branches: main',
      );
    });

    test('no deployment rule for the tag', () async {
      github.deploymentPolicies['release'] = [
        {'id': 1, 'name': 'release-*', 'type': 'tag'},
      ];
      expectUnprotected(
        await protections(),
        "the release environment doesn't allow the tag v0.2.0",
      );
    });
  });

  group('tag protection', () {
    for (final rule in ['creation', 'update', 'deletion']) {
      test('nothing restricts $rule', () async {
        for (final ruleset in github.rulesets) {
          (ruleset['rules'] as List).removeWhere(
            (entry) => (entry as Map)['type'] == rule,
          );
        }
        expectUnprotected(
          await protections(),
          'no active tag ruleset restricts $rule for v0.2.0',
        );
      });
    }

    for (final enforcement in ['disabled', 'evaluate']) {
      test('a $enforcement ruleset does not count', () async {
        github.rulesets[1] = FakeGitHub.tagRuleset(
          2,
          'Release tags: immutable',
          ['update', 'deletion'],
          enforcement: enforcement,
        );
        expectUnprotected(
          await protections(),
          'no active tag ruleset restricts update or deletion for v0.2.0',
        );
      });
    }

    test('a ruleset that excludes the tag does not count', () async {
      github.rulesets[1] = FakeGitHub.tagRuleset(
        2,
        'Release tags: immutable',
        ['update', 'deletion'],
        exclude: ['refs/tags/v0.*'],
      );
      expectUnprotected(
        await protections(),
        'no active tag ruleset restricts update or deletion for v0.2.0',
      );
    });

    test('a wildcard include cannot cross a ref path separator', () async {
      github.rulesets[0] = FakeGitHub.tagRuleset(
        1,
        'Release tags: owner only',
        ['creation'],
        include: ['refs/*'],
      );
      expectUnprotected(
        await protections(),
        'no active tag ruleset restricts creation for v0.2.0',
      );
    });

    test('a wildcard exclude cannot cross a ref path separator', () async {
      github.rulesets[1] = FakeGitHub.tagRuleset(
        2,
        'Release tags: immutable',
        ['update', 'deletion'],
        exclude: ['refs/*'],
      );
      final result = await protections();
      expect(result.exitCode, 0, reason: '${result.stdout}');
      expect(
        result.stdout,
        contains('restrict creating, updating and deleting'),
      );
    });

    test('an ambiguous recursive wildcard fails closed', () async {
      github.rulesets[0] = FakeGitHub.tagRuleset(
        1,
        'Release tags: owner only',
        ['creation'],
        include: ['refs/**'],
      );
      expectUnprotected(
        await protections(),
        'no active tag ruleset restricts creation for v0.2.0',
      );
    });

    test('a ruleset for every ref counts', () async {
      github.rulesets[1] = FakeGitHub.tagRuleset(
        2,
        'All tags',
        ['update', 'deletion'],
        include: ['~ALL'],
      );
      final result = await protections();
      expect(result.exitCode, 0, reason: '${result.stdout}');
    });
  });

  group('release immutability', () {
    const note = "NOTE  this token can't read release immutability";

    test(
      'a workflow token that can read it on passes without a note',
      () async {
        final result = await protections(workflowToken: true);
        expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
        expect(
          result.stdout,
          contains('ok    published releases are immutable'),
        );
        expect(result.stdout, isNot(contains(note)));
      },
    );

    for (final workflowToken in [false, true]) {
      final mode = workflowToken ? 'with --workflow-token' : 'by default';

      test('off fails $mode', () async {
        github.immutableReleases = {
          'enabled': false,
          'enforced_by_owner': false,
        };
        expectUnprotected(
          await protections(workflowToken: workflowToken),
          'release immutability is off: turn it on under '
          'Settings → General → Releases',
        );
      });

      test('a server error fails $mode', () async {
        github.immutableReleasesRefusal = 503;
        expectUnprotected(
          await protections(workflowToken: workflowToken),
          "release immutability can't be read",
        );
      });

      for (final answer in [
        <String, Object?>{},
        {'enabled': 'true'},
        ['enabled'],
      ]) {
        test('the unexpected answer $answer fails $mode', () async {
          github.immutableReleases = answer;
          expectUnprotected(
            await protections(workflowToken: workflowToken),
            "release immutability can't be read",
          );
        });
      }
    }

    for (final (status, problem) in [
      (401, "release immutability can't be read"),
      (403, "release immutability can't be read"),
      (404, "release immutability is off or can't be read"),
    ]) {
      test('a $status fails by default', () async {
        github.immutableReleasesRefusal = status;
        final result = await protections();
        expectUnprotected(result, problem);
        expect(result.stdout, contains('gh auth token'));
        expect(result.stdout, isNot(contains('NOTE')));
      });

      test('a $status is noted with --workflow-token', () async {
        github.immutableReleasesRefusal = status;
        final result = await protections(workflowToken: true);
        expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
        expect(result.stdout, contains(note));
        expect(result.stdout, contains("the owner's preflight"));
        expect(
          result.stdout,
          isNot(contains('published releases are immutable')),
        );
      });
    }

    test('the note does not excuse another missing protection', () async {
      github.immutableReleasesRefusal = 403;
      github.rulesets.clear();
      final result = await protections(workflowToken: true);
      expectUnprotected(result, 'no active tag ruleset restricts');
      expect(result.stdout, contains(note));
    });
  });

  test('an unreachable API fails closed', () async {
    final result = await protections(
      environment: {
        ...github.environment,
        'GITHUB_API_URL': 'http://127.0.0.1:9',
      },
    );
    expect(result.exitCode, 1);
    expect(result.stdout, contains("the release environment can't be read"));
    expect(result.stdout, contains("the tag rulesets can't be read"));
    expect(result.stdout, contains("release immutability can't be read"));
  });
}
