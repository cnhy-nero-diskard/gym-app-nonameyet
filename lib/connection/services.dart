import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'config.dart';
import 'debug.dart';

/// Whether this build talks to the local Auth and Firestore emulators.
const useEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');

/// The services of the one Firebase app this process connected to.
class FirebaseServices {
  FirebaseServices._(this.app)
    : auth = FirebaseAuth.instanceFor(app: app),
      firestore = FirebaseFirestore.instanceFor(app: app),
      appCheck = FirebaseAppCheck.instanceFor(app: app);

  final FirebaseApp app;
  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
  final FirebaseAppCheck appCheck;

  FirebaseAI get ai => FirebaseAI.googleAI(app: app);
}

FirebaseServices? _bound;

/// The bound services. Throws until a connection's options were checked, so
/// nothing reaches the journal before then.
FirebaseServices get services =>
    _bound ?? (throw StateError('No Firebase project is connected yet.'));

/// Whether services are bound in this process.
bool get servicesBound => _bound != null;

/// The connected app's options don't match the saved record.
class OptionsMismatch implements Exception {
  const OptionsMismatch();
  @override
  String toString() =>
      'Firebase started with a different project than the saved one.';
}

FirebaseOptions optionsFor(ClientConfig config) => FirebaseOptions(
  apiKey: config.apiKey,
  appId: config.appId,
  messagingSenderId: config.projectNumber,
  projectId: config.projectId,
);

bool optionsMatch(FirebaseOptions options, ClientConfig config) =>
    options.projectId == config.projectId &&
    options.appId == config.appId &&
    options.apiKey == config.apiKey &&
    options.messagingSenderId == config.projectNumber;

Future<FirebaseApp>? _defaultApp;

/// Initializes the default app once per process. A failure is kept, never
/// retried in the same process: a half-initialized default app can't be
/// disposed reliably.
Future<FirebaseApp> _initializeOnce(FirebaseOptions options) =>
    _defaultApp ??= Firebase.initializeApp(options: options);

/// Initializes the default app from a saved configuration and binds its
/// services once its options match. Never binds another configuration.
Future<FirebaseServices> _bindProject(ClientConfig config) async {
  final app = await _initializeOnce(optionsFor(config));
  if (!optionsMatch(app.options, config)) throw const OptionsMismatch();
  if (_bound case final bound?) {
    if (!identical(bound.app, app)) throw const OptionsMismatch();
    return bound;
  }
  final services = FirebaseServices._(app);
  if (connectionEmulatorHost.isNotEmpty) {
    await services.auth.useAuthEmulator(
      connectionEmulatorHost,
      9099,
      automaticHostMapping: false,
    );
    services.firestore.useFirestoreEmulator(
      connectionEmulatorHost,
      8080,
      automaticHostMapping: false,
    );
  }
  _bound = services;
  await checkpoint('connect:bound ${config.projectId}');
  return services;
}

/// Starts Firebase for a saved configuration, binds its services and
/// activates App Check. Safe to call again to retry App Check: the services
/// stay bound, so a failed setup can still check its pending writes.
Future<FirebaseServices> connectProject(ClientConfig config) async {
  final services = await _bindProject(config);
  await checkpoint('connect:app-check');
  await activateAppCheck(services.appCheck);
  return services;
}

/// Starts Firebase for cleanup only: no App Check and no network use.
Future<FirebaseServices> startForCleanup(ClientConfig config) =>
    _bindProject(config);

/// Firebase AI Logic requires App Check. Release builds attest with Play
/// Integrity; other builds use a debug token registered in the console.
Future<void> activateAppCheck(FirebaseAppCheck appCheck) {
  const debugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');
  return appCheck.activate(
    providerAndroid: kReleaseMode
        ? const AndroidPlayIntegrityProvider()
        : const AndroidDebugProvider(
            debugToken: debugToken == '' ? null : debugToken,
          ),
  );
}

/// The fixed demo project the local emulators serve.
const emulatorOptions = FirebaseOptions(
  apiKey: 'demo-fitness-journal',
  appId: '1:123456789:android:abcdef',
  messagingSenderId: '123456789',
  projectId: 'demo-fitness-journal',
);

/// Connects to the local emulators. Emulator mode is resolved before any
/// saved configuration and skips App Check.
Future<FirebaseServices> connectEmulators() async {
  if (_bound case final bound?) return bound;
  final app = await _initializeOnce(emulatorOptions);
  final services = FirebaseServices._(app);
  const host = String.fromEnvironment(
    'EMULATOR_HOST',
    defaultValue: '10.0.2.2',
  );
  await services.auth.useAuthEmulator(host, 9099, automaticHostMapping: false);
  services.firestore.useFirestoreEmulator(
    host,
    8080,
    automaticHostMapping: false,
  );
  return _bound = services;
}

/// A personal build's compiled configuration, or null in a public build.
/// Throws a [ConfigProblem] when the compiled values are inconsistent.
ClientConfig? get compiledConfig {
  const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  if (projectId.isEmpty) return null;
  return ClientConfig.fromJson({
    'projectId': projectId,
    'projectNumber': const String.fromEnvironment('FIREBASE_SENDER_ID'),
    'appId': const String.fromEnvironment('FIREBASE_APP_ID'),
    'apiKey': const String.fromEnvironment('FIREBASE_API_KEY'),
  });
}
