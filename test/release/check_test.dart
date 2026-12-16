@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late Directory temp;
  late GitFixture repo;
  late String beforeRuntime;
  late String runtime;
  late String released;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('release_check');
    repo = GitFixture(temp);
    beforeRuntime = repo.commit('Before the runtime connection', mark: '3');
    runtime = repo.commit('Add the runtime connection');
    released = repo.commit('Prepare 0.2.0', version: '0.2.0+5', mark: '4');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<ProcessResult> check(
    String tag, {
    List<Map<String, Object?>> published = const [],
    Directory? clone,
    List<String> extra = const [],
    bool releasesFile = true,
  }) {
    final releases = File('${temp.path}/releases.json')
      ..writeAsStringSync(jsonEncode(published));
    return Process.run('python3', [
      '-I',
      releaseScript,
      'check',
      '--tag',
      tag,
      if (releasesFile) ...['--releases', releases.path],
      '--runtime-baseline',
      runtime,
      '--output',
      '${temp.path}/outputs',
      ...extra,
    ], workingDirectory: (clone ?? repo.clone()).path);
  }

  Map<String, String> outputs() => readOutputs(File('${temp.path}/outputs'));

  void expectIneligible(ProcessResult result, String reason) {
    expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains(reason));
    expect(result.stdout, contains('is not eligible'));
    expect(outputs(), isEmpty, reason: 'an ineligible tag sets no outputs');
  }

  group('eligible tags', () {
    test('a lightweight tag on main', () async {
      repo.tag('v0.2.0');
      final result = await check('v0.2.0');
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(outputs(), {
        'tag': 'v0.2.0',
        'commit': released,
        'version': '0.2.0',
        'code': '5',
        'apk': 'pawisdom-0.2.0+5-public.apk',
      });
    });

    test('an annotated tag resolves to its commit', () async {
      repo.tag('v0.2.0', message: 'Pawisdom 0.2.0');
      final tagObject = repo.git(['rev-parse', 'v0.2.0']);
      expect(tagObject, isNot(released));
      final result = await check(
        'v0.2.0',
        extra: ['--expect-commit', released],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(outputs()['commit'], released);
    });

    test('the expected commit may be given as the tag object', () async {
      repo.tag('v0.2.0', message: 'Pawisdom 0.2.0');
      final tagObject = repo.git(['rev-parse', 'v0.2.0']);
      final result = await check(
        'v0.2.0',
        extra: ['--expect-commit', tagObject],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(outputs()['commit'], released);
    });

    test('a version and code above published releases', () async {
      repo.tag('v0.2.0');
      final result = await check(
        'v0.2.0',
        published: [release('v0.1.9', code: 4), release('v0.1.0', code: 2)],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    });

    test('drafts are not published history', () async {
      repo.tag('v0.2.0');
      final result = await check(
        'v0.2.0',
        published: [
          release('v0.2.0', code: 5, draft: true),
          release('v9.0.0', draft: true, assets: ['partial.apk']),
        ],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    });
  });

  group('tag and history', () {
    for (final tag in [
      'v0.2.0-rc.1',
      'v0.2.0-beta',
      'v0.2.0+5',
      '0.2.0',
      'V0.2.0',
      'v0.2',
      'v00.2.0',
      'v0.2.0.1',
    ]) {
      test('refuses the prerelease or noncanonical tag $tag', () async {
        repo.tag(tag);
        expectIneligible(
          await check(tag),
          'is not a stable vMAJOR.MINOR.PATCH',
        );
      });
    }

    test('refuses a commit outside main', () async {
      repo.git(['switch', '-q', '-c', 'feature']);
      final offMain = repo.commit('Unmerged work', version: '0.2.0+6');
      repo.git(['switch', '-q', 'main']);
      repo.tag('v0.2.0', at: offMain, message: 'Pawisdom 0.2.0');
      expectIneligible(await check('v0.2.0'), "isn't in origin/main's history");
    });

    test('refuses a revision before the runtime connection', () async {
      repo.tag('v0.1.0', at: beforeRuntime);
      expectIneligible(
        await check('v0.1.0'),
        'predates the runtime Firebase connection',
      );
    });

    test(
      'refuses a tag that no longer points to the expected commit',
      () async {
        repo.tag('v0.2.0');
        expectIneligible(
          await check('v0.2.0', extra: ['--expect-commit', runtime]),
          'not the expected $runtime',
        );
      },
    );

    test('refuses a missing tag', () async {
      expectIneligible(await check('v0.2.0'), "doesn't exist");
    });

    test('refuses a shallow clone', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check('v0.2.0', clone: repo.clone(shallow: true)),
        'shallow clone',
      );
    });

    test('refuses when main is unavailable', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check('v0.2.0', extra: ['--main', 'origin/missing']),
        "origin/missing can't be resolved",
      );
    });

    test('refuses when the runtime revision is unavailable', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check('v0.2.0', extra: ['--runtime-baseline', 'f' * 40]),
        'runtime connection revision ${'f' * 40} is missing',
      );
    });
  });

  group('versions and codes', () {
    test('refuses an outdated version', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check('v0.2.0', published: [release('v0.3.0', code: 3)]),
        'version 0.2.0 is not above the latest published v0.3.0',
      );
    });

    test('refuses a reused code', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check('v0.2.0', published: [release('v0.1.5', code: 5)]),
        'version code 5 was already published in v0.1.5',
      );
    });

    test('refuses a code below a published code', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check('v0.2.0', published: [release('v0.1.5', code: 7)]),
        'version code 5 is not above code 7, published in v0.1.5',
      );
    });

    test('refuses a tag that is already published', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check('v0.2.0', published: [release('v0.2.0', code: 5)]),
        'v0.2.0 is already published',
      );
    });

    for (final (name, mark) in [('equal to', '5'), ('above', '6')]) {
      test('refuses a code when main raised the mark $name it', () async {
        repo.tag('v0.2.0');
        repo.commit('Reserve a bridge', version: '0.2.0+5', mark: mark);
        expectIneligible(
          await check('v0.2.0'),
          'version code 5 is at or below the personal high-water mark $mark on main',
        );
      });
    }

    test('refuses a code below the mark in the tagged commit', () async {
      repo.commit('Old code', version: '0.2.1+4');
      repo.tag('v0.2.1');
      expectIneligible(
        await check('v0.2.1'),
        'version code 4 is at or below the personal high-water mark 4',
      );
    });

    test('refuses when main has no mark', () async {
      repo.tag('v0.2.0');
      repo.commit('Drop the mark', version: '0.2.0+5', removeMark: true);
      expectIneligible(
        await check('v0.2.0'),
        'the personal high-water mark is missing',
      );
    });

    test('refuses an unreadable mark', () async {
      repo.tag('v0.2.0');
      repo.commit('Break the mark', version: '0.2.0+5', mark: 'four');
      expectIneligible(await check('v0.2.0'), 'is not a number');
    });

    for (final version in [
      '0.2.0',
      '0.2.0+0',
      '0.2.0+05',
      '0.2.0+2100000001',
    ]) {
      test('refuses the build number in $version', () async {
        repo.commit('Odd version', version: version);
        repo.tag('v0.2.0');
        expectIneligible(await check('v0.2.0'), 'pubspec.yaml');
      });
    }
  });

  group('unverifiable release history', () {
    test('refuses when the history file is missing', () async {
      repo.tag('v0.2.0');
      final result = await Process.run('python3', [
        '-I',
        releaseScript,
        'check',
        '--tag',
        'v0.2.0',
        '--releases',
        '${temp.path}/missing.json',
        '--runtime-baseline',
        runtime,
      ], workingDirectory: repo.clone().path);
      expect(result.exitCode, 1);
      expect(result.stdout, contains('release history is unavailable'));
    });

    test('refuses when the API is unreachable', () async {
      repo.tag('v0.2.0');
      final result = await Process.run(
        'python3',
        [
          '-I',
          releaseScript,
          'check',
          '--tag',
          'v0.2.0',
          '--runtime-baseline',
          runtime,
        ],
        workingDirectory: repo.clone().path,
        environment: {
          'GITHUB_API_URL': 'http://127.0.0.1:9',
          'GITHUB_REPOSITORY': 'example/pawisdom',
        },
      );
      expect(result.exitCode, 1);
      expect(result.stdout, contains('release history is unavailable'));
    });

    test('refuses a published release without its public APK', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check(
          'v0.2.0',
          published: [
            release('v0.1.0', assets: ['notes.txt']),
          ],
        ),
        "published release v0.1.0 doesn't have exactly one",
      );
    });

    test('refuses a published release with a noncanonical tag', () async {
      repo.tag('v0.2.0');
      expectIneligible(
        await check(
          'v0.2.0',
          published: [release('v0.1.0-rc.1', code: 3, prerelease: true)],
        ),
        "doesn't use a stable vMAJOR.MINOR.PATCH tag",
      );
    });
  });
}
