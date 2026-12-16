import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/discovery.dart';

import 'discovery_fakes.dart';
import 'fixtures.dart';

Matcher fails(DiscoveryProblem problem) => throwsA(
  isA<DiscoveryProblem>().having((p) => p.message, 'message', problem.message),
);

void main() {
  late FakeAuthorizer google;
  late FakeApi api;
  setUp(() {
    google = FakeAuthorizer();
    api = FakeApi();
  });

  Future<(DiscoverySession, List<FirebaseProject>)> start() =>
      DiscoverySession.start(google, fetch: api.fetch);

  test('denial stops before any request and holds no token', () async {
    google.deny = true;
    await expectLater(start(), fails(const DiscoveryProblem.denied()));
    expect(api.requests, isEmpty);
    expect(google.issued, isEmpty);
  });

  test('pages through projects and apps, then decodes getConfig', () async {
    api.standard();
    final (session, projects) = await start();
    expect(projects.map((p) => p.projectId), [
      'demo-unrelated',
      fixtureProject,
    ]);
    expect(session.isOpen, isTrue);
    expect(google.outstanding, hasLength(1));

    final found = await session.select(projects.last);
    expect(found.config, fixtureConfig);
    expect(found.displayName, 'My journal');
    expect(session.isOpen, isFalse);
    expect(google.outstanding, isEmpty);
    expect(api.requests.map((u) => u.queryParameters['pageToken']), [
      null,
      'p1',
      null,
      'p1',
      null,
    ]);
    expect(
      api.requests.last.path,
      endsWith('/androidApps/$fixtureAppId/config'),
    );
    for (final uri in api.requests) {
      expect(uri.host, 'firebase.googleapis.com');
      expect(uri.toString(), isNot(contains('fake-token')));
    }
    expect(api.tokens.toSet(), {'fake-token-0'});
  });

  test('a project without the Pawisdom app releases the token', () async {
    api.standard();
    api.apps(fixtureProject, [
      [
        {'appId': '1:$fixtureNumber:android:aaaa', 'packageName': 'com.other'},
      ],
    ]);
    final (session, projects) = await start();
    await expectLater(
      session.select(projects.last),
      fails(const DiscoveryProblem.noApp()),
    );
    expect(google.outstanding, isEmpty);

    api.apps(fixtureProject, [[]]);
    final (again, _) = await start();
    await expectLater(
      again.select(journal),
      fails(const DiscoveryProblem.noApp()),
    );
    expect(google.outstanding, isEmpty);
  });

  test('a config for another project or app is refused', () async {
    for (final source in [
      googleServices(projectId: 'demo-other-project'),
      googleServices(
        projectNumber: otherConfig.projectNumber,
        clients: [client(appId: otherConfig.appId)],
      ),
      googleServices(clients: [client(appId: '1:$fixtureNumber:android:bbbb')]),
    ]) {
      api.standard();
      api.config(fixtureProject, fixtureAppId, source);
      final (session, _) = await start();
      await expectLater(
        session.select(journal),
        throwsA(isA<ConfigProblem>()),
        reason: source,
      );
      expect(google.outstanding, isEmpty);
    }
  });

  test('malformed responses are refused and release the token', () async {
    final broken = <void Function()>[
      () =>
          api.routes['/v1beta1/projects/$fixtureProject/androidApps/'
              '$fixtureAppId/config'] = (
            200,
            {'configFileContents': '%%%'},
          ),
      () =>
          api.routes['/v1beta1/projects/$fixtureProject/androidApps/'
              '$fixtureAppId/config'] = (
            200,
            {'configFilename': 'google-services.json'},
          ),
      () =>
          api.routes['/v1beta1/projects/$fixtureProject/androidApps/'
              '$fixtureAppId/config'] = (
            200,
            'not json',
          ),
      () =>
          api.routes['/v1beta1/projects/$fixtureProject/androidApps?'
              'pageSize=100'] = (
            200,
            {'apps': 'none'},
          ),
    ];
    for (final breakIt in broken) {
      api.standard();
      breakIt();
      final (session, _) = await start();
      await expectLater(
        session.select(journal),
        fails(const DiscoveryProblem.malformed()),
      );
      expect(google.outstanding, isEmpty);
    }
  });

  test('a repeating page token stops instead of looping', () async {
    api.routes['/v1beta1/projects?pageSize=100'] = (
      200,
      {
        'results': [project(fixtureProject, fixtureNumber, 'A')],
        'nextPageToken': 'p1',
      },
    );
    api.routes['/v1beta1/projects?pageSize=100&pageToken=p1'] = (
      200,
      {'results': [], 'nextPageToken': 'p1'},
    );
    await expectLater(start(), fails(const DiscoveryProblem.malformed()));
    expect(google.outstanding, isEmpty);
  });

  test('refusals, outages and empty accounts release the token', () async {
    api.routes['/v1beta1/projects?pageSize=100'] = (403, {});
    await expectLater(start(), fails(const DiscoveryProblem.refused()));

    api.routes['/v1beta1/projects?pageSize=100'] = (503, {});
    await expectLater(start(), fails(const DiscoveryProblem.network()));

    api.projects([[]]);
    await expectLater(start(), fails(const DiscoveryProblem.noProjects()));

    api.failure = offline;
    await expectLater(start(), fails(const DiscoveryProblem.network()));

    expect(google.issued, hasLength(4));
    expect(google.outstanding, isEmpty);
  });

  test('a failed release still drops the token reference', () async {
    api.standard();
    google.releaseError = Exception('play services busy');
    final (session, _) = await start();
    await session.close();
    expect(session.isOpen, isFalse);
    await session.close();
    expect(google.released, ['fake-token-0']);
    expect(() => session.select(journal), throwsStateError);
  });
}
