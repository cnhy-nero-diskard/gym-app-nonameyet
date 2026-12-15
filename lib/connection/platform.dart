import 'dart:io';

import 'package:flutter/services.dart';

import 'record.dart';

/// Device-level support for the connection, implemented in Connection.kt.
const connectionChannel = MethodChannel('pawisdom/connection');

/// The app's no-backup folder, where the connection record lives.
Future<Directory> recordDirectory() async => Directory(
  (await connectionChannel.invokeMethod<String>('recordDirectory'))!,
);

/// The record store in the app's private, no-backup storage.
Future<ConnectionStore> deviceStore() async =>
    ConnectionStore(await recordDirectory());

/// Ends this process and launches Pawisdom in a fresh one. Every change of
/// active configuration goes through it, because Firebase can't reliably
/// dispose the default app.
Future<void> restartApp() => connectionChannel.invokeMethod<void>('restart');
