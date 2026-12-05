import 'package:cloud_firestore/cloud_firestore.dart';

class UserModel {
  final String uid;
  final String name;
  final String email;
  final String bio;
  final String? studentId;
  final String departmentId;
  final String role; // 'student' | 'admin'
  final String? photoUrl;
  final List<String> fcmTokens;
  final DateTime? createdAt;

  const UserModel({
    required this.uid,
    required this.name,
    required this.email,
    this.bio = '',
    this.studentId,
    required this.departmentId,
    this.role = 'student',
    this.photoUrl,
    this.fcmTokens = const [],
    this.createdAt,
  });

  bool get isAdmin => role == 'admin';

  factory UserModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return UserModel(
      uid: doc.id,
      name: data['name'] as String? ?? '',
      email: data['email'] as String? ?? '',
      bio: data['bio'] as String? ?? '',
      studentId: data['studentId'] as String?,
      departmentId: data['departmentId'] as String? ?? '',
      role: data['role'] as String? ?? 'student',
      photoUrl: data['photoUrl'] as String?,
      fcmTokens: List<String>.from(data['fcmTokens'] as List? ?? []),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  factory UserModel.fromSupabase(Map<String, dynamic> data) {
    final rawCreatedAt = data['created_at'];
    return UserModel(
      uid: data['id'] as String,
      name: data['name'] as String? ?? '',
      email: data['email'] as String? ?? '',
      bio: data['bio'] as String? ?? '',
      studentId: data['student_id'] as String?,
      departmentId: data['department_id'] as String? ?? '',
      role: data['role'] as String? ?? 'student',
      photoUrl: data['photo_url'] as String?,
      fcmTokens: List<String>.from(data['fcm_tokens'] as List? ?? const []),
      createdAt:
          rawCreatedAt is String ? DateTime.tryParse(rawCreatedAt) : null,
    );
  }

  Map<String, dynamic> toSupabaseMap() {
    return {
      'id': uid,
      'name': name,
      'email': email,
      'bio': bio,
      'student_id': studentId,
      'department_id': departmentId.isEmpty ? null : departmentId,
      'photo_url': photoUrl,
      'fcm_tokens': fcmTokens,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    };
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'email': email,
      'bio': bio,
      'studentId': studentId,
      'departmentId': departmentId,
      'role': role,
      'photoUrl': photoUrl,
      'fcmTokens': fcmTokens,
      'createdAt': createdAt != null
          ? Timestamp.fromDate(createdAt!)
          : FieldValue.serverTimestamp(),
    };
  }

  UserModel copyWith({
    String? name,
    String? email,
    String? bio,
    String? studentId,
    String? departmentId,
    String? role,
    String? photoUrl,
    List<String>? fcmTokens,
    DateTime? createdAt,
  }) {
    return UserModel(
      uid: uid,
      name: name ?? this.name,
      email: email ?? this.email,
      bio: bio ?? this.bio,
      studentId: studentId ?? this.studentId,
      departmentId: departmentId ?? this.departmentId,
      role: role ?? this.role,
      photoUrl: photoUrl ?? this.photoUrl,
      fcmTokens: fcmTokens ?? this.fcmTokens,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
