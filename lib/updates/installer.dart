import 'dart:async';

import 'package:flutter/widgets.dart';

import 'checks.dart';
import 'release.dart';

enum InstallOutcome { returned, denied, deferred, invalid }

Future<bool> verify(Release release) async =>
    await updatesChannel.invokeMethod<bool>('verify', {
      'version': release.version,
      'code': release.code,
    }) ==
    true;

Future<InstallOutcome> install(
  Release release, {
  required bool Function() safe,
  required Future<bool> Function() explain,
}) async {
  if (!safe()) return InstallOutcome.deferred;
  if (await updatesChannel.invokeMethod<bool>('allowed') != true) {
    if (!safe()) return InstallOutcome.deferred;
    if (!await explain()) return InstallOutcome.denied;
    if (!safe()) return InstallOutcome.deferred;
    if (await updatesChannel.invokeMethod<bool>('permission') != true) {
      return InstallOutcome.denied;
    }
    // Android may deliver the settings result before Flutter resumes.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      final resumed = Completer<void>();
      final listener = AppLifecycleListener(
        onResume: () {
          if (!resumed.isCompleted) resumed.complete();
        },
      );
      try {
        await resumed.future.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        return InstallOutcome.deferred;
      } finally {
        listener.dispose();
      }
    }
  }
  if (!await verify(release)) return InstallOutcome.invalid;
  if (!safe()) return InstallOutcome.deferred;
  await updatesChannel.invokeMethod<void>('install');
  return InstallOutcome.returned;
}
