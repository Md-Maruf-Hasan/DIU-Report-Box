import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/models/report_model.dart';

class AdminRepository {
  final SupabaseClient _supabase;
  final FirebaseAuth _auth;

  AdminRepository({
    SupabaseClient? supabase,
    FirebaseAuth? auth,
  })  : _supabase = supabase ?? Supabase.instance.client,
        _auth = auth ?? FirebaseAuth.instance;

  Stream<List<Map<String, dynamic>>> watchModerationQueue() {
    return _supabase
        .from('moderation_reports')
        .stream(primaryKey: ['id'])
        .eq('handled', false)
        .order('created_at', ascending: false)
        .map((rows) => rows
            .map((row) => {
                  'id': row['id'],
                  'targetType': row['target_type'],
                  'targetId': row['target_id'],
                  'reason': row['reason'],
                  'byUid': row['by_uid'],
                  'handled': row['handled'],
                  'createdAt': row['created_at'],
                })
            .toList());
  }

  Future<void> resolveModerationReport(
    String reportId,
    bool deleteContent,
    String targetType,
    String targetId,
  ) async {
    await _supabase.rpc('resolve_moderation_report', params: {
      'p_report_id': reportId,
      'p_delete_content': deleteContent,
      'p_target_type': targetType,
      'p_target_id': targetId,
    });
  }

  Stream<List<ReportModel>> watchAllReports() {
    return _supabase
        .from('reports')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .map((rows) => rows.map(ReportModel.fromSupabase).toList());
  }

  Future<void> updateReportStatus({
    required String reportId,
    required String newStatus,
    required String adminUid,
    required String adminName,
    String? noteText,
  }) async {
    final currentUid = _auth.currentUser?.uid;
    if (currentUid == null || currentUid != adminUid) {
      throw StateError(
          'The signed-in user does not match the report operator.');
    }
    await _supabase.rpc('set_report_status', params: {
      'p_report_id': reportId,
      'p_new_status': newStatus,
      'p_note': noteText,
    });
  }

  Future<int> retryFailedSms() async {
    final response = await _supabase.functions.invoke('retry-failed-sms');
    final data = response.data;
    if (data is! Map || data['retriedCount'] is! int) {
      throw const FormatException('Unexpected SMS retry response.');
    }
    return data['retriedCount'] as int;
  }

  Stream<List<Map<String, dynamic>>> watchDepartmentContacts(
    String departmentId,
  ) {
    return _supabase
        .from('maintenance_contacts')
        .stream(primaryKey: ['id'])
        .eq('department_id', departmentId)
        .order('name')
        .map((rows) => rows
            .map((row) => {
                  'id': row['id'],
                  'name': row['name'],
                  'phone': row['phone'],
                  'active': row['active'],
                  'categories': row['categories'],
                })
            .toList());
  }

  Future<void> saveMaintenanceContact({
    required String departmentId,
    String? contactId,
    required String name,
    required String phone,
    required bool active,
    List<String> categories = const [],
  }) async {
    final values = {
      'department_id': departmentId,
      'name': name.trim(),
      'phone': phone.trim(),
      'active': active,
      'categories': categories,
    };
    if (contactId == null) {
      await _supabase.from('maintenance_contacts').insert(values);
    } else {
      await _supabase
          .from('maintenance_contacts')
          .update(values)
          .eq('id', contactId)
          .select('id')
          .single();
    }
  }
}
