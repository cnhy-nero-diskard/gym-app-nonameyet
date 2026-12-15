import 'dart:convert';

import 'package:pawisdom/connection/config.dart';

// Test fixtures only: these values follow the formats Firebase uses and
// belong to no real project.
const fixtureProject = 'demo-pawisdom-a';
const fixtureNumber = '123456789012';
const fixtureAppId = '1:123456789012:android:0123456789abcdef';
final fixtureKey = 'AIza${'F' * 35}';

final fixtureConfig = ClientConfig(
  projectId: fixtureProject,
  projectNumber: fixtureNumber,
  appId: fixtureAppId,
  apiKey: fixtureKey,
);

final otherConfig = ClientConfig(
  projectId: 'demo-pawisdom-b',
  projectNumber: '987654321098',
  appId: '1:987654321098:android:fedcba9876543210',
  apiKey: 'AIza${'G' * 35}',
);

Map<String, Object?> client({
  String package = appPackage,
  String? appId = fixtureAppId,
  List<Object?>? keys,
}) => {
  'client_info': {
    'mobilesdk_app_id': ?appId,
    'android_client_info': {'package_name': package},
  },
  'oauth_client': [],
  'api_key':
      keys ??
      [
        {'current_key': fixtureKey},
      ],
};

String googleServices({
  String? projectId = fixtureProject,
  String? projectNumber = fixtureNumber,
  List<Object?>? clients,
}) => jsonEncode({
  'project_info': {
    'project_number': ?projectNumber,
    'project_id': ?projectId,
    'storage_bucket': 'demo.appspot.com',
  },
  'client': clients ?? [client()],
  'configuration_version': '1',
});
