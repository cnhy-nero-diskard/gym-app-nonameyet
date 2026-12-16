@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_github.dart';
import 'fixtures.dart';

/// Runs the release workflow's steps in order, as its jobs pass outputs to
/// each other, against the fake GitHub API: nothing is published anywhere.
///
/// By default the signed pair is a stand-in. To dry-run a real APK, build
/// it with a throwaway key (docs/release.md) and point PAWISDOM_DRY_RUN_ASSETS
/// at the folder tool/sign_release.sh filled for 0.2.0 with code 6.
void main() {
  late Directory temp;
  late GitFixture repo;
  late String runtime;
  late FakeGitHub github;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('release_dry_run');
    repo = GitFixture(temp);
    runtime = repo.commit('Add the runtime connection', mark: '5');
    final commit = repo.commit('Prepare 0.2.0', version: '0.2.0+6');
    const message = 'Pawisdom 0.2.0\n\nThe first stable release.\n';
    repo.tag('v0.2.0', message: message);
    github = FakeGitHub();
    await github.start();
    github.tags['v0.2.0'] = FakeTag(commit, message: message);
    github.protect();
  });
  tearDown(() async {
    await github.close();
    temp.deleteSync(recursive: true);
  });

  Future<ProcessResult> step(List<String> args, Directory clone) => Process.run(
    'python3',
    ['-I', releaseScript, ...args],
    workingDirectory: clone.path,
    environment: github.environment,
  );

  /// The signing job's artifact and digest output.
  (Directory, String) signedPair(String apk) {
    final real = Platform.environment['PAWISDOM_DRY_RUN_ASSETS'];
    final assets = Directory('${temp.path}/artifact')..createSync();
    if (real != null) {
      for (final file in Directory(real).listSync().whereType<File>()) {
        file.copySync('${assets.path}/${file.uri.pathSegments.last}');
      }
    } else {
      final bytes = utf8.encode('stand-in signed apk');
      File('${assets.path}/$apk').writeAsBytesSync(bytes);
      File('${assets.path}/$apk.sha256')
          .writeAsStringSync('${sha256.convert(bytes)}  $apk\n');
    }
    final digest = sha256
        .convert(File('${assets.path}/$apk').readAsBytesSync())
        .toString();
    return (assets, digest);
  }

  test(
    'an eligible tag publishes the final filenames as latest stable',
    () async {
      final clone = repo.clone();
      // Eligibility: protections, then the tag.
      final protected = await step(['protections', '--tag', 'v0.2.0'], clone);
      expect(protected.exitCode, 0, reason: '${protected.stdout}');
      final outputsFile = File('${temp.path}/eligibility');
      final eligible = await step([
        'check',
        '--tag',
        'v0.2.0',
        '--runtime-baseline',
        runtime,
        '--output',
        outputsFile.path,
      ], clone);
      expect(eligible.exitCode, 0, reason: '${eligible.stdout}');
      final outputs = readOutputs(outputsFile);
      expect(outputs['apk'], 'pawisdom-0.2.0+6-public.apk');

      // Signed build, with no approval pause: the pair and its digest.
      final (assets, digest) = signedPair(outputs['apk']!);

      // Publication, from a fresh checkout of the verified commit.
      final published = await step([
        'publish',
        '--tag',
        outputs['tag']!,
        '--commit',
        outputs['commit']!,
        '--digest',
        digest,
        '--assets',
        assets.path,
        '--runtime-baseline',
        runtime,
      ], repo.clone());
      expect(published.exitCode, 0, reason: '${published.stdout}');
      final release = github.releases.single;
      expect(release.draft, isFalse);
      expect(release.prerelease, isFalse);
      expect(github.latestId, release.id);
      expect(release.name, 'Pawisdom 0.2.0');
      expect(release.assets.map((asset) => asset.name), [
        'pawisdom-0.2.0+6-public.apk',
        'pawisdom-0.2.0+6-public.apk.sha256',
      ]);
      expect(
        sha256.convert(release.assets.first.bytes).toString(),
        digest,
        reason: 'the published APK is the signed one',
      );
    },
  );

  test(
    'without the release environment the run stops at eligibility',
    () async {
      github.environments.clear();
      final protected = await step([
        'protections',
        '--tag',
        'v0.2.0',
      ], repo.clone());
      expect(protected.exitCode, 1);
      expect(
        protected.stdout,
        contains("FAIL  the release environment doesn't exist"),
      );
      expect(github.writes, isEmpty);
      expect(github.releases, isEmpty);
    },
  );
}
