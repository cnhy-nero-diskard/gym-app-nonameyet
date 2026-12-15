import 'dart:convert';
import 'dart:io';

import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/discovery.dart';

import 'fixtures.dart';

/// Issues numbered fake tokens and records which ones were released.
class FakeAuthorizer implements GoogleAuthorizer {
  FakeAuthorizer({this.deny = false});

  bool deny;
  Object? releaseError;
  final issued = <String>[];
  final released = <String>[];

  /// Tokens issued and never released.
  List<String> get outstanding =>
      issued.where((t) => !released.contains(t)).toList();

  @override
  Future<String> authorize() async {
    if (deny) throw const DiscoveryProblem.denied();
    final token = 'fake-token-${issued.length}';
    issued.add(token);
    return token;
  }

  @override
  Future<void> release(String token) async {
    released.add(token);
    if (releaseError case final error?) throw error;
  }
}

/// A scripted Firebase Management API.
class FakeApi {
  /// Path (with query) → status and body.
  final routes = <String, (int, Object)>{};
  final requests = <Uri>[];
  final tokens = <String>[];
  Object? failure;

  Future<(int, String)> fetch(Uri uri, String token) async {
    requests.add(uri);
    tokens.add(token);
    if (failure case final error?) throw error;
    final key = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    final (status, body) = routes[key] ?? (404, {});
    return (status, body is String ? body : jsonEncode(body));
  }

  void projects(List<List<Map>> pages) {
    _paged('/v1beta1/projects', 'results', pages);
  }

  void apps(String projectId, List<List<Map>> pages) {
    _paged('/v1beta1/projects/$projectId/androidApps', 'apps', pages);
  }

  void config(String projectId, String appId, String googleServices) {
    routes['/v1beta1/projects/$projectId/androidApps/$appId/config'] = (
      200,
      {
        'configFilename': 'google-services.json',
        'configFileContents': base64.encode(utf8.encode(googleServices)),
      },
    );
  }

  void _paged(String path, String field, List<List<Map>> pages) {
    for (var i = 0; i < pages.length; i++) {
      final query = i == 0 ? 'pageSize=100' : 'pageSize=100&pageToken=p$i';
      routes['$path?$query'] = (
        200,
        {
          field: pages[i],
          if (i + 1 < pages.length) 'nextPageToken': 'p${i + 1}',
        },
      );
    }
  }

  /// One project with the Pawisdom app, behind two pages of each list.
  void standard() {
    projects([
      [
        project('demo-unrelated', '111111111111', 'Unrelated'),
        {'projectId': 'demo-deleted', 'state': 'DELETED'},
      ],
      [project(fixtureProject, fixtureNumber, 'My journal')],
    ]);
    apps(fixtureProject, [
      [
        {'appId': '1:$fixtureNumber:android:aaaa', 'packageName': 'com.other'},
      ],
      [
        {'appId': fixtureAppId, 'packageName': appPackage, 'state': 'ACTIVE'},
      ],
    ]);
    config(fixtureProject, fixtureAppId, googleServices());
  }
}

Map<String, Object?> project(String id, String number, String name) => {
  'projectId': id,
  'projectNumber': number,
  'displayName': name,
  'state': 'ACTIVE',
};

const journal = FirebaseProject(
  projectId: fixtureProject,
  projectNumber: fixtureNumber,
  displayName: 'My journal',
);

const offline = SocketException('offline');
