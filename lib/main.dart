import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter/foundation.dart';

import 'updates/settings.dart';
import 'updates/checks.dart';
import 'account.dart';
import 'ai_settings.dart';
import 'connection/config.dart';
import 'connection/generation.dart';
import 'connection/services.dart';
import 'connection/session.dart';
import 'connection/startup.dart';
import 'history.dart';
import 'health.dart';
import 'gym.dart';
import 'weights.dart';
import 'import_notes.dart';
import 'rest_timer.dart';
import 'journal_store.dart';
import 'live_note.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WorkoutJournal());
}

class WorkoutJournal extends StatelessWidget {
  const WorkoutJournal({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pawisdom',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff285c49)),
      ),
      // Emulator mode is resolved before any saved configuration.
      home: UpdateHost(
        checks: Checks(
          enabled:
              kReleaseMode &&
              !useEmulators &&
              const String.fromEnvironment('FIREBASE_PROJECT_ID').isEmpty,
        ),
        child: useEmulators
            ? Connecting(connection: connectEmulators())
            : _startup(),
      ),
    );
  }

  /// A personal build is a transition build: it carries the configuration
  /// it offers to migrate. A public build carries none.
  static Widget _startup() {
    final ClientConfig? compiled;
    try {
      compiled = compiledConfig;
    } on ConfigProblem catch (problem) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              "This build's Firebase configuration is invalid: $problem",
            ),
          ),
        ),
      );
    }
    return Startup(journal: (_) => const AuthGate(), compiled: compiled);
  }
}

/// Starts the emulators' fixed configuration.
class Connecting extends StatelessWidget {
  const Connecting({super.key, required this.connection});
  final Future<void> connection;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: connection,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Pawisdom'),
              actions: const [UpdateSettings()],
            ),
            body: const SafeArea(
              child: Center(
                child: Text(
                  'Firebase configuration is unavailable. Check the project settings for this build.',
                ),
              ),
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Pawisdom'),
              actions: const [UpdateSettings()],
            ),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        return const AuthGate();
      },
    );
  }
}

/// Journal sign-in is separate from setup: each project has its own accounts.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, this.authState});

  final Stream<User?>? authState;

  @override
  Widget build(BuildContext context) {
    final session = ConnectionScope.maybeOf(context);
    // Disconnect unmounts the journal, which cancels its timers, listeners
    // and model work before pending writes are checked.
    if (session != null && session.closed) {
      return Disconnecting(session: session);
    }
    final generation = session?.generation;
    return StreamBuilder<User?>(
      stream: authState ?? services.auth.authStateChanges(),
      builder: (context, auth) {
        if (auth.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Pawisdom'),
              actions: const [UpdateSettings()],
            ),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final user = auth.data;
        return user == null
            ? const SignIn()
            : JournalHome(
                key: ValueKey('${user.uid}/${generation?.number}'),
                uid: user.uid,
                generation: generation,
              );
      },
    );
  }
}

class JournalHome extends StatefulWidget {
  const JournalHome({super.key, required this.uid, this.generation});
  final String uid;

  /// The connection generation this journal writes with.
  final Generation? generation;

  @override
  State<JournalHome> createState() => _JournalHomeState();
}

class _JournalHomeState extends State<JournalHome> with WidgetsBindingObserver {
  late final connection = ConnectedWorkouts(store);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    connection.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && page == 1) connection.refresh();
  }

  late final store = JournalStore(widget.uid, generation: widget.generation);
  int page = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(page == 0 ? 'Today' : 'History'),
        leading: UpdateHost.of(context)?.available == true
            ? const UpdateSettings()
            : null,
        actions: [
          if (page == 1)
            IconButton(
              tooltip: 'Connected workouts',
              icon: const Icon(Icons.watch_outlined),
              onPressed: () {
                connection.status();
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => HealthSettings(connection: connection),
                  ),
                );
              },
            ),
          if (page == 1)
            IconButton(
              tooltip: 'Import weigh-ins',
              icon: const Icon(Icons.monitor_weight_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => WeightImport(store: store)),
              ),
            ),
          IconButton(
            tooltip: 'Gym equipment',
            icon: const Icon(Icons.fitness_center),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => GymProfile(store: store)),
            ),
          ),
          if (page == 1)
            IconButton(
              tooltip: 'Import workout notes',
              icon: const Icon(Icons.note_add_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => HistoricalImport(store: store),
                ),
              ),
            ),
          IconButton(
            tooltip: 'AI settings',
            icon: const Icon(Icons.auto_awesome_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => AiSettings(store: store)),
            ),
          ),
          if (ConnectionScope.maybeOf(context) case final session?)
            IconButton(
              tooltip: 'Disconnect project',
              icon: const Icon(Icons.link_off),
              onPressed: () => confirmDisconnect(context, session),
            ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final session = ConnectionScope.maybeOf(context);
              if (session == null) {
                await services.auth.signOut();
              } else if (!await session.signOut(services.auth.signOut)) {
                return;
              }
              await RestTimer.clear(store.localKey, '');
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (ConnectionScope.maybeOf(context) case ConnectionSession(
              :final String message,
              :final dismiss,
            ))
              MaterialBanner(
                content: Text(message),
                actions: [
                  TextButton(onPressed: dismiss, child: const Text('OK')),
                ],
              ),
            Expanded(
              child: IndexedStack(
                index: page,
                children: [
                  LiveNote(store: store),
                  History(store: store),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page,
        onDestinationSelected: (index) {
          setState(() => page = index);
          if (index == 1) connection.refresh();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.edit_note), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }
}
