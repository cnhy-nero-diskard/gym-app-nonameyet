import 'dart:async';

import 'package:fitness_journal/model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a delayed interpretation cannot replace edits or reviewed values',
    () async {
      final original = {
        'revision': 1,
        'scope': 'A',
        'state': 'pending',
        'annotation': {'ruleRevision': 1},
      };
      for (final newer in [
        {...original, 'revision': 2},
        {...original, 'state': 'reviewed'},
        {...original, 'scope': 'B'},
      ]) {
        var current = original;
        final response = Completer<void>();
        final pending = response.future.then((_) {
          if (acceptsModel(current, original)) {
            current = {...original, 'state': 'suggested'};
          }
        });
        current = newer;
        response.complete();
        await pending;
        expect(current, newer);
      }
      expect(acceptsModel(original, original), isTrue);
    },
  );
}
