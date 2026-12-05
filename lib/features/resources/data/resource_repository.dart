import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/resource_model.dart';
import '../../../core/services/supabase_storage_service.dart';

class ResourceRepository {
  final SupabaseClient _supabase;
  final SupabaseStorageService _storage;
  final FirebaseAuth _auth;

  ResourceRepository({
    SupabaseClient? supabase,
    SupabaseStorageService? storage,
    FirebaseAuth? auth,
  })  : _supabase = supabase ?? Supabase.instance.client,
        _storage = storage ?? SupabaseStorageService(),
        _auth = auth ?? FirebaseAuth.instance;

  Stream<List<ResourceModel>> watchResources({
    required String subsection,
    String? departmentId,
    String? courseCode,
    String? term,
    String? searchQuery,
  }) {
    return _supabase
        .from('resources')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .asyncMap((rows) async {
          var resources = await Future.wait(rows.map(_withSignedAttachments));
          resources = resources
              .where((resource) =>
                  resource.subsection == subsection &&
                  resource.status == 'approved')
              .toList();
          if (departmentId != null && departmentId != 'all') {
            resources = resources
                .where((resource) => resource.departmentId == departmentId)
                .toList();
          }
          if (courseCode != null && courseCode.trim().isNotEmpty) {
            final normalized = courseCode.trim().toUpperCase();
            resources = resources
                .where((resource) => resource.courseCode == normalized)
                .toList();
          }
          if (term != null && term.trim().isNotEmpty) {
            resources = resources
                .where((resource) =>
                    resource.term.toLowerCase() == term.trim().toLowerCase())
                .toList();
          }
          final query = searchQuery?.trim().toLowerCase() ?? '';
          if (query.isNotEmpty) {
            resources = resources
                .where((resource) =>
                    resource.title.toLowerCase().contains(query) ||
                    resource.courseCode.toLowerCase().contains(query) ||
                    resource.courseTitle.toLowerCase().contains(query))
                .toList();
          }
          return resources;
        });
  }

  Stream<List<ResourceModel>> watchMyResources() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value([]);
    return _supabase
        .from('resources')
        .stream(primaryKey: ['id'])
        .eq('uploader_uid', user.uid)
        .order('created_at', ascending: false)
        .asyncMap(
            (rows) async => Future.wait(rows.map(_withSignedAttachments)));
  }

  Future<void> uploadResource({
    required String subsection,
    required String title,
    required String departmentId,
    required String courseCode,
    required String courseTitle,
    required String term,
    String? description,
    required List<File> files,
    required List<String> fileKinds,
    String? externalLink,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');
    if (files.length != fileKinds.length) {
      throw ArgumentError(
          'Every uploaded file must have a matching file kind.');
    }

    final userData = await _supabase
        .from('users')
        .select('name')
        .eq('id', user.uid)
        .maybeSingle();
    final uploaderName = userData?['name'] as String? ?? 'Student';
    final resourceId = const Uuid().v4();
    final attachments = <ResourceAttachment>[];

    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final kind = fileKinds[i];
      if (kind != 'image' && kind != 'pdf') {
        throw ArgumentError.value(kind, 'fileKinds', 'Expected image or pdf.');
      }
      final path = await _storage.uploadFile(
        file: file,
        folder: '${user.uid}/resources/$resourceId',
        contentType: kind == 'image' ? 'image/jpeg' : 'application/pdf',
      );
      attachments.add(ResourceAttachment(
        kind: kind,
        url: path,
        name: file.path.split(Platform.pathSeparator).last,
        sizeBytes: await file.length(),
      ));
    }

    if (externalLink != null && externalLink.trim().isNotEmpty) {
      attachments.add(ResourceAttachment(
        kind: 'link',
        url: externalLink.trim(),
        name: 'External Drive/Resource Link',
      ));
    }

    final resource = ResourceModel(
      id: resourceId,
      subsection: subsection,
      title: title.trim(),
      departmentId: departmentId,
      courseCode: courseCode.trim().toUpperCase(),
      courseTitle: courseTitle.trim(),
      term: term.trim(),
      description: description?.trim(),
      attachments: attachments,
      uploaderUid: user.uid,
      uploaderName: uploaderName,
      status: 'approved',
      createdAt: DateTime.now(),
    );
    await _supabase.from('resources').insert(resource.toSupabaseMap());
  }

  Future<void> deleteResource(String resourceId) async {
    await _supabase
        .from('resources')
        .delete()
        .eq('id', resourceId)
        .select('id')
        .single();
  }

  Future<void> reportResource(String resourceId, String reason) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in');
    await _supabase.from('moderation_reports').insert({
      'target_type': 'resource',
      'target_id': resourceId,
      'reason': reason,
      'by_uid': user.uid,
    });
  }

  Future<ResourceModel> _withSignedAttachments(Map<String, dynamic> row) async {
    final resource = ResourceModel.fromSupabase(row);
    final attachments =
        await Future.wait(resource.attachments.map((attachment) async {
      if (attachment.kind == 'link') return attachment;
      return ResourceAttachment(
        kind: attachment.kind,
        url: await _storage.resolveUrl(attachment.url),
        name: attachment.name,
        sizeBytes: attachment.sizeBytes,
      );
    }));
    return ResourceModel(
      id: resource.id,
      subsection: resource.subsection,
      title: resource.title,
      departmentId: resource.departmentId,
      courseCode: resource.courseCode,
      courseTitle: resource.courseTitle,
      term: resource.term,
      description: resource.description,
      attachments: attachments,
      uploaderUid: resource.uploaderUid,
      uploaderName: resource.uploaderName,
      status: resource.status,
      createdAt: resource.createdAt,
    );
  }
}
