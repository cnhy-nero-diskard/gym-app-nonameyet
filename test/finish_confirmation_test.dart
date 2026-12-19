import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pawisdom/finish_confirmation.dart';

void main() {
  Future<List<bool?>> open(
    WidgetTester t, {
    FinishConfirmation dialog = const FinishConfirmation(),
    bool settle = true,
  }) async {
    final results = <bool?>[];
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    showDialog<bool>(
      context: t.element(find.byType(Scaffold)),
      builder: (_) => dialog,
    ).then(results.add);
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
    return results;
  }

  testWidgets('ignores the opening double tap but keeps Continue available', (
    t,
  ) async {
    final results = await open(t, settle: false);
    expect(t.widget<TextButton>(find.byType(TextButton)).onPressed, isNull);
    expect(
      t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await t.pump(const Duration(milliseconds: 180));
    expect(t.widget<TextButton>(find.byType(TextButton)).onPressed, isNull);
    expect(results, isEmpty);
    await t.pump(const Duration(milliseconds: 121));
    expect(t.widget<TextButton>(find.byType(TextButton)).onPressed, isNotNull);
    await t.tap(find.text('Finish workout'));
    await t.tap(find.text('Finish workout'), warnIfMissed: false);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 6));
    expect(results, [true]);
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('a tap at the Finish overlap cannot confirm while opening', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 1080);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    final results = <bool?>[];
    final finish = find.byKey(const ValueKey('finish'));
    final confirmationButton = find.ancestor(
      of: find.text('Finish workout'),
      matching: find.byType(TextButton),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: const Alignment(0, .1),
            child: Builder(
              builder: (context) => FilledButton(
                key: const ValueKey('finish'),
                onPressed: () {
                  showDialog<bool>(
                    context: context,
                    builder: (_) => const FinishConfirmation(),
                  ).then(results.add);
                },
                child: const Text('Finish'),
              ),
            ),
          ),
        ),
      ),
    );

    await t.tap(finish);
    await t.pumpAndSettle();
    final overlap = t.getRect(finish).intersect(t.getRect(confirmationButton));
    expect(
      overlap.isEmpty,
      isFalse,
      reason:
          'Finish ${t.getRect(finish)} did not overlap '
          'confirmation ${t.getRect(confirmationButton)}',
    );
    final overlapPoint = overlap.center;
    expect(t.getRect(finish).contains(overlapPoint), isTrue);
    expect(t.getRect(confirmationButton).contains(overlapPoint), isTrue);

    await t.tap(find.text('Continue workout'));
    await t.pumpAndSettle();
    expect(results, [false]);

    Future<void> tapAt(Offset point) async {
      final gesture = await t.startGesture(point);
      await gesture.up();
      await t.pump();
    }

    await tapAt(overlapPoint);
    await t.pump(const Duration(milliseconds: 180));
    expect(t.widget<TextButton>(confirmationButton).onPressed, isNull);
    await tapAt(overlapPoint);
    await t.pumpAndSettle();
    expect(results.where((result) => result == true), isEmpty);

    if (find.byType(FinishConfirmation).evaluate().isEmpty) {
      await t.tap(finish);
      await t.pumpAndSettle();
    }
    await t.pump(kDoubleTapTimeout);
    await t.tap(find.text('Finish workout'));
    await t.pumpAndSettle();
    expect(results.where((result) => result == true), [true]);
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
