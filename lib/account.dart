import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

Future<void> connectFirebase() async {
  const local = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  if (local) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'demo-fitness-journal',
        appId: '1:123456789:android:abcdef',
        messagingSenderId: '123456789',
        projectId: 'demo-fitness-journal',
      ),
    );
    const host = String.fromEnvironment(
      'EMULATOR_HOST',
      defaultValue: '10.0.2.2',
    );
    await FirebaseAuth.instance.useAuthEmulator(
      host,
      9099,
      automaticHostMapping: false,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(
      host,
      8080,
      automaticHostMapping: false,
    );
  } else {
    const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
    if (project.isEmpty) {
      await Firebase.initializeApp();
    } else {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          projectId: project,
          appId: String.fromEnvironment('FIREBASE_APP_ID'),
          apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
          messagingSenderId: String.fromEnvironment('FIREBASE_SENDER_ID'),
        ),
      );
    }
    // Firebase AI Logic requires App Check. Release builds attest with Play
    // Integrity; other builds use a debug token registered in the console.
    const debugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kReleaseMode
          ? const AndroidPlayIntegrityProvider()
          : const AndroidDebugProvider(
              debugToken: debugToken == '' ? null : debugToken,
            ),
    );
  }
}

class SignIn extends StatefulWidget {
  const SignIn({super.key});

  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool creating = false;
  bool submitting = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (submitting) return;
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      final address = email.text.trim();
      if (creating) {
        await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: address,
          password: password.text,
        );
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: address,
          password: password.text,
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => error = e.message ?? e.code);
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = creating ? 'Create account' : 'Sign in';
    return Scaffold(
      appBar: AppBar(title: const Text('Pawisdom')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          TextField(
            controller: password,
            obscureText: true,
            onSubmitted: (_) => submit(),
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          if (error != null) Text(error!, semanticsLabel: error),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: submitting ? null : submit,
            child: Text(action),
          ),
          TextButton(
            onPressed: submitting
                ? null
                : () => setState(() {
                    creating = !creating;
                    error = null;
                  }),
            child: Text(
              creating ? 'Use existing account' : 'Create an account',
            ),
          ),
        ],
      ),
    );
  }
}
