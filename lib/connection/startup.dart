import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'cleanup.dart';
import 'config.dart';
import 'debug.dart';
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
/// disconnect with the configuration it started with. Setup renders before
/// any Firebase singleton exists, so a failed initialization can't poison a
/// later attempt, and no process ever initializes a second configuration.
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
  blocked,
}

class _StartupState extends State<Startup> {
  _Stage stage = _Stage.loading;
  ConnectionRecord? record;
  ConnectionSession? session;
  String? failure;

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
        setState(() => stage = _Stage.setup);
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
            setState(() => stage = _Stage.blocked);
        }
    }
  }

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
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.cleanupFailed);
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
      await checkpoint('ready ${record!.config!.projectId}');
      setState(() => stage = _Stage.ready);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        stage = _Stage.failed;
        failure = switch (e) {
          OptionsMismatch() => '$e Close and reopen Pawisdom.',
          FirebaseException(:final code) => 'Firebase reported: $code.',
          _ => 'Check your connection and try again.',
        };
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
        title: 'Could not finish disconnecting',
        body:
            'Pawisdom kept the project it was disconnecting and opened '
            'nothing else. Restart to try again.',
        action: FilledButton(
          onPressed: widget.restart,
          child: const Text('Restart and try again'),
        ),
      ),
      _Stage.unreadable => const _Message(
        title: 'Connection settings are unreadable',
        body:
            'Pawisdom could not read its saved Firebase connection, so it '
            'did not open any project. Your journal data was not changed.',
      ),
      _Stage.blocked => const _Message(
        title: 'Pawisdom needs an update',
        body:
            'This installation is midway through a step this version cannot '
            'finish. Install the latest Pawisdom build to continue.',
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
