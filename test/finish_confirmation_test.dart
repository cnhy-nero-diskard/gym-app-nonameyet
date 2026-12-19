import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/finish_confirmation.dart';

void main() {
  Future<List<bool?>> open(
    WidgetTester t, [
    FinishConfirmation dialog = const FinishConfirmation(),
  ]) async {
    final results = <bool?>[];
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    showDialog<bool>(
      context: t.element(find.byType(Scaffold)),
      builder: (_) => dialog,
    ).then(results.add);
    await t.pumpAndSettle();
    return results;
  }

  testWidgets('explicit confirmation resolves once even on a double tap', (
    t,
  ) async {
    final results = await open(t);
    await t.tap(find.text('Finish workout'));
    await t.tap(find.text('Finish workout'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 6));
    expect(results, [true]);
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('counts down five seconds then continues', (t) async {
    final results = await open(t);
    expect(find.text('Continuing workout in 5 s'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Continuing workout in 4 s'), findsOneWidget);
    expect(
      t
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .8,
    );
    expect(results, isEmpty);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('Continue is the default', (t) async {
    final results = await open(t);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).autofocus, isTrue);
    await t.tap(find.text('Continue workout'));
    await t.pumpAndSettle();
    expect(results, [false]);
  });

  for (final back in [true, false]) {
    testWidgets('${back ? "Back" : "Outside tap"} dismisses safely', (t) async {
      final results = await open(t);
      if (back) {
        await t.binding.handlePopRoute();
      } else {
        await t.tapAt(const Offset(5, 5));
      }
      await t.pumpAndSettle();
      expect(results, [null]);
    });
  }

  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.inactive,
  ]) {
    testWidgets('lifecycle $state', (t) async {
      final results = await open(t);
      t.binding.handleAppLifecycleStateChanged(state);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      if (state == AppLifecycleState.inactive) {
        expect(results, isEmpty);
        await t.tap(find.text('Continue workout'));
        await t.pumpAndSettle();
      }
      expect(results, [false]);
    });
  }
}
