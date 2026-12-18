import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'checks.dart';
import 'download.dart';
import 'installer.dart';
import 'release.dart';

class UpdateHost extends StatefulWidget {
  const UpdateHost({
    super.key,
    required this.checks,
    required this.child,
    this.createDownload = Download.new,
  });
  final Checks checks;
  final Download Function(Release) createDownload;
  final Widget child;

  static UpdateState? of(BuildContext context) =>
      context.findAncestorStateOfType<UpdateState>();
  @override
  UpdateState createState() => UpdateState();
}

class UpdateState extends State<UpdateHost> with WidgetsBindingObserver {
  final changes = ValueNotifier<int>(0);
  bool Function()? workout;
  Download? transfer;
  Release? downloaded;
  int received = 0;
  int? total;
  bool promptInstall = false;
  bool installing = false;
  bool checking = false;
  Release? offer;
  String? message;
  bool retry = false;
  bool manual = false;
  bool showing = false;
  int checkVersion = 0;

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
      if (mounted && available) {
        unawaited(startup());
      }
    });
  }

  Future<void> startup() async {
    try {
      if (await updatesChannel.invokeMethod<bool>('startup') == true &&
          mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Pawisdom was updated.')));
      }
    } catch (_) {
      // A cleanup error must not block discovery.
    }
    if (mounted) await check();
  }

  void refresh() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) changes.value++;
      });
    } else {
      changes.value++;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => refresh();

  @override
  void dispose() {
    FocusManager.instance.removeListener(refresh);
    WidgetsBinding.instance.removeObserver(this);
    transfer?.cancel();
    changes.dispose();
    super.dispose();
  }

  Future<void> check({bool requested = false}) async {
    if (transfer != null || installing) return;
    if (checking) {
      if (requested) {
        manual = true;
        unawaited(
          widget.checks
              .check(manual: true)
              .then<void>((_) {}, onError: (Object _) {}),
        );
      }
      return;
    }
    checkVersion++;
    offer = null;
    promptInstall = false;
    checking = true;
    manual = requested;
    retry = false;
    message = null;
    refresh();
    try {
      offer = await widget.checks.check(manual: requested);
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

  Future<void> resumeInstall() async {
    final release = downloaded;
    if (release == null || checking || transfer != null || installing) return;
    installing = true;
    refresh();
    String? notice;
    try {
      final outcome = await install(
        release,
        safe: () => mounted && safe && ModalRoute.isCurrentOf(context) == true,
        explain: () async =>
            await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Allow Pawisdom to install updates?'),
                content: const Text(
                  'In Android settings, allow installs from this source. Android will still ask you to confirm the update.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Open settings'),
                  ),
                ],
              ),
            ) ==
            true,
      );
      switch (outcome) {
        case InstallOutcome.invalid:
          downloaded = null;
          notice = 'Update verification failed. Check for updates to retry.';
        case InstallOutcome.deferred:
          notice = 'Resume the update from Settings after logging.';
        case InstallOutcome.denied:
          notice = 'Install permission was not granted. Retry from Settings.';
        case InstallOutcome.returned:
          break;
      }
    } catch (_) {
      notice = 'Could not open the installer. Retry from Settings.';
    } finally {
      installing = false;
      refresh();
    }
    if (mounted && notice != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  Future<void> download(Release release) async {
    if (checking || transfer != null || installing) return;
    final job = widget.createDownload(release);
    downloaded = null;
    transfer = job;
    received = 0;
    total = null;
    refresh();
    try {
      await job.fetch((bytes, size) {
        received = bytes;
        total = size;
        refresh();
      });
      if (job.cancelled || !await verify(release) || job.cancelled) {
        throw const FormatException();
      }
      if (!mounted || !identical(transfer, job)) return;
      downloaded = release;
      promptInstall = true;
      message = 'Pawisdom ${release.version} downloaded and verified.';
    } catch (_) {
      if (identical(transfer, job)) {
        await updatesChannel.invokeMethod<void>('cleanup').catchError((_) {});
        if (mounted && !job.cancelled) {
          message = 'Download failed or the update could not be verified. Check for updates to try again.';
          retry = true;
        }
      }
    } finally {
      if (identical(transfer, job)) transfer = null;
      refresh();
    }
  }

  Future<void> present(BuildContext origin) async {
    if (showing ||
        checking ||
        transfer != null ||
        installing ||
        !safe ||
        !origin.mounted ||
        ModalRoute.of(origin)?.isCurrent != true) {
      return;
    }
    final version = checkVersion;
    final release = offer;
    final info = message;
    final ready = promptInstall;
    if (release == null && info == null) return;
    promptInstall = false;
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
          if (release != null)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'download'),
              child: const Text('Download'),
            ),
          if (ready)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'install'),
              child: const Text('Install'),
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
    if (version != checkVersion) {
      refresh();
      return;
    }
    if (action == 'install') await resumeInstall();
    if (action == 'download') await download(release!);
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

  Future<void> viewDeferredDetails(BuildContext origin) async {
    final release = offer;
    final info = message;
    if (showing ||
        checking ||
        transfer != null ||
        installing ||
        !origin.mounted ||
        (release == null && info == null)) {
      return;
    }
    showing = true;
    await showDialog<void>(
      context: origin,
      builder: (context) => AlertDialog(
        title: Text(
          release == null
              ? 'App updates'
              : 'Pawisdom ${release.version} (+${release.code})',
        ),
        scrollable: true,
        content: Text(
          '${release?.notes ?? info!}\n\n'
          'This is a read-only view. Pawisdom keeps downloads and installation '
          'paused until the workout state is known to be safe. If sign-out was '
          'refused, stay signed in to preserve pending changes. Finish logging, '
          'or restore Firebase project access if the draft cannot load. Once '
          'the draft and changes have synced, retry sign-out to use the full '
          'update actions from the sign-in screen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    showing = false;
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
        if (host.transfer case final job?) {
          final percent = host.total == null
              ? null
              : host.received / host.total!;
          return IconButton(
            tooltip: 'Cancel download (${host.received ~/ 1024} KB)',
            icon: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(value: percent, strokeWidth: 2),
                const Icon(Icons.close, size: 18),
              ],
            ),
            onPressed: job.cancel,
          );
        }
        if (host.checking || host.installing) {
          return const Center(
            widthFactor: 1,
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(),
            ),
          );
        }
        return PopupMenuButton<String>(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          itemBuilder: (_) => [
            if (host.downloaded != null)
              const PopupMenuItem(
                value: 'install',
                child: Text('Resume update'),
              ),
            if (!host.safe && (host.offer != null || host.message != null))
              const PopupMenuItem(
                value: 'details',
                child: Text('View update details'),
              ),
            const PopupMenuItem(
              value: 'check',
              child: Text('Check for updates'),
            ),
          ],
          onSelected: (action) {
            FocusManager.instance.primaryFocus?.unfocus();
            if (action == 'install') {
              host.resumeInstall();
              return;
            }
            if (action == 'details') {
              host.viewDeferredDetails(context);
              return;
            }
            host.check(requested: true);
            if (!host.safe) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Update results are waiting. Finish logging or choose View update details in Settings. If sign-out is refused, stay signed in while project changes sync.',
                  ),
                ),
              );
            }
          },
        );
      },
    );
  }
}
