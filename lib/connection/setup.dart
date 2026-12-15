import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart';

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

/// Connects an unconfigured installation to the user's Firebase project.
///
/// Setup never saves anything itself: it hands a confirmed configuration to
/// [onConfirmed], and cancelling leaves saved settings unchanged.
class Setup extends StatefulWidget {
  const Setup({
    super.key,
    required this.onConfirmed,
    this.pickFile = pickConfigurationFile,
    this.notice,
  });

  final Future<void> Function(ClientConfig config) onConfirmed;
  final PickFile pickFile;

  /// Explains why setup is showing, for example after a disconnect.
  final String? notice;

  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  ClientConfig? candidate;
  bool busy = false;
  String? problem;

  Future<void> importFile() async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final source = await widget.pickFile();
      if (!mounted || source == null) return;
      final config = parseGoogleServices(source);
      setState(() => candidate = config);
    } on ConfigProblem catch (p) {
      if (mounted) setState(() => problem = p.message);
    } catch (_) {
      if (mounted) setState(() => problem = 'Could not read this file.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
    return Scaffold(
      appBar: AppBar(title: const Text('Connect Firebase')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (widget.notice != null) ...[
            Text(widget.notice!),
            const SizedBox(height: 16),
          ],
          if (config == null) ...[
            const Text(
              'Pawisdom keeps your journal in a Firebase project you own. '
              'Choose the google-services.json file of its Android app '
              '$appPackage. Only the project ID, project number, app ID and '
              'API key are kept, on this device.',
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: busy ? null : importFile,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Choose google-services.json'),
            ),
          ] else
            Confirmation(
              config: config,
              busy: busy,
              onCancel: () => setState(() {
                candidate = null;
                problem = null;
              }),
              onConfirm: () => confirm(config),
            ),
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
