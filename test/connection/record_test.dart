import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/connection/record.dart';

import 'fixtures.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('connection'));
  tearDown(() => dir.deleteSync(recursive: true));

  final connected = ConnectionRecord.connect(null, fixtureConfig);
  final migrating = ConnectionRecord.migrate(null, fixtureConfig);
  final disconnecting = connected.markJournalOpened().beginDisconnect();
  final disconnected = disconnecting.finishDisconnect();

  group('transitions', () {
    test('setup connects a fresh install', () {
      expect(connected.phase, ConnectionPhase.connected);
      expect(connected.config, fixtureConfig);
      expect(connected.importedCompiled, isFalse);
      expect(connected.persistenceSafetyEstablished, isTrue);
      expect(connected.journalOpened, isFalse);
    });

    test('migration keeps the compiled configuration until it completes', () {
      expect(migrating.phase, ConnectionPhase.migrating);
      expect(migrating.config, fixtureConfig);
      expect(migrating.importedCompiled, isTrue);
      expect(migrating.persistenceSafetyEstablished, isFalse);
      final done = migrating.completeMigration();
      expect(done.phase, ConnectionPhase.connected);
      expect(done.config, fixtureConfig);
      expect(done.importedCompiled, isTrue);
      expect(done.persistenceSafetyEstablished, isFalse);
      expect(done.journalOpened, isTrue);
    });

    test('disconnect keeps the configuration, then drops it', () {
      final opened = connected.markJournalOpened();
      final disconnecting = opened.beginDisconnect();
      expect(disconnecting.phase, ConnectionPhase.disconnecting);
      expect(disconnecting.config, fixtureConfig);
      expect(disconnected.phase, ConnectionPhase.disconnected);
      expect(disconnected.config, isNull);
      expect(disconnected.persistenceSafetyEstablished, isTrue);
    });

    test(
      'a failed first setup can be abandoned without opening the journal',
      () {
        final abandoned = connected.abandonUnopened();
        expect(abandoned.phase, ConnectionPhase.disconnected);
        expect(abandoned.config, isNull);
        expect(abandoned.persistenceSafetyEstablished, isTrue);
        expect(abandoned.journalOpened, isFalse);
        expect(connected.markJournalOpened().abandonUnopened, throwsStateError);
        expect(migrating.completeMigration().abandonUnopened, throwsStateError);
      },
    );

    test('a disconnected install can connect another project', () {
      final next = ConnectionRecord.connect(disconnected, otherConfig);
      expect(next.phase, ConnectionPhase.connected);
      expect(next.config, otherConfig);
    });

    test(
      'uncertain persistence stays protected across disconnect and switch',
      () {
        final uncertain = ConnectionRecord.migrate(
          null,
          fixtureConfig,
        ).completeMigration();
        final disconnected = uncertain.beginDisconnect().finishDisconnect();
        expect(disconnected.persistenceSafetyEstablished, isFalse);
        expect(
          ConnectionRecord.connect(
            disconnected,
            fixtureConfig,
          ).persistenceSafetyEstablished,
          isFalse,
        );
        expect(
          ConnectionRecord.connect(
            disconnected,
            otherConfig,
          ).persistenceSafetyEstablished,
          isFalse,
        );
      },
    );

    test('migration uncertainty survives a full A to B to A switch', () {
      final a = ConnectionRecord.migrate(
        null,
        fixtureConfig,
      ).completeMigration();
      final disconnectedA = a.beginDisconnect().finishDisconnect();
      final b = ConnectionRecord.connect(
        disconnectedA,
        otherConfig,
      ).markJournalOpened();
      final disconnectedB = b.beginDisconnect().finishDisconnect();
      final returnedA = ConnectionRecord.connect(disconnectedB, fixtureConfig);

      expect(returnedA.config, fixtureConfig);
      expect(returnedA.importedCompiled, isTrue);
      expect(returnedA.persistenceSafetyEstablished, isFalse);
    });

    test(
      'an unopened replacement can be abandoned without clearing old cache',
      () {
        final uncertain = ConnectionRecord.migrate(
          null,
          fixtureConfig,
        ).completeMigration().beginDisconnect().finishDisconnect();
        final replacement = ConnectionRecord.connect(uncertain, otherConfig);
        final abandoned = replacement.abandonUnopened();
        expect(abandoned.phase, ConnectionPhase.disconnected);
        expect(abandoned.persistenceSafetyEstablished, isFalse);
      },
    );

    test('the import flag survives disconnect and reconnection', () {
      final gone = ConnectionRecord.fromJson({
        ...disconnected.toJson(),
        'importedCompiled': true,
      });
      expect(gone.importedCompiled, isTrue);
      expect(
        ConnectionRecord.connect(gone, otherConfig).importedCompiled,
        isTrue,
      );
      expect(
        () => ConnectionRecord.migrate(gone, fixtureConfig),
        throwsA(isA<PhaseError>()),
      );
    });

    test('a disconnected install that never imported may migrate', () {
      final next = ConnectionRecord.migrate(disconnected, fixtureConfig);
      expect(next.phase, ConnectionPhase.migrating);
    });

    test('refuses every other move', () {
      final records = {
        'migrating': migrating,
        'connected': connected,
        'disconnecting': disconnecting,
      };
      for (final MapEntry(:key, :value) in records.entries) {
        expect(
          () => ConnectionRecord.connect(value, otherConfig),
          throwsA(isA<PhaseError>()),
          reason: 'connect from $key',
        );
        expect(
          () => ConnectionRecord.migrate(value, fixtureConfig),
          throwsA(isA<PhaseError>()),
          reason: 'migrate from $key',
        );
      }
      for (final record in [connected, disconnecting, disconnected]) {
        expect(record.completeMigration, throwsA(isA<PhaseError>()));
      }
      for (final record in [migrating, disconnecting, disconnected]) {
        expect(record.beginDisconnect, throwsA(isA<PhaseError>()));
      }
      for (final record in [migrating, connected, disconnected]) {
        expect(record.finishDisconnect, throwsA(isA<PhaseError>()));
      }
    });
  });

  group('store', () {
    test('a missing file means no record', () async {
      expect(await ConnectionStore(dir).load(), isA<NoRecord>());
    });

    test('every phase reloads unchanged', () async {
      final store = ConnectionStore(dir);
      for (final record in [
        migrating,
        migrating.completeMigration(),
        connected,
        disconnecting,
        disconnected,
        ConnectionRecord.connect(disconnected, otherConfig),
      ]) {
        await store.save(record);
        final loaded = await ConnectionStore(dir).load();
        expect((loaded as Saved).record, record);
      }
    });

    test('an interrupted save leaves the previous record', () async {
      await ConnectionStore(dir).save(connected);
      final failing = ConnectionStore(
        dir,
        beforeReplace: (_) async => throw const FileSystemException('killed'),
      );
      await expectLater(
        failing.save(disconnecting),
        throwsA(isA<FileSystemException>()),
      );
      final loaded = await ConnectionStore(dir).load();
      expect((loaded as Saved).record, connected);
      expect(File('${dir.path}/connection.json.tmp').existsSync(), isTrue);

      await ConnectionStore(dir).save(disconnecting);
      final resumed = await ConnectionStore(dir).load();
      expect((resumed as Saved).record, disconnecting);
    });

    test('a partial temporary file is ignored and overwritten', () async {
      await ConnectionStore(dir).save(connected);
      File('${dir.path}/connection.json.tmp').writeAsStringSync('{"vers');
      expect(((await ConnectionStore(dir).load()) as Saved).record, connected);
      await ConnectionStore(dir).save(disconnecting);
      expect(
        ((await ConnectionStore(dir).load()) as Saved).record,
        disconnecting,
      );
    });

    test('a damaged or unknown record is unreadable, never guessed', () async {
      final file = File('${dir.path}/connection.json');
      final valid = connected.toJson();
      for (final contents in [
        '',
        '{',
        '[]',
        jsonEncode({...valid, 'version': 2}),
        jsonEncode({...valid, 'phase': 'paused'}),
        jsonEncode({...valid}..remove('importedCompiled')),
        jsonEncode({...valid, 'persistenceSafetyEstablished': 'true'}),
        jsonEncode({...valid, 'journalOpened': 'false'}),
        jsonEncode({...valid}..remove('config')),
        jsonEncode({...disconnected.toJson(), 'config': valid['config']}),
        jsonEncode({
          ...valid,
          'config': {...fixtureConfig.toJson(), 'apiKey': 'short'},
        }),
      ]) {
        file.writeAsStringSync(contents);
        expect(
          await ConnectionStore(dir).load(),
          isA<Unreadable>(),
          reason: contents,
        );
      }
    });

    test('legacy records cannot prove old signed-out writes were settled', () {
      final legacy = Map<String, Object?>.from(connected.toJson())
        ..remove('persistenceSafetyEstablished')
        ..remove('journalOpened');
      final loaded = ConnectionRecord.fromJson(legacy);
      expect(loaded.persistenceSafetyEstablished, isFalse);
      expect(loaded.journalOpened, isTrue);
    });
  });
}
