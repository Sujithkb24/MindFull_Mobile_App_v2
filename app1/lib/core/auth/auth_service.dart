import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Thin wrapper over Firebase Auth. Parents sign in with a custom token issued by
/// the backend after the Twilio Verify check (Firebase Phone Auth is not used).
class AuthService {
  AuthService([FirebaseAuth? auth]) : _auth = auth ?? FirebaseAuth.instance;
  final FirebaseAuth _auth;

  User? get currentUser => _auth.currentUser;
  Stream<User?> get idTokenChanges => _auth.idTokenChanges();

  Future<UserCredential> signIn(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  Future<UserCredential> signUp(String email, String password) async {
    final c = await _auth.createUserWithEmailAndPassword(
        email: email.trim(), password: password);
    try {
      await c.user?.sendEmailVerification(); // gentle reminder, not a blocker
    } catch (_) {}
    return c;
  }

  Future<UserCredential?> signInGoogle() async {
    final g = await GoogleSignIn().signIn();
    if (g == null) return null;
    final a = await g.authentication;
    return _auth.signInWithCredential(GoogleAuthProvider.credential(
        accessToken: a.accessToken, idToken: a.idToken));
  }

  Future<UserCredential> signInWithCustomToken(String token) =>
      _auth.signInWithCustomToken(token);

  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

  /// Adds email + password to an existing (parent) account.
  Future<void> linkEmail(String email, String password) async {
    final cred = EmailAuthProvider.credential(email: email.trim(), password: password);
    await _auth.currentUser?.linkWithCredential(cred);
  }

  /// Force-refresh so a freshly set role claim is present.
  Future<void> refreshToken() async => _auth.currentUser?.getIdToken(true);

  Future<void> signOut() async {
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    await _auth.signOut();
  }
}

/// Calm, non-revealing messages for Firebase error codes.
String authErrorKey(Object e) {
  if (e is FirebaseAuthException) {
    switch (e.code) {
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-credential':
      case 'invalid-email':
        return 'login_failed'; // same text so accounts are not revealed
      case 'too-many-requests':
        return 'too_many';
      case 'network-request-failed':
        return 'offline';
    }
  }
  return 'generic_error';
}
