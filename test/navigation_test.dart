import 'package:fitness_journal/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opens on the note and keeps it when visiting history', (
    tester,
  ) async {
    await tester.pumpWidget(const WorkoutJournal());
    await tester.enterText(find.byType(TextField), 'Row 12kg 10rps');
    await tester.tap(find.byIcon(Icons.history));
    await tester.pumpAndSettle();
    expect(find.text('No finished workouts yet.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.edit_note));
    await tester.pumpAndSettle();
    expect(find.text('Row 12kg 10rps'), findsOneWidget);
  });
}
