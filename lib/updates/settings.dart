import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'checks.dart';
import 'release.dart';

class UpdateHost extends StatefulWidget {
  const UpdateHost({super.key, required this.checks, required this.child});
  final Checks checks;
  final Widget child;

  static UpdateState? of(BuildContext context) =>
      context.findAncestorStateOfType<UpdateState>();
  @override
  UpdateState createState() => UpdateState();
}

class UpdateState extends State<UpdateHost> with WidgetsBindingObserver {
  final changes = ValueNotifier<int>(0);
  bool Function()? workout;
  bool checking = false;
  Release? offer;
  String? message;
  bool retry = false;
  bool manual = false;
  bool showing = false;

  bool get available => widget.checks.enabled;
  bool get safe =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      !(workout?.call() ?? false) &&
      FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>() ==
          null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && available) check();
    });
  }

  void refresh() {
    if (mounted) changes.value++;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => refresh();

  @override
  void dispose() {
    FocusManager.instance.removeListener(refresh);
    WidgetsBinding.instance.removeObserver(this);
    changes.dispose();
    super.dispose();
  }

  Future<void> check({bool requested = false}) async {
    manual |= requested;
    final waiting = widget.checks.check(manual: requested);
    if (checking) return;
    checking = true;
    retry = false;
    message = null;
    refresh();
    try {
      offer = await waiting;
      if (manual && offer == null) {
        message = 'No newer stable version is available.';
      }
    } catch (error) {
      if (manual) {
        retry = true;
        message = error is RateLimited
            ? 'GitHub has limited requests. Try again later.'
            : 'Could not check GitHub for updates. Check your connection and retry.';
      }
    } finally {
      manual = false;
      checking = false;
      refresh();
    }
  }

  Future<void> present(BuildContext origin) async {
    if (showing ||
        !safe ||
        !origin.mounted ||
        ModalRoute.of(origin)?.isCurrent != true) {
      return;
    }
    final release = offer;
    final info = message;
    if (release == null && info == null) return;
    showing = true;
    offer = null;
    message = null;
    final action = await showDialog<String>(
      context: origin,
      builder: (context) => AlertDialog(
        title: Text(
          release == null
              ? 'App updates'
              : 'Pawisdom ${release.version} (+${release.code})',
        ),
        scrollable: true,
        content: Text(release?.notes ?? info!),
        actions: [
          if (release != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'skip'),
              child: const Text('Skip this version'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(release == null ? 'Close' : 'Later'),
          ),
          if (retry)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'retry'),
              child: const Text('Retry'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    showing = false;
    if (action == 'retry') await check(requested: true);
    if (action == 'skip') {
      try {
        await widget.checks.skip(release!);
      } catch (_) {
        message = 'Could not save your choice.';
      }
    }
    refresh();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class UpdateSettings extends StatelessWidget {
  const UpdateSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final host = UpdateHost.of(context);
    if (host == null || !host.available) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: host.changes,
      builder: (context, _, _) {
        if (ModalRoute.isCurrentOf(context) == true) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (host.mounted && context.mounted) host.present(context);
          });
        }
        return PopupMenuButton<String>(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'check',
              child: Text('Check for updates'),
            ),
          ],
          onSelected: (_) {
            host.check(requested: true);
            if (!host.safe) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Update results will appear after logging.'),
                ),
              );
            }
          },
        );
      },
    );
  }
}
