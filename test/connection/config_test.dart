import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/connection/config.dart';

import 'fixtures.dart';

Matcher refuses(String fragment) => throwsA(
  isA<ConfigProblem>().having((p) => p.message, 'message', contains(fragment)),
);

void main() {
  test('reads the four values for the Pawisdom client', () {
    expect(parseGoogleServices(googleServices()), fixtureConfig);
  });

  test('selects the one matching client from a multi-client file', () {
    final source = googleServices(
      clients: [
        client(package: 'com.example.other', appId: otherConfig.appId),
        client(),
        client(package: 'com.example.third', appId: null),
      ],
    );
    expect(parseGoogleServices(source), fixtureConfig);
  });

  test('refuses a file without a client for the package', () {
    final source = googleServices(
      clients: [client(package: 'com.example.other')],
    );
    expect(() => parseGoogleServices(source), refuses('no Android app'));
  });

  test('refuses two clients for the package', () {
    final source = googleServices(clients: [client(), client()]);
    expect(() => parseGoogleServices(source), refuses('more than one'));
  });

  test('refuses malformed files', () {
    for (final source in ['', 'not json', '[]', '"text"', '{"client": 1}']) {
      expect(
        () => parseGoogleServices(source),
        throwsA(isA<ConfigProblem>()),
        reason: source,
      );
    }
  });

  test('names each missing field', () {
    expect(
      () => parseGoogleServices(googleServices(projectId: null)),
      refuses('project_info.project_id'),
    );
    expect(
      () => parseGoogleServices(googleServices(projectNumber: null)),
      refuses('project_info.project_number'),
    );
    expect(
      () => parseGoogleServices(googleServices(clients: [client(appId: null)])),
      refuses('mobilesdk_app_id'),
    );
    expect(
      () => parseGoogleServices(jsonEncode({'client': []})),
      refuses('project_info'),
    );
    expect(
      () => parseGoogleServices(
        jsonEncode({
          'project_info': {
            'project_id': fixtureProject,
            'project_number': fixtureNumber,
          },
        }),
      ),
      refuses('client'),
    );
  });

  test('refuses malformed project IDs and numbers', () {
    for (final id in [
      'Demo-Project',
      'ab',
      '9project',
      'project-',
      'a b c d',
    ]) {
      expect(
        () => parseGoogleServices(googleServices(projectId: id)),
        refuses('project ID'),
        reason: id,
      );
    }
    for (final number in ['12a4', '-1', '0123', '1' * 21]) {
      expect(
        () => parseGoogleServices(googleServices(projectNumber: number)),
        refuses('project number'),
        reason: number,
      );
    }
  });

  test('refuses an app ID that does not carry the project number', () {
    for (final appId in [
      '1:987654321098:android:0123456789abcdef',
      '1:123456789012:ios:0123456789abcdef',
      '1:123456789012:android:',
      '123456789012:android:0123456789abcdef',
      '1:123456789012:android:XYZ',
    ]) {
      expect(
        () => parseGoogleServices(
          googleServices(clients: [client(appId: appId)]),
        ),
        refuses('does not belong'),
        reason: appId,
      );
    }
  });

  test('requires a usable current key', () {
    for (final keys in [
      <Object?>[],
      [{}],
      [
        {'current_key': ''},
      ],
      [
        {'current_key': 'not-a-key'},
      ],
    ]) {
      expect(
        () =>
            parseGoogleServices(googleServices(clients: [client(keys: keys)])),
        refuses('API key'),
        reason: '$keys',
      );
    }
    final source = googleServices(
      clients: [
        client(
          keys: [
            {'current_key': 'old'},
            {'current_key': fixtureKey},
          ],
        ),
      ],
    );
    expect(parseGoogleServices(source).apiKey, fixtureKey);
  });

  test('messages and descriptions never carry the values', () {
    final problems = <ConfigProblem>[];
    for (final source in [
      googleServices(projectId: 'BAD-$fixtureProject'),
      googleServices(clients: [client(appId: '1:999:android:abc')]),
      googleServices(
        clients: [
          client(
            keys: [
              {'current_key': 'AIza-short'},
            ],
          ),
        ],
      ),
    ]) {
      try {
        parseGoogleServices(source);
      } on ConfigProblem catch (p) {
        problems.add(p);
      }
    }
    expect(problems, hasLength(3));
    for (final text in [...problems.map((p) => '$p'), '$fixtureConfig']) {
      for (final value in [fixtureProject, fixtureNumber, fixtureKey, '999']) {
        expect(text, isNot(contains(value)));
      }
    }
  });

  test('saved values are checked as strictly as new ones', () {
    expect(ClientConfig.fromJson(fixtureConfig.toJson()), fixtureConfig);
    for (final field in ['projectId', 'projectNumber', 'appId', 'apiKey']) {
      expect(
        () => ClientConfig.fromJson({...fixtureConfig.toJson()}..remove(field)),
        refuses(field),
      );
    }
    expect(
      () => ClientConfig.fromJson({
        ...fixtureConfig.toJson(),
        'appId': otherConfig.appId,
      }),
      refuses('does not belong'),
    );
  });

  test('discovery results must match the selected project and app', () {
    expect(
      matchSelection(
        fixtureConfig,
        projectId: fixtureProject,
        appId: fixtureAppId,
        projectNumber: fixtureNumber,
      ),
      fixtureConfig,
    );
    for (final (project, app, number) in [
      (otherConfig.projectId, fixtureAppId, fixtureNumber),
      (fixtureProject, otherConfig.appId, fixtureNumber),
      (fixtureProject, fixtureAppId, otherConfig.projectNumber),
    ]) {
      expect(
        () => matchSelection(
          fixtureConfig,
          projectId: project,
          appId: app,
          projectNumber: number,
        ),
        refuses('different project'),
      );
    }
  });
}
