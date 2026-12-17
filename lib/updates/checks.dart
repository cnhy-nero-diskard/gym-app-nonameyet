import 'package:flutter/services.dart';

import 'release.dart';

const updatesChannel = MethodChannel('pawisdom/updates');

class Checks {
  Checks({
    required this.enabled,
    this.now = DateTime.now,
    this.reader = discover,
  });
  final bool enabled;
  final DateTime Function() now;
  final Future<Release?> Function(int) reader;

  Future<Release?>? _running;
  bool _manual = false;
  Future<Release?> check({bool manual = false}) {
    if (!enabled) return Future.value();
    _manual |= manual;
    return _running ??= _check(manual).whenComplete(() {
      _running = null;
      _manual = false;
    });
  }

  Future<Release?> _check(bool startedManually) async {
    final state = (await updatesChannel.invokeMapMethod<String, int>('state'))!;
    if (!startedManually) {
      final time = now().millisecondsSinceEpoch;
      final last = state['attempt']!;
      if (last != 0 && time - last < Duration.millisecondsPerDay) {
        if (!_manual) return null;
      } else {
        await updatesChannel.invokeMethod<void>('attempt', time);
      }
    }
    final release = await reader(state['installed']!);
    if (!_manual && release != null && release.code <= state['skip']!) {
      return null;
    }
    return release;
  }

  Future<void> skip(Release release) =>
      updatesChannel.invokeMethod('skip', release.code);
}
