import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';

import 'config.dart';

/// Read-only access to the Firebase projects the user can open.
const firebaseReadonly = 'https://www.googleapis.com/auth/firebase.readonly';

/// Why discovery stopped. Messages never include tokens or configuration.
class DiscoveryProblem implements Exception {
  const DiscoveryProblem._(this.message);
  const DiscoveryProblem.denied()
    : this._('Google access was not granted. Nothing was saved.');
  const DiscoveryProblem.unavailable()
    : this._(
        'Google sign-in is unavailable on this device right now. '
        'You can choose a google-services.json file instead.',
      );
  const DiscoveryProblem.refused()
    : this._(
        'Google refused access to the Firebase Management API for this '
        'account. Check that the account can open the project.',
      );
  const DiscoveryProblem.network()
    : this._('Could not reach Firebase. Check your connection and try again.');
  const DiscoveryProblem.noProjects()
    : this._('This Google account cannot open any Firebase projects.');
  const DiscoveryProblem.noApp()
    : this._(
        'This project has no Android app for $appPackage. Register the app '
        'in the Firebase console, then try again.',
      );
  const DiscoveryProblem.malformed()
    : this._('Firebase sent a response Pawisdom could not read.');

  final String message;

  @override
  String toString() => message;
}

/// Grants and releases short-lived Google access tokens for [firebaseReadonly].
abstract interface class GoogleAuthorizer {
  /// Asks for access on the user's tap. Throws [DiscoveryProblem.denied] when
  /// the user declines or cancels.
  Future<String> authorize();

  /// Removes [token] from the device's token cache.
  Future<void> release(String token);
}

/// Authorizes through Google Play services, without an offline grant.
class PlatformAuthorizer implements GoogleAuthorizer {
  const PlatformAuthorizer();

  static Future<void>? _initialized;

  @override
  Future<String> authorize() async {
    try {
      await (_initialized ??= GoogleSignIn.instance.initialize());
      final grant = await GoogleSignIn.instance.authorizationClient
          .authorizeScopes(const [firebaseReadonly]);
      return grant.accessToken;
    } on GoogleSignInException catch (e) {
      throw switch (e.code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted =>
          const DiscoveryProblem.denied(),
        _ => const DiscoveryProblem.unavailable(),
      };
    }
  }

  @override
  Future<void> release(String token) => GoogleSignIn
      .instance
      .authorizationClient
      .clearAuthorizationToken(accessToken: token);
}

/// One authenticated GET: the response status and body.
typedef Fetch = Future<(int, String)> Function(Uri uri, String token);

Future<(int, String)> httpFetch(Uri uri, String token) async {
  const timeout = Duration(seconds: 20);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    return await () async {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close();
      return (response.statusCode, await utf8.decoder.bind(response).join());
    }().timeout(timeout);
  } finally {
    client.close(force: true);
  }
}

class FirebaseProject {
  const FirebaseProject({
    required this.projectId,
    required this.projectNumber,
    required this.displayName,
  });
  final String projectId;
  final String projectNumber;
  final String displayName;
}

class AndroidApp {
  const AndroidApp({required this.appId, required this.packageName});
  final String appId;
  final String packageName;
}

/// The configuration discovery found, with the project's display name.
class Discovered {
  const Discovered(this.config, this.displayName);
  final ClientConfig config;
  final String displayName;
}

/// The Firebase Management API calls discovery needs, read-only.
class ManagementApi {
  ManagementApi(this._fetch, this._token);

  final Fetch _fetch;
  final String _token;

  static const _host = 'firebase.googleapis.com';
  static const _maxPages = 50;

  Future<Map> _get(List<String> path, [Map<String, String>? query]) async {
    final (int, String) response;
    try {
      response = await _fetch(
        Uri.https(_host, ['v1beta1', ...path].join('/'), query),
        _token,
      );
    } on IOException {
      throw const DiscoveryProblem.network();
    } on TimeoutException {
      throw const DiscoveryProblem.network();
    }
    final (status, body) = response;
    if (status == 401 || status == 403) throw const DiscoveryProblem.refused();
    if (status != 200) throw const DiscoveryProblem.network();
    try {
      final json = jsonDecode(body);
      if (json is Map) return json;
    } on FormatException {
      // Reported below.
    }
    throw const DiscoveryProblem.malformed();
  }

  /// Follows nextPageToken through every page of [field].
  Future<List<Map>> _pages(List<String> path, String field) async {
    final items = <Map>[];
    final seen = <String>{};
    String? page;
    for (var count = 0; ; count++) {
      if (count == _maxPages) throw const DiscoveryProblem.malformed();
      final json = await _get(path, {'pageSize': '100', 'pageToken': ?page});
      final batch = json[field] ?? const [];
      if (batch is! List) throw const DiscoveryProblem.malformed();
      items.addAll(batch.whereType<Map>());
      final next = json['nextPageToken'];
      if (next is! String || next.isEmpty) return items;
      if (!seen.add(next)) throw const DiscoveryProblem.malformed();
      page = next;
    }
  }

  Future<List<FirebaseProject>> projects() async => [
    for (final p in await _pages(['projects'], 'results'))
      if (p['projectId'] case final String id)
        if (p['state'] == null || p['state'] == 'ACTIVE')
          FirebaseProject(
            projectId: id,
            projectNumber: '${p['projectNumber'] ?? ''}',
            displayName: (p['displayName'] as String?) ?? id,
          ),
  ];

  Future<List<AndroidApp>> androidApps(String projectId) async => [
    for (final a in await _pages([
      'projects',
      projectId,
      'androidApps',
    ], 'apps'))
      if ((a['appId'], a['packageName']) case (
        final String appId,
        final String package,
      ))
        if (a['state'] == null || a['state'] == 'ACTIVE')
          AndroidApp(appId: appId, packageName: package),
  ];

  /// Decodes the app's google-services.json through the shared parser.
  Future<ClientConfig> config(String projectId, String appId) async {
    final json = await _get([
      'projects',
      projectId,
      'androidApps',
      appId,
      'config',
    ]);
    final contents = json['configFileContents'];
    if (contents is! String) throw const DiscoveryProblem.malformed();
    final String source;
    try {
      source = utf8.decode(base64.decode(contents));
    } on FormatException {
      throw const DiscoveryProblem.malformed();
    }
    return parseGoogleServices(source);
  }
}

/// One discovery attempt. Its token lives only in memory, and [close] runs
/// on every exit: success, failure and cancellation.
class DiscoverySession {
  DiscoverySession._(this._authorizer, this._fetch, this._token);

  /// Asks for access, then lists the projects the account can open.
  static Future<(DiscoverySession, List<FirebaseProject>)> start(
    GoogleAuthorizer authorizer, {
    Fetch fetch = httpFetch,
  }) async {
    final token = await authorizer.authorize();
    final session = DiscoverySession._(authorizer, fetch, token);
    try {
      final projects = await session._api.projects();
      if (projects.isEmpty) throw const DiscoveryProblem.noProjects();
      return (session, projects);
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  final GoogleAuthorizer _authorizer;
  final Fetch _fetch;
  String? _token;

  bool get isOpen => _token != null;

  ManagementApi get _api {
    final token = _token;
    if (token == null) throw StateError('Discovery session closed');
    return ManagementApi(_fetch, token);
  }

  /// Retrieves [project]'s configuration for the Pawisdom package and checks
  /// it against the selection. Closes the session whatever the outcome.
  Future<Discovered> select(FirebaseProject project) async {
    try {
      final api = _api;
      final apps = (await api.androidApps(project.projectId))
          .where((a) => a.packageName == appPackage)
          .toList();
      if (apps.isEmpty) throw const DiscoveryProblem.noApp();
      if (apps.length > 1) throw const ConfigProblem.ambiguous();
      final app = apps.single;
      final config = matchSelection(
        await api.config(project.projectId, app.appId),
        projectId: project.projectId,
        appId: app.appId,
        projectNumber: project.projectNumber.isEmpty
            ? null
            : project.projectNumber,
      );
      return Discovered(config, project.displayName);
    } finally {
      await close();
    }
  }

  /// Drops the token and clears it from the device cache. Safe to repeat.
  Future<void> close() async {
    final token = _token;
    _token = null;
    if (token == null) return;
    try {
      await _authorizer.release(token);
    } catch (_) {
      // The reference is gone either way; the cached token expires on its own.
    }
  }
}
