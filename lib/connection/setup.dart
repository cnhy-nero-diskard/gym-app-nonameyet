import 'dart:convert';

import 'package:file_selector/file_selector.dart';

import '../updates/settings.dart';

import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'discovery.dart';

/// Reads the text of a file the user chooses, or null when they cancel.
typedef PickFile = Future<String?> Function();

/// The configuration files Pawisdom reads are a few kilobytes.
const _maxFileBytes = 256 * 1024;

/// Lets the user choose a google-services.json file.
Future<String?> pickConfigurationFile() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'google-services.json',
        extensions: ['json'],
        mimeTypes: ['application/json', 'application/octet-stream', 'text/*'],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > _maxFileBytes) {
    throw const ConfigProblem.malformed();
  }
  try {
    return utf8.decode(await file.readAsBytes());
  } on FormatException {
    throw const ConfigProblem.malformed();
  }
}

/// Starts a discovery attempt: Google access, then the project list.
typedef StartDiscovery =
    Future<(DiscoverySession, List<FirebaseProject>)> Function();

Future<(DiscoverySession, List<FirebaseProject>)> startPlatformDiscovery() =>
    DiscoverySession.start(const PlatformAuthorizer());

/// Connects an unconfigured installation to the user's Firebase project.
///
/// Setup never saves anything itself: it hands a confirmed configuration to
/// [onConfirmed], and cancelling leaves saved settings unchanged.
class Setup extends StatefulWidget {
  const Setup({
    super.key,
    required this.onConfirmed,
    this.pickFile = pickConfigurationFile,
    this.startDiscovery = startPlatformDiscovery,
    this.notice,
  });

  final Future<void> Function(ClientConfig config) onConfirmed;
  final PickFile pickFile;
  final StartDiscovery startDiscovery;

  /// Explains why setup is showing, for example after a disconnect.
  final String? notice;

  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  ClientConfig? candidate;
  String? displayName;
  DiscoverySession? session;
  List<FirebaseProject>? projects;
  bool busy = false;
  bool discoveryFailed = false;
  String? problem;

  /// Bumped on every new action, so a late result from an abandoned one is
  /// dropped and its session closed.
  int attempt = 0;

  @override
  void dispose() {
    attempt++;
    session?.close();
    super.dispose();
  }

  void _begin() {
    attempt++;
    session?.close();
    session = null;
    projects = null;
    setState(() {
      busy = true;
      problem = null;
      discoveryFailed = false;
    });
  }

  Future<void> importFile() async {
    _begin();
    final current = attempt;
    try {
      final source = await widget.pickFile();
      if (!mounted || current != attempt || source == null) return;
      final config = parseGoogleServices(source);
      setState(() {
        candidate = config;
        displayName = null;
      });
    } on ConfigProblem catch (p) {
      if (mounted && current == attempt) setState(() => problem = p.message);
    } catch (_) {
      if (mounted && current == attempt) {
        setState(() => problem = 'Could not read this file.');
      }
    } finally {
      if (mounted && current == attempt) setState(() => busy = false);
    }
  }

  Future<void> discover() async {
    _begin();
    final current = attempt;
    try {
      final (opened, found) = await widget.startDiscovery();
      if (!mounted || current != attempt) {
        await opened.close();
        return;
      }
      setState(() {
        session = opened;
        projects = found;
      });
    } catch (e) {
      _failDiscovery(current, e);
    } finally {
      if (mounted && current == attempt) setState(() => busy = false);
    }
  }

  Future<void> select(FirebaseProject project) async {
    final open = session;
    if (open == null) return;
    attempt++;
    final current = attempt;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final found = await open.select(project);
      if (!mounted || current != attempt) return;
      setState(() {
        candidate = found.config;
        displayName = found.displayName;
      });
    } catch (e) {
      _failDiscovery(current, e);
    } finally {
      if (mounted && current == attempt) {
        setState(() {
          busy = false;
          session = null;
          projects = null;
        });
      }
    }
  }

  void _failDiscovery(int current, Object error) {
    if (!mounted || current != attempt) return;
    setState(() {
      discoveryFailed = true;
      problem = switch (error) {
        DiscoveryProblem(:final message) => message,
        ConfigProblem(:final message) => message,
        _ => const DiscoveryProblem.unavailable().message,
      };
    });
  }

  void cancel() {
    attempt++;
    session?.close();
    setState(() {
      session = null;
      projects = null;
      candidate = null;
      displayName = null;
      busy = false;
      problem = null;
    });
  }

  Future<void> confirm(ClientConfig config) async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await widget.onConfirmed(config);
    } catch (_) {
      if (mounted) {
        setState(() => problem = 'Could not save this project. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = candidate;
    final choices = projects;
    return Scaffold(
      appBar: AppBar(
        actions: const [UpdateSettings()],
        title: const Text('Connect Firebase'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (widget.notice != null) ...[
            Text(widget.notice!),
            const SizedBox(height: 16),
          ],
          if (config != null)
            Confirmation(
              config: config,
              displayName: displayName,
              busy: busy,
              onCancel: cancel,
              onConfirm: () => confirm(config),
            )
          else if (choices != null) ...[
            Text(
              'Choose your Pawisdom project',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final project in choices)
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: !busy,
                title: Text(project.displayName),
                subtitle: Text(project.projectId),
                onTap: () => select(project),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: cancel, child: const Text('Cancel')),
            ),
          ] else ...[
            const Text(
              'Pawisdom keeps your journal in a Firebase project you own. '
              'Connect the project whose Android app is $appPackage. Only the '
              'project ID, project number, app ID and API key are kept, on '
              'this device.',
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: busy ? null : discover,
              icon: const Icon(Icons.travel_explore),
              label: Text(
                discoveryFailed
                    ? 'Try Google again'
                    : 'Find my projects with Google',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Google asks you to allow read-only access to every Firebase '
              'project your account can open. Pawisdom reads only the project '
              'you choose and keeps no Google token. Google may remember that '
              'you allowed access: to revoke it, remove Pawisdom under '
              'Third-party apps & services at myaccount.google.com/permissions.',
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: busy ? null : importFile,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Choose google-services.json'),
            ),
          ],
          if (busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
          if (problem != null) ...[
            const SizedBox(height: 16),
            Text(problem!, semanticsLabel: problem),
          ],
        ],
      ),
    );
  }
}

/// Shows which project a configuration belongs to before it is saved.
class Confirmation extends StatelessWidget {
  const Confirmation({
    super.key,
    required this.config,
    required this.busy,
    required this.onCancel,
    required this.onConfirm,
    this.displayName,
  });

  final ClientConfig config;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final String? displayName;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Connect to this project?',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        if (displayName != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Project'),
            subtitle: Text(displayName!),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Project ID'),
          subtitle: Text(config.projectId),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Project number'),
          subtitle: Text(config.projectNumber),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Android app'),
          subtitle: Text(config.appId),
        ),
        const Text(
          'Then sign in with your Pawisdom email and password for this '
          'project. Changing projects later restarts the app.',
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: busy ? null : onCancel,
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: busy ? null : onConfirm,
              child: const Text('Connect'),
            ),
          ],
        ),
      ],
    );
  }
}
