import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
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
  // Who is signed in once the saved session has been restored at launch.
  Future<SignedInAccount?> settled();
  Future<SignedInAccount> signIn(SignInProvider provider);
  Future<void> signOut();
  // Asks the provider to confirm who the player is, before a deletion.
  // Throws [SignInCancelled] if they back out.
  Future<void> reauthenticate();
  // Deletes the sign-in itself (vault: Cloud Sync, "Delete my account").
  Future<void> deleteAccount();
}

// Starts Firebase if this build has its config (ios/Runner/
// GoogleService-Info.plist, never committed). Without it the app runs as
// before, device only.
//
// A debug build run with --dart-define=QV_FIREBASE_EMULATOR=true talks only
// to the Local Emulator Suite on this Mac (firebase/firebase.json), never to
// the real project, and signs in a fake Google account (vault: Cloud Sync,
// "Testing").
const useFirebaseEmulator =
    kDebugMode && bool.fromEnvironment('QV_FIREBASE_EMULATOR');

Future<bool> initFirebase() async {
  try {
    await Firebase.initializeApp();
    if (useFirebaseEmulator) {
      await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
      FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8080);
      await FirebaseStorage.instance.useStorageEmulator('localhost', 9199);
      debugPrint('Firebase: using the local emulators');
    }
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

  @override
  Future<SignedInAccount?> settled() async {
    if (!available) return null;
    final user = await _auth.authStateChanges().first;
    return user == null ? null : _account(user);
  }

  @override
  Future<void> reauthenticate() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Not signed in');
    try {
      if (useFirebaseEmulator) {
        await user.reauthenticateWithCredential(_emulatorCredential());
      } else if (kIsWeb) {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
      } else {
        await user.reauthenticateWithProvider(GoogleAuthProvider());
      }
    } on FirebaseAuthException catch (e) {
      if (_cancelled(e)) throw const SignInCancelled();
      rethrow;
    }
  }

  @override
  Future<void> deleteAccount() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Not signed in');
    await user.delete();
  }

  static bool _cancelled(FirebaseAuthException e) =>
      e.code == 'canceled' ||
      e.code == 'web-context-canceled' ||
      e.code == 'popup-closed-by-user' ||
      e.code == 'cancelled-popup-request';

  // The Auth emulator accepts an unsigned token: a fake Google account,
  // no real sign-in.
  static AuthCredential _emulatorCredential() => GoogleAuthProvider.credential(
          idToken: jsonEncode({
        'sub': 'dev-player',
        'email': 'dev.player@example.com',
        'email_verified': true,
        'name': 'Dev Player',
      }));

  // Apple and Google both go through Firebase Auth's own provider flow:
  // the native Apple sheet and a Google web sheet on iOS, a popup on the
  // web.
  @override
  Future<SignedInAccount> signIn(SignInProvider provider) async {
    if (useFirebaseEmulator && provider == SignInProvider.google) {
      final credential =
          await _auth.signInWithCredential(_emulatorCredential());
      return _account(credential.user!);
    }
    final AuthProvider authProvider = provider == SignInProvider.apple
        ? (AppleAuthProvider()..addScope('email'))
        : GoogleAuthProvider();
    try {
      final credential = kIsWeb
          ? await _auth.signInWithPopup(authProvider)
          : await _auth.signInWithProvider(authProvider);
      return _account(credential.user!);
    } on FirebaseAuthException catch (e) {
      if (_cancelled(e)) throw const SignInCancelled();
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
