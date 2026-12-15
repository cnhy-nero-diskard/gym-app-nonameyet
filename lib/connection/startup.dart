import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'cleanup.dart';
import 'config.dart';
import 'debug.dart';
import 'migration.dart';
import 'platform.dart';
import 'record.dart';
import 'services.dart';
import 'session.dart';
import 'setup.dart';

Future<SavedRecord> _loadDevice() async => (await deviceStore()).load();
Future<void> _saveDevice(ConnectionRecord record) async =>
    (await deviceStore()).save(record);

Future<void> _cleanupDevice(ConnectionRecord record) =>
    finishDisconnect(record, deviceCleanup(_saveDevice));

Future<ConnectionRecord> _migrateDevice(ConnectionRecord record) =>
    finishMigration(record, deviceMigration(_saveDevice));

ConnectionSession _deviceSession(ConnectionRecord record) => ConnectionSession(
  record: record,
  save: _saveDevice,
  waitForPendingWrites: () => services.firestore.waitForPendingWrites(),
  restart: restartApp,
  checkpoint: checkpoint,
);

/// Decides what a launch shows from the saved connection record.
///
/// Firebase is touched only for a connected record, or to finish a
/// migration or disconnect with the configuration it started with. Setup
/// renders before any Firebase singleton exists, so a failed initialization
/// can't poison a later attempt, and no process ever initializes a second
/// configuration.
///
/// A public build never infers which project a personal build's data
/// belongs to: it shows the migration gate over that data, or over a
/// migration a transition build started. Only a transition build, which
/// carries its personal build's configuration, migrates.
class Startup extends StatefulWidget {
  const Startup({
    super.key,
    required this.journal,
    this.load = _loadDevice,
    this.save = _saveDevice,
    this.connect = connectProject,
    this.pickFile = pickConfigurationFile,
    this.startDiscovery,
    this.session = _deviceSession,
    this.cleanup = _cleanupDevice,
    this.restart = restartApp,
    this.compiled,
    this.legacy = hasLegacyState,
    this.migrate = _migrateDevice,
  });

  /// What a connected launch shows: sign-in, then the journal.
  final WidgetBuilder journal;
  final Future<SavedRecord> Function() load;
  final Future<void> Function(ConnectionRecord record) save;
  final Future<void> Function(ClientConfig config) connect;
  final PickFile pickFile;
  final StartDiscovery? startDiscovery;

  /// The session that disconnects a connected record.
  final ConnectionSession Function(ConnectionRecord record) session;

  /// Finishes a disconnect, ending with a restart.
  final Future<void> Function(ConnectionRecord record) cleanup;
  final Future<void> Function() restart;

  /// A transition build's compiled configuration, which it offers to migrate
  /// when the device has no record. Null in a public build.
  final ClientConfig? compiled;

  /// Whether a personal build left state on the device.
  final Future<bool> Function() legacy;

  /// Finishes a confirmed migration and returns the connected record.
  final Future<ConnectionRecord> Function(ConnectionRecord record) migrate;

  @override
  State<Startup> createState() => _StartupState();
}

enum _Stage {
  loading,
  setup,
  connecting,
  ready,
  failed,
  cleaning,
  cleanupFailed,
  unreadable,
  gate,
  confirmMigration,
  migrating,
  migrationFailed,
  migrated,
}

class _StartupState extends State<Startup> {
  _Stage stage = _Stage.loading;
  ConnectionRecord? record;
  ConnectionSession? session;
  String? failure;
  bool restartMigrationBeforeRetry = false;
  bool cleanupRecovery = false;

  @override
  void dispose() {
    session?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final SavedRecord saved;
    try {
      saved = await widget.load();
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.unreadable);
      return;
    }
    if (!mounted) return;
    switch (saved) {
      case NoRecord():
        if (widget.compiled != null) {
          setState(() => stage = _Stage.confirmMigration);
        } else {
          final legacy = await _hasLegacyState();
          if (!mounted) return;
          setState(() => stage = legacy ? _Stage.gate : _Stage.setup);
        }
      case Unreadable():
        setState(() => stage = _Stage.unreadable);
      case Saved(:final record):
        this.record = record;
        switch (record.phase) {
          case ConnectionPhase.connected:
            await _connect();
          case ConnectionPhase.disconnected:
            setState(() => stage = _Stage.setup);
          case ConnectionPhase.disconnecting:
            await _cleanup();
          case ConnectionPhase.migrating:
            if (widget.compiled != null) {
              await _migrate();
            } else {
              setState(() => stage = _Stage.gate);
            }
        }
    }
  }

  /// An unknown answer counts as legacy state: the gate never adopts it.
  Future<bool> _hasLegacyState() async {
    try {
      return await widget.legacy();
    } catch (_) {
      return true;
    }
  }

  /// Set while the migrating phase is saved, so a second tap starts nothing.
  bool _starting = false;

  Future<void> _startMigration() async {
    if (_starting || record?.phase == ConnectionPhase.migrating) return;
    _starting = true;
    final next = ConnectionRecord.migrate(record, widget.compiled!);
    try {
      await widget.save(next);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        stage = _Stage.migrationFailed;
        failure = 'Could not save the connection on this device. Try again.';
      });
      return;
    } finally {
      _starting = false;
    }
    if (!mounted) return;
    record = next;
    await _migrate();
  }

  Future<void> _migrate() async {
    setState(() {
      stage = _Stage.migrating;
      failure = null;
      restartMigrationBeforeRetry = false;
    });
    try {
      final connected = await widget.migrate(record!);
      if (!mounted) return;
      setState(() {
        record = connected;
        stage = _Stage.migrated;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        stage = _Stage.migrationFailed;
        failure = _describe(e);
        restartMigrationBeforeRetry =
            e is PlatformException && e.code == 'persistence';
      });
    }
  }

  static String _describe(Object error) => switch (error) {
    OptionsMismatch() => '$error Close and reopen Pawisdom.',
    PlatformException(code: 'persistence') =>
      'Device settings could not be saved durably. Restart Pawisdom to retry.',
    FirebaseException(:final code) => 'Firebase reported: $code.',
    _ => 'Check your connection and try again.',
  };

  Future<void> _confirmed(ClientConfig config) async {
    final next = ConnectionRecord.connect(record, config);
    await widget.save(next);
    if (!mounted) return;
    record = next;
    await _connect();
  }

  Future<void> _cleanup() async {
    setState(() => stage = _Stage.cleaning);
    try {
      await widget.cleanup(record!);
    } catch (error) {
      if (error is PersistenceRecoveryRequired) {
        try {
          final recovered = record!.recoverInterruptedDisconnect();
          await widget.save(recovered);
          record = recovered;
          await widget.restart();
        } catch (_) {
          // Keep the old phase so a fresh process can retry this safe recovery.
        }
        if (mounted) {
          setState(() {
            stage = _Stage.cleanupFailed;
            cleanupRecovery = true;
          });
        }
      } else if (mounted) {
        setState(() => stage = _Stage.cleanupFailed);
      }
    }
  }

  Future<void> _connect() async {
    setState(() {
      stage = _Stage.connecting;
      failure = null;
    });
    // A failed setup or a repair disconnects through this session too.
    session ??= widget.session(record!);
    try {
      await widget.connect(record!.config!);
      if (!mounted) return;
      if (!record!.journalOpened) {
        final opened = record!.markJournalOpened();
        await widget.save(opened);
        if (!mounted) return;
        record = opened;
        session!.record = opened;
      }
      await checkpoint('ready ${record!.config!.projectId}');
      setState(() => stage = _Stage.ready);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        stage = _Stage.failed;
        failure = _describe(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (stage) {
      _Stage.loading || _Stage.connecting => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      _Stage.setup => Setup(
        pickFile: widget.pickFile,
        startDiscovery: widget.startDiscovery ?? startPlatformDiscovery,
        onConfirmed: _confirmed,
        notice: record?.phase == ConnectionPhase.disconnected
            ? 'Pawisdom is disconnected. Connect a Firebase project to continue.'
            : null,
      ),
      _Stage.ready => ConnectionScope(
        session: session!,
        child: Builder(builder: widget.journal),
      ),
      _Stage.failed => ConnectionScope(
        session: session!,
        child: Builder(
          builder: (context) {
            final session = ConnectionScope.maybeOf(context)!;
            if (session.closed) return Disconnecting(session: session);
            return _Message(
              title: 'Could not connect to ${session.projectId}',
              body: session.message ?? failure!,
              action: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(onPressed: _connect, child: const Text('Retry')),
                  TextButton(
                    onPressed: () => confirmDisconnect(context, session),
                    child: const Text('Use a different project'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      _Stage.cleaning => const _Message(
        title: 'Finishing disconnect',
        body:
            "Signing out and clearing this project's data from this device. "
            'Pawisdom restarts when it is done.',
        action: LinearProgressIndicator(),
      ),
      _Stage.cleanupFailed => _Message(
        title: cleanupRecovery
            ? 'Your local journal was preserved'
            : 'Could not finish disconnecting',
        body: cleanupRecovery
            ? 'Pawisdom could not verify older signed-out writes, so it kept '
                  'the remaining local journal and restored this project for '
                  'recovery. Sign in to the original accounts while online '
                  'to recover their changes. Disconnect remains blocked while '
                  'write ownership is uncertain.'
            : 'Pawisdom kept the project it was disconnecting and opened '
                  'nothing else. Restart to try again.',
        action: FilledButton(
          onPressed: widget.restart,
          child: Text(
            cleanupRecovery
                ? 'Restart to recover journal'
                : 'Restart and try again',
          ),
        ),
      ),
      _Stage.unreadable => const _Message(
        title: 'Connection settings are unreadable',
        body:
            'Pawisdom could not read its saved Firebase connection, so it '
            'did not open any project. Your journal data was not changed.',
      ),
      _Stage.gate => const _Message(
        title: 'Finish moving from your personal build',
        body:
            'This installation holds journal data from a personal Pawisdom '
            'build, or a move from one that has not finished. Pawisdom left '
            'it unread and unchanged, and connects no other project over it.'
            '\n\n'
            'To keep it, install the transition build for your project over '
            'this app. It needs a version code above this release. Do not '
            'uninstall Pawisdom or clear its data first: changes that have '
            'not synced would be lost. The transition build finishes the '
            'move, and the next public release then keeps your project.',
      ),
      _Stage.confirmMigration => _Message(
        title: 'Keep ${widget.compiled!.projectId} after updating',
        body:
            'This transition build saves the Firebase project it was built '
            'for on this device, so public Pawisdom releases keep using it. '
            'It scopes your rest timer and Health Connect settings to the '
            'project, then waits until changes made on this device have '
            'synced. Stay online and keep Pawisdom open until it is done.'
            '\n\n'
            'Project ID: ${widget.compiled!.projectId}\n'
            'Project number: ${widget.compiled!.projectNumber}\n'
            'Android app: ${widget.compiled!.appId}',
        action: FilledButton(
          onPressed: _startMigration,
          child: const Text('Start the move'),
        ),
      ),
      _Stage.migrating => _Message(
        title: 'Moving ${record!.config!.projectId}',
        body:
            'Waiting for changes made on this device to sync. Stay online '
            'and keep Pawisdom open. If it closes, the move continues the '
            'next time Pawisdom opens.',
        action: const LinearProgressIndicator(),
      ),
      _Stage.migrationFailed => _Message(
        title: 'The move has not finished',
        body: failure!,
        action: FilledButton(
          onPressed: restartMigrationBeforeRetry
              ? widget.restart
              : record?.phase == ConnectionPhase.migrating
              ? _migrate
              : _startMigration,
          child: Text(
            restartMigrationBeforeRetry ? 'Restart and retry' : 'Retry',
          ),
        ),
      ),
      _Stage.migrated => _Message(
        title: 'The move is complete',
        body:
            '${record!.config!.projectId} is saved on this device and your '
            'changes have synced. Install the next public Pawisdom release '
            'over this app: it keeps this project and your journal.',
        action: FilledButton(
          onPressed: _connect,
          child: const Text('Open journal'),
        ),
      ),
    };
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.body, this.action});
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pawisdom')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(body),
        if (action != null) ...[const SizedBox(height: 24), action!],
      ],
    ),
  );
}
