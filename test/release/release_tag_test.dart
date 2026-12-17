@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'fake_github.dart';
import 'fixtures.dart';

final releaseTagScript = File('tool/release_tag.sh').absolute.path;

void main() {
  late Directory temp;
  late GitFixture repo;
  late String runtime;
  late FakeGitHub github;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('release_tag');
    repo = GitFixture(temp);
    runtime = repo.commit('Add the runtime connection', mark: '5');
    github = FakeGitHub();
    await github.start();
    github.protect();
  });
  tearDown(() async {
    await github.close();
    temp.deleteSync(recursive: true);
  });

  group('next version', () {
    Future<ProcessResult> next(
      String bump, {
      List<Map<String, Object?>> published = const [],
    }) {
      final releases = File('${temp.path}/releases.json')
        ..writeAsStringSync(jsonEncode(published));
      return Process.run('python3', [
        '-I',
        releaseScript,
        'next',
        '--bump',
        bump,
        '--releases',
        releases.path,
        '--output',
        '${temp.path}/next',
      ], workingDirectory: repo.clone().path);
    }

    Map<String, String> outputs() => readOutputs(File('${temp.path}/next'));

    test('the first release goes above the mark', () async {
      final result = await next('minor');
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(outputs(), {
        'tag': 'v0.2.0',
        'version': '0.2.0',
        'code': '6',
        'pubspec': '0.2.0+6',
      });
      expect(result.stdout, contains('origin/main has 0.1.0+1'));
      expect(result.stdout, contains('latest published release: none yet'));
      expect(result.stdout, contains('Set `version: 0.2.0+6` in pubspec.yaml'));
    });

    test('after a release and a repair code', () async {
      repo.commit('Prepare 0.2.0', version: '0.2.0+6', mark: '7');
      final published = [release('v0.2.0', code: 6)];
      expect((await next('patch', published: published)).exitCode, 0);
      expect(outputs()['pubspec'], '0.2.1+8');
      File('${temp.path}/next').deleteSync();
      expect((await next('major', published: published)).exitCode, 0);
      expect(outputs()['pubspec'], '1.0.0+8');
    });

    test('an unreleased version on main is never undercut', () async {
      repo.commit('Prepare 0.3.0', version: '0.3.0+9');
      final result = await next(
        'patch',
        published: [release('v0.2.0', code: 6)],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}');
      expect(outputs()['pubspec'], '0.3.1+10');
    });

    test('a published release above main sets the base', () async {
      final result = await next(
        'minor',
        published: [release('v0.4.2', code: 12)],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}');
      expect(outputs()['pubspec'], '0.5.0+13');
    });

    test('an unreadable history fails closed', () async {
      final result = await next(
        'minor',
        published: [
          release('v0.2.0', code: 6, assets: ['notes.txt']),
        ],
      );
      expect(result.exitCode, 1);
      expect(result.stdout, contains("can't be verified"));
      expect(result.stdout, contains("can't be worked out"));
      expect(outputs(), isEmpty);
    });

    test('a prerelease version on main fails', () async {
      repo.commit('Prepare a beta', version: '0.2.0-beta+6');
      final result = await next('minor');
      expect(result.exitCode, 1);
      expect(result.stdout, contains('not a plain MAJOR.MINOR.PATCH version'));
    });

    /// next against the fake API, with no GITHUB_REPOSITORY and origin at [url].
    Future<ProcessResult> nextFromOrigin(String? url) {
      final clone = repo.clone();
      if (url != null) {
        Process.runSync('git', [
          'remote',
          'set-url',
          'origin',
          url,
        ], workingDirectory: clone.path);
      }
      return Process.run(
        'python3',
        ['-I', releaseScript, 'next', '--bump', 'minor'],
        workingDirectory: clone.path,
        environment: {...github.environment, 'GITHUB_REPOSITORY': ''},
      );
    }

    test('reads the repository from origin\'s GitHub URL', () async {
      github.addRelease('v0.2.0', code: 6);
      final result = await nextFromOrigin(
        'https://x-access-token:origin-secret@github.com/$fakeRepo.git',
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('latest published release: v0.2.0'));
      expect(result.stdout, contains('Set `version: 0.3.0+7`'));
      expect(github.log, contains('GET /repos/$fakeRepo/releases'));
      expect('${result.stdout}${result.stderr}', isNot(contains('secret')));
    });

    test('needs GITHUB_REPOSITORY when origin isn\'t on GitHub', () async {
      final result = await nextFromOrigin(null);
      expect(result.exitCode, 1);
      expect(result.stdout, contains('GITHUB_REPOSITORY must name'));
      expect(result.stdout, isNot(contains('file://')));
      expect(github.log, isEmpty);
    });
  });

  group('release tag', () {
    late String prepared;

    setUp(() {
      prepared = repo.commit('Prepare 0.2.0', version: '0.2.0+6');
    });

    Future<ProcessResult> releaseTag(
      Directory clone, [
      List<String> args = const [],
    ]) => Process.run(
      'bash',
      [releaseTagScript, ...args, '--runtime-baseline', runtime],
      workingDirectory: clone.path,
      environment: {...gitEnvironment, ...github.environment},
    );

    List<String> tags(Directory dir) =>
        repo.git(['tag', '--list'], dir: dir).split('\n')..remove('');

    String tagMessage(String tag) =>
        repo.git(['for-each-ref', '--format=%(contents)', 'refs/tags/$tag']);

    void expectNothingPushed(ProcessResult result, Directory clone) {
      expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('Nothing was'));
      expect(tags(repo.origin), isEmpty, reason: 'nothing reached origin');
      expect(tags(clone), isEmpty, reason: 'no local tag is left behind');
      expect(github.writes, isEmpty);
    }

    test('a dry run checks everything and creates nothing', () async {
      final clone = repo.clone();
      final result = await releaseTag(clone, ['--dry-run']);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('ok    the release environment'));
      expect(result.stdout, contains('v0.2.0 is eligible'));
      expect(
        result.stdout,
        contains('Dry run: v0.2.0 is ready to release from $prepared'),
      );
      expect(tags(repo.origin), isEmpty);
      expect(tags(clone), isEmpty);
      expect(github.writes, isEmpty);
    });

    test('pushes only the release tag, on the tip of main', () async {
      final clone = repo.clone();
      repo.git(['tag', 'scratch'], dir: clone);
      final result = await releaseTag(clone);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('ok    pushed v0.2.0'));
      expect(result.stdout, contains('without pausing'));
      expect(tags(repo.origin), ['v0.2.0'], reason: 'only the release tag');
      expect(repo.git(['rev-parse', 'v0.2.0^{commit}']), prepared);
      expect(
        repo.git(['cat-file', '-t', 'v0.2.0']),
        'tag',
        reason: 'annotated',
      );
      expect(tagMessage('v0.2.0'), 'Pawisdom 0.2.0');
      expect(github.writes, isEmpty, reason: 'the workflow publishes');
    });

    test('the tag message carries the notes', () async {
      final result = await releaseTag(repo.clone(), [
        '-m',
        'Pawisdom 0.2.0',
        '-m',
        'The first stable release.',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        tagMessage('v0.2.0'),
        'Pawisdom 0.2.0\n\nThe first stable release.',
      );
    });

    test('tags origin/main, not unpushed local work', () async {
      final clone = repo.clone();
      File('${clone.path}/pubspec.yaml')
          .writeAsStringSync('name: pawisdom\nversion: 0.3.0+9\n');
      repo.git(['commit', '-q', '-am', 'Local only'], dir: clone);
      final result = await releaseTag(clone);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(tags(repo.origin), ['v0.2.0']);
      expect(repo.git(['rev-parse', 'v0.2.0^{commit}']), prepared);
    });

    test('missing protections stop before tagging', () async {
      github.environments.clear();
      final clone = repo.clone();
      final result = await releaseTag(clone);
      expectNothingPushed(result, clone);
      expect(
        result.stdout,
        contains("FAIL  the release environment doesn't exist"),
      );
    });

    test('release immutability off stops before tagging', () async {
      github.immutableReleases = {'enabled': false, 'enforced_by_owner': false};
      final clone = repo.clone();
      final result = await releaseTag(clone);
      expectNothingPushed(result, clone);
      expect(result.stdout, contains('FAIL  release immutability is off'));
    });

    test('unreadable release immutability stops before tagging', () async {
      github.immutableReleasesRefusal = 403;
      final clone = repo.clone();
      final result = await releaseTag(clone);
      expectNothingPushed(result, clone);
      expect(
        result.stdout,
        contains("FAIL  release immutability can't be read"),
      );
    });

    test('an ineligible version removes its local tag', () async {
      repo.commit('Raise the mark', version: '0.2.0+6', mark: '6');
      final clone = repo.clone();
      final result = await releaseTag(clone);
      expectNothingPushed(result, clone);
      expect(
        result.stdout,
        contains('at or below the personal high-water mark 6'),
      );
      expect(result.stdout, contains('the local tag was removed'));
    });

    test('an existing tag is never moved or reused', () async {
      repo.tag('v0.2.0', at: runtime);
      final clone = repo.clone();
      final result = await releaseTag(clone);
      expect(result.exitCode, 1, reason: '${result.stdout}');
      expect(result.stdout, contains('tag v0.2.0 already exists at $runtime'));
      expect(result.stdout, contains('tool/release.py next --bump patch'));
      expect(repo.git(['rev-parse', 'v0.2.0^{commit}']), runtime);
      expect(github.writes, isEmpty);
    });

    test('a prerelease version on main is refused', () async {
      repo.commit('Prepare a beta', version: '0.2.0-rc.1+7');
      final clone = repo.clone();
      final result = await releaseTag(clone);
      expectNothingPushed(result, clone);
      expect(result.stdout, contains('not a plain MAJOR.MINOR.PATCH version'));
    });

    test('a repository it can\'t identify is refused', () async {
      final clone = repo.clone();
      final result = await Process.run(
        'bash',
        [releaseTagScript, '--runtime-baseline', runtime],
        workingDirectory: clone.path,
        environment: {
          ...gitEnvironment,
          ...github.environment,
          'GITHUB_REPOSITORY': '',
        },
      );
      expectNothingPushed(result, clone);
      expect(result.stdout, contains("can't tell the GitHub repository"));
      expect(result.stdout, isNot(contains('file://')));
    });
  });
}
