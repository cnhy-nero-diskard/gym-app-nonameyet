import 'package:cloud_firestore/cloud_firestore.dart';

import 'connection/services.dart';

typedef Fields = Map<String, dynamic>;

class JournalStore {
  JournalStore(String uid)
    : owner = services.firestore.collection('users').doc(uid);

  final DocumentReference<Fields> owner;
  DocumentReference<Fields> get draft => owner.collection('state').doc('draft');
  CollectionReference<Fields> get sessions => owner.collection('sessions');
}

// Keep both the identity of an edited line and the identities after an insertion.
List<Fields> reviseLines(
  List<Fields> old,
  String note,
  String Function() newId,
) {
  final texts = note.split('\n');
  var head = 0;
  while (head < old.length &&
      head < texts.length &&
      old[head]['text'] == texts[head]) {
    head++;
  }
  var tail = 0;
  while (tail < old.length - head &&
      tail < texts.length - head &&
      old[old.length - 1 - tail]['text'] == texts[texts.length - 1 - tail]) {
    tail++;
  }
  return [
    ...old.take(head),
    for (var i = head; i < texts.length - tail; i++)
      {
        'id': i < old.length - tail ? old[i]['id'] : newId(),
        'revision': i < old.length - tail ? (old[i]['revision'] as int) + 1 : 1,
        'text': texts[i],
      },
    ...old.skip(old.length - tail),
  ];
}
