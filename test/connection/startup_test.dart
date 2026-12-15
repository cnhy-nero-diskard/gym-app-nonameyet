import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/account.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/record.dart';
import 'package:pawisdom/connection/session.dart';
import 'package:pawisdom/connection/services.dart';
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
  final cleanups = <ConnectionRecord>[];
  int restarts = 0;
  Object? connectError;
  Object? pendingError;
  int pendingWaits = 0;
  Object? saveError;
  Object? cleanupError;
  bool legacy = false;
  Object? legacyError;
  ClientConfig? compiled;
  Completer<void>? sync;
  Object? migrateError;
  final migrations = <ConnectionRecord>[];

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
      session: (record) => ConnectionSession(
        record: record,
        save: (record) async {
          writes.add(record);
          saved = Saved(record);
        },
        waitForPendingWrites: () async {
          pendingWaits++;
          if (pendingError case final error?) throw error;
        },
        restart: () async => restarts++,
      ),
      cleanup: (record) async {
        cleanups.add(record);
        if (cleanupError case final error?) throw error;
        restarts++;
      },
      restart: () async => restarts++,
      compiled: compiled,
      legacy: () async {
        if (legacyError case final error?) throw error;
        return legacy;
      },
      migrate: (record) async {
        migrations.add(record);
        if (migrateError case final error?) throw error;
        await sync?.future;
        final connected = record.completeMigration();
        writes.add(connected);
        saved = Saved(connected);
        return connected;
      },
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
      expect(h.writes, [
        ConnectionRecord.connect(null, fixtureConfig),
        ConnectionRecord.connect(null, fixtureConfig).markJournalOpened(),
      ]);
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
    expect(h.writes, hasLength(2));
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
      saved: Saved(
        ConnectionRecord.connect(null, fixtureConfig).markJournalOpened(),
      ),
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
    ).markJournalOpened().beginDisconnect().finishDisconnect();
    final h = Harness(saved: Saved(gone), files: [googleServices()]);
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pawisdom is disconnected'), findsOneWidget);
    expect(h.connects, isEmpty);
    await choose(tester);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(h.writes.last.config, fixtureConfig);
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
          legacy: () async => false,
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

  testWidgets('a disconnecting launch finishes cleanup before anything else', (
    tester,
  ) async {
    final disconnecting = ConnectionRecord.connect(
      null,
      fixtureConfig,
    ).markJournalOpened().beginDisconnect();
    final h = Harness(saved: Saved(disconnecting));
    await tester.pumpWidget(h.app);
    await tester.pump();
    expect(find.text('Finishing disconnect'), findsOneWidget);
    await tester.pump();
    expect(h.cleanups, [disconnecting]);
    expect(h.restarts, 1);
    expect(h.connects, isEmpty);
    expect(find.byType(SignIn), findsNothing);
    expect(find.text('Connect Firebase'), findsNothing);
  });

  testWidgets('a failed cleanup opens nothing and offers a restart', (
    tester,
  ) async {
    final h = Harness(
      saved: Saved(
        ConnectionRecord.connect(
          null,
          fixtureConfig,
        ).markJournalOpened().beginDisconnect(),
      ),
    )..cleanupError = Exception('busy');
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    expect(find.text('Could not finish disconnecting'), findsOneWidget);
    expect(h.connects, isEmpty);
    await tester.tap(find.text('Restart and try again'));
    expect(h.restarts, 1);
  });

  testWidgets('an old uncertain disconnect resumes without blocking recovery', (
    tester,
  ) async {
    final oldDisconnecting = ConnectionRecord.fromJson(
      Map<String, Object?>.from(
          ConnectionRecord.migrate(
            null,
            fixtureConfig,
          ).completeMigration().beginDisconnect().toJson(),
        )
        ..remove('persistenceSafetyEstablished')
        ..remove('journalOpened'),
    );
    final h = Harness(saved: Saved(oldDisconnecting));
    await tester.pumpWidget(h.app);
    await tester.pump();
    await tester.pump();

    expect(find.text('Finishing disconnect'), findsOneWidget);
    expect(h.connects, isEmpty);
    expect(h.cleanups, [oldDisconnecting]);
    expect(h.restarts, 1);
  });

  testWidgets('migration completion distinguishes active and legacy queues', (
    tester,
  ) async {
    final h = Harness()
      ..compiled = fixtureConfig
      ..sync = Completer<void>();
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start the move'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Moving $fixtureProject'), findsOneWidget);
    expect(find.textContaining('signed-in account’s changes'), findsOneWidget);
    expect(find.textContaining('accounts already signed out'), findsOneWidget);
    h.sync!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot verify queued changes'), findsOneWidget);
    expect(
      find.textContaining('preserves this project’s Firestore cache'),
      findsOneWidget,
    );
  });

  for (final failure in [
    FirebaseException(plugin: 'core', code: 'initialize-failed'),
    const OptionsMismatch(),
  ]) {
    testWidgets('a pre-bind $failure can restart into a different project', (
      tester,
    ) async {
      final otherFile = googleServices(
        projectId: otherConfig.projectId,
        projectNumber: otherConfig.projectNumber,
        clients: [
          client(
            appId: otherConfig.appId,
            keys: [
              {'current_key': otherConfig.apiKey},
            ],
          ),
        ],
      );
      final h = Harness(files: [googleServices()])..connectError = failure;
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      await choose(tester);
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use a different project'));
      await tester.pumpAndSettle();
      expect(find.text('Disconnect $fixtureProject?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(h.writes.map((r) => r.phase), [
        ConnectionPhase.connected,
        ConnectionPhase.disconnected,
      ]);
      expect(h.pendingWaits, 0, reason: 'the journal never opened');
      expect(h.restarts, 1);

      h.connectError = null;
      h.files.add(otherFile);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      await choose(tester);
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(h.connects, [fixtureConfig, otherConfig]);
      expect(find.byType(SignIn), findsOneWidget);
    });
  }

  testWidgets('an established unbound connection preserves its cache', (
    tester,
  ) async {
    final existing = ConnectionRecord.connect(
      null,
      fixtureConfig,
    ).markJournalOpened();
    final h = Harness(saved: Saved(existing))
      ..connectError = const OptionsMismatch()
      ..pendingError = StateError('services are not bound');
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use a different project'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }

    expect(h.pendingWaits, 1, reason: 'established data keeps the barrier');
    expect((h.saved as Saved).record, existing);
    expect(h.restarts, 0);
    expect(h.cleanups, isEmpty);
    expect(
      find.textContaining('kept the project and local data'),
      findsOneWidget,
    );
  });

  testWidgets('a repaired connection can still switch projects', (
    tester,
  ) async {
    final h = Harness(
      saved: Saved(
        ConnectionRecord.connect(null, fixtureConfig).markJournalOpened(),
      ),
    )..connectError = FirebaseException(plugin: 'app-check', code: 'failed');
    await tester.pumpWidget(h.app);
    await tester.pumpAndSettle();
    h.connectError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(SignIn), findsOneWidget);
    expect(h.connects, [fixtureConfig, fixtureConfig]);
    expect(find.text('Use a different project'), findsOneWidget);
    await tester.tap(find.text('Use a different project'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(h.writes.single.phase, ConnectionPhase.disconnecting);
    expect(h.restarts, 1);
  });

  group('public build', () {
    testWidgets('gates legacy state and touches nothing', (tester) async {
      final h = Harness()..legacy = true;
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(
        find.text('Finish moving from your personal build'),
        findsOneWidget,
      );
      expect(find.text('Connect Firebase'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(h.connects, isEmpty);
      expect(h.writes, isEmpty);
      expect(h.migrations, isEmpty);
    });

    testWidgets('gates when it cannot tell whether legacy state exists', (
      tester,
    ) async {
      final h = Harness()..legacyError = Exception('unreadable');
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(
        find.text('Finish moving from your personal build'),
        findsOneWidget,
      );
      expect(h.connects, isEmpty);
    });

    testWidgets('gates a migration a transition build started', (tester) async {
      final h = Harness(
        saved: Saved(ConnectionRecord.migrate(null, fixtureConfig)),
      );
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(
        find.text('Finish moving from your personal build'),
        findsOneWidget,
      );
      expect(h.connects, isEmpty);
      expect(h.migrations, isEmpty);
      expect(h.writes, isEmpty);
    });

    testWidgets('opens a migrated connection like any other', (tester) async {
      final h = Harness(
        saved: Saved(
          ConnectionRecord.migrate(null, fixtureConfig).completeMigration(),
        ),
      )..legacy = true;
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(find.byType(SignIn), findsOneWidget);
      expect(h.connects, [fixtureConfig]);
    });
  });

  group('transition build', () {
    testWidgets('migrates only after confirmation, then opens the journal', (
      tester,
    ) async {
      final sync = Completer<void>();
      final h = Harness()
        ..compiled = fixtureConfig
        ..sync = sync;
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(find.text('Keep $fixtureProject after updating'), findsOneWidget);
      expect(h.writes, isEmpty);
      expect(h.connects, isEmpty);

      await tester.tap(find.text('Start the move'));
      await tester.tap(find.text('Start the move'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Moving $fixtureProject'), findsOneWidget);
      expect(h.migrations, hasLength(1), reason: 'a second tap starts nothing');
      expect(h.writes.map((r) => r.phase), [ConnectionPhase.migrating]);
      expect(h.writes.single.importedCompiled, isTrue);

      sync.complete();
      await tester.pumpAndSettle();
      expect(find.text('The move is complete'), findsOneWidget);
      expect(h.writes.map((r) => r.phase), [
        ConnectionPhase.migrating,
        ConnectionPhase.connected,
      ]);
      expect(find.byType(SignIn), findsNothing);

      await tester.tap(find.text('Open journal'));
      await tester.pumpAndSettle();
      expect(find.byType(SignIn), findsOneWidget);
      expect(h.connects, [fixtureConfig]);
    });

    testWidgets('resumes a migration with its own configuration', (
      tester,
    ) async {
      final started = ConnectionRecord.migrate(null, otherConfig);
      final h = Harness(saved: Saved(started))..compiled = fixtureConfig;
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(find.text('Keep $fixtureProject after updating'), findsNothing);
      expect(h.migrations, [started]);
      expect(find.text('The move is complete'), findsOneWidget);
      expect((h.saved as Saved).record.config, otherConfig);
    });

    testWidgets('retries a failed migration step', (tester) async {
      final started = ConnectionRecord.migrate(null, fixtureConfig);
      final h = Harness(saved: Saved(started))
        ..compiled = fixtureConfig
        ..migrateError = FirebaseException(plugin: 'core', code: 'offline');
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(find.text('The move has not finished'), findsOneWidget);
      expect(find.text('Firebase reported: offline.'), findsOneWidget);
      h.migrateError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(h.migrations, [started, started]);
      expect(find.text('The move is complete'), findsOneWidget);
    });

    testWidgets('native migration persistence failures retry after restart', (
      tester,
    ) async {
      final h = Harness()
        ..compiled = fixtureConfig
        ..migrateError = PlatformException(
          code: 'persistence',
          message: 'could not durably save',
        );
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start the move'));
      await tester.pumpAndSettle();
      expect(find.text('Restart and retry'), findsOneWidget);
      await tester.tap(find.text('Restart and retry'));
      await tester.pumpAndSettle();
      expect(h.restarts, 1);
      expect(h.migrations, hasLength(1));
      expect((h.saved as Saved).record.phase, ConnectionPhase.migrating);

      h.migrateError = null;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(h.migrations, hasLength(2));
      expect((h.saved as Saved).record.phase, ConnectionPhase.connected);
      expect(find.text('The move is complete'), findsOneWidget);
    });

    testWidgets('a failed first save leaves nothing to resume', (tester) async {
      final h = Harness()
        ..compiled = fixtureConfig
        ..saveError = Exception('disk full');
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start the move'));
      await tester.pumpAndSettle();
      expect(find.text('The move has not finished'), findsOneWidget);
      expect(h.migrations, isEmpty);
      h.saveError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(h.writes.first.phase, ConnectionPhase.migrating);
      expect(find.text('The move is complete'), findsOneWidget);
    });

    testWidgets('never imports again after an explicit disconnect', (
      tester,
    ) async {
      final disconnected = ConnectionRecord.fromJson({
        ...ConnectionRecord.connect(
          null,
          fixtureConfig,
        ).markJournalOpened().beginDisconnect().finishDisconnect().toJson(),
        'importedCompiled': true,
      });
      final h = Harness(saved: Saved(disconnected))..compiled = fixtureConfig;
      await tester.pumpWidget(h.app);
      await tester.pumpAndSettle();
      expect(find.text('Connect Firebase'), findsOneWidget);
      expect(find.text('Start the move'), findsNothing);
      expect(h.writes, isEmpty);
      expect(h.migrations, isEmpty);
      expect(h.connects, isEmpty);
    });
  });
}
