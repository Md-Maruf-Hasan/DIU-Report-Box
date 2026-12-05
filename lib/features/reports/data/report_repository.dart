import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/department_model.dart';
import '../../../core/models/report_model.dart';
import '../../../core/services/supabase_storage_service.dart';

class ReportRepository {
  final SupabaseClient _supabase;
  final SupabaseStorageService _storage;
  final FirebaseAuth _auth;

  ReportRepository({
    SupabaseClient? supabase,
    SupabaseStorageService? storage,
    FirebaseAuth? auth,
  })  : _supabase = supabase ?? Supabase.instance.client,
        _storage = storage ?? SupabaseStorageService(),
        _auth = auth ?? FirebaseAuth.instance;

  Stream<List<DepartmentModel>> watchDepartments() {
    return _supabase
        .from('departments')
        .stream(primaryKey: ['id'])
        .order('name')
        .map((rows) => rows.map(DepartmentModel.fromSupabase).toList());
  }

  Stream<List<RoomModel>> watchRooms(String departmentId) {
    if (departmentId.isEmpty) return Stream.value([]);
    return _supabase
        .from('rooms')
        .stream(primaryKey: ['id'])
        .eq('department_id', departmentId)
        .order('room_no')
        .map((rows) => rows.map(RoomModel.fromSupabase).toList());
  }

  Stream<List<ReportModel>> watchMyReports() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value([]);
    return _supabase
        .from('reports')
        .stream(primaryKey: ['id'])
        .eq('reporter_uid', user.uid)
        .order('created_at', ascending: false)
        .asyncMap((rows) async => Future.wait(rows.map(_withSignedImages)));
  }

  Stream<List<ReportNoteModel>> watchReportNotes(String reportId) {
    return _supabase
        .from('report_notes')
        .stream(primaryKey: ['id'])
        .eq('report_id', reportId)
        .order('created_at')
        .map((rows) => rows.map(ReportNoteModel.fromSupabase).toList());
  }

  Future<bool> checkExistingSimilarReport(
    String departmentId,
    String roomNo,
    String category,
  ) async {
    final result = await _supabase.rpc(
      'check_existing_similar_report',
      params: {
        'p_department_id': departmentId,
        'p_room_no': roomNo,
        'p_category': category,
      },
    );
    if (result is! bool) {
      throw const FormatException('Unexpected similar-report response.');
    }
    return result;
  }

  Future<String> submitReport({
    required String departmentId,
    required String roomId,
    required String roomNo,
    required String category,
    required String description,
    required List<File> imageFiles,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Must be logged in to submit a report.');

    final reportUploadId = const Uuid().v4();
    final imagePaths = <String>[];
    for (var i = 0; i < imageFiles.length && i < 3; i++) {
      imagePaths.add(await _storage.uploadFile(
        file: imageFiles[i],
        folder: '${user.uid}/reports/$reportUploadId',
        contentType: 'image/jpeg',
      ));
    }

    final result = await _supabase.rpc('create_report', params: {
      'p_department_id': departmentId,
      'p_room_id': roomId,
      'p_room_no': roomNo,
      'p_category': category,
      'p_description': description,
      'p_image_paths': imagePaths,
    });
    if (result is! List || result.isEmpty || result.first is! Map) {
      throw const FormatException('Unexpected report creation response.');
    }
    final data = Map<String, dynamic>.from(result.first as Map);
    final refNo = data['ref_no'];
    if (refNo is! String || refNo.isEmpty) {
      throw const FormatException(
          'Report was created without a reference number.');
    }
    return refNo;
  }

  Future<ReportModel> _withSignedImages(Map<String, dynamic> row) async {
    final report = ReportModel.fromSupabase(row);
    final urls = await Future.wait(report.imageUrls.map(_storage.resolveUrl));
    return ReportModel(
      id: report.id,
      refNo: report.refNo,
      reporterUid: report.reporterUid,
      reporterName: report.reporterName,
      departmentId: report.departmentId,
      roomId: report.roomId,
      roomNo: report.roomNo,
      category: report.category,
      description: report.description,
      imageUrls: urls,
      status: report.status,
      smsStatus: report.smsStatus,
      smsAttempts: report.smsAttempts,
      createdAt: report.createdAt,
      updatedAt: report.updatedAt,
    );
  }
}
