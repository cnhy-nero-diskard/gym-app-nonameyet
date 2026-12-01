import 'package:material_ui/material_ui.dart';

void main() => runApp(const WorkoutJournal());

class WorkoutJournal extends StatelessWidget {
  const WorkoutJournal({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Workout journal',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff285c49)),
      ),
      home: const JournalHome(),
    );
  }
}

class JournalHome extends StatefulWidget {
  const JournalHome({super.key});

  @override
  State<JournalHome> createState() => _JournalHomeState();
}

class _JournalHomeState extends State<JournalHome> {
  int page = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(page == 0 ? 'Today' : 'History')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: IndexedStack(
            index: page,
            children: const [
              TextField(
                decoration: InputDecoration(
                  labelText: 'Workout note',
                  hintText: 'One line per finished exercise',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.multiline,
                maxLines: null,
              ),
              Text('No finished workouts yet.'),
            ],
          ),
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
