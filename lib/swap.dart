import 'package:material_ui/material_ui.dart';

import 'guidance.dart';
import 'interpretation.dart';
import 'model.dart';

Future<Json?> chooseSwap(
  BuildContext context,
  Json item,
  List<Json> gym,
  List<String> currentBusy,
  void Function(List<String>) updateBusy,
) {
  final busy = currentBusy.toSet();
  Json? suggestion;
  String? reason;
  bool loading = false;
  return showDialog<Json>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: Text("Swap ${item['exercise']}"),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Busy stations'),
            for (final station in gym)
              CheckboxListTile(
                title: Text(station['name']),
                value: busy.contains(station['name']),
                onChanged: loading
                    ? null
                    : (v) {
                        update(() {
                          if (v == true) {
                            busy.add(station['name']);
                          } else {
                            busy.remove(station['name']);
                          }
                          suggestion = null;
                          reason = null;
                        });
                        updateBusy(busy.toList());
                      },
              ),
            if (loading) const LinearProgressIndicator(),
            if (suggestion != null)
              Text("${suggestion!['exercise']} · ${suggestion!['station']}"),
            if (reason != null) Text(reason!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          if (suggestion != null)
            FilledButton(
              onPressed: () => Navigator.pop(c, suggestion),
              child: const Text('Use substitute'),
            )
          else
            FilledButton(
              onPressed: loading
                  ? null
                  : () async {
                      final available = swapOptions(item, gym, busy.toList());
                      if (available.isEmpty) {
                        update(
                          () => reason =
                              'No available alternatives in your gym list.',
                        );
                        return;
                      }
                      update(() {
                        loading = true;
                        reason = null;
                      });
                      try {
                        final candidate = await suggestSubstitute(
                          item,
                          available,
                        );
                        if (!c.mounted) return;
                        update(() {
                          final chosen = applySwap(
                            item,
                            candidate?['id'],
                            available,
                            busy.toList(),
                          );
                          suggestion = chosen == null
                              ? null
                              : {...chosen, 'suggestedBy': candidate!['model']};
                          reason = suggestion == null
                              ? 'No matching substitute found.'
                              : candidate!['reason'];
                        });
                      } catch (_) {
                        if (c.mounted) {
                          update(
                            () => reason = 'Unable to suggest a substitute. Try again when connected.',
                          );
                        }
                      } finally {
                        if (c.mounted) update(() => loading = false);
                      }
                    },
              child: const Text('Suggest substitute'),
            ),
        ],
      ),
    ),
  );
}
