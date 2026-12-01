import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'journal_store.dart';
import 'live_note.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(WorkoutJournal(connection: connectFirebase()));
}

class WorkoutJournal extends StatelessWidget {
  const WorkoutJournal({super.key, required this.connection});
  final Future<void> connection;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Workout journal',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff285c49)),
      ),
      home: FutureBuilder<void>(
        future: connection,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Scaffold(
              body: SafeArea(
                child: Center(
                  child: Text(
                    'Firebase configuration is unavailable. Check the project settings for this build.',
                  ),
                ),
              ),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return StreamBuilder<User?>(
            stream: FirebaseAuth.instance.authStateChanges(),
            builder: (context, auth) {
              if (auth.connectionState == ConnectionState.waiting) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              final user = auth.data;
              return user == null
                  ? const SignIn()
                  : JournalHome(key: ValueKey(user.uid), uid: user.uid);
            },
          );
        },
      ),
    );
  }
}

class JournalHome extends StatefulWidget {
  const JournalHome({super.key, required this.uid});
  final String uid;

  @override
  State<JournalHome> createState() => _JournalHomeState();
}

class _JournalHomeState extends State<JournalHome> {
  late final store = JournalStore(widget.uid);
  int page = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(page == 0 ? 'Today' : 'History'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(
          index: page,
          children: [
            LiveNote(store: store),
            StreamBuilder(
              stream: store.sessions.snapshots(includeMetadataChanges: true),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Unable to load workout history.'),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final sessions = snapshot.requireData.docs;
                if (sessions.isEmpty) {
                  return const Center(child: Text('No finished workouts yet.'));
                }
                return ListView(
                  children: [
                    for (final session in sessions)
                      ListTile(
                        title: Text(session.data()['original'] as String),
                        subtitle: Text(
                          session.metadata.hasPendingWrites
                              ? 'Workout note · waiting to sync'
                              : 'Workout note',
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page,
        onDestinationSelected: (index) => setState(() => page = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.edit_note), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }
}
