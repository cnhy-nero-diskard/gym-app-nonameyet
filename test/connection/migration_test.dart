import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/migration.dart';
import 'package:pawisdom/connection/record.dart';

import 'fixtures.dart';

/// Thrown to end a simulated process.
class Killed implements Exception {}

/// A device with a personal build's state, whose processes can die at any
/// named step.
class Device {
  Device(this.dir);
  final Directory dir;

  String? killAt;
  bool online = true;
  int pendingWrites = 1;
  int legacySignedOutWrites = 0;
  final localState = {'duration/uid', 'enabled/uid'};
  final processes = <List<ClientConfig>>[];

  Future<void> step(String name) async {
    if (killAt == name) {
      killAt = null;
      throw Killed();
    }
  }

  ConnectionStore get store => ConnectionStore(
    dir,
    beforeReplace: (r) => step('replace ${r.phase.name}'),
  );

  MigrationSteps steps() {
    final connected = <ClientConfig>[];
    processes.add(connected);
    return MigrationSteps(
      connect: (config) async => connected.add(config),
      tagLocalState: (project) async {
        final legacy = localState.where((k) => k.split('/').length == 2);
        localState
          ..addAll([for (final k in legacy) k.replaceFirst('/', '/$project/')])
          ..removeAll(legacy.toList());
      },
      waitForPendingWrites: () async {
        if (!online) throw Killed(); // closed while waiting offline
        pendingWrites = 0;
      },
      save: store.save,
      checkpoint: step,
    );
  }

  /// Launches a transition build built with [compiled] until a process
  /// finishes; the owner confirms whenever it asks.
  Future<ConnectionRecord> launchUntilSettled(ClientConfig compiled) async {
    for (var launch = 0; launch < 10; launch++) {
      try {
        var record = switch (await store.load()) {
          Saved(:final record) => record,
          _ => null,
        };
        if (record == null) {
          record = ConnectionRecord.migrate(null, compiled);
          await store.save(record);
        }
        if (record.phase != ConnectionPhase.migrating) return record;
        return await finishMigration(record, steps());
      } on Killed {
        continue;
      }
    }
    fail('Migration never settled');
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('migration'));
  tearDown(() => dir.deleteSync(recursive: true));

  void expectMigrated(Device device, ConnectionRecord record) {
    expect(record.phase, ConnectionPhase.connected);
    expect(record.config, fixtureConfig);
    expect(record.importedCompiled, isTrue);
    expect(device.pendingWrites, 0);
    expect(device.localState, {
      'duration/$fixtureProject/uid',
      'enabled/$fixtureProject/uid',
    });
  }

  test('scopes local state and syncs before marking it connected', () async {
    final device = Device(dir);
    final record = await device.launchUntilSettled(fixtureConfig);
    expectMigrated(device, record);
    expect(device.processes, [
      [fixtureConfig],
    ]);
    expect((await device.store.load() as Saved).record, record);
  });

  test('migration preserves uncertainty for signed-out queues but allows disconnect', () async {
    final device = Device(dir)..legacySignedOutWrites = 1;
    final record = await device.launchUntilSettled(fixtureConfig);
    expect(record.phase, ConnectionPhase.connected);
    expect(record.persistenceSafetyEstablished, isFalse);
    expect(device.pendingWrites, 0, reason: 'the active account synced');
    expect(
      device.legacySignedOutWrites,
      1,
      reason: 'that queue is user-scoped',
    );
    final disconnected = record.beginDisconnect().finishDisconnect();
    expect(disconnected.persistenceSafetyEstablished, isFalse);
  });

  for (final step in [
    'replace migrating',
    'migration:connected',
    'migration:tagged',
    'migration:synced',
    'replace connected',
    'migration:saved',
  ]) {
    test(
      'process death at $step resumes with the same configuration',
      () async {
        final device = Device(dir)..killAt = step;
        final record = await device.launchUntilSettled(fixtureConfig);
        expect(device.killAt, isNull, reason: 'the step was reached');
        expectMigrated(device, record);
        for (final process in device.processes) {
          expect(process, [fixtureConfig]);
        }
      },
    );
  }

  test('an offline migration stays migrating until it syncs', () async {
    final device = Device(dir)..online = false;
    final store = device.store;
    await store.save(ConnectionRecord.migrate(null, fixtureConfig));
    final saved = (await store.load() as Saved).record;
    await expectLater(
      finishMigration(saved, device.steps()),
      throwsA(isA<Killed>()),
    );
    expect(
      (await store.load() as Saved).record.phase,
      ConnectionPhase.migrating,
    );
    expect(device.pendingWrites, 1);

    device.online = true;
    // A repair build carries other compiled values; the migration keeps its own.
    final record = await device.launchUntilSettled(otherConfig);
    expectMigrated(device, record);
    for (final process in device.processes) {
      expect(process, [fixtureConfig]);
    }
  });

  test(
    'a completed legacy migration keeps uncertain account queues protected',
    () async {
      final device = Device(dir);
      final record = await device.launchUntilSettled(fixtureConfig);
      expect(record.importedCompiled, isTrue);
      expect(record.persistenceSafetyEstablished, isFalse);
      expect(
        record
            .beginDisconnect()
            .finishDisconnect()
            .persistenceSafetyEstablished,
        isFalse,
      );
    },
  );

  test('refuses to finish any other phase', () async {
    final device = Device(dir);
    for (final record in [
      ConnectionRecord.connect(null, fixtureConfig),
      ConnectionRecord.connect(
        null,
        fixtureConfig,
      ).markJournalOpened().beginDisconnect(),
    ]) {
      await expectLater(
        finishMigration(record, device.steps()),
        throwsA(isA<PhaseError>()),
      );
    }
    expect(device.localState, {'duration/uid', 'enabled/uid'});
  });
}
