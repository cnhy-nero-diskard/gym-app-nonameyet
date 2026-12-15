import 'config.dart';
import 'debug.dart';
import 'platform.dart';
import 'record.dart';
import 'services.dart';

/// The steps that move a personal build's installation to a saved
/// connection, each safe to repeat.
class MigrationSteps {
  const MigrationSteps({
    required this.connect,
    required this.tagLocalState,
    required this.waitForPendingWrites,
    required this.save,
    this.checkpoint = _none,
  });

  /// Starts Firebase from the configuration the migration began with.
  final Future<void> Function(ClientConfig config) connect;

  /// Scopes native state that a personal build keyed by UID alone to the
  /// project.
  final Future<void> Function(String projectId) tagLocalState;

  /// Completes once the active account's pending Firestore writes have synced.
  /// Offline, it waits until the device is back online.
  final Future<void> Function() waitForPendingWrites;
  final Future<void> Function(ConnectionRecord record) save;
  final Future<void> Function(String step) checkpoint;

  static Future<void> _none(String step) async {}
}

/// The device's steps: the personal build's own Firebase app, persistence
/// and sign-in, so its pending writes and account carry over.
MigrationSteps deviceMigration(Future<void> Function(ConnectionRecord) save) =>
    MigrationSteps(
      connect: connectProject,
      tagLocalState: tagLegacyState,
      waitForPendingWrites: () => services.firestore.waitForPendingWrites(),
      save: save,
      checkpoint: checkpoint,
    );

/// Finishes a migration the owner confirmed in a transition build, and
/// returns the connected record.
///
/// It runs on every launch that finds the migrating phase, so process death
/// at any step resumes here with the configuration it started with. The
/// connected phase, which marks the migration complete, is written only after
/// legacy state is scoped to the project and its pending writes have synced.
Future<ConnectionRecord> finishMigration(
  ConnectionRecord record,
  MigrationSteps steps,
) async {
  if (record.phase != ConnectionPhase.migrating) {
    throw PhaseError(record.phase, 'connected');
  }
  final config = record.config!;
  await steps.connect(config);
  await steps.checkpoint('migration:connected');
  await steps.tagLocalState(config.projectId);
  await steps.checkpoint('migration:tagged');
  await steps.waitForPendingWrites();
  await steps.checkpoint('migration:synced');
  final connected = record.completeMigration();
  await steps.save(connected);
  await steps.checkpoint('migration:saved');
  return connected;
}
