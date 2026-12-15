import 'dart:convert';
import 'dart:io';

import 'config.dart';

/// Where an installation stands with its one Firebase project.
///
/// Only [connected] opens the journal. [migrating] and [disconnecting] keep the
/// configuration they started with, so an interrupted step resumes with it.
enum ConnectionPhase { migrating, connected, disconnecting, disconnected }

/// A move that the current phase does not allow.
class PhaseError extends StateError {
  PhaseError(ConnectionPhase? from, String to)
    : super('Cannot move from ${from?.name ?? 'no record'} to $to');
}

/// The installation's saved connection, kept in private storage that is
/// excluded from backup and replaced atomically on every transition.
class ConnectionRecord {
  const ConnectionRecord._(this.phase, this.config, this.importedCompiled);

  static const version = 1;

  final ConnectionPhase phase;

  /// The configuration in use, or null once disconnected.
  final ClientConfig? config;

  /// Whether a private build ever imported its compiled configuration. A
  /// bridge never imports it a second time, including after disconnect.
  final bool importedCompiled;

  /// A project confirmed in setup, on a fresh install or after disconnect.
  static ConnectionRecord connect(
    ConnectionRecord? current,
    ClientConfig config,
  ) {
    if (current != null && current.phase != ConnectionPhase.disconnected) {
      throw PhaseError(current.phase, 'connected');
    }
    return ConnectionRecord._(
      ConnectionPhase.connected,
      config,
      current?.importedCompiled ?? false,
    );
  }

  /// A private bridge adopting its compiled configuration.
  static ConnectionRecord migrate(
    ConnectionRecord? current,
    ClientConfig compiled,
  ) {
    if (current != null &&
        (current.phase != ConnectionPhase.disconnected ||
            current.importedCompiled)) {
      throw PhaseError(current.phase, 'migrating');
    }
    return ConnectionRecord._(ConnectionPhase.migrating, compiled, true);
  }

  /// Legacy state is scoped and its pending writes have synced.
  ConnectionRecord completeMigration() {
    if (phase != ConnectionPhase.migrating) {
      throw PhaseError(phase, 'connected');
    }
    return ConnectionRecord._(ConnectionPhase.connected, config, true);
  }

  /// Every writer is stopped and no write is pending.
  ConnectionRecord beginDisconnect() {
    if (phase != ConnectionPhase.connected) {
      throw PhaseError(phase, 'disconnecting');
    }
    return ConnectionRecord._(
      ConnectionPhase.disconnecting,
      config,
      importedCompiled,
    );
  }

  /// Cleanup has finished: the configuration is dropped in the same write.
  ConnectionRecord finishDisconnect() {
    if (phase != ConnectionPhase.disconnecting) {
      throw PhaseError(phase, 'disconnected');
    }
    return ConnectionRecord._(
      ConnectionPhase.disconnected,
      null,
      importedCompiled,
    );
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'phase': phase.name,
    if (config != null) 'config': config!.toJson(),
    'importedCompiled': importedCompiled,
  };

  /// Reads a saved record. Throws [FormatException] or [ConfigProblem] for
  /// anything that isn't a complete record of a known version.
  static ConnectionRecord fromJson(Object? json) {
    if (json is! Map || json['version'] != version) {
      throw const FormatException('Unsupported connection record');
    }
    final phase = ConnectionPhase.values
        .where((p) => p.name == json['phase'])
        .firstOrNull;
    final imported = json['importedCompiled'];
    if (phase == null || imported is! bool) {
      throw const FormatException('Incomplete connection record');
    }
    final hasConfig = json.containsKey('config');
    if (hasConfig == (phase == ConnectionPhase.disconnected)) {
      throw const FormatException('Inconsistent connection record');
    }
    return ConnectionRecord._(
      phase,
      hasConfig ? ClientConfig.fromJson(json['config']) : null,
      imported,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectionRecord &&
      other.phase == phase &&
      other.config == config &&
      other.importedCompiled == importedCompiled;

  @override
  int get hashCode => Object.hash(phase, config, importedCompiled);

  @override
  String toString() => 'ConnectionRecord(${phase.name})';
}

/// What a launch found in private storage.
sealed class SavedRecord {
  const SavedRecord();
}

/// No record: a fresh install, or legacy state from a personal build.
class NoRecord extends SavedRecord {
  const NoRecord();
}

class Saved extends SavedRecord {
  const Saved(this.record);
  final ConnectionRecord record;
}

/// A record that can't be read. Nothing is inferred from it.
class Unreadable extends SavedRecord {
  const Unreadable();
}

/// Keeps the [ConnectionRecord] in [directory], which should be the app's
/// no-backup folder.
///
/// Every save writes a temporary file, syncs it and renames it over the
/// record, so a reader sees either the old record or the new one.
class ConnectionStore {
  ConnectionStore(this.directory, {this.beforeReplace});

  final Directory directory;

  /// Runs after the temporary file is synced and before it replaces the
  /// record. Tests use it to stop a save midway.
  final Future<void> Function(ConnectionRecord record)? beforeReplace;

  File get _file => File('${directory.path}/connection.json');
  File get _temporary => File('${directory.path}/connection.json.tmp');

  Future<SavedRecord> load() async {
    final String text;
    try {
      text = await _file.readAsString();
    } on PathNotFoundException {
      return const NoRecord();
    } on FileSystemException {
      return const Unreadable();
    }
    try {
      return Saved(ConnectionRecord.fromJson(jsonDecode(text)));
    } on FormatException {
      return const Unreadable();
    } on ConfigProblem {
      return const Unreadable();
    }
  }

  Future<void> save(ConnectionRecord record) async {
    await directory.create(recursive: true);
    final handle = await _temporary.open(mode: FileMode.writeOnly);
    try {
      await handle.writeString(jsonEncode(record.toJson()));
      await handle.flush();
    } finally {
      await handle.close();
    }
    await beforeReplace?.call(record);
    await _temporary.rename(_file.path);
  }
}
