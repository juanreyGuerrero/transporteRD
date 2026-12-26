import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class SupportService {
  const SupportService(this._client);

  static const String bucket = 'support-attachments';

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> fetchCases({
    required bool operatorMode,
    String? companyId,
    required String profileId,
  }) async {
    var query = _client
        .from('support_cases')
        .select(
          'id, company_id, trip_id, employee_id, passenger_profile_id, '
          'assigned_to, subject, description, status, created_at',
        );
    if (operatorMode) {
      if (companyId != null) {
        query = query.eq('company_id', companyId);
      }
    } else {
      query = query.eq('passenger_profile_id', profileId);
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, Map<String, dynamic>>> fetchEmployeesMap(
    String? companyId,
  ) async {
    var query = _client
        .from('employees')
        .select('id, full_name, employee_number');
    if (companyId != null) {
      query = query.eq('company_id', companyId);
    }
    final rows = await query;
    return {
      for (final row in rows)
        row['id'] as String: Map<String, dynamic>.from(row),
    };
  }

  Future<List<Map<String, dynamic>>> fetchReportableTrips(
    String employeeId,
  ) async {
    final rows = await _client
        .from('trips')
        .select('id, trip_type, occurred_at, destination_label, voided_at')
        .eq('employee_id', employeeId)
        .order('occurred_at', ascending: false)
        .limit(50);
    return List<Map<String, dynamic>>.from(rows)
        .where((trip) => trip['voided_at'] == null)
        .toList();
  }

  Future<void> createCase({
    required String companyId,
    required String tripId,
    required String employeeId,
    required String profileId,
    required String subject,
    required String description,
  }) {
    return _client.from('support_cases').insert({
      'company_id': companyId,
      'trip_id': tripId,
      'employee_id': employeeId,
      'passenger_profile_id': profileId,
      'subject': subject,
      'description': description,
    });
  }

  Future<List<Map<String, dynamic>>> fetchMessages(String caseId) async {
    final rows = await _client
        .from('support_messages')
        .select(
          'id, sender_profile_id, body, attachment_path, attachment_name, created_at',
        )
        .eq('case_id', caseId)
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<String?> fetchCaseStatus(String caseId) async {
    final row = await _client
        .from('support_cases')
        .select('status')
        .eq('id', caseId)
        .maybeSingle();
    return row?['status'] as String?;
  }

  Future<void> resolveCase(String caseId) async {
    await _client.rpc('resolve_support_case', params: {'p_case_id': caseId});
  }

  Future<void> sendMessage({
    required String caseId,
    required String senderProfileId,
    String? body,
    Uint8List? attachmentBytes,
    String? attachmentName,
    String? contentType,
  }) async {
    String? path;
    if (attachmentBytes != null &&
        attachmentName != null &&
        contentType != null) {
      final safeName = attachmentName.replaceAll(
        RegExp(r'[^a-zA-Z0-9._-]'),
        '_',
      );
      path =
          '$caseId/$senderProfileId/${DateTime.now().microsecondsSinceEpoch}_$safeName';
      await _client.storage
          .from(bucket)
          .uploadBinary(
            path,
            attachmentBytes,
            fileOptions: FileOptions(contentType: contentType, upsert: false),
          );
    }

    try {
      await _client.from('support_messages').insert({
        'case_id': caseId,
        'sender_profile_id': senderProfileId,
        'body': body == null || body.isEmpty ? null : body,
        'attachment_path': path,
        'attachment_name': attachmentName,
        'content_type': contentType,
      });
    } on PostgrestException {
      if (path != null) {
        await _client.storage.from(bucket).remove([path]);
      }
      rethrow;
    }
  }

  Future<String> signedImageUrl(String path) {
    return _client.storage.from(bucket).createSignedUrl(path, 600);
  }
}
