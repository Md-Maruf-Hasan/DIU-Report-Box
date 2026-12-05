import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../app/constants.dart';

class SupabaseStorageService {
  SupabaseStorageService();

  Future<String> uploadFile({
    required File file,
    required String folder,
    required String contentType,
  }) async {
    final originalName = file.path.split(Platform.pathSeparator).last;
    final extension = originalName.contains('.')
        ? originalName.substring(originalName.lastIndexOf('.'))
        : '';
    final fileName = '${const Uuid().v4()}$extension';
    final objectPath = '$folder/$fileName';
    final bytes = await file.readAsBytes();

    await Supabase.instance.client.storage
        .from(
          AppConstants.supabaseStorageBucket,
        )
        .uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: false,
          ),
        );

    return objectPath;
  }

  Future<String> createSignedUrl(
    String objectPath, {
    Duration expiresIn = const Duration(hours: 1),
  }) {
    return Supabase.instance.client.storage
        .from(AppConstants.supabaseStorageBucket)
        .createSignedUrl(objectPath, expiresIn.inSeconds);
  }

  Future<String> resolveUrl(String pathOrUrl) {
    final uri = Uri.tryParse(pathOrUrl);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      final supabaseUri = Uri.tryParse(AppConstants.supabaseUrl);
      if (supabaseUri != null && uri.host == supabaseUri.host) {
        final segments = uri.pathSegments;
        final bucketIndex =
            segments.indexOf(AppConstants.supabaseStorageBucket);
        if (bucketIndex >= 0 &&
            bucketIndex + 1 < segments.length &&
            segments.contains('public')) {
          return createSignedUrl(segments.skip(bucketIndex + 1).join('/'));
        }
      }
      return Future.value(pathOrUrl);
    }
    return createSignedUrl(pathOrUrl);
  }
}
