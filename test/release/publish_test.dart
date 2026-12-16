@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_github.dart';
import 'fixtures.dart';

const apk = 'pawisdom-0.2.0+6-public.apk';
const checksum = '$apk.sha256';
const tagMessage =
    'Pawisdom 0.2.0\n\nSetup connects your own Firebase project.\n';

void main() {
  late Directory temp;
  late GitFixture repo;
  late Directory clone;
  late String runtime;
  late String commit;
  late FakeGitHub github;
  late Directory assets;
  final apkBytes = utf8.encode('signed public apk ' * 4096);
  final digest = sha256.convert(apkBytes).toString();

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('release_publish');
    repo = GitFixture(temp);
    runtime = repo.commit('Add the runtime connection', mark: '5');
    commit = repo.commit('Prepare 0.2.0', version: '0.2.0+6');
    repo.tag('v0.2.0', message: tagMessage);
    clone = repo.clone();
    github = FakeGitHub();
    await github.start();
    github.tags['v0.2.0'] = FakeTag(commit, message: tagMessage);
    assets = Directory('${temp.path}/assets')..createSync();
    File('${assets.path}/$apk').writeAsBytesSync(apkBytes);
    File('${assets.path}/$checksum').writeAsStringSync('$digest  $apk\n');
  });
  tearDown(() async {
    await github.close();
    temp.deleteSync(recursive: true);
  });

  Future<ProcessResult> publish({String? withDigest}) => Process.run(
    'python3',
    [
      '-I',
      releaseScript,
      'publish',
      '--tag',
      'v0.2.0',
      '--commit',
      commit,
      '--digest',
      withDigest ?? digest,
      '--assets',
      assets.path,
      '--runtime-baseline',
      runtime,
    ],
    workingDirectory: clone.path,
    environment: github.environment,
  );

  String printed(ProcessResult result) => '${result.stdout}${result.stderr}';

  void expectNotPublished(ProcessResult result, String reason) {
    expect(result.exitCode, 1, reason: printed(result));
    expect(result.stdout, contains(reason));
    expect(result.stdout, contains('v0.2.0 was not published'));
    expect(
      github.releases.where((r) => r.tag == 'v0.2.0' && !r.draft),
      isEmpty,
      reason: 'no new release for v0.2.0 became public',
    );
    expect(
      github.log.where((entry) => entry.startsWith('PATCH')).length,
      lessThanOrEqualTo(1),
      reason: 'at most a draft update, never a promotion',
    );
  }

  int indexOf(String prefix) =>
      github.log.indexWhere((entry) => entry.startsWith(prefix));

  test(
    'stages a draft, verifies it and promotes it to latest stable',
    () async {
      final result = await publish();
      expect(result.exitCode, 0, reason: printed(result));
      final release = github.releases.single;
      expect(release.draft, isFalse);
      expect(release.prerelease, isFalse);
      expect(github.latestId, release.id);
      expect(release.name, 'Pawisdom 0.2.0');
      expect(release.body, tagMessage, reason: 'the tag message is the notes');
      expect(
        {for (final a in release.assets) a.name: a.bytes},
        {apk: apkBytes, checksum: utf8.encode('$digest  $apk\n')},
      );
      // Draft first, then both uploads, then downloads, then promotion.
      final created = indexOf('POST /repos/$fakeRepo/releases');
      final uploads = [
        for (final (i, entry) in github.log.indexed)
          if (entry.startsWith('POST /uploads/')) i,
      ];
      final downloads = [
        for (final (i, entry) in github.log.indexed)
          if (entry.startsWith('GET /download/')) i,
      ];
      final promoted = indexOf('PATCH');
      expect(uploads, hasLength(2));
      expect(downloads, hasLength(2));
      expect(created, lessThan(uploads.first));
      expect(uploads.last, lessThan(downloads.first));
      expect(downloads.last, lessThan(promoted));
      expect(github.writes.last, startsWith('PATCH'));
      expect(github.writes, isNot(contains(startsWith('DELETE'))));
      expect(result.stdout, contains('v0.2.0 is the latest stable release'));
    },
  );

  test(
    'a failed latest lookup reports the already-published release accurately',
    () async {
      github.addRelease('v0.1.9', code: 5);
      final previous = github.releases.single;
      final previousAssets = {
        for (final asset in previous.assets) asset.name: [...asset.bytes],
      };
      github.latestFailures = 1;

      final result = await publish();

      expect(result.exitCode, 1, reason: printed(result));
      expect(
        result.stdout,
        contains('v0.2.0 is published, but latest verification failed'),
      );
      expect(
        result.stdout,
        contains('v0.2.0 was published, but latest verification failed'),
      );
      expect(github.releases.last.draft, isFalse);
      expect(github.latestId, github.releases.last.id);
      expect(
        {for (final asset in previous.assets) asset.name: asset.bytes},
        previousAssets,
        reason: 'published assets are never changed',
      );
      final promotion = indexOf('PATCH');
      expect(
        github.log.skip(promotion + 1),
        everyElement(startsWith('GET ')),
        reason:
            'reconciliation reads state and never mutates a published release',
      );
    },
  );

  test(
    'a committed promotion with an error response is reconciled as success',
    () async {
      github.failPromotionResponseAfterCommit = true;

      final result = await publish();

      expect(result.exitCode, 0, reason: printed(result));
      expect(
        result.stdout,
        contains('confirmed after a lost promotion response'),
      );
      expect(result.stdout, contains('v0.2.0 is published:'));
      expect(github.releases.single.draft, isFalse);
      expect(github.latestId, github.releases.single.id);
      final promotion = indexOf('PATCH');
      expect(github.log.skip(promotion + 1), [
        'GET /repos/$fakeRepo/releases/1',
        'GET /repos/$fakeRepo/releases/latest',
      ]);
    },
  );

  test(
    'a committed promotion with a truncated success response is reconciled',
    () async {
      github.truncatePromotionResponseStatus = 200;

      final result = await publish();

      expect(result.exitCode, 0, reason: printed(result));
      expect(
        result.stdout,
        contains('confirmed after a lost promotion response'),
      );
      expect(github.releases.single.draft, isFalse);
      expect(github.latestId, github.releases.single.id);
      final promotion = indexOf('PATCH');
      expect(github.log.skip(promotion + 1), [
        'GET /repos/$fakeRepo/releases/1',
        'GET /repos/$fakeRepo/releases/latest',
      ]);
      expect(
        github.log.where((entry) => entry.startsWith('PATCH')),
        hasLength(1),
      );
    },
  );

  test(
    'a committed promotion with a truncated error response is reconciled',
    () async {
      github.truncatePromotionResponseStatus = 502;

      final result = await publish();

      expect(result.exitCode, 0, reason: printed(result));
      expect(
        result.stdout,
        contains('confirmed after a lost promotion response'),
      );
      expect(github.releases.single.draft, isFalse);
      expect(github.latestId, github.releases.single.id);
      expect(
        github.log.where((entry) => entry.startsWith('PATCH')),
        hasLength(1),
      );
    },
  );

  test(
    'truncated reconciliation reads report unknown and require a manual check',
    () async {
      github.truncatePromotionResponseStatus = 200;
      github.truncatedPublishedReleaseResponses = 1;
      github.truncatedLatestResponses = 1;

      final result = await publish();

      expect(result.exitCode, 1, reason: printed(result));
      expect(result.stdout, contains('publication status is unknown'));
      expect(
        result.stdout,
        contains('Check the existing release in GitHub before retrying'),
      );
      expect(github.releases.single.draft, isFalse);
      expect(
        github.log.where((entry) => entry.startsWith('PATCH')),
        hasLength(1),
      );
    },
  );

  test(
    'unavailable reconciliation reports publication status as unknown',
    () async {
      github.latestFailures = 1;
      github.publishedReleaseReadFailures = 1;

      final result = await publish();

      expect(result.exitCode, 1, reason: printed(result));
      expect(result.stdout, contains('publication status is unknown'));
      expect(
        result.stdout,
        contains('Check the existing release in GitHub before retrying'),
      );
      expect(github.releases.single.draft, isFalse);
      expect(github.writes.last, startsWith('PATCH'));
    },
  );

  test('a lightweight tag gets generated notes', () async {
    repo.git(['tag', '-d', 'v0.2.0']);
    repo.tag('v0.2.0');
    clone = repo.clone();
    github.tags['v0.2.0'] = FakeTag(commit);
    final result = await publish();
    expect(result.exitCode, 0, reason: printed(result));
    expect(github.releases.single.body, github.generatedNotes);
  });

  test('a tag message with only a title gets generated notes', () async {
    github.tags['v0.2.0'] = FakeTag(commit, message: 'Pawisdom 0.2.0\n');
    final result = await publish();
    expect(result.exitCode, 0, reason: printed(result));
    expect(github.releases.single.body, github.generatedNotes);
  });

  test('empty notes stop publication', () async {
    github.tags['v0.2.0'] = FakeTag(commit, message: 'Pawisdom 0.2.0\n');
    github.generatedNotes = '  ';
    expectNotPublished(await publish(), 'the release notes are empty');
    expect(github.releases, isEmpty);
  });

  group('the transferred artifact', () {
    test('an incomplete transfer stops before any write', () async {
      File('${assets.path}/$checksum').deleteSync();
      expectNotPublished(await publish(), 'missing $checksum');
      expect(github.writes, isEmpty);
    });

    test('an unexpected file stops before any write', () async {
      File('${assets.path}/pawisdom-0.2.0+6-personal.apk')
          .writeAsStringSync('personal');
      expectNotPublished(
        await publish(),
        'unexpected pawisdom-0.2.0+6-personal.apk',
      );
      expect(github.writes, isEmpty);
    });

    test('a digest mismatch stops before any write', () async {
      expectNotPublished(
        await publish(withDigest: 'f' * 64),
        "doesn't match the signing job's digest",
      );
      expect(github.writes, isEmpty);
    });

    test('a checksum file that differs stops before any write', () async {
      File('${assets.path}/$checksum').writeAsStringSync('${'0' * 64}  $apk\n');
      expectNotPublished(await publish(), "$checksum doesn't match the APK");
      expect(github.writes, isEmpty);
    });
  });

  group('the tag', () {
    test('a tag moved before staging stops before any write', () async {
      github.tags['v0.2.0'] = FakeTag(runtime, message: tagMessage);
      expectNotPublished(await publish(), 'tag v0.2.0 moved');
      expect(github.writes, isEmpty);
    });

    test('a tag moved during staging leaves the draft unpublished', () async {
      github.afterUpload = (name) {
        if (name == checksum) github.tags['v0.2.0']!.commit = runtime;
      };
      expectNotPublished(await publish(), 'tag v0.2.0 moved');
      expect(github.releases.single.draft, isTrue);
      expect(github.latestId, isNull);
    });

    test('a main high-water mark raised during staging blocks promotion', () async {
      github.afterUpload = (name) {
        if (name == apk) {
          repo.commit('Reserve a repair build', version: '0.2.0+6', mark: '7');
        }
      };
      expectNotPublished(
        await publish(),
        'version code 6 is at or below the personal high-water mark 7 on main',
      );
      expect(github.releases.single.draft, isTrue);
      expect(github.latestId, isNull);
      expect(github.writes, isNot(contains(startsWith('PATCH'))));
    });
  });

  group('transfers to GitHub', () {
    test('an interrupted upload leaves the draft unpublished, and a re-run '
        'resumes it', () async {
      github.interruptUploads.add(apk);
      expectNotPublished(await publish(), 'the upload of $apk was interrupted');
      final draft = github.releases.single;
      expect(draft.draft, isTrue);
      expect(draft.assets.single.state, 'starter');
      expect(github.latestId, isNull);

      final result = await publish();
      expect(result.exitCode, 0, reason: printed(result));
      expect(github.releases.single.id, draft.id, reason: 'the draft resumed');
      expect(github.writes, contains(startsWith('DELETE')));
      expect(draft.draft, isFalse);
      expect(draft.assets.map((a) => (a.name, a.state)), [
        (apk, 'uploaded'),
        (checksum, 'uploaded'),
      ]);
      expect(github.latestId, draft.id);
    });

    test('a corrupted upload is caught before promotion', () async {
      github.corruptUploads.add(apk);
      expectNotPublished(
        await publish(),
        'GitHub reports $apk with another digest',
      );
      expect(github.releases.single.draft, isTrue);
      expect(github.latestId, isNull);
    });

    test(
      'the previous stable release stays latest when publication fails',
      () async {
        final previous = github.addRelease('v0.1.9', code: 5);
        final previousAssets = {
          for (final asset in previous.assets) asset.name: [...asset.bytes],
        };
        github.interruptUploads.add(checksum);
        expectNotPublished(await publish(), 'interrupted');
        expect(github.latestId, previous.id);
        expect(previous.draft, isFalse);
        expect({
          for (final asset in previous.assets) asset.name: asset.bytes,
        }, previousAssets);
      },
    );
  });

  group('existing releases', () {
    test('a published tag is never published again', () async {
      final published = github.addRelease('v0.2.0', code: 6);
      final result = await publish();
      expect(result.exitCode, 1, reason: printed(result));
      expect(result.stdout, contains('v0.2.0 is already published'));
      expect(result.stdout, contains('published releases are never changed'));
      expect(github.writes, isEmpty);
      expect(published.assets.map((a) => a.state), ['uploaded', 'uploaded']);
    });

    test('a draft the workflow did not create is left alone', () async {
      github.addRelease('v0.2.0', draft: true, code: 6, author: 'someone');
      expectNotPublished(await publish(), 'was created by someone');
      expect(github.writes, isEmpty);
    });

    test('a draft with unexpected assets is left alone', () async {
      github.addRelease(
        'v0.2.0',
        draft: true,
        assets: {'notes.txt': utf8.encode('notes')},
      );
      expectNotPublished(await publish(), 'unexpected assets (notes.txt)');
      expect(github.writes, isEmpty);
    });

    test('several drafts for the tag stop publication', () async {
      github.addRelease('v0.2.0', draft: true, assets: {});
      github.addRelease('v0.2.0', draft: true, assets: {});
      expectNotPublished(await publish(), 'has 2 drafts');
      expect(github.writes, isEmpty);
    });

    test('release history is read across pages', () async {
      github.pageSize = 1;
      github.addRelease('v0.3.0', code: 4);
      github.addRelease('v0.1.0', code: 3);
      expectNotPublished(
        await publish(),
        'version 0.2.0 is not above the latest published v0.3.0',
      );
      expect(github.writes, isEmpty);
    });
  });
}
