import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'jev.dart';

/// The field in `users/{uid}/settings/ai` that holds the account's Jev key.
const jevKeyField = 'typesafeApiKey';

DocumentReference<Map<String, dynamic>> aiSettings(String uid) =>
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('settings')
        .doc('ai');

/// Reads [uid]'s Jev key from the cache first and the server on a miss.
Future<String?> readJevKey(String uid) async {
  final ref = aiSettings(uid);
  DocumentSnapshot<Map<String, dynamic>> snapshot;
  try {
    snapshot = await ref.get(const GetOptions(source: Source.cache));
  } on FirebaseException {
    snapshot = await ref.get();
  }
  final key = snapshot.data()?[jevKeyField];
  return key is String && key.trim().isNotEmpty ? key.trim() : null;
}

Future<void> saveJevKey(String uid, String key) =>
    aiSettings(uid).set({jevKeyField: key.trim()}, SetOptions(merge: true));

Future<void> removeJevKey(String uid) =>
    aiSettings(uid)
        .set({jevKeyField: FieldValue.delete()}, SetOptions(merge: true));

/// A key source that only ever reads the signed-in account's own key.
KeySource accountKeySource({
  String? Function()? currentUid,
  Future<String?> Function(String uid)? read,
}) {
  final uid = currentUid ?? () => FirebaseAuth.instance.currentUser?.uid;
  final reader = read ?? readJevKey;
  return () async {
    final current = uid();
    return current == null ? null : reader(current);
  };
}

/// Shows only the last four characters of a key.
String maskKey(String key) {
  final k = key.trim();
  return k.length <= 4 ? '••••' : '••••${k.substring(k.length - 4)}';
}
