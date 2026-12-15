import 'config.dart';
import 'debug.dart';
import 'platform.dart';
import 'record.dart';
import 'services.dart';

/// An older interrupted cleanup has no proof that signed-out writes are gone.
class PersistenceRecoveryRequired implements Exception {
  const PersistenceRecoveryRequired();
}

/// The steps that finish a disconnect, each safe to repeat.
class CleanupSteps {
  const CleanupSteps({
    required this.start,
    required this.clearPersistence,
    required this.signOut,
    required this.clearLocalState,
    required this.save,
    required this.restart,
    this.checkpoint = _none,
  });

  /// Initializes Firebase from the configuration the disconnect started with.
  final Future<void> Function(ClientConfig config) start;
  final Future<void> Function() clearPersistence;
  final Future<void> Function() signOut;
  final Future<void> Function(String projectId) clearLocalState;
  final Future<void> Function(ConnectionRecord record) save;
  final Future<void> Function() restart;
  final Future<void> Function(String step) checkpoint;

  static Future<void> _none(String step) async {}
}

/// The device's steps: Firebase from the retained configuration, then
/// persistence, sign-in and native state.
CleanupSteps deviceCleanup(Future<void> Function(ConnectionRecord) save) =>
    CleanupSteps(
      start: startForCleanup,
      clearPersistence: () => services.firestore.clearPersistence(),
      signOut: () => services.auth.signOut(),
      clearLocalState: clearProjectState,
      save: save,
      restart: restartApp,
      checkpoint: checkpoint,
    );

/// Finishes a disconnect in a fresh process, before any journal renders.
///
/// It runs on every launch that finds the disconnecting phase, so process
/// death at any step resumes here with the same configuration. Firestore
/// persistence is cleared before any other Firestore use in the process.
Future<void> finishDisconnect(
  ConnectionRecord record,
  CleanupSteps steps,
) async {
  if (record.phase != ConnectionPhase.disconnecting) {
    throw PhaseError(record.phase, 'disconnected');
  }
  if (!record.persistenceSafetyEstablished) {
    throw const PersistenceRecoveryRequired();
  }
  final config = record.config!;
  await steps.start(config);
  await steps.checkpoint('cleanup:initialized');
  await steps.clearPersistence();
  await steps.checkpoint('cleanup:persistence-cleared');
  await steps.signOut();
  await steps.checkpoint('cleanup:signed-out');
  await steps.clearLocalState(config.projectId);
  await steps.checkpoint('cleanup:local-state-cleared');
  await steps.save(record.finishDisconnect());
  await steps.checkpoint('cleanup:saved');
  await steps.restart();
}
