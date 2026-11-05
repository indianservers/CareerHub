import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class GoogleSignIn {
  static Future<FirebaseApp>? _initializing;
  static Future<FirebaseApp> prepare() => _initializing ??=
      Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: 'AIzaSyDcI-JnuODSigVHcosrSlyfIAr5L4FVIsA',
          authDomain: 'trainingplacement-c10df.firebaseapp.com',
          projectId: 'trainingplacement-c10df',
          storageBucket: 'trainingplacement-c10df.firebasestorage.app',
          messagingSenderId: '604581380107',
          appId: '1:604581380107:web:5b4f95dd8231a8548bc70e',
          measurementId: 'G-HXKNCK4XPF',
        ),
      ).catchError((Object error) {
        _initializing = null;
        throw error;
      });

  static Future<String> token() async {
    if (!kIsWeb) {
      throw Exception('Google sign-in is available in the web portal.');
    }
    await prepare();
    final auth = FirebaseAuth.instance;
    try {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      final result = await auth.signInWithPopup(provider);
      final token = await result.user?.getIdToken(true);
      if (token == null) {
        throw Exception('Google did not return a sign-in token.');
      }
      return token;
    } on FirebaseAuthException catch (error) {
      throw Exception(switch (error.code) {
        'popup-closed-by-user' ||
        'cancelled-popup-request' => 'Google sign-in was cancelled.',
        'popup-blocked' =>
          'Allow pop-ups for this site, then try Google sign-in again.',
        'unauthorized-domain' => 'This website must be authorized in Firebase Authentication settings.',
        'operation-not-allowed' || 'configuration-not-found' =>
          'Enable the Google provider in Firebase Authentication settings.',
        'network-request-failed' =>
          'Could not reach Google. Check your connection and try again.',
        _ => 'Google sign-in failed. Please try again (${error.code}).',
      });
    } finally {
      // Firebase proves identity only; the portal owns session persistence/MFA.
      await auth.signOut();
    }
  }
}
