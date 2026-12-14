import 'dart:convert';

/// Persisted core campus identity & student profile shared across all services.
///
/// Stored encrypted on device (alongside CAS credentials/TGT) so downstream
/// services such as course leave, attendance, dorm lock, and water delivery can
/// read basic student info without redundant network round-trips.
class StudentProfile {
  const StudentProfile({
    required this.studentId,
    required this.name,
    this.uid = '',
    this.gender = '',
    this.phone = '',
    this.college = '',
    this.specialty = '',
    this.grade = '',
    this.clazz = '',
    this.educationalSystem = '',
    this.teacher = '',
    this.counselor = '',
    this.dormBuilding = '',
    this.dormRoom = '',
    this.dormBed = '',
    this.dormCounselor = '',
    this.photoPath = '',
    this.schoolRollStatus = '',
    this.stuType = '',
    this.atSchool,
    this.updatedAt,
  });

  final String uid;
  final String studentId;
  final String name;
  final String gender;
  final String phone;
  final String college;
  final String specialty;
  final String grade;
  final String clazz;
  final String educationalSystem;
  final String teacher;
  final String counselor;
  final String dormBuilding;
  final String dormRoom;
  final String dormBed;
  final String dormCounselor;
  final String photoPath;
  final String schoolRollStatus;
  final String stuType;
  final bool? atSchool;
  final DateTime? updatedAt;

  /// Human-readable dormitory string (e.g. `问源1 101 (2号床)`).
  String get dormSummary {
    final parts = <String>[
      if (dormBuilding.isNotEmpty) dormBuilding,
      if (dormRoom.isNotEmpty) dormRoom,
    ];
    final base = parts.join(' ');
    if (base.isEmpty) {
      return '';
    }
    return dormBed.isNotEmpty ? '$base（$dormBed号床）' : base;
  }

  Map<String, Object?> toJson() => {
    'uid': uid,
    'studentId': studentId,
    'name': name,
    'gender': gender,
    'phone': phone,
    'college': college,
    'specialty': specialty,
    'grade': grade,
    'clazz': clazz,
    'educationalSystem': educationalSystem,
    'teacher': teacher,
    'counselor': counselor,
    'dormBuilding': dormBuilding,
    'dormRoom': dormRoom,
    'dormBed': dormBed,
    'dormCounselor': dormCounselor,
    'photoPath': photoPath,
    'schoolRollStatus': schoolRollStatus,
    'stuType': stuType,
    'atSchool': atSchool,
    'updatedAt': updatedAt?.toUtc().toIso8601String(),
  };

  String encode() => jsonEncode(toJson());

  static StudentProfile? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final map = Map<String, Object?>.from(decoded);
      final studentId = _str(map['studentId']);
      final name = _str(map['name']);
      if (studentId.isEmpty && name.isEmpty) {
        return null;
      }
      return StudentProfile(
        uid: _str(map['uid']),
        studentId: studentId,
        name: name,
        gender: _str(map['gender']),
        phone: _str(map['phone']),
        college: _str(map['college']),
        specialty: _str(map['specialty']),
        grade: _str(map['grade']),
        clazz: _str(map['clazz']),
        educationalSystem: _str(map['educationalSystem']),
        teacher: _str(map['teacher']),
        counselor: _str(map['counselor']),
        dormBuilding: _str(map['dormBuilding']),
        dormRoom: _str(map['dormRoom']),
        dormBed: _str(map['dormBed']),
        dormCounselor: _str(map['dormCounselor']),
        photoPath: _str(map['photoPath']),
        schoolRollStatus: _str(map['schoolRollStatus']),
        stuType: _str(map['stuType']),
        atSchool: map['atSchool'] is bool ? map['atSchool'] as bool : null,
        updatedAt: map['updatedAt'] is String
            ? DateTime.tryParse(map['updatedAt'] as String)?.toLocal()
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  static String _str(Object? value) => value is String ? value.trim() : '';
}
