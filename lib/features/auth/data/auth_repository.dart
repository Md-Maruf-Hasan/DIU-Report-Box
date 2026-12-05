import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, SupabaseClient;
import '../../../app/constants.dart';
import '../../../core/models/user_model.dart';

class AuthRepository {
  final FirebaseAuth _auth;
  final SupabaseClient? _supabaseOverride;
  SupabaseClient get _supabase => _supabaseOverride ?? Supabase.instance.client;

  AuthRepository({
    FirebaseAuth? auth,
    SupabaseClient? supabase,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _supabaseOverride = supabase;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Stream<User?> get userChanges => _auth.userChanges();

  User? get currentUser => _auth.currentUser;

  void _ensureUniversityEmail(String email) {
    if (!email.endsWith('@${AppConstants.allowedEmailDomain}')) {
      throw FirebaseAuthException(
        code: 'invalid-email-domain',
        message: 'Only @${AppConstants.allowedEmailDomain} emails are allowed.',
      );
    }
  }

  Future<UserModel> signUp({
    required String name,
    required String email,
    required String password,
    required String departmentId,
    String? studentId,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = name.trim();
    _ensureUniversityEmail(cleanEmail);

    // 1. Create Firebase Auth user
    final cred = await _auth.createUserWithEmailAndPassword(
      email: cleanEmail,
      password: password,
    );

    final user = cred.user!;

    // 2. Persist display name on Firebase Auth user
    await user.updateDisplayName(cleanName);

    final userModel = UserModel(
      uid: user.uid,
      name: cleanName,
      email: cleanEmail,
      departmentId: departmentId,
      studentId: studentId?.trim(),
      role: 'student',
      createdAt: DateTime.now(),
    );

    try {
      await _waitForSupabaseClaim(user);
      await _supabase.from('users').upsert(userModel.toSupabaseMap());
    } catch (e) {
      debugPrint('[AuthRepository] Supabase profile sync deferred: $e');
    }

    return userModel;
  }

  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    _ensureUniversityEmail(cleanEmail);
    final credential = await _auth.signInWithEmailAndPassword(
      email: cleanEmail,
      password: password,
    );
    final user = credential.user;
    if (user != null) {
      await user.getIdToken(true);
      try {
        await _waitForSupabaseClaim(user);
        await _ensureProfile(user);
      } catch (e) {
        debugPrint('[AuthRepository] Supabase profile sync deferred: $e');
      }
    }
    return credential;
  }

  Future<void> sendPasswordResetEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    _ensureUniversityEmail(cleanEmail);
    await _auth.sendPasswordResetEmail(email: cleanEmail);
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }

  Future<UserModel?> getUserProfile(String uid) async {
    final data =
        await _supabase.from('users').select().eq('id', uid).maybeSingle();
    return data == null ? null : UserModel.fromSupabase(data);
  }

  Future<void> _ensureProfile(User user) async {
    final existing = await _supabase
        .from('users')
        .select('id')
        .eq('id', user.uid)
        .maybeSingle();
    if (existing != null) return;

    await _supabase.from('users').insert({
      'id': user.uid,
      'email': user.email ?? '',
      'name': user.displayName ?? 'Student',
    });
  }

  Future<void> _waitForSupabaseClaim(User user) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      final token = await user.getIdTokenResult(true);
      if (token.claims?['role'] == 'authenticated') return;
      if (attempt < 7) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    throw StateError(
      'Supabase access is not ready for this Firebase account. '
      'Check the Firebase custom-claims function and try again.',
    );
  }

  Future<void> updateProfile({
    required String name,
    required String bio,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to update your profile.');
    }

    final cleanName = name.trim();
    await user.updateDisplayName(cleanName);
    await _supabase.from('users').update({
      'name': cleanName,
      'bio': bio.trim(),
    }).eq('id', user.uid);
  }

  Stream<UserModel?> watchUserProfile(String uid) {
    try {
      return _supabase
          .from('users')
          .stream(primaryKey: ['id'])
          .eq('id', uid)
          .map<UserModel?>((rows) {
            if (rows.isEmpty) return _fallbackUserModel(uid);
            return UserModel.fromSupabase(rows.first);
          })
          .transform(
            StreamTransformer<UserModel?, UserModel?>.fromHandlers(
              handleError: (Object error, StackTrace stackTrace,
                  EventSink<UserModel?> sink) {
                debugPrint(
                    '[AuthRepository] Falling back to auth user profile: $error');
                sink.add(_fallbackUserModel(uid));
              },
            ),
          );
    } catch (error) {
      debugPrint('[AuthRepository] Falling back to auth user profile: $error');
      return Stream.value(_fallbackUserModel(uid));
    }
  }

  UserModel? _fallbackUserModel(String uid) {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) return null;
    return UserModel(
      uid: user.uid,
      name: user.displayName ?? 'Student',
      email: user.email ?? '',
      departmentId: '',
    );
  }
}
