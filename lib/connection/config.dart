import 'dart:convert';

/// The Android package every Firebase client configuration must target.
const appPackage = 'dev.diskard.pawisdom';

final _projectId = RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$');
final _projectNumber = RegExp(r'^[1-9][0-9]{0,19}$');
final _apiKey = RegExp(r'^AIza[0-9A-Za-z_-]{35}$');

/// The four values Pawisdom keeps from a Firebase Android client configuration.
///
/// They come from a google-services.json file or from the Firebase Management
/// API, and both sources go through [parseGoogleServices].
class ClientConfig {
  const ClientConfig({
    required this.projectId,
    required this.projectNumber,
    required this.appId,
    required this.apiKey,
  });

  final String projectId;
  final String projectNumber;
  final String appId;
  final String apiKey;

  Map<String, String> toJson() => {
    'projectId': projectId,
    'projectNumber': projectNumber,
    'appId': appId,
    'apiKey': apiKey,
  };

  /// Reads a saved configuration, checking it as strictly as a new one.
  static ClientConfig fromJson(Object? json) {
    if (json is! Map) throw const ConfigProblem.malformed();
    String field(String name) {
      final value = json[name];
      if (value is! String || value.isEmpty) {
        throw ConfigProblem.missing(name);
      }
      return value;
    }

    return _checked(
      projectId: field('projectId'),
      projectNumber: field('projectNumber'),
      appId: field('appId'),
      apiKey: field('apiKey'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClientConfig &&
      other.projectId == projectId &&
      other.projectNumber == projectNumber &&
      other.appId == appId &&
      other.apiKey == apiKey;

  @override
  int get hashCode => Object.hash(projectId, projectNumber, appId, apiKey);

  /// Never prints the values, so a stray log can't expose them.
  @override
  String toString() => 'ClientConfig(<redacted>)';
}

/// Why a configuration was refused. Messages never include the values.
class ConfigProblem implements Exception {
  const ConfigProblem._(this.message);
  const ConfigProblem.malformed()
    : this._('This file is not a valid google-services.json file.');
  ConfigProblem.missing(String field)
    : this._('The configuration has no value for $field.');
  const ConfigProblem.projectId()
    : this._('The configuration has an invalid project ID.');
  const ConfigProblem.projectNumber()
    : this._('The configuration has an invalid project number.');
  const ConfigProblem.noClient()
    : this._(
        'The configuration has no Android app for $appPackage. '
        'Register the app in the Firebase project, then download the file again.',
      );
  const ConfigProblem.ambiguous()
    : this._(
        'The configuration lists more than one Android app for $appPackage.',
      );
  const ConfigProblem.appId()
    : this._(
        'The Android app ID does not belong to this project. '
        'Download the file again from the Firebase console.',
      );
  const ConfigProblem.apiKey()
    : this._('The configuration has no usable API key for $appPackage.');
  const ConfigProblem.mismatch()
    : this._(
        'Firebase returned a configuration for a different project or app. '
        'Nothing was saved.',
      );

  final String message;

  @override
  String toString() => message;
}

ClientConfig _checked({
  required String projectId,
  required String projectNumber,
  required String appId,
  required String apiKey,
}) {
  if (!_projectId.hasMatch(projectId)) throw const ConfigProblem.projectId();
  if (!_projectNumber.hasMatch(projectNumber)) {
    throw const ConfigProblem.projectNumber();
  }
  final app = RegExp('^1:${RegExp.escape(projectNumber)}:android:[0-9a-f]+\$');
  if (!app.hasMatch(appId)) throw const ConfigProblem.appId();
  if (!_apiKey.hasMatch(apiKey)) throw const ConfigProblem.apiKey();
  return ClientConfig(
    projectId: projectId,
    projectNumber: projectNumber,
    appId: appId,
    apiKey: apiKey,
  );
}

/// Parses google-services.json [source] and selects its one client for
/// [package]. Throws a [ConfigProblem] when the file is malformed, incomplete,
/// ambiguous or inconsistent.
ClientConfig parseGoogleServices(String source, {String package = appPackage}) {
  final Object? json;
  try {
    json = jsonDecode(source);
  } on FormatException {
    throw const ConfigProblem.malformed();
  }
  if (json is! Map) throw const ConfigProblem.malformed();
  final info = json['project_info'];
  if (info is! Map) throw ConfigProblem.missing('project_info');
  final projectId = info['project_id'];
  if (projectId is! String || projectId.isEmpty) {
    throw ConfigProblem.missing('project_info.project_id');
  }
  final projectNumber = info['project_number'];
  if (projectNumber is! String || projectNumber.isEmpty) {
    throw ConfigProblem.missing('project_info.project_number');
  }
  final clients = json['client'];
  if (clients is! List) throw ConfigProblem.missing('client');
  final matching = [
    for (final client in clients)
      if (client is Map &&
          _path(client, [
                'client_info',
                'android_client_info',
                'package_name',
              ]) ==
              package)
        client,
  ];
  if (matching.isEmpty) throw const ConfigProblem.noClient();
  if (matching.length > 1) throw const ConfigProblem.ambiguous();
  final client = matching.single;
  final appId = _path(client, ['client_info', 'mobilesdk_app_id']);
  if (appId is! String || appId.isEmpty) {
    throw ConfigProblem.missing('client_info.mobilesdk_app_id');
  }
  final keys = client['api_key'];
  final apiKey = keys is List
      ? keys
            .whereType<Map>()
            .map((k) => k['current_key'])
            .whereType<String>()
            .where(_apiKey.hasMatch)
            .firstOrNull
      : null;
  return _checked(
    projectId: projectId,
    projectNumber: projectNumber,
    appId: appId,
    apiKey: apiKey ?? '',
  );
}

/// Checks that a configuration retrieved through discovery belongs to the
/// project and app the user selected.
ClientConfig matchSelection(
  ClientConfig config, {
  required String projectId,
  required String appId,
  String? projectNumber,
}) {
  if (config.projectId != projectId ||
      config.appId != appId ||
      (projectNumber != null && config.projectNumber != projectNumber)) {
    throw const ConfigProblem.mismatch();
  }
  return config;
}

Object? _path(Map map, List<String> keys) {
  Object? value = map;
  for (final key in keys) {
    if (value is! Map) return null;
    value = value[key];
  }
  return value;
}
