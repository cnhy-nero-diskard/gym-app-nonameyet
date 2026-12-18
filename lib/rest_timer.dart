import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum RestStatus { unknown, running, idle, unavailable }

bool restBlocksUpdates(RestStatus status) => status != RestStatus.idle;

class RestTimer extends StatefulWidget {
  const RestTimer({
    super.key,
    required this.owner,
    required this.session,
    required this.onStart,
    this.onStatus,
    this.now = _now,
  });
  final String owner;
  final String session;
  final VoidCallback onStart;
  final ValueChanged<RestStatus>? onStatus;
  final int Function() now;

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  static const channel = MethodChannel('fitness_journal/rest');
  static Future<void> clear(String owner, String session) => channel
      .invokeMethod<dynamic>('clear', {'owner': owner, 'session': session})
      .then((_) {});

  @override
  State<RestTimer> createState() => _RestTimerState();
}

class _RestTimerState extends State<RestTimer> with WidgetsBindingObserver {
  Timer? ticker;
  int seconds = 90;
  int deadline = 0;
  bool alerts = true;
  bool exact = true;
  bool ready = false;
  String? problem;
  int request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    call('read');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) call('read');
  }

  @override
  void dispose() {
    ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  int get now => widget.now();
  int get remaining => math.max(0, ((deadline - now) / 1000).ceil());

  Future<void> call(
    String command, [
    Map<String, dynamic> args = const {},
  ]) async {
    final current = ++request;
    ticker?.cancel();
    widget.onStatus?.call(RestStatus.unknown);
    try {
      final data = await RestTimer.channel.invokeMapMethod<String, dynamic>(
        command,
        {'owner': widget.owner, 'session': widget.session, ...args},
      );
      if (!mounted || current != request) return;
      if (data == null) throw StateError('Rest timer returned no status');
      setState(() {
        seconds = data['seconds'];
        deadline = data['deadline'];
        alerts = data['alerts'];
        exact = data['exact'];
        ready = true;
        problem = null;
      });
      final status = remaining > 0 ? RestStatus.running : RestStatus.idle;
      widget.onStatus?.call(status);
      if (status == RestStatus.running) {
        ticker = Timer.periodic(const Duration(milliseconds: 250), (timer) {
          if (current != request) {
            timer.cancel();
            return;
          }
          if (remaining == 0) {
            timer.cancel();
            widget.onStatus?.call(RestStatus.idle);
          }
          if (mounted) setState(() {});
        });
      }
    } catch (error) {
      if (!mounted || current != request) return;
      setState(
        () => problem = error is PlatformException
            ? error.message ?? error.code
            : error.toString(),
      );
      widget.onStatus?.call(RestStatus.unavailable);
    }
  }

  Future<void> configure() async {
    var input = '$seconds';
    final value = await showDialog<int>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Rest duration'),
          content: TextFormField(
            initialValue: input,
            onChanged: (v) => input = v,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Seconds (1–3600)'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final number = int.tryParse(input);
                if (number != null && number >= 1 && number <= 3600) {
                  Navigator.pop(context, number);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    if (!mounted || value == null) return;
    final adjusted = remaining > 0
        ? math.max(now, deadline + (value - seconds) * 1000)
        : null;
    await call('duration', {'seconds': value});
    if (adjusted != null && mounted) {
      await call('schedule', {'deadline': adjusted});
    }
  }

  @override
  Widget build(BuildContext context) {
    final display = deadline == 0
        ? '$seconds s'
        : remaining == 0
        ? 'Rest complete'
        : '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: ready
                  ? () {
                      widget.onStart();
                      call('schedule', {'deadline': now + seconds * 1000});
                    }
                  : null,
              icon: const Icon(Icons.timer_outlined),
              label: const Text('Rest'),
            ),
            Text(display, style: Theme.of(context).textTheme.titleLarge),
            IconButton(
              onPressed: ready ? configure : null,
              tooltip: 'Rest duration',
              icon: const Icon(Icons.tune),
            ),
          ],
        ),
        if (!alerts || !exact)
          TextButton(
            onPressed: () => call('access'),
            child: Text(
              alerts ? 'Allow precise rest alerts' : 'Enable rest alerts',
            ),
          ),
        if (problem != null) Text(problem!),
        if (problem != null)
          TextButton(
            onPressed: () => call('read'),
            child: const Text('Retry rest timer'),
          ),
      ],
    );
  }
}
