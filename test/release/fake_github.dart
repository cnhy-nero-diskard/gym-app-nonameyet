import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Test fixtures only: the fake accepts this token and no other.
const fakeToken = 'fake-github-token';
const fakeRepo = 'example/pawisdom';
const workflowBot = 'github-actions[bot]';

class FakeAsset {
  FakeAsset(this.id, this.name, this.bytes, {this.state = 'uploaded'});
  final int id;
  final String name;
  List<int> bytes;
  String state;
}

class FakeRelease {
  FakeRelease(
    this.id,
    this.tag, {
    this.draft = true,
    this.prerelease = false,
    this.author = workflowBot,
    this.name = '',
    this.body = '',
  });
  final int id;
  final String tag;
  bool draft;
  bool prerelease;
  String author;
  String name;
  String body;
  final assets = <FakeAsset>[];
}

/// A tag on the fake: lightweight, or annotated when it has a message.
class FakeTag {
  FakeTag(this.commit, {this.message});
  String commit;
  String? message;
}

/// The parts of GitHub's REST API that tool/release.py uses, in memory.
///
/// Published releases refuse asset changes, as immutable releases do, so a
/// test fails if the tool ever tries to replace one. Asset downloads
/// redirect to a storage URL that refuses requests carrying the token.
class FakeGitHub {
  late HttpServer _server;
  final releases = <FakeRelease>[];
  final tags = <String, FakeTag>{};

  /// Every request, as 'METHOD /path'.
  final log = <String>[];
  int _ids = 0;
  int? latestId;
  int pageSize = 100;
  int latestFailures = 0;
  int publishedReleaseReadFailures = 0;
  bool failPromotionResponseAfterCommit = false;
  int? truncatePromotionResponseStatus;
  int truncatedLatestResponses = 0;
  int truncatedPublishedReleaseResponses = 0;
  String generatedNotes =
      "## What's Changed\n* Generated from merged pull requests";

  /// Uploads that stop halfway once: GitHub keeps a 'starter' asset.
  final interruptUploads = <String>{};

  /// Uploads whose stored bytes differ from what was sent.
  final corruptUploads = <String>{};

  /// Runs after each completed upload, for example to move a tag.
  void Function(String name)? afterUpload;

  /// Environments by name, as GET /environments/{name} returns them.
  final environments = <String, Map<String, Object?>>{};

  /// Each environment's deployment branch and tag rules.
  final deploymentPolicies = <String, List<Map<String, Object?>>>{};

  /// Rulesets as GET /rulesets/{id} returns them.
  final rulesets = <Map<String, Object?>>[];

  /// What GET /immutable-releases returns.
  Object? immutableReleases = {'enabled': false, 'enforced_by_owner': false};

  /// The status GET /immutable-releases refuses with, as for a token without
  /// admin access; null answers with [immutableReleases].
  int? immutableReleasesRefusal;

  /// The protections docs/release.md describes: a release environment for
  /// release tags with no required reviewer, two active tag rulesets, and
  /// release immutability.
  void protect() {
    immutableReleases = {'enabled': true, 'enforced_by_owner': false};
    environments['release'] = {
      'name': 'release',
      'protection_rules': [
        {'type': 'branch_policy'},
      ],
      'deployment_branch_policy': {
        'protected_branches': false,
        'custom_branch_policies': true,
      },
    };
    deploymentPolicies['release'] = [
      {'id': 1, 'name': 'v*.*.*', 'type': 'tag'},
    ];
    rulesets
      ..clear()
      ..addAll([
        tagRuleset(1, 'Release tags: owner only', ['creation']),
        tagRuleset(2, 'Release tags: immutable', [
          'update',
          'deletion',
          'non_fast_forward',
        ]),
        {
          'id': 3,
          'name': 'main',
          'target': 'branch',
          'enforcement': 'active',
          'conditions': {
            'ref_name': {
              'include': ['refs/heads/main'],
              'exclude': <String>[],
            },
          },
          'rules': [
            {'type': 'deletion'},
            {'type': 'update'},
            {'type': 'creation'},
          ],
        },
      ]);
  }

  static Map<String, Object?> tagRuleset(
    int id,
    String name,
    List<String> rules, {
    String enforcement = 'active',
    List<String> include = const ['refs/tags/v*'],
    List<String> exclude = const [],
  }) => {
    'id': id,
    'name': name,
    'target': 'tag',
    'enforcement': enforcement,
    'conditions': {
      'ref_name': {'include': include, 'exclude': exclude},
    },
    'rules': [
      for (final rule in rules) {'type': rule},
    ],
  };

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  Map<String, String> get environment => {
    'GITHUB_API_URL': '$base',
    'GITHUB_REPOSITORY': fakeRepo,
    'GITHUB_TOKEN': fakeToken,
  };

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> close() => _server.close(force: true);

  /// The writes the tool made, in order.
  List<String> get writes => [
    for (final entry in log)
      if (!entry.startsWith('GET ')) entry,
  ];

  FakeRelease addRelease(
    String tag, {
    bool draft = false,
    int? code,
    String author = workflowBot,
    Map<String, List<int>>? assets,
  }) {
    final release = FakeRelease(++_ids, tag, draft: draft, author: author);
    final apk = 'pawisdom-${tag.substring(1)}+$code-public.apk';
    for (final MapEntry(:key, :value)
        in (assets ??
                {
                  apk: utf8.encode('apk $tag'),
                  '$apk.sha256': utf8.encode('sum $tag'),
                })
            .entries) {
      release.assets.add(FakeAsset(++_ids, key, value));
    }
    releases.add(release);
    if (!draft) latestId = release.id;
    return release;
  }

  FakeRelease? release(int id) =>
      releases.where((release) => release.id == id).firstOrNull;

  /// The object ID of an annotated tag.
  String tagObject(String name) =>
      sha1.convert(utf8.encode('tag $name')).toString();

  Map<String, Object?> _assetJson(FakeAsset asset) => {
    'id': asset.id,
    'name': asset.name,
    'state': asset.state,
    'size': asset.bytes.length,
    if (asset.state == 'uploaded')
      'digest': 'sha256:${sha256.convert(asset.bytes)}',
    'browser_download_url': '$base/download/${asset.id}',
  };

  Map<String, Object?> _releaseJson(FakeRelease release) => {
    'id': release.id,
    'tag_name': release.tag,
    'name': release.name,
    'body': release.body,
    'draft': release.draft,
    'prerelease': release.prerelease,
    'author': {'login': release.author},
    'html_url': '$base/$fakeRepo/releases/tag/${release.tag}',
    'upload_url':
        '$base/uploads/repos/$fakeRepo/releases/${release.id}/assets{?name,label}',
    'assets': [for (final asset in release.assets) _assetJson(asset)],
  };

  Future<void> _handle(HttpRequest request) async {
    final body = await request.fold<List<int>>(
      [],
      (all, part) => all..addAll(part),
    );
    final path = request.uri.path;
    log.add('${request.method} $path');
    final response = request.response;
    Future<void> send(int status, [Object? json]) async {
      response.statusCode = status;
      if (json != null) {
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode(json));
      }
      await response.close();
    }

    Future<void> sendTruncated(int status, Object json) async {
      final bytes = utf8.encode(jsonEncode(json));
      response.statusCode = status;
      response.headers
        ..contentType = ContentType.json
        ..contentLength = bytes.length + 100;
      final socket = await response.detachSocket();
      socket.add(bytes);
      await socket.close();
    }

    if (path.startsWith('/download/')) {
      if (request.headers.value('authorization') != null) {
        return send(400, {'message': 'storage received the token'});
      }
      final id = int.parse(path.split('/').last);
      final asset = releases
          .expand((release) => release.assets)
          .firstWhere((asset) => asset.id == id);
      response.add(asset.bytes);
      return response.close();
    }
    if (request.headers.value('authorization') != 'Bearer $fakeToken') {
      return send(401, {'message': 'Bad credentials'});
    }

    final upload = RegExp('^/uploads/repos/$fakeRepo/releases/(\\d+)/assets\$')
        .firstMatch(path);
    if (request.method == 'POST' && upload != null) {
      final release = this.release(int.parse(upload[1]!));
      final name = request.uri.queryParameters['name'] ?? '';
      if (release == null) return send(404, {'message': 'Not Found'});
      if (!release.draft) {
        return send(422, {'message': 'published releases are immutable'});
      }
      if (release.assets.any((asset) => asset.name == name)) {
        return send(422, {'message': 'already_exists'});
      }
      if (interruptUploads.remove(name)) {
        release.assets.add(
          FakeAsset(
            ++_ids,
            name,
            body.sublist(0, body.length ~/ 2),
            state: 'starter',
          ),
        );
        return send(502, {'message': 'upload interrupted'});
      }
      final stored = [...body];
      if (corruptUploads.contains(name)) stored[0] ^= 0xff;
      final asset = FakeAsset(++_ids, name, stored);
      release.assets.add(asset);
      await send(201, _assetJson(asset));
      afterUpload?.call(name);
      return;
    }

    final prefix = '/repos/$fakeRepo';
    if (!path.startsWith(prefix)) return send(404, {'message': 'Not Found'});
    final route = path.substring(prefix.length);
    final json = body.isEmpty
        ? <String, Object?>{}
        : (jsonDecode(utf8.decode(body)) as Map).cast<String, Object?>();
    RegExpMatch? match(String pattern) =>
        RegExp('^$pattern\$').firstMatch(route);

    switch (request.method) {
      case 'GET' when route == '/releases':
        final newest = releases.reversed.toList();
        final page = int.parse(request.uri.queryParameters['page'] ?? '1');
        final start = (page - 1) * pageSize;
        if (start + pageSize < newest.length) {
          response.headers.set(
            'Link',
            '<$base$prefix/releases?per_page=100&page=${page + 1}>; rel="next"',
          );
        }
        return send(200, [
          for (final release in newest.skip(start).take(pageSize))
            _releaseJson(release),
        ]);
      case 'GET' when route == '/releases/latest':
        if (latestFailures > 0) {
          latestFailures--;
          return send(503, {'message': 'latest temporarily unavailable'});
        }
        final latest = latestId == null ? null : release(latestId!);
        if (latest == null) return send(404, {'message': 'Not Found'});
        if (truncatedLatestResponses > 0) {
          truncatedLatestResponses--;
          return sendTruncated(200, _releaseJson(latest));
        }
        return send(200, _releaseJson(latest));
      case 'GET' when match(r'/releases/(\d+)') != null:
        final found = release(int.parse(match(r'/releases/(\d+)')![1]!));
        if (found != null &&
            !found.draft &&
            truncatedPublishedReleaseResponses > 0) {
          truncatedPublishedReleaseResponses--;
          return sendTruncated(200, _releaseJson(found));
        }
        if (found != null && !found.draft && publishedReleaseReadFailures > 0) {
          publishedReleaseReadFailures--;
          return send(503, {
            'message': 'published release temporarily unavailable',
          });
        }
        return found == null
            ? send(404, {'message': 'Not Found'})
            : send(200, _releaseJson(found));
      case 'POST' when route == '/releases/generate-notes':
        return send(200, {'name': json['tag_name'], 'body': generatedNotes});
      case 'POST' when route == '/releases':
        final tag = json['tag_name'] as String;
        if (releases.any((release) => release.tag == tag && !release.draft)) {
          return send(422, {'message': 'already_exists'});
        }
        final created = FakeRelease(
          ++_ids,
          tag,
          draft: json['draft'] == true,
          prerelease: json['prerelease'] == true,
          name: '${json['name'] ?? ''}',
          body: '${json['body'] ?? ''}',
        );
        releases.add(created);
        return send(201, _releaseJson(created));
      case 'PATCH' when match(r'/releases/(\d+)') != null:
        final found = release(int.parse(match(r'/releases/(\d+)')![1]!));
        if (found == null) return send(404, {'message': 'Not Found'});
        if (!found.draft) {
          return send(422, {'message': 'published releases are immutable'});
        }
        if (json['name'] case final String name) found.name = name;
        if (json['body'] case final String body) found.body = body;
        if (json['prerelease'] case final bool prerelease) {
          found.prerelease = prerelease;
        }
        if (json['draft'] case final bool draft) found.draft = draft;
        if (!found.draft && json['make_latest'] == 'true') latestId = found.id;
        final truncatedStatus = truncatePromotionResponseStatus;
        if (!found.draft && truncatedStatus != null) {
          truncatePromotionResponseStatus = null;
          return sendTruncated(truncatedStatus, _releaseJson(found));
        }
        if (!found.draft && failPromotionResponseAfterCommit) {
          failPromotionResponseAfterCommit = false;
          return send(502, {'message': 'promotion response was lost'});
        }
        return send(200, _releaseJson(found));
      case 'DELETE' when match(r'/releases/assets/(\d+)') != null:
        final id = int.parse(match(r'/releases/assets/(\d+)')![1]!);
        for (final release in releases) {
          final asset = release.assets.where((a) => a.id == id).firstOrNull;
          if (asset == null) continue;
          if (!release.draft) {
            return send(422, {'message': 'published releases are immutable'});
          }
          release.assets.remove(asset);
          return send(204);
        }
        return send(404, {'message': 'Not Found'});
      case 'GET' when match(r'/releases/assets/(\d+)') != null:
        final id = match(r'/releases/assets/(\d+)')![1]!;
        if (request.headers.value('accept') != 'application/octet-stream') {
          return send(415, {'message': 'expected a download'});
        }
        response.headers.set('Location', '$base/download/$id');
        return send(302);
      case 'GET' when match(r'/environments/([^/]+)') != null:
        final environment = environments[match(r'/environments/([^/]+)')![1]];
        return environment == null
            ? send(404, {'message': 'Not Found'})
            : send(200, environment);
      case 'GET'
          when match(r'/environments/([^/]+)/deployment-branch-policies') !=
              null:
        final name = match(
          r'/environments/([^/]+)/deployment-branch-policies',
        )![1];
        final policies = deploymentPolicies[name];
        return policies == null
            ? send(404, {'message': 'Not Found'})
            : send(200, {
                'total_count': policies.length,
                'branch_policies': policies,
              });
      case 'GET' when route == '/immutable-releases':
        final refusal = immutableReleasesRefusal;
        return refusal == null
            ? send(200, immutableReleases)
            : send(refusal, {'message': 'refused with $refusal'});
      case 'GET' when route == '/rulesets':
        return send(200, [
          for (final ruleset in rulesets)
            {
              for (final key in ['id', 'name', 'target', 'enforcement'])
                key: ruleset[key],
            },
        ]);
      case 'GET' when match(r'/rulesets/(\d+)') != null:
        final id = int.parse(match(r'/rulesets/(\d+)')![1]!);
        final ruleset = rulesets.where((r) => r['id'] == id).firstOrNull;
        return ruleset == null
            ? send(404, {'message': 'Not Found'})
            : send(200, ruleset);
      case 'GET' when route.startsWith('/git/ref/tags/'):
        final name = Uri.decodeComponent(
          route.substring('/git/ref/tags/'.length),
        );
        final tag = tags[name];
        if (tag == null) return send(404, {'message': 'Not Found'});
        return send(200, {
          'ref': 'refs/tags/$name',
          'object': tag.message == null
              ? {'type': 'commit', 'sha': tag.commit}
              : {'type': 'tag', 'sha': tagObject(name)},
        });
      case 'GET' when route.startsWith('/git/tags/'):
        final sha = route.substring('/git/tags/'.length);
        for (final MapEntry(key: name, value: tag) in tags.entries) {
          if (tag.message != null && tagObject(name) == sha) {
            return send(200, {
              'sha': sha,
              'tag': name,
              'message': tag.message,
              'object': {'type': 'commit', 'sha': tag.commit},
            });
          }
        }
        return send(404, {'message': 'Not Found'});
    }
    return send(404, {'message': 'Not Found'});
  }
}
