import 'dart:io';

import 'package:flutter/services.dart';

import 'debug.dart';
import 'record.dart';

/// Device-level support for the connection, implemented in Connection.kt.
const connectionChannel = MethodChannel('pawisdom/connection');

/// The app's no-backup folder, where the connection record lives.
Future<Directory> recordDirectory() async => Directory(
  (await connectionChannel.invokeMethod<String>('recordDirectory'))!,
);

/// The record store in the app's private, no-backup storage.
Future<ConnectionStore> deviceStore() async {
  final directory = await recordDirectory();
  faultDirectory = directory;
  return ConnectionStore(
    directory,
    beforeReplace: (record) => checkpoint('replace ${record.phase.name}'),
  );
}

/// Ends this process and launches Pawisdom in a fresh one. Every change of
/// active configuration goes through it, because Firebase can't reliably
/// dispose the default app.
Future<void> restartApp() => connectionChannel.invokeMethod<void>('restart');

/// Removes [projectId]'s native per-account state: rest timer and Health
/// Connect import preferences, and scheduled rest alarms.
Future<void> clearProjectState(String projectId) => connectionChannel
    .invokeMethod<void>('clearProjectState', {'project': projectId});
