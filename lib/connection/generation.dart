import 'package:cloud_firestore/cloud_firestore.dart';

/// Work from a closed generation, refused so it can't write after disconnect
/// began.
class GenerationClosed implements Exception {
  const GenerationClosed();
  @override
  String toString() =>
      'Pawisdom is disconnecting, so this change was not saved.';
}

/// One span of a connection during which writes are allowed.
///
/// Disconnect closes the generation before it checks pending writes. Closing
/// is irreversible: a kept connection continues under [next], and anything
/// still holding the closed generation stays refused.
class Generation {
  Generation._(this.number);

  /// The first generation of a process.
  Generation.first() : this._(1);

  final int number;
  bool _open = true;
  final _claims = <String>{};

  bool get isOpen => _open;

  void close() => _open = false;

  /// The generation that continues a kept connection.
  Generation next() {
    if (_open) throw StateError('Close generation $number first');
    return Generation._(number + 1);
  }

  /// Throws [GenerationClosed] once closed.
  void check() {
    if (!_open) throw const GenerationClosed();
  }

  /// Starts [action] only while open, so a write that starts is pending by
  /// the time disconnect waits for pending writes.
  Future<T> guard<T>(Future<T> Function() action) {
    if (!_open) return Future.error(const GenerationClosed());
    return action();
  }

  /// Claims one piece of model work, such as `session/line/revision`, for this
  /// generation. False when it is already running here or the generation is
  /// closed, so a resumed retry runs once.
  bool claim(String key) => _open && _claims.add(key);

  void unclaim(String key) => _claims.remove(key);
}

/// The only way the journal writes to Firestore: every write is bound to the
/// generation that started it.
class Writer {
  Writer(this.generation, this.firestore);

  final Generation generation;
  final FirebaseFirestore firestore;

  Future<void> set<T>(
    DocumentReference<T> ref,
    T data, [
    SetOptions? options,
  ]) => generation.guard(() => ref.set(data, options));

  Future<void> update<T>(DocumentReference<T> ref, Map<Object, Object?> data) =>
      generation.guard(() => ref.update(data));

  /// Builds and commits one batch.
  Future<void> commit(void Function(WriteBatch batch) build) =>
      generation.guard(() {
        final batch = firestore.batch();
        build(batch);
        return batch.commit();
      });

  /// Runs a transaction that aborts if the generation closes while it reads.
  Future<T> transaction<T>(Future<T> Function(Transaction t) body) =>
      generation.guard(
        () => firestore.runTransaction((t) async {
          generation.check();
          final result = await body(t);
          generation.check();
          return result;
        }),
      );
}
