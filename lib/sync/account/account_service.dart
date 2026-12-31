import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

enum SignInProvider { apple, google }

// Who is signed in. The email and name stay with Firebase Auth and are only
// shown on this device; they're never written to Firestore or Storage
// (vault: Cloud Sync, "Privacy").
class SignedInAccount {
  final String uid;
  final String? email;
  final String? displayName;
  final SignInProvider? provider;

  const SignedInAccount({
    required this.uid,
    this.email,
    this.displayName,
    this.provider,
  });
}

// The player cancelled the sign-in sheet: not an error worth showing.
class SignInCancelled implements Exception {
  const SignInCancelled();
}

// Sign-in, behind an interface so the account flow is tested without
// Firebase.
abstract class AccountService {
  // False when this build has no Firebase config: sign-in is hidden.
  bool get available;
  SignedInAccount? get current;
  Future<SignedInAccount> signIn(SignInProvider provider);
  Future<void> signOut();
}

// Starts Firebase if this build has its config (ios/Runner/
// GoogleService-Info.plist, never committed). Without it the app runs as
// before, device only.
Future<bool> initFirebase() async {
  try {
    await Firebase.initializeApp();
    return true;
  } catch (e) {
    debugPrint('Firebase not configured; sign-in is off ($e)');
    return false;
  }
}

class FirebaseAccountService implements AccountService {
  @override
  final bool available;

  FirebaseAccountService({required this.available});

  FirebaseAuth get _auth => FirebaseAuth.instance;

  @override
  SignedInAccount? get current {
    if (!available) return null;
    final user = _auth.currentUser;
    return user == null ? null : _account(user);
  }

  // Apple and Google both go through Firebase Auth's own provider flow:
  // the native Apple sheet and a Google web sheet on iOS, a popup on the
  // web.
  @override
  Future<SignedInAccount> signIn(SignInProvider provider) async {
    final AuthProvider authProvider = provider == SignInProvider.apple
        ? (AppleAuthProvider()..addScope('email'))
        : GoogleAuthProvider();
    try {
      final credential = kIsWeb
          ? await _auth.signInWithPopup(authProvider)
          : await _auth.signInWithProvider(authProvider);
      return _account(credential.user!);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'canceled' ||
          e.code == 'web-context-canceled' ||
          e.code == 'popup-closed-by-user' ||
          e.code == 'cancelled-popup-request') {
        throw const SignInCancelled();
      }
      rethrow;
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();

  static SignedInAccount _account(User user) {
    SignInProvider? provider;
    for (final info in user.providerData) {
      if (info.providerId == 'apple.com') provider = SignInProvider.apple;
      if (info.providerId == 'google.com') provider = SignInProvider.google;
    }
    return SignedInAccount(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
      provider: provider,
    );
  }
}
