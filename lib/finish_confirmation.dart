import 'dart:async';

import 'package:material_ui/material_ui.dart';

class FinishConfirmation extends StatefulWidget {
  const FinishConfirmation({
    super.key,
    this.duration = const Duration(seconds: 5),
  });

  final Duration duration;

  @override
  State<FinishConfirmation> createState() => _FinishConfirmationState();
}

class _FinishConfirmationState extends State<FinishConfirmation>
    with WidgetsBindingObserver {
  late final Timer timer;
  late int remaining = widget.duration.inSeconds;
  bool closed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final seconds = widget.duration.inSeconds - timer.tick;
      if (seconds <= 0) {
        close(false);
      } else {
        setState(() => remaining = seconds);
      }
    });
  }

  void close(bool confirmed) {
    // Back or a barrier tap may already have started the exit animation.
    if (closed || ModalRoute.of(context)?.isCurrent != true) return;
    closed = true;
    timer.cancel();
    Navigator.of(context).pop(confirmed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      close(false);
    }
  }

  @override
  void dispose() {
    timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Finish this workout?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Continuing workout in $remaining s'),
        const SizedBox(height: 12),
        LinearProgressIndicator(value: remaining / widget.duration.inSeconds),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => close(true),
        child: const Text('Finish workout'),
      ),
      FilledButton(
        autofocus: true,
        onPressed: () => close(false),
        child: const Text('Continue workout'),
      ),
    ],
  );
}
