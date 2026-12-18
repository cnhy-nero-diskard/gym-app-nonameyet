import 'package:firebase_auth/firebase_auth.dart';

import 'updates/settings.dart';

import 'package:material_ui/material_ui.dart';

import 'connection/services.dart';
import 'connection/session.dart';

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
        await services.auth.createUserWithEmailAndPassword(
          email: address,
          password: password.text,
        );
      } else {
        await services.auth.signInWithEmailAndPassword(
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
      appBar: AppBar(
        actions: const [UpdateSettings()],
        title: const Text('Pawisdom'),
      ),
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
          if (ConnectionScope.maybeOf(context) case final session?) ...[
            const SizedBox(height: 24),
            Text(
              'Firebase project: ${session.projectId}. Your Pawisdom '
              'account belongs to this project.',
            ),
            TextButton(
              onPressed: submitting
                  ? null
                  : () => confirmDisconnect(context, session),
              child: const Text('Use a different project'),
            ),
          ],
        ],
      ),
    );
  }
}
