import 'dart:io';

import 'package:flutter/foundation.dart';

/// Debug builds only: routes saved-record connections to local emulators, so
/// device tests can switch between demo projects. Release builds ignore it.
const connectionEmulatorHost = kDebugMode
    ? String.fromEnvironment('CONNECTION_EMULATOR_HOST')
    : '';

/// The folder holding the fault file, set once the record folder is known.
Directory? faultDirectory;

/// Marks a step of migration, setup or cleanup for device tests.
///
/// In debug builds a device test may write a step name to
/// `connection.fault` in the record folder. When this step is reached the
/// file is removed and the process is killed, which simulates process death
/// at that exact point. A name starting with `fail:` throws instead. Release
/// builds do nothing here.
Future<void> checkpoint(String step) async {
  if (!kDebugMode) return;
  debugPrintSynchronously('pawisdom-connection: $step');
  final dir = faultDirectory;
  if (dir == null) return;
  final file = File('${dir.path}/connection.fault');
  final String fault;
  try {
    fault = (await file.readAsString()).trim();
  } on FileSystemException {
    return;
  }
  if (fault == step) {
    await file.delete();
    debugPrintSynchronously('pawisdom-connection: killed at $step');
    Process.killPid(pid, ProcessSignal.sigkill);
    await Future<void>.delayed(const Duration(days: 1));
  } else if (fault == 'fail:$step') {
    await file.delete();
    throw StateError('Injected failure at $step');
  }
}
