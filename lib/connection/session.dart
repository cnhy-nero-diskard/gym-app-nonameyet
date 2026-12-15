import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'generation.dart';
import 'record.dart';

enum DisconnectStage {
  /// Connected, with no disconnect under way.
  none,

  /// The generation is closed and the journal is gone; pending writes are
  /// being checked.
  quiescing,

  /// Writes didn't settle in time, so the connection continues under a new
  /// generation.
  kept,

  /// The disconnecting phase is saved and the app is restarting to clean up.
  disconnecting,
}

/// The connected project of this process: its record, the generation the
/// journal writes with, and disconnect.
class ConnectionSession extends ChangeNotifier {
  ConnectionSession({
    required this.record,
    required this.save,
    required this.waitForPendingWrites,
    required this.restart,
    this.timeout = const Duration(seconds: 15),
    this.checkpoint = _none,
  }) : _projectId = record.config!.projectId;

  static Future<void> _none(String step) async {}

  ConnectionRecord record;
  final Future<void> Function(ConnectionRecord record) save;
  final Future<void> Function() waitForPendingWrites;

  /// Ends the process and starts a fresh one.
  final Future<void> Function() restart;

  /// How long disconnect waits for pending writes.
  final Duration timeout;

  /// Marks steps for device tests; see `checkpoint` in debug.dart.
  final Future<void> Function(String step) checkpoint;

  final String _projectId;
  Generation _generation = Generation.first();
  DisconnectStage _stage = DisconnectStage.none;
  String? _message;

  Generation get generation => _generation;
  DisconnectStage get stage => _stage;

  /// Why the last disconnect stopped, until dismissed.
  String? get message => _message;

  /// Whether the journal must stay closed.
  bool get closed =>
      _stage == DisconnectStage.quiescing ||
      _stage == DisconnectStage.disconnecting;

  String get projectId => _projectId;

  void dismiss() {
    if (_stage != DisconnectStage.kept) return;
    _stage = DisconnectStage.none;
    _message = null;
    notifyListeners();
  }

  /// Settles the signed-in account's writes before changing accounts.
  /// A failed or offline barrier leaves the account signed in and usable.
  Future<bool> signOut(Future<void> Function() signOut) async {
    if (closed) return false;
    final closing = _generation..close();
    _stage = DisconnectStage.quiescing;
    _message = null;
    notifyListeners();
    await Future<void>.delayed(Duration.zero);

    try {
      await waitForPendingWrites().timeout(timeout);
    } catch (_) {
      _keep(
        closing,
        'Pawisdom could not confirm that all changes synced, so it kept you '
        'signed in. Go online or restore project access, wait for sync, then '
        'sign out again.',
      );
      return false;
    }
    try {
      await signOut();
    } catch (_) {
      _keep(closing, 'Could not sign out. Pawisdom kept your account active.');
      return false;
    }

    _generation = closing.next();
    _stage = DisconnectStage.none;
    _message = null;
    notifyListeners();
    return true;
  }

  /// Stops every writer, then disconnects only if no write is pending.
  /// Returns whether the disconnecting phase was saved.
  Future<bool> disconnect() async {
    if (closed) return false;
    if (!record.persistenceSafetyEstablished) {
      _stage = DisconnectStage.kept;
      _message =
          'Pawisdom kept this project and its local journal because it cannot '
          'verify writes left by accounts signed out before this safety check. '
          'Reconnect those accounts while online to recover their changes.';
      notifyListeners();
      return false;
    }
    if (!record.journalOpened) return _abandonUnopened();

    final closing = _generation..close();
    _stage = DisconnectStage.quiescing;
    _message = null;
    notifyListeners();
    // Let the journal unmount, which cancels timers, listeners and model work.
    await Future<void>.delayed(Duration.zero);

    var synced = false;
    try {
      await waitForPendingWrites().timeout(timeout);
      synced = true;
    } catch (_) {
      synced = false;
    }
    if (!synced) {
      _keep(
        closing,
        'Pawisdom could not verify that all changes synced, so it kept the '
        'project and local data. Go online or restore Firebase access, then '
        'retry after sync.',
      );
      return false;
    }

    final next = record.beginDisconnect();
    try {
      await save(next);
    } catch (_) {
      _keep(
        closing,
        'Could not save the disconnect. Pawisdom kept the connection.',
      );
      return false;
    }
    record = next;
    _stage = DisconnectStage.disconnecting;
    notifyListeners();
    await checkpoint('disconnect:saved');
    try {
      await restart();
    } catch (_) {
      _message = 'Close and reopen Pawisdom to finish disconnecting.';
      notifyListeners();
    }
    return true;
  }

  Future<bool> _abandonUnopened() async {
    final next = record.abandonUnopened();
    _stage = DisconnectStage.quiescing;
    _message = null;
    notifyListeners();
    try {
      await save(next);
    } catch (_) {
      _stage = DisconnectStage.kept;
      _message = 'Could not save the project change. Pawisdom kept the setup.';
      notifyListeners();
      return false;
    }
    record = next;
    _stage = DisconnectStage.disconnecting;
    notifyListeners();
    try {
      await restart();
    } catch (_) {
      _message = 'Close and reopen Pawisdom to choose another project.';
      notifyListeners();
    }
    return true;
  }

  void _keep(Generation closed, String message) {
    _generation = closed.next();
    _stage = DisconnectStage.kept;
    _message = message;
    notifyListeners();
  }
}

/// Makes the [ConnectionSession] of a connected launch available below it.
class ConnectionScope extends InheritedNotifier<ConnectionSession> {
  const ConnectionScope({
    super.key,
    required ConnectionSession session,
    required super.child,
  }) : super(notifier: session);

  static ConnectionSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ConnectionScope>()?.notifier;
}

/// Asks before disconnecting, then runs it.
Future<void> confirmDisconnect(
  BuildContext context,
  ConnectionSession session,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Disconnect ${session.projectId}?'),
      content: const Text(
        'Pawisdom verifies that pending changes are safe before disconnecting. '
        'If it cannot verify them, it keeps this project and its local journal. '
        'After a safe disconnect, Pawisdom removes project-specific data from '
        'this device and restarts. Your journal stays in your Firebase project.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Disconnect'),
        ),
      ],
    ),
  );
  if (confirmed == true) await session.disconnect();
}

/// Shown instead of the journal while a disconnect runs.
class Disconnecting extends StatelessWidget {
  const Disconnecting({super.key, required this.session});
  final ConnectionSession session;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LinearProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              session.message ??
                  (session.stage == DisconnectStage.disconnecting
                      ? 'Restarting Pawisdom to finish disconnecting…'
                      : 'Checking that your changes have synced…'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}
