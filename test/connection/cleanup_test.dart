import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawisdom/connection/cleanup.dart';
import 'package:pawisdom/connection/config.dart';
import 'package:pawisdom/connection/record.dart';

import 'fixtures.dart';

/// Thrown to end a simulated process.
class Killed implements Exception {}

/// A device whose processes can die at any named step.
class Device {
  Device(this.dir);
  final Directory dir;

  String? killAt;
  bool persistence = true;
  bool signedIn = true;
  final localState = {'$fixtureProject/uid', '${otherConfig.projectId}/uid'};
  final processes = <List<ClientConfig>>[];
  int restarts = 0;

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

  CleanupSteps steps() {
    final initialized = <ClientConfig>[];
    processes.add(initialized);
    return CleanupSteps(
      start: (config) async => initialized.add(config),
      clearPersistence: () async => persistence = false,
      signOut: () async => signedIn = false,
      clearLocalState: (project) async =>
          localState.removeWhere((k) => k.startsWith('$project/')),
      save: store.save,
      restart: () async => restarts++,
      checkpoint: step,
    );
  }

  /// Launches until a process finishes without dying.
  Future<ConnectionRecord> launchUntilSettled() async {
    for (var launch = 0; launch < 10; launch++) {
      final saved = await store.load();
      final record = (saved as Saved).record;
      if (record.phase != ConnectionPhase.disconnecting) return record;
      try {
        await finishDisconnect(record, steps());
      } on Killed {
        continue;
      }
    }
    fail('Cleanup never settled');
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('cleanup'));
  tearDown(() => dir.deleteSync(recursive: true));

  final disconnecting = ConnectionRecord.connect(
    null,
    fixtureConfig,
  ).markJournalOpened().beginDisconnect();

  test('clears persistence, sign-in and local state, then restarts', () async {
    final device = Device(dir);
    await device.store.save(disconnecting);
    final record = await device.launchUntilSettled();
    expect(record.phase, ConnectionPhase.disconnected);
    expect(record.config, isNull);
    expect(record.importedCompiled, isFalse);
    expect(device.persistence, isFalse);
    expect(device.signedIn, isFalse);
    expect(device.localState, {'${otherConfig.projectId}/uid'});
    expect(device.restarts, 1);
    expect(device.processes, [
      [fixtureConfig],
    ]);
  });

  for (final step in [
    'cleanup:initialized',
    'cleanup:persistence-cleared',
    'cleanup:signed-out',
    'cleanup:local-state-cleared',
    'replace disconnected',
    'cleanup:saved',
  ]) {
    test(
      'process death at $step resumes with the same configuration',
      () async {
        final device = Device(dir)..killAt = step;
        await device.store.save(disconnecting);
        final record = await device.launchUntilSettled();
        expect(device.killAt, isNull, reason: 'the step was reached');
        expect(record.phase, ConnectionPhase.disconnected);
        expect(record.importedCompiled, isFalse);
        expect(device.persistence, isFalse);
        expect(device.signedIn, isFalse);
        expect(device.localState, {'${otherConfig.projectId}/uid'});
        for (final process in device.processes) {
          expect(process, [fixtureConfig]);
        }
        // Death after the disconnected write leaves a fresh process to restart.
        expect(device.restarts, step == 'cleanup:saved' ? 0 : 1);
        expect(device.processes, hasLength(step == 'cleanup:saved' ? 1 : 2));
      },
    );
  }

  test('refuses to clean up any other phase', () async {
    final device = Device(dir);
    for (final record in [
      ConnectionRecord.connect(null, fixtureConfig),
      ConnectionRecord.migrate(null, fixtureConfig),
      disconnecting.finishDisconnect(),
    ]) {
      await expectLater(
        finishDisconnect(record, device.steps()),
        throwsA(isA<PhaseError>()),
      );
    }
    expect(device.persistence, isTrue);
    expect(device.signedIn, isTrue);
  });

  test(
    'an old disconnecting record recovers without clearing uncertain cache',
    () async {
      final device = Device(dir);
      final legacy = ConnectionRecord.fromJson(
        Map<String, Object?>.from(disconnecting.toJson())
          ..remove('persistenceSafetyEstablished')
          ..remove('journalOpened'),
      );
      await expectLater(
        finishDisconnect(legacy, device.steps()),
        throwsA(isA<PersistenceRecoveryRequired>()),
      );
      expect(device.processes, [[]], reason: 'Firebase was never initialized');
      expect(device.persistence, isTrue);
      expect(device.signedIn, isTrue);

      final recovered = legacy.recoverInterruptedDisconnect();
      expect(recovered.phase, ConnectionPhase.connected);
      expect(recovered.config, fixtureConfig);
      expect(recovered.persistenceSafetyEstablished, isFalse);
    },
  );
}
