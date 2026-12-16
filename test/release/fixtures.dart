import 'dart:convert';
import 'dart:io';

/// tool/release.py, run from a fixture repository.
final releaseScript = File('tool/release.py').absolute.path;

/// Git with no user or system configuration, so fixtures don't depend on
/// the machine: no signing, hooks or default branch from the user's setup.
const gitEnvironment = {
  'GIT_CONFIG_GLOBAL': '/dev/null',
  'GIT_CONFIG_NOSYSTEM': '1',
  'GIT_AUTHOR_NAME': 'Release Fixture',
  'GIT_AUTHOR_EMAIL': 'release@example.com',
  'GIT_COMMITTER_NAME': 'Release Fixture',
  'GIT_COMMITTER_EMAIL': 'release@example.com',
};

/// A throwaway origin repository and full clones of it, as the release
/// workflow checks one out.
class GitFixture {
  GitFixture(this.root) : origin = Directory('${root.path}/origin') {
    origin.createSync(recursive: true);
    git(['init', '-q', '-b', 'main']);
  }

  final Directory root;
  final Directory origin;
  int _clones = 0;

  String git(List<String> args, {Directory? dir}) {
    final result = Process.runSync(
      'git',
      args,
      workingDirectory: (dir ?? origin).path,
      environment: gitEnvironment,
    );
    if (result.exitCode != 0) {
      throw StateError('git ${args.join(' ')}: ${result.stderr}');
    }
    return (result.stdout as String).trim();
  }

  /// Commits pubspec.yaml with [version], and the high-water mark when
  /// [mark] is given. [removeMark] deletes the mark. Returns the commit.
  String commit(
    String message, {
    String version = '0.1.0+1',
    String? mark,
    bool removeMark = false,
  }) {
    File('${origin.path}/pubspec.yaml')
        .writeAsStringSync('name: pawisdom\nversion: $version\n');
    final markFile = File('${origin.path}/android/personal-high-water-mark');
    if (mark != null) {
      markFile.parent.createSync(recursive: true);
      markFile.writeAsStringSync('# The highest personal code.\n$mark\n');
    }
    if (removeMark && markFile.existsSync()) markFile.deleteSync();
    git(['add', '-A']);
    git(['commit', '-q', '--allow-empty', '-m', message]);
    return git(['rev-parse', 'HEAD']);
  }

  /// Tags [at] (HEAD by default), annotated when [message] is given.
  void tag(String name, {String at = 'HEAD', String? message}) => git([
    'tag',
    if (message != null) ...['-a', '-m', message],
    name,
    at,
  ]);

  /// A clone with every branch and tag, or only the tip with [shallow].
  Directory clone({bool shallow = false}) {
    final dir = Directory('${root.path}/clone-${_clones++}');
    git([
      'clone',
      '-q',
      if (shallow) ...['--depth', '1'],
      'file://${origin.path}',
      dir.path,
    ], dir: root);
    return dir;
  }
}

/// A published (or draft) GitHub release object with its asset names.
Map<String, Object?> release(
  String tag, {
  int? code,
  bool draft = false,
  bool prerelease = false,
  List<String>? assets,
}) {
  final version = tag.substring(1);
  final apk = 'pawisdom-$version+$code-public.apk';
  return {
    'tag_name': tag,
    'draft': draft,
    'prerelease': prerelease,
    'assets': [
      for (final name in assets ?? [apk, '$apk.sha256']) {'name': name},
    ],
  };
}

/// Key=value lines, as the script appends them to GITHUB_OUTPUT.
Map<String, String> readOutputs(File file) => {
  if (file.existsSync())
    for (final line in const LineSplitter().convert(file.readAsStringSync()))
      if (line.contains('='))
        line.substring(0, line.indexOf('=')): line.substring(
          line.indexOf('=') + 1,
        ),
};
