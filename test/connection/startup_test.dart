import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/account.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/record.dart';
import 'package:pawisdom/connection/startup.dart';

import 'fixtures.dart';

/// A launch with fake storage, file picker and Firebase.
class Harness {
  Harness({this.saved = const NoRecord(), List<String?> files = const []})
    : files = [...files];

  SavedRecord saved;
  final List<String?> files;
  final writes = <ConnectionRecord>[];
  final connects = <ClientConfig>[];
  Object? connectError;
  Object? saveError;

  Widget get app => MaterialApp(
    home: Startup(
      journal: (_) => const SignIn(),
      load: () async => saved,
      save: (record) async {
        if (saveError case final error?) throw error;
        writes.add(record);
        saved = Saved(record);
      },
      connect: (config) async {
        connects.add(config);
        if (connectError case final error?) throw error;
      },
      pickFile: () async => files.removeAt(0),
    ),
  );
}

Future<void> choose(WidgetTester tester) async {
  await tester.tap(find.text('Choose google-services.json'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a fresh install shows setup and leaves Firebase alone', (
    tester,
  ) async {
    final h = Harness();
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    expect(find.text('Connect Firebase'), findsOneWidget);
    expect(find.byType(SignIn), findsNothing);
    expect(h.connects, isEmpty);
    expect(h.writes, isEmpty);
  });

  testWidgets('cancelling the file picker changes nothing', (tester) async {
    final h = Harness(files: [null]);
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    await choose(tester);
    expect(find.text('Choose google-services.json'), findsOneWidget);
    expect(h.writes, isEmpty);
    expect(h.connects, isEmpty);
  });

  testWidgets('cancelling the confirmation saves nothing', (tester) async {
    final h = Harness(files: [googleServices()]);
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    await choose(tester);
    expect(find.text('Connect to this project?'), findsOneWidget);
    expect(find.text(fixtureProject), findsOneWidget);
    expect(find.text(fixtureAppId), findsOneWidget);
    expect(find.textContaining(fixtureKey), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Choose google-services.json'), findsOneWidget);
    expect(h.writes, isEmpty);
    expect(h.connects, isEmpty);
  });

  testWidgets('an invalid file explains itself, then a valid file works', (
    tester,
  ) async {
    final h = Harness(
      files: [
        googleServices(clients: [client(package: 'com.example.other')]),
        googleServices(),
      ],
    );
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    await choose(tester);
    expect(
      find.textContaining('no Android app for $appPackage'),
      findsOneWidget,
    );
    expect(h.writes, isEmpty);
    await choose(tester);
    expect(find.text('Connect to this project?'), findsOneWidget);
    expect(find.textContaining('no Android app'), findsNothing);
  });

  testWidgets(
    'confirming saves the project, then asks for a separate email sign-in',
    (tester) async {
      final h = Harness(files: [googleServices()]);
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      await choose(tester);
      expect(h.connects, isEmpty);
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(h.writes, [ConnectionRecord.connect(null, fixtureConfig)]);
      expect(h.connects, [fixtureConfig]);
      expect(find.byType(SignIn), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
    },
  );

  testWidgets('a connection failure offers retry with the same record', (
    tester,
  ) async {
    final h = Harness(files: [googleServices()])
      ..connectError = FirebaseException(plugin: 'app-check', code: 'failed');
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    await choose(tester);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Could not connect to $fixtureProject'), findsOneWidget);
    expect(find.text('Firebase reported: failed.'), findsOneWidget);
    expect(find.byType(SignIn), findsNothing);

    h.connectError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(SignIn), findsOneWidget);
    expect(h.connects, [fixtureConfig, fixtureConfig]);
    expect(h.writes, hasLength(1));
  });

  testWidgets('a failed save connects nothing', (tester) async {
    final h = Harness(files: [googleServices()])
      ..saveError = Exception('disk full');
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    await choose(tester);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save this project. Try again.'),
      findsOneWidget,
    );
    expect(h.connects, isEmpty);
  });

  testWidgets('a connected install reuses its project without setup', (
    tester,
  ) async {
    final h = Harness(
      saved: Saved(ConnectionRecord.connect(null, fixtureConfig)),
    );
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    expect(find.byType(SignIn), findsOneWidget);
    expect(find.text('Connect Firebase'), findsNothing);
    expect(h.connects, [fixtureConfig]);
    expect(h.writes, isEmpty);
  });

  testWidgets('a disconnected install connects a new project', (tester) async {
    final gone = ConnectionRecord.connect(
      null,
      otherConfig,
    ).beginDisconnect().finishDisconnect();
    final h = Harness(saved: Saved(gone), files: [googleServices()]);
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pawisdom is disconnected'), findsOneWidget);
    expect(h.connects, isEmpty);
    await choose(tester);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(h.writes.single.config, fixtureConfig);
    expect(h.connects, [fixtureConfig]);
  });

  testWidgets('an unreadable record opens no project', (tester) async {
    final h = Harness(saved: const Unreadable());
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    expect(find.text('Connection settings are unreadable'), findsOneWidget);
    expect(find.text('Choose google-services.json'), findsNothing);
    expect(h.connects, isEmpty);
  });

  testWidgets('setup waits while the connection starts', (tester) async {
    final started = Completer<void>();
    final h = Harness(files: [googleServices()]);
    await tester.pumpWidget(
      MaterialApp(
        home: Startup(
          journal: (_) => const SignIn(),
          load: () async => const NoRecord(),
          save: (record) async => h.writes.add(record),
          connect: (_) => started.future,
          pickFile: () async => h.files.removeAt(0),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await choose(tester);
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(SignIn), findsNothing);
    started.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SignIn), findsOneWidget);
  });
}
