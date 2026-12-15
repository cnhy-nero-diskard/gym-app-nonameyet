import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'jev.dart';
import 'journal_store.dart';
import 'connection/services.dart';

/// The field in `users/{uid}/settings/ai` that holds the account's Jev key.
const jevKeyField = 'typesafeApiKey';

DocumentReference<Map<String, dynamic>> aiSettings(String uid) => services
    .firestore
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

Future<void> saveJevKey(JournalStore store, String key) => store.writer.set(
  aiSettings(store.owner.id),
  {jevKeyField: key.trim()},
  SetOptions(merge: true),
);

Future<void> removeJevKey(JournalStore store) => store.writer.set(
  aiSettings(store.owner.id),
  {jevKeyField: FieldValue.delete()},
  SetOptions(merge: true),
);

/// A key source that only ever reads the signed-in account's own key.
KeySource accountKeySource({
  String? Function()? currentUid,
  Future<String?> Function(String uid)? read,
}) {
  final uid = currentUid ?? () => services.auth.currentUser?.uid;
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

/// Lets the signed-in account add, replace and remove its Jev key.
class AiSettings extends StatefulWidget {
  const AiSettings({super.key, required this.store, this.checkKey});
  final JournalStore store;
  String get uid => store.owner.id;

  /// Checks a key with Jev before it is saved. Injectable for tests.
  final Future<KeyCheck> Function(String key)? checkKey;

  @override
  State<AiSettings> createState() => _AiSettingsState();
}

class _AiSettingsState extends State<AiSettings> {
  final field = TextEditingController();
  late final settings = aiSettings(widget.uid).snapshots();
  bool busy = false;
  String? message;

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void _write(Future<void> write, String done) {
    // An offline write completes only when it reaches the server, so the
    // screen follows the local snapshot instead of waiting for it.
    write.catchError((Object _) {
      if (mounted) setState(() => message = 'Could not update the key.');
    });
    field.clear();
    setState(() => message = done);
  }

  Future<void> save() async {
    final key = field.text.trim();
    if (key.isEmpty || busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    final check = widget.checkKey ?? JevDecider(() async => null).checkKey;
    final result = await check(key);
    if (!mounted) return;
    setState(() => busy = false);
    switch (result) {
      case KeyCheck.rejected:
        setState(() => message = 'Jev rejected this key. Nothing was saved.');
      case KeyCheck.accepted:
        _write(saveJevKey(widget.store, key), 'Key saved.');
      case KeyCheck.unchecked:
        _write(
          saveJevKey(widget.store, key),
          'Key saved, but Jev could not be reached to check it.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI settings')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: settings,
        builder: (context, snapshot) {
          final saved = snapshot.data?.data()?[jevKeyField];
          final hasKey = saved is String && saved.trim().isNotEmpty;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'Lines with comments, and substitute requests, are sent to '
                'Jev by TypeSafe AI, or to Gemini when Jev is unavailable. '
                'Without a key, Gemini answers every request. Your key is '
                'stored with your account and sent only to Jev.',
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Jev API key'),
                subtitle: Text(hasKey ? maskKey(saved) : 'No key saved'),
                trailing: hasKey
                    ? TextButton(
                        onPressed: busy
                            ? null
                            : () => _write(
                                removeJevKey(widget.store),
                                'Key removed. Gemini answers from now on.',
                              ),
                        child: const Text('Remove key'),
                      )
                    : null,
              ),
              TextField(
                controller: field,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                onSubmitted: (_) => save(),
                decoration: InputDecoration(
                  labelText: hasKey ? 'New Jev API key' : 'Jev API key',
                ),
              ),
              const SizedBox(height: 16),
              if (busy) const LinearProgressIndicator(),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(hasKey ? 'Replace key' : 'Save key'),
              ),
              if (message != null) ...[
                const SizedBox(height: 16),
                Text(message!),
              ],
            ],
          );
        },
      ),
    );
  }
}
