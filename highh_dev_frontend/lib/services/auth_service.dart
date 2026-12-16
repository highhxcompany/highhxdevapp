import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class AuthService extends ChangeNotifier {
  FirebaseAuth? get _authOrNull {
    try {
      return FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  User? get currentUser => _authOrNull?.currentUser;
  bool get isLoggedIn => _authOrNull?.currentUser != null;

  Stream<User?> get authStateChanges =>
      _authOrNull?.authStateChanges() ?? Stream.value(null);

  /// Clients never self-register. An account is created only by the admin
  /// (see functions/index.js: createClientAccount). This just signs in
  /// with the username-derived email + password the admin issued.
  Future<String?> signIn(String usernameOrEmail, String password) async {
    final auth = _authOrNull;
    if (auth == null) {
      return 'App isn\'t connected to a backend yet.';
    }
    try {
      final email = usernameOrEmail.contains('@')
          ? usernameOrEmail
          : '$usernameOrEmail@clients.highhdev.app';
      await auth.signInWithEmailAndPassword(email: email, password: password);
      return null;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-not-found':
        case 'invalid-email':
          return 'No account found for that ID.';
        case 'wrong-password':
        case 'invalid-credential':
          return 'Incorrect password.';
        case 'user-disabled':
          return 'This account has been disabled.';
        default:
          return 'Login failed. Please try again.';
      }
    } catch (_) {
      return 'Something went wrong. Please try again.';
    }
  }

  Future<void> signOut() async {
    await _authOrNull?.signOut();
  }
}
