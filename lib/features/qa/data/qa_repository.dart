import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/qa_post_model.dart';
import '../../../core/services/supabase_storage_service.dart';

class QaRepository {
  final SupabaseClient _supabase;
  final SupabaseStorageService _storage;
  final FirebaseAuth _auth;

  QaRepository({
    SupabaseClient? supabase,
    SupabaseStorageService? storage,
    FirebaseAuth? auth,
  })  : _supabase = supabase ?? Supabase.instance.client,
        _storage = storage ?? SupabaseStorageService(),
        _auth = auth ?? FirebaseAuth.instance;

  Stream<List<QaPostModel>> watchFeed({
    String sortBy = 'newest',
    String searchQuery = '',
  }) {
    final orderColumn = sortBy == 'active' ? 'comment_count' : 'created_at';
    return _supabase
        .from('qa_posts')
        .stream(primaryKey: ['id'])
        .order(orderColumn, ascending: false)
        .asyncMap((rows) async {
          final posts = await Future.wait(rows.map(_withSignedImage));
          final query = searchQuery.trim().toLowerCase();
          if (query.isEmpty) return posts;
          return posts
              .where((post) =>
                  post.title.toLowerCase().contains(query) ||
                  post.body.toLowerCase().contains(query))
              .toList();
        });
  }

  Future<void> createPost({
    required String title,
    required String body,
    required bool isAnonymous,
    File? imageFile,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');

    String? imagePath;
    if (imageFile != null) {
      imagePath = await _storage.uploadFile(
        file: imageFile,
        folder: 'qa/${const Uuid().v4()}',
        contentType: 'image/jpeg',
      );
    }

    if (isAnonymous) {
      await _supabase.rpc('create_anonymous_qa_post', params: {
        'p_title': title,
        'p_body': body,
        'p_image_path': imagePath,
      });
      return;
    }

    final userData = await _supabase
        .from('users')
        .select('name')
        .eq('id', user.uid)
        .maybeSingle();
    await _supabase.from('qa_posts').insert({
      'title': title,
      'body': body,
      'image_path': imagePath,
      'is_anonymous': false,
      'author_uid': user.uid,
      'author_name': userData?['name'] as String? ?? 'Student',
    });
  }

  Stream<List<CommentModel>> watchComments(String postId) {
    return _supabase
        .from('qa_comments')
        .stream(primaryKey: ['id'])
        .eq('post_id', postId)
        .order('created_at')
        .map((rows) => rows.map(CommentModel.fromSupabase).toList());
  }

  Future<void> addComment({
    required String postId,
    required String text,
    required bool isAnonymous,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');

    if (isAnonymous) {
      await _supabase.rpc('create_anonymous_qa_comment', params: {
        'p_post_id': postId,
        'p_text': text,
      });
      return;
    }

    final userData = await _supabase
        .from('users')
        .select('name')
        .eq('id', user.uid)
        .maybeSingle();
    await _supabase.from('qa_comments').insert({
      'post_id': postId,
      'text': text,
      'is_anonymous': false,
      'author_uid': user.uid,
      'author_name': userData?['name'] as String? ?? 'Student',
    });
  }

  Stream<bool> isLiked(String postId) {
    final user = _auth.currentUser;
    if (user == null) return Stream.value(false);
    return _supabase
        .from('qa_likes')
        .stream(primaryKey: ['post_id', 'user_id'])
        .eq('post_id', postId)
        .map((rows) => rows.any((row) => row['user_id'] == user.uid));
  }

  Future<void> toggleLike(String postId) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');
    final existing = await _supabase
        .from('qa_likes')
        .select('post_id')
        .eq('post_id', postId)
        .eq('user_id', user.uid)
        .maybeSingle();
    if (existing == null) {
      await _supabase.from('qa_likes').insert({
        'post_id': postId,
        'user_id': user.uid,
      });
    } else {
      await _supabase
          .from('qa_likes')
          .delete()
          .eq('post_id', postId)
          .eq('user_id', user.uid);
    }
  }

  Future<void> deletePost(QaPostModel post) async {
    await _supabase.rpc('delete_qa_post', params: {'p_post_id': post.id});
  }

  Future<void> deleteComment(String postId, CommentModel comment) async {
    await _supabase.rpc(
      'delete_qa_comment',
      params: {'p_comment_id': comment.id},
    );
  }

  Future<void> reportQaContent({
    required String targetType,
    required String targetId,
    required String reason,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');
    await _supabase.from('moderation_reports').insert({
      'target_type': targetType,
      'target_id': targetId,
      'reason': reason,
      'by_uid': user.uid,
    });
  }

  Future<QaPostModel> _withSignedImage(Map<String, dynamic> row) async {
    final post = QaPostModel.fromSupabase(row);
    final path = post.imageUrl;
    if (path == null) return post;
    return QaPostModel(
      id: post.id,
      title: post.title,
      body: post.body,
      imageUrl: await _storage.resolveUrl(path),
      isAnonymous: post.isAnonymous,
      authorUid: post.authorUid,
      authorName: post.authorName,
      likeCount: post.likeCount,
      commentCount: post.commentCount,
      createdAt: post.createdAt,
    );
  }
}
