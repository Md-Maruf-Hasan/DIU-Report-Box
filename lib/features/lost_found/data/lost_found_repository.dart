import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/lost_found_model.dart';
import '../../../core/services/supabase_storage_service.dart';

class LostFoundRepository {
  final SupabaseClient _supabase;
  final SupabaseStorageService _storage;
  final FirebaseAuth _auth;

  LostFoundRepository({
    SupabaseClient? supabase,
    SupabaseStorageService? storage,
    FirebaseAuth? auth,
  })  : _supabase = supabase ?? Supabase.instance.client,
        _storage = storage ?? SupabaseStorageService(),
        _auth = auth ?? FirebaseAuth.instance;

  Stream<List<LostFoundModel>> watchFeed({
    String? typeFilter,
    String? categoryFilter,
    String? searchQuery,
  }) {
    return _supabase
        .from('lost_found')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .asyncMap((rows) async {
          var items = await Future.wait(rows.map(_withSignedImages));
          if (typeFilter == 'resolved') {
            items = items.where((item) => item.status == 'resolved').toList();
          } else {
            items = items.where((item) => item.status == 'open').toList();
            if (typeFilter != null && typeFilter != 'all') {
              items = items.where((item) => item.type == typeFilter).toList();
            }
          }
          if (categoryFilter != null && categoryFilter != 'all') {
            items =
                items.where((item) => item.category == categoryFilter).toList();
          }
          final query = searchQuery?.trim().toLowerCase() ?? '';
          if (query.isNotEmpty) {
            items = items
                .where((item) =>
                    item.title.toLowerCase().contains(query) ||
                    item.description.toLowerCase().contains(query))
                .toList();
          }
          return items;
        });
  }

  Future<void> createPost({
    required String type,
    required String title,
    required String description,
    required String category,
    required String location,
    required DateTime date,
    required List<File> imageFiles,
    String? contact,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');

    final userData = await _supabase
        .from('users')
        .select('name')
        .eq('id', user.uid)
        .maybeSingle();
    final authorName = userData?['name'] as String? ?? 'Student';
    final postId = const Uuid().v4();
    final imagePaths = <String>[];
    for (var i = 0; i < imageFiles.length && i < 3; i++) {
      imagePaths.add(await _storage.uploadFile(
        file: imageFiles[i],
        folder: '${user.uid}/lostFound/$postId',
        contentType: 'image/jpeg',
      ));
    }

    final post = LostFoundModel(
      id: postId,
      type: type,
      title: title,
      description: description,
      category: category,
      location: location,
      date: date,
      imageUrls: imagePaths,
      contact: contact,
      status: 'open',
      authorUid: user.uid,
      authorName: authorName,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await _supabase.from('lost_found').insert(post.toSupabaseMap());
  }

  Future<void> markResolved(String postId) async {
    await _supabase
        .from('lost_found')
        .update({
          'status': 'resolved',
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', postId)
        .select('id')
        .single();
  }

  Future<void> deletePost(String postId) async {
    await _supabase
        .from('lost_found')
        .delete()
        .eq('id', postId)
        .select('id')
        .single();
  }

  Future<void> reportContent({
    required String targetId,
    required String reason,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');
    await _supabase.from('moderation_reports').insert({
      'target_type': 'lostFound',
      'target_id': targetId,
      'reason': reason,
      'by_uid': user.uid,
    });
  }

  Future<LostFoundModel> _withSignedImages(Map<String, dynamic> row) async {
    final model = LostFoundModel.fromSupabase(row);
    final urls = await Future.wait(model.imageUrls.map(_storage.resolveUrl));
    return LostFoundModel(
      id: model.id,
      type: model.type,
      title: model.title,
      description: model.description,
      category: model.category,
      location: model.location,
      date: model.date,
      imageUrls: urls,
      contact: model.contact,
      status: model.status,
      authorUid: model.authorUid,
      authorName: model.authorName,
      createdAt: model.createdAt,
      updatedAt: model.updatedAt,
    );
  }
}
