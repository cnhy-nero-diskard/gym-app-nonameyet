import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'interpretation.dart';

Future<Json> askModel(String route, Json input) async {
  const local = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  const host = String.fromEnvironment(
    'EMULATOR_HOST',
    defaultValue: '10.0.2.2',
  );
  const base = String.fromEnvironment(
    'MODEL_ENDPOINT',
    defaultValue: local ? 'http://$host:8787' : '',
  );
  if (base.isEmpty) throw StateError('Model endpoint is not configured');
  final uri = Uri.parse(base).resolve('/$route');
  if (uri.scheme != 'https' && !(local && uri.scheme == 'http')) {
    throw StateError('Secure model endpoint required');
  }
  final token = await FirebaseAuth.instance.currentUser?.getIdToken();
  if (token == null) throw StateError('Sign in to interpret this note');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.write(jsonEncode(input));
    final response = await request.close().timeout(const Duration(seconds: 65));
    if (response.statusCode != 200) throw HttpException('Model unavailable');
    final result = jsonDecode(
      await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 10)),
    );
    if (result is! Json || result['revision'] != input['revision']) {
      throw const FormatException('Invalid model revision');
    }
    return result;
  } finally {
    client.close(force: true);
  }
}

bool acceptsModel(Json? current, Json requested) =>
    current != null &&
    current['revision'] == requested['revision'] &&
    current['scope'] == requested['scope'] &&
    current['state'] != 'reviewed' &&
    current['annotation']['ruleRevision'] ==
        requested['annotation']['ruleRevision'];

Future<Json> contextualize(
  Json line,
  Json entry,
  Json rules,
  List<Json> equipment,
) async {
  final result = await askModel('interpret', {
    'text': line['text'],
    'revision': line['revision'],
    'rules': rules,
    'equipment': equipment,
  });
  final context = result['context'];
  if (context is! Json ||
      !['exercise', 'effort', 'during', 'after'].every(
        (k) => context[k] is String && (context[k] as String).length <= 160,
      )) {
    throw const FormatException('Invalid interpretation');
  }
  final a = Map<String, dynamic>.from(entry['annotation']);
  if (a['exercise']['value'] == null && context['exercise'].isNotEmpty) {
    a['exercise'] = Fact(
      context['exercise'],
      'inferred',
      line['text'],
    ).toJson();
  }
  a['context'] = context;
  return {...entry, 'state': 'suggested', 'annotation': a};
}

Future<void> updateFinishedAnnotation(
  DocumentReference<Json> session,
  String lineId,
  Json request,
  Json result,
) async {
  await FirebaseFirestore.instance.runTransaction((transaction) async {
    final snapshot = await transaction.get(session);
    final current = readAnnotations(snapshot.data()?['annotations'])[lineId];
    if (acceptsModel(current, request)) {
      transaction.update(session, {'annotations.$lineId': result});
    }
  });
}

String previewText(Json a) {
  final context = a['context'] as Map? ?? {};
  return [
    for (final key in ['effort', 'during', 'after'])
      if ((context[key] ?? '').isNotEmpty) '$key · ${context[key]}',
  ].join('\n');
}
