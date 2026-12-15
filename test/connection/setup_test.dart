import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/discovery.dart';
import 'package:pawisdom/connection/setup.dart';

import 'discovery_fakes.dart';
import 'fixtures.dart';

void main() {
  late FakeAuthorizer google;
  late FakeApi api;
  late List<ClientConfig> confirmed;
  setUp(() {
    google = FakeAuthorizer();
    api = FakeApi()..standard();
    confirmed = [];
  });

  Widget setup({StartDiscovery? start}) => MaterialApp(
    home: Setup(
      onConfirmed: (config) async => confirmed.add(config),
      pickFile: () async => googleServices(),
      startDiscovery:
          start ?? () => DiscoverySession.start(google, fetch: api.fetch),
    ),
  );

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('asks for Google access only on tap and explains it', (
    tester,
  ) async {
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    expect(google.issued, isEmpty);
    expect(find.textContaining('read-only access to every Firebase'), findsOne);
    expect(find.textContaining('myaccount.google.com/permissions'), findsOne);
  });

  testWidgets('a chosen project is confirmed with its identity', (
    tester,
  ) async {
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    expect(find.text('Unrelated'), findsOneWidget);
    expect(google.outstanding, hasLength(1));
    await tap(tester, 'My journal');
    expect(google.outstanding, isEmpty);
    expect(find.text('Connect to this project?'), findsOneWidget);
    expect(find.text('My journal'), findsOneWidget);
    expect(find.text(fixtureProject), findsOneWidget);
    expect(confirmed, isEmpty);
    await tap(tester, 'Connect');
    expect(confirmed, [fixtureConfig]);
  });

  testWidgets('denial explains itself and offers retry and file import', (
    tester,
  ) async {
    google.deny = true;
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    expect(find.text(const DiscoveryProblem.denied().message), findsOneWidget);
    expect(find.text('Try Google again'), findsOneWidget);
    expect(find.text('Choose google-services.json'), findsOneWidget);

    google.deny = false;
    await tap(tester, 'Try Google again');
    expect(find.text('Choose your Pawisdom project'), findsOneWidget);
    expect(confirmed, isEmpty);
  });

  testWidgets('a project without the app offers retry and file import', (
    tester,
  ) async {
    api.apps(fixtureProject, [[]]);
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    await tap(tester, 'My journal');
    expect(find.text(const DiscoveryProblem.noApp().message), findsOneWidget);
    expect(find.text('Try Google again'), findsOneWidget);
    expect(google.outstanding, isEmpty);

    await tap(tester, 'Choose google-services.json');
    expect(find.text('Connect to this project?'), findsOneWidget);
    expect(confirmed, isEmpty);
  });

  testWidgets('a mismatched config is refused before confirmation', (
    tester,
  ) async {
    api.config(
      fixtureProject,
      fixtureAppId,
      googleServices(projectId: 'demo-other-project'),
    );
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    await tap(tester, 'My journal');
    expect(find.text(const ConfigProblem.mismatch().message), findsOneWidget);
    expect(find.text('Connect to this project?'), findsNothing);
    expect(google.outstanding, isEmpty);
  });

  testWidgets('cancelling the project list releases the token', (tester) async {
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    await tap(tester, 'Cancel');
    expect(google.outstanding, isEmpty);
    expect(find.text('Find my projects with Google'), findsOneWidget);
    expect(confirmed, isEmpty);
  });

  testWidgets('cancelling the confirmation saves nothing', (tester) async {
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    await tap(tester, 'My journal');
    await tap(tester, 'Cancel');
    expect(confirmed, isEmpty);
    expect(google.outstanding, isEmpty);
  });

  testWidgets('leaving setup mid-request releases the late token', (
    tester,
  ) async {
    final listing = Completer<void>();
    await tester.pumpWidget(
      setup(
        start: () async {
          final opened = await DiscoverySession.start(google, fetch: api.fetch);
          await listing.future;
          return opened;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find my projects with Google'));
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: Text('elsewhere')));
    listing.complete();
    await tester.pumpAndSettle();
    expect(google.issued, hasLength(1));
    expect(google.outstanding, isEmpty);
  });

  testWidgets('leaving setup with the project list open releases the token', (
    tester,
  ) async {
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    expect(google.outstanding, hasLength(1));
    await tester.pumpWidget(const MaterialApp(home: Text('elsewhere')));
    await tester.pumpAndSettle();
    expect(google.outstanding, isEmpty);
  });

  testWidgets('an outage during selection releases the token', (tester) async {
    await tester.pumpWidget(setup());
    await tester.pumpAndSettle();
    await tap(tester, 'Find my projects with Google');
    api.failure = offline;
    await tap(tester, 'My journal');
    expect(find.text(const DiscoveryProblem.network().message), findsOneWidget);
    expect(google.outstanding, isEmpty);
  });
}
